import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// v1.0.7 · Modos de voz del DJ.
enum DjVoiceMode {
  voice('Con voz', speaks: true, showsText: true),
  textOnly('Solo texto', speaks: false, showsText: true),
  silent('Silencioso', speaks: false, showsText: false);

  final String label;

  /// Habla con TTS (con ducking).
  final bool speaks;

  /// Muestra la frase del DJ en pantalla.
  final bool showsText;
  const DjVoiceMode(
    this.label, {
    required this.speaks,
    required this.showsText,
  });

  static DjVoiceMode parse(Object? v) {
    for (final m in values) {
      if (m.name == v) return m;
    }
    return DjVoiceMode.voice;
  }
}

/// Preferencias persistidas del DJ (`pulso_dj.json`, ya incluido en el
/// respaldo): última vibra y modo de voz.
class DjPrefs {
  final String? lastVibe;
  final DjVoiceMode voiceMode;
  const DjPrefs({this.lastVibe, this.voiceMode = DjVoiceMode.voice});

  static DjPrefs decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const DjPrefs();
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return const DjPrefs();
      return DjPrefs(
        lastVibe: m['last_vibe'] as String?,
        voiceMode: DjVoiceMode.parse(m['voice_mode']),
      );
    } catch (_) {
      return const DjPrefs();
    }
  }

  /// Mezcla con lo que ya había en el archivo (sin perder claves ajenas).
  static String encode(
    String? existing, {
    String? lastVibe,
    DjVoiceMode? voiceMode,
  }) {
    Map<String, dynamic> base = {};
    try {
      final m = existing == null ? null : jsonDecode(existing);
      if (m is Map) base = Map<String, dynamic>.from(m);
    } catch (_) {}
    if (lastVibe != null) base['last_vibe'] = lastVibe;
    if (voiceMode != null) base['voice_mode'] = voiceMode.name;
    return jsonEncode(base);
  }

  static Future<File> file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/pulso_dj.json');
  }

  static Future<DjPrefs> load() async {
    try {
      final f = await file();
      if (!await f.exists()) return const DjPrefs();
      return decode(await f.readAsString());
    } catch (_) {
      return const DjPrefs();
    }
  }

  static Future<void> save({String? lastVibe, DjVoiceMode? voiceMode}) async {
    try {
      final f = await file();
      final existing = await f.exists() ? await f.readAsString() : null;
      await f.writeAsString(
        encode(existing, lastVibe: lastVibe, voiceMode: voiceMode),
      );
    } catch (_) {}
  }
}

/// Voz del DJ (TTS del teléfono). Devuelve true si llegó a hablar.
abstract class DjSpeaker {
  Future<bool> speak(String text);
  Future<void> stop();
}

class PlatformDjSpeaker implements DjSpeaker {
  static const _channel = MethodChannel('pulso/tts');

  @override
  Future<bool> speak(String text) async {
    try {
      final ok = await _channel.invokeMethod<bool>('speak', {
        'text': text,
        'lang': 'es',
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
  }
}

/// Audio ducking: baja suave el volumen del reproductor, habla y lo
/// restaura. Pase lo que pase (TTS que falla, se interrumpe o tarda de más)
/// el volumen SIEMPRE se restaura: el reproductor nunca se queda mudo.
class DjDucker {
  final Future<void> Function() duck;
  final Future<void> Function() restore;
  final Future<bool> Function(String text) speak;
  final Future<void> Function() stopSpeaking;

  const DjDucker({
    required this.duck,
    required this.restore,
    required this.speak,
    required this.stopSpeaking,
  });

  /// Tiempo máximo razonable de una frase hablada.
  static Duration maxSpeech(String text) {
    final secs = 3 + text.length ~/ 11;
    return Duration(seconds: secs.clamp(3, 18));
  }

  /// Espera [f] como máximo [limit]; si falla o se pasa devuelve [fallback].
  static Future<T> _guarded<T>(
    Future<T> Function() f,
    Duration limit,
    T fallback, {
    Future<void> Function()? onTimeout,
  }) {
    final c = Completer<T>();
    Timer? timer;
    timer = Timer(limit, () async {
      if (c.isCompleted) return;
      try {
        await onTimeout?.call();
      } catch (_) {}
      if (!c.isCompleted) c.complete(fallback);
    });
    Future<T>.sync(f).then(
      (v) {
        if (!c.isCompleted) c.complete(v);
      },
      onError: (Object _, StackTrace _) {
        if (!c.isCompleted) c.complete(fallback);
      },
    );
    return c.future.whenComplete(() => timer?.cancel());
  }

  /// Habla [text] con ducking. Devuelve true si el TTS habló.
  Future<bool> run(String text, {Duration? cap}) async {
    var spoke = false;
    try {
      await _guarded<void>(duck, const Duration(seconds: 2), null);
      spoke = await _guarded<bool>(
        () => speak(text),
        cap ?? maxSpeech(text),
        false,
        onTimeout: stopSpeaking,
      );
      if (!spoke) {
        // Falló o se cortó: por si quedó algo hablando.
        try {
          await stopSpeaking();
        } catch (_) {}
      }
    } finally {
      try {
        await restore();
      } catch (_) {}
    }
    return spoke;
  }
}
