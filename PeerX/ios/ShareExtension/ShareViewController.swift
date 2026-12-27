import UIKit
import UniformTypeIdentifiers
import UserNotifications

/// The "PeerX" entry in the share sheet of other apps. It does no sending: it
/// copies what was shared into the folder PeerX and this extension both can
/// read, then opens PeerX, which shows its own "Send to" screen. (An extension
/// is only allowed a small amount of memory and time, so the real work, such
/// as shrinking a video, happens in the app.)
final class ShareViewController: UIViewController {
    private let groupId = "group.com.mistyozai.peerx"
    private let maxBytes: Int64 = 100 * 1024 * 1024
    private let maxItems = 100
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        let label = UILabel()
        label.text = "Opening PeerX…"
        label.font = .preferredFont(forTextStyle: .headline)
        label.textColor = .secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        view.addSubview(label)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -16),
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 14),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if started { return }
        started = true
        process()
    }

    // MARK: - Reading what was shared

    private func process() {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId) else {
            finish(success: false)
            return
        }
        let id = UUID().uuidString
        let dir = container.appendingPathComponent("shared/\(id)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            finish(success: false)
            return
        }

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        var providers: [NSItemProvider] = []
        var fallbackText: [String] = []
        for item in items {
            providers.append(contentsOf: item.attachments ?? [])
            if let t = item.attributedContentText?.string, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                fallbackText.append(t)
            }
        }

        let lock = NSLock()
        let chosen = Array(providers.prefix(maxItems))
        var texts = [String?](repeating: nil, count: chosen.count)
        var files = [[String: Any]?](repeating: nil, count: chosen.count)
        let group = DispatchGroup()
        // A few at a time: a share extension has very little memory.
        let gate = DispatchSemaphore(value: 3)
        for _ in chosen { group.enter() }
        DispatchQueue.global(qos: .userInitiated).async {
            for (i, provider) in chosen.enumerated() {
                gate.wait()
                self.read(provider, into: dir) { text, file in
                    lock.lock()
                    texts[i] = text
                    files[i] = file
                    lock.unlock()
                    gate.signal()
                    group.leave()
                }
            }
        }

        group.notify(queue: .main) {
            var words = texts.compactMap { $0 }
            let found = files.compactMap { $0 }
            if words.isEmpty && found.isEmpty { words = fallbackText }
            let manifest: [String: Any] = [
                "id": id,
                "text": words.joined(separator: "\n"),
                "files": found,
            ]
            if let data = try? JSONSerialization.data(withJSONObject: manifest) {
                try? data.write(to: dir.appendingPathComponent("manifest.json"), options: .atomic)
                self.openApp()
            } else {
                self.finish(success: false)
            }
        }
    }

    /// Hands back either some text (a link or words) or a copied file.
    private func read(_ p: NSItemProvider, into dir: URL, done: @escaping (String?, [String: Any]?) -> Void) {
        let isFileURL = p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        // A link to a web page or a bit of text.
        if !isFileURL, p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            p.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                if let url = item as? URL { done(url.absoluteString, nil) }
                else if let s = item as? String { done(s, nil) }
                else { done(nil, nil) }
            }
            return
        }
        if !isFileURL, p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
           !p.hasItemConformingToTypeIdentifier(UTType.image.identifier),
           !p.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                if let s = item as? String { done(s, nil) }
                else if let u = item as? URL { done(u.absoluteString, nil) }
                else { done(nil, nil) }
            }
            return
        }
        // A photo, video or file.
        let type: String
        if p.hasItemConformingToTypeIdentifier(UTType.movie.identifier) { type = UTType.movie.identifier }
        else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) { type = UTType.image.identifier }
        else if let own = realFileType(of: p) { type = own }
        else if isFileURL { type = UTType.fileURL.identifier }
        else if p.hasItemConformingToTypeIdentifier(UTType.data.identifier) { type = UTType.data.identifier }
        else { done(nil, nil); return }

        // Asking for the "file URL" type gives back a tiny file that only holds
        // the link (about 200 bytes), not the file. So a shared file (a zip from
        // Files, say) is read through its link instead.
        if type == UTType.fileURL.identifier {
            copyThroughLink(p, into: dir, done: done)
            return
        }

        p.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
            guard let url = url else {
                // Not a file (for example a screenshot handed over as an image object).
                if type == UTType.image.identifier {
                    p.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
                        if let img = item as? UIImage, let data = img.pngData() {
                            let name = "image_\(Int(Date().timeIntervalSince1970)).png"
                            let target = dir.appendingPathComponent(name)
                            if (try? data.write(to: target)) != nil {
                                done(nil, ["path": target.path, "name": name, "mime": "image/png", "size": data.count])
                                return
                            }
                        }
                        done(nil, nil)
                    }
                } else if isFileURL {
                    self.copyThroughLink(p, into: dir, done: done)
                } else {
                    done(nil, nil)
                }
                return
            }
            // The system deletes this file as soon as this block returns, so copy it now.
            if let file = self.copyIn(url, suggested: p.suggestedName, dir: dir) {
                done(nil, file)
            } else if isFileURL {
                self.copyThroughLink(p, into: dir, done: done)
            } else {
                done(nil, nil)
            }
        }
    }

    /// The most specific type of the shared thing that is the file itself (a
    /// zip, a PDF, a document), never a link to it.
    private func realFileType(of p: NSItemProvider) -> String? {
        for id in p.registeredTypeIdentifiers {
            if id == UTType.fileURL.identifier || id == UTType.url.identifier { continue }
            guard let t = UTType(id), t.conforms(to: .data), !t.conforms(to: .url) else { continue }
            return id
        }
        return nil
    }

    /// Reads a shared file through its link: the file is opened where it is,
    /// with the access the share gives, and copied.
    private func copyThroughLink(_ p: NSItemProvider, into dir: URL, done: @escaping (String?, [String: Any]?) -> Void) {
        p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var link: URL?
            if let u = item as? URL { link = u }
            else if let d = item as? Data { link = URL(dataRepresentation: d, relativeTo: nil) }
            else if let s = item as? String { link = URL(string: s) }
            guard let url = link, url.isFileURL else { done(nil, nil); return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            // A file in iCloud may need fetching first.
            var coordError: NSError?
            var result: [String: Any]?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readable in
                result = self.copyIn(readable, suggested: p.suggestedName ?? url.lastPathComponent, dir: dir)
            }
            done(nil, result)
        }
    }

    /// Copies a file into the share folder. Nothing is returned if it fails.
    private func copyIn(_ url: URL, suggested: String?, dir: URL) -> [String: Any]? {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0
        let name = cleanName(suggested.map { name in
            url.pathExtension.isEmpty || name.lowercased().hasSuffix("." + url.pathExtension.lowercased()) ? name : name + "." + url.pathExtension
        } ?? url.lastPathComponent)
        let ext = (name as NSString).pathExtension
        let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
        if Int64(size) > maxBytes {
            return ["path": "", "name": name, "mime": mime, "size": size, "big": true]
        }
        let target = dir.appendingPathComponent("\((try? FileManager.default.contentsOfDirectory(atPath: dir.path).count) ?? 0)_\(name)")
        do {
            try FileManager.default.copyItem(at: url, to: target)
            let copied = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? size
            return ["path": target.path, "name": name, "mime": mime, "size": copied]
        } catch {
            return nil
        }
    }

    private func cleanName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = s.components(separatedBy: bad).joined(separator: "_")
        let trimmed = String(cleaned.prefix(120))
        return trimmed.isEmpty ? "file" : trimmed
    }

    // MARK: - Opening PeerX

    private func openApp() {
        guard let url = URL(string: "peerx://share") else { finish(success: false); return }
        var responder: UIResponder? = self
        while let r = responder {
            if let app = r as? UIApplication {
                if #available(iOS 18.0, *) {
                    app.open(url, options: [:]) { ok in
                        DispatchQueue.main.async {
                            if !ok { self.remind() }
                            self.finish(success: true)
                        }
                    }
                } else {
                    _ = app.perform(sel_registerName("openURL:"), with: url)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.finish(success: true) }
                }
                return
            }
            responder = r.next
        }
        // No way to open the app from here: leave a reminder instead.
        remind()
        finish(success: true)
    }

    /// If PeerX could not be opened for us, a notification takes the person there.
    private func remind() {
        let content = UNMutableNotificationContent()
        content.title = "PeerX"
        content.body = "Tap to finish sharing"
        content.sound = .default
        let req = UNNotificationRequest(identifier: "peerx-share", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    private func finish(success: Bool) {
        if success {
            extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
        } else {
            extensionContext?.cancelRequest(withError: NSError(domain: "PeerXShare", code: 1))
        }
    }
}
