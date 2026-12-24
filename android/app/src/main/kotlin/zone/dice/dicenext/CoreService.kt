package zone.dice.dicenext

import android.annotation.SuppressLint
import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.Process
import android.system.Os
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import java.io.File
import kotlin.concurrent.thread

/**
 * 前台服务里跑 C++ 核心。适配器长连接挂在这个进程上，
 * 所以必须常驻；厂商仍可能冻网或杀进程，被杀后靠 START_STICKY、
 * onTaskRemoved 和 12 分钟 Watchdog 闹钟持续拉起。
 */
class CoreService : Service() {
    companion object {
        const val CHANNEL_ID = "dicenext-core-v2"
        const val NOTIFICATION_ID = 1
        const val RESTART_EXIT = 42
        const val ACTION_RESTART = "zone.dice.dicenext.ACTION_RESTART"
        const val ACTION_STOP = "zone.dice.dicenext.ACTION_STOP"
        const val PID_FILE = ".core.pid"
    }

    private var worker: Thread? = null
    @Volatile
    private var restarting = false
    @Volatile
    private var stopping = false
    private var wakeLock: PowerManager.WakeLock? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        AssetPack.sync(this)
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dicenext:core").apply {
            setReferenceCounted(false)
            acquire()
        }
        bindNetwork()
        KeepAlive.scheduleWatchdog(this)
    }

    @SuppressLint("MissingPermission")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            if (!stopping) {
                stopping = true
                restarting = true
                KeepAlive.cancelWatchdog(this)
                thread(name = "dice-next-core-stop", isDaemon = true) {
                    try {
                        if (Native.available) Native.stop()
                    } catch (_: Throwable) {
                    }
                    try {
                        worker?.join(4000)
                    } catch (_: InterruptedException) {
                    }
                    clearPidFileIfMatching()
                    File(filesDir, ".panel-url").delete()
                    try {
                        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    } catch (_: Throwable) {
                    }
                    stopSelf()
                    Process.killProcess(Process.myPid())
                }
            }
            return START_NOT_STICKY
        }
        val notif = notification()
        ServiceCompat.startForeground(
            this,
            NOTIFICATION_ID,
            notif,
            if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0,
        )
        // Re-post notification if permission was granted after initial cold start
        // so MIUI / HyperOS immediately surfaces the persistent ongoing bar.
        try {
            if (NotificationManagerCompat.from(this).areNotificationsEnabled()) {
                NotificationManagerCompat.from(this).notify(NOTIFICATION_ID, notif)
            }
        } catch (_: Exception) {
        }
        if (intent?.action == ACTION_RESTART) {
            if (!restarting) {
                restarting = true
                thread(name = "dice-next-core-restart", isDaemon = true) {
                    try {
                        if (Native.available) Native.stop()
                    } catch (_: Throwable) {
                    }
                    try {
                        worker?.join(5000)
                    } catch (_: InterruptedException) {
                    }
                    clearPidFileIfMatching()
                    File(filesDir, ".panel-url").delete()
                    try {
                        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    } catch (_: Throwable) {
                    }
                    stopSelf()
                    // Drogon's singleton event loop cannot be re-entered in the same process.
                    // Because CoreService lives in `:core`, killing this process never affects MainActivity.
                    Process.killProcess(Process.myPid())
                }
            }
            return START_NOT_STICKY
        }
        if (!Native.available) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!restarting && worker?.isAlive != true && !Native.isRunning()) {
            worker = thread(name = "dice-next-core", isDaemon = false) {
                val myPid = Process.myPid().toString()
                val code = try {
                    File(filesDir, ".panel-url").delete()
                    File(filesDir, PID_FILE).writeText("$myPid\n")
                    if (Build.VERSION.SDK_INT >= 31) {
                        val soc = Build.SOC_MODEL
                        if (soc.isNotBlank()) Os.setenv("DICENEXT_SOC_MODEL", soc, true)
                    }
                    Native.initDns(getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager)
                    Os.setenv("DICENEXT_ANDROID_APP_VARIANT", "flutter", true)
                    Native.run(filesDir.absolutePath)
                } catch (_: UnsatisfiedLinkError) {
                    stopSelf()
                    return@thread
                } finally {
                    clearPidFileIfMatching()
                }
                if (restarting) return@thread
                if (code == RESTART_EXIT) {
                    Process.killProcess(Process.myPid())
                } else {
                    stopSelf()
                }
            }
        }
        KeepAlive.scheduleWatchdog(this)
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!stopping) {
            KeepAlive.ensureService(this)
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        unbindNetwork()
        if (Native.available) Native.stop()
        clearPidFileIfMatching()
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        super.onDestroy()
    }

    private fun clearPidFileIfMatching() {
        try {
            val file = File(filesDir, PID_FILE)
            if (file.isFile && file.readText().trim() == Process.myPid().toString()) {
                file.delete()
            }
        } catch (_: Exception) {
        }
    }

    private fun bindNetwork() {
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {}
            override fun onLost(network: Network) {}
        }
        networkCallback = cb
        try {
            cm.requestNetwork(request, cb)
        } catch (_: Exception) {
            try {
                cm.registerDefaultNetworkCallback(cb)
            } catch (_: Exception) {
                networkCallback = null
            }
        }
    }

    private fun unbindNetwork() {
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        networkCallback?.let {
            try {
                cm.unregisterNetworkCallback(it)
            } catch (_: Exception) {
            }
        }
        networkCallback = null
    }

    private fun notification(): Notification {
        val launch = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP,
            ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(applicationInfo.loadLabel(packageManager))
            .setContentText(getString(R.string.notification_running))
            .setSmallIcon(R.drawable.ic_notification)
            .setContentIntent(launch)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .addAction(
                R.drawable.ic_notification,
                getString(R.string.keep_alive_open),
                KeepAlive.settingsPending(this),
            )
            .build()
    }
}
