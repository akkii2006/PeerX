import UserNotifications
import CryptoKit
import Security

/// Runs on the device just before iOS shows a message push. The push carries
/// the still-encrypted message; this decrypts it locally so the notification
/// can show who it's from and what they said. Nothing leaves the phone.
class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttempt: UNMutableNotificationContent?

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        self.contentHandler = contentHandler
        bestAttempt = request.content.mutableCopy() as? UNMutableNotificationContent

        guard let content = bestAttempt else {
            contentHandler(request.content)
            return
        }

        let info = request.content.userInfo
        // PeerX Mail: its own channel, apart from PeerX. Only a sealed
        // "who · what" comes; it's opened here with the Mail key.
        if (info["pxmail"] as? String) == "new" {
            MailPush.show(content, info: info, hide: SharedStore.load()?.hide == true)
            finish(content)
            return
        }
        // Lets the notification offer a "Reply" text box.
        if (info["msgType"] as? String) == "message" { content.categoryIdentifier = "peerx.message" }
        // A note to my PeerZ identity (its own ID and keys, apart from PeerX).
        if (info["msgType"] as? String) == "message",
           let store = SharedStore.load(), let pz = store.pz,
           let mine = pz.id, (info["to"] as? String) == mine {
            showPeerZ(content, info: info, pz: pz, hidden: store.hide == true)
            finish(content)
            return
        }

        // A real chat message is kept (still encrypted) so the chat has it the
        // moment the app opens, and the icon badge goes up by one.
        if let store = SharedStore.load(), Inbox.keep(info, store: store) {
            let chat = (info["sender"] as? String) ?? ""
            let muted = store.muted?[chat].map { $0 == -1 || Double($0) > Date().timeIntervalSince1970 * 1000 } ?? false
            if !muted { content.badge = NSNumber(value: Inbox.bumpBadge()) }
        }

        // With the app lock on, a notification says nothing about who or what.
        if (info["msgType"] as? String) == "message", SharedStore.load()?.hide == true {
            content.title = "PeerX"
            content.body = "New message"
            if let sender = info["sender"] as? String { content.threadIdentifier = sender }
            contentHandler(content)
            return
        }
        if (info["msgType"] as? String) == "message",
           let sender = info["sender"] as? String,
           let ciphertext = info["ciphertext"] as? String,
           let store = SharedStore.load(),
           let contact = store.contacts[sender],
           ["active", "saved", "hidden"].contains(contact.status),
           contact.pk != sender, // still a placeholder key
           let text = Crypto.decrypt(ciphertextB64: ciphertext, privB64: store.priv, peerPubB64: contact.pk),
           !text.hasPrefix("\u{1}peerx:") || isCallOffer(text) || controlAlert(text) != nil { // other signals are not chat messages
            let name = (contact.name?.isEmpty == false) ? contact.name! : String(sender.prefix(8)).uppercased()
            var chatId = sender
            if let alert = controlAlert(text) {
                // A payment answer, a nudge or a PeerX Split change.
                if let g = alert.groupId, let groupName = store.groups?[g]?.name {
                    chatId = g
                    content.title = groupName
                    content.body = "\(name): \(alert.body)"
                } else {
                    content.title = name
                    content.body = alert.body
                }
            } else if let group = groupMessage(text) {
                // A group message: titled with the group, "Name: text" inside.
                chatId = group.groupId
                content.title = store.groups?[group.groupId]?.name ?? "Group message"
                content.body = "\(name): \(displayText(group.text))"
            } else {
                content.title = name
                content.body = isCallOffer(text) ? "Incoming voice call" : displayText(text)
                // A PeerZ invite, with those turned off in PeerZ settings.
                if text.hasPrefix("\u{12}pzn:"), store.pz?.q?.contains("invite") == true || store.pz?.on == false || store.pz?.nt == false {
                    content.sound = nil
                    content.interruptionLevel = .passive
                }
            }
            content.threadIdentifier = chatId
            // The sound chosen for this person, else the app-wide one.
            let chosen = (store.contacts[sender]?.snd).flatMap { $0.isEmpty ? nil : $0 }
                ?? (store.groups?[chatId]?.snd).flatMap { $0.isEmpty ? nil : $0 }
                ?? store.snd ?? "default"
            if chosen == "none" { content.sound = nil }
            else if chosen != "default" { content.sound = UNNotificationSound(named: UNNotificationSoundName("snd_\(chosen).wav")) }
            // A muted chat still arrives (iOS can't drop a push here) but
            // without sound or a banner.
            if let until = store.muted?[chatId], until == -1 || Double(until) > Date().timeIntervalSince1970 * 1000 {
                content.sound = nil
                content.interruptionLevel = .passive
            }
        }

        finish(content)
    }

    private func showPeerZ(_ content: UNMutableNotificationContent, info: [AnyHashable: Any], pz: SharedStore.PZ, hidden: Bool) {
        content.title = "PeerZ"
        content.body = "New activity"
        content.categoryIdentifier = ""
        let tone = SharedStore.load()?.pzsnd ?? "peerz"
        if tone == "none" { content.sound = nil }
        else if tone == "default" { content.sound = .default }
        else { content.sound = UNNotificationSound(named: UNNotificationSoundName("snd_\(tone).wav")) }
        content.threadIdentifier = "peerz"
        let sender = (info["sender"] as? String) ?? ""
        let quiet = {
            content.sound = nil
            content.interruptionLevel = .passive
        }
        if pz.on == false || pz.nt == false || pz.b?.contains(sender) == true { quiet() }
        let known = pz.p?[sender]
        guard let priv = pz.priv,
              let cipher = info["ciphertext"] as? String,
              let key = (info["spk"] as? String) ?? known?.pk,
              let text = Crypto.decrypt(ciphertextB64: cipher, privB64: priv, peerPubB64: key),
              text.hasPrefix("\u{1}peerx:pz:"),
              let j = jsonOf(String(text.dropFirst(10))),
              j["k"] as? String == "al",
              let type = j["t"] as? String else { return }
        let about = (j["i"] as? String) ?? ""
        let name = (known?.n.isEmpty == false) ? known!.n : ((j["n"] as? String) ?? "Someone")
        content.threadIdentifier = "peerz-\(sender)"
        // Tapping it opens the right place (see AppDelegate).
        var user = content.userInfo
        user["pzk"] = type
        user["pzi"] = about
        user["pzf"] = sender
        content.userInfo = user
        if !hidden { content.body = pzAlertText(type, name: name, x: (j["x"] as? String) ?? "") }
        let post: String? = (type == "like" || type == "comment") ? about : nil
        if !pz.allows(sender, kind: pzAlertKind(type), post: post) { quiet() }
    }

    private var done = false
    private let lock = NSLock()

    /// Hands the notification to iOS, once.
    func finish(_ content: UNNotificationContent) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { contentHandler?(content) }
    }

    override func serviceExtensionTimeWillExpire() {
        // Out of time: deliver what we have rather than nothing.
        if let content = bestAttempt { finish(content) }
    }
}

func isCallOffer(_ text: String) -> Bool {
    return text.hasPrefix("\u{1}peerx:call:") && text.contains("\"a\":\"offer\"")
}

/// A group message travels as "\u{6}grp:{"g": group id, "id": message id, "t": text}".
func groupMessage(_ text: String) -> (groupId: String, text: String)? {
    let marker = "\u{6}grp:"
    guard text.hasPrefix(marker),
          let data = String(text.dropFirst(marker.count)).data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let g = json["g"] as? String, let t = json["t"] as? String else { return nil }
    return (g, t)
}

/// A reply travels as "<marker>{json}"; show only what the person wrote.
func displayText(_ text: String) -> String {
    if text.hasPrefix("\u{8}erase:") { return "Request to erase this chat" }
    if text.hasPrefix("\u{e}pay:") { return text.contains("\"k\":\"request\"") ? "Payment request" : "Payment" }
    if text.hasPrefix("\u{12}pzn:") { return "Invited you to PeerZ" }
    if text.hasPrefix("\u{15}loc:") {
        let j = jsonOf(String(text.dropFirst(5)))
        if (j?["l"] as? NSNumber)?.intValue == 1 { return "Sharing live location" }
        let n = (j?["n"] as? String) ?? ""
        return n.isEmpty ? "📍 Location" : "📍 \(String(n.prefix(60)))"
    }
    if text.hasPrefix("\u{12}pzfr:") { return "PeerZ friend request" }
    if text.hasPrefix("\u{16}cloud:") { return "☁️ Cloud Storage invite" }
    if text.hasPrefix("\u{17}watch:") {
        let ti = (jsonOf(String(text.dropFirst(7)))?["ti"] as? String) ?? ""
        return ti.isEmpty ? "Watch together" : "Watch together: \(String(ti.prefix(80)))"
    }
    if text.hasPrefix("\u{13}gm:") {
        let n = (jsonOf(String(text.dropFirst(4)))?["n"] as? String) ?? ""
        return n.isEmpty ? "Game invite" : "Wants to play \(String(n.prefix(30)))"
    }
    if text.hasPrefix("\u{13}qz:") {
        let h = (jsonOf(String(text.dropFirst(4)))?["h"] as? String) ?? ""
        return h.isEmpty ? "Sent a quiz" : "Quiz: \(String(h.prefix(60)))"
    }
    if text.hasPrefix("\u{13}gr:") {
        let h = (jsonOf(String(text.dropFirst(4)))?["h"] as? String) ?? ""
        return h.isEmpty ? "Shared a game" : String(h.prefix(80))
    }
    if text.hasPrefix("\u{f}pp:") {
        let j = jsonOf(String(text.dropFirst(4)))
        let a = (j?["a"] as? NSNumber)?.intValue ?? 0
        let isPay = (j?["k"] as? String) == "pay"
        return isPay ? "Sent \(rupees(a)) with PeerX Pay" : "Requested \(rupees(a)) with PeerX Pay"
    }
    let marker = "\u{5}rpl:"
    guard text.hasPrefix(marker),
          let data = String(text.dropFirst(marker.count)).data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let body = json["t"] as? String else { return text }
    return body
}

/// Snapshot of what the extension needs, written by the app into a keychain
/// group both targets share (see lib/core/identity/shared_push_store.dart).
struct SharedStore: Decodable {
    struct Contact: Decodable {
        let pk: String
        let name: String?
        let status: String
        let snd: String?
    }

    struct Group: Decodable {
        let name: String
        let status: String
        let snd: String?
    }

    let priv: String
    let contacts: [String: Contact]
    let muted: [String: Int]?
    let groups: [String: Group]?
    let hide: Bool?
    let snd: String?
    let pzn: Bool?
    let pzsnd: String?
    let pz: PZ?

    /// PeerZ's identity, settings and people (see PeerZ.pushSnapshot in pz_engine.dart).
    struct PZ: Decodable {
        struct Person: Decodable {
            let pk: String
            let n: String
        }
        let on: Bool?
        let nt: Bool?      // notifications on
        let id: String?
        let priv: String?
        let q: [String]?   // notification kinds turned off
        let m: [String]?   // muted people
        let b: [String]?   // blocked people
        let pm: [String]?  // my muted posts
        let p: [String: Person]?

        func allows(_ from: String, kind: String, post: String?) -> Bool {
            if on == false || nt == false { return false }
            if q?.contains(kind) == true { return false }
            if m?.contains(from) == true || b?.contains(from) == true { return false }
            if let p = post, pm?.contains(p) == true { return false }
            return true
        }
    }

    static let accessGroup = "F8WG3W8WKS.com.mistyozai.peerx.shared"
    static let service = "peerx_shared"
    static let account = "push_store"

    static func load() -> SharedStore? {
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
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(SharedStore.self, from: data)
    }
}

/// Messages a notification brought, kept for the app to put in the chat the
/// moment it opens (see lib/core/notifications/notified_inbox.dart). Only the
/// still-encrypted message is kept, one keychain item each, never the text.
enum Inbox {
    static let maxKept = 300

    private static func base(_ account: String?) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: SharedStore.service,
            kSecAttrAccessGroup as String: SharedStore.accessGroup,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecAttrSynchronizable as String: false,
        ]
        if let a = account { q[kSecAttrAccount as String] = a }
        return q
    }

    private static func put(_ account: String, _ data: Data) {
        let q = base(account)
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }

    private static func get(_ account: String) -> Data? {
        var q = base(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    private static func count() -> Int {
        var q = base(nil)
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var items: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &items) == errSecSuccess,
              let list = items as? [[String: Any]] else { return 0 }
        return list.filter { ($0[kSecAttrAccount as String] as? String)?.hasPrefix("inbox_") == true }.count
    }

    /// Keeps the message if it is a real chat message. True if it was kept.
    static func keep(_ info: [AnyHashable: Any], store: SharedStore) -> Bool {
        guard (info["msgType"] as? String) == "message",
              (info["pv"] as? String) != "1",
              (info["ring"] as? String) != "1",
              let sender = info["sender"] as? String,
              let id = info["messageId"] as? String,
              id.range(of: "^[A-Za-z0-9_-]{1,80}$", options: .regularExpression) != nil,
              let cipher = info["ciphertext"] as? String,
              let contact = store.contacts[sender],
              ["active", "saved", "hidden"].contains(contact.status),
              contact.pk != sender,
              let text = Crypto.decrypt(ciphertextB64: cipher, privB64: store.priv, peerPubB64: contact.pk),
              !text.hasPrefix("\u{1}peerx:") else { return false }
        if count() >= maxKept { return true }
        let sentAt = Int((info["sentAt"] as? String) ?? "") ?? Int(Date().timeIntervalSince1970 * 1000)
        let obj: [String: Any] = ["f": sender, "i": id, "s": sentAt, "p": cipher]
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return true }
        put("inbox_\(id)", data)
        return true
    }

    /// The icon badge: the unread count the app last saved, plus one for each
    /// message since. The app sets the real number again when it opens.
    static func bumpBadge() -> Int {
        let now = (get("badge").flatMap { String(data: $0, encoding: .utf8) }.flatMap { Int($0) } ?? 0) + 1
        put("badge", Data(String(now).utf8))
        return now
    }
}

/// Mirrors lib/core/crypto/crypto_service.dart: X25519 shared secret used
/// directly as an AES-256-GCM key; payload is base64(nonce12 | cipher | tag16).
enum Crypto {
    static func decrypt(ciphertextB64: String, privB64: String, peerPubB64: String) -> String? {
        guard let privData = Data(base64Encoded: privB64),
              let peerData = Data(base64Encoded: peerPubB64),
              let blob = Data(base64Encoded: ciphertextB64),
              blob.count > 28 else { return nil }
        do {
            let priv = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privData)
            let pub = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerData)
            let shared = try priv.sharedSecretFromKeyAgreement(with: pub)
            let key = shared.withUnsafeBytes { SymmetricKey(data: Data($0)) }
            let nonce = try AES.GCM.Nonce(data: blob.prefix(12))
            let box = try AES.GCM.SealedBox(
                nonce: nonce,
                ciphertext: blob.dropFirst(12).dropLast(16),
                tag: blob.suffix(16)
            )
            return String(data: try AES.GCM.open(box, using: key), encoding: .utf8)
        } catch {
            return nil
        }
    }
}

// MARK: - PeerX Pay and PeerX Split notes

func jsonOf(_ s: String) -> [String: Any]? {
    guard let d = s.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
}

/// 123456 paise -> "₹1,234.56", grouped the Indian way.
func rupees(_ paise: Int) -> String {
    let whole = String(abs(paise) / 100)
    let frac = abs(paise) % 100
    var grouped = whole
    if whole.count > 3 {
        let tail = String(whole.suffix(3))
        var head = String(whole.dropLast(3))
        var parts: [String] = []
        while head.count > 2 { parts.insert(String(head.suffix(2)), at: 0); head = String(head.dropLast(2)) }
        if !head.isEmpty { parts.insert(head, at: 0) }
        grouped = parts.joined(separator: ",") + "," + tail
    }
    return "₹" + grouped + (frac == 0 ? "" : String(format: ".%02d", frac))
}

/// The few notes between phones that deserve a notification (kept in step
/// with lib/core/pay/pay_alerts.dart).
func controlAlert(_ text: String) -> (body: String, groupId: String?)? {
    let ans = "\u{1}peerx:ppans:", nudge = "\u{1}peerx:sxn:", split = "\u{1}peerx:sx:"
    let game = "\u{1}peerx:gma:"
    if text.hasPrefix(game), let j = jsonOf(String(text.dropFirst(game.count))) {
        return ("Waiting for you in \(String(((j["g"] as? String) ?? "a game").prefix(30)))", nil)
    }
    if text.hasPrefix(ans), let j = jsonOf(String(text.dropFirst(ans.count))) {
        let a = (j["a"] as? NSNumber)?.intValue ?? 0
        let amount = a > 0 ? " \(rupees(a))" : ""
        switch j["s"] as? String {
        case "paid": return ("Paid your PeerX Pay request\(amount). Confirm when you get it", nil)
        case "declined": return ("Declined your PeerX Pay request\(amount)", nil)
        case "done": return ("Got your PeerX Pay payment\(amount)", nil)
        default: return nil
        }
    }
    if text.hasPrefix(nudge), let j = jsonOf(String(text.dropFirst(nudge.count))) {
        let a = (j["a"] as? NSNumber)?.intValue ?? 0
        let w = (j["w"] as? String) ?? ""
        return ("Nudge: you owe \(rupees(a))" + (w.isEmpty ? "" : " for \(w)"), nil)
    }
    if text.hasPrefix(split), text.contains("\"nt\":true"), let j = jsonOf(String(text.dropFirst(split.count))) {
        let g = j["g"] as? String
        if (j["k"] as? String) == "x", let e = j["e"] as? [String: Any], e["d"] as? Bool != true {
            let a = (e["a"] as? NSNumber)?.intValue ?? 0
            return ("PeerX Split: added \"\((e["t"] as? String) ?? "")\" \(rupees(a))", g)
        }
        if (j["k"] as? String) == "s", let s = j["s"] as? [String: Any], s["d"] as? Bool != true {
            let a = (s["a"] as? NSNumber)?.intValue ?? 0
            return ("PeerX Split: recorded a payment of \(rupees(a))", g)
        }
    }
    return nil
}

/// What a PeerZ alert says (kept in step with PeerZBase.alertText in
/// lib/peerz/pz_engine.dart).
func pzAlertText(_ type: String, name: String, x: String) -> String {
    switch type {
    case "snap": return "\(name) sent you a Pzzz"
    case "msg": return x.isEmpty ? "\(name) sent you a chat" : "\(name): \(x)"
    case "media": return "\(name) sent \(x.isEmpty ? "a file" : x)"
    case "story": return "\(name) added to their story"
    case "react": return "\(name) reacted \(x) to your story"
    case "post": return "\(name) shared a new post"
    case "blog": return x.isEmpty ? "\(name) wrote a new blog" : "\(name) wrote a blog: \(x)"
    case "like": return "\(name) liked your post"
    case "comment": return "\(name) commented: \(x)"
    case "reply": return "\(name) replied: \(x)"
    case "fr": return "\(name) sent you a friend request"
    case "ok": return "\(name) accepted your friend request"
    case "px": return "\(name) wants to add you on PeerX"
    default: return "\(name) on PeerZ"
    }
}

/// The setting an alert falls under (pzAlertKindOf in pz_models.dart).
func pzAlertKind(_ type: String) -> String {
    switch type {
    case "media": return "msg"
    case "reply": return "comment"
    case "ok": return "fr"
    default: return type
    }
}

// MARK: - PeerX Mail

/// Opens PeerX Mail's sealed preview (same format as lib/core/mail/mail_crypto.dart
/// and the server's mail.ts): ephemeral X25519 key | nonce | ciphertext | tag,
/// HKDF-SHA256 (salt = ephemeral | mine, info "peerx-mail"), AES-256-GCM.
enum MailPush {
    struct Shared: Decodable {
        let k: String
        let snd: String?
        let quiet: [String]?
        let off: [String]?
    }

    static func load() -> Shared? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: SharedStore.service,
            kSecAttrAccount as String: "mail_push",
            kSecAttrAccessGroup as String: SharedStore.accessGroup,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Shared.self, from: data)
    }

    static func open(_ sealedB64: String, seedB64: String) -> String? {
        guard let blob = Data(base64Encoded: sealedB64), blob.count > 60,
              let seed = Data(base64Encoded: seedB64), seed.count == 32 else { return nil }
        do {
            let me = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: seed)
            let eph = blob.prefix(32)
            let shared = try me.sharedSecretFromKeyAgreement(with: try Curve25519.KeyAgreement.PublicKey(rawRepresentation: eph))
            let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: eph + me.publicKey.rawRepresentation, sharedInfo: Data("peerx-mail".utf8), outputByteCount: 32)
            let box = try AES.GCM.SealedBox(nonce: try AES.GCM.Nonce(data: blob.dropFirst(32).prefix(12)), ciphertext: blob.dropFirst(44).dropLast(16), tag: blob.suffix(16))
            return String(data: try AES.GCM.open(box, using: key), encoding: .utf8)
        } catch {
            return nil
        }
    }

    static func show(_ content: UNMutableNotificationContent, info: [AnyHashable: Any], hide: Bool) {
        content.threadIdentifier = "pxmail"
        content.title = "PeerX Mail"
        content.body = "New mail"
        content.badge = nil
        guard let shared = load() else { return }
        var local = ""
        if let p = info["p"] as? String, let text = open(p, seedB64: shared.k) {
            let parts = text.components(separatedBy: "\n")
            local = (parts.count > 2 ? parts[2] : "").lowercased().components(separatedBy: "@").first ?? ""
            if let plus = local.firstIndex(of: "+") { local = String(local[..<plus]) }
            if !hide {
                if let who = parts.first, !who.isEmpty { content.title = who }
                if parts.count > 1, !parts[1].isEmpty { content.body = parts[1] }
            }
        }
        let quiet = shared.quiet?.contains(local) == true || shared.off?.contains(local) == true
        let snd = shared.snd ?? "mail_letter"
        if quiet || snd == "none" {
            content.sound = nil
        } else if snd == "default" {
            content.sound = .default
        } else {
            content.sound = UNNotificationSound(named: UNNotificationSoundName("snd_\(snd).wav"))
        }
        if shared.off?.contains(local) == true {
            content.interruptionLevel = .passive
        } else {
            // New mail counts on the app icon too (the app sets the real
            // number again when it opens).
            content.badge = NSNumber(value: Inbox.bumpBadge())
        }
    }
}
