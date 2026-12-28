package com.mistyozai.peerx

import org.bouncycastle.crypto.digests.Blake2sDigest
import org.bouncycastle.crypto.modes.ChaCha20Poly1305
import org.bouncycastle.crypto.params.AEADParameters
import org.bouncycastle.crypto.params.KeyParameter
import org.bouncycastle.crypto.params.X25519PrivateKeyParameters
import org.bouncycastle.crypto.params.X25519PublicKeyParameters
import java.security.SecureRandom

/**
 * WireGuard (the protocol, as the client side): Noise IKpsk2 handshake with
 * X25519, ChaCha20-Poly1305 and BLAKE2s, then encrypted transport. The same
 * as WireGuard.swift on iPhone. Used by the PeerX VPN inside the Shield
 * service, so DNS lookups can still be blocked (or a site allowed) on the phone.
 */
object WG {
    private val CONSTRUCTION = "Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s".toByteArray()
    private val IDENTIFIER = "WireGuard v1 zx2c4 Jason@zx2c4.com".toByteArray()
    private val LABEL_MAC1 = "mac1----".toByteArray()
    val rnd = SecureRandom()

    fun hash(vararg parts: ByteArray, outLen: Int = 32, key: ByteArray? = null): ByteArray {
        val d = if (key == null) Blake2sDigest(outLen * 8) else Blake2sDigest(key, outLen, null, null)
        for (p in parts) d.update(p, 0, p.size)
        val out = ByteArray(outLen)
        d.doFinal(out, 0)
        return out
    }

    fun hmac(key: ByteArray, data: ByteArray): ByteArray {
        val k = (if (key.size > 64) hash(key) else key).copyOf(64)
        val ipad = ByteArray(64) { (k[it].toInt() xor 0x36).toByte() }
        val opad = ByteArray(64) { (k[it].toInt() xor 0x5c).toByte() }
        return hash(opad, hash(ipad, data))
    }

    fun kdf(key: ByteArray, input: ByteArray, n: Int): List<ByteArray> {
        val t0 = hmac(key, input)
        val out = ArrayList<ByteArray>()
        var prev = ByteArray(0)
        for (i in 1..n) {
            prev = hmac(t0, prev + byteArrayOf(i.toByte()))
            out.add(prev)
        }
        return out
    }

    private fun nonce(counter: Long): ByteArray {
        val n = ByteArray(12)
        for (i in 0 until 8) n[4 + i] = (counter ushr (8 * i)).toByte()
        return n
    }

    fun seal(key: ByteArray, counter: Long, plain: ByteArray, aad: ByteArray): ByteArray {
        val c = ChaCha20Poly1305()
        c.init(true, AEADParameters(KeyParameter(key), 128, nonce(counter), aad))
        val out = ByteArray(c.getOutputSize(plain.size))
        val n = c.processBytes(plain, 0, plain.size, out, 0)
        c.doFinal(out, n)
        return out
    }

    fun open(key: ByteArray, counter: Long, sealed: ByteArray, off: Int, len: Int, aad: ByteArray): ByteArray? {
        if (len < 16) return null
        return try {
            val c = ChaCha20Poly1305()
            c.init(false, AEADParameters(KeyParameter(key), 128, nonce(counter), aad))
            val out = ByteArray(c.getOutputSize(len))
            val n = c.processBytes(sealed, off, len, out, 0)
            c.doFinal(out, n)
            out
        } catch (_: Exception) { null }
    }

    fun dh(priv: ByteArray, pub: ByteArray): ByteArray? = try {
        val out = ByteArray(32)
        X25519PrivateKeyParameters(priv, 0).generateSecret(X25519PublicKeyParameters(pub, 0), out, 0)
        if (out.all { it.toInt() == 0 }) null else out
    } catch (_: Exception) { null }

    fun newPrivate(): ByteArray = X25519PrivateKeyParameters(rnd).encoded
    fun publicOf(priv: ByteArray): ByteArray = X25519PrivateKeyParameters(priv, 0).generatePublicKey().encoded

    fun le32(v: Int) = byteArrayOf(v.toByte(), (v ushr 8).toByte(), (v ushr 16).toByte(), (v ushr 24).toByte())
    fun readLE32(b: ByteArray, i: Int): Int = (b[i].toInt() and 0xff) or ((b[i + 1].toInt() and 0xff) shl 8) or ((b[i + 2].toInt() and 0xff) shl 16) or ((b[i + 3].toInt() and 0xff) shl 24)
    fun readLE64(b: ByteArray, i: Int): Long { var v = 0L; for (k in 0 until 8) v = v or ((b[i + k].toLong() and 0xff) shl (8 * k)); return v }

    fun tai64n(): ByteArray {
        val ms = System.currentTimeMillis()
        val secs = 0x400000000000000aL + ms / 1000
        val nanos = ((ms % 1000) * 1_000_000).toInt()
        val out = ByteArray(12)
        for (i in 0 until 8) out[i] = (secs ushr (8 * (7 - i))).toByte()
        for (i in 0 until 4) out[8 + i] = (nanos ushr (8 * (3 - i))).toByte()
        return out
    }

    val construction get() = CONSTRUCTION
    val identifier get() = IDENTIFIER
    val labelMac1 get() = LABEL_MAC1
}

/** A WireGuard session with one server. Not thread-safe: use from one thread (or lock). */
class WGPeer(private val priv: ByteArray, private val serverKey: ByteArray) {
    class Keypair(val send: ByteArray, val recv: ByteArray, val localIndex: Int, val remoteIndex: Int, val born: Long) {
        var sendCounter = 0L
        var maxRecv = 0L
        var window = 0L
        var gotAny = false
    }
    private class Handshake(val eph: ByteArray, val chain: ByteArray, val hash: ByteArray, val localIndex: Int, val sent: Long)

    private var hs: Handshake? = null
    var current: Keypair? = null; private set
    private var previous: Keypair? = null
    private var lastTs = ByteArray(12)
    private val pub = WG.publicOf(priv)

    companion object {
        const val REKEY_AFTER = 120_000L
        const val REJECT_AFTER = 180_000L
        const val RETRY_AFTER = 5_000L

        fun unpad(p: ByteArray): ByteArray {
            if (p.isEmpty()) return p
            val v = (p[0].toInt() shr 4) and 0xf
            if (v == 4 && p.size >= 20) {
                val len = ((p[2].toInt() and 0xff) shl 8) or (p[3].toInt() and 0xff)
                return if (len <= p.size) p.copyOf(len) else p
            }
            if (v == 6 && p.size >= 40) {
                val len = 40 + (((p[4].toInt() and 0xff) shl 8) or (p[5].toInt() and 0xff))
                return if (len <= p.size) p.copyOf(len) else p
            }
            return p
        }
    }

    private fun now() = System.currentTimeMillis()
    val handshaking get() = hs?.let { now() - it.sent < RETRY_AFTER } ?: false
    val ready get() = current?.let { now() - it.born < REJECT_AFTER } ?: false
    val wantsRekey get() = !handshaking && (current?.let { now() - it.born > REKEY_AFTER } ?: true)

    fun initiation(fixedEph: ByteArray? = null, fixedIndex: Int? = null, fixedTime: ByteArray? = null): ByteArray? {
        var c = WG.hash(WG.construction)
        var h = WG.hash(c, WG.identifier)
        h = WG.hash(h, serverKey)
        val eph = fixedEph ?: WG.newPrivate()
        val ephPub = WG.publicOf(eph)
        var index: Int
        do { index = fixedIndex ?: WG.rnd.nextInt() } while (fixedIndex == null && (index == 0 || index == current?.localIndex || index == previous?.localIndex))
        var msg = byteArrayOf(1, 0, 0, 0) + WG.le32(index)
        c = WG.kdf(c, ephPub, 1)[0]
        msg += ephPub
        h = WG.hash(h, ephPub)
        val es = WG.dh(eph, serverKey) ?: return null
        var kk = WG.kdf(c, es, 2); c = kk[0]
        val encStatic = WG.seal(kk[1], 0, pub, h)
        msg += encStatic
        h = WG.hash(h, encStatic)
        val ss = WG.dh(priv, serverKey) ?: return null
        kk = WG.kdf(c, ss, 2); c = kk[0]
        var ts = fixedTime ?: WG.tai64n()
        if (compare(ts, lastTs) <= 0) { ts = lastTs.copyOf(); ts[11] = (ts[11] + 1).toByte() }
        lastTs = ts
        val encTs = WG.seal(kk[1], 0, ts, h)
        msg += encTs
        h = WG.hash(h, encTs)
        val macKey = WG.hash(WG.labelMac1, serverKey)
        msg += WG.hash(msg, outLen = 16, key = macKey)
        msg += ByteArray(16)
        hs = Handshake(eph, c, h, index, now())
        return msg
    }

    private fun compare(a: ByteArray, b: ByteArray): Int {
        for (i in a.indices) { val d = (a[i].toInt() and 0xff) - (b[i].toInt() and 0xff); if (d != 0) return d }
        return 0
    }

    private fun takeResponse(m: ByteArray): Boolean {
        val s = hs ?: return false
        if (m.size != 92 || WG.readLE32(m, 8) != s.localIndex) return false
        val remote = WG.readLE32(m, 4)
        val ephR = m.copyOfRange(12, 44)
        var c = WG.kdf(s.chain, ephR, 1)[0]
        var h = WG.hash(s.hash, ephR)
        val ee = WG.dh(s.eph, ephR) ?: return false
        val se = WG.dh(priv, ephR) ?: return false
        c = WG.kdf(c, ee, 1)[0]
        c = WG.kdf(c, se, 1)[0]
        val k3 = WG.kdf(c, ByteArray(32), 3)
        c = k3[0]
        h = WG.hash(h, k3[1])
        WG.open(k3[2], 0, m, 44, 16, h) ?: return false
        val t = WG.kdf(c, ByteArray(0), 2)
        previous = current
        current = Keypair(t[0], t[1], s.localIndex, remote, now())
        hs = null
        return true
    }

    fun seal(packet: ByteArray): ByteArray? {
        val kp = current ?: return null
        if (now() - kp.born >= REJECT_AFTER) return null
        val counter = kp.sendCounter++
        val pad = if (packet.size % 16 == 0) 0 else 16 - packet.size % 16
        val body = WG.seal(kp.send, counter, if (pad == 0) packet else packet + ByteArray(pad), ByteArray(0))
        val out = ByteArray(16 + body.size)
        out[0] = 4
        System.arraycopy(WG.le32(kp.remoteIndex), 0, out, 4, 4)
        for (i in 0 until 8) out[8 + i] = (counter ushr (8 * i)).toByte()
        System.arraycopy(body, 0, out, 16, body.size)
        return out
    }

    sealed class Got { object Nothing : Got(); object HandshakeDone : Got(); class Packet(val data: ByteArray) : Got() }

    fun take(d: ByteArray, len: Int): Got {
        if (len < 4) return Got.Nothing
        when (d[0].toInt()) {
            2 -> return if (takeResponse(d.copyOf(len))) Got.HandshakeDone else Got.Nothing
            4 -> {
                if (len < 32) return Got.Nothing
                val idx = WG.readLE32(d, 4)
                val counter = WG.readLE64(d, 8)
                for (kp in listOfNotNull(current, previous)) {
                    if (kp.localIndex != idx) continue
                    if (now() - kp.born > REJECT_AFTER) return Got.Nothing
                    if (kp.gotAny) {
                        if (counter + 64 <= kp.maxRecv) return Got.Nothing
                        if (counter <= kp.maxRecv && (kp.window ushr (kp.maxRecv - counter).toInt()) and 1L == 1L) return Got.Nothing
                    }
                    val plain = WG.open(kp.recv, counter, d, 16, len - 16, ByteArray(0)) ?: return Got.Nothing
                    if (!kp.gotAny || counter > kp.maxRecv) {
                        val shift = if (kp.gotAny) counter - kp.maxRecv else 64
                        kp.window = if (shift >= 64) 1L else (kp.window shl shift.toInt()) or 1L
                        kp.maxRecv = counter
                        kp.gotAny = true
                    } else {
                        kp.window = kp.window or (1L shl (kp.maxRecv - counter).toInt())
                    }
                    return Got.Packet(unpad(plain))
                }
                return Got.Nothing
            }
        }
        return Got.Nothing
    }
}
