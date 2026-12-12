package com.nexodigital.pulsomusic

import android.content.Context
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * v1.0.7 · Voz del DJ (TextToSpeech del teléfono) para el canal «pulso/tts».
 *
 * speak(text, lang) responde true cuando termina de hablar y false si no hay
 * voz en español, falla o la interrumpen (Flutter entonces muestra solo el
 * texto y restaura el volumen). Nunca bloquea el hilo principal.
 */
class DjSpeech(private val context: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ready = false
    private var initializing = false
    private val waiting = ArrayList<Runnable>()
    private val pending = HashMap<String, MethodChannel.Result>()
    private var seq = 0

    init {
        MethodChannel(messenger, "pulso/tts").setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> speak(call.argument<String>("text") ?: "", call.argument<String>("lang") ?: "es", result)
                "stop" -> {
                    stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun withEngine(onEngine: (TextToSpeech?) -> Unit) {
        val current = tts
        if (ready && current != null) {
            onEngine(current)
            return
        }
        waiting.add(Runnable { onEngine(if (ready) tts else null) })
        if (initializing) return
        initializing = true
        try {
            tts = TextToSpeech(context.applicationContext) { status ->
                main.post {
                    ready = status == TextToSpeech.SUCCESS
                    initializing = false
                    if (ready) {
                        tts?.setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                .build(),
                        )
                        tts?.setOnUtteranceProgressListener(listener)
                    }
                    val todo = ArrayList(waiting)
                    waiting.clear()
                    todo.forEach { it.run() }
                }
            }
        } catch (_: Throwable) {
            initializing = false
            val todo = ArrayList(waiting)
            waiting.clear()
            todo.forEach { it.run() }
        }
    }

    private fun spanish(engine: TextToSpeech, lang: String): Locale? {
        val options = listOf(
            Locale("es", "MX"), Locale("es", "US"), Locale("es", "SV"),
            Locale("es", "ES"), Locale(lang),
        )
        for (l in options) {
            try {
                if (engine.isLanguageAvailable(l) >= TextToSpeech.LANG_AVAILABLE) return l
            } catch (_: Throwable) {
            }
        }
        return null
    }

    private fun speak(text: String, lang: String, result: MethodChannel.Result) {
        if (text.isBlank()) {
            result.success(false)
            return
        }
        withEngine { engine ->
            if (engine == null) {
                result.success(false)
                return@withEngine
            }
            val locale = spanish(engine, lang)
            if (locale == null) {
                result.success(false)
                return@withEngine
            }
            try {
                engine.language = locale
                engine.setSpeechRate(0.98f)
                // Una frase nueva corta la anterior: la vieja responde false.
                finishAll(false)
                val id = "dj-${++seq}"
                pending[id] = result
                val code = engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, id)
                if (code != TextToSpeech.SUCCESS) pending.remove(id)?.success(false)
            } catch (_: Throwable) {
                result.success(false)
            }
        }
    }

    private fun stop() {
        try {
            tts?.stop()
        } catch (_: Throwable) {
        }
        finishAll(false)
    }

    private fun finishAll(value: Boolean) {
        val all = ArrayList(pending.values)
        pending.clear()
        all.forEach {
            try {
                it.success(value)
            } catch (_: Throwable) {
            }
        }
    }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {}

        override fun onDone(utteranceId: String?) {
            main.post { utteranceId?.let { pending.remove(it)?.success(true) } }
        }

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String?) {
            main.post { utteranceId?.let { pending.remove(it)?.success(false) } }
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            main.post { utteranceId?.let { pending.remove(it)?.success(false) } }
        }

        override fun onStop(utteranceId: String?, interrupted: Boolean) {
            main.post { utteranceId?.let { pending.remove(it)?.success(false) } }
        }
    }

    fun shutdown() {
        stop()
        try {
            tts?.shutdown()
        } catch (_: Throwable) {
        }
        tts = null
        ready = false
    }
}
