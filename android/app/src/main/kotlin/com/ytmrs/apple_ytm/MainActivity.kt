package com.ytmrs.apple_ytm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var volumeReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        private const val VOLUME_EVENTS_CHANNEL = "apolo/volume_events"
        private const val VOLUME_CHANGED_ACTION = "android.media.VOLUME_CHANGED_ACTION"
        private const val EXTRA_VOLUME_STREAM_TYPE = "android.media.EXTRA_VOLUME_STREAM_TYPE"
    }
}
