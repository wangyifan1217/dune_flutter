import AVFoundation
import CoreLocation
import Flutter
import UIKit
import UserNotifications

struct BackgroundGenerationTask {
  let id: String
  let conversationId: String
  let title: String
  let detail: String
  let startedAt: Date
  let tokens: Int
  let outcome: String
  let finishedAt: Date?

  init(_ map: [String: Any]) {
    id = map["id"] as? String ?? ""
    conversationId = map["conversationId"] as? String ?? ""
    title = String((map["title"] as? String ?? "Turtle").prefix(120))
    detail = String((map["detail"] as? String ?? "").prefix(180))
    startedAt = Date(
      timeIntervalSince1970: ((map["startedAt"] as? NSNumber)?.doubleValue ?? 0) / 1000
    )
    tokens = map["tokens"] as? Int ?? 0
    outcome = map["outcome"] as? String ?? ""
    if let ms = map["finishedAt"] as? NSNumber {
      finishedAt = Date(timeIntervalSince1970: ms.doubleValue / 1000)
    } else {
      finishedAt = nil
    }
  }
}

/// 沙丘宿主侧的 Turtle iOS 后台保活处理器（对应 Dart 侧 `app.mobile_background` 通道）。
/// 支持 beginBackgroundTask 申请系统后台宽限时间，以及按需启用静音音频/定位保活；
/// 当宿主正在录音或通话时（isHostAudioBusy == true），主动避让 AVAudioSession，避免互相干扰。
@MainActor
final class MobileBackgroundHandler: NSObject, CLLocationManagerDelegate {
  private var channel: FlutterMethodChannel?
  private var tasks: [BackgroundGenerationTask] = []
  private var settings: [String: Any] = [:]
  private var labels: [String: String] = [:]
  private var revision = -1
  private var assertion: UIBackgroundTaskIdentifier = .invalid
  private var locationManager: CLLocationManager?
  private var locationActive = false
  private var preparingBackground = false
  private var assertionExpired = false
  private var audioEngine: AVAudioEngine?
  private var silentPlayer: AVAudioPlayerNode?
  private var audioOwners: Set<String> = []
  private var audioInterrupted = false
  private var observers: [NSObjectProtocol] = []
  private var lastError = UserDefaults.standard.string(forKey: "kelivo.background.lastError") ?? ""
  private var dartReady = false
  private var isHostAudioBusy: (() -> Bool)?
  private static let pendingConversationKey = "kelivo.background.pendingConversation"

  func configure(
    messenger: FlutterBinaryMessenger,
    isHostAudioBusy: (() -> Bool)? = nil
  ) {
    self.isHostAudioBusy = isHostAudioBusy
    let channel = FlutterMethodChannel(name: "app.mobile_background", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      Task { @MainActor in self?.handle(call, result: result) }
    }
    if UserDefaults.standard.bool(forKey: "kelivo.background.hadTasks") {
      recordError("previous_process_terminated")
    }
    UserDefaults.standard.set(false, forKey: "kelivo.background.hadTasks")

    observe(UIApplication.willResignActiveNotification) { handler in
      handler.preparingBackground = true
      handler.evaluateRuntime()
    }
    observe(UIApplication.didEnterBackgroundNotification) { handler in
      handler.preparingBackground = false
      handler.evaluateRuntime()
    }
    observe(UIApplication.didBecomeActiveNotification) { handler in
      handler.assertionExpired = false
      handler.preparingBackground = false
      handler.evaluateRuntime()
    }
    observers.append(
      NotificationCenter.default.addObserver(
        forName: AVAudioSession.interruptionNotification,
        object: nil,
        queue: .main
      ) { [weak self] note in
        Task { @MainActor in
          guard let self else { return }
          let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
          self.audioInterrupted = type == AVAudioSession.InterruptionType.began.rawValue
          if self.audioInterrupted {
            self.stopSilentAudio(deactivate: false)
            self.channel?.invokeMethod("pauseSpeech", arguments: nil)
          } else {
            self.evaluateRuntime()
          }
        }
      }
    )
    observe(AVAudioSession.mediaServicesWereLostNotification) { handler in
      handler.audioInterrupted = true
      handler.stopSilentAudio(deactivate: false)
      handler.channel?.invokeMethod("pauseSpeech", arguments: nil)
    }
    observe(AVAudioSession.mediaServicesWereResetNotification) { handler in
      handler.audioInterrupted = false
      handler.stopSilentAudio(deactivate: false)
      handler.channel?.invokeMethod("pauseSpeech", arguments: nil)
      handler.evaluateRuntime()
    }
  }

  private func observe(_ name: Notification.Name, action: @escaping (MobileBackgroundHandler) -> Void) {
    observers.append(
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        Task { @MainActor in if let self { action(self) } }
      }
    )
  }

  private func enabled(_ key: String) -> Bool { settings[key] as? Bool == true }
  private var inBackground: Bool { UIApplication.shared.applicationState == .background }
  private var hasAudibleOwner: Bool {
    audioOwners.contains { $0 != "speechBuffering" } || (isHostAudioBusy?() == true)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "sync":
      let args = call.arguments as? [String: Any] ?? [:]
      let nextRevision = args["revision"] as? Int ?? 0
      guard nextRevision > revision else {
        returnStatus(result)
        return
      }
      revision = nextRevision
      let oldIds = Set(tasks.map(\.id))
      let oldPrivate = enabled("privacyMode")
      settings = args["settings"] as? [String: Any] ?? [:]
      labels = args["labels"] as? [String: String] ?? [:]
      tasks = (args["tasks"] as? [[String: Any]] ?? [])
        .map(BackgroundGenerationTask.init)
        .filter { !$0.id.isEmpty }
      let ids = Set(tasks.map(\.id))
      if !ids.subtracting(oldIds).isEmpty {
        assertionExpired = false
      }
      if !oldPrivate && enabled("privacyMode") {
        clearCompletionNotifications()
      }
      UserDefaults.standard.set(!tasks.isEmpty, forKey: "kelivo.background.hadTasks")
      evaluateRuntime()
      returnStatus(result)
    case "getStatus":
      returnStatus(result)
    case "takePendingConversation":
      dartReady = true
      let id = UserDefaults.standard.string(forKey: Self.pendingConversationKey)
      UserDefaults.standard.removeObject(forKey: Self.pendingConversationKey)
      result(id)
    case "requestPermission":
      requestPermission(call.arguments as? String ?? "", result: result)
    case "openSettings":
      openSettings(call.arguments as? String ?? "app", result: result)
    case "audioOwner":
      let args = call.arguments as? [String: Any] ?? [:]
      let owner = args["owner"] as? String ?? ""
      if args["active"] as? Bool == true {
        audioOwners.insert(owner)
        if owner != "speechBuffering" { stopSilentAudio(deactivate: false) }
      } else {
        audioOwners.remove(owner)
      }
      evaluateRuntime()
      if audioOwners.isEmpty && audioEngine == nil && !audioInterrupted && isHostAudioBusy?() != true {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func requestPermission(_ permission: String, result: @escaping FlutterResult) {
    guard UIApplication.shared.applicationState == .active else {
      result(
        FlutterError(
          code: "foreground_required",
          message: "Open app to request permission.",
          details: nil
        )
      )
      return
    }
    switch permission {
    case "notifications":
      UNUserNotificationCenter.current().getNotificationSettings { state in
        DispatchQueue.main.async {
          if state.authorizationStatus == .denied {
            self.openSettings("notifications", result: result)
          } else {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, error in
              DispatchQueue.main.async {
                if let error { self.recordError(error.localizedDescription) }
                self.channel?.invokeMethod("statusChanged", arguments: nil)
                result(nil)
              }
            }
          }
        }
      }
    case "location":
      let location = manager()
      if location.authorizationStatus == .denied || location.authorizationStatus == .restricted {
        openSettings("app", result: result)
      } else {
        location.requestWhenInUseAuthorization()
        result(nil)
      }
    case "locationAlways":
      manager().requestAlwaysAuthorization()
      result(nil)
    default:
      result(nil)
    }
  }

  private func openSettings(_ destination: String, result: @escaping FlutterResult) {
    var target = UIApplication.openSettingsURLString
    if #available(iOS 16.0, *), destination == "notifications" {
      target = UIApplication.openNotificationSettingsURLString
    }
    guard let url = URL(string: target) else {
      result(nil)
      return
    }
    UIApplication.shared.open(url, options: [:]) { opened in
      result(
        opened
          ? nil
          : FlutterError(
            code: "settings_unavailable",
            message: "Unable to open system settings.",
            details: nil
          )
      )
    }
  }

  private func manager() -> CLLocationManager {
    if let manager = locationManager { return manager }
    let manager = CLLocationManager()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    manager.distanceFilter = kCLDistanceFilterNone
    manager.pausesLocationUpdatesAutomatically = false
    manager.showsBackgroundLocationIndicator = true
    locationManager = manager
    return manager
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    evaluateRuntime()
    channel?.invokeMethod("statusChanged", arguments: nil)
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    if (error as? CLError)?.code == .denied {
      manager.stopUpdatingLocation()
      locationActive = false
      recordError("location_permission_denied")
    }
  }

  private func evaluateRuntime() {
    let generationNeeded = enabled("iosEnabled") && !tasks.isEmpty
    let speechNeeded =
      enabled("backgroundSpeechEnabled")
      && (audioOwners.contains("speech") || audioOwners.contains("speechBuffering"))
    let needed = generationNeeded || speechNeeded

    if needed && assertion == .invalid && !assertionExpired {
      assertion = UIApplication.shared.beginBackgroundTask(withName: "TurtleGeneration") { [weak self] in
        guard let self else { return }
        self.assertionExpired = true
        self.endAssertion()
        if self.enabled("iosEnabled") && self.audioEngine == nil && !self.locationActive && !self.hasAudibleOwner {
          self.recordError("background_time_expired")
          self.channel?.invokeMethod(
            "interrupted",
            arguments: ["ids": self.tasks.map(\.id), "reason": "background_time_expired"]
          )
        }
      }
    } else if !needed {
      endAssertion()
    }

    let wantsLocation =
      needed && enabled("iosEnabled") && enabled("locationEnabled") && (inBackground || preparingBackground)
    if wantsLocation {
      let manager = manager()
      let authorized =
        manager.authorizationStatus == .authorizedAlways
        || manager.authorizationStatus == .authorizedWhenInUse
      if !authorized && locationActive {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        locationActive = false
      }
      if authorized && !locationActive && (!inBackground || manager.authorizationStatus == .authorizedAlways) {
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        locationActive = true
      }
    } else if locationActive {
      locationManager?.stopUpdatingLocation()
      locationManager?.allowsBackgroundLocationUpdates = false
      locationActive = false
    }

    if needed && enabled("iosEnabled") && enabled("silentAudioEnabled")
      && (inBackground || preparingBackground) && !hasAudibleOwner && !audioInterrupted
    {
      startSilentAudio()
    } else {
      stopSilentAudio(deactivate: !hasAudibleOwner && !audioInterrupted)
    }
  }

  private func endAssertion() {
    guard assertion != .invalid else { return }
    let value = assertion
    assertion = .invalid
    UIApplication.shared.endBackgroundTask(value)
  }

  private func startSilentAudio() {
    guard audioEngine == nil else { return }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
      try session.setActive(true)
      let engine = AVAudioEngine()
      let player = AVAudioPlayerNode()
      guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1),
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)
      else {
        throw NSError(domain: "TurtleBackgroundAudio", code: 1)
      }
      buffer.frameLength = 44100
      if let samples = buffer.floatChannelData?[0] {
        samples.initialize(repeating: 0, count: 44100)
      }
      engine.attach(player)
      engine.connect(player, to: engine.mainMixerNode, format: format)
      player.scheduleBuffer(buffer, at: nil, options: .loops)
      try engine.start()
      player.play()
      audioEngine = engine
      silentPlayer = player
    } catch {
      if isHostAudioBusy?() != true {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      }
      recordError("silent_audio_failed: \(error.localizedDescription)")
    }
  }

  private func stopSilentAudio(deactivate: Bool) {
    guard audioEngine != nil else { return }
    silentPlayer?.stop()
    audioEngine?.stop()
    silentPlayer = nil
    audioEngine = nil
    if deactivate && isHostAudioBusy?() != true {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }

  private func returnStatus(_ result: @escaping FlutterResult) {
    let location: String
    switch locationManager?.authorizationStatus ?? CLLocationManager.authorizationStatus() {
    case .authorizedAlways: location = "always"
    case .authorizedWhenInUse: location = "whenInUse"
    case .notDetermined: location = "notDetermined"
    default: location = "denied"
    }
    let snapshot: [String: Any] = [
      "backgroundTaskActive": assertion != .invalid,
      "activeTasks": tasks.count,
      "liveActivitiesSupported": false,
      "liveActivitiesEnabled": false,
      "liveActivityActive": false,
      "locationAuthorization": location,
      "locationActive": locationActive,
      "silentAudioActive": audioEngine != nil,
      "lastError": lastError,
    ]
    UNUserNotificationCenter.current().getNotificationSettings { permissions in
      DispatchQueue.main.async {
        result(
          snapshot.merging([
            "notificationsAuthorized": permissions.authorizationStatus == .authorized
              || permissions.authorizationStatus == .provisional,
          ]) { _, new in new }
        )
      }
    }
  }

  private func clearCompletionNotifications() {
    UNUserNotificationCenter.current().getDeliveredNotifications { notifications in
      let ids = notifications
        .filter { $0.request.content.threadIdentifier == "kelivo.chat-completion" }
        .map { $0.request.identifier }
      UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }
  }

  private func recordError(_ error: String) {
    lastError = error
    UserDefaults.standard.set(error, forKey: "kelivo.background.lastError")
    NSLog("Turtle background: %@", error)
  }

  func prepareForTermination() {
    locationManager?.stopUpdatingLocation()
    locationManager?.allowsBackgroundLocationUpdates = false
    locationActive = false
    stopSilentAudio(deactivate: audioOwners.isEmpty)
    endAssertion()
    tasks = []
  }
}
