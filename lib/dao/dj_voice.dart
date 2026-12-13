import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'dj_modes.dart';
import 'dj_sets.dart';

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

  /// v1.0.13 · Variedad del DJ (Equilibrado por defecto).
  final DjVariety variety;
  const DjPrefs({
    this.lastVibe,
    this.voiceMode = DjVoiceMode.voice,
    this.variety = DjVariety.balanced,
  });

  static DjPrefs decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const DjPrefs();
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return const DjPrefs();
      return DjPrefs(
        lastVibe: m['last_vibe'] as String?,
        voiceMode: DjVoiceMode.parse(m['voice_mode']),
        variety: DjVariety.parse(m['variety'] as String?),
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
    DjVariety? variety,
  }) {
    Map<String, dynamic> base = {};
    try {
      final m = existing == null ? null : jsonDecode(existing);
      if (m is Map) base = Map<String, dynamic>.from(m);
    } catch (_) {}
    if (lastVibe != null) base['last_vibe'] = lastVibe;
    if (voiceMode != null) base['voice_mode'] = voiceMode.name;
    if (variety != null) base['variety'] = variety.name;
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

  static Future<void> save({
    String? lastVibe,
    DjVoiceMode? voiceMode,
    DjVariety? variety,
  }) async {
    try {
      final f = await file();
      final existing = await f.exists() ? await f.readAsString() : null;
      await f.writeAsString(
        encode(
          existing,
          lastVibe: lastVibe,
          voiceMode: voiceMode,
          variety: variety,
        ),
      );
    } catch (_) {}
  }
}

/// Voz del DJ. Devuelve true si llegó a hablar.
abstract class DjSpeaker {
  Future<bool> speak(String text, {DjVoiceCue? cue});
  Future<void> stop();

  /// v1.0.10: resuelve la voz (caché / red / clip) ANTES de bajar el
  /// volumen, para que la espera de red no corte la frase.
  Future<void> prepare(
    String text, {
    DjVoiceCue? cue,
    Duration? netTimeout,
  }) async {}

  /// v1.0.10: deja lista en caché la frase del próximo set (sin sonar).
  Future<bool> prefetch(String text) async => false;
}

/// TTS del teléfono (v1.0.7). Ya no es la voz principal del DJ: queda
/// disponible pero el DJ usa [HybridDjSpeaker].
class PlatformDjSpeaker extends DjSpeaker {
  static const _channel = MethodChannel('pulso/tts');

  @override
  Future<bool> speak(String text, {DjVoiceCue? cue}) async {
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

// ===================================================================
// v1.0.10 · Voz humana del DJ (ElevenLabs, híbrida en 3 niveles)
// ===================================================================
//
// 1. Caché local permanente: `<appSupport>/dj_voice_cache/<sha256>.mp3`.
// 2. Generación al momento en el Worker `pulso-music-sync` (que a su vez la
//    guarda en D1 para no volver a gastar créditos) y guardado local.
// 3. Clip empaquetado de ElevenLabs (`assets/dj_voice/*.mp3`) de la misma
//    categoría si no hay internet o el Worker tarda: nunca suena la voz
//    robótica del teléfono.

/// Voz del DJ: Sofía – Confianza & Calidez (ElevenLabs).
const String kDjVoiceId = 'b2htR0pMe28pYwCY9gnP';

/// Endpoint con caché permanente (D1) del Worker propio de Pulso.
const String kDjTtsUrl =
    'https://pulso-music-sync.fmmseguimiento.workers.dev/api/dj/tts';

/// Máximo de caracteres que acepta el Worker.
const int kDjTtsMaxChars = 220;

/// Qué está diciendo el DJ (para elegir el clip empaquetado de respaldo).
enum DjCueKind { greeting, transition, set }

class DjVoiceCue {
  final DjCueKind kind;

  /// Tipo de set (para `set`).
  final DjKind? setKind;
  final String? styleId;
  final int hour;
  const DjVoiceCue(this.kind, {this.setKind, this.styleId, this.hour = 12});

  const DjVoiceCue.greeting(int hour) : this(DjCueKind.greeting, hour: hour);
  const DjVoiceCue.transition({DjKind? to, String? styleId})
    : this(DjCueKind.transition, setKind: to, styleId: styleId);
  const DjVoiceCue.set(DjKind kind, {String? styleId, int hour = 12})
    : this(DjCueKind.set, setKind: kind, styleId: styleId, hour: hour);
}

/// Clips empaquetados (voz de Sofía, ElevenLabs) por categoría.
class DjClipLibrary {
  DjClipLibrary._();

  static const String dir = 'assets/dj_voice';

  /// Prefijo → cuántas variantes hay (`<prefijo>_1.mp3` … `_n.mp3`).
  static const Map<String, int> clips = {
    'greeting_morning': 2,
    'greeting_afternoon': 2,
    'greeting_night': 2,
    'switch_vibe': 4,
    'set_favorites': 3,
    'set_discovery': 3,
    'set_forgotten': 3,
    'set_energy': 2,
    'set_chill': 2,
    'set_style_rap': 2,
    'set_style_regional': 2,
    'set_style_urbano': 1,
    'set_style_generic': 1,
    'set_no_repeat': 1,
  };

  static List<String> get all => [
    for (final e in clips.entries)
      for (var i = 1; i <= e.value; i++) '$dir/${e.key}_$i.mp3',
  ];

  static String greetingPrefix(int hour) {
    if (hour >= 5 && hour < 12) return 'greeting_morning';
    if (hour >= 12 && hour < 19) return 'greeting_afternoon';
    return 'greeting_night';
  }

  static String setPrefix(DjKind kind, {String? styleId}) => switch (kind) {
    DjKind.favorites => 'set_favorites',
    DjKind.fresh => 'set_discovery',
    DjKind.forgotten => 'set_forgotten',
    DjKind.energy => 'set_energy',
    DjKind.relax => 'set_chill',
    DjKind.noRepeat => 'set_no_repeat',
    DjKind.style =>
      clips.containsKey('set_style_$styleId')
          ? 'set_style_$styleId'
          : 'set_style_generic',
  };

  static String prefixFor(DjVoiceCue? cue) {
    if (cue == null) return 'switch_vibe';
    return switch (cue.kind) {
      DjCueKind.greeting => greetingPrefix(cue.hour),
      DjCueKind.transition => 'switch_vibe',
      DjCueKind.set =>
        cue.setKind == null
            ? 'set_style_generic'
            : setPrefix(cue.setKind!, styleId: cue.styleId),
    };
  }

  static String? _last;

  /// Clip de respaldo para [cue] (sin repetir el anterior si hay opciones).
  static String pick(DjVoiceCue? cue, {math.Random? rng}) {
    final prefix = prefixFor(cue);
    final n = clips[prefix] ?? 1;
    final r = rng ?? math.Random();
    var path = '$dir/${prefix}_${r.nextInt(n) + 1}.mp3';
    if (n > 1 && path == _last) {
      path =
          '$dir/${prefix}_${(int.parse(path.split('_').last.split('.').first) % n) + 1}.mp3';
    }
    _last = path;
    return path;
  }
}

/// Caché local permanente de frases ya generadas.
class DjVoiceCache {
  final Future<Directory> Function() _dir;
  DjVoiceCache(this._dir);

  /// `<appSupport>/dj_voice_cache`.
  factory DjVoiceCache.standard() => DjVoiceCache(() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/dj_voice_cache');
  });

  /// Igual que el Worker: espacios colapsados y sin bordes.
  static String normalize(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// `sha256(voiceId + ":" + textoNormalizado)` (mismo hash que el Worker).
  static String hashFor(String voiceId, String text) =>
      sha256.convert(utf8.encode('$voiceId:${normalize(text)}')).toString();

  Future<File> fileFor(String hash) async {
    final d = await _dir();
    return File('${d.path}/$hash.mp3');
  }

  Future<File?> lookup(String hash) async {
    try {
      final f = await fileFor(hash);
      if (await f.exists() && await f.length() > 1000) return f;
    } catch (_) {}
    return null;
  }

  /// Guarda de forma atómica (temporal + rename): nunca queda un mp3 a medias.
  Future<File?> save(String hash, List<int> bytes) async {
    try {
      final f = await fileFor(hash);
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.part');
      await tmp.writeAsBytes(bytes, flush: true);
      return await tmp.rename(f.path);
    } catch (_) {
      return null;
    }
  }
}

/// Pide la frase al Worker. Devuelve null si falla, tarda o no hay red.
typedef DjTtsFetch = Future<Uint8List?> Function(
  String text,
  String voiceId,
  Duration timeout,
);

class DjTtsClient {
  DjTtsClient._();

  static Future<Uint8List?> fetch(
    String text,
    String voiceId,
    Duration timeout, {
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    try {
      final r = await c
          .post(
            Uri.parse(kDjTtsUrl),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'text': text, 'voiceId': voiceId}),
          )
          .timeout(timeout);
      final type = r.headers['content-type'] ?? '';
      if (r.statusCode == 200 &&
          type.startsWith('audio/') &&
          r.bodyBytes.length > 1000) {
        return r.bodyBytes;
      }
    } catch (_) {
    } finally {
      if (client == null) c.close();
    }
    return null;
  }
}

/// Reproduce un archivo o clip y espera a que termine (true si sonó).
abstract class DjClipPlayer {
  Future<bool> playFile(String path);
  Future<bool> playAsset(String asset);
  Future<void> stop();
}

/// v1.0.11 · Configuración de audio de la voz del DJ. La voz NUNCA pide el
/// foco de audio de Android (si lo pidiera, Android pausaría la música del
/// reproductor principal, también en Android Auto) ni reacciona a
/// interrupciones: solo suena encima mientras la música baja (ducking).
class DjVoiceAudio {
  DjVoiceAudio._();
  static const bool handleInterruptions = false;
  static const bool handleAudioSessionActivation = false;
}

/// `AudioPlayer` dedicado a la voz del DJ: no toma el foco de audio ni pausa
/// la música (el ducking lo hace el reproductor principal).
class JustAudioClipPlayer implements DjClipPlayer {
  AudioPlayer? _p;
  int _id = 0;

  AudioPlayer get _player => _p ??= AudioPlayer(
    handleInterruptions: DjVoiceAudio.handleInterruptions,
    handleAudioSessionActivation: DjVoiceAudio.handleAudioSessionActivation,
  );

  Future<bool> _play(Future<Duration?> Function(AudioPlayer p) load) async {
    final id = ++_id;
    try {
      final p = _player;
      await p.stop();
      await load(p);
      if (id != _id) return false;
      await p.setVolume(1);
      final done = p.processingStateStream.firstWhere(
        (s) => s == ProcessingState.completed || s == ProcessingState.idle,
      );
      unawaited(p.play());
      await done;
      return id == _id;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> playFile(String path) => _play((p) => p.setFilePath(path));

  @override
  Future<bool> playAsset(String asset) => _play((p) => p.setAsset(asset));

  @override
  Future<void> stop() async {
    _id++;
    try {
      await _p?.stop();
    } catch (_) {}
  }
}

/// De dónde salió la voz de una frase.
enum DjVoiceLevel { localCache, network, bundledClip }

class DjVoiceSource {
  final DjVoiceLevel level;
  final String path;
  const DjVoiceSource(this.level, this.path);
  bool get isAsset => level == DjVoiceLevel.bundledClip;
}

/// Motor híbrido: caché local → Worker (y se guarda) → clip empaquetado.
class HybridDjSpeaker extends DjSpeaker {
  final DjVoiceCache cache;
  final DjTtsFetch fetch;
  final DjClipPlayer player;
  final String voiceId;
  final Duration networkTimeout;
  final math.Random _rng;

  HybridDjSpeaker({
    required this.cache,
    required this.fetch,
    required this.player,
    this.voiceId = kDjVoiceId,
    this.networkTimeout = const Duration(seconds: 4),
    math.Random? rng,
  }) : _rng = rng ?? math.Random();

  factory HybridDjSpeaker.standard() => HybridDjSpeaker(
    cache: DjVoiceCache.standard(),
    fetch: DjTtsClient.fetch,
    player: JustAudioClipPlayer(),
  );

  /// Última fuente usada (diagnóstico y pruebas).
  DjVoiceLevel? lastLevel;

  String? _preparedText;
  DjVoiceSource? _prepared;
  final Map<String, Future<File?>> _inFlight = {};

  /// Descarga y guarda (una sola vez por frase, aunque se pida en paralelo).
  Future<File?> _download(String text, String hash, Duration timeout) {
    return _inFlight[hash] ??= () async {
      try {
        final bytes = await fetch(text, voiceId, timeout);
        if (bytes == null) return null;
        return await cache.save(hash, bytes);
      } catch (_) {
        return null;
      } finally {
        unawaited(Future<void>.microtask(() => _inFlight.remove(hash)));
      }
    }();
  }

  /// Resuelve la fuente de [text] sin reproducir.
  Future<DjVoiceSource> resolve(
    String text, {
    DjVoiceCue? cue,
    Duration? netTimeout,
  }) async {
    final clean = DjVoiceCache.normalize(text);
    if (clean.isNotEmpty) {
      final hash = DjVoiceCache.hashFor(voiceId, clean);
      final hit = await cache.lookup(hash);
      if (hit != null) return DjVoiceSource(DjVoiceLevel.localCache, hit.path);
      if (clean.length <= kDjTtsMaxChars) {
        final t = netTimeout ?? networkTimeout;
        File? f;
        try {
          f = await _download(clean, hash, t).timeout(
            t + const Duration(milliseconds: 300),
            onTimeout: () => null,
          );
        } catch (_) {
          f = null;
        }
        if (f != null) return DjVoiceSource(DjVoiceLevel.network, f.path);
      }
    }
    return DjVoiceSource(
      DjVoiceLevel.bundledClip,
      DjClipLibrary.pick(cue, rng: _rng),
    );
  }

  @override
  Future<void> prepare(
    String text, {
    DjVoiceCue? cue,
    Duration? netTimeout,
  }) async {
    final src = await resolve(text, cue: cue, netTimeout: netTimeout);
    _preparedText = text;
    _prepared = src;
  }

  /// Pre-caché silenciosa (siguiente set): solo red → disco, sin sonar.
  @override
  Future<bool> prefetch(String text) async {
    final clean = DjVoiceCache.normalize(text);
    if (clean.isEmpty || clean.length > kDjTtsMaxChars) return false;
    final hash = DjVoiceCache.hashFor(voiceId, clean);
    if (await cache.lookup(hash) != null) return true;
    return await _download(clean, hash, const Duration(seconds: 8)) != null;
  }

  @override
  Future<bool> speak(String text, {DjVoiceCue? cue}) async {
    final src =
        (_preparedText == text ? _prepared : null) ??
        await resolve(text, cue: cue);
    _preparedText = null;
    _prepared = null;
    lastLevel = src.level;
    var ok = src.isAsset
        ? await player.playAsset(src.path)
        : await player.playFile(src.path);
    if (!ok && !src.isAsset) {
      // Archivo dañado: clip empaquetado.
      lastLevel = DjVoiceLevel.bundledClip;
      ok = await player.playAsset(DjClipLibrary.pick(cue, rng: _rng));
    }
    return ok;
  }

  @override
  Future<void> stop() => player.stop();
}

/// Junta modo de voz + preparación + ducking. En «Solo texto» y
/// «Silencioso» no toca ni la voz ni el volumen; en «Con voz» el volumen
/// SIEMPRE se restaura (vía [DjDucker]).
class DjVoicePipeline {
  final DjSpeaker speaker;
  final Future<void> Function() duck;
  final Future<void> Function() restore;
  final DjVoiceMode Function() mode;

  const DjVoicePipeline({
    required this.speaker,
    required this.duck,
    required this.restore,
    required this.mode,
  });

  /// Nivel al que baja la música mientras habla el DJ.
  static const double duckLevel = 0.22;

  Future<bool> run(
    String text, {
    DjVoiceCue? cue,
    Duration? cap,
    Duration? netTimeout,
    Future<bool> Function()? ready,
    void Function()? onStart,
  }) async {
    if (!mode().speaks) return false;
    try {
      await speaker
          .prepare(text, cue: cue, netTimeout: netTimeout)
          .timeout(
            (netTimeout ?? const Duration(seconds: 4)) +
                const Duration(seconds: 1),
          );
    } catch (_) {}
    if (!mode().speaks) return false;
    if (ready != null && !await ready()) return false;
    onStart?.call();
    final ducker = DjDucker(
      duck: duck,
      restore: restore,
      speak: (t) => speaker.speak(t, cue: cue),
      stopSpeaking: speaker.stop,
    );
    return ducker.run(
      text,
      cap: cap ?? DjDucker.maxSpeech(text) + const Duration(seconds: 3),
    );
  }
}
