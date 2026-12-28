import CryptoKit
import Foundation
import Network
import NetworkExtension
import UserNotifications

/// The PeerX VPN inside the Shield tunnel: every packet goes to the chosen
/// VPN server over WireGuard. DNS lookups go to the phone's own address
/// 10.77.0.53; here each one is sent to the server's plain resolver or to the
/// one for the Shield level, so a site allowed on this phone is never blocked
/// and the server never learns which sites are allowed.
///
/// Every 15 minutes it renews its ticket by itself (with the device's renewal
/// pass), even with the app closed, so a change by the admin reaches it soon.
final class VpnTunnel {
    struct Config {
        var host = "", port: UInt16 = 51820, serverKey = [UInt8](), gate: UInt16 = 443, fp = ""
        var pi = "", pass = "", priv = [UInt8](), name = ""
        var ip4 = "", ip6 = ""
        var shieldOn = true, level = 1, pause: Double = 0, allowedByAdmin = true
        var allow = [String]()

        init(_ c: [String: Any]) {
            host = c["host"] as? String ?? ""
            port = UInt16(c["port"] as? Int ?? 51820)
            serverKey = [UInt8](Data(base64Encoded: c["skey"] as? String ?? "") ?? Data())
            gate = UInt16(c["gate"] as? Int ?? 443)
            fp = (c["fp"] as? String ?? "").lowercased()
            pi = c["pi"] as? String ?? ""
            pass = c["pass"] as? String ?? ""
            priv = [UInt8](Data(base64Encoded: c["priv"] as? String ?? "") ?? Data())
            name = c["name"] as? String ?? ""
            ip4 = c["ip4"] as? String ?? ""
            ip6 = c["ip6"] as? String ?? ""
            apply(c)
        }
        mutating func apply(_ c: [String: Any]) {
            if let v = c["shieldOn"] as? Bool { shieldOn = v }
            if let v = c["level"] as? Int { level = max(1, min(3, v)) }
            if let v = c["pause"] as? NSNumber { pause = v.doubleValue }
            if let v = c["sh"] as? Bool { allowedByAdmin = v }
            if let v = c["allow"] as? [String] { allow = v.map { $0.lowercased() } }
        }
    }

    static let dnsAddr: [UInt8] = [10, 77, 0, 53]
    static let group = UserDefaults(suiteName: "group.com.mistyozai.peerx")

    private(set) var cfg: Config
    private let flow: NEPacketTunnelFlow
    private weak var provider: NEPacketTunnelProvider?
    private let q = DispatchQueue(label: "vpn")
    private var peer: WGPeer
    private var conn: NWConnection?
    private var timer: DispatchSourceTimer?
    private var lastSent = Date.distantPast
    private var lastRenew = Date()
    private var renewing = false
    private var stopped = false
    private let session: URLSession

    init?(config: [String: Any], flow: NEPacketTunnelFlow, provider: NEPacketTunnelProvider) {
        let c = Config(config)
        guard !c.host.isEmpty, let p = WGPeer(privateKey: c.priv, serverKey: c.serverKey), !c.ip4.isEmpty else { return nil }
        cfg = c
        peer = p
        self.flow = flow
        self.provider = provider
        let s = URLSessionConfiguration.ephemeral
        s.timeoutIntervalForRequest = 15
        session = URLSession(configuration: s, delegate: Pinner(fp: c.fp), delegateQueue: nil)
    }

    var settings: NEPacketTunnelNetworkSettings {
        let s = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: cfg.host)
        let v4 = NEIPv4Settings(addresses: [cfg.ip4], subnetMasks: ["255.255.255.255"])
        v4.includedRoutes = [NEIPv4Route.default()]
        s.ipv4Settings = v4
        if !cfg.ip6.isEmpty {
            let v6 = NEIPv6Settings(addresses: [cfg.ip6], networkPrefixLengths: [128])
            v6.includedRoutes = [NEIPv6Route.default()]
            s.ipv6Settings = v6
        }
        let dns = NEDNSSettings(servers: ["10.77.0.53"])
        dns.matchDomains = [""]
        s.dnsSettings = dns
        s.mtu = 1420
        return s
    }

    func start() {
        let c = NWConnection(host: NWEndpoint.Host(cfg.host), port: NWEndpoint.Port(rawValue: cfg.port)!, using: .udp)
        conn = c
        c.stateUpdateHandler = { [weak self] st in
            if case .ready = st { self?.q.async { self?.handshake() } }
        }
        c.start(queue: q)
        receive()
        readTun()
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
        q.asyncAfter(deadline: .now() + 2) { [weak self] in self?.renew() } // fresh limits right away
    }

    func stop() {
        q.async {
            self.stopped = true
            self.timer?.cancel()
            self.conn?.cancel()
        }
    }

    /// Shield settings from the app (on/off, level, pause, allowed sites).
    func update(_ c: [String: Any]) { q.async { self.cfg.apply(c) } }

    // ── WireGuard ──

    private func send(_ d: [UInt8]) {
        conn?.send(content: Data(d), completion: .idempotent)
        lastSent = Date()
    }

    private func handshake() {
        guard !stopped, let m = peer.initiation() else { return }
        send(m)
    }

    private func tick() {
        guard !stopped else { return }
        if peer.wantsRekey { handshake() }
        else if peer.ready, Date().timeIntervalSince(lastSent) > 25, let k = peer.seal([]) { send(k) }
        if Date().timeIntervalSince(lastRenew) > (renewFailed ? 120 : 15 * 60) { renew() }
    }

    private func receive() {
        conn?.receiveMessage { [weak self] data, _, _, err in
            guard let self = self, !self.stopped else { return }
            if let data = data {
                switch self.peer.take([UInt8](data)) {
                case .handshakeDone:
                    if let k = self.peer.seal([]) { self.send(k) }
                case .packet(let p):
                    if !p.isEmpty { self.inbound(p) }
                case .nothing: break
                }
            }
            if err == nil || data != nil { self.receive() } else {
                self.q.asyncAfter(deadline: .now() + 1) { self.receive() }
            }
        }
    }

    private func readTun() {
        flow.readPackets { [weak self] packets, _ in
            guard let self = self else { return }
            self.q.async {
                for p in packets { self.outbound([UInt8](p)) }
            }
            if !self.stopped { self.readTun() }
        }
    }

    private func outbound(_ packet: [UInt8]) {
        var p = packet
        if p.count >= 20, p[0] >> 4 == 4, Array(p[16..<20]) == VpnTunnel.dnsAddr {
            guard let r = resolverFor(p) else { return }
            Packet.setAddr(&p, dst: true, r)
        }
        guard peer.ready else { if peer.wantsRekey { handshake() }; return }
        if let s = peer.seal(p) { send(s) }
    }

    private func inbound(_ packet: [UInt8]) {
        var p = packet
        if p.count >= 28, p[0] >> 4 == 4, p[12] == 10, p[13] == 77, p[14] == 0, (10...13).contains(p[15]) {
            if p[15] != 10, Packet.isBlockedAnswer(p) { VpnTunnel.countBlocked() }
            Packet.setAddr(&p, dst: false, VpnTunnel.dnsAddr)
        }
        flow.writePackets([Data(p)], withProtocols: [NSNumber(value: p[0] >> 4 == 6 ? AF_INET6 : AF_INET)])
    }

    /// Which of the server's resolvers a lookup goes to.
    private func resolverFor(_ p: [UInt8]) -> [UInt8]? {
        let blocking = cfg.shieldOn && cfg.allowedByAdmin && Date().timeIntervalSince1970 * 1000 >= cfg.pause
        let level: [UInt8] = [10, 77, 0, UInt8(10 + cfg.level)]
        let plain: [UInt8] = [10, 77, 0, 10]
        guard blocking else { return plain }
        if p[9] == 17, let name = Packet.dnsName(p), allowed(name) { return plain }
        return level
    }

    private func allowed(_ name: String) -> Bool {
        for a in cfg.allow where name == a || name.hasSuffix("." + a) { return true }
        return false
    }

    // ── Renewing the ticket ──

    private var renewFailed = false

    private func renew() {
        guard !renewing, !stopped, let url = URL(string: cfg.pi + "/vpn/renew") else { return }
        renewing = true
        lastRenew = Date()
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["pass": cfg.pass])
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self else { return }
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let j = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
            if status == 403, j["off"] as? Bool == true {
                self.q.async { self.renewing = false; self.turnedOff(j["error"] as? String ?? "VPN is off for your account") }
                return
            }
            guard status == 200, let ticket = j["ticket"] as? String, let sig = j["sig"] as? String else {
                self.q.async { self.renewing = false; self.renewFailed = true }
                return
            }
            self.join(ticket: ticket, sig: sig)
        }.resume()
    }

    private func join(ticket: String, sig: String) {
        guard let url = URL(string: "https://\(cfg.host):\(cfg.gate)/join") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["ticket": ticket, "sig": sig])
        session.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self else { return }
            let ok = (resp as? HTTPURLResponse)?.statusCode == 200
            if ok, let data = data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                var info = j
                info["name"] = self.cfg.name
                info["at"] = Date().timeIntervalSince1970 * 1000
                if let d = try? JSONSerialization.data(withJSONObject: info) { VpnTunnel.group?.set(d, forKey: "vpn_info") }
            }
            self.q.async { self.renewing = false; self.renewFailed = !ok }
        }.resume()
    }

    private func turnedOff(_ why: String) {
        VpnTunnel.group?.set(why, forKey: "vpn_off")
        let n = UNMutableNotificationContent()
        n.title = "PeerX VPN"
        n.body = why
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "vpn-off", content: n, trigger: nil))
        stopped = true
        timer?.cancel()
        conn?.cancel()
        provider?.cancelTunnelWithError(nil)
    }

    static func countBlocked() {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        f.timeZone = TimeZone(identifier: "UTC")
        let day = f.string(from: Date())
        let n = (group?.string(forKey: "shield_day") == day ? group?.integer(forKey: "shield_blocked") ?? 0 : 0) + 1
        group?.set(day, forKey: "shield_day")
        group?.set(n, forKey: "shield_blocked")
    }
}

/// Trusts the VPN server's own certificate only (its fingerprint came from the Pi).
private final class Pinner: NSObject, URLSessionDelegate {
    let fp: String
    init(fp: String) { self.fp = fp }
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else {
            completionHandler(.cancelAuthenticationChallenge, nil); return
        }
        let der = SecCertificateCopyData(leaf) as Data
        let got = SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
        if got == fp { completionHandler(.useCredential, URLCredential(trust: trust)) } else { completionHandler(.cancelAuthenticationChallenge, nil) }
    }
}

/// Small changes to IPv4 packets: the DNS address, and checksums after.
enum Packet {
    static func setAddr(_ p: inout [UInt8], dst: Bool, _ a: [UInt8]) {
        let at = dst ? 16 : 12
        p.replaceSubrange(at..<(at + 4), with: a)
        let ihl = Int(p[0] & 0xf) * 4
        p[10] = 0; p[11] = 0
        let c = fold(sum(p, 0, ihl))
        p[10] = UInt8(c >> 8); p[11] = UInt8(c & 0xff)
        let total = min(p.count, Int(p[2]) << 8 | Int(p[3]))
        if p[9] == 17, total >= ihl + 8 {
            p[ihl + 6] = 0; p[ihl + 7] = 0 // UDP over IPv4: no checksum is allowed
        } else if p[9] == 6, total >= ihl + 20 {
            p[ihl + 16] = 0; p[ihl + 17] = 0
            var s = sum(p, 12, 8)
            s += 6 + UInt32(total - ihl)
            s = sum(p, ihl, total - ihl, s)
            let c = fold(s)
            p[ihl + 16] = UInt8(c >> 8); p[ihl + 17] = UInt8(c & 0xff)
        }
    }
    static func sum(_ d: [UInt8], _ start: Int, _ len: Int, _ initial: UInt32 = 0) -> UInt32 {
        var s = initial
        var i = start
        let end = start + len
        while i + 1 < end { s += UInt32(d[i]) << 8 | UInt32(d[i + 1]); i += 2 }
        if i < end { s += UInt32(d[i]) << 8 }
        return s
    }
    static func fold(_ s0: UInt32) -> UInt16 {
        var s = s0
        while s >> 16 != 0 { s = (s & 0xffff) + (s >> 16) }
        return ~UInt16(s & 0xffff)
    }
    /// The name asked about in a DNS lookup over UDP/IPv4.
    static func dnsName(_ p: [UInt8]) -> String? {
        let ihl = Int(p[0] & 0xf) * 4
        var i = ihl + 8 + 12
        var labels = [String]()
        while i < p.count {
            let len = Int(p[i])
            if len == 0 { break }
            if len & 0xc0 != 0 || i + 1 + len > p.count { return nil }
            labels.append(String(decoding: p[(i + 1)..<(i + 1 + len)], as: UTF8.self).lowercased())
            i += 1 + len
        }
        return labels.isEmpty ? nil : labels.joined(separator: ".")
    }
    /// A blocked answer: one A record of 0.0.0.0 (or AAAA of ::).
    static func isBlockedAnswer(_ p: [UInt8]) -> Bool {
        let ihl = Int(p[0] & 0xf) * 4
        guard p[9] == 17, p.count >= ihl + 8 + 12 + 4 else { return false }
        let d = ihl + 8
        guard p[d + 6] == 0, p[d + 7] == 1 else { return false }
        let tail = p.suffix(4)
        return tail.allSatisfy { $0 == 0 } && p[d + 3] & 0x0f == 0
    }
}
