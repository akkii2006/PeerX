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
        if (info["msgType"] as? String) == "message",
           let sender = info["sender"] as? String,
           let ciphertext = info["ciphertext"] as? String,
           let store = SharedStore.load(),
           let contact = store.contacts[sender],
           ["active", "saved", "hidden"].contains(contact.status),
           contact.pk != sender, // still a placeholder key
           let text = Crypto.decrypt(ciphertextB64: ciphertext, privB64: store.priv, peerPubB64: contact.pk),
           !text.hasPrefix("\u{1}peerx:") || isCallOffer(text) { // other signals are not chat messages
            let name = (contact.name?.isEmpty == false) ? contact.name! : String(sender.prefix(8)).uppercased()
            content.title = name
            content.body = isCallOffer(text) ? "Incoming voice call" : displayText(text)
            content.threadIdentifier = sender
            // A muted chat still arrives (iOS can't drop a push here) but
            // without sound or a banner.
            if let until = store.muted?[sender], until == -1 || Double(until) > Date().timeIntervalSince1970 * 1000 {
                content.sound = nil
                content.interruptionLevel = .passive
            }
        }

        contentHandler(content)
    }

    override func serviceExtensionTimeWillExpire() {
        // Out of time: deliver the generic notification rather than nothing.
        if let handler = contentHandler, let content = bestAttempt {
            handler(content)
        }
    }
}

func isCallOffer(_ text: String) -> Bool {
    return text.hasPrefix("\u{1}peerx:call:") && text.contains("\"a\":\"offer\"")
}

/// A reply travels as "<marker>{json}"; show only what the person wrote.
func displayText(_ text: String) -> String {
    if text.hasPrefix("\u{8}erase:") { return "Request to erase this chat" }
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
    }

    let priv: String
    let contacts: [String: Contact]
    let muted: [String: Int]?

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
