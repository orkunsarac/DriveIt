package com.example.driveit_project

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log

class MainActivity : FlutterFragmentActivity() {
    private fun closedBetaOwnerAllowed(metadata: android.os.Bundle?): Boolean {
        if (metadata == null) return false
        if (metadata.getString("driveit.release_profile") != "PLAY_CLOSED_BETA" ||
            metadata.get("driveit.local_owner_runtime") != true) return false
        val isolated = metadata.get("driveit.isolated_owner_runtime")
        return (packageName == "com.osaracx.driveit" && isolated == false) ||
            (packageName == "com.example.driveit_project.isolated_test" && isolated == true)
    }
    private var posterBridge: PosterBridge? = null
    private var localImportStorageBridge: LocalImportStorageBridge? = null
    private var archiveSecurityChannel: MethodChannel? = null
    private var connectivityEvents: ConnectivityEvents? = null
    private var archiveActivityResumed = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        connectivityEvents?.close()
        connectivityEvents = ConnectivityEvents(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "driveit/group_invite")
            .setMethodCallHandler { call, result ->
                val link = call.argument<String>("link")
                val uri = link?.let { Uri.parse(it) }
                if (call.method != "share") {
                    result.notImplemented()
                } else if (uri?.scheme != "driveit" || uri.host != "group" ||
                    uri.path != "/join" || uri.getQueryParameter("v") != "1" ||
                    uri.getQueryParameter("code")?.matches(Regex("[0-9a-f-]{36}")) != true) {
                    result.error("invalid_invite", "Invalid group invitation", null)
                } else {
                    try {
                        startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, "DriveIt Grup Sürüşü daveti: $link")
                        }, "Grup davetini paylaş"))
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("share_unavailable", "Share sheet unavailable", null)
                    }
                }
            }
        posterBridge = PosterBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        localImportStorageBridge = LocalImportStorageBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        archiveSecurityChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "driveit/device_archive_security").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "isIsolatedControlledRuntime") {
                    val expectedPackage = "com.example.driveit_project.isolated_test"
                    val markerKey = "driveit.isolated_owner_runtime"
                    val isolatedPackage = packageName == expectedPackage
                    // Context.applicationInfo is not guaranteed to include
                    // manifest metadata. Request GET_META_DATA explicitly;
                    // otherwise a valid application-level marker can appear
                    // absent and the release-only test runtime fails closed.
                    @Suppress("DEPRECATION")
                    val flaggedApplicationInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        packageManager.getApplicationInfo(
                            packageName,
                            PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
                        )
                    } else {
                        packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
                    }
                    val markerValue = flaggedApplicationInfo.metaData?.get(markerKey)
                    // The merged APK manifest declares an Android boolean.
                    // Do not accept string or truthy representations.
                    val markerEnabled = markerValue == true
                    if (isolatedPackage) {
                        val valueLabel = when (markerValue) {
                            true -> "true"
                            false -> "false"
                            null -> "<missing>"
                            else -> "<unexpected>"
                        }
                        val reason = when {
                            markerValue == null -> "metadata_missing"
                            markerValue !is Boolean -> "metadata_wrong_type"
                            !markerEnabled -> "marker_false"
                            else -> "accepted"
                        }
                        Log.i(
                            "DriveItIsolatedGuard",
                            "applicationId=$packageName component=${componentName.className} " +
                                "metadataSource=PackageManager.GET_META_DATA expectedKey=$markerKey " +
                                "markerValue=$valueLabel markerType=${markerValue?.javaClass?.name ?: "<missing>"} " +
                                "reason=$reason",
                        )
                    }
                    result.success(markerEnabled && isolatedPackage)
                } else if (call.method == "isIsolatedDevProfileAllowed") {
                    @Suppress("DEPRECATION")
                    val flaggedApplicationInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        packageManager.getApplicationInfo(
                            packageName,
                            PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
                        )
                    } else {
                        packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
                    }
                    val metadata = flaggedApplicationInfo.metaData
                    val debuggable = flaggedApplicationInfo.flags and
                        android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0
                    result.success(
                        packageName == "com.example.driveit_project.isolated_test" &&
                            metadata != null &&
                            metadata.get("driveit.isolated_owner_runtime") == true &&
                            metadata.get("driveit.isolated_dev_profile") == true &&
                            metadata.get("driveit.local_owner_runtime") == false &&
                            debuggable,
                    )
                } else if (call.method == "isLocalProductionOwnerRuntime") {
                    val expectedPackage = "com.example.driveit_project"
                    val packageMatches = packageName == expectedPackage
                    @Suppress("DEPRECATION")
                    val flaggedApplicationInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        packageManager.getApplicationInfo(
                            packageName,
                            PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
                        )
                    } else {
                        packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
                    }
                    val metadata = flaggedApplicationInfo.metaData
                    val localMarker = metadata?.get("driveit.local_owner_runtime")
                    val isolatedMarker = metadata?.get("driveit.isolated_owner_runtime")
                    // Both markers are Android booleans. The normal package
                    // must carry the explicit local opt-in and must not be an
                    // isolated test composition.
                    result.success(
                        (packageMatches && localMarker == true && isolatedMarker == false) || closedBetaOwnerAllowed(metadata),
                    )
                } else if (call.method == "getArchiveHostState" &&
                    packageName == "com.example.driveit_project.isolated_test") {
                    result.success(mapOf(
                        "applicationId" to packageName,
                        "activity" to componentName.className,
                        "activityResumed" to archiveActivityResumed,
                        "windowFocus" to window?.decorView?.hasWindowFocus(),
                        "taskRoot" to isTaskRoot,
                    ))
                } else if (call.method == "isDeviceArchiveRuntimeAllowed") {
                    @Suppress("DEPRECATION")
                    val flaggedApplicationInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        packageManager.getApplicationInfo(
                            packageName,
                            PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
                        )
                    } else {
                        packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
                    }
                    val metadata = flaggedApplicationInfo.metaData
                    val isolatedMarker = metadata?.get("driveit.isolated_owner_runtime")
                    val localMarker = metadata?.get("driveit.local_owner_runtime")
                    val allowedProduction = packageName == "com.example.driveit_project" &&
                        localMarker == true && isolatedMarker == false
                    val allowedIsolatedAcceptance = packageName == "com.example.driveit_project.isolated_test" &&
                        isolatedMarker == true && localMarker == false
                    result.success(allowedProduction || allowedIsolatedAcceptance || closedBetaOwnerAllowed(metadata))
                } else if (call.method != "hasSecureDeviceLock") {
                    result.notImplemented()
                } else {
                    val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                    result.success(keyguard?.isDeviceSecure == true)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        archiveActivityResumed = true
    }

    override fun onPause() {
        archiveActivityResumed = false
        super.onPause()
    }

    @Deprecated("Delegates document picker results for poster export")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        posterBridge?.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        connectivityEvents?.close()
        connectivityEvents = null
        posterBridge?.close()
        localImportStorageBridge?.close()
        archiveSecurityChannel?.setMethodCallHandler(null)
        archiveSecurityChannel = null
        super.onDestroy()
    }
}
