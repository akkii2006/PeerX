package com.mistyozai.peerx

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONArray

/// A home-screen widget with the favourite chats. Tapping a row opens that
/// chat. The app writes the list; the widget only shows it.
class ChatsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, build(context))
    }

    companion object {
        const val ACTION_OPEN_CHAT = "com.mistyozai.peerx.OPEN_CHAT"
        const val EXTRA_CHAT = "chatId"
        private const val PREFS = "peerx_widget"
        private val rows = intArrayOf(R.id.widget_row0, R.id.widget_row1, R.id.widget_row2, R.id.widget_row3)

        /// Stores the list the app sent and redraws every copy of the widget.
        fun save(context: Context, json: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("chats", json).apply()
            val m = AppWidgetManager.getInstance(context)
            val ids = m.getAppWidgetIds(ComponentName(context, ChatsWidget::class.java))
            for (id in ids) m.updateAppWidget(id, build(context))
        }

        private fun build(context: Context): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.widget_chats)
            val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("chats", "[]") ?: "[]"
            val list = try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
            for (i in rows.indices) {
                if (i < list.length()) {
                    val o = list.getJSONObject(i)
                    val unread = o.optInt("u", 0)
                    v.setTextViewText(rows[i], o.optString("n") + if (unread > 0) "   ($unread)" else "")
                    v.setViewVisibility(rows[i], android.view.View.VISIBLE)
                    val open = Intent(context, MainActivity::class.java)
                        .setAction(ACTION_OPEN_CHAT)
                        .putExtra(EXTRA_CHAT, o.optString("i"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    v.setOnClickPendingIntent(
                        rows[i],
                        PendingIntent.getActivity(context, 100 + i, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                    )
                } else {
                    v.setViewVisibility(rows[i], android.view.View.GONE)
                }
            }
            v.setViewVisibility(R.id.widget_empty, if (list.length() == 0) android.view.View.VISIBLE else android.view.View.GONE)
            val app = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            v.setOnClickPendingIntent(R.id.widget_title, PendingIntent.getActivity(context, 99, app, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            return v
        }
    }
}
