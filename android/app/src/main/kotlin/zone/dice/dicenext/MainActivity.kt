package zone.dice.dicenext

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.provider.Settings
import android.util.Base64
import android.widget.Toast
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.lang.ref.WeakReference

/**
 * Flutter host Activity. Core lifecycle belongs exclusively to CoreService;
 * Activity onStop/onDestroy must NEVER stop the native core.
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "zone.dice.dicenext/core"
        private const val REQ_POST_NOTIFICATIONS = 1001
        private const val REQ_SAVE_DOCUMENT = 1002
        private var currentRef: WeakReference<MainActivity>? = null

        fun foreground(): MainActivity? {
            val act = currentRef?.get() ?: return null
            return if (act.isFinishing || act.isDestroyed) null else act
        }
    }

    private var coreChannel: MethodChannel? = null
    private var pendingDocument: Pair<ByteArray, MethodChannel.Result>? = null
    @Volatile
    private var quitting = false
    private val chatPhotos = AndroidChatPhotos(this)
    private val intro = AndroidLaunchIntro(this)

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= 29) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        if (savedInstanceState == null) intro.show()
        currentRef = WeakReference(this)
        if (App.hasBundledCore(this)) {
            requestNotificationPermissionIfNeeded()
            KeepAlive.ensureService(this)
            maybePromptBatteryOptimizationOnce()
        }
    }

    override fun onResume() {
        super.onResume()
        currentRef = WeakReference(this)
        // Re-assert CoreService foreground notification on resume so MIUI/HyperOS
        // immediately shows the ongoing bar after permission changes.
        if (!quitting && App.hasBundledCore(this)) {
            KeepAlive.ensureService(this)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val route = intent.getStringExtra(KeepAlive.EXTRA_OPEN_ROUTE)
        if (!route.isNullOrBlank()) {
            coreChannel?.invokeMethod("openRoute", route)
        }
    }

    override fun onDestroy() {
        pendingDocument?.second?.success(false)
        pendingDocument = null
        intro.dispose()
        chatPhotos.dispose()
        if (currentRef?.get() === this) {
            currentRef = null
        }
        super.onDestroy()
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        intro.onFlutterReady()
    }

    @Deprecated("Used by the system document picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (handleSaveDocumentResult(requestCode, resultCode, data)) return
        if (!chatPhotos.handle(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            // Immediately refresh CoreService so the persistent ongoing notification
            // appears in the status bar the instant permission is granted!
            KeepAlive.ensureService(this)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        coreChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickChatPhotos" -> chatPhotos.open(
                    call.argument<Boolean>("camera") == true,
                    call.argument<Int>("limit") ?: 9,
                    result,
                )
                "hardwareInfo" -> result.success(hardwareInfo())
                "getCoreInfo" -> {
                    val hasCore = App.hasBundledCore(this)
                    val running = hasCore && KeepAlive.isCoreRunning(this)
                    // Read only process state while Flutter waits for the listener.
                    val snap = if (call.argument<Boolean>("lifecycleOnly") == true) null
                        else KeepAlive.snapshot(this)
                    result.success(
                        mapOf(
                            "nativeAvailable" to hasCore,
                            "coreRunning" to running,
                            "ignoringBatteryOptimizations" to snap?.battery?.on,
                            "autostart" to snap?.autostart?.on,
                            "autostartDetectable" to snap?.autostart?.detectable,
                            "background" to snap?.background?.on,
                            "backgroundDetectable" to snap?.background?.detectable,
                            "notificationsEnabled" to snap?.notificationsEnabled,
                            "vendor" to snap?.vendorName,
                            "panelUrl" to readPanelUrl(),
                            "filesDir" to filesDir.absolutePath,
                        ),
                    )
                }
                "ensureCoreStarted" -> {
                    KeepAlive.ensureService(this)
                    result.success(App.hasBundledCore(this))
                }
                "restartCore" -> restartBundledCore(result)
                "quitApp" -> quitApplication(result)
                "openKeepAliveItem" -> {
                    val id = call.argument<String>("id").orEmpty()
                    val force = call.argument<Boolean>("force") ?: true
                    result.success(KeepAlive.openItem(this, id, forceOpen = force))
                }
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS,
                        ) != PackageManager.PERMISSION_GRANTED
                    ) {
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_POST_NOTIFICATIONS,
                        )
                        result.success(true)
                    } else {
                        result.success(KeepAlive.openNotificationSettings(this))
                    }
                }
                "openNotificationSettings" -> {
                    result.success(KeepAlive.openNotificationSettings(this))
                }
                "requestIgnoreBatteryOptimizations" -> {
                    result.success(KeepAlive.openItem(this, KeepAlive.ITEM_BATTERY, forceOpen = true))
                }
                "openBatterySettings" -> {
                    result.success(openBatterySettings())
                }
                "installUpdate" -> {
                    val path = call.argument<String>("path").orEmpty()
                    result.success(App.installUpdate(path))
                }
                "openExternalUrl" -> {
                    val url = call.argument<String>("url")
                    if (!url.isNullOrBlank()) openExternal(url)
                    result.success(null)
                }
                "saveDocument" -> saveDocument(
                    call.argument<String>("filename"),
                    call.argument<ByteArray>("bytes"),
                    result,
                )
                "errorLogDirectory" -> result.success(ClientCrashLogs.directory(this).absolutePath)
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun saveDocument(filename: String?, bytes: ByteArray?, result: MethodChannel.Result) {
        if (filename.isNullOrBlank() || bytes == null || pendingDocument != null) {
            result.error("save_document", "No document to save or a save dialog is already open", null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = if (filename.endsWith(".html")) "text/html" else "text/plain"
            putExtra(Intent.EXTRA_TITLE, filename)
        }
        pendingDocument = bytes to result
        try {
            startActivityForResult(intent, REQ_SAVE_DOCUMENT)
        } catch (failure: Exception) {
            pendingDocument = null
            result.error("save_document", failure.message, null)
        }
    }

    private fun handleSaveDocumentResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_SAVE_DOCUMENT) return false
        val (bytes, result) = pendingDocument ?: return true
        pendingDocument = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(false)
            return true
        }
        Thread({
            val saved = runCatching {
                val stream = contentResolver.openOutputStream(uri, "wt")
                    ?: error("Could not open selected file")
                stream.use { it.write(bytes) }
            }
            runOnUiThread {
                saved.fold(
                    onSuccess = { result.success(true) },
                    onFailure = { result.error("save_document", it.message, null) },
                )
            }
        }, "Save document").start()
        return true
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQ_POST_NOTIFICATIONS,
            )
        }
    }

    private fun quitApplication(result: MethodChannel.Result) {
        if (quitting) {
            result.success(true)
            return
        }
        quitting = true
        val app = applicationContext
        Thread({
            try {
                KeepAlive.cancelWatchdog(app)
                if (App.hasBundledCore(app)) {
                    val corePid = KeepAlive.findCoreProcessPid(app)
                    if (corePid != null) {
                        val intent = Intent(app, CoreService::class.java)
                            .setAction(CoreService.ACTION_STOP)
                        try {
                            app.startService(intent)
                        } catch (_: Exception) {
                            try {
                                app.stopService(Intent(app, CoreService::class.java))
                            } catch (_: Exception) {
                            }
                        }
                        val deadline = System.currentTimeMillis() + 4500L
                        while (System.currentTimeMillis() < deadline &&
                            KeepAlive.findCoreProcessPid(app) == corePid
                        ) {
                            Thread.sleep(100)
                        }
                        val remaining = KeepAlive.findCoreProcessPid(app)
                        if (remaining != null) {
                            try {
                                Process.killProcess(remaining)
                            } catch (_: Exception) {
                            }
                            val killDeadline = System.currentTimeMillis() + 1000L
                            while (System.currentTimeMillis() < killDeadline &&
                                KeepAlive.findCoreProcessPid(app) != null
                            ) {
                                Thread.sleep(50)
                            }
                        }
                    }
                    File(app.filesDir, ".panel-url").delete()
                    File(app.filesDir, CoreService.PID_FILE).delete()
                }
            } catch (_: Exception) {
            }
            runOnUiThread {
                try {
                    result.success(true)
                } catch (_: Exception) {
                }
                finishAndRemoveTask()
                window.decorView.postDelayed({
                    Process.killProcess(Process.myPid())
                }, 150L)
            }
        }, "Quit Dice!Next").start()
    }

    private fun restartBundledCore(result: MethodChannel.Result) {
        if (!App.hasBundledCore(this)) {
            result.success(false)
            return
        }
        val app = applicationContext
        Thread({
            val ok = try {
                val oldPid = KeepAlive.findCoreProcessPid(app)
                if (oldPid != null) {
                    val intent = Intent(app, CoreService::class.java)
                        .setAction(CoreService.ACTION_RESTART)
                    try {
                        app.startService(intent)
                    } catch (_: Exception) {
                        try {
                            ContextCompat.startForegroundService(app, intent)
                        } catch (_: Exception) {
                        }
                    }
                    val gracefulDeadline = System.currentTimeMillis() + 5000L
                    while (System.currentTimeMillis() < gracefulDeadline &&
                        KeepAlive.findCoreProcessPid(app) == oldPid
                    ) {
                        Thread.sleep(100)
                    }
                    if (KeepAlive.findCoreProcessPid(app) == oldPid) {
                        try {
                            Process.killProcess(oldPid)
                        } catch (_: Exception) {
                        }
                        val killDeadline = System.currentTimeMillis() + 1500L
                        while (System.currentTimeMillis() < killDeadline &&
                            KeepAlive.findCoreProcessPid(app) == oldPid
                        ) {
                            Thread.sleep(50)
                        }
                    }
                }
                File(app.filesDir, ".panel-url").delete()
                File(app.filesDir, CoreService.PID_FILE).delete()
                KeepAlive.ensureService(app)
                true
            } catch (_: Exception) {
                false
            }
            runOnUiThread {
                result.success(ok)
            }
        }, "Restart bundled core").start()
    }

    // Queried only when the hardware details page is visible.
    private fun hardwareInfo(): Map<String, Any> {
        val fields = mutableMapOf<String, Any>(
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "board" to Build.BOARD,
            "platform" to Build.HARDWARE,
            "abis" to Build.SUPPORTED_ABIS.joinToString(", "),
            "os" to "Android ${Build.VERSION.RELEASE} · API ${Build.VERSION.SDK_INT}",
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            fields["soc"] = listOf(Build.SOC_MANUFACTURER, Build.SOC_MODEL)
                .filter { it.isNotBlank() && it != Build.UNKNOWN }.joinToString(" ")
        }
        val manager = getSystemService(android.app.ActivityManager::class.java)
        if (manager != null) {
            val memory = android.app.ActivityManager.MemoryInfo()
            manager.getMemoryInfo(memory)
            fields["ramBytes"] = memory.totalMem
            fields["availableBytes"] = memory.availMem
            manager.deviceConfigurationInfo?.glEsVersion?.let { fields["gles"] = it }
        }
        runCatching {
            val storage = android.os.StatFs(filesDir.absolutePath)
            fields["storageBytes"] = storage.totalBytes
            fields["freeBytes"] = storage.availableBytes
        }
        return fields
    }

    private fun readPanelUrl(): String? {
        val file = File(filesDir, ".panel-url")
        return try {
            file.readText().trim().trimEnd('/').takeIf { it.startsWith("http://") }
        } catch (_: java.io.IOException) {
            // CoreService removes and replaces the file on cold starts.
            null
        }
    }

    private fun maybePromptBatteryOptimizationOnce() {
        val prefs = getSharedPreferences("dicenext", MODE_PRIVATE)
        if (prefs.getBoolean("asked_battery", false)) return
        if (KeepAlive.isIgnoringBattery(this)) return
        prefs.edit().putBoolean("asked_battery", true).apply()
        KeepAlive.openItem(this, KeepAlive.ITEM_BATTERY)
    }

    private fun openBatterySettings(): Boolean {
        return try {
            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openExternal(url: String) {
        val uri = try {
            Uri.parse(url)
        } catch (_: Exception) {
            return
        }
        val scheme = uri.scheme?.lowercase() ?: return
        if (scheme != "http" && scheme != "https" && scheme != "mqqapi" && scheme != "mqq") return
        val targets = ArrayList<Uri>()
        if (scheme == "http" || scheme == "https") {
            val host = uri.host.orEmpty().lowercase()
            if (host == "q.qq.com" || host.endsWith(".q.qq.com") || host.endsWith(".qq.com")) {
                targets += qqForwardUri(url, encodedQuery = true)
                targets += qqForwardUri(url, encodedQuery = false)
            }
        }
        targets += uri
        for (target in targets) {
            val intent = Intent(Intent.ACTION_VIEW, target).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                startActivity(intent)
                return
            } catch (_: Exception) {
            }
        }
        try {
            startActivity(
                Intent.createChooser(
                    Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    getString(R.string.open_url_chooser),
                ),
            )
        } catch (_: Exception) {
            Toast.makeText(this, getString(R.string.open_url_failed), Toast.LENGTH_LONG).show()
        }
    }

    private fun qqForwardUri(url: String, encodedQuery: Boolean): Uri {
        val prefix = Base64.encodeToString(url.toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
        val inner = "src_type=web&version=1&url_prefix=$prefix&t=${System.currentTimeMillis()}"
        return if (encodedQuery) {
            Uri.parse("mqqapi://forward/url?${Uri.encode(inner)}&plg_auth=1")
        } else {
            Uri.parse("mqqapi://forward/url?$inner&plg_auth=1")
        }
    }
}
