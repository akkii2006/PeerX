import AuthenticationServices
import CryptoKit
import LocalAuthentication
import UIKit

/// PeerX in the phone's AutoFill: passwords from PeerX Cloud › Passwords and
/// codes from the Authenticator. Always asks for Face ID / passcode first.
/// Reads them from the keychain only PeerX's own parts can open.
final class CredentialProviderViewController: ASCredentialProviderViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private struct Login { let id, title, host, user, pass: String }
    private struct Code { let id, title, label, secret, algo: String; let digits, period: Int; let hotp: Bool; let counter: Int }

    private var logins: [Login] = []
    private var codes: [Code] = []
    private var shownLogins: [Login] = []
    private var shownCodes: [Code] = []
    private var wantCodes = false
    private var hosts: [String] = []
    private var unlocked = false
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let search = UISearchBar()

    // MARK: Reading

    private static func read(_ account: String) -> Data? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "peerx_shared",
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: "F8WG3W8WKS.com.mistyozai.peerx.shared",
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    private func load() {
        if let d = Self.read("pw_list"), let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            logins = a.map { Login(id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "", host: ($0["host"] as? String ?? "").lowercased(), user: $0["user"] as? String ?? "", pass: $0["pass"] as? String ?? "") }
                .filter { !$0.pass.isEmpty }
        }
        if let d = Self.read("auth_codes"), let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            codes = a.map {
                Code(id: $0["id"] as? String ?? "", title: ($0["is"] as? String ?? "").isEmpty ? ($0["lb"] as? String ?? "") : ($0["is"] as? String ?? ""), label: $0["lb"] as? String ?? "",
                     secret: $0["sec"] as? String ?? "", algo: $0["alg"] as? String ?? "SHA1", digits: ($0["dg"] as? Int) ?? 6, period: ($0["pd"] as? Int) ?? 30, hotp: ($0["hotp"] as? Bool) ?? false, counter: ($0["ctr"] as? Int) ?? 0)
            }
        }
    }

    private func matches(_ l: Login, _ host: String) -> Bool {
        guard !l.host.isEmpty, !host.isEmpty else { return false }
        return host == l.host || host.hasSuffix("." + l.host) || l.host.hasSuffix("." + host)
    }

    // MARK: Requests

    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        wantCodes = false
        hosts = serviceIdentifiers.map { id in
            let s = id.identifier
            return (URL(string: s.contains("://") ? s : "https://" + s)?.host ?? s).lowercased().replacingOccurrences(of: "www.", with: "")
        }
        start()
    }

    @available(iOSApplicationExtension 18.0, *)
    override func prepareOneTimeCodeCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        wantCodes = true
        hosts = serviceIdentifiers.map { ($0.identifier.contains("://") ? URL(string: $0.identifier)?.host : $0.identifier)?.lowercased() ?? "" }
        start()
    }

    override func provideCredentialWithoutUserInteraction(for credentialIdentity: ASPasswordCredentialIdentity) {
        // Always with Face ID first.
        extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: ASExtensionError.userInteractionRequired.rawValue))
    }

    override func prepareInterfaceToProvideCredential(for credentialIdentity: ASPasswordCredentialIdentity) {
        let id = credentialIdentity.recordIdentifier ?? ""
        unlock { [weak self] ok in
            guard let self = self else { return }
            guard ok else { self.cancel(); return }
            self.load()
            if let l = self.logins.first(where: { $0.id == id }) {
                self.extensionContext.completeRequest(withSelectedCredential: ASPasswordCredential(user: l.user, password: l.pass))
            } else {
                self.showList()
            }
        }
    }

    private func start() {
        setUpUI()
        unlock { [weak self] ok in
            guard let self = self else { return }
            guard ok else { self.cancel(); return }
            self.load()
            self.showList()
        }
    }

    private func unlock(_ done: @escaping (Bool) -> Void) {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { done(true); return }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Fill in from PeerX") { ok, _ in
            DispatchQueue.main.async { self.unlocked = ok; done(ok) }
        }
    }

    private func cancel() {
        extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code: ASExtensionError.userCanceled.rawValue))
    }

    // MARK: List

    private func setUpUI() {
        guard table.superview == nil else { return }
        view.backgroundColor = .systemGroupedBackground
        let bar = UINavigationBar()
        let item = UINavigationItem(title: "PeerX")
        item.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))
        bar.items = [item]
        search.delegate = self
        search.placeholder = "Search"
        search.searchBarStyle = .minimal
        table.dataSource = self
        table.delegate = self
        for v in [bar, search, table] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor), bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            search.topAnchor.constraint(equalTo: bar.bottomAnchor),
            search.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8), search.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            table.topAnchor.constraint(equalTo: search.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor), table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    @objc private func cancelTapped() { cancel() }

    private func showList(_ query: String = "") {
        setUpUI()
        let q = query.lowercased()
        if wantCodes {
            shownCodes = codes.filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.label.lowercased().contains(q) }
            // The site's own codes first.
            shownCodes.sort { a, b in
                let am = hosts.contains { h in !h.isEmpty && h.contains(a.title.lowercased()) }, bm = hosts.contains { h in !h.isEmpty && h.contains(b.title.lowercased()) }
                return am && !bm
            }
        } else {
            shownLogins = logins.filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.user.lowercased().contains(q) || $0.host.contains(q) }
            shownLogins.sort { a, b in
                let am = hosts.contains { matches(a, $0) }, bm = hosts.contains { matches(b, $0) }
                if am != bm { return am }
                return a.title.lowercased() < b.title.lowercased()
            }
        }
        table.reloadData()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) { showList(searchText) }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { wantCodes ? shownCodes.count : shownLogins.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if wantCodes {
            let c = shownCodes[indexPath.row]
            cell.textLabel?.text = c.title
            cell.detailTextLabel?.text = c.label
        } else {
            let l = shownLogins[indexPath.row]
            cell.textLabel?.text = l.title
            cell.detailTextLabel?.text = l.user
        }
        cell.detailTextLabel?.textColor = .secondaryLabel
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if wantCodes {
            let c = shownCodes[indexPath.row]
            if #available(iOSApplicationExtension 18.0, *) {
                extensionContext.completeOneTimeCodeRequest(using: ASOneTimeCodeCredential(code: Self.code(c)))
            }
        } else {
            let l = shownLogins[indexPath.row]
            extensionContext.completeRequest(withSelectedCredential: ASPasswordCredential(user: l.user, password: l.pass))
        }
    }

    // MARK: Codes (RFC 6238 / 4226)

    private static func base32(_ s: String) -> Data {
        let a = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var buf = 0, bits = 0
        var out = Data()
        for ch in s.uppercased() where ch != "=" && ch != " " {
            guard let v = a.firstIndex(of: ch) else { continue }
            buf = (buf << 5) | v
            bits += 5
            if bits >= 8 { bits -= 8; out.append(UInt8((buf >> bits) & 0xff)) }
            buf &= (1 << bits) - 1
        }
        return out
    }

    private static func code(_ c: Code) -> String {
        let counter = c.hotp ? UInt64(c.counter) : UInt64(Date().timeIntervalSince1970) / UInt64(max(c.period, 1))
        var be = counter.bigEndian
        let msg = Data(bytes: &be, count: 8)
        let key = SymmetricKey(data: base32(c.secret))
        let mac: [UInt8]
        switch c.algo {
        case "SHA256": mac = Array(HMAC<SHA256>.authenticationCode(for: msg, using: key))
        case "SHA512": mac = Array(HMAC<SHA512>.authenticationCode(for: msg, using: key))
        default: mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: msg, using: key))
        }
        let o = Int(mac[mac.count - 1] & 0xf)
        let bin = (UInt32(mac[o] & 0x7f) << 24) | (UInt32(mac[o + 1]) << 16) | (UInt32(mac[o + 2]) << 8) | UInt32(mac[o + 3])
        var mod: UInt32 = 1
        for _ in 0..<c.digits { mod *= 10 }
        let s = String(bin % mod)
        return String(repeating: "0", count: max(0, c.digits - s.count)) + s
    }
}
