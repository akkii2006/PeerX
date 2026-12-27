package com.mistyozai.peerx

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.MethodChannel

/**
 * The "Sharing location" notification, with a Stop button. It takes the place
 * of the location service's own notification (same id), so there is only one.
 */
class StopShareReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_STOP = "com.mistyozai.peerx.STOP_SHARE"
        private const val NOTE_ID = 75415 // the location service's notification
        private const val CHANNEL = "geolocator_channel_01"
        private const val PREFS = "px_place"

        /** After the location service has put up its own notification. */
        fun showSoon(ctx: Context) {
            Handler(Looper.getMainLooper()).postDelayed({ show(ctx) }, 1500)
        }

        private fun show(ctx: Context) {
            if (!MainActivity.keepEngine) return
            val open = PendingIntent.getActivity(
                ctx, 0,
                Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val stop = PendingIntent.getBroadcast(
                ctx, 1,
                Intent(ctx, StopShareReceiver::class.java).setAction(ACTION_STOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val n = NotificationCompat.Builder(ctx, CHANNEL)
                .setSmallIcon(ctx.applicationInfo.icon)
                .setContentTitle("Sharing location")
                .setContentText("PeerX is sharing your live location")
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setContentIntent(open)
                .addAction(0, "Stop", stop)
                .build()
            try {
                (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTE_ID, n)
            } catch (_: Exception) {}
        }

        /** Stops asked for while the app wasn't running, taken once. */
        fun take(ctx: Context): List<String> {
            val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val list = p.getStringSet("stops", emptySet())?.toList() ?: emptyList()
            p.edit().remove("stops").apply()
            return list
        }
    }

    override fun onReceive(ctx: Context, intent: Intent) {
        if (intent.action != ACTION_STOP) return
        val engine = MainActivity.keptEngine
        if (engine != null) {
            Handler(Looper.getMainLooper()).post {
                MethodChannel(engine.dartExecutor.binaryMessenger, "peerx/place").invokeMethod("stop", mapOf("id" to "all"))
            }
        } else {
            val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            p.edit().putStringSet("stops", setOf("all")).apply()
            (ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTE_ID)
        }
    }
}
