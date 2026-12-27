package com.mistyozai.peerx

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.workDataOf
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/**
 * PeerX updating itself on Android: a check every so often in the background,
 * the download (carrying on where it stopped), and the install through
 * Android's own installer, which lets an app update itself without asking
 * once it installed the version on the phone (Android 12 and newer).
 */
object Updater {
    private const val PREFS = "peerx_update"
    private const val WORK = "peerx-update"
    private const val CHANNEL = "peerx_updates"

    fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Settings from the app; (re)plans the background check. */
    fun configure(ctx: Context, base: String?, auto: Boolean, mobile: Boolean, charging: Boolean, hours: Int) {
        prefs(ctx).edit().apply {
            if (!base.isNullOrEmpty()) putString("base", base)
            putBoolean("auto", auto)
            putBoolean("mobile", mobile)
            putBoolean("charging", charging)
            putInt("hours", hours)
        }.apply()
        val wm = WorkManager.getInstance(ctx)
        if (!auto) {
            wm.cancelUniqueWork(WORK)
            return
        }
        val c = Constraints.Builder()
            .setRequiredNetworkType(if (mobile) NetworkType.CONNECTED else NetworkType.UNMETERED)
            .setRequiresCharging(charging)
            .build()
        val req = PeriodicWorkRequestBuilder<UpdateWorker>(hours.coerceIn(1, 24).toLong(), TimeUnit.HOURS)
            .setConstraints(c)
            .build()
        wm.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.UPDATE, req)
    }

    /**
     * The server asked every Android phone to get the newest PeerX now: it is
     * downloaded and checked in the background, then a notification says it's
     * ready. Installing stays with the person (a tap).
     */
    fun downloadNow(ctx: Context) {
        val req = OneTimeWorkRequestBuilder<UpdateWorker>()
            .setInputData(workDataOf("forced" to true))
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .build()
        WorkManager.getInstance(ctx).enqueueUniqueWork("peerx-update-now", ExistingWorkPolicy.KEEP, req)
    }

    fun currentBuild(ctx: Context): Long {
        val info = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
        return if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else @Suppress("DEPRECATION") info.versionCode.toLong()
    }

    /** Hands [apk] to Android's installer. */
    fun install(ctx: Context, apk: File) {
        val installer = ctx.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(ctx.packageName)
        if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        if (Build.VERSION.SDK_INT >= 34) params.setRequestUpdateOwnership(true)
        val id = installer.createSession(params)
        installer.openSession(id).use { s ->
            s.openWrite("base.apk", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                s.fsync(out)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val done = PendingIntent.getBroadcast(ctx, id, Intent(ctx, InstallReceiver::class.java), flags)
            s.commit(done.intentSender)
        }
    }

    fun notify(ctx: Context, title: String, tap: PendingIntent) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(NotificationChannel(CHANNEL, "Updates", NotificationManager.IMPORTANCE_DEFAULT))
        val n = NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(ctx.applicationInfo.icon)
            .setContentTitle(title)
            .setContentText("Tap to install")
            .setAutoCancel(true)
            .setContentIntent(tap)
            .build()
        nm.notify(7401, n)
    }

    fun openApp(ctx: Context): PendingIntent = PendingIntent.getActivity(ctx, 7402, Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE)
}

/** One background check: newer build? Fetch it, check it, install it. */
class UpdateWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    override fun doWork(): Result {
        val ctx = applicationContext
        val p = Updater.prefs(ctx)
        val base = p.getString("base", null) ?: return Result.success()
        // Asked by the server (the admin's button): download even with
        // automatic updates off, and only download.
        val forced = inputData.getBoolean("forced", false)
        if (!forced && !p.getBoolean("auto", true)) return Result.success()
        return try {
            val latest = JSONObject(get(URL("$base/app/latest")))
            val build = latest.getLong("build")
            val size = latest.getLong("size")
            val sum = latest.getString("sha256").lowercase()
            val dir = File(ctx.filesDir, "update").apply { mkdirs() }
            val current = Updater.currentBuild(ctx)
            // Already have it (or newer): tidy up.
            dir.listFiles()?.forEach { f -> Regex("PeerX-(\\d+)\\.apk").find(f.name)?.groupValues?.get(1)?.toLongOrNull()?.let { if (it <= current) f.delete() } }
            if (build <= current) return Result.success()
            val apk = File(dir, "PeerX-$build.apk")
            if (!apk.exists()) {
                val part = File(dir, "PeerX-$build.apk.part")
                val lock = File(dir, "PeerX-$build.apk.lock")
                // The app is fetching it right now: leave it to the app.
                val other = lock.takeIf { it.exists() }?.readText()?.trim()?.toLongOrNull() ?: 0L
                if (System.currentTimeMillis() - other < 20000) return Result.retry()
                lock.writeText(System.currentTimeMillis().toString())
                try {
                    // A slow connection is dropped for a new one (up to 15 times).
                    var switches = 0
                    while (true) {
                        try {
                            download(URL("$base/app/apk"), part, size, lock, if (switches < 15) 200 * 1024 else 0)
                            break
                        } catch (e: SlowException) {
                            switches++
                        }
                    }
                } finally {
                    lock.delete()
                }
                if (sha256(part) != sum) {
                    part.delete()
                    return Result.retry()
                }
                part.renameTo(apk)
            }
            if (sha256(apk) != sum) {
                apk.delete()
                return Result.retry()
            }
            if (forced) {
                Updater.notify(ctx, "PeerX update downloaded", Updater.openApp(ctx))
                return Result.success()
            }
            // Not while it's being used; the next check, or the card in the app, does it.
            if (MainActivity.resumed) return Result.success()
            if (Build.VERSION.SDK_INT >= 26 && !ctx.packageManager.canRequestPackageInstalls()) {
                Updater.notify(ctx, "PeerX update ready", Updater.openApp(ctx))
                return Result.success()
            }
            Updater.install(ctx, apk)
            Result.success()
        } catch (e: Exception) {
            Result.retry()
        }
    }

    private fun get(url: URL): String {
        val c = url.openConnection() as HttpURLConnection
        c.connectTimeout = 20000
        c.readTimeout = 30000
        try {
            if (c.responseCode != 200) throw Exception("HTTP ${c.responseCode}")
            return c.inputStream.bufferedReader().readText()
        } finally {
            c.disconnect()
        }
    }

    class SlowException : Exception()

    private fun download(url: URL, part: File, size: Long, lock: File, slowBelow: Int) {
        var have = if (part.exists()) part.length() else 0L
        if (have > size) { part.delete(); have = 0 }
        if (have == size) return
        val c = url.openConnection() as HttpURLConnection
        c.connectTimeout = 20000
        c.readTimeout = 60000
        if (have > 0) c.setRequestProperty("Range", "bytes=$have-")
        try {
            val code = c.responseCode
            if (code != 200 && code != 206) throw Exception("HTTP $code")
            if (code == 200) have = 0
            FileOutputStream(part, have > 0).use { out ->
                c.inputStream.use { input ->
                    val buf = ByteArray(64 * 1024)
                    var said = System.currentTimeMillis()
                    val began = System.currentTimeMillis()
                    var windowAt = began
                    var windowFrom = have
                    while (true) {
                        if (isStopped) throw Exception("stopped")
                        if (System.currentTimeMillis() - said > 5000) {
                            said = System.currentTimeMillis()
                            lock.writeText(said.toString())
                        }
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        have += n
                        val now = System.currentTimeMillis()
                        if (slowBelow > 0 && now - windowAt >= 4000) {
                            val rate = (have - windowFrom) * 1000.0 / (now - windowAt)
                            windowAt = now
                            windowFrom = have
                            if (now - began >= 4000 && rate < slowBelow && have < size) throw SlowException()
                        }
                    }
                }
            }
            if (have != size) throw Exception("cut off")
        } finally {
            c.disconnect()
        }
    }

    private fun sha256(f: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        f.inputStream().use { input ->
            val buf = ByteArray(256 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
}

/** What Android's installer says. If it needs a yes: ask now, or by notification. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -999)
        Updater.prefs(ctx).edit().putInt("lastStatus", status).apply()
        if (status != PackageInstaller.STATUS_PENDING_USER_ACTION) return
        @Suppress("DEPRECATION")
        val confirm = (if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java) else intent.getParcelableExtra(Intent.EXTRA_INTENT)) ?: return
        confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (MainActivity.resumed) {
            ctx.startActivity(confirm)
        } else {
            Updater.notify(ctx, "PeerX update ready", PendingIntent.getActivity(ctx, 7403, confirm, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
    }
}

/**
 * Wakes on the server's "download the new version" push (a data-only push
 * with pxupdate=1, see the relay's pushAppUpdate). Other pushes pass by.
 */
class UpdatePushReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        if (intent.extras?.getString("pxupdate") == "1") Updater.downloadNow(ctx)
    }
}
