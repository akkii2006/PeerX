import CryptoKit
import Foundation

// WireGuard (the protocol, as the client side), small and self-contained:
// Noise IKpsk2 handshake with X25519, ChaCha20-Poly1305 and BLAKE2s, then
// encrypted transport. Used by the PeerX VPN inside the Shield tunnel, so the
// tunnel can still see DNS lookups (to block, or allow a site) on the phone.

// MARK: - BLAKE2s

struct Blake2s {
    private static let iv: [UInt32] = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
    private static let sigma: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
        [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
        [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
        [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
        [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
        [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
        [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
        [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
        [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0],
    ]
    private var h: [UInt32]
    private var t: UInt64 = 0
    private var buf = [UInt8]()
    private let outLen: Int

    init(outLen: Int = 32, key: [UInt8] = []) {
        self.outLen = outLen
        h = Blake2s.iv
        h[0] ^= 0x01010000 ^ (UInt32(key.count) << 8) ^ UInt32(outLen)
        if !key.isEmpty {
            buf = key + [UInt8](repeating: 0, count: 64 - key.count)
        }
    }

    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

    private mutating func compress(_ block: ArraySlice<UInt8>, last: Bool) {
        var m = [UInt32](repeating: 0, count: 16)
        var i = block.startIndex
        for w in 0..<16 {
            m[w] = UInt32(block[i]) | UInt32(block[i + 1]) << 8 | UInt32(block[i + 2]) << 16 | UInt32(block[i + 3]) << 24
            i += 4
        }
        var v = h + Blake2s.iv
        v[12] ^= UInt32(truncatingIfNeeded: t)
        v[13] ^= UInt32(truncatingIfNeeded: t >> 32)
        if last { v[14] = ~v[14] }
        @inline(__always) func g(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ x: UInt32, _ y: UInt32) {
            v[a] = v[a] &+ v[b] &+ x; v[d] = Blake2s.rotr(v[d] ^ v[a], 16)
            v[c] = v[c] &+ v[d]; v[b] = Blake2s.rotr(v[b] ^ v[c], 12)
            v[a] = v[a] &+ v[b] &+ y; v[d] = Blake2s.rotr(v[d] ^ v[a], 8)
            v[c] = v[c] &+ v[d]; v[b] = Blake2s.rotr(v[b] ^ v[c], 7)
        }
        for r in 0..<10 {
            let s = Blake2s.sigma[r]
            g(0, 4, 8, 12, m[s[0]], m[s[1]])
            g(1, 5, 9, 13, m[s[2]], m[s[3]])
            g(2, 6, 10, 14, m[s[4]], m[s[5]])
            g(3, 7, 11, 15, m[s[6]], m[s[7]])
            g(0, 5, 10, 15, m[s[8]], m[s[9]])
            g(1, 6, 11, 12, m[s[10]], m[s[11]])
            g(2, 7, 8, 13, m[s[12]], m[s[13]])
            g(3, 4, 9, 14, m[s[14]], m[s[15]])
        }
        for k in 0..<8 { h[k] ^= v[k] ^ v[k + 8] }
    }

    mutating func update(_ data: [UInt8]) {
        for byte in data {
            if buf.count == 64 {
                t += 64
                compress(buf[0..<64], last: false)
                buf.removeAll(keepingCapacity: true)
            }
            buf.append(byte)
        }
    }

    mutating func finish() -> [UInt8] {
        t += UInt64(buf.count)
        let block = buf + [UInt8](repeating: 0, count: 64 - buf.count)
        compress(block[0..<64], last: true)
        var out = [UInt8]()
        for w in h { out += [UInt8(w & 0xff), UInt8(w >> 8 & 0xff), UInt8(w >> 16 & 0xff), UInt8(w >> 24 & 0xff)] }
        return Array(out[0..<outLen])
    }

    static func hash(_ parts: [UInt8]..., outLen: Int = 32, key: [UInt8] = []) -> [UInt8] {
        var b = Blake2s(outLen: outLen, key: key)
        for p in parts { b.update(p) }
        return b.finish()
    }
}

// MARK: - Noise helpers

enum WG {
    static let construction = Array("Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s".utf8)
    static let identifier = Array("WireGuard v1 zx2c4 Jason@zx2c4.com".utf8)
    static let labelMac1 = Array("mac1----".utf8)

    static func hmac(_ key: [UInt8], _ data: [UInt8]) -> [UInt8] {
        var k = key.count > 64 ? Blake2s.hash(key) : key
        k += [UInt8](repeating: 0, count: 64 - k.count)
        let ipad = k.map { $0 ^ 0x36 }, opad = k.map { $0 ^ 0x5c }
        return Blake2s.hash(opad, Blake2s.hash(ipad, data))
    }
    static func kdf(_ key: [UInt8], _ input: [UInt8], _ n: Int) -> [[UInt8]] {
        let t0 = hmac(key, input)
        var out = [[UInt8]]()
        var prev = [UInt8]()
        for i in 1...n {
            prev = hmac(t0, prev + [UInt8(i)])
            out.append(prev)
        }
        return out
    }
    static func nonce(_ counter: UInt64) -> [UInt8] {
        var n = [UInt8](repeating: 0, count: 4)
        for i in 0..<8 { n.append(UInt8(truncatingIfNeeded: counter >> (8 * UInt64(i)))) }
        return n
    }
    static func seal(_ key: [UInt8], _ counter: UInt64, _ plain: [UInt8], _ aad: [UInt8]) -> [UInt8]? {
        guard let n = try? ChaChaPoly.Nonce(data: nonce(counter)),
              let box = try? ChaChaPoly.seal(plain, using: SymmetricKey(data: key), nonce: n, authenticating: aad) else { return nil }
        return [UInt8](box.ciphertext) + [UInt8](box.tag)
    }
    static func open(_ key: [UInt8], _ counter: UInt64, _ sealed: ArraySlice<UInt8>, _ aad: [UInt8]) -> [UInt8]? {
        guard sealed.count >= 16, let n = try? ChaChaPoly.Nonce(data: nonce(counter)),
              let box = try? ChaChaPoly.SealedBox(nonce: n, ciphertext: sealed.dropLast(16), tag: sealed.suffix(16)),
              let plain = try? ChaChaPoly.open(box, using: SymmetricKey(data: key), authenticating: aad) else { return nil }
        return [UInt8](plain)
    }
    static func dh(_ priv: Curve25519.KeyAgreement.PrivateKey, _ pub: [UInt8]) -> [UInt8]? {
        guard let p = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: pub),
              let s = try? priv.sharedSecretFromKeyAgreement(with: p) else { return nil }
        return s.withUnsafeBytes { [UInt8]($0) }
    }
    static func le32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xff), UInt8(v >> 8 & 0xff), UInt8(v >> 16 & 0xff), UInt8(v >> 24 & 0xff)] }
    static func readLE32(_ b: [UInt8], _ i: Int) -> UInt32 { UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24 }
    static func readLE64(_ b: [UInt8], _ i: Int) -> UInt64 { var v: UInt64 = 0; for k in 0..<8 { v |= UInt64(b[i + k]) << (8 * UInt64(k)) }; return v }
    static func tai64n() -> [UInt8] {
        let now = Date().timeIntervalSince1970
        let secs = UInt64(0x400000000000000a) &+ UInt64(now)
        let nanos = UInt32((now - floor(now)) * 1e9)
        var out = [UInt8]()
        for i in (0..<8).reversed() { out.append(UInt8(truncatingIfNeeded: secs >> (8 * UInt64(i)))) }
        for i in (0..<4).reversed() { out.append(UInt8(truncatingIfNeeded: nanos >> (8 * UInt32(i)))) }
        return out
    }
}

// MARK: - A session with one server

final class WGPeer {
    struct Keypair {
        let send: [UInt8], recv: [UInt8]
        let localIndex: UInt32, remoteIndex: UInt32
        let born: Date
        var sendCounter: UInt64 = 0
        var maxRecv: UInt64 = 0
        var window: UInt64 = 0
        var gotAny = false
    }
    private struct Handshake {
        let ephemeral: Curve25519.KeyAgreement.PrivateKey
        let chain: [UInt8], hash: [UInt8]
        let localIndex: UInt32
        let sent: Date
    }

    let staticKey: Curve25519.KeyAgreement.PrivateKey
    let serverKey: [UInt8]
    private var handshake: Handshake?
    private(set) var current: Keypair?
    private var previous: Keypair?
    private var lastTimestamp = [UInt8]()

    static let rekeyAfter: TimeInterval = 120
    static let rejectAfter: TimeInterval = 180
    static let retryAfter: TimeInterval = 5

    init?(privateKey: [UInt8], serverKey: [UInt8]) {
        guard let k = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey), serverKey.count == 32 else { return nil }
        staticKey = k
        self.serverKey = serverKey
    }

    var handshaking: Bool { handshake.map { Date().timeIntervalSince($0.sent) < WGPeer.retryAfter } ?? false }
    var ready: Bool { current.map { Date().timeIntervalSince($0.born) < WGPeer.rejectAfter } ?? false }
    var wantsRekey: Bool { !handshaking && (current.map { Date().timeIntervalSince($0.born) > WGPeer.rekeyAfter } ?? true) }

    /// A handshake initiation message (148 bytes) to send.
    func initiation(fixedEphemeral: [UInt8]? = nil, fixedIndex: UInt32? = nil, fixedTime: [UInt8]? = nil) -> [UInt8]? {
        var c = Blake2s.hash(WG.construction)
        var h = Blake2s.hash(c, WG.identifier)
        h = Blake2s.hash(h, serverKey)
        let eph = fixedEphemeral.flatMap { try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: $0) } ?? Curve25519.KeyAgreement.PrivateKey()
        let ephPub = [UInt8](eph.publicKey.rawRepresentation)
        var index: UInt32 = 0
        repeat { index = fixedIndex ?? UInt32.random(in: 1...UInt32.max) } while fixedIndex == nil && (index == current?.localIndex || index == previous?.localIndex)
        var msg: [UInt8] = [1, 0, 0, 0] + WG.le32(index)
        c = WG.kdf(c, ephPub, 1)[0]
        msg += ephPub
        h = Blake2s.hash(h, ephPub)
        guard let es = WG.dh(eph, serverKey) else { return nil }
        var kk = WG.kdf(c, es, 2); c = kk[0]
        guard let encStatic = WG.seal(kk[1], 0, [UInt8](staticKey.publicKey.rawRepresentation), h) else { return nil }
        msg += encStatic
        h = Blake2s.hash(h, encStatic)
        guard let ss = WG.dh(staticKey, serverKey) else { return nil }
        kk = WG.kdf(c, ss, 2); c = kk[0]
        var ts = fixedTime ?? WG.tai64n()
        if ts.lexicographicallyPrecedes(lastTimestamp) || ts == lastTimestamp { ts = lastTimestamp; ts[11] &+= 1 }
        lastTimestamp = ts
        guard let encTs = WG.seal(kk[1], 0, ts, h) else { return nil }
        msg += encTs
        h = Blake2s.hash(h, encTs)
        let macKey = Blake2s.hash(WG.labelMac1, serverKey)
        msg += Blake2s.hash(msg, outLen: 16, key: macKey)
        msg += [UInt8](repeating: 0, count: 16)
        handshake = Handshake(ephemeral: eph, chain: c, hash: h, localIndex: index, sent: Date())
        return msg
    }

    /// Takes a handshake response; true if it completed the handshake.
    private func takeResponse(_ m: [UInt8]) -> Bool {
        guard m.count == 92, let hs = handshake, WG.readLE32(m, 8) == hs.localIndex else { return false }
        let remote = WG.readLE32(m, 4)
        let ephR = Array(m[12..<44])
        var c = WG.kdf(hs.chain, ephR, 1)[0]
        var h = Blake2s.hash(hs.hash, ephR)
        guard let ee = WG.dh(hs.ephemeral, ephR), let se = WG.dh(staticKey, ephR) else { return false }
        c = WG.kdf(c, ee, 1)[0]
        c = WG.kdf(c, se, 1)[0]
        let k3 = WG.kdf(c, [UInt8](repeating: 0, count: 32), 3)
        c = k3[0]
        h = Blake2s.hash(h, k3[1])
        let empty = m[44..<60]
        guard WG.open(k3[2], 0, empty, h) != nil else { return false }
        let t = WG.kdf(c, [], 2)
        previous = current
        current = Keypair(send: t[0], recv: t[1], localIndex: hs.localIndex, remoteIndex: remote, born: Date())
        handshake = nil
        return true
    }

    /// An IP packet (or a keepalive, if empty) sealed for the server.
    func seal(_ packet: [UInt8]) -> [UInt8]? {
        guard var kp = current, Date().timeIntervalSince(kp.born) < WGPeer.rejectAfter else { return nil }
        let counter = kp.sendCounter
        kp.sendCounter += 1
        current = kp
        let padded = packet.count % 16 == 0 ? packet : packet + [UInt8](repeating: 0, count: 16 - packet.count % 16)
        guard let body = WG.seal(kp.send, counter, padded, []) else { return nil }
        var out: [UInt8] = [4, 0, 0, 0] + WG.le32(kp.remoteIndex)
        for i in 0..<8 { out.append(UInt8(truncatingIfNeeded: counter >> (8 * UInt64(i)))) }
        return out + body
    }

    enum Got { case nothing, handshakeDone, packet([UInt8]) }

    /// What a datagram from the server means.
    func take(_ d: [UInt8]) -> Got {
        guard d.count >= 4 else { return .nothing }
        switch d[0] {
        case 2: return takeResponse(d) ? .handshakeDone : .nothing
        case 4:
            guard d.count >= 32 else { return .nothing }
            let idx = WG.readLE32(d, 4)
            let counter = WG.readLE64(d, 8)
            for which in 0..<2 {
                guard var kp = which == 0 ? current : previous, kp.localIndex == idx else { continue }
                if Date().timeIntervalSince(kp.born) > WGPeer.rejectAfter { return .nothing }
                // Seen already, or too old for the window: dropped.
                if kp.gotAny {
                    if counter + 64 <= kp.maxRecv { return .nothing }
                    if counter <= kp.maxRecv, (kp.window >> (kp.maxRecv - counter)) & 1 == 1 { return .nothing }
                }
                guard let plain = WG.open(kp.recv, counter, d[16...], []) else { return .nothing }
                if !kp.gotAny || counter > kp.maxRecv {
                    let shift = kp.gotAny ? counter - kp.maxRecv : 64
                    kp.window = shift >= 64 ? 1 : (kp.window << shift) | 1
                    kp.maxRecv = counter
                    kp.gotAny = true
                } else {
                    kp.window |= 1 << (kp.maxRecv - counter)
                }
                if which == 0 { current = kp } else { previous = kp }
                return .packet(WGPeer.unpad(plain))
            }
            return .nothing
        default:
            return .nothing
        }
    }

    /// The IP packet without the padding WireGuard added.
    static func unpad(_ p: [UInt8]) -> [UInt8] {
        guard let first = p.first else { return [] }
        if first >> 4 == 4, p.count >= 20 {
            let len = Int(p[2]) << 8 | Int(p[3])
            return len <= p.count ? Array(p[0..<len]) : p
        }
        if first >> 4 == 6, p.count >= 40 {
            let len = 40 + (Int(p[4]) << 8 | Int(p[5]))
            return len <= p.count ? Array(p[0..<len]) : p
        }
        return p
    }
}
