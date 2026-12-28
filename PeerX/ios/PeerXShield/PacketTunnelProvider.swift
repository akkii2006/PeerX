import CryptoKit
import Foundation
import Network
import NetworkExtension

/// PeerX Shield on iPhone: a tunnel that only carries DNS. The phone's DNS
/// server becomes 10.111.0.1 (and fd11::1); each lookup sent there is sealed
/// with the session key and asked of the Pi, which answers or blocks it.
/// Nothing else goes through. If the Pi can't be reached, or Shield is paused,
/// lookups go straight to Quad9 instead, so the internet never stops.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private var sid = ""
    private var key: SymmetricKey?
    private var url: URL?
    private var pauseUntil: Double = 0
    /// Sites never blocked on this phone: looked up straight away, not through the Pi.
    private var allow = [String]()
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 4
        c.httpMaximumConnectionsPerHost = 6
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    private let group = UserDefaults(suiteName: "group.com.mistyozai.peerx")
    private let queue = DispatchQueue(label: "shield", attributes: .concurrent)
    private var vpn: VpnTunnel?

    private func use(_ cfg: [String: Any]?) {
        guard let cfg = cfg else { return }
        if let s = cfg["sid"] as? String { sid = s }
        if let k = cfg["key"] as? String, let d = Data(base64Encoded: k), d.count == 32 { key = SymmetricKey(data: d) }
        if let u = cfg["url"] as? String { url = URL(string: u) }
        if let p = cfg["pause"] as? NSNumber { pauseUntil = p.doubleValue }
        if let a = cfg["allow"] as? [String] { allow = a.map { $0.lowercased() } }
    }

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let conf = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration ?? [:]
        if conf["mode"] as? String == "vpn" {
            // Turned off by the admin: stay quietly idle (carry nothing) until the app sets things again.
            if VpnTunnel.group?.string(forKey: "vpn_off") != nil {
                setTunnelNetworkSettings(NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")) { err in completionHandler(err) }
                return
            }
            guard let v = VpnTunnel(config: conf, flow: packetFlow, provider: self) else {
                completionHandler(NSError(domain: "PeerXVPN", code: 1)); return
            }
            vpn = v
            setTunnelNetworkSettings(v.settings) { err in
                if let err = err { completionHandler(err); return }
                v.start()
                completionHandler(nil)
            }
            return
        }
        use(conf)
        let s = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.111.0.1")
        let v4 = NEIPv4Settings(addresses: ["10.111.0.2"], subnetMasks: ["255.255.255.255"])
        v4.includedRoutes = [NEIPv4Route(destinationAddress: "10.111.0.1", subnetMask: "255.255.255.255")]
        s.ipv4Settings = v4
        let v6 = NEIPv6Settings(addresses: ["fd11::2"], networkPrefixLengths: [128])
        v6.includedRoutes = [NEIPv6Route(destinationAddress: "fd11::1", networkPrefixLength: 128)]
        s.ipv6Settings = v6
        let dns = NEDNSSettings(servers: ["10.111.0.1", "fd11::1"])
        dns.matchDomains = [""] // every lookup
        s.dnsSettings = dns
        s.mtu = 1500
        setTunnelNetworkSettings(s) { [weak self] err in
            if let err = err { completionHandler(err); return }
            completionHandler(nil)
            self?.readLoop()
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        vpn?.stop()
        vpn = nil
        completionHandler()
    }

    /// A newer session (or a pause) from the app.
    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        if let j = try? JSONSerialization.jsonObject(with: messageData) as? [String: Any] {
            if let v = vpn { v.update(j) } else { use(j) }
        }
        completionHandler?(Data("ok".utf8))
    }

    private func readLoop() {
        packetFlow.readPackets { [weak self] packets, protocols in
            guard let self = self else { return }
            for (i, p) in packets.enumerated() {
                guard let q = Query.parse(p) else { continue }
                let proto = protocols[i]
                self.queue.async {
                    self.resolve(q.dns) { answer in
                        guard let answer = answer else { return }
                        self.packetFlow.writePackets([q.reply(answer)], withProtocols: [proto])
                    }
                }
            }
            self.readLoop()
        }
    }

    // ── Lookups ──

    private func resolve(_ query: Data, done: @escaping (Data?) -> Void) {
        if let name = Self.nameIn(query), allow.contains(where: { name == $0 || name.hasSuffix("." + $0) }) {
            direct(query, done: done)
            return
        }
        if Date().timeIntervalSince1970 * 1000 >= pauseUntil, let key = key, let url = url, !sid.isEmpty {
            askPi(query, key: key, url: url) { [weak self] r in
                if let r = r { done(r) } else { self?.direct(query, done: done) }
            }
        } else {
            direct(query, done: done)
        }
    }

    static func nameIn(_ q: Data) -> String? {
        let b = [UInt8](q)
        var i = 12
        var labels = [String]()
        while i < b.count {
            let len = Int(b[i])
            if len == 0 { break }
            if len & 0xc0 != 0 || i + 1 + len > b.count { return nil }
            labels.append(String(decoding: b[(i + 1)..<(i + 1 + len)], as: UTF8.self).lowercased())
            i += 1 + len
        }
        return labels.isEmpty ? nil : labels.joined(separator: ".")
    }

    private func askPi(_ query: Data, key: SymmetricKey, url: URL, done: @escaping (Data?) -> Void) {
        guard let sealed = try? AES.GCM.seal(query, using: key, authenticating: Data("px-shield-q".utf8)), let body = sealed.combined else { done(nil); return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/octet-stream", forHTTPHeaderField: "content-type")
        req.setValue(sid, forHTTPHeaderField: "x-sid")
        session.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self, let data = data, let http = resp as? HTTPURLResponse, http.statusCode == 200, data.count >= 29,
                  let box = try? AES.GCM.SealedBox(combined: data),
                  let plain = try? AES.GCM.open(box, using: key, authenticating: Data("px-shield-a".utf8)), !plain.isEmpty else { done(nil); return }
            if plain[plain.startIndex] == 1 { self.countBlocked() }
            done(plain.dropFirst())
        }.resume()
    }

    /// Straight to Quad9 (outside the tunnel): only when the Pi can't answer, or while paused.
    private func direct(_ query: Data, done: @escaping (Data?) -> Void) {
        let conn = NWConnection(host: "9.9.9.9", port: 53, using: .udp)
        var finished = false
        let finish: (Data?) -> Void = { d in
            if finished { return }
            finished = true
            conn.cancel()
            done(d)
        }
        conn.stateUpdateHandler = { state in
            if case .failed = state { finish(nil) }
        }
        conn.start(queue: queue)
        conn.send(content: query, completion: .contentProcessed { err in
            if err != nil { finish(nil); return }
            conn.receiveMessage { data, _, _, _ in finish(data) }
        })
        queue.asyncAfter(deadline: .now() + 3) { finish(nil) }
    }

    private func countBlocked() {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        f.timeZone = TimeZone(identifier: "UTC")
        let day = f.string(from: Date())
        let n = (group?.string(forKey: "shield_day") == day ? group?.integer(forKey: "shield_blocked") ?? 0 : 0) + 1
        group?.set(day, forKey: "shield_day")
        group?.set(n, forKey: "shield_blocked")
    }
}

/// A DNS question in a UDP packet, and the answer sent back the same way.
private struct Query {
    let v6: Bool
    let src: Data, dst: Data
    let sport: UInt16, dport: UInt16
    let dns: Data

    static func parse(_ p: Data) -> Query? {
        let b = [UInt8](p)
        guard let first = b.first else { return nil }
        if first >> 4 == 4 {
            let ihl = Int(first & 0xf) * 4
            guard b.count >= ihl + 8, b[9] == 17 else { return nil }
            let dport = UInt16(b[ihl + 2]) << 8 | UInt16(b[ihl + 3])
            guard dport == 53 else { return nil }
            let sport = UInt16(b[ihl]) << 8 | UInt16(b[ihl + 1])
            let ulen = Int(UInt16(b[ihl + 4]) << 8 | UInt16(b[ihl + 5]))
            let end = min(b.count, ihl + ulen)
            guard end > ihl + 8 else { return nil }
            return Query(v6: false, src: Data(b[12..<16]), dst: Data(b[16..<20]), sport: sport, dport: dport, dns: Data(b[(ihl + 8)..<end]))
        }
        if first >> 4 == 6 {
            guard b.count >= 48, b[6] == 17 else { return nil }
            let dport = UInt16(b[42]) << 8 | UInt16(b[43])
            guard dport == 53 else { return nil }
            let sport = UInt16(b[40]) << 8 | UInt16(b[41])
            let ulen = Int(UInt16(b[44]) << 8 | UInt16(b[45]))
            let end = min(b.count, 40 + ulen)
            guard end > 48 else { return nil }
            return Query(v6: true, src: Data(b[8..<24]), dst: Data(b[24..<40]), sport: sport, dport: dport, dns: Data(b[48..<end]))
        }
        return nil
    }

    private static func sum(_ d: [UInt8], _ initial: UInt32 = 0) -> UInt32 {
        var s = initial
        var i = 0
        while i + 1 < d.count { s += UInt32(d[i]) << 8 | UInt32(d[i + 1]); i += 2 }
        if i < d.count { s += UInt32(d[i]) << 8 }
        return s
    }
    private static func fold(_ s0: UInt32) -> UInt16 {
        var s = s0
        while s >> 16 != 0 { s = (s & 0xffff) + (s >> 16) }
        return ~UInt16(s & 0xffff)
    }

    func reply(_ answer: Data) -> Data {
        let len = 8 + answer.count
        var udp = [UInt8](repeating: 0, count: 8)
        udp[0] = UInt8(dport >> 8); udp[1] = UInt8(dport & 0xff)
        udp[2] = UInt8(sport >> 8); udp[3] = UInt8(sport & 0xff)
        udp[4] = UInt8(len >> 8); udp[5] = UInt8(len & 0xff)
        udp += [UInt8](answer)
        if !v6 {
            var ip = [UInt8](repeating: 0, count: 20)
            ip[0] = 0x45; ip[8] = 64; ip[9] = 17
            let total = 20 + len
            ip[2] = UInt8(total >> 8); ip[3] = UInt8(total & 0xff)
            ip.replaceSubrange(12..<16, with: dst)
            ip.replaceSubrange(16..<20, with: src)
            let c = Query.fold(Query.sum(ip))
            ip[10] = UInt8(c >> 8); ip[11] = UInt8(c & 0xff)
            return Data(ip + udp) // UDP checksum 0 is allowed on IPv4
        }
        var ip = [UInt8](repeating: 0, count: 40)
        ip[0] = 0x60
        ip[4] = UInt8(len >> 8); ip[5] = UInt8(len & 0xff)
        ip[6] = 17; ip[7] = 64
        ip.replaceSubrange(8..<24, with: dst)
        ip.replaceSubrange(24..<40, with: src)
        var s = Query.sum(Array(ip[8..<40]))
        s += UInt32(len) + 17
        s = Query.sum(udp, s)
        var c = Query.fold(s)
        if c == 0 { c = 0xffff }
        udp[6] = UInt8(c >> 8); udp[7] = UInt8(c & 0xff)
        return Data(ip + udp)
    }
}
