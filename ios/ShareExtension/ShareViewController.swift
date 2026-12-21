import UIKit
import UniformTypeIdentifiers

/// 沙丘X iOS Share Extension：
/// 接收来自微信、相册、文件、Safari 等系统分享面板的文件/图片/视频/文本，
/// 写入 App Group 共享容器后拉起主 App（dunesx://share）弹出统一接收框。
@objc(ShareViewController)
final class ShareViewController: UIViewController {
  private let appGroupId = "group.nova.dunes.dunes-app"
  private let payloadDefaultsKey = "dunes_pending_share_v1"
  private let hostSchemeURL = URL(string: "dunesx://share")!
  private var started = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor.black.withAlphaComponent(0.28)
    setupLoadingCard()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !started else { return }
    started = true
    processIncomingItems()
  }

  private func setupLoadingCard() {
    let card = UIView()
    card.translatesAutoresizingMaskIntoConstraints = false
    card.backgroundColor = .systemBackground
    card.layer.cornerRadius = 16
    card.layer.shadowColor = UIColor.black.cgColor
    card.layer.shadowOpacity = 0.14
    card.layer.shadowRadius = 16
    card.layer.shadowOffset = CGSize(width: 0, height: 6)

    let spinner = UIActivityIndicatorView(style: .medium)
    spinner.translatesAutoresizingMaskIntoConstraints = false
    spinner.startAnimating()

    let label = UILabel()
    label.translatesAutoresizingMaskIntoConstraints = false
    label.text = "正在传入沙丘X…"
    label.font = .systemFont(ofSize: 15, weight: .medium)
    label.textColor = .label

    card.addSubview(spinner)
    card.addSubview(label)
    view.addSubview(card)

    NSLayoutConstraint.activate([
      card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      card.heightAnchor.constraint(equalToConstant: 56),
      spinner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
      spinner.centerYAnchor.constraint(equalTo: card.centerYAnchor),
      label.leadingAnchor.constraint(equalTo: spinner.trailingAnchor, constant: 12),
      label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22),
      label.centerYAnchor.constraint(equalTo: card.centerYAnchor),
    ])
  }

  private func processIncomingItems() {
    guard let inputItems = extensionContext?.inputItems as? [NSExtensionItem],
          let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupId
          )
    else {
      finishExtension()
      return
    }

    let fm = FileManager.default
    let batchDir = containerURL
      .appendingPathComponent("incoming_share", isDirectory: true)
      .appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000))", isDirectory: true)
    try? fm.createDirectory(at: batchDir, withIntermediateDirectories: true)

    let group = DispatchGroup()
    let lock = NSLock()
    var copiedFiles: [[String: Any]] = []
    var sharedTexts: [String] = []
    var fileCounter = 0

    func nextIndex() -> Int {
      lock.lock()
      defer { lock.unlock() }
      fileCounter += 1
      return fileCounter
    }

    func appendFile(_ entry: [String: Any]) {
      lock.lock()
      copiedFiles.append(entry)
      lock.unlock()
    }

    func appendText(_ text: String) {
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return }
      lock.lock()
      sharedTexts.append(trimmed)
      lock.unlock()
    }

    for item in inputItems {
      let providers = item.attachments ?? []
      if providers.isEmpty, let body = item.attributedContentText?.string {
        appendText(body)
        continue
      }

      for provider in providers {
        let suggested = provider.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
          group.enter()
          provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
            defer { group.leave() }
            guard let url = Self.extractURL(from: data) else { return }
            if let entry = Self.copyFile(url, suggestedName: suggested, to: batchDir, index: nextIndex()) {
              appendFile(entry)
            }
          }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.gif.identifier) {
          group.enter()
          provider.loadDataRepresentation(forTypeIdentifier: UTType.gif.identifier) { rawData, _ in
            defer { group.leave() }
            guard let rawData = rawData, !rawData.isEmpty else { return }
            let idx = nextIndex()
            let base = suggested.isEmpty ? "image_\(idx)" : (suggested as NSString).deletingPathExtension
            let name = "\(base.isEmpty ? "image_\(idx)" : base).gif"
            let dest = batchDir.appendingPathComponent(name)
            if (try? rawData.write(to: dest)) != nil {
              appendFile([
                "path": dest.path,
                "name": name,
                "mimeType": "image/gif",
                "size": Int64(rawData.count),
              ])
            }
          }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
          group.enter()
          provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { data, _ in
            defer { group.leave() }
            let idx = nextIndex()
            if let url = Self.extractURL(from: data) {
              if let entry = Self.copyFile(url, suggestedName: suggested, to: batchDir, index: idx) {
                appendFile(entry)
              }
            } else if let image = data as? UIImage,
                      let jpeg = image.jpegData(compressionQuality: 0.92)
            {
              let name = "image_\(idx).jpg"
              let dest = batchDir.appendingPathComponent(name)
              if (try? jpeg.write(to: dest)) != nil {
                appendFile([
                  "path": dest.path,
                  "name": name,
                  "mimeType": "image/jpeg",
                  "size": Int64(jpeg.count),
                ])
              }
            } else if let rawData = data as? Data {
              let name = "image_\(idx).jpg"
              let dest = batchDir.appendingPathComponent(name)
              if (try? rawData.write(to: dest)) != nil {
                appendFile([
                  "path": dest.path,
                  "name": name,
                  "mimeType": "image/jpeg",
                  "size": Int64(rawData.count),
                ])
              }
            }
          }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
          group.enter()
          provider.loadItem(forTypeIdentifier: UTType.movie.identifier, options: nil) { data, _ in
            defer { group.leave() }
            guard let url = Self.extractURL(from: data) else { return }
            if let entry = Self.copyFile(url, suggestedName: suggested, to: batchDir, index: nextIndex()) {
              appendFile(entry)
            }
          }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
          group.enter()
          provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { data, _ in
            defer { group.leave() }
            guard let url = Self.extractURL(from: data) else { return }
            if url.isFileURL {
              if let entry = Self.copyFile(url, suggestedName: suggested, to: batchDir, index: nextIndex()) {
                appendFile(entry)
              }
            } else {
              appendText(url.absoluteString)
            }
          }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
          group.enter()
          provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { data, _ in
            defer { group.leave() }
            if let str = data as? String {
              appendText(str)
            }
          }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.data.identifier) {
          group.enter()
          provider.loadItem(forTypeIdentifier: UTType.data.identifier, options: nil) { data, _ in
            defer { group.leave() }
            let idx = nextIndex()
            if let url = Self.extractURL(from: data) {
              if let entry = Self.copyFile(url, suggestedName: suggested, to: batchDir, index: idx) {
                appendFile(entry)
              }
            } else if let rawData = data as? Data {
              let detected = Self.detectFormat(from: rawData)
              let base = suggested.isEmpty ? "shared_\(idx)" : suggested
              let name = base.contains(".") ? base : "\(base).\(detected.ext)"
              let dest = batchDir.appendingPathComponent(name)
              if (try? rawData.write(to: dest)) != nil {
                appendFile([
                  "path": dest.path,
                  "name": name,
                  "mimeType": detected.mime,
                  "size": Int64(rawData.count),
                ])
              }
            }
          }
        }
      }
    }

    group.notify(queue: .main) { [weak self] in
      guard let self = self else { return }
      let joinedText = sharedTexts.joined(separator: "\n")
      if !copiedFiles.isEmpty || !joinedText.isEmpty {
        let payload: [String: Any] = [
          "files": copiedFiles,
          "text": joinedText,
          "subject": "",
        ]
        if let jsonData = try? JSONSerialization.data(withJSONObject: payload),
           let defaults = UserDefaults(suiteName: self.appGroupId)
        {
          defaults.set(jsonData, forKey: self.payloadDefaultsKey)
          defaults.synchronize()
        }
        self.openHostApp()
      }
      self.finishExtension()
    }
  }

  private func openHostApp() {
    var responder: UIResponder? = self
    while let current = responder {
      if let application = current as? UIApplication {
        if #available(iOS 18.0, *) {
          application.open(hostSchemeURL, options: [:], completionHandler: nil)
        } else {
          application.perform(Selector(("openURL:")), with: hostSchemeURL)
        }
        return
      }
      responder = current.next
    }
  }

  private func finishExtension() {
    extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
  }

  private static func extractURL(from data: NSSecureCoding?) -> URL? {
    if let url = data as? URL { return url }
    if let str = data as? String { return URL(string: str) }
    if let raw = data as? Data { return URL(dataRepresentation: raw, relativeTo: nil) }
    return nil
  }

  private static func copyFile(_ url: URL, suggestedName: String, to dir: URL, index: Int) -> [String: Any]? {
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed { url.stopAccessingSecurityScopedResource() }
    }
    let fm = FileManager.default
    var rawName = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
    if !suggestedName.isEmpty {
      let urlExt = (rawName as NSString).pathExtension.lowercased()
      let sugExt = (suggestedName as NSString).pathExtension.lowercased()
      if rawName.isEmpty || urlExt == "zip" || urlExt == "bin" || urlExt.isEmpty {
        rawName = sugExt.isEmpty && !urlExt.isEmpty ? "\(suggestedName).\(urlExt)" : suggestedName
      }
    }
    var safeName = rawName.isEmpty ? "shared_\(index)" : rawName
    var dest = dir.appendingPathComponent(safeName)
    if fm.fileExists(atPath: dest.path) {
      dest = dir.appendingPathComponent("\(index)_\(safeName)")
    }
    do {
      try fm.copyItem(at: url, to: dest)
      // 微信在 iOS 上常将 Office 文档（docx/xlsx/pptx）或无后缀文件标成 .zip；
      // 按文件头/ZIP 内目录特征自动还原真实扩展名与 MIME。
      let lowerExt = dest.pathExtension.lowercased()
      if lowerExt.isEmpty || lowerExt == "zip" || lowerExt == "bin" || lowerExt == "dat" {
        if let headData = try? Data(contentsOf: dest, options: .mappedIfSafe) {
          let detected = detectFormat(from: headData)
          if detected.ext != "bin" && detected.ext != lowerExt {
            let stem = (safeName as NSString).deletingPathExtension
            let fixedName = "\(stem.isEmpty ? "shared_\(index)" : stem).\(detected.ext)"
            var fixedDest = dir.appendingPathComponent(fixedName)
            if fm.fileExists(atPath: fixedDest.path) {
              fixedDest = dir.appendingPathComponent("\(index)_\(fixedName)")
            }
            if (try? fm.moveItem(at: dest, to: fixedDest)) != nil {
              dest = fixedDest
              safeName = fixedName
            }
          }
        }
      }
      let attrs = try? fm.attributesOfItem(atPath: dest.path)
      let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
      let ext = dest.pathExtension
      let mime = (!ext.isEmpty ? UTType(filenameExtension: ext)?.preferredMIMEType : nil)
        ?? "application/octet-stream"
      return [
        "path": dest.path,
        "name": safeName,
        "mimeType": mime,
        "size": size,
      ]
    } catch {
      return nil
    }
  }

  /// 检测文件魔数与 Office Open XML（docx/xlsx/pptx）ZIP 内部标识，防止被误判为 .zip。
  private static func detectFormat(from data: Data) -> (ext: String, mime: String) {
    let bytes = [UInt8](data.prefix(16))
    if bytes.count >= 4 {
      // PDF: %PDF
      if bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46 {
        return ("pdf", "application/pdf")
      }
      // PNG
      if bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
        return ("png", "image/png")
      }
      // JPEG
      if bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
        return ("jpg", "image/jpeg")
      }
      // GIF: GIF87a / GIF89a
      if bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38 {
        return ("gif", "image/gif")
      }
      // WEBP: RIFF....WEBP
      if bytes.count >= 12 &&
         bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
         bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50
      {
        return ("webp", "image/webp")
      }
      // ZIP / OOXML (PK\x03\x04): 同时扫描文件头 64KB 与末尾 64KB（ZIP Central Directory 固定在文件末尾）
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
}
