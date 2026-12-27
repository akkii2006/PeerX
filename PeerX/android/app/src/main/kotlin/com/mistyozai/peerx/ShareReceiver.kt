package com.mistyozai.peerx

import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.URLConnection
import java.util.UUID

/// Receives what other apps share to PeerX (text, links, photos, videos,
/// files). Shared files are copied into this app's cache, because the
/// original link stops working once the other app is done with it. The app
/// picks the result up and shows its "Send to" screen.
object ShareReceiver {
    // The biggest file PeerX sends. Bigger ones are not copied; the app says why.
    private const val MAX_BYTES = 100L * 1024 * 1024
    private const val MAX_FILES = 100

    private val lock = Any()
    private var pending: String? = null
    private var pendingId: String? = null

    fun isShare(intent: Intent?): Boolean {
        val a = intent?.action
        return a == Intent.ACTION_SEND || a == Intent.ACTION_SEND_MULTIPLE
    }

    fun pending(): String? = synchronized(lock) { pending }

    fun clear(context: Context, id: String?) {
        // Only forget the share that was shown, not a newer one that arrived since.
        synchronized(lock) {
            if (id == null || id == pendingId) {
                pending = null
                pendingId = null
            }
        }
        if (id != null && id.matches(Regex("^[A-Za-z0-9-]{8,64}$"))) {
            File(File(context.cacheDir, "share"), id).deleteRecursively()
        }
    }

    /// Removes leftovers of shares that were never finished.
    fun cleanOld(context: Context) {
        val root = File(context.cacheDir, "share")
        val cutoff = System.currentTimeMillis() - 60 * 60 * 1000
        root.listFiles()?.forEach { if (it.lastModified() < cutoff) it.deleteRecursively() }
    }

    /// Reads the intent and copies its files (on a background thread). Calls
    /// [done] on the same thread when the share is ready.
    fun receive(context: Context, intent: Intent, done: () -> Unit) {
        val app = context.applicationContext
        val text = (intent.getCharSequenceExtra(Intent.EXTRA_TEXT) ?: "").toString()
        val subject = (intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT) ?: "").toString()
        val uris = ArrayList<Uri>()
        try {
            if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
                val l: List<Uri>? = if (Build.VERSION.SDK_INT >= 33)
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else @Suppress("DEPRECATION") intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
                if (l != null) uris.addAll(l)
            } else {
                val u: Uri? = if (Build.VERSION.SDK_INT >= 33)
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_STREAM)
                if (u != null) uris.add(u)
            }
            val clip = intent.clipData
            if (uris.isEmpty() && clip != null) {
                for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { uris.add(it) }
            }
        } catch (_: Exception) {}
        // Some apps hand over a file as a link in the text, not as a stream.
        var shownText = text
        if (uris.isEmpty()) {
            val t = text.trim()
            if ((t.startsWith("content://") || t.startsWith("file://")) && !t.contains(' ') && !t.contains('\n')) {
                try { uris.add(Uri.parse(t)); shownText = "" } catch (_: Exception) {}
            }
        }
        // The link permission lasts only while this runs, so copy straight away.
        val mimeOfIntent = intent.type
        Thread {
            val id = UUID.randomUUID().toString()
            val dir = File(File(app.cacheDir, "share"), id)
            dir.mkdirs()
            val files = JSONArray()
            for (uri in uris.take(MAX_FILES)) {
                try {
                    files.put(copyOne(app, uri, dir, mimeOfIntent))
                } catch (_: Exception) {}
            }
            // Some apps put the link or text only in the subject.
            val body = if (shownText.isNotBlank()) shownText else if (files.length() == 0) subject else ""
            val json = JSONObject()
                .put("id", id)
                .put("text", body)
                .put("files", files)
            synchronized(lock) {
                pending = json.toString()
                pendingId = id
            }
            done()
        }.start()
    }

    private fun copyOne(context: Context, uri: Uri, dir: File, fallbackMime: String?, depth: Int = 0): JSONObject {
        var name: String? = null
        var size = -1L
        try {
            context.contentResolver.query(uri, null, null, null, null)?.use { c: Cursor ->
                if (c.moveToFirst()) {
                    val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (n >= 0) name = c.getString(n)
                    val s = c.getColumnIndex(OpenableColumns.SIZE)
                    if (s >= 0 && !c.isNull(s)) size = c.getLong(s)
                }
            }
        } catch (_: Exception) {}
        var fileName = (name ?: uri.lastPathSegment ?: "file").substringAfterLast('/')
        fileName = fileName.replace(Regex("[\\\\:*?\"<>|\\u0000-\\u001f]"), "_").take(120).ifBlank { "file" }
        val mime = context.contentResolver.getType(uri)
            ?: URLConnection.guessContentTypeFromName(fileName)
            ?: fallbackMime?.takeIf { !it.contains("*") }
            ?: "application/octet-stream"
        val out = JSONObject().put("name", fileName).put("mime", mime)
        if (size > MAX_BYTES) {
            return out.put("path", "").put("size", size).put("big", true)
        }
        val target = File(dir, "${dir.listFiles()?.size ?: 0}_$fileName")
        var copied = 0L
        context.contentResolver.openInputStream(uri)?.use { input ->
            target.outputStream().use { output ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    copied += n
                    if (copied > MAX_BYTES) break
                    output.write(buf, 0, n)
                }
            }
        } ?: throw IllegalStateException("cannot open")
        if (copied > MAX_BYTES) {
            target.delete()
            return out.put("path", "").put("size", copied).put("big", true)
        }
        // A tiny "file" that only holds another link (about 200 bytes) is the
        // link to the real file, not the file: follow it once.
        if (copied in 1..1024 && depth == 0) {
            try {
                val t = target.readText().trim()
                if ((t.startsWith("content://") || t.startsWith("file://")) && !t.contains('\n') && !t.contains(' ')) {
                    target.delete()
                    return copyOne(context, Uri.parse(t), dir, fallbackMime, 1)
                }
            } catch (_: Exception) {}
        }
        return out.put("path", target.absolutePath).put("size", copied)
    }
}
