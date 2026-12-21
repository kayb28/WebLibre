package eu.weblibre.flutter_mozilla_components.startup

import android.content.Context
import android.content.pm.PackageInfo
import android.os.Build
import eu.weblibre.flutter_mozilla_components.BuildConfig
import mozilla.telemetry.glean.BuildInfo
import mozilla.telemetry.glean.Glean
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Initializes the Glean SDK with upload disabled.
 *
 * GeckoView apps that never initialize Glean leak memory: FOG (the Rust-side
 * Glean inside Gecko) enqueues everything the child processes report into a
 * pre-init queue in the main process, and without an initialized SDK nothing
 * ever drains it — roughly 0.6–0.8 MB a minute, for as long as the process
 * lives (Mozilla bug 2083374). Mozilla's documented way out for embedders
 * that want no telemetry is to initialize the SDK anyway, with upload off:
 * the queue stops growing and nothing leaves the device.
 *
 * The caller is [EngineProvider.getOrCreateRuntime], immediately after the
 * GeckoRuntime is created. Initializing the SDK BEFORE any runtime existed
 * crashed the app at startup (builds 603 and 633), while the dependency on
 * its own is harmless (build 643: present, never called, opened fine) — the
 * early call was the cause, so the SDK goes on only once Gecko is alive.
 * The once-per-process guarantee is enforced here, not by the caller, so no
 * present or future call site has to get it right. The SDK version is pinned
 * in this module's build.gradle to the one GeckoView's bundled native half
 * declares.
 */
object GleanBootstrap {
    private val started = AtomicBoolean(false)

    fun initialize(context: Context) {
        if (!started.compareAndSet(false, true)) return

        val packageInfo = context.packageManager.getPackageInfo(context.packageName, 0)

        val buildDate = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
        buildDate.timeInMillis = BuildConfig.BUILD_DATE_MS

        Glean.initialize(
            applicationContext = context.applicationContext,
            uploadEnabled = false,
            buildInfo = BuildInfo(
                versionCode = packageInfo.versionCodeString(),
                versionName = packageInfo.versionName ?: "",
                buildDate = buildDate,
            ),
        )
    }

    @Suppress("DEPRECATION")
    private fun PackageInfo.versionCodeString(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            longVersionCode.toString()
        } else {
            versionCode.toString()
        }
}
