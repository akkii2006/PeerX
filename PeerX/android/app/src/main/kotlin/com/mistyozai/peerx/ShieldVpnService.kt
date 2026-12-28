package com.mistyozai.peerx

import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.ParcelFileDescriptor
import android.util.Base64
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.URL
import java.security.SecureRandom
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * PeerX Shield on Android: a VPN that only carries DNS. The phone's DNS server
 * becomes 10.111.0.1 (and fd11::1); each lookup sent there is sealed with the
 * session key and asked of the Pi, which answers (or blocks). Nothing else
 * goes through it. If the Pi can't be reached, or Shield is paused, lookups go
 * straight to Quad9 instead, so the internet never stops working.
 */
class ShieldVpnService : VpnService() {
    companion object {
        const val PREFS = "peerx_shield"
        const val ACTION_START = "start"
        const val ACTION_STOP = "stop"
        const val ACTION_RELOAD = "reload"
        @Volatile var running = false

        fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        fun today(): String = SimpleDateFormat("yyyyMMdd", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date())
    }

    private var tun: ParcelFileDescriptor? = null
    private var reader: Thread? = null
    private val pool = Executors.newFixedThreadPool(6)
    private val rnd = SecureRandom()
    @Volatile private var sid = ""
    @Volatile private var key: ByteArray = ByteArray(0)
    @Volatile private var url = ""
    @Volatile private var pauseUntil = 0L
    private var vpn: VpnLink? = null
    @Volatile private var allow = listOf<String>()
    private var activeMode = ""

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> { stopTunnel(); stopSelf(); return START_NOT_STICKY }
            ACTION_RELOAD -> {
                load()
                if (tun != null && modeWanted() != activeMode) { stopTunnel(); startTunnel() }
                else if (tun == null) startTunnel()
                else vpn?.apply(vpnSettings())
                return START_STICKY
            }
        }
        load()
        if (tun != null && modeWanted() != activeMode) stopTunnel()
        if (tun == null) startTunnel()
        return START_STICKY
    }

    override fun onRevoke() {
        stopTunnel()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopTunnel()
        pool.shutdownNow()
        super.onDestroy()
    }

    private fun load() {
        val p = prefs(this)
        sid = p.getString("sid", "") ?: ""
        key = try { Base64.decode(p.getString("key", "") ?: "", Base64.DEFAULT) } catch (_: Exception) { ByteArray(0) }
        url = p.getString("url", "") ?: ""
        pauseUntil = p.getLong("pause", 0L)
        allow = try { val a = org.json.JSONArray(p.getString("allow", "[]") ?: "[]"); (0 until a.length()).map { a.optString(it).lowercase() } } catch (_: Exception) { listOf() }
    }

    private fun modeWanted() = prefs(this).getString("mode", "") ?: ""
    private fun vpnConfig(): org.json.JSONObject = try { org.json.JSONObject(prefs(this).getString("vpn_cfg", "{}") ?: "{}") } catch (_: Exception) { org.json.JSONObject() }
    private fun vpnSettings(): org.json.JSONObject = try { org.json.JSONObject(prefs(this).getString("vpn_set", "{}") ?: "{}") } catch (_: Exception) { org.json.JSONObject() }

    /** The VPN server said no (turned off): stop carrying anything until the app sets things again. */
    fun vpnRefused() {
        prefs(this).edit().putString("mode", "").apply()
        stopTunnel()
        stopSelf()
    }

    private fun startVpn() {
        val cfg = vpnConfig()
        val set = vpnSettings()
        for (k in set.keys()) cfg.put(k, set.get(k))
        if (!VpnLink.valid(cfg) || prefs(this).getString("vpn_off", null) != null) return
        val link = VpnLink(this, cfg)
        val b = Builder()
            .setSession("PeerX VPN")
            .addAddress(link.ip4, 32)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("10.77.0.53")
            .setMtu(1420)
            .setBlocking(true)
        try {
            if (link.ip6.isNotEmpty()) { b.addAddress(link.ip6, 128); b.addRoute("::", 0) }
        } catch (_: Exception) {}
        val fd = b.establish() ?: return
        tun = fd
        vpn = link
        activeMode = "vpn"
        running = true
        link.start(fd)
    }

    private fun startTunnel() {
        if (modeWanted() == "vpn") { startVpn(); return }
        activeMode = ""
        val b = Builder()
            .setSession("PeerX Shield")
            .addAddress("10.111.0.2", 32)
            .addRoute("10.111.0.1", 32)
            .addDnsServer("10.111.0.1")
            .setMtu(1500)
            .setBlocking(true)
        try {
            b.addAddress("fd11::2", 128)
            b.addRoute("fd11::1", 128)
            b.addDnsServer("fd11::1")
        } catch (_: Exception) {}
        val fd = b.establish() ?: return
        tun = fd
        running = true
        reader = Thread({ readLoop(fd) }, "shield").also { it.start() }
    }

    private fun stopTunnel() {
        running = false
        vpn?.stop()
        vpn = null
        try { tun?.close() } catch (_: Exception) {}
        tun = null
        reader?.interrupt()
        reader = null
    }

    private fun readLoop(fd: ParcelFileDescriptor) {
        val input = FileInputStream(fd.fileDescriptor)
        val output = FileOutputStream(fd.fileDescriptor)
        val buf = ByteArray(32767)
        while (running) {
            val n = try { input.read(buf) } catch (_: Exception) { -1 }
            if (n <= 0) { if (!running) break; continue }
            val packet = buf.copyOf(n)
            val q = parse(packet) ?: continue
            pool.execute {
                val answer = resolve(q.dns)
                if (answer != null) {
                    val out = reply(q, answer)
                    synchronized(output) { try { output.write(out) } catch (_: Exception) {} }
                }
            }
        }
    }

    // ── Packets ──

    private class Query(val v6: Boolean, val src: ByteArray, val dst: ByteArray, val sport: Int, val dport: Int, val dns: ByteArray)

    private fun parse(p: ByteArray): Query? {
        if (p.isEmpty()) return null
        val version = (p[0].toInt() shr 4) and 0xf
        if (version == 4) {
            val ihl = (p[0].toInt() and 0xf) * 4
            if (p.size < ihl + 8 || (p[9].toInt() and 0xff) != 17) return null
            val dport = ((p[ihl + 2].toInt() and 0xff) shl 8) or (p[ihl + 3].toInt() and 0xff)
            if (dport != 53) return null
            val sport = ((p[ihl].toInt() and 0xff) shl 8) or (p[ihl + 1].toInt() and 0xff)
            val ulen = ((p[ihl + 4].toInt() and 0xff) shl 8) or (p[ihl + 5].toInt() and 0xff)
            val end = minOf(p.size, ihl + ulen)
            if (end <= ihl + 8) return null
            return Query(false, p.copyOfRange(12, 16), p.copyOfRange(16, 20), sport, dport, p.copyOfRange(ihl + 8, end))
        }
        if (version == 6) {
            if (p.size < 48 || (p[6].toInt() and 0xff) != 17) return null
            val dport = ((p[42].toInt() and 0xff) shl 8) or (p[43].toInt() and 0xff)
            if (dport != 53) return null
            val sport = ((p[40].toInt() and 0xff) shl 8) or (p[41].toInt() and 0xff)
            val ulen = ((p[44].toInt() and 0xff) shl 8) or (p[45].toInt() and 0xff)
            val end = minOf(p.size, 40 + ulen)
            if (end <= 48) return null
            return Query(true, p.copyOfRange(8, 24), p.copyOfRange(24, 40), sport, dport, p.copyOfRange(48, end))
        }
        return null
    }

    private fun sum(data: ByteArray, start: Int, len: Int, init: Long = 0L): Long {
        var s = init
        var i = start
        while (i + 1 < start + len) { s += ((data[i].toInt() and 0xff) shl 8) or (data[i + 1].toInt() and 0xff); i += 2 }
        if (i < start + len) s += (data[i].toInt() and 0xff) shl 8
        return s
    }
    private fun fold(s0: Long): Int {
        var s = s0
        while (s shr 16 != 0L) s = (s and 0xffff) + (s shr 16)
        return (s.inv() and 0xffff).toInt()
    }

    /** The answer as a packet back to whoever asked (addresses and ports swapped). */
    private fun reply(q: Query, dns: ByteArray): ByteArray {
        val udpLen = 8 + dns.size
        val udp = ByteArray(udpLen)
        udp[0] = (q.dport shr 8).toByte(); udp[1] = q.dport.toByte()
        udp[2] = (q.sport shr 8).toByte(); udp[3] = q.sport.toByte()
        udp[4] = (udpLen shr 8).toByte(); udp[5] = udpLen.toByte()
        System.arraycopy(dns, 0, udp, 8, dns.size)
        if (!q.v6) {
            val ip = ByteArray(20)
            ip[0] = 0x45; ip[8] = 64; ip[9] = 17
            val total = 20 + udpLen
            ip[2] = (total shr 8).toByte(); ip[3] = total.toByte()
            System.arraycopy(q.dst, 0, ip, 12, 4)
            System.arraycopy(q.src, 0, ip, 16, 4)
            val c = fold(sum(ip, 0, 20))
            ip[10] = (c shr 8).toByte(); ip[11] = c.toByte()
            return ip + udp // UDP checksum 0: allowed on IPv4
        }
        val ip = ByteArray(40)
        ip[0] = 0x60
        ip[4] = (udpLen shr 8).toByte(); ip[5] = udpLen.toByte()
        ip[6] = 17; ip[7] = 64
        System.arraycopy(q.dst, 0, ip, 8, 16)
        System.arraycopy(q.src, 0, ip, 24, 16)
        // IPv6 needs the UDP checksum (pseudo-header + UDP).
        var s = sum(ip, 8, 32)
        s += udpLen.toLong() + 17
        s = sum(udp, 0, udpLen, s)
        var c = fold(s)
        if (c == 0) c = 0xffff
        udp[6] = (c shr 8).toByte(); udp[7] = c.toByte()
        return ip + udp
    }

    // ── Lookups ──

    private fun nameIn(q: ByteArray): String? {
        var i = 12
        val labels = ArrayList<String>()
        while (i < q.size) {
            val len = q[i].toInt() and 0xff
            if (len == 0) break
            if (len and 0xc0 != 0 || i + 1 + len > q.size) return null
            labels.add(String(q, i + 1, len, Charsets.UTF_8).lowercase())
            i += 1 + len
        }
        return if (labels.isEmpty()) null else labels.joinToString(".")
    }

    private fun resolve(query: ByteArray): ByteArray? {
        val name = nameIn(query)
        if (name != null && allow.any { name == it || name.endsWith(".$it") }) return direct(query)
        if (System.currentTimeMillis() >= pauseUntil && sid.isNotEmpty() && key.size == 32 && url.isNotEmpty()) {
            val viaPi = askPi(query)
            if (viaPi != null) return viaPi
        }
        return direct(query)
    }

    private fun askPi(query: ByteArray): ByteArray? {
        return try {
            val iv = ByteArray(12).also { rnd.nextBytes(it) }
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, iv))
            c.updateAAD("px-shield-q".toByteArray())
            val body = iv + c.doFinal(query)
            val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                connectTimeout = 4000
                readTimeout = 4000
                setRequestProperty("content-type", "application/octet-stream")
                setRequestProperty("x-sid", sid)
            }
            conn.outputStream.use { it.write(body) }
            if (conn.responseCode == 403) { load(); return null } // a newer session may be waiting
            if (conn.responseCode != 200) return null
            val r = conn.inputStream.use { it.readBytes() }
            if (r.size < 29) return null
            val d = Cipher.getInstance("AES/GCM/NoPadding")
            d.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, r.copyOfRange(0, 12)))
            d.updateAAD("px-shield-a".toByteArray())
            val plain = d.doFinal(r.copyOfRange(12, r.size))
            if (plain[0].toInt() == 1) countBlocked()
            plain.copyOfRange(1, plain.size)
        } catch (_: Exception) {
            null
        }
    }

    /** Straight to Quad9 (outside the tunnel): only when the Pi can't answer, or while paused. */
    private fun direct(query: ByteArray): ByteArray? {
        for (server in arrayOf("9.9.9.9", "149.112.112.112")) {
            try {
                DatagramSocket().use { s ->
                    protect(s)
                    s.soTimeout = 3000
                    s.send(DatagramPacket(query, query.size, InetAddress.getByName(server), 53))
                    val buf = ByteArray(4096)
                    val p = DatagramPacket(buf, buf.size)
                    s.receive(p)
                    return buf.copyOf(p.length)
                }
            } catch (_: Exception) {}
        }
        return null
    }

    @Synchronized private fun countBlocked() {
        val p = prefs(this)
        val day = today()
        val n = if (p.getString("day", "") == day) p.getInt("blocked", 0) + 1 else 1
        p.edit().putString("day", day).putInt("blocked", n).apply()
    }
}
