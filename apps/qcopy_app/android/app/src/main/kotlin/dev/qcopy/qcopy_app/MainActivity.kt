package dev.qcopy.qcopy_app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.os.Build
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
        private const val LOCK_TAG = "qcopy_mdns"
        private const val PERMISSION_ACCESS_LOCAL_NETWORK =
            "android.permission.ACCESS_LOCAL_NETWORK"
        private const val SDK_LOCAL_NETWORK_DEVICE = 36
        private const val REQUEST_LOCAL_NETWORK = 1001
    }
}
