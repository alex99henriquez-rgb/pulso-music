package com.nexodigital.pulsomusic

import android.app.Application
import android.content.Context
import com.nexodigital.pulsoheadless.PulsoHeadlessPlugin
import io.flutter.plugin.common.BinaryMessenger

/**
 * v1.0.11 · Instala el gancho que registra los canales nativos en cualquier
 * motor Flutter (también el de Android Auto en segundo plano).
 */
class PulsoApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        PulsoHeadlessPlugin.hook = object : PulsoHeadlessPlugin.EngineHook {
            override fun onAttach(context: Context, messenger: BinaryMessenger) {
                HeadlessChannels.register(context, messenger)
            }

            override fun onDetach(messenger: BinaryMessenger) {
                HeadlessChannels.release()
            }
        }
    }
}
