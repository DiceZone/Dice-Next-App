package zone.dice.dicenext

import android.annotation.SuppressLint
import android.app.ActivityManager
import android.app.AlarmManager
import android.app.AppOpsManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.Process
import android.os.SystemClock
import android.provider.Settings
import android.widget.Toast
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.io.File

/**
 * 厂商省电会冻进程或断后台网，适配器长连接就会反复上下线。
 * 提供电池优化白名单、自启动、后台无限制三项检测与直达系统设置，
 * 并通过 12 分钟定时 Watchdog 持续守护 CoreService 前台常驻。
 */
object KeepAlive {
    const val ACTION_WATCHDOG = "zone.dice.dicenext.WATCHDOG"
    const val EXTRA_OPEN_ROUTE = "open_route"
    const val ITEM_BATTERY = "battery"
    const val ITEM_AUTOSTART = "autostart"
    const val ITEM_BACKGROUND = "background"
    const val ITEM_NOTIFICATION = "notification"

    private const val WATCHDOG_MS = 12 * 60 * 1000L
    private const val MIUI_OP_AUTO_START = 10008

    data class Flag(val on: Boolean, val detectable: Boolean)
    data class Snapshot(
        val battery: Flag,
        val autostart: Flag,
        val background: Flag,
        val notificationsEnabled: Boolean,
        val vendorName: String,
    ) {
        fun flag(id: String): Flag? = when (id) {
            ITEM_BATTERY -> battery
            ITEM_AUTOSTART -> autostart
            ITEM_BACKGROUND -> background
            else -> null
        }
    }

    fun snapshot(ctx: Context): Snapshot {
        return Snapshot(
            battery = Flag(isIgnoringBattery(ctx), true),
            autostart = autostartFlag(ctx),
            background = backgroundFlag(ctx),
            notificationsEnabled = NotificationManagerCompat.from(ctx).areNotificationsEnabled(),
            vendorName = vendor().name.lowercase(),
        )
    }

    fun isIgnoringBattery(ctx: Context): Boolean {
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(ctx.packageName)
    }

    fun ensureService(ctx: Context) {
        val app = ctx.applicationContext
        if (!App.hasBundledCore(app)) return
        val intent = Intent(app, CoreService::class.java)
        try {
            ContextCompat.startForegroundService(app, intent)
        } catch (_: Exception) {
            try {
                app.startService(intent)
            } catch (_: Exception) {
            }
        }
        scheduleWatchdog(app)
    }

    fun findCoreProcessPid(ctx: Context): Int? {
        val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return null
        val target = "${ctx.packageName}:core"
        return am.runningAppProcesses?.firstOrNull { it.processName == target }?.pid
    }

    fun isCoreRunning(ctx: Context): Boolean {
        val app = ctx.applicationContext
        if (!App.hasBundledCore(app)) return false
        val procPid = findCoreProcessPid(app) ?: return false
        val pidFile = File(app.filesDir, CoreService.PID_FILE)
        val recorded = try {
            if (pidFile.isFile) pidFile.readText().trim().toIntOrNull() else null
        } catch (_: Exception) {
            null
        }
        return recorded != null && recorded == procPid
    }

    fun scheduleWatchdog(ctx: Context) {
        val app = ctx.applicationContext
        val am = app.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val trigger = SystemClock.elapsedRealtime() + WATCHDOG_MS
        try {
            am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, trigger, watchdogPending(app))
        } catch (_: Exception) {
            try {
                am.set(AlarmManager.ELAPSED_REALTIME_WAKEUP, trigger, watchdogPending(app))
            } catch (_: Exception) {
            }
        }
    }

    fun cancelWatchdog(ctx: Context) {
        val app = ctx.applicationContext
        val am = app.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pending = watchdogPending(app)
        try {
            am.cancel(pending)
        } catch (_: Exception) {
        }
        try {
            pending.cancel()
        } catch (_: Exception) {
        }
    }

    fun watchdogPending(ctx: Context): PendingIntent {
        val intent = Intent(ctx, KeepAliveReceiver::class.java).setAction(ACTION_WATCHDOG)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(ctx, 42, intent, flags)
    }

    fun settingsPending(ctx: Context): PendingIntent {
        val intent = Intent(ctx, MainActivity::class.java)
            .putExtra(EXTRA_OPEN_ROUTE, "/settings?section=android")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getActivity(ctx, 43, intent, flags)
    }

    fun openItem(ctx: Context, id: String, forceOpen: Boolean = false): Boolean {
        if (id == ITEM_NOTIFICATION) {
            return openNotificationSettings(ctx)
        }
        val flag = snapshot(ctx).flag(id) ?: return false
        if (flag.on && !forceOpen) return false
        val opened = when (id) {
            ITEM_BATTERY -> openBattery(ctx)
            ITEM_AUTOSTART -> openAutostart(ctx)
            ITEM_BACKGROUND -> openBackground(ctx)
            else -> false
        }
        if (!opened) {
            openAppDetails(ctx)
            Toast.makeText(ctx, R.string.keep_alive_manual, Toast.LENGTH_LONG).show()
        }
        return opened
    }

    fun openNotificationSettings(ctx: Context): Boolean {
        val pkg = ctx.packageName
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channelIntent = Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, pkg)
                .putExtra(Settings.EXTRA_CHANNEL_ID, CoreService.CHANNEL_ID)
            if (launch(ctx, channelIntent)) return true

            val appNotifIntent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, pkg)
            if (launch(ctx, appNotifIntent)) return true
        }
        return openAppDetails(ctx)
    }

    private fun openBattery(ctx: Context): Boolean {
        val pkg = ctx.packageName
        if (launch(ctx, batteryRequest(pkg))) return true
        return launch(ctx, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
    }

    private fun openAutostart(ctx: Context): Boolean {
        for (intent in autostartIntents(ctx)) {
            if (launch(ctx, intent)) return true
        }
        return false
    }

    private fun openBackground(ctx: Context): Boolean {
        for (intent in backgroundIntents(ctx)) {
            if (launch(ctx, intent)) return true
        }
        val pkg = ctx.packageName
        val dataSaver = Intent(Settings.ACTION_IGNORE_BACKGROUND_DATA_RESTRICTIONS_SETTINGS)
            .setData(Uri.parse("package:$pkg"))
        if (launch(ctx, dataSaver)) return true
        return false
    }

    private fun openAppDetails(ctx: Context): Boolean {
        return launch(
            ctx,
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.parse("package:${ctx.packageName}")),
        )
    }

    private fun batteryRequest(pkg: String): Intent {
        return Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
            .setData(Uri.parse("package:$pkg"))
    }

    private fun autostartFlag(ctx: Context): Flag {
        when (vendor()) {
            Vendor.XIAOMI -> {
                miuiAutoStart(ctx)?.let { return Flag(it, true) }
                appOpAllowed(ctx, MIUI_OP_AUTO_START)?.let { return Flag(it, true) }
            }
            Vendor.VIVO -> vivoBgStart(ctx)?.let { return Flag(it, true) }
            else -> {}
        }
        return Flag(false, false)
    }

    private fun backgroundFlag(ctx: Context): Flag {
        when (vendor()) {
            Vendor.XIAOMI -> return milletNoRestrict(ctx)?.let { Flag(it, true) } ?: Flag(false, false)
            Vendor.VIVO -> vivoBgStart(ctx)?.let { return Flag(it, true) }
            else -> {}
        }
        if (Build.VERSION.SDK_INT >= 28) {
            val am = ctx.getSystemService(ActivityManager::class.java)
            if (am != null) return Flag(!am.isBackgroundRestricted, true)
        }
        if (Build.VERSION.SDK_INT >= 24) {
            val cm = ctx.getSystemService(ConnectivityManager::class.java)
            if (cm != null) {
                val restricted = cm.restrictBackgroundStatus == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
                return Flag(!restricted, true)
            }
        }
        return Flag(false, false)
    }

    /** 小米省电策略「无限制」会把包名写入 Settings.System.MILLET_NO_RESTRICT_APP。 */
    private fun milletNoRestrict(ctx: Context): Boolean? {
        return try {
            val raw = settingString(ctx, "MILLET_NO_RESTRICT_APP")
                ?: settingString(ctx, "millet_no_restrict_app")
                ?: return null
            val pkg = ctx.packageName
            if (raw.isBlank()) return false
            raw.split(',', ';').map { it.trim() }.any { it.equals(pkg, ignoreCase = true) }
        } catch (_: SecurityException) {
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun settingString(ctx: Context, key: String): String? {
        try {
            Settings.System.getString(ctx.contentResolver, key)?.let { return it }
        } catch (_: Exception) {
        }
        try {
            Settings.Global.getString(ctx.contentResolver, key)?.let { return it }
        } catch (_: Exception) {
        }
        return try {
            ctx.contentResolver.query(
                Uri.parse("content://settings/system/$key"),
                arrayOf("value"),
                null,
                null,
                null,
            )?.use { cursor ->
                if (!cursor.moveToFirst()) return@use null
                val idx = cursor.getColumnIndex("value")
                if (idx >= 0) cursor.getString(idx) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun miuiAutoStart(ctx: Context): Boolean? {
        return try {
            val clazz = Class.forName("android.miui.AppOpsUtils")
            val method = clazz.getDeclaredMethod("getApplicationAutoStart", Context::class.java, String::class.java)
            method.isAccessible = true
            when (method.invoke(null, ctx, ctx.packageName) as Int) {
                0 -> true
                1 -> false
                else -> null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun vivoBgStart(ctx: Context): Boolean? {
        return try {
            val uri = Uri.parse("content://com.vivo.permissionmanager.provider.permission/start_bg_activity")
            ctx.contentResolver.query(uri, arrayOf("currentstate"), "pkgname=?", arrayOf(ctx.packageName), null)?.use { cursor ->
                if (!cursor.moveToFirst()) return null
                cursor.getInt(0) == 0
            }
        } catch (_: Exception) {
            null
        }
    }

    @SuppressLint("SoonBlockedPrivateApi")
    private fun appOpAllowed(ctx: Context, op: Int): Boolean? {
        return try {
            val ops = ctx.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val method = AppOpsManager::class.java.getMethod(
                "checkOpNoThrow",
                Int::class.javaPrimitiveType,
                Int::class.javaPrimitiveType,
                String::class.java,
            )
            val mode = method.invoke(ops, op, Process.myUid(), ctx.packageName) as Int
            when (mode) {
                AppOpsManager.MODE_ALLOWED -> true
                AppOpsManager.MODE_IGNORED, AppOpsManager.MODE_ERRORED -> false
                else -> false
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun autostartIntents(ctx: Context): List<Intent> {
        val pkg = ctx.packageName
        val label = ctx.getString(R.string.app_name)
        val vendor = vendor()
        val list = mutableListOf<Intent>()
        when (vendor) {
            Vendor.XIAOMI -> {
                list += oem(pkg, label, "com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity")
            }
            Vendor.HUAWEI -> {
                list += oem(pkg, label, "com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity")
                list += oem(pkg, label, "com.huawei.systemmanager", "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity")
            }
            Vendor.OPPO -> {
                list += oem(pkg, label, "com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity")
                list += oem(pkg, label, "com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity")
                list += oem(pkg, label, "com.oplus.safecenter", "com.oplus.safecenter.permission.startup.StartupAppListActivity")
                list += oem(pkg, label, "com.oneplus.security", "com.oneplus.security.chainlaunch.view.ChainLaunchAppListActivity")
            }
            Vendor.VIVO -> {
                list += oem(pkg, label, "com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity")
                list += oem(pkg, label, "com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager")
            }
            Vendor.SAMSUNG, Vendor.OTHER -> {}
        }
        return list
    }

    private fun backgroundIntents(ctx: Context): List<Intent> {
        val pkg = ctx.packageName
        val label = ctx.getString(R.string.app_name)
        val list = mutableListOf<Intent>()
        when (vendor()) {
            Vendor.XIAOMI -> {
                list += oem(pkg, label, "com.miui.powerkeeper", "com.miui.powerkeeper.ui.HiddenAppsConfigActivity")
            }
            Vendor.HUAWEI -> {
                list += oem(pkg, label, "com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity")
            }
            Vendor.OPPO -> {
                list += oem(pkg, label, "com.coloros.oppoguardelf", "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity")
            }
            Vendor.VIVO -> {
                list += oem(pkg, label, "com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity")
            }
            Vendor.SAMSUNG -> {
                list += oem(pkg, label, "com.samsung.android.lool", "com.samsung.android.sm.ui.battery.BatteryActivity")
                list += oem(pkg, label, "com.samsung.android.sm", "com.samsung.android.sm.ui.battery.BatteryActivity")
            }
            Vendor.OTHER -> {}
        }
        return list
    }

    private fun oem(pkg: String, label: String, packageName: String, className: String): Intent {
        return Intent()
            .setComponent(ComponentName(packageName, className))
            .putExtra("package_name", pkg)
            .putExtra("packageName", pkg)
            .putExtra("package_label", label)
            .putExtra("extra_pkg_name", pkg)
    }

    private enum class Vendor { XIAOMI, HUAWEI, OPPO, VIVO, SAMSUNG, OTHER }

    private fun vendor(): Vendor {
        val text = (Build.MANUFACTURER + " " + Build.BRAND).lowercase()
        return when {
            listOf("xiaomi", "redmi", "poco", "blackshark").any { text.contains(it) } -> Vendor.XIAOMI
            listOf("huawei", "honor").any { text.contains(it) } -> Vendor.HUAWEI
            listOf("oppo", "realme", "oneplus", "nothing").any { text.contains(it) } -> Vendor.OPPO
            listOf("vivo", "iqoo").any { text.contains(it) } -> Vendor.VIVO
            text.contains("samsung") -> Vendor.SAMSUNG
            else -> Vendor.OTHER
        }
    }

    private fun launch(ctx: Context, intent: Intent): Boolean {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (intent.resolveActivity(ctx.packageManager) == null) return false
        return try {
            ctx.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }
}
