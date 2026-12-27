import CryptoKit
import Foundation

// PeerX Cloud, as the Files app sees it. Everything here matches the app's
// own code byte for byte (lib/core/cloud/cloud_keys.dart, cloud_crypto.dart
// and cloud_api.dart) and the server (PeerX-relay/src/cloud.ts). Files are
// encrypted and decrypted on this phone; the server only ever holds sealed
// pieces and sealed names.

let cloudChunk = 4 * 1024 * 1024
let cloudOverhead = 28

/// How many pieces a file of [plain] bytes makes, and their total size.
func cloudLayout(_ plain: Int) -> (chunks: Int, size: Int) {
    let chunks = plain == 0 ? 1 : (plain + cloudChunk - 1) / cloudChunk
    return (chunks, plain + chunks * cloudOverhead)
}

enum CloudFailure: Error {
    case notLoggedIn
    case server(Int, String)
    case badData
    case offline
}

// MARK: - The account key

/// The account, from the 32-byte secret the app shares through the keychain.
struct CloudKeys {
    let id: String
    let sign: Curve25519.Signing.PrivateKey
    let files: SymmetricKey
    let publicKey: String

    init(seed: Data) throws {
        guard seed.count == 32 else { throw CloudFailure.badData }
        let salt = Data("peerx-cloud".utf8)
        func derive(_ info: String) -> Data {
            let k = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: seed), salt: salt, info: Data(info.utf8), outputByteCount: 32)
            return k.withUnsafeBytes { Data($0) }
        }
        sign = try Curve25519.Signing.PrivateKey(rawRepresentation: derive("sign"))
        files = SymmetricKey(data: derive("files"))
        let pub = sign.publicKey.rawRepresentation
        publicKey = pub.base64EncodedString()
        id = "PeerX-" + SHA256.hash(data: pub).prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    func signed(_ text: String) throws -> String {
        try sign.signature(for: Data(text.utf8)).base64EncodedString()
    }
}

// MARK: - Sealing

enum CloudCrypto {
    /// nonce(12) | ciphertext | tag(16), AES-256-GCM.
    static func seal(_ key: SymmetricKey, _ plain: Data) throws -> Data {
        guard let combined = try AES.GCM.seal(plain, using: key).combined else { throw CloudFailure.badData }
        return combined
    }

    static func open(_ key: SymmetricKey, _ blob: Data) throws -> Data {
        guard blob.count >= cloudOverhead else { throw CloudFailure.badData }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: blob), using: key)
    }
}

// MARK: - A file's sealed details

/// What a file's meta holds. The whole JSON is kept, so renaming or moving
/// changes only the name or folder and loses nothing the app put there.
struct CloudMeta {
    var json: [String: Any]

    var isFolder: Bool { (json["kind"] as? String) == "folder" }
    var name: String { json["n"] as? String ?? "" }
    var mime: String { json["m"] as? String ?? "" }
    var size: Int { (json["s"] as? NSNumber)?.intValue ?? 0 }
    var folder: String { json["f"] as? String ?? "" }
    var added: Int { (json["t"] as? NSNumber)?.intValue ?? 0 }
    var isShared: Bool { !((json["sh"] as? String) ?? "").isEmpty }
    var key: SymmetricKey? {
        guard let s = json["k"] as? String, let d = Data(base64Encoded: s), d.count == 32 else { return nil }
        return SymmetricKey(data: d)
    }

    static func file(name: String, mime: String, size: Int, folder: String, key: Data, preview: Data? = nil) -> CloudMeta {
        var j: [String: Any] = ["v": 1, "kind": "file", "n": name, "m": mime, "s": size, "f": folder, "t": Int(Date().timeIntervalSince1970 * 1000), "k": key.base64EncodedString()]
        if let p = preview { j["p"] = p.base64EncodedString() }
        return CloudMeta(json: j)
    }

    /// The small picture the app shows (a JPEG of about 240 px), if any.
    var preview: Data? {
        guard let s = json["p"] as? String else { return nil }
        return Data(base64Encoded: s)
    }

    static func folder(name: String, parent: String) -> CloudMeta {
        CloudMeta(json: ["v": 1, "kind": "folder", "n": name, "m": "", "s": 0, "f": parent, "t": Int(Date().timeIntervalSince1970 * 1000)])
    }

    func sealed(_ filesKey: SymmetricKey) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: json)
        return try CloudCrypto.seal(filesKey, data).base64EncodedString()
    }

    static func open(_ filesKey: SymmetricKey, _ sealed: String) -> CloudMeta? {
        guard let blob = Data(base64Encoded: sealed),
              let plain = try? CloudCrypto.open(filesKey, blob),
              let j = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              j["n"] is String else { return nil }
        let m = CloudMeta(json: j)
        if !m.isFolder && m.key == nil { return nil }
        return m
    }
}

/// One entry of the server's list, opened.
struct CloudEntry {
    let id: String
    let size: Int
    let chunks: Int
    let at: Int
    let done: Bool
    let meta: CloudMeta
}

// MARK: - Talking to the server

final class CloudClient {
    let base: String
    let keys: CloudKeys
    private var token: String?
    private let session: URLSession

    init(base: String, keys: CloudKeys) {
        self.base = base.hasSuffix("/") ? String(base.dropLast()) : base
        self.keys = keys
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 600
        session = URLSession(configuration: cfg)
    }

    private func send(_ method: String, _ path: String, json: [String: Any]? = nil, body: Data? = nil, auth: Bool) async throws -> Data {
        guard let url = URL(string: base + path) else { throw CloudFailure.badData }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if auth, let t = token { req.setValue("Bearer \(t)", forHTTPHeaderField: "authorization") }
        if let j = json {
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try JSONSerialization.data(withJSONObject: j)
        } else if let b = body {
            req.setValue("application/octet-stream", forHTTPHeaderField: "content-type")
            req.httpBody = b
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw CloudFailure.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return data }
        let message = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String ?? "The server had a problem"
        throw CloudFailure.server(status, message)
    }

    private func object(_ data: Data) throws -> [String: Any] {
        guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CloudFailure.badData }
        return j
    }

    func login() async throws {
        let ch = try object(try await send("POST", "/cloud/challenge", json: ["id": keys.id], auth: false))
        let nonce = ch["nonce"] as? String ?? ""
        let sig = try keys.signed("peerx-cloud-login|\(keys.id)|\(nonce)")
        let j = try object(try await send("POST", "/cloud/login", json: ["id": keys.id, "nonce": nonce, "sig": sig], auth: false))
        token = j["token"] as? String
    }

    /// Runs [fn] signed in, logging in first or again when the pass ran out.
    private func authed<T>(_ fn: () async throws -> T) async throws -> T {
        if token == nil { try await login() }
        do {
            return try await fn()
        } catch CloudFailure.server(401, _) {
            try await login()
            return try await fn()
        }
    }

    /// Everything in the account: finished files and folders, opened.
    func list() async throws -> (entries: [CloudEntry], quota: Int, used: Int) {
        try await authed {
            let j = try object(try await send("GET", "/cloud/files", auth: true))
            var out: [CloudEntry] = []
            for case let f as [String: Any] in (j["files"] as? [Any] ?? []) {
                guard let id = f["id"] as? String, let sealed = f["meta"] as? String,
                      let meta = CloudMeta.open(keys.files, sealed) else { continue }
                out.append(CloudEntry(
                    id: id,
                    size: (f["size"] as? NSNumber)?.intValue ?? 0,
                    chunks: (f["chunks"] as? NSNumber)?.intValue ?? 0,
                    at: (f["at"] as? NSNumber)?.intValue ?? 0,
                    done: (f["done"] as? Bool) ?? false,
                    meta: meta
                ))
            }
            return (out, (j["quota"] as? NSNumber)?.intValue ?? 0, (j["used"] as? NSNumber)?.intValue ?? 0)
        }
    }

    func newFile(size: Int, chunks: Int, meta: CloudMeta) async throws -> String {
        let sealed = try meta.sealed(keys.files)
        return try await authed {
            let j = try object(try await send("POST", "/cloud/files", json: ["size": size, "chunks": chunks, "meta": sealed], auth: true))
            guard let id = j["id"] as? String else { throw CloudFailure.badData }
            return id
        }
    }

    func putPiece(_ id: String, _ index: Int, _ bytes: Data) async throws {
        _ = try await authed { try await send("PUT", "/cloud/files/\(id)/c/\(index)", body: bytes, auth: true) }
    }

    func getPiece(_ id: String, _ index: Int) async throws -> Data {
        try await authed { try await send("GET", "/cloud/files/\(id)/c/\(index)", auth: true) }
    }

    func finish(_ id: String) async throws {
        _ = try await authed { try await send("POST", "/cloud/files/\(id)/done", json: [:], auth: true) }
    }

    func setMeta(_ id: String, _ meta: CloudMeta) async throws {
        let sealed = try meta.sealed(keys.files)
        _ = try await authed { try await send("POST", "/cloud/files/\(id)/meta", json: ["meta": sealed], auth: true) }
    }

    func delete(_ id: String) async throws {
        do {
            _ = try await authed { try await send("POST", "/cloud/files/\(id)/delete", json: [:], auth: true) }
        } catch CloudFailure.server(404, _) {
            // Already gone.
        }
    }

    /// Uploads the file at [url]: sealed piece by piece, so even a big file
    /// never sits in memory whole. Returns the new file's id.
    func upload(_ url: URL, name: String, mime: String, folder: String, preview: Data? = nil, progress: Progress?) async throws -> (id: String, meta: CloudMeta, size: Int, chunks: Int) {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let plainSize = (attrs[.size] as? NSNumber)?.intValue ?? 0
        let layout = cloudLayout(plainSize)
        var keyBytes = Data(count: 32)
        let ok = keyBytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        guard ok == errSecSuccess else { throw CloudFailure.badData }
        let fileKey = SymmetricKey(data: keyBytes)
        let meta = CloudMeta.file(name: name, mime: mime, size: plainSize, folder: folder, key: keyBytes, preview: preview)
        let id = try await newFile(size: layout.size, chunks: layout.chunks, meta: meta)
        progress?.totalUnitCount = Int64(layout.chunks)
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            for i in 0..<layout.chunks {
                try handle.seek(toOffset: UInt64(i * cloudChunk))
                let plain = try handle.read(upToCount: cloudChunk) ?? Data()
                let piece = try CloudCrypto.seal(fileKey, plain)
                try await retry { try await self.putPiece(id, i, piece) }
                progress?.completedUnitCount = Int64(i + 1)
            }
            try await retry { try await self.finish(id) }
        } catch {
            // Don't leave half a file holding space.
            try? await delete(id)
            throw error
        }
        return (id, meta, layout.size, layout.chunks)
    }

    /// Downloads and opens a file into [to].
    func download(_ entry: CloudEntry, to: URL, progress: Progress?) async throws {
        guard let key = entry.meta.key else { throw CloudFailure.badData }
        FileManager.default.createFile(atPath: to.path, contents: nil)
        let out = try FileHandle(forWritingTo: to)
        defer { try? out.close() }
        progress?.totalUnitCount = Int64(max(entry.chunks, 1))
        var written = 0
        for i in 0..<entry.chunks {
            let blob = try await retry { try await self.getPiece(entry.id, i) }
            let plain = try CloudCrypto.open(key, blob)
            try out.write(contentsOf: plain)
            written += plain.count
            progress?.completedUnitCount = Int64(i + 1)
        }
        if written != entry.meta.size { throw CloudFailure.badData }
    }

    private func retry<T>(_ fn: () async throws -> T) async throws -> T {
        var wait: UInt64 = 1_000_000_000
        for n in 0..<3 {
            do {
                return try await fn()
            } catch CloudFailure.server(let s, let m) where s < 500 && s != 429 {
                throw CloudFailure.server(s, m)
            } catch {
                if n == 2 { throw error }
                try await Task.sleep(nanoseconds: wait)
                wait *= 2
            }
        }
        throw CloudFailure.offline
    }
}

// MARK: - The key, shared by the app

/// The app writes the account secret and server address into the keychain
/// group PeerX and its extensions share (lib/core/cloud/cloud_files_bridge.dart).
/// It never leaves the phone; logging out of Cloud in the app removes it.
enum SharedCloudAccount {
    static let accessGroup = "F8WG3W8WKS.com.mistyozai.peerx.shared"
    static let service = "peerx_shared"
    static let account = "cloud_files"

    static func load() -> (seed: Data, base: String)? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: accessGroup,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let s = j["seed"] as? String, let seed = Data(base64Encoded: s), seed.count == 32,
              let base = j["base"] as? String, !base.isEmpty else { return nil }
        return (seed, base)
    }
}
