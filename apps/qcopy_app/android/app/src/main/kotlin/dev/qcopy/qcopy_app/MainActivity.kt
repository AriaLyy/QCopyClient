package dev.qcopy.qcopy_app

import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
import dev.qcopy.qcopy_app.widget.QCopyHybridWidgetProvider
import dev.qcopy.qcopy_app.widget.QCopyListWidgetProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_MULTICAST_LOCK)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Returns whether the lock is actually held; the raw-mDNS
                    // browser logs a false here instead of silently browsing
                    // into a filtered-multicast void.
                    "acquire" -> result.success(acquireMulticastLock())
                    "release" -> {
                        releaseMulticastLock()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_LOCAL_NETWORK)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStatus" -> result.success(localNetworkStatus())
                    "request" -> requestLocalNetwork(result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_WIDGET_PINNER)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // True = the system pin dialog was raised; false covers
                    // an unsupported launcher, an unknown provider, or any
                    // failure — the Dart side shows manual-add guidance.
                    "pin" -> result.success(pinWidget(call.argument<String>("provider")))
                    else -> result.notImplemented()
                }
            }
    }

    // --- Widget pin (settings → 桌面小组件, widget round 12) ------------------

    /**
     * Requests the launcher to pin one of OUR two widget providers
     * (requestPinAppWidget, Android 8+). The provider argument is a
     * whitelist key — arbitrary component names are rejected here, so the
     * channel can never pin anything but our own widgets.
     *
     * MIUI/HyperOS exception (device-proven 2026-12-08 21:13): the pin
     * request DOES reach the system and AddItemActivity IS started, but it
     * self-destroys within ~20ms without drawing (logcat
     * DestroyActivityItem mFinished=true, six consecutive attempts) — MIUI
     * only fully opens the pin flow to store-installed release builds, so a
     * sideloaded debug build gets a silent flash. We skip the pointless
     * flash and answer false directly; the Dart side then shows the
     * manual-add guidance instead.
     */
    private fun pinWidget(provider: String?): Boolean {
        if (isMiuiLikeLauncher()) return false
        val component = when (provider) {
            "dev.qcopy.qcopy_app.widget.QCopyListWidgetProvider" ->
                ComponentName(applicationContext, QCopyListWidgetProvider::class.java)
            "dev.qcopy.qcopy_app.widget.QCopyHybridWidgetProvider" ->
                ComponentName(applicationContext, QCopyHybridWidgetProvider::class.java)
            else -> return false
        }
        return try {
            val manager = AppWidgetManager.getInstance(applicationContext)
            manager.isRequestPinAppWidgetSupported &&
                manager.requestPinAppWidget(component, null, null)
        } catch (e: Exception) {
            false
        }
    }

    /** MIUI/HyperOS marker — both props exist on HyperOS 4 (V816 / OS4.0). */
    private fun isMiuiLikeLauncher(): Boolean = try {
        val get = Class.forName("android.os.SystemProperties")
            .getMethod("get", String::class.java)
        (get.invoke(null, "ro.miui.ui.version.name") as? String)?.isNotEmpty() == true ||
            (get.invoke(null, "ro.mi.os.version.name") as? String)?.isNotEmpty() == true
    } catch (e: Exception) {
        false
    }

    // --- MulticastLock ------------------------------------------------------

    private fun acquireMulticastLock(): Boolean {
        val current = multicastLock
        if (current != null && current.isHeld) return true
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        return try {
            multicastLock = wm.createMulticastLock(LOCK_TAG).apply {
                setReferenceCounted(false)
                acquire()
            }
            multicastLock?.isHeld == true
        } catch (e: Exception) {
            false
        }
    }

    private fun releaseMulticastLock() {
        multicastLock?.let { if (it.isHeld) it.release() }
        multicastLock = null
    }

    // --- Local network permission (Android 16/17 LNP) -----------------------

    /**
     * `ACCESS_LOCAL_NETWORK` is a string literal, not [Manifest.permission],
     * because the constant only exists in SDK 36+ headers and this module
     * still compiles against 35.
     *
     * Enforcement is keyed to the app's *target* SDK: below 37 the OS grants
     * local network access implicitly through INTERNET, and a
     * `requestPermissions` call for it would come back denied without ever
     * showing a dialog. So the status carries targetSdk and the Dart side only
     * prompts at 37+.
     */
    private fun localNetworkStatus(): Map<String, Any> {
        val granted = if (Build.VERSION.SDK_INT < SDK_LOCAL_NETWORK_DEVICE) {
            true
        } else {
            checkSelfPermission(PERMISSION_ACCESS_LOCAL_NETWORK) ==
                PackageManager.PERMISSION_GRANTED
        }
        return mapOf(
            "targetSdk" to applicationInfo.targetSdkVersion,
            "deviceSdk" to Build.VERSION.SDK_INT,
            "granted" to granted,
            "rationale" to shouldShowRequestPermissionRationale(
                PERMISSION_ACCESS_LOCAL_NETWORK
            ),
        )
    }

    private fun requestLocalNetwork(result: MethodChannel.Result) {
        if (localNetworkStatus()["granted"] == true) {
            result.success(true)
            return
        }
        if (pendingPermissionResult != null) {
            // A request is already in flight; fail it rather than stack UI.
            pendingPermissionResult?.success(false)
        }
        pendingPermissionResult = result
        // Activity.requestPermissions (API 23+, minSdk here is 29) — avoids
        // depending on androidx.core just for this call.
        requestPermissions(arrayOf(PERMISSION_ACCESS_LOCAL_NETWORK), REQUEST_LOCAL_NETWORK)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_LOCAL_NETWORK) return
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
    }

    override fun onDestroy() {
        releaseMulticastLock()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_MULTICAST_LOCK = "dev.qcopy.qcopy_app/multicast_lock"
        private const val CHANNEL_LOCAL_NETWORK = "dev.qcopy.qcopy_app/local_network"
        private const val CHANNEL_WIDGET_PINNER = "dev.qcopy.qcopy_app/widget_pinner"
        private const val LOCK_TAG = "qcopy_mdns"
        private const val PERMISSION_ACCESS_LOCAL_NETWORK =
            "android.permission.ACCESS_LOCAL_NETWORK"
        private const val SDK_LOCAL_NETWORK_DEVICE = 36
        private const val REQUEST_LOCAL_NETWORK = 1001
    }
}
