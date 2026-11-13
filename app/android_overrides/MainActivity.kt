package pk.cardioreg.cardioreg

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity: Google's document scanner needs a fragment-capable activity.
class MainActivity : FlutterFragmentActivity() {
    private val pickCode = 4711
    private var pending: MethodChannel.Result? = null
    private var sharedText: String? = null
    private var shareChannel: MethodChannel? = null

    // Text shared to CardioReg (e.g. Claude's reply via Share → CardioReg).
    private fun takeShare(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND && intent.type?.startsWith("text/") == true) {
            sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)
            shareChannel?.invokeMethod("shared", null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeShare(intent)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        takeShare(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        shareChannel = MethodChannel(messenger, "cardioreg/share").also { ch ->
            ch.setMethodCallHandler { call, result ->
                if (call.method == "take") { result.success(sharedText); sharedText = null } else result.notImplemented()
            }
        }

        // Screenshot / recent-apps protection.
        MethodChannel(messenger, "cardioreg/secure").setMethodCallHandler { call, result ->
            if (call.method == "setSecure") {
                val on = call.arguments as? Boolean ?: true
                runOnUiThread {
                    if (on) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            } else result.notImplemented()
        }

        // Automatic backup: the user picks one file location once (e.g. Google Drive); the app keeps overwriting it.
        MethodChannel(messenger, "cardioreg/backupfile").setMethodCallHandler { call, result ->
            when (call.method) {
                "choose" -> {
                    if (pending != null) { result.error("busy", "Already choosing", null); return@setMethodCallHandler }
                    pending = result
                    val existing = call.argument<Boolean>("existing") ?: false
                    val i = if (existing) {
                        // Pick a backup file that already exists, with permission to keep writing to it.
                        Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                        }
                    } else {
                        Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "application/octet-stream"
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "CardioReg-auto-backup.crbackup")
                        }
                    }
                    startActivityForResult(i, pickCode)
                }
                "read" -> {
                    val uri = Uri.parse(call.argument<String>("uri"))
                    Thread {
                        try {
                            val bytes = contentResolver.openInputStream(uri)!!.use { it.readBytes() }
                            runOnUiThread { result.success(bytes) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("read", e.message ?: e.toString(), null) }
                        }
                    }.start()
                }
                "write" -> {
                    val uri = Uri.parse(call.argument<String>("uri"))
                    val bytes = call.argument<ByteArray>("bytes")
                    Thread {
                        try {
                            // Some providers (Google Drive among them) accept only "w"; both replace the old content.
                            val out = try { contentResolver.openOutputStream(uri, "wt") } catch (e: Exception) { null }
                                ?: contentResolver.openOutputStream(uri, "w")
                            out!!.use { it.write(bytes) }
                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("write", e.message ?: e.toString(), null) }
                        }
                    }.start()
                }
                "name" -> {
                    try {
                        val uri = Uri.parse(call.argument<String>("uri"))
                        var name: String? = null
                        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                            if (it.moveToFirst()) name = it.getString(0)
                        }
                        result.success(name)
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "release" -> {
                    try {
                        contentResolver.releasePersistableUriPermission(
                            Uri.parse(call.argument<String>("uri")),
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    } catch (_: Exception) {}
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickCode) return
        val r = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { r.success(null); return }
        try {
            contentResolver.takePersistableUriPermission(
                uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        } catch (_: Exception) {}
        r.success(uri.toString())
    }
}
