package com.mistyozai.peerx

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Base64
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.URL
import java.security.MessageDigest
import java.security.cert.X509Certificate
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.X509TrustManager

/**
 * The PeerX VPN inside the Shield service (the same as VpnTunnel.swift on
 * iPhone): every packet goes to the chosen VPN server over WireGuard. DNS goes
 * to 10.77.0.53 on the phone; each lookup is sent to the server's plain
 * resolver or the one for the Shield level, so a site allowed on this phone is
 * never blocked and the server never learns which. Renews its ticket by itself
 * every 15 minutes, even with the app closed.
 */
class VpnLink(private val svc: VpnService, cfg: JSONObject) {
    val host = cfg.optString("host")
    private val port = cfg.optInt("port", 51820)
    private val serverKey = Base64.decode(cfg.optString("skey"), Base64.DEFAULT)
    private val gate = cfg.optInt("gate", 443)
    private val fp = cfg.optString("fp").lowercase()
    private val pi = cfg.optString("pi")
    private val pass = cfg.optString("pass")
    private val priv = Base64.decode(cfg.optString("priv"), Base64.DEFAULT)
    private val name = cfg.optString("name")
    val ip4 = cfg.optString("ip4")
    val ip6 = cfg.optString("ip6")
    @Volatile private var shieldOn = true
    @Volatile private var level = 1
    @Volatile private var pause = 0L
    @Volatile private var allowedByAdmin = true
    @Volatile private var allow = listOf<String>()

    private val peer = WGPeer(priv, serverKey)
    private val lock = Any()
    private var sock: DatagramSocket? = null
    private var out: FileOutputStream? = null
    @Volatile private var running = false
    @Volatile private var lastSent = 0L
    @Volatile private var lastRenew = System.currentTimeMillis()
    @Volatile private var renewFailed = false
    private val timer = Executors.newSingleThreadScheduledExecutor()
    private val net = Executors.newSingleThreadExecutor()
    private var threads = listOf<Thread>()

    companion object {
        val DNS = byteArrayOf(10, 77, 0, 53)
        fun valid(cfg: JSONObject) = cfg.optString("host").isNotEmpty() && cfg.optString("ip4").isNotEmpty() && cfg.optString("priv").isNotEmpty()
    }

    init { apply(cfg) }

    fun apply(c: JSONObject) {
        if (c.has("shieldOn")) shieldOn = c.optBoolean("shieldOn", true)
        if (c.has("level")) level = c.optInt("level", 1).coerceIn(1, 3)
        if (c.has("pause")) pause = c.optLong("pause", 0L)
        if (c.has("sh")) allowedByAdmin = c.optBoolean("sh", true)
        val a = c.optJSONArray("allow")
        if (a != null) allow = (0 until a.length()).map { a.optString(it).lowercase() }
    }

    fun start(fd: ParcelFileDescriptor) {
        running = true
        val s = DatagramSocket()
        svc.protect(s)
        s.connect(InetAddress.getByName(host), port)
        sock = s
        out = FileOutputStream(fd.fileDescriptor)
        val input = FileInputStream(fd.fileDescriptor)
        threads = listOf(
            Thread({ readTun(input) }, "vpn-tun"),
            Thread({ readUdp(s) }, "vpn-udp"),
        )
        threads.forEach { it.start() }
        synchronized(lock) { peer.initiation()?.let { send(it) } }
        timer.scheduleAtFixedRate({ tick() }, 1, 1, TimeUnit.SECONDS)
        timer.schedule({ renew() }, 2, TimeUnit.SECONDS)
    }

    fun stop() {
        running = false
        timer.shutdownNow()
        net.shutdownNow()
        try { sock?.close() } catch (_: Exception) {}
        threads.forEach { it.interrupt() }
    }

    private fun send(d: ByteArray) {
        try { sock?.send(DatagramPacket(d, d.size)); lastSent = System.currentTimeMillis() } catch (_: Exception) {}
    }

    private fun tick() {
        if (!running) return
        synchronized(lock) {
            if (peer.wantsRekey) peer.initiation()?.let { send(it) }
            else if (peer.ready && System.currentTimeMillis() - lastSent > 25_000) peer.seal(ByteArray(0))?.let { send(it) }
        }
        if (System.currentTimeMillis() - lastRenew > (if (renewFailed) 120_000L else 15 * 60_000L)) renew()
    }

    private fun readUdp(s: DatagramSocket) {
        val buf = ByteArray(65535)
        while (running) {
            val p = DatagramPacket(buf, buf.size)
            try { s.receive(p) } catch (_: Exception) { if (!running) break; Thread.sleep(200); continue }
            val got = synchronized(lock) { peer.take(buf, p.length) }
            when (got) {
                is WGPeer.Got.HandshakeDone -> synchronized(lock) { peer.seal(ByteArray(0))?.let { send(it) } }
                is WGPeer.Got.Packet -> if (got.data.isNotEmpty()) inbound(got.data)
                else -> {}
            }
        }
    }

    private fun readTun(input: FileInputStream) {
        val buf = ByteArray(32767)
        while (running) {
            val n = try { input.read(buf) } catch (_: Exception) { -1 }
            if (n <= 0) { if (!running) break; Thread.sleep(5); continue }
            outbound(buf.copyOf(n))
        }
    }

    private fun outbound(p: ByteArray) {
        if (p.size >= 20 && (p[0].toInt() shr 4) == 4 && p[16] == DNS[0] && p[17] == DNS[1] && p[18] == DNS[2] && p[19] == DNS[3]) {
            Pkt.setAddr(p, true, resolverFor(p))
        }
        synchronized(lock) {
            if (!peer.ready) { if (peer.wantsRekey) peer.initiation()?.let { send(it) }; return }
            peer.seal(p)?.let { send(it) }
        }
    }

    private fun inbound(p: ByteArray) {
        if (p.size >= 28 && (p[0].toInt() shr 4) == 4 && p[12].toInt() == 10 && p[13].toInt() == 77 && p[14].toInt() == 0 && p[15].toInt() in 10..13) {
            if (p[15].toInt() != 10 && Pkt.isBlockedAnswer(p)) countBlocked()
            Pkt.setAddr(p, false, DNS)
        }
        try { synchronized(this) { out?.write(p) } } catch (_: Exception) {}
    }

    private fun resolverFor(p: ByteArray): ByteArray {
        val plain = byteArrayOf(10, 77, 0, 10)
        val blocking = shieldOn && allowedByAdmin && System.currentTimeMillis() >= pause
        if (!blocking) return plain
        if ((p[9].toInt() and 0xff) == 17) {
            val name = Pkt.dnsName(p)
            if (name != null && allow.any { name == it || name.endsWith(".$it") }) return plain
        }
        return byteArrayOf(10, 77, 0, (10 + level).toByte())
    }

    // ── Renewing the ticket ──

    @Volatile private var renewing = false

    private fun renew() {
        if (renewing || !running) return
        renewing = true
        lastRenew = System.currentTimeMillis()
        try {
            net.execute {
                try {
                    val (status, j) = post(URL("$pi/vpn/renew"), JSONObject().put("pass", pass), false)
                    if (status == 403 && j.optBoolean("off")) { turnedOff(j.optString("error", "VPN is off for your account")); return@execute }
                    if (status != 200) { renewFailed = true; return@execute }
                    val (s2, info) = post(URL("https://$host:$gate/join"), JSONObject().put("ticket", j.optString("ticket")).put("sig", j.optString("sig")), true)
                    renewFailed = s2 != 200
                    if (s2 == 200) {
                        info.put("name", name).put("at", System.currentTimeMillis())
                        ShieldVpnService.prefs(svc).edit().putString("vpn_info", info.toString()).apply()
                    }
                } catch (_: Exception) {
                    renewFailed = true
                } finally { renewing = false }
            }
        } catch (_: Exception) { renewing = false }
    }

    private fun post(u: URL, body: JSONObject, pinned: Boolean): Pair<Int, JSONObject> {
        val c = u.openConnection() as HttpURLConnection
        if (pinned && c is HttpsURLConnection) {
            val tm = object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
                override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
                    val got = MessageDigest.getInstance("SHA-256").digest(chain[0].encoded).joinToString("") { "%02x".format(it) }
                    if (got != fp) throw java.security.cert.CertificateException("not this server")
                }
                override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
            }
            val ctx = SSLContext.getInstance("TLS")
            ctx.init(null, arrayOf(tm), null)
            c.sslSocketFactory = ctx.socketFactory
            c.hostnameVerifier = javax.net.ssl.HostnameVerifier { _, _ -> true } // the pin above is the check
        }
        c.requestMethod = "POST"
        c.doOutput = true
        c.connectTimeout = 15000
        c.readTimeout = 15000
        c.setRequestProperty("content-type", "application/json")
        c.outputStream.use { it.write(body.toString().toByteArray()) }
        val status = c.responseCode
        val text = try { (if (status < 400) c.inputStream else c.errorStream)?.use { it.readBytes().toString(Charsets.UTF_8) } ?: "{}" } catch (_: Exception) { "{}" }
        return status to (try { JSONObject(text) } catch (_: Exception) { JSONObject() })
    }

    private fun turnedOff(why: String) {
        ShieldVpnService.prefs(svc).edit().putString("vpn_off", why).apply()
        try {
            val nm = svc.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(NotificationChannel("vpn", "VPN", NotificationManager.IMPORTANCE_DEFAULT))
            val n = NotificationCompat.Builder(svc, "vpn")
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle("PeerX VPN")
                .setContentText(why)
                .setAutoCancel(true)
                .build()
            nm.notify(7731, n)
        } catch (_: Exception) {}
        (svc as? ShieldVpnService)?.vpnRefused()
    }

    private fun countBlocked() {
        val p = ShieldVpnService.prefs(svc)
        val day = ShieldVpnService.today()
        synchronized(VpnLink::class.java) {
            val n = if (p.getString("day", "") == day) p.getInt("blocked", 0) + 1 else 1
            p.edit().putString("day", day).putInt("blocked", n).apply()
        }
    }
}

/** Small changes to IPv4 packets: the DNS address, and checksums after. */
object Pkt {
    fun setAddr(p: ByteArray, dst: Boolean, a: ByteArray) {
        System.arraycopy(a, 0, p, if (dst) 16 else 12, 4)
        val ihl = (p[0].toInt() and 0xf) * 4
        p[10] = 0; p[11] = 0
        val c = fold(sum(p, 0, ihl))
        p[10] = (c shr 8).toByte(); p[11] = c.toByte()
        val total = minOf(p.size, ((p[2].toInt() and 0xff) shl 8) or (p[3].toInt() and 0xff))
        val proto = p[9].toInt() and 0xff
        if (proto == 17 && total >= ihl + 8) {
            p[ihl + 6] = 0; p[ihl + 7] = 0
        } else if (proto == 6 && total >= ihl + 20) {
            p[ihl + 16] = 0; p[ihl + 17] = 0
            var s = sum(p, 12, 8)
            s += 6 + (total - ihl).toLong()
            s = sum(p, ihl, total - ihl, s)
            val t = fold(s)
            p[ihl + 16] = (t shr 8).toByte(); p[ihl + 17] = t.toByte()
        }
    }
    fun sum(d: ByteArray, start: Int, len: Int, init: Long = 0L): Long {
        var s = init
        var i = start
        val end = start + len
        while (i + 1 < end) { s += ((d[i].toInt() and 0xff) shl 8) or (d[i + 1].toInt() and 0xff); i += 2 }
        if (i < end) s += (d[i].toInt() and 0xff) shl 8
        return s
    }
    fun fold(s0: Long): Int {
        var s = s0
        while (s shr 16 != 0L) s = (s and 0xffff) + (s shr 16)
        return (s.inv() and 0xffff).toInt()
    }
    fun dnsName(p: ByteArray): String? {
        val ihl = (p[0].toInt() and 0xf) * 4
        var i = ihl + 8 + 12
        val labels = ArrayList<String>()
        while (i < p.size) {
            val len = p[i].toInt() and 0xff
            if (len == 0) break
            if (len and 0xc0 != 0 || i + 1 + len > p.size) return null
            labels.add(String(p, i + 1, len, Charsets.UTF_8).lowercase())
            i += 1 + len
        }
        return if (labels.isEmpty()) null else labels.joinToString(".")
    }
    fun isBlockedAnswer(p: ByteArray): Boolean {
        val ihl = (p[0].toInt() and 0xf) * 4
        if ((p[9].toInt() and 0xff) != 17 || p.size < ihl + 24) return false
        val d = ihl + 8
        if (p[d + 6].toInt() != 0 || p[d + 7].toInt() != 1) return false
        if ((p[d + 3].toInt() and 0x0f) != 0) return false
        return (p.size - 4 until p.size).all { p[it].toInt() == 0 }
    }
}
