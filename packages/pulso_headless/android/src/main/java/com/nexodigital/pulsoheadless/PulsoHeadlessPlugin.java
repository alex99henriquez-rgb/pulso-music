package com.nexodigital.pulsoheadless;

import android.content.Context;

import androidx.annotation.NonNull;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.BinaryMessenger;

/**
 * v1.0.11 · Pulso Music: Flutter registra este plugin en TODO motor nuevo,
 * incluido el que crea audio_service cuando Android Auto arranca la app en
 * segundo plano (sin MainActivity). La app instala {@link #hook} en su
 * Application y así sus canales nativos (almacenamiento, red, voz del DJ,
 * widget) existen también sin abrir la app en el teléfono.
 */
public class PulsoHeadlessPlugin implements FlutterPlugin {
    public interface EngineHook {
        void onAttach(@NonNull Context context, @NonNull BinaryMessenger messenger);

        void onDetach(@NonNull BinaryMessenger messenger);
    }

    public static volatile EngineHook hook;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        EngineHook h = hook;
        if (h != null) h.onAttach(binding.getApplicationContext(), binding.getBinaryMessenger());
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        EngineHook h = hook;
        if (h != null) h.onDetach(binding.getBinaryMessenger());
    }
}
