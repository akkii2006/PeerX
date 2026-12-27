package com.mistyozai.peerx

import com.google.android.gms.auth.blockstore.Blockstore
import com.google.android.gms.auth.blockstore.RetrieveBytesRequest
import com.google.android.gms.auth.blockstore.StoreBytesData
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Context
import android.os.PowerManager
import android.view.WindowManager

class MainActivity : FlutterActivity() {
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

    override fun onDestroy() {
        setProximity(false)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "peerx/call")
            .setMethodCallHandler { call, result ->
                val on = call.arguments as? Boolean ?: false
                when (call.method) {
                    "headset" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        // wired headset/headphones, Bluetooth SCO/A2DP, USB headset,
                        // hearing aid, BLE headset
                        val types = setOf(3, 4, 7, 8, 22, 23, 26, 27)
                        val found = am.getDevices(android.media.AudioManager.GET_DEVICES_OUTPUTS)
                            .any { types.contains(it.type) }
                        result.success(found)
                    }
                    "proximity" -> { setProximity(on); result.success(null) }
                    "keepAwake" -> {
                        runOnUiThread {
                            if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        val client = Blockstore.getClient(this)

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
                    "save" -> {
                        val json = call.arguments as? String
                        if (json == null) {
                            result.error("args", "missing identity", null)
                            return@setMethodCallHandler
                        }
                        val data = StoreBytesData.Builder()
                            .setBytes(json.toByteArray(Charsets.UTF_8))
                            .setKey(identityKey)
                            // Stays on this phone. Not copied to other devices
                            // by Google's cloud backup: one ID per device.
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
