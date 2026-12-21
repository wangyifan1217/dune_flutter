import Flutter
import UIKit
import UniformTypeIdentifiers

/// 原生分享桥接（dunes/share）：
/// - 外发分享：调起 iOS 系统分享面板（支持转发到微信好友/群、其他应用、隔空投送等）。
/// - 外部接收：接收来自微信等外部应用通过「用其他应用打开」传入的文件。
final class ShareBridge {
  static let shared = ShareBridge()

  private let appGroupId = "group.nova.dunes.dunes-app"
  private let appGroupPayloadKey = "dunes_pending_share_v1"
  private var channel: FlutterMethodChannel?
  private var pendingIncoming: [String: Any]?
  private var flutterReady = false
  private let ioQueue = DispatchQueue(label: "nova.dunes.share.io", qos: .userInitiated)

  private init() {}

  func configure(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "dunes/share", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      self?.handleMethodCall(call: call, result: result)
    }
    self.channel = ch
  }

  private func handleMethodCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "shareText":
      let text = (args?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !text.isEmpty else {
        result(FlutterError(code: "EMPTY_TEXT", message: "分享内容为空", details: nil))
        return
      }
      presentShareSheet(items: [text], result: result)

    case "shareFiles":
      let paths = (args?["paths"] as? [String] ?? [])
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      var items: [Any] = []
      for p in paths {
        if FileManager.default.fileExists(atPath: p) {
          items.append(URL(fileURLWithPath: p))
        }
      }
      if let text = (args?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
         !text.isEmpty
      {
        items.append(text)
      }
      guard !items.isEmpty else {
        result(FlutterError(code: "EMPTY_FILES", message: "分享文件不存在", details: nil))
        return
      }
      presentShareSheet(items: items, result: result)

    case "consumePendingShared":
      flutterReady = true
      let payload = pendingIncoming
      pendingIncoming = nil
      result(payload)
      if payload == nil {
        consumeAppGroupSharedPayload()
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// 读取 ShareExtension 写入 App Group 的分享数据，并拷贝到主 App 临时目录后派发给 Flutter。
  func consumeAppGroupSharedPayload() {
    ioQueue.async { [weak self] in
      guard let self = self,
            let defaults = UserDefaults(suiteName: self.appGroupId),
            let rawData = defaults.data(forKey: self.appGroupPayloadKey),
            let obj = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any]
      else {
        return
      }
      defaults.removeObject(forKey: self.appGroupPayloadKey)
      defaults.synchronize()

      let fm = FileManager.default
      self.cleanupOldIncomingCache()
      let batchDir = fm.temporaryDirectory
        .appendingPathComponent("incoming_share", isDirectory: true)
        .appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000))", isDirectory: true)
      try? fm.createDirectory(at: batchDir, withIntermediateDirectories: true)

      let rawFiles = obj["files"] as? [[String: Any]] ?? []
      var migratedFiles: [[String: Any]] = []
      var sourceDirsToClean = Set<URL>()

      for (idx, item) in rawFiles.enumerated() {
        guard let srcPath = item["path"] as? String, !srcPath.isEmpty else { continue }
        let srcURL = URL(fileURLWithPath: srcPath)
        guard fm.fileExists(atPath: srcURL.path) else { continue }
        sourceDirsToClean.insert(srcURL.deletingLastPathComponent())

        let rawName = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let safeName = rawName.isEmpty ? (srcURL.lastPathComponent.isEmpty ? "shared_\(idx + 1)" : srcURL.lastPathComponent) : rawName
        var destURL = batchDir.appendingPathComponent(safeName)
        if fm.fileExists(atPath: destURL.path) {
          destURL = batchDir.appendingPathComponent("\(idx + 1)_\(safeName)")
        }
        do {
          try fm.copyItem(at: srcURL, to: destURL)
          let attrs = try? fm.attributesOfItem(atPath: destURL.path)
          let size = (attrs?[.size] as? NSNumber)?.int64Value ?? ((item["size"] as? NSNumber)?.int64Value ?? 0)
          let mime = (item["mimeType"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
          migratedFiles.append([
            "path": destURL.path,
            "name": safeName,
            "mimeType": (mime?.isEmpty == false ? mime! : Self.guessMimeType(for: destURL)),
            "size": size,
          ])
        } catch {
          NSLog("[DunesShareBridge] migrate AppGroup file failed: %@", error.localizedDescription)
        }
      }

      for dir in sourceDirsToClean {
        try? fm.removeItem(at: dir)
      }

      let text = (obj["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let subject = (obj["subject"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !migratedFiles.isEmpty || !text.isEmpty else { return }

      let payload: [String: Any] = [
        "files": migratedFiles,
        "text": text,
        "subject": subject,
      ]
      DispatchQueue.main.async {
        if self.flutterReady, let ch = self.channel {
          ch.invokeMethod("onSharedIncoming", arguments: payload)
        } else {
          self.pendingIncoming = payload
        }
      }
    }
  }

  private func presentShareSheet(items: [Any], result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      guard let presenter = Self.topViewController() else {
        result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "当前界面不可用", details: nil))
        return
      }
      let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
      if let popover = activityVC.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(
          x: presenter.view.bounds.midX,
          y: presenter.view.bounds.midY,
          width: 1,
          height: 1
        )
        popover.permittedArrowDirections = []
      }
      presenter.present(activityVC, animated: true) {
        result(true)
      }
    }
  }

  func handleIncomingURLs(_ urls: [URL]) {
    let fileURLs = urls.filter { $0.isFileURL }
    guard !fileURLs.isEmpty else { return }

    ioQueue.async { [weak self] in
      guard let self = self else { return }
      self.cleanupOldIncomingCache()
      let fm = FileManager.default
      let batchDir = fm.temporaryDirectory
        .appendingPathComponent("incoming_share", isDirectory: true)
        .appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000))", isDirectory: true)
      try? fm.createDirectory(at: batchDir, withIntermediateDirectories: true)

      var copiedFiles: [[String: Any]] = []
      for (idx, url) in fileURLs.enumerated() {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
          if accessed {
            url.stopAccessingSecurityScopedResource()
          }
        }
        let rawName = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        var safeName = rawName.isEmpty ? "shared_\(idx + 1)" : rawName
        var destURL = batchDir.appendingPathComponent(safeName)
        if fm.fileExists(atPath: destURL.path) {
          destURL = batchDir.appendingPathComponent("\(idx + 1)_\(safeName)")
        }
        do {
          try fm.copyItem(at: url, to: destURL)
          let lowerExt = destURL.pathExtension.lowercased()
          if lowerExt.isEmpty || lowerExt == "zip" || lowerExt == "bin" || lowerExt == "dat" {
            if let headData = try? Data(contentsOf: destURL, options: .mappedIfSafe) {
              let detected = Self.detectFormat(from: headData)
              if detected.ext != "bin" && detected.ext != lowerExt {
                let stem = (safeName as NSString).deletingPathExtension
                let fixedName = "\(stem.isEmpty ? "shared_\(idx + 1)" : stem).\(detected.ext)"
                var fixedDest = batchDir.appendingPathComponent(fixedName)
                if fm.fileExists(atPath: fixedDest.path) {
                  fixedDest = batchDir.appendingPathComponent("\(idx + 1)_\(fixedName)")
                }
                if (try? fm.moveItem(at: destURL, to: fixedDest)) != nil {
                  destURL = fixedDest
                  safeName = fixedName
                }
              }
            }
          }
          let attrs = try? fm.attributesOfItem(atPath: destURL.path)
          let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
          let mimeType = Self.guessMimeType(for: destURL)
          copiedFiles.append([
            "path": destURL.path,
            "name": safeName,
            "mimeType": mimeType,
            "size": size,
          ])
        } catch {
          NSLog("[DunesShareBridge] copy incoming file failed: %@", error.localizedDescription)
        }
      }

      guard !copiedFiles.isEmpty else { return }
      let payload: [String: Any] = [
        "files": copiedFiles,
        "text": "",
        "subject": "",
      ]
      DispatchQueue.main.async {
        if self.flutterReady, let ch = self.channel {
          ch.invokeMethod("onSharedIncoming", arguments: payload)
        } else {
          self.pendingIncoming = payload
        }
      }
    }
  }

  private func cleanupOldIncomingCache() {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("incoming_share", isDirectory: true)
    guard let children = try? fm.contentsOfDirectory(
      at: root,
      includingPropertiesForKeys: [.contentModificationDateKey],
      options: .skipsHiddenFiles
    ) else { return }
    let cutoff = Date().addingTimeInterval(-24 * 3600)
    for item in children {
      if let values = try? item.resourceValues(forKeys: [.contentModificationDateKey]),
         let modified = values.contentModificationDate,
         modified < cutoff
      {
        try? fm.removeItem(at: item)
      }
    }
  }

  private static func guessMimeType(for url: URL) -> String {
    let ext = url.pathExtension
    if !ext.isEmpty, let utType = UTType(filenameExtension: ext), let mime = utType.preferredMIMEType {
      return mime
    }
    return "application/octet-stream"
  }

  private static func detectFormat(from data: Data) -> (ext: String, mime: String) {
    let bytes = [UInt8](data.prefix(16))
    if bytes.count >= 4 {
      if bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46 {
        return ("pdf", "application/pdf")
      }
      if bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
        return ("png", "image/png")
      }
      if bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
        return ("jpg", "image/jpeg")
      }
      if bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38 {
        return ("gif", "image/gif")
      }
      if bytes.count >= 12 &&
         bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
         bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50
      {
        return ("webp", "image/webp")
      }
      if bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04 {
        let head = data.prefix(min(data.count, 65536))
        let tail = data.suffix(min(data.count, 65536))
        if head.range(of: Data("word/".utf8)) != nil || tail.range(of: Data("word/".utf8)) != nil {
          return ("docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document")
        }
        if head.range(of: Data("xl/".utf8)) != nil || tail.range(of: Data("xl/".utf8)) != nil {
          return ("xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
        }
        if head.range(of: Data("ppt/".utf8)) != nil || tail.range(of: Data("ppt/".utf8)) != nil {
          return ("pptx", "application/vnd.openxmlformats-officedocument.presentationml.presentation")
        }
        return ("zip", "application/zip")
      }
    }
    return ("bin", "application/octet-stream")
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
    let keyWindow = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
      ?? scenes.flatMap { $0.windows }.first
    var vc = keyWindow?.rootViewController
    while let presented = vc?.presentedViewController {
      vc = presented
    }
    return vc
  }
}

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    let urls = connectionOptions.urlContexts.map { $0.url }
    handleSceneURLs(urls)
    ShareBridge.shared.consumeAppGroupSharedPayload()
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    let urls = URLContexts.map { $0.url }
    handleSceneURLs(urls)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    ShareBridge.shared.consumeAppGroupSharedPayload()
  }

  private func handleSceneURLs(_ urls: [URL]) {
    let hasShareScheme = urls.contains { $0.scheme?.lowercased() == "dunesx" }
    if hasShareScheme {
      ShareBridge.shared.consumeAppGroupSharedPayload()
    }
    let fileURLs = urls.filter { $0.isFileURL }
    if !fileURLs.isEmpty {
      ShareBridge.shared.handleIncomingURLs(fileURLs)
    }
  }
}
