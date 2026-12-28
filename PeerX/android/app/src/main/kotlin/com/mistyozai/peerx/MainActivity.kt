package com.mistyozai.peerx

import com.google.android.gms.auth.blockstore.Blockstore
import com.google.android.gms.auth.blockstore.RetrieveBytesRequest
import com.google.android.gms.auth.blockstore.StoreBytesData
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Context
import android.os.PowerManager
import android.view.WindowManager

class MainActivity : FlutterFragmentActivity() {
    companion object {
        /** On screen now: no installing underneath the person. */
        @Volatile var resumed = false

        /** Live location is being shared: PeerX keeps running after a swipe-away. */
        @Volatile var keepEngine = false
        // Why the engine is kept: a live location share, Cloud uploads.
        @Volatile var keepForLocation = false
        @Volatile var keepForUploads = false
        @Volatile var keptEngine: FlutterEngine? = null
        const val ENGINE_ID = "peerx_main"
    }

    // One engine kept in Flutter's cache, so the Dart side (and live location
    // sharing) can outlive this screen when it needs to. Made before the
    // screen asks for it, and destroyed with the screen unless sharing.
    private fun ensureEngine() {
        val cache = io.flutter.embedding.engine.FlutterEngineCache.getInstance()
        val have = cache.get(ENGINE_ID)
        if (have != null) {
            keptEngine = have
            return
        }
        val e = FlutterEngine(applicationContext)
        e.navigationChannel.setInitialRoute("/")
        e.dartExecutor.executeDartEntrypoint(io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint.createDefault())
        cache.put(ENGINE_ID, e)
        keptEngine = e
    }

    override fun getCachedEngineId(): String = ENGINE_ID

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onResume() {
        super.onResume()
        resumed = true
    }

    override fun onPause() {
        resumed = false
        super.onPause()
    }

    // The system's contact picker lends the one number chosen, so no contacts
    // permission is needed. Answers with a small vCard.
    private var contactResult: MethodChannel.Result? = null
    private val contactRequest = 7301

    /** Puts a copy of a file of ours in the phone's Downloads (Android 10+). */
    private fun saveToDownloads(path: String?, name: String?, result: MethodChannel.Result) {
        if (path == null || name == null || android.os.Build.VERSION.SDK_INT < 29) {
            result.success(false)
            return
        }
        Thread {
            var ok = false
            try {
                val values = android.content.ContentValues().apply {
                    put(android.provider.MediaStore.Downloads.DISPLAY_NAME, name)
                    put(android.provider.MediaStore.Downloads.MIME_TYPE, "application/vnd.android.package-archive")
                }
                contentResolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)?.let { uri ->
                    contentResolver.openOutputStream(uri)?.use { out -> java.io.File(path).inputStream().use { it.copyTo(out) } }
                    ok = true
                }
            } catch (_: Exception) {}
            runOnUiThread { result.success(ok) }
        }.start()
    }

    private var callLogResult: MethodChannel.Result? = null

    private fun hasCallLog() = androidx.core.content.ContextCompat.checkSelfPermission(this, android.Manifest.permission.WRITE_CALL_LOG) == android.content.pm.PackageManager.PERMISSION_GRANTED

    private fun askCallLog(result: MethodChannel.Result) {
        if (hasCallLog()) return result.success(true)
        callLogResult = result
        androidx.core.app.ActivityCompat.requestPermissions(this, arrayOf(android.Manifest.permission.WRITE_CALL_LOG, android.Manifest.permission.READ_CALL_LOG), 7302)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7302) {
            callLogResult?.success(hasCallLog())
            callLogResult = null
        }
    }

    /** One PeerX call into the phone's call history. Returns its row. */
    private fun addCallLog(name: String, type: Int, seconds: Int, at: Long, result: MethodChannel.Result) {
        if (!hasCallLog()) return result.success(0)
        Thread {
            var id = 0L
            try {
                val values = android.content.ContentValues().apply {
                    put(android.provider.CallLog.Calls.NUMBER, name)
                    put(android.provider.CallLog.Calls.CACHED_NAME, name)
                    put(android.provider.CallLog.Calls.TYPE, type)
                    put(android.provider.CallLog.Calls.DATE, at)
                    put(android.provider.CallLog.Calls.DURATION, seconds)
                    put(android.provider.CallLog.Calls.NEW, if (type == 3) 1 else 0)
                }
                contentResolver.insert(android.provider.CallLog.Calls.CONTENT_URI, values)?.let { id = android.content.ContentUris.parseId(it) }
            } catch (_: Exception) {}
            runOnUiThread { result.success(id.toInt()) }
        }.start()
    }

    private fun pickContact(result: MethodChannel.Result) {
        contactResult?.success(null)
        contactResult = result
        try {
            val pick = android.content.Intent(android.content.Intent.ACTION_PICK, android.provider.ContactsContract.CommonDataKinds.Phone.CONTENT_URI)
            startActivityForResult(pick, contactRequest)
        } catch (_: Exception) {
            contactResult = null
            result.success(null)
        }
    }

    // Links into the app (peerx://web?c=… from a computer sign-in page on this phone).
    private var linksChannel: MethodChannel? = null
    private var pendingLink: String? = null
    private fun takeLink(i: android.content.Intent?) {
        val d = i?.data ?: return
        if (d.scheme == "peerx" && d.host == "web") {
            pendingLink = d.toString()
            linksChannel?.invokeMethod("link", null)
        }
    }
    // PeerX Shield: Android asks the person once before a VPN can start.
    private val shieldRequest = 7311
    private val shieldAskRequest = 7312
    private var shieldAskResult: MethodChannel.Result? = null
    private var shieldResult: MethodChannel.Result? = null

    private fun startShield() {
        val i = android.content.Intent(this, ShieldVpnService::class.java).setAction(ShieldVpnService.ACTION_START)
        startService(i)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (requestCode == shieldAskRequest) {
            val r = shieldAskResult
            shieldAskResult = null
            r?.success(resultCode == android.app.Activity.RESULT_OK)
            return
        }
        if (requestCode == shieldRequest) {
            val r = shieldResult
            shieldResult = null
            if (resultCode == android.app.Activity.RESULT_OK) {
                startShield()
                r?.success(true)
            } else {
                r?.error("denied", "Shield needs permission to start", null)
            }
            return
        }
        if (requestCode != contactRequest) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = contactResult ?: return
        contactResult = null
        var card: String? = null
        val uri = data?.data
        if (resultCode == android.app.Activity.RESULT_OK && uri != null) {
            try {
                val phone = android.provider.ContactsContract.CommonDataKinds.Phone.NUMBER
                val name = android.provider.ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME
                contentResolver.query(uri, arrayOf(name, phone), null, null, null)?.use { c ->
                    if (c.moveToFirst()) {
                        fun clean(s: String?) = (s ?: "").replace(Regex("[\\r\\n;]"), " ").trim()
                        val n = clean(c.getString(0))
                        card = "BEGIN:VCARD\r\nVERSION:3.0\r\nN:;$n;;;\r\nFN:$n\r\nTEL;TYPE=CELL:${clean(c.getString(1))}\r\nEND:VCARD\r\n"
                    }
                }
            } catch (_: Exception) {}
        }
        result.success(card)
    }

    // Google's Block Store keeps a small amount of data that survives the app
    // being uninstalled and reinstalled. PeerX keeps its identity there, so a
    // reinstall brings back the same device ID and key.
    private val identityKey = "peerx_identity_v1"

    // During a call: screen goes dark when held to the ear, and stays on otherwise.
    private var proximityLock: PowerManager.WakeLock? = null

    private fun setProximity(on: Boolean) {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        if (on) {
            if (proximityLock == null &&
                pm.isWakeLockLevelSupported(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)) {
                proximityLock = pm.newWakeLock(
                    PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK, "peerx:call")
            }
            proximityLock?.let { if (!it.isHeld) it.acquire(3 * 60 * 60 * 1000L) }
        } else {
            proximityLock?.let { if (it.isHeld) it.release() }
        }
    }

    private var callFocus: android.media.AudioFocusRequest? = null

    private fun audioState(): String {
        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
        return "mode=${am.mode} micMuted=${am.isMicrophoneMute} speaker=${am.isSpeakerphoneOn} vol=${am.getStreamVolume(android.media.AudioManager.STREAM_VOICE_CALL)}"
    }

    override fun onDestroy() {
        setProximity(false)
        OngoingCallService.stop(this)
        super.onDestroy()
        // Closed for good and nothing to keep sharing: shut down as before.
        if (!isChangingConfigurations && !keepEngine) {
            io.flutter.embedding.engine.FlutterEngineCache.getInstance().remove(ENGINE_ID)
            keptEngine?.destroy()
            keptEngine = null
        }
    }

    // A chat tapped on the home-screen widget, until the app asks for it.
    private var pendingChat: String? = null

    private fun takeWidgetChat(intent: android.content.Intent?) {
        if (intent?.action == ChatsWidget.ACTION_OPEN_CHAT) {
            pendingChat = intent.getStringExtra(ChatsWidget.EXTRA_CHAT)
            intent.action = android.content.Intent.ACTION_MAIN
            callChannel?.invokeMethod("openChat", null)
        }
    }

    private var shareChannel: MethodChannel? = null
    private var callChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        ensureEngine()
        super.onCreate(savedInstanceState)
        ShareReceiver.cleanOld(this)
        takeShare(intent)
        takeWidgetChat(intent)
        takeLink(intent)
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        takeShare(intent)
        takeWidgetChat(intent)
        // "End call" was pressed on the ongoing-call notification.
        if (intent.action == OngoingCallService.ACTION_HANGUP) {
            intent.action = android.content.Intent.ACTION_MAIN
            callChannel?.invokeMethod("hangup", null)
            moveTaskToBack(true)
        }
    }

    /// Something was shared to PeerX from another app.
    private fun takeShare(intent: android.content.Intent?) {
        if (!ShareReceiver.isShare(intent)) return
        val shared = intent!!
        // The receiver reads the intent first (before it is marked handled).
        ShareReceiver.receive(this, shared) {
            runOnUiThread { shareChannel?.invokeMethod("ready", null) }
        }
        // Handled once: rotating the phone must not bring it back.
        shared.action = android.content.Intent.ACTION_MAIN
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/share").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPending" -> result.success(ShareReceiver.pending())
                    "pickContact" -> pickContact(result)
                    "askCallLog" -> askCallLog(result)
                    "addCallLog" -> addCallLog(call.argument("name") ?: "PeerX", call.argument<Int>("type") ?: 1, call.argument<Int>("seconds") ?: 0, (call.argument<Number>("at") ?: 0).toLong(), result)
                    "clearCallLog" -> {
                        val ids = call.argument<List<Int>>("ids") ?: emptyList()
                        Thread {
                            try {
                                for (chunk in ids.chunked(200)) {
                                    contentResolver.delete(android.provider.CallLog.Calls.CONTENT_URI, "${android.provider.CallLog.Calls._ID} IN (${chunk.joinToString(",")})", null)
                                }
                            } catch (_: Exception) {}
                            runOnUiThread { result.success(null) }
                        }.start()
                    }
                    "gestureExclusion" -> {
                        if (android.os.Build.VERSION.SDK_INT >= 29) {
                            val rects = (call.argument<List<List<Double>>>("rects") ?: emptyList()).map {
                                android.graphics.Rect(it[0].toInt(), it[1].toInt(), it[2].toInt(), it[3].toInt())
                            }
                            window.decorView.systemGestureExclusionRects = rects
                        }
                        result.success(null)
                    }
                    "updateSettings" -> {
                        Updater.configure(this, call.argument("base"), call.argument("auto") ?: true, call.argument("mobile") ?: true, call.argument("charging") ?: false, call.argument("hours") ?: 1)
                        result.success(null)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        Thread {
                            var ok = false
                            try {
                                if (path != null) { Updater.install(this, java.io.File(path)); ok = true }
                            } catch (_: Exception) {}
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }
                    "canInstall" -> result.success(android.os.Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls())
                    "allowInstall" -> {
                        if (android.os.Build.VERSION.SDK_INT >= 26) {
                            startActivity(android.content.Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, android.net.Uri.parse("package:$packageName")))
                        }
                        result.success(null)
                    }
                    "saveToDownloads" -> saveToDownloads(call.argument("path"), call.argument("name"), result)
                    "clear" -> {
                        ShareReceiver.clear(this, call.arguments as? String)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        callChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/call")
        callChannel!!
            .setMethodCallHandler { call, result ->
                val on = call.arguments as? Boolean ?: false
                when (call.method) {
                    // Android's own per-app, per-device ID: the same after the app
                    // is deleted and installed again (until a factory reset).
                    "androidId" -> result.success(
                        android.provider.Settings.Secure.getString(contentResolver, android.provider.Settings.Secure.ANDROID_ID)
                    )
                    "headset" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        // wired headset/headphones, Bluetooth SCO/A2DP, USB headset,
                        // hearing aid, BLE headset
                        val types = setOf(3, 4, 7, 8, 22, 23, 26, 27)
                        val found = am.getDevices(android.media.AudioManager.GET_DEVICES_OUTPUTS)
                            .any { types.contains(it.type) }
                        result.success(found)
                    }
                    // "bluetooth" or "wired-headset", whichever is connected (else null).
                    "headsetKind" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        val outs = am.getDevices(android.media.AudioManager.GET_DEVICES_OUTPUTS)
                        val bt = setOf(7, 8, 26, 27)
                        val wired = setOf(3, 4, 11, 13, 22)
                        result.success(when {
                            outs.any { bt.contains(it.type) } -> "bluetooth"
                            outs.any { wired.contains(it.type) } -> "wired-headset"
                            else -> null
                        })
                    }
                    // A small picture of a PDF's first page (PeerX Cloud previews).
                    "pdfThumb" -> {
                        val args = call.arguments as? Map<*, *>
                        val path = args?.get("path") as? String
                        val size = (args?.get("size") as? Int) ?: 360
                        Thread {
                            var bytes: ByteArray? = null
                            try {
                                val fd = android.os.ParcelFileDescriptor.open(java.io.File(path ?: ""), android.os.ParcelFileDescriptor.MODE_READ_ONLY)
                                val renderer = android.graphics.pdf.PdfRenderer(fd)
                                try {
                                    if (renderer.pageCount > 0) {
                                        val page = renderer.openPage(0)
                                        try {
                                            val scale = size.toFloat() / maxOf(page.width, page.height)
                                            val bmp = android.graphics.Bitmap.createBitmap(maxOf(1, (page.width * scale).toInt()), maxOf(1, (page.height * scale).toInt()), android.graphics.Bitmap.Config.ARGB_8888)
                                            bmp.eraseColor(android.graphics.Color.WHITE)
                                            page.render(bmp, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                            val out = java.io.ByteArrayOutputStream()
                                            bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 70, out)
                                            bytes = out.toByteArray()
                                        } finally { page.close() }
                                    }
                                } finally { renderer.close() }
                            } catch (e: Exception) {}
                            runOnUiThread { result.success(bytes) }
                        }.start()
                    }
                    // Android 12+: send the call sound to "speaker", "phone" or
                    // "headset" (setSpeakerphoneOn is ignored there). Older: false.
                    "setRoute" -> {
                        val want = call.arguments as? String ?: "phone"
                        if (android.os.Build.VERSION.SDK_INT < 31) { result.success(false); return@setMethodCallHandler }
                        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        val devices = am.availableCommunicationDevices
                        val headsetTypes = setOf(3, 4, 7, 8, 11, 13, 22, 23, 26, 27)
                        val pick = when (want) {
                            "speaker" -> devices.firstOrNull { it.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
                            "headset" -> devices.firstOrNull { headsetTypes.contains(it.type) }
                            else -> devices.firstOrNull { it.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_EARPIECE }
                        }
                        val ok = try {
                            if (pick != null) am.setCommunicationDevice(pick) else { am.clearCommunicationDevice(); false }
                        } catch (e: Exception) { false }
                        result.success(ok)
                    }
                    // Where the call sound goes now: "speaker", "phone" or "headset".
                    "getRoute" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        val route = if (android.os.Build.VERSION.SDK_INT >= 31) {
                            when (am.communicationDevice?.type) {
                                android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
                                android.media.AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "phone"
                                null -> ""
                                else -> "headset"
                            }
                        } else {
                            @Suppress("DEPRECATION")
                            if (am.isSpeakerphoneOn) "speaker"
                            else if (am.isBluetoothScoOn) "headset"
                            else {
                                val wired = setOf(3, 4, 11, 13, 22)
                                if (am.getDevices(android.media.AudioManager.GET_DEVICES_OUTPUTS).any { wired.contains(it.type) }) "headset" else "phone"
                            }
                        }
                        result.success(route)
                    }
                    // After answering from a notification: step back out of the way.
                    "widget" -> { ChatsWidget.save(this, call.arguments as? String ?: "[]"); result.success(null) }
                    "pendingChat" -> { val c = pendingChat; pendingChat = null; result.success(c) }
                    "toBack" -> { runOnUiThread { moveTaskToBack(true) }; result.success(null) }
                    "proximity" -> { setProximity(on); result.success(null) }
                    // Blocks screenshots and screen recording (recovery phrase screen).
                    "secure" -> {
                        runOnUiThread {
                            if (on) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    // A call is on: show over the lock screen and keep the mic alive.
                    "callActive" -> {
                        runOnUiThread {
                            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
                                setShowWhenLocked(on)
                                setTurnScreenOn(on)
                            } else {
                                @Suppress("DEPRECATION")
                                val f = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                                if (on) window.addFlags(f) else window.clearFlags(f)
                            }
                        }
                        result.success(null)
                    }
                    // Call audio: voice-call mode, audio focus, mic on.
                    "audioStart" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        try {
                            am.mode = android.media.AudioManager.MODE_IN_COMMUNICATION
                            am.isMicrophoneMute = false
                            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                                if (callFocus == null) {
                                    callFocus = android.media.AudioFocusRequest.Builder(android.media.AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                                        .setAudioAttributes(
                                            android.media.AudioAttributes.Builder()
                                                .setUsage(android.media.AudioAttributes.USAGE_VOICE_COMMUNICATION)
                                                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH)
                                                .build()
                                        ).build()
                                }
                                am.requestAudioFocus(callFocus!!)
                            }
                        } catch (_: Exception) {}
                        result.success(audioState())
                    }
                    // Is the phone locked (so the call is showing above the lock screen)?
                    "isLocked" -> {
                        val km = getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager
                        result.success(km.isKeyguardLocked)
                    }
                    // Ask for the fingerprint, face or PIN. True once unlocked.
                    "unlock" -> {
                        val km = getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager
                        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                            runOnUiThread {
                                km.requestDismissKeyguard(this, object : android.app.KeyguardManager.KeyguardDismissCallback() {
                                    override fun onDismissSucceeded() { result.success(true) }
                                    override fun onDismissCancelled() { result.success(false) }
                                    override fun onDismissError() { result.success(false) }
                                })
                            }
                        } else {
                            @Suppress("DEPRECATION")
                            runOnUiThread { window.addFlags(WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD) }
                            result.success(true)
                        }
                    }
                    "micService" -> {
                        if (on) OngoingCallService.start(this) else OngoingCallService.stop(this)
                        if (!on) {
                            try {
                                val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                                am.mode = android.media.AudioManager.MODE_NORMAL
                            } catch (_: Exception) {}
                        }
                        if (!on && android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                            callFocus?.let {
                                val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                                am.abandonAudioFocusRequest(it)
                            }
                        }
                        result.success(null)
                    }
                    "keepAwake" -> {
                        runOnUiThread {
                            if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    "brightness" -> {
                        // PeerY: full brightness while showing codes, then back to the phone's own.
                        runOnUiThread {
                            val lp = window.attributes
                            lp.screenBrightness = if (on) 1f else WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                            window.attributes = lp
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        val client = Blockstore.getClient(this)

        // Live location: keep running after a swipe-away, and Stop in the
        // notification.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/place")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "keepAlive" -> {
                        val on = call.argument<Boolean>("on") == true
                        keepForLocation = on
                        keepEngine = keepForLocation || keepForUploads
                        if (on) StopShareReceiver.showSoon(applicationContext)
                        result.success(null)
                    }
                    "keepUploads" -> {
                        keepForUploads = call.argument<Boolean>("on") == true
                        keepEngine = keepForLocation || keepForUploads
                        result.success(null)
                    }
                    "takeStops" -> result.success(StopShareReceiver.take(applicationContext))
                    else -> result.success(null)
                }
            }

        // Voice message transcripts, on this phone only.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/speech")
            .setMethodCallHandler { call, result ->
                if (call.method != "transcribe") return@setMethodCallHandler result.notImplemented()
                Transcriber.transcribe(this, call.argument<String>("path") ?: "", call.argument<String>("lang")) { text, code ->
                    if (text != null) result.success(text) else result.error(code ?: "failed", null, null)
                }
            }

        // PeerZ face lenses: faces in a photo file or a camera frame.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/face")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "file" -> FaceFinder.file(this, call.argument<String>("path") ?: "", result)
                    "frame" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null) result.success(emptyList<Any>())
                        else FaceFinder.frame(bytes, call.argument<Int>("w") ?: 0, call.argument<Int>("h") ?: 0, call.argument<Int>("rot") ?: 0, result)
                    }
                    else -> result.notImplemented()
                }
            }

        // PeerX Pay: which payment apps are installed, and opening one.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/pay")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installed" -> {
                        val names = call.arguments as? List<*> ?: emptyList<Any>()
                        val found = names.filterIsInstance<String>().filter {
                            try { packageManager.getLaunchIntentForPackage(it) != null } catch (_: Exception) { false }
                        }
                        result.success(found)
                    }
                    "open" -> {
                        val pkg = call.arguments as? String
                        val intent = if (pkg == null) null else try { packageManager.getLaunchIntentForPackage(pkg) } catch (_: Exception) { null }
                        if (intent == null) {
                            result.success(false)
                        } else {
                            try {
                                intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        linksChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/links").also { ch ->
            ch.setMethodCallHandler { call, result ->
                if (call.method == "take") { result.success(pendingLink); pendingLink = null } else result.notImplemented()
            }
        }
        takeLink(intent)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/shield").setMethodCallHandler { call, result ->
            val p = ShieldVpnService.prefs(this)
            when (call.method) {
                "privateStart" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    p.edit()
                        .putString("sid", a["sid"] as? String ?: "")
                        .putString("key", a["key"] as? String ?: "")
                        .putString("url", a["url"] as? String ?: "")
                        .putLong("pause", (a["pause"] as? Number)?.toLong() ?: 0L)
                        .putString("mode", "")
                        .putString("allow", org.json.JSONArray((a["allow"] as? List<*>) ?: emptyList<Any>()).toString())
                        .apply()
                    val ask = android.net.VpnService.prepare(this)
                    if (ask == null) {
                        if (ShieldVpnService.running) startService(android.content.Intent(this, ShieldVpnService::class.java).setAction(ShieldVpnService.ACTION_RELOAD)) else startShield()
                        result.success(true)
                    } else {
                        shieldResult?.error("denied", "Shield needs permission to start", null)
                        shieldResult = result
                        try { startActivityForResult(ask, shieldRequest) } catch (e: Exception) { shieldResult = null; result.error("denied", "Shield needs permission to start", null) }
                    }
                }
                "privateStop" -> {
                    if (ShieldVpnService.running) startService(android.content.Intent(this, ShieldVpnService::class.java).setAction(ShieldVpnService.ACTION_STOP))
                    p.edit().remove("sid").remove("key").apply()
                    result.success(true)
                }
                "pause" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    p.edit().putLong("pause", (a["until"] as? Number)?.toLong() ?: 0L).apply()
                    if (ShieldVpnService.running) startService(android.content.Intent(this, ShieldVpnService::class.java).setAction(ShieldVpnService.ACTION_RELOAD))
                    result.success(true)
                }
                "stats" -> result.success(mapOf("day" to (p.getString("day", "") ?: ""), "blocked" to p.getInt("blocked", 0), "running" to ShieldVpnService.running))
                "lightSet", "lightRemove" -> result.success(true) // iPhone only
                "vpnStart" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    val cfg = org.json.JSONObject()
                    for ((k, v) in a) if (k is String) cfg.put(k, if (v is List<*>) org.json.JSONArray(v) else v)
                    p.edit().putString("vpn_cfg", cfg.toString()).putString("vpn_set", "{}").putString("mode", "vpn").remove("vpn_off").apply()
                    val ask = android.net.VpnService.prepare(this)
                    if (ask == null) {
                        val i = android.content.Intent(this, ShieldVpnService::class.java)
                        if (ShieldVpnService.running) {
                            // A new server or new settings: start again.
                            startService(android.content.Intent(this, ShieldVpnService::class.java).setAction(ShieldVpnService.ACTION_STOP))
                            android.os.Handler(mainLooper).postDelayed({ startService(i) }, 400)
                        } else startService(i)
                        result.success(true)
                    } else {
                        shieldResult?.error("denied", "The VPN needs permission to start", null)
                        shieldResult = result
                        try { startActivityForResult(ask, shieldRequest) } catch (e: Exception) { shieldResult = null; result.error("denied", "The VPN needs permission to start", null) }
                    }
                }
                "allowSet" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    p.edit().putString("allow", org.json.JSONArray((a["allow"] as? List<*>) ?: emptyList<Any>()).toString()).apply()
                    if (ShieldVpnService.running) startService(android.content.Intent(this, ShieldVpnService::class.java).setAction(ShieldVpnService.ACTION_RELOAD))
                    result.success(true)
                }
                "vpnSet" -> {
                    val a = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                    val set = try { org.json.JSONObject(p.getString("vpn_set", "{}") ?: "{}") } catch (_: Exception) { org.json.JSONObject() }
                    for ((k, v) in a) if (k is String) set.put(k, if (v is List<*>) org.json.JSONArray(v) else v)
                    p.edit().putString("vpn_set", set.toString()).apply()
                    if (ShieldVpnService.running) startService(android.content.Intent(this, ShieldVpnService::class.java).setAction(ShieldVpnService.ACTION_RELOAD))
                    result.success(true)
                }
                "vpnStop" -> {
                    p.edit().putString("mode", "").apply()
                    if (ShieldVpnService.running) startService(android.content.Intent(this, ShieldVpnService::class.java).setAction(ShieldVpnService.ACTION_STOP))
                    result.success(true)
                }
                "vpnInfo" -> {
                    val info = try { org.json.JSONObject(p.getString("vpn_info", "{}") ?: "{}") } catch (_: Exception) { org.json.JSONObject() }
                    val m = HashMap<String, Any?>()
                    for (k in info.keys()) m[k] = info.get(k)
                    result.success(mapOf(
                        "mode" to (p.getString("mode", "") ?: ""),
                        "status" to (if (ShieldVpnService.running && p.getString("mode", "") == "vpn") "on" else "off"),
                        "off" to p.getString("vpn_off", null),
                        "info" to m,
                    ))
                }
                "vpnKeygen" -> {
                    val k = WG.newPrivate()
                    result.success(mapOf("priv" to android.util.Base64.encodeToString(k, android.util.Base64.NO_WRAP), "pub" to android.util.Base64.encodeToString(WG.publicOf(k), android.util.Base64.NO_WRAP)))
                }
                "permState" -> result.success(android.net.VpnService.prepare(this) == null)
                "permAsk" -> {
                    val ask = android.net.VpnService.prepare(this)
                    if (ask == null) result.success(true) else {
                        shieldAskResult?.success(false)
                        shieldAskResult = result
                        try { startActivityForResult(ask, shieldAskRequest) } catch (e: Exception) { shieldAskResult = null; result.success(false) }
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/autofill").setMethodCallHandler { call, result ->
            when (call.method) {
                "setList" -> { try { AutofillVault.write(this, call.arguments as? String ?: "[]"); result.success(true) } catch (e: Exception) { result.success(false) } }
                "enabled" -> {
                    val on = if (android.os.Build.VERSION.SDK_INT >= 26) getSystemService(android.view.autofill.AutofillManager::class.java)?.hasEnabledAutofillServices() == true else false
                    result.success(on)
                }
                "enable" -> {
                    if (android.os.Build.VERSION.SDK_INT >= 26) {
                        try { startActivity(android.content.Intent(android.provider.Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE).setData(android.net.Uri.parse("package:$packageName"))) } catch (_: Exception) {}
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/blockstore")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "load" -> {
                        val request = RetrieveBytesRequest.Builder()
                            .setKeys(listOf(identityKey))
                            .build()
                        client.retrieveBytes(request)
                            .addOnSuccessListener { response ->
                                val data = response.blockstoreDataMap[identityKey]
                                // An empty string means the store answered and
                                // holds nothing; an error means we don't know.
                                result.success(data?.bytes?.toString(Charsets.UTF_8) ?: "")
                            }
                            .addOnFailureListener { e ->
                                result.error("blockstore", e.message, null)
                            }
                    }
                    "loadKey" -> {
                        val key = call.arguments as? String
                        if (key == null) {
                            result.error("args", "missing key", null)
                            return@setMethodCallHandler
                        }
                        client.retrieveBytes(RetrieveBytesRequest.Builder().setKeys(listOf(key)).build())
                            .addOnSuccessListener { response ->
                                result.success(response.blockstoreDataMap[key]?.bytes?.toString(Charsets.UTF_8) ?: "")
                            }
                            .addOnFailureListener { e -> result.error("blockstore", e.message, null) }
                    }
                    "saveKey" -> {
                        val args = call.arguments as? Map<*, *>
                        val key = args?.get("k") as? String
                        val value = args?.get("v") as? String
                        if (key == null || value == null) {
                            result.error("args", "missing data", null)
                            return@setMethodCallHandler
                        }
                        val data = StoreBytesData.Builder()
                            .setBytes(value.toByteArray(Charsets.UTF_8))
                            .setKey(key)
                            .setShouldBackupToCloud(false)
                            .build()
                        client.storeBytes(data)
                            .addOnSuccessListener { result.success(true) }
                            .addOnFailureListener { e -> result.error("blockstore", e.message, null) }
                    }
                    "save" -> {
                        val json = call.arguments as? String
                        if (json == null) {
                            result.error("args", "missing identity", null)
                            return@setMethodCallHandler
                        }
                        val data = StoreBytesData.Builder()
                            .setBytes(json.toByteArray(Charsets.UTF_8))
                            .setKey(identityKey)
                            // End-to-end encrypted by Google, tied to the lock screen.
                            // This is what keeps the identity after the app is
                            // deleted and installed again.
                            .setShouldBackupToCloud(false)
                            .build()
                        client.storeBytes(data)
                            .addOnSuccessListener { result.success(true) }
                            .addOnFailureListener { e ->
                                result.error("blockstore", e.message, null)
                            }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
