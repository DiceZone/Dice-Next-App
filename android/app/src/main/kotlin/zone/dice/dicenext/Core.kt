package zone.dice.dicenext

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import java.io.File

/**
 * One core on this device: the App's own one, whose data is in filesDir, or one
 * the user added, in app_cores/<id> (lib/platform/local_core_store.dart).
 * The native core runs once per process, so each has a service and a process of
 * its own.
 */
class Core private constructor(context: Context, private val slot: Int) {
    private val app = context.applicationContext

    val id = if (slot == 1) MAIN else "$slot"

    val dir: File =
        if (slot == 1) app.filesDir else File(app.getDir("cores", Context.MODE_PRIVATE), id)

    /** An added core is complete once it has its name. */
    val exists: Boolean get() = slot == 1 || File(dir, ".app-name").isFile

    /** Whether opening the App or starting the device starts this core. */
    val autostart: Boolean get() = !File(dir, ".app-no-autostart").exists()

    /**
     * Set while this core is meant to be closed, so that neither the watchdog
     * nor the system brings it up again.
     */
    var stopped: Boolean
        get() = File(dir, STOPPED_FILE).exists()
        set(value) {
            val file = File(dir, STOPPED_FILE)
            try {
                if (value) file.writeText("") else file.delete()
            } catch (_: java.io.IOException) {
            }
        }

    val pidFile: File get() = File(dir, ".core.pid")
    val panelUrlFile: File get() = File(dir, ".panel-url")

    fun pid(): Int? {
        val am = app.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return null
        val process = processName(app, slot)
        return am.runningAppProcesses?.firstOrNull { it.processName == process }?.pid
    }

    /** Whether the core itself runs, not only the process around it. */
    fun isRunning(): Boolean {
        val pid = pid() ?: return false
        return try {
            pidFile.readText().trim().toIntOrNull() == pid
        } catch (_: java.io.IOException) {
            false
        }
    }

    fun panelUrl(): String? = try {
        panelUrlFile.readText().trim().trimEnd('/').takeIf { it.startsWith("http://") }
    } catch (_: java.io.IOException) {
        // CoreService removes and replaces the file on cold starts.
        null
    }

    /** Starts the core, or refreshes its notification while it runs. */
    fun start(delayMs: Long = 0) {
        if (stopped) stopped = false
        val intent = Intent(app, SERVICES[slot - 1]).putExtra(CoreService.EXTRA_DELAY_MS, delayMs)
        try {
            ContextCompat.startForegroundService(app, intent)
        } catch (_: Exception) {
            try {
                app.startService(intent)
            } catch (_: Exception) {
            }
        }
        KeepAlive.scheduleWatchdog(app)
    }

    private fun requestStop() {
        val intent = Intent(app, SERVICES[slot - 1]).setAction(CoreService.ACTION_STOP)
        try {
            app.startService(intent)
        } catch (_: Exception) {
            try {
                app.stopService(Intent(app, SERVICES[slot - 1]))
            } catch (_: Exception) {
            }
        }
    }

    companion object {
        const val MAIN = "main"
        private const val STOPPED_FILE = ".app-stopped"

        /** One entry per process declared in the manifest. */
        private val SERVICES = listOf(
            CoreService::class.java,
            CoreService2::class.java,
            CoreService3::class.java,
            CoreService4::class.java,
            CoreService5::class.java,
            CoreService6::class.java,
            CoreService7::class.java,
            CoreService8::class.java,
        )

        private fun processName(context: Context, slot: Int) =
            "${context.packageName}:core" + if (slot == 1) "" else "$slot"

        fun all(context: Context): List<Core> =
            SERVICES.indices.map { Core(context, it + 1) }.filter { it.exists }

        fun find(context: Context, id: String?): Core? =
            all(context).firstOrNull { it.id == (id ?: MAIN) }

        /** The core this process is for, or null in the App's own process. */
        fun ofProcess(context: Context): Core? {
            val name = App.currentProcessName(context)
            val slot = SERVICES.indices.firstOrNull { processName(context, it + 1) == name }
            return slot?.let { Core(context, it + 1) }
        }

        /**
         * Shuts [cores] down side by side and ends what is left of them. Blocks
         * for a few seconds. Returns whether all are gone.
         */
        fun shutDown(cores: List<Core>): Boolean {
            val pids = cores.mapNotNull { core -> core.pid()?.let { core to it } }
            fun left() = pids.filter { (core, pid) -> core.pid() == pid }
            fun waitUntilGone(limitMs: Long) {
                val deadline = System.currentTimeMillis() + limitMs
                while (System.currentTimeMillis() < deadline && left().isNotEmpty()) {
                    Thread.sleep(100)
                }
            }
            pids.forEach { (core, _) -> core.requestStop() }
            waitUntilGone(5000)
            left().forEach { (_, pid) -> android.os.Process.killProcess(pid) }
            waitUntilGone(1500)
            val alive = left().map { (core, _) -> core.id }
            for (core in cores) {
                if (core.id in alive) continue
                core.panelUrlFile.delete()
                core.pidFile.delete()
            }
            return alive.isEmpty()
        }
    }
}
