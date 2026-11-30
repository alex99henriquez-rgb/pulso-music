package com.ytmrs.apple_ytm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var volumeReceiver: BroadcastReceiver? = null
    private var pendingStorageResult: MethodChannel.Result? = null
    private var pendingNotifPermResult: MethodChannel.Result? = null
    private var notificationsChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeCrashRecorder.install(this)
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // Device (STREAM_MUSIC) volume control for the Now Playing volume slider.
        MethodChannel(messenger, VOLUME_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getVolume" -> result.success(currentVolume(audioManager))
                "setVolume" -> {
                    val value = (call.argument<Double>("value") ?: 0.0).coerceIn(0.0, 1.0)
                    val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    val index = Math.round(value * max).toInt().coerceIn(0, max)
                    try {
                        // flags = 0 -> no system volume panel, our slider is the UI.
                        audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, index, 0)
                    } catch (_: SecurityException) {
                        // Do Not Disturb may block volume changes; ignore.
                    }
                    result.success(currentVolume(audioManager))
                }
                else -> result.notImplemented()
            }
        }

        // Shared-storage access so downloaded music and the local DB backup live
        // outside the app sandbox and survive uninstalls / reinstalls.
        MethodChannel(messenger, STORAGE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasAccess" -> result.success(hasStorageAccess())
                "requestAccess" -> requestStorageAccess(result)
                else -> result.notImplemented()
            }
        }

        // In-app self-update (see AppUpdater).
        MethodChannel(messenger, UPDATER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "versionInfo" -> {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        info.longVersionCode
                    } else {
                        @Suppress("DEPRECATION") info.versionCode.toLong()
                    }
                    result.success(
                        mapOf(
                            "versionName" to info.versionName,
                            "versionCode" to code,
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "model" to "${Build.MANUFACTURER} ${Build.MODEL}"
                        )
                    )
                }
                "canInstall" -> result.success(AppUpdater.canInstall(this))
                "openInstallSettings" -> {
                    AppUpdater.openInstallPermissionSettings(this)
                    result.success(null)
                }
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("ARG", "path requerido", null)
                    } else {
                        Thread {
                            try {
                                AppUpdater.install(applicationContext, path)
                                runOnUiThread { result.success(true) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("INSTALL", e.message, null) }
                            }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Home-screen widget state (title, artist, playing, artwork path).
        MethodChannel(messenger, WIDGET_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "update") {
                ApoloWidgetProvider.save(
                    applicationContext,
                    call.argument<String>("title"),
                    call.argument<String>("artist"),
                    call.argument<Boolean>("playing") ?: false,
                    call.argument<String>("artPath")
                )
                result.success(null)
            } else {
                result.notImplemented()
            }
        }

        // Community-lyrics notifications (approved / rejected / withdrawn).
        notificationsChannel = MethodChannel(messenger, NOTIFICATIONS_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(CommunityNotifier.hasPermission(this@MainActivity))
                    "requestPermission" -> {
                        if (CommunityNotifier.requestPermission(this@MainActivity)) {
                            pendingNotifPermResult?.success(false)
                            pendingNotifPermResult = result
                        } else {
                            result.success(CommunityNotifier.hasPermission(this@MainActivity))
                        }
                    }
                    "show" -> result.success(
                        CommunityNotifier.show(
                            applicationContext,
                            call.argument<Int>("id") ?: 0,
                            call.argument<String>("title") ?: "Apolo",
                            call.argument<String>("body") ?: "",
                            call.argument<String>("videoId"),
                            call.argument<String>("songTitle"),
                            call.argument<String>("artist"),
                            call.argument<Int>("durationSeconds")
                        )
                    )
                    "takeLaunchPayload" -> result.success(CommunityNotifier.takePayload(intent))
                    else -> result.notImplemented()
                }
            }
        }

        // Pushes hardware-button / system volume changes back to Flutter.
        EventChannel(messenger, VOLUME_EVENTS_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    unregisterVolumeReceiver()
                    val receiver = object : BroadcastReceiver() {
                        override fun onReceive(context: Context?, intent: Intent?) {
                            val stream = intent?.getIntExtra(EXTRA_VOLUME_STREAM_TYPE, -1) ?: -1
                            if (stream == -1 || stream == AudioManager.STREAM_MUSIC) {
                                events.success(currentVolume(audioManager))
                            }
                        }
                    }
                    val filter = IntentFilter(VOLUME_CHANGED_ACTION)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
                    } else {
                        @Suppress("UnspecifiedRegisterReceiverFlag")
                        registerReceiver(receiver, filter)
                    }
                    volumeReceiver = receiver
                    events.success(currentVolume(audioManager))
                }

                override fun onCancel(arguments: Any?) {
                    unregisterVolumeReceiver()
                }
            }
        )
    }

    private fun hasStorageAccess(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        }

    private fun requestStorageAccess(result: MethodChannel.Result) {
        if (hasStorageAccess()) {
            result.success(true)
            return
        }
        pendingStorageResult?.success(false)
        pendingStorageResult = result
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val intent = try {
                Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION)
                    .setData(Uri.parse("package:$packageName"))
            } catch (_: Exception) {
                Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
            }
            try {
                startActivityForResult(intent, STORAGE_REQUEST_CODE)
            } catch (_: Exception) {
                startActivityForResult(
                    Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION),
                    STORAGE_REQUEST_CODE
                )
            }
        } else {
            requestPermissions(
                arrayOf(
                    android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
                    android.Manifest.permission.READ_EXTERNAL_STORAGE
                ),
                STORAGE_REQUEST_CODE
            )
        }
    }

    private fun completeStorageRequest() {
        pendingStorageResult?.success(hasStorageAccess())
        pendingStorageResult = null
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == STORAGE_REQUEST_CODE) completeStorageRequest()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == STORAGE_REQUEST_CODE) completeStorageRequest()
        if (requestCode == CommunityNotifier.PERMISSION_REQUEST_CODE) {
            pendingNotifPermResult?.success(CommunityNotifier.hasPermission(this))
            pendingNotifPermResult = null
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // Notification tapped while Apolo was already open.
        CommunityNotifier.takePayload(intent)?.let {
            notificationsChannel?.invokeMethod("onTap", it)
        }
    }

    override fun onPause() {
        if (AppUpdater.foregroundActivity === this) AppUpdater.foregroundActivity = null
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        AppUpdater.foregroundActivity = this
        AppUpdater.showPendingConfirmation(this)
        // Some OEM settings screens don't deliver onActivityResult reliably.
        if (pendingStorageResult != null && hasStorageAccess()) completeStorageRequest()
    }

    override fun onDestroy() {
        unregisterVolumeReceiver()
        super.onDestroy()
    }

    private fun unregisterVolumeReceiver() {
        volumeReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: IllegalArgumentException) {
            }
        }
        volumeReceiver = null
    }

    private fun currentVolume(audioManager: AudioManager): Double {
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0) return 0.0
        return audioManager.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max
    }

    companion object {
        private const val VOLUME_CHANNEL = "apolo/volume"
        private const val STORAGE_CHANNEL = "apolo/storage"
        private const val UPDATER_CHANNEL = "apolo/updater"
        private const val WIDGET_CHANNEL = "apolo/widget"
        private const val NOTIFICATIONS_CHANNEL = "apolo/notifications"
        private const val STORAGE_REQUEST_CODE = 4711
        private const val VOLUME_EVENTS_CHANNEL = "apolo/volume_events"
        private const val VOLUME_CHANGED_ACTION = "android.media.VOLUME_CHANGED_ACTION"
        private const val EXTRA_VOLUME_STREAM_TYPE = "android.media.EXTRA_VOLUME_STREAM_TYPE"
    }
}
