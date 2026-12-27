import FileProvider
import Foundation
import QuickLookThumbnailing
import UIKit
import UniformTypeIdentifiers

// PeerX Cloud in the Files app. Folders and files are listed from the
// server and opened on this phone. Shared folders are left to the app.

// MARK: - Items

final class CloudItem: NSObject, NSFileProviderItem {
    let itemIdentifier: NSFileProviderItemIdentifier
    let parentItemIdentifier: NSFileProviderItemIdentifier
    let filename: String
    let contentType: UTType
    let documentSize: NSNumber?
    let creationDate: Date?
    let contentModificationDate: Date?
    let itemVersion: NSFileProviderItemVersion
    let capabilities: NSFileProviderItemCapabilities

    init(id: NSFileProviderItemIdentifier, parent: NSFileProviderItemIdentifier, name: String, folder: Bool, size: Int, added: Int, contentVersion: String, metaVersion: String) {
        itemIdentifier = id
        parentItemIdentifier = parent
        filename = name.isEmpty ? "Untitled" : name
        contentType = folder ? .folder : (UTType(filenameExtension: (name as NSString).pathExtension) ?? .data)
        documentSize = folder ? nil : NSNumber(value: size)
        let date = Date(timeIntervalSince1970: Double(added) / 1000)
        creationDate = date
        contentModificationDate = date
        itemVersion = NSFileProviderItemVersion(contentVersion: Data(contentVersion.utf8), metadataVersion: Data(metaVersion.utf8))
        capabilities = folder
            ? [.allowsReading, .allowsContentEnumerating, .allowsAddingSubItems, .allowsRenaming, .allowsReparenting, .allowsDeleting]
            : [.allowsReading, .allowsWriting, .allowsRenaming, .allowsReparenting, .allowsDeleting]
    }

    static func root() -> CloudItem {
        CloudItem(id: .rootContainer, parent: .rootContainer, name: "PeerX Cloud", folder: true, size: 0, added: 0, contentVersion: "root", metaVersion: "root")
    }
}

// MARK: - The listing, and the ids Files knows things by

/// Files keeps an item's identifier for life, but replacing a file's
/// contents makes a new file on the server. So Files sees a stable id, and
/// a small map (kept with the extension) says which server file it is now.
actor CloudState {
    static let shared = CloudState()

    private var client: CloudClient?
    private var clientSeed: Data?
    private(set) var entries: [String: CloudEntry] = [:] // by server id
    private var lastList = Date.distantPast
    private var aliases: [String: String] = [:] // Files id -> server id
    private var loadedAliases = false

    private var dir: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.mistyozai.peerx") ?? FileManager.default.temporaryDirectory
        let d = base.appendingPathComponent("cloud_files", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func api() throws -> CloudClient {
        guard let acc = SharedCloudAccount.load() else {
            client = nil
            throw NSFileProviderError(.notAuthenticated)
        }
        if let c = client, clientSeed == acc.seed, c.base == acc.base || c.base + "/" == acc.base { return c }
        let c = CloudClient(base: acc.base, keys: try CloudKeys(seed: acc.seed))
        client = c
        clientSeed = acc.seed
        entries = [:]
        lastList = .distantPast
        return c
    }

    // Aliases

    private func loadAliases() {
        if loadedAliases { return }
        loadedAliases = true
        if let d = try? Data(contentsOf: dir.appendingPathComponent("aliases.json")),
           let m = try? JSONSerialization.jsonObject(with: d) as? [String: String] { aliases = m }
    }

    private func saveAliases() {
        if let d = try? JSONSerialization.data(withJSONObject: aliases) { try? d.write(to: dir.appendingPathComponent("aliases.json"), options: .atomic) }
    }

    func serverId(_ id: NSFileProviderItemIdentifier) -> String {
        loadAliases()
        if id == .rootContainer { return "" }
        return aliases[id.rawValue] ?? id.rawValue
    }

    func filesId(_ server: String) -> NSFileProviderItemIdentifier {
        loadAliases()
        if server.isEmpty { return .rootContainer }
        if let k = aliases.first(where: { $0.value == server })?.key { return NSFileProviderItemIdentifier(k) }
        return NSFileProviderItemIdentifier(server)
    }

    func setAlias(_ filesId: NSFileProviderItemIdentifier, server: String) {
        loadAliases()
        if filesId.rawValue == server { aliases.removeValue(forKey: filesId.rawValue) } else { aliases[filesId.rawValue] = server }
        saveAliases()
    }

    // Listing

    /// The server's list, at most a few seconds old unless [fresh].
    func refresh(fresh: Bool = false) async throws -> [String: CloudEntry] {
        let c = try api()
        if !fresh, Date().timeIntervalSince(lastList) < 3, !entries.isEmpty { return entries }
        let l = try await c.list()
        var m: [String: CloudEntry] = [:]
        for e in l.entries where e.done && !e.meta.isShared { m[e.id] = e }
        entries = m
        lastList = Date()
        // Aliases for files that are gone are dropped.
        loadAliases()
        let before = aliases.count
        aliases = aliases.filter { m[$0.value] != nil }
        if aliases.count != before { saveAliases() }
        return m
    }

    func forget(_ server: String) { entries.removeValue(forKey: server) }
    func remember(_ e: CloudEntry) { entries[e.id] = e }

    func item(_ e: CloudEntry) -> CloudItem {
        let folders = Set(entries.values.filter { $0.meta.isFolder }.map { $0.id })
        let parentServer = folders.contains(e.meta.folder) ? e.meta.folder : ""
        return CloudItem(
            id: filesId(e.id),
            parent: filesId(parentServer),
            name: e.meta.name,
            folder: e.meta.isFolder,
            size: e.meta.size,
            added: e.meta.added,
            contentVersion: e.id,
            metaVersion: "\(e.meta.name)|\(e.meta.folder)|\(e.meta.preview == nil ? 0 : 1)"
        )
    }

    /// What is inside a folder ('' for the top). Files in a folder that is
    /// gone show at the top, like in the app.
    func children(of folder: String) -> [CloudEntry] {
        let folders = Set(entries.values.filter { $0.meta.isFolder }.map { $0.id })
        return entries.values.filter { e in
            e.meta.folder == folder || (folder.isEmpty && !e.meta.folder.isEmpty && !folders.contains(e.meta.folder))
        }
    }

    /// The working set's last picture, to tell Files what changed.
    func snapshot() -> [String: String] {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("snapshot.json")),
              let m = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return [:] }
        return m
    }

    func saveSnapshot(_ m: [String: String]) {
        if let d = try? JSONSerialization.data(withJSONObject: m) { try? d.write(to: dir.appendingPathComponent("snapshot.json"), options: .atomic) }
    }
}

private func providerError(_ e: Error) -> Error {
    if e is NSFileProviderError { return e }
    switch e {
    case CloudFailure.notLoggedIn: return NSFileProviderError(.notAuthenticated)
    case CloudFailure.offline: return NSFileProviderError(.serverUnreachable)
    case CloudFailure.server(let s, _) where s == 401: return NSFileProviderError(.notAuthenticated)
    case CloudFailure.server(let s, _) where s == 403 || s == 507: return NSFileProviderError(.insufficientQuota)
    case CloudFailure.server(404, _): return NSFileProviderError(.noSuchItem)
    default: return NSFileProviderError(.serverUnreachable)
    }
}

/// A small JPEG of a file (about 240 px, under 48 KB), the same kind the app
/// makes, so a file added from Files shows a picture in PeerX too.
private func makePreview(_ url: URL) async -> Data? {
    let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 240, height: 240), scale: 1, representationTypes: .thumbnail)
    guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) else { return nil }
    for q in [0.6, 0.45, 0.3] as [CGFloat] {
        if let d = rep.uiImage.jpegData(compressionQuality: q), d.count <= 48 * 1024 { return d }
    }
    return nil
}

private func mimeOf(_ name: String) -> String {
    UTType(filenameExtension: (name as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
}

// MARK: - The extension

final class FileProviderExtension: NSObject, NSFileProviderReplicatedExtension, NSFileProviderThumbnailing {
    let domain: NSFileProviderDomain
    private let state = CloudState.shared

    required init(domain: NSFileProviderDomain) {
        self.domain = domain
        super.init()
    }

    func invalidate() {}

    func item(for identifier: NSFileProviderItemIdentifier, request: NSFileProviderRequest, completionHandler: @escaping (NSFileProviderItem?, Error?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        Task {
            if identifier == .rootContainer {
                completionHandler(CloudItem.root(), nil)
                return
            }
            if identifier == .trashContainer || identifier == .workingSet {
                completionHandler(nil, NSFileProviderError(.noSuchItem))
                return
            }
            do {
                let server = await state.serverId(identifier)
                var e = await state.entries[server]
                if e == nil { e = try await state.refresh(fresh: true)[server] }
                guard let entry = e else { throw NSFileProviderError(.noSuchItem) }
                completionHandler(await state.item(entry), nil)
            } catch {
                completionHandler(nil, providerError(error))
            }
            progress.completedUnitCount = 1
        }
        return progress
    }

    func fetchContents(for itemIdentifier: NSFileProviderItemIdentifier, version requestedVersion: NSFileProviderItemVersion?, request: NSFileProviderRequest, completionHandler: @escaping (URL?, NSFileProviderItem?, Error?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 100)
        Task {
            do {
                let server = await state.serverId(itemIdentifier)
                var e = await state.entries[server]
                if e == nil { e = try await state.refresh(fresh: true)[server] }
                guard let entry = e, !entry.meta.isFolder else { throw NSFileProviderError(.noSuchItem) }
                let api = try await state.api()
                guard let tmpDir = try? NSFileProviderManager(for: domain)?.temporaryDirectoryURL() else { throw NSFileProviderError(.serverUnreachable) }
                let out = tmpDir.appendingPathComponent(UUID().uuidString)
                do {
                    try await api.download(entry, to: out, progress: progress)
                } catch {
                    try? FileManager.default.removeItem(at: out)
                    throw error
                }
                completionHandler(out, await state.item(entry), nil)
            } catch {
                completionHandler(nil, nil, providerError(error))
            }
        }
        return progress
    }

    func createItem(basedOn itemTemplate: NSFileProviderItem, fields: NSFileProviderItemFields, contents url: URL?, options: NSFileProviderCreateItemOptions = [], request: NSFileProviderRequest, completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, Error?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 100)
        Task {
            do {
                let api = try await state.api()
                let parent = await state.serverId(itemTemplate.parentItemIdentifier)
                let name = itemTemplate.filename
                if itemTemplate.contentType == .folder {
                    let meta = CloudMeta.folder(name: name, parent: parent)
                    let id = try await api.newFile(size: 0, chunks: 0, meta: meta)
                    let entry = CloudEntry(id: id, size: 0, chunks: 0, at: Int(Date().timeIntervalSince1970 * 1000), done: true, meta: meta)
                    await state.remember(entry)
                    completionHandler(await state.item(entry), [], false, nil)
                    return
                }
                guard let source = url else {
                    // A link or something with no contents: not kept.
                    throw NSFileProviderError(.noSuchItem)
                }
                let preview = await makePreview(source)
                let up = try await api.upload(source, name: name, mime: mimeOf(name), folder: parent, preview: preview, progress: progress)
                let entry = CloudEntry(id: up.id, size: up.size, chunks: up.chunks, at: Int(Date().timeIntervalSince1970 * 1000), done: true, meta: up.meta)
                await state.remember(entry)
                completionHandler(await state.item(entry), [], false, nil)
            } catch {
                completionHandler(nil, [], false, providerError(error))
            }
        }
        return progress
    }

    func modifyItem(_ item: NSFileProviderItem, baseVersion version: NSFileProviderItemVersion, changedFields: NSFileProviderItemFields, contents newContents: URL?, options: NSFileProviderModifyItemOptions = [], request: NSFileProviderRequest, completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, Error?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 100)
        Task {
            do {
                let api = try await state.api()
                let server = await state.serverId(item.itemIdentifier)
                var e = await state.entries[server]
                if e == nil { e = try await state.refresh(fresh: true)[server] }
                guard var entry = e else { throw NSFileProviderError(.noSuchItem) }
                var meta = entry.meta

                // New contents: a new file on the server, the old one goes.
                if changedFields.contains(.contents), let url = newContents, !meta.isFolder {
                    let preview = await makePreview(url)
                    let up = try await api.upload(url, name: item.filename, mime: mimeOf(item.filename), folder: meta.folder, preview: preview, progress: progress)
                    try? await api.delete(entry.id)
                    await state.forget(entry.id)
                    await state.setAlias(item.itemIdentifier, server: up.id)
                    entry = CloudEntry(id: up.id, size: up.size, chunks: up.chunks, at: Int(Date().timeIntervalSince1970 * 1000), done: true, meta: up.meta)
                    meta = up.meta
                }

                var metaChanged = false
                if changedFields.contains(.filename), item.filename != meta.name {
                    meta.json["n"] = item.filename
                    metaChanged = true
                }
                if changedFields.contains(.parentItemIdentifier) {
                    let parent = await state.serverId(item.parentItemIdentifier)
                    // Never into itself.
                    if parent != entry.id, parent != meta.folder {
                        meta.json["f"] = parent
                        metaChanged = true
                    }
                }
                if metaChanged {
                    try await api.setMeta(entry.id, meta)
                    entry = CloudEntry(id: entry.id, size: entry.size, chunks: entry.chunks, at: entry.at, done: true, meta: meta)
                }
                await state.remember(entry)
                completionHandler(await state.item(entry), [], false, nil)
            } catch {
                completionHandler(nil, [], false, providerError(error))
            }
        }
        return progress
    }

    func deleteItem(identifier: NSFileProviderItemIdentifier, baseVersion version: NSFileProviderItemVersion, options: NSFileProviderDeleteItemOptions = [], request: NSFileProviderRequest, completionHandler: @escaping (Error?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        Task {
            do {
                let api = try await state.api()
                let server = await state.serverId(identifier)
                let all = try await state.refresh(fresh: true)
                guard let root = all[server] else {
                    completionHandler(nil) // already gone
                    return
                }
                // A folder takes everything in it along.
                var doomed = [root.id]
                var i = 0
                while i < doomed.count {
                    let id = doomed[i]
                    doomed.append(contentsOf: all.values.filter { $0.meta.folder == id && $0.id != id }.map { $0.id })
                    i += 1
                    if doomed.count > 100_000 { break }
                }
                if root.meta.isFolder, doomed.count > 1, !options.contains(.recursive) {
                    throw NSFileProviderError(.directoryNotEmpty)
                }
                for id in doomed.reversed() {
                    try await api.delete(id)
                    await state.forget(id)
                }
                completionHandler(nil)
            } catch {
                completionHandler(providerError(error))
            }
            progress.completedUnitCount = 1
        }
        return progress
    }

    /// Thumbnails for Files: the small picture kept with each file, so
    /// nothing has to be downloaded to show them.
    func fetchThumbnails(for itemIdentifiers: [NSFileProviderItemIdentifier], requestedSize size: CGSize, perThumbnailCompletionHandler: @escaping (NSFileProviderItemIdentifier, Data?, Error?) -> Void, completionHandler: @escaping (Error?) -> Void) -> Progress {
        let progress = Progress(totalUnitCount: Int64(itemIdentifiers.count))
        Task {
            var all = await state.entries
            if all.isEmpty { all = (try? await state.refresh()) ?? [:] }
            for id in itemIdentifiers {
                let server = await state.serverId(id)
                perThumbnailCompletionHandler(id, all[server]?.meta.preview, nil)
                progress.completedUnitCount += 1
            }
            completionHandler(nil)
        }
        return progress
    }

    func enumerator(for containerItemIdentifier: NSFileProviderItemIdentifier, request: NSFileProviderRequest) throws -> NSFileProviderEnumerator {
        if containerItemIdentifier == .trashContainer { throw NSFileProviderError(.noSuchItem) }
        guard SharedCloudAccount.load() != nil else { throw NSFileProviderError(.notAuthenticated) }
        return CloudEnumerator(container: containerItemIdentifier, state: state)
    }
}

// MARK: - Listing for Files

final class CloudEnumerator: NSObject, NSFileProviderEnumerator {
    let container: NSFileProviderItemIdentifier
    let state: CloudState

    init(container: NSFileProviderItemIdentifier, state: CloudState) {
        self.container = container
        self.state = state
    }

    func invalidate() {}

    func enumerateItems(for observer: NSFileProviderEnumerationObserver, startingAt page: NSFileProviderPage) {
        Task {
            do {
                _ = try await state.refresh(fresh: true)
                let list: [CloudEntry]
                if container == .workingSet {
                    list = Array(await state.entries.values)
                } else {
                    let folder = await state.serverId(container)
                    list = await state.children(of: folder)
                }
                var items: [NSFileProviderItem] = []
                var picture: [String: String] = [:]
                for e in list {
                    let item = await state.item(e)
                    items.append(item)
                    picture[item.itemIdentifier.rawValue] = "\(e.id)|\(e.meta.name)|\(e.meta.folder)|\(e.meta.preview == nil ? 0 : 1)"
                }
                if container == .workingSet { await state.saveSnapshot(picture) }
                observer.didEnumerate(items)
                observer.finishEnumerating(upTo: nil)
            } catch {
                observer.finishEnumeratingWithError(providerError(error))
            }
        }
    }

    /// What changed since the last look: everything new or different, and
    /// what is gone. Worked out against a picture kept with the extension.
    func enumerateChanges(for observer: NSFileProviderChangeObserver, from anchor: NSFileProviderSyncAnchor) {
        Task {
            guard container == .workingSet else {
                observer.finishEnumeratingChanges(upTo: anchor, moreComing: false)
                return
            }
            do {
                let all = try await state.refresh(fresh: true)
                let before = await state.snapshot()
                var now: [String: String] = [:]
                var updated: [NSFileProviderItem] = []
                for e in all.values {
                    let item = await state.item(e)
                    let v = "\(e.id)|\(e.meta.name)|\(e.meta.folder)|\(e.meta.preview == nil ? 0 : 1)"
                    now[item.itemIdentifier.rawValue] = v
                    if before[item.itemIdentifier.rawValue] != v { updated.append(item) }
                }
                let gone = before.keys.filter { now[$0] == nil }.map { NSFileProviderItemIdentifier($0) }
                if !updated.isEmpty { observer.didUpdate(updated) }
                if !gone.isEmpty { observer.didDeleteItems(withIdentifiers: gone) }
                await state.saveSnapshot(now)
                observer.finishEnumeratingChanges(upTo: CloudEnumerator.anchor(now), moreComing: false)
            } catch {
                observer.finishEnumeratingWithError(providerError(error))
            }
        }
    }

    func currentSyncAnchor(completionHandler: @escaping (NSFileProviderSyncAnchor?) -> Void) {
        Task {
            completionHandler(CloudEnumerator.anchor(await state.snapshot()))
        }
    }

    static func anchor(_ m: [String: String]) -> NSFileProviderSyncAnchor {
        let joined = m.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
        var h: UInt64 = 1469598103934665603
        for b in joined.utf8 {
            h ^= UInt64(b)
            h = h &* 1099511628211
        }
        return NSFileProviderSyncAnchor(withUnsafeBytes(of: h.bigEndian) { Data($0) })
    }
}
