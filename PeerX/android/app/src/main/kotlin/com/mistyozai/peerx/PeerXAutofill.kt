package com.mistyozai.peerx

import android.annotation.TargetApi
import android.app.Activity
import android.app.KeyguardManager
import android.app.assist.AssistStructure
import android.content.Context
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.service.autofill.SaveRequest
import android.text.InputType
import android.view.View
import android.view.autofill.AutofillId
import android.view.autofill.AutofillManager
import android.view.autofill.AutofillValue
import android.widget.RemoteViews
import org.json.JSONArray
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * PeerX Passwords in Android's AutoFill. The app hands over its logins sealed
 * with a key in the phone's keystore (only PeerX can use it); filling one
 * always asks for the fingerprint or screen lock first.
 */
object AutofillVault {
    private const val ALIAS = "peerx_autofill"
    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build())
        return g.generateKey()
    }
    private fun file(c: Context) = File(c.filesDir, "autofill.bin")

    fun write(c: Context, json: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val out = cipher.iv + cipher.doFinal(json.toByteArray())
        file(c).writeBytes(out)
    }

    data class Login(val id: String, val title: String, val host: String, val user: String, val pass: String)

    fun read(c: Context): List<Login> = try {
        val b = file(c).readBytes()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, b.copyOfRange(0, 12)))
        val a = JSONArray(String(cipher.doFinal(b.copyOfRange(12, b.size))))
        (0 until a.length()).map { i ->
            val o = a.getJSONObject(i)
            Login(o.optString("id"), o.optString("title"), o.optString("host").lowercase(), o.optString("user"), o.optString("pass"))
        }.filter { it.pass.isNotEmpty() }
    } catch (_: Exception) { emptyList() }
}

@TargetApi(Build.VERSION_CODES.O)
class PeerXAutofillService : AutofillService() {
    private class Fields(var user: AutofillId? = null, var pass: AutofillId? = null, var web: String = "")

    private fun scan(node: AssistStructure.ViewNode, f: Fields) {
        node.webDomain?.let { if (it.isNotEmpty()) f.web = it.lowercase().removePrefix("www.") }
        val hints = node.autofillHints?.map { it.lowercase() } ?: emptyList()
        val idName = (node.idEntry ?: "").lowercase()
        val html = node.htmlInfo?.attributes?.filter { it.first == "type" || it.first == "name" || it.first == "autocomplete" }?.joinToString(" ") { it.second.lowercase() } ?: ""
        val variation = node.inputType and InputType.TYPE_MASK_VARIATION
        val isPass = hints.any { it.contains("password") } || variation == InputType.TYPE_TEXT_VARIATION_PASSWORD || variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD || html.contains("password") || idName.contains("password")
        val isUser = hints.any { it.contains("username") || it.contains("email") } || variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS || html.contains("email") || html.contains("username") || idName.contains("user") || idName.contains("email") || idName.contains("login")
        val id = node.autofillId
        if (id != null && node.autofillType == View.AUTOFILL_TYPE_TEXT) {
            if (isPass && f.pass == null) f.pass = id
            else if (isUser && f.user == null) f.user = id
        }
        for (i in 0 until node.childCount) scan(node.getChildAt(i), f)
    }

    override fun onFillRequest(request: FillRequest, cancel: CancellationSignal, callback: FillCallback) {
        val structure = request.fillContexts.last().structure
        val f = Fields()
        for (i in 0 until structure.windowNodeCount) scan(structure.getWindowNodeAt(i).rootViewNode, f)
        if (f.pass == null && f.user == null) { callback.onSuccess(null); return }
        val pkg = structure.activityComponent.packageName.lowercase()
        if (pkg == packageName) { callback.onSuccess(null); return }
        val all = AutofillVault.read(this)
        fun matches(l: AutofillVault.Login): Boolean {
            if (l.host.isEmpty()) return false
            if (f.web.isNotEmpty()) return f.web == l.host || f.web.endsWith("." + l.host) || l.host.endsWith("." + f.web)
            // An app: its package name names the site (com.instagram.android ↔ instagram.com).
            val name = l.host.split(".").let { if (it.size >= 2) it[it.size - 2] else it[0] }
            return name.length >= 3 && pkg.split(".").contains(name)
        }
        val found = all.filter { matches(it) }.take(5)
        if (found.isEmpty()) { callback.onSuccess(null); return }
        val ids = listOfNotNull(f.user, f.pass).toTypedArray()
        val r = FillResponse.Builder()
        for (l in found) {
            val view = RemoteViews(packageName, android.R.layout.simple_list_item_1).apply {
                setTextViewText(android.R.id.text1, if (l.user.isEmpty()) "PeerX · ${l.title}" else "PeerX · ${l.user}")
            }
            val auth = Intent(this, AutofillAuthActivity::class.java).putExtra("id", l.id)
                .putExtra("user", f.user).putExtra("pass", f.pass)
            val sender = android.app.PendingIntent.getActivity(this, l.id.hashCode(), auth,
                android.app.PendingIntent.FLAG_CANCEL_CURRENT or android.app.PendingIntent.FLAG_MUTABLE).intentSender
            val d = Dataset.Builder(view)
            for (id in ids) d.setValue(id, null, view)
            d.setAuthentication(sender)
            r.addDataset(d.build())
        }
        callback.onSuccess(r.build())
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        callback.onSuccess()
    }
}

/** Asks for the fingerprint or screen lock, then fills in the login. */
@TargetApi(Build.VERSION_CODES.O)
class AutofillAuthActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val b = BiometricPrompt.Builder(this).setTitle("Fill in from PeerX")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                b.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_WEAK or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
            } else {
                @Suppress("DEPRECATION")
                b.setDeviceCredentialAllowed(true)
            }
            b.build().authenticate(CancellationSignal(), mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) = fill()
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) = done(null)
            })
        } else {
            val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            @Suppress("DEPRECATION")
            val i = km.createConfirmDeviceCredentialIntent("Fill in from PeerX", null)
            if (i == null) fill() else startActivityForResult(i, 1)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (resultCode == RESULT_OK) fill() else done(null)
    }

    private fun fill() {
        val id = intent.getStringExtra("id") ?: return done(null)
        val l = AutofillVault.read(this).firstOrNull { it.id == id } ?: return done(null)
        val user = intent.getParcelableExtra<AutofillId>("user")
        val pass = intent.getParcelableExtra<AutofillId>("pass")
        val view = RemoteViews(packageName, android.R.layout.simple_list_item_1).apply { setTextViewText(android.R.id.text1, l.title) }
        val d = Dataset.Builder(view)
        if (user != null) d.setValue(user, AutofillValue.forText(l.user))
        if (pass != null) d.setValue(pass, AutofillValue.forText(l.pass))
        done(d.build())
    }

    private fun done(d: Dataset?) {
        if (d != null) setResult(RESULT_OK, Intent().putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, d)) else setResult(RESULT_CANCELED)
        finish()
    }
}
