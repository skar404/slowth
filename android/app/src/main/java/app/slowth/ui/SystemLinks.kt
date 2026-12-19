package app.slowth.ui

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import app.slowth.detect.Service
import app.slowth.detect.SlowthAccessibilityService
import java.io.File

object SystemLinks {
    const val SOURCE_URL = "https://github.com/skar404/slowth"

    /** Enabled in system settings. The service may still be not yet bound; see [SlowthAccessibilityService.running]. */
    fun isServiceEnabled(ctx: Context): Boolean {
        val me = ComponentName(ctx, SlowthAccessibilityService::class.java)
        val enabled = Settings.Secure.getString(ctx.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        return enabled.split(':').any { ComponentName.unflattenFromString(it) == me }
    }

    fun openAccessibilitySettings(ctx: Context) = start(ctx, Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))

    fun openBatterySettings(ctx: Context) {
        if (!start(ctx, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))) {
            start(ctx, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${ctx.packageName}")))
        }
    }

    /** App info, where Android 13+ hides "Allow restricted settings" for apps installed from an APK. */
    fun openAppInfo(ctx: Context) =
        start(ctx, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${ctx.packageName}")))

    fun openSource(ctx: Context) = start(ctx, Intent(Intent.ACTION_VIEW, Uri.parse(SOURCE_URL)))

    fun isInstalled(ctx: Context, service: Service): Boolean = service.packages.any {
        try {
            ctx.packageManager.getPackageInfo(it, 0); true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }

    fun share(ctx: Context, file: File) {
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.files", file)
        val send = Intent(Intent.ACTION_SEND)
            .setType("application/json")
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        start(ctx, Intent.createChooser(send, file.name))
    }

    private fun start(ctx: Context, intent: Intent): Boolean = try {
        ctx.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true
    } catch (_: Exception) {
        false
    }
}
