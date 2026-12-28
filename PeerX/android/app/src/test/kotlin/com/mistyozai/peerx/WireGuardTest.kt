package com.mistyozai.peerx

import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.util.Base64

class WireGuardTest {
    private fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it) }

    @Test fun blake2sMatchesKnownValues() {
        assertEquals("508c5e8c327c14e2e1a72ba34eeb452f37458b209ed63a294d999b4c86675982", hex(WG.hash("abc".toByteArray())))
        assertEquals("1f946dc212a39570bc06fd378517a91e", hex(WG.hash("hello".toByteArray(), outLen = 16, key = ByteArray(32) { it.toByte() })))
    }

    /** Byte for byte the same as the iPhone's (WireGuard.swift) for the same inputs. */
    @Test fun initiationMatchesIphone() {
        val p = WGPeer(ByteArray(32) { 7 }, Base64.getDecoder().decode("EvnXHN/9Eqz0MYPhmFWfjbvaOEIGL5G+oxbjgzg3gCM="))
        val m = p.initiation(ByteArray(32) { 9 }, 0x01020304, ByteArray(12) { 0x40 })!!
        assertEquals("010000000403020157db4b359f23ae5e146e4e2512056704722506348c150c14753d0c933d04d4217c6588be3fbe8f3b5d866f1f18c0da4d82d7e5b6f71c9e1810aa43a283c399cbdff5987befc665018aa43d89bc84b532c4cd97993df3079476069d8359340e7ad94ceec22e84341975b97a0db36c3a35b1dc8518b95edc1f942f518000000000000000000000000000000000", hex(m))
    }

    /** Live: a handshake with a real VPN server and a DNS lookup through it (PX_WG_TEST="priv host serverKey ip4 resolver"). */
    @Test fun liveHandshakeAndLookup() {
        val f = java.io.File(System.getProperty("user.home"), ".px_wg_test")
        val env = System.getenv("PX_WG_TEST") ?: (if (f.exists()) f.readText().trim() else null)
        assumeTrue(env != null)
        val (priv, host, skey, ip4, resolver) = env!!.split(" ")
        val peer = WGPeer(Base64.getDecoder().decode(priv), Base64.getDecoder().decode(skey))
        val s = DatagramSocket()
        s.soTimeout = 4000
        s.connect(InetAddress.getByName(host), 51820)
        val init = peer.initiation()!!
        s.send(DatagramPacket(init, init.size))
        val buf = ByteArray(2048)
        val r = DatagramPacket(buf, buf.size)
        s.receive(r)
        assert(peer.take(buf, r.length) is WGPeer.Got.HandshakeDone)
        peer.seal(ByteArray(0))!!.let { s.send(DatagramPacket(it, it.size)) }
        var dns = byteArrayOf(0x12, 0x34, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0)
        for (l in "example.com".split(".")) dns += byteArrayOf(l.length.toByte()) + l.toByteArray()
        dns += byteArrayOf(0, 0, 1, 0, 1)
        val ulen = 8 + dns.size
        val udp = byteArrayOf(0xc0.toByte(), 1, 0, 53, (ulen shr 8).toByte(), ulen.toByte(), 0, 0) + dns
        val src = ip4.split(".").map { it.toInt().toByte() }.toByteArray()
        val dst = resolver.split(".").map { it.toInt().toByte() }.toByteArray()
        val ip = byteArrayOf(0x45, 0, ((20 + ulen) shr 8).toByte(), (20 + ulen).toByte(), 0, 0, 0, 0, 64, 17, 0, 0) + src + dst
        val c = Pkt.fold(Pkt.sum(ip, 0, 20))
        ip[10] = (c shr 8).toByte(); ip[11] = c.toByte()
        peer.seal(ip + udp)!!.let { s.send(DatagramPacket(it, it.size)) }
        var answered = false
        for (i in 0 until 5) {
            val p = DatagramPacket(buf, buf.size)
            s.receive(p)
            val got = peer.take(buf, p.length)
            if (got is WGPeer.Got.Packet && got.data.size > 28) { answered = (got.data[28 + 7].toInt() and 0xff) > 0; break }
        }
        assert(answered)
    }
}
