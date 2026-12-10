package zone.dice.dicenext

import android.app.ActivityManager
import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.zip.ZipFile

class App : Application() {
    override fun onCreate() {
        super.onCreate()
        val coreProcess = isCoreProcess(this)
        ClientCrashLogs.install(this, importHistorical = !coreProcess)
        instance = this
        if (!hasBundledCore(this)) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            // Remove legacy IMPORTANCE_LOW channel if present so Xiaomi / HyperOS
            // shows the persistent service notification cleanly in the status bar.
            try {
                nm.deleteNotificationChannel("dicenext-core")
            } catch (_: Exception) {
            }
            val channel = NotificationChannel(
                CoreService.CHANNEL_ID,
                getString(R.string.notification_channel),
                NotificationManager.IMPORTANCE_DEFAULT,
            )
            channel.setShowBadge(false)
            channel.setSound(null, null)
            channel.enableVibration(false)
            channel.lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            nm.createNotificationChannel(channel)
        }
        // Only sync assets inside the isolated :core process so UI and core
        // never race on the same files under filesDir.
        if (coreProcess) {
            AssetPack.sync(this)
        }
    }

    companion object {
        lateinit var instance: App
            private set

        @Volatile
        private var bundledCoreCached: Boolean? = null

        fun currentProcessName(context: Context): String {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                return Application.getProcessName() ?: context.packageName
            }
            val pid = Process.myPid()
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            return am?.runningAppProcesses?.firstOrNull { it.pid == pid }?.processName
                ?: context.packageName
        }

        fun isCoreProcess(context: Context): Boolean =
            currentProcessName(context) == "${context.packageName}:core"

        /**
         * Detects whether this APK ships `libdice-next.so` without loading the
         * shared library into the Flutter UI process.
         */
        fun hasBundledCore(context: Context): Boolean {
            bundledCoreCached?.let { return it }
            val app = context.applicationContext
            val detected = run {
                val libDir = app.applicationInfo.nativeLibraryDir
                if (!libDir.isNullOrBlank() && File(libDir, "libdice-next.so").isFile) {
                    return@run true
                }
                if (isCoreProcess(app)) {
                    return@run Native.available
                }
                val sourceDir = app.applicationInfo.sourceDir
                if (sourceDir.isNullOrBlank()) {
                    false
                } else {
                    runCatching {
                        ZipFile(sourceDir).use { zip ->
                            val entries = zip.entries()
                            var found = false
                            while (entries.hasMoreElements()) {
                                val name = entries.nextElement().name
                                if (name.startsWith("lib/") && name.endsWith("/libdice-next.so")) {
                                    found = true
                                    break
                                }
                            }
                            found
                        }
                    }.getOrDefault(false)
                }
            }
            bundledCoreCached = detected
            return detected
        }

        fun installUpdate(path: String): String {
            val app = if (::instance.isInitialized) instance else return "app is not ready"
            return try {
                app.startPackageInstall(path)
                ""
            } catch (e: Exception) {
                e.message ?: "cannot start package installer"
            }
        }
    }

    private fun startPackageInstall(path: String) {
        val apk = File(path).canonicalFile
        require(
            apk.parentFile == File(filesDir, "updates/pending").canonicalFile &&
                apk.extension.equals("apk", true),
        )
        if (!apk.isFile) throw IllegalStateException(getString(R.string.install_apk_missing))
        require(packageManager.getPackageArchiveInfo(apk.path, 0)?.packageName == packageName) {
            getString(R.string.install_apk_mismatch)
        }
        if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            throw IllegalStateException(getString(R.string.install_unknown_apps))
        }
        runOnMain {
            try {
                openSystemInstaller(apk)
            } catch (_: Exception) {
                commitInstallerSession(apk)
            }
        }
    }

    private fun openSystemInstaller(apk: File) {
        val uri = FileProvider.getUriForFile(this, "$packageName.files", apk)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addCategory(Intent.CATEGORY_DEFAULT)
        }
        val matches = packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
        if (matches.isEmpty()) throw IllegalStateException(getString(R.string.install_apk_missing))
        for (resolve in matches) {
            grantUriPermission(
                resolve.activityInfo.packageName,
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION,
            )
        }
        val activity = MainActivity.foreground()
        if (activity != null) {
            activity.startActivity(intent)
        } else {
            startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    private fun commitInstallerSession(apk: File) {
        val installer = packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(packageName)
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
        }
        val sessionId = installer.createSession(params)
        try {
            installer.openSession(sessionId).use { session ->
                FileInputStream(apk).use { input ->
                    session.openWrite("base.apk", 0, apk.length()).use { out ->
                        input.copyTo(out)
                        session.fsync(out)
                    }
                }
                val callback = Intent(this, InstallConfirmActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                val pending = PendingIntent.getActivity(this, sessionId, callback, flags)
                session.commit(pending.intentSender)
            }
        } catch (e: Exception) {
            installer.abandonSession(sessionId)
            throw e
        }
    }

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
            return
        }
        val done = CountDownLatch(1)
        var failure: Exception? = null
        Handler(Looper.getMainLooper()).post {
            try {
                block()
            } catch (e: Exception) {
                failure = e
            } finally {
                done.countDown()
            }
        }
        if (!done.await(15, TimeUnit.SECONDS)) {
            throw IllegalStateException(getString(R.string.install_apk_missing))
        }
        failure?.let { throw it }
    }
}
