package zone.dice.dicenext

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.os.Process
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.util.Date

internal object ClientCrashLogs {
    private const val MAX_TRACE_BYTES = 128 * 1024

    fun directory(context: Context) = File(context.noBackupFilesDir, "error-logs")

    fun install(context: Context, importHistorical: Boolean = true) {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, failure ->
            try {
                val timestamp = System.currentTimeMillis()
                val trace = StringWriter().also { failure.printStackTrace(PrintWriter(it)) }
                logFile(context, timestamp, Process.myPid()).writeText(
                    "${Date(timestamp)} [Android uncaught exception] ${thread.name}\n" +
                        trace.toString().take(MAX_TRACE_BYTES / 3),
                )
            } catch (_: Throwable) {
                // Preserve the system crash handler even when storage is unavailable.
            } finally {
                if (previous != null) previous.uncaughtException(thread, failure)
                else Process.killProcess(Process.myPid())
            }
        }
        if (importHistorical && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Thread({ runCatching { importNativeCrashes(context) } }, "Crash logs").start()
        }
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.R)
    private fun importNativeCrashes(context: Context) {
        val preferences = context.getSharedPreferences("client_crash_logs", Context.MODE_PRIVATE)
        val lastImported = preferences.getLong("last_native_crash", 0)
        val manager = context.getSystemService(ActivityManager::class.java) ?: return
        val crashes = manager.getHistoricalProcessExitReasons(context.packageName, 0, 16)
            .filter { it.reason == ApplicationExitInfo.REASON_CRASH_NATIVE && it.timestamp > lastImported }
            .sortedBy { it.timestamp }
        for (crash in crashes) {
            val filename = logFile(context, crash.timestamp, crash.pid)
            val trace = runCatching {
                crash.traceInputStream?.use { input ->
                    val buffer = ByteArray(MAX_TRACE_BYTES)
                    var length = 0
                    while (length < buffer.size) {
                        val read = input.read(buffer, length, buffer.size - length)
                        if (read <= 0) break
                        length += read
                    }
                    // Native tombstones can be binary protobufs. Keep only text traces.
                    if (length > 0 && (0 until length).none { buffer[it] == 0.toByte() }) {
                        String(buffer, 0, length, Charsets.UTF_8)
                    } else null
                }
            }.getOrNull()
            filename.writeText(buildString {
                appendLine("${Date(crash.timestamp)} [Android native crash] ${crash.processName}")
                appendLine("PID ${crash.pid}, status ${crash.status}")
                crash.description?.let { appendLine(it) }
                trace?.let { appendLine(it) }
            })
        }
        if (crashes.isNotEmpty()) {
            preferences.edit().putLong("last_native_crash", crashes.last().timestamp).apply()
        }
    }

    private fun logFile(context: Context, timestamp: Long, pid: Int): File {
        val directory = directory(context)
        directory.mkdirs()
        return File(directory, "native-android-$timestamp-$pid.log")
    }
}
