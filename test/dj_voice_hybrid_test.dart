import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:apple_ytm/dao/dj_sets.dart';
import 'package:apple_ytm/dao/dj_voice.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reproductor falso: registra qué sonó.
class FakeClipPlayer implements DjClipPlayer {
  final played = <String>[];
  bool failFiles = false;
  int stops = 0;
  Duration delay = Duration.zero;

  @override
  Future<bool> playAsset(String asset) async {
    played.add('asset:$asset');
    await Future<void>.delayed(delay);
    return true;
  }

  @override
  Future<bool> playFile(String path) async {
    played.add('file:$path');
    await Future<void>.delayed(delay);
    return !failFiles;
  }

  @override
  Future<void> stop() async => stops++;
}

Uint8List fakeMp3([int n = 4000]) =>
    Uint8List.fromList([0x49, 0x44, 0x33, ...List.filled(n, 7)]);

void main() {
  late Directory tmp;
  late DjVoiceCache cache;
  late FakeClipPlayer player;
  late int netCalls;
  late Future<Uint8List?> Function(String, String, Duration) net;

  HybridDjSpeaker speaker() => HybridDjSpeaker(
    cache: cache,
    fetch: (t, v, d) {
      netCalls++;
      return net(t, v, d);
    },
    player: player,
    networkTimeout: const Duration(milliseconds: 300),
    rng: Random(1),
  );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('djvoice');
    cache = DjVoiceCache(() async => Directory('${tmp.path}/dj_voice_cache'));
    player = FakeClipPlayer();
    netCalls = 0;
    net = (t, v, d) async => fakeMp3();
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  group('hash y caché', () {
    test('mismo hash que el Worker (sha256 de voz:texto normalizado)', () {
      // Verificado en vivo contra /api/dj/tts (header X-Tts-Hash).
      expect(
        DjVoiceCache.hashFor(
          'b2htR0pMe28pYwCY9gnP',
          '  Hola, soy Sofía. Seguimos con Bad Bunny y Karol G, ¡dale! ',
        ),
        'adf35f53e15117463a76f7740da76c7bc72bfe6f3aa6f21fa403b7702377a0ae',
      );
      expect(DjVoiceCache.normalize(' a \n  b '), 'a b');
      expect(kDjVoiceId, 'b2htR0pMe28pYwCY9gnP');
    });

    test(
      'hit de caché local: suena desde el disco y NO llama a la red',
      () async {
        const text = 'Arrancamos con Bad Bunny y Karol G.';
        final hash = DjVoiceCache.hashFor(kDjVoiceId, text);
        await cache.save(hash, fakeMp3());
        final s = speaker();
        expect(await s.speak(text), isTrue);
        expect(netCalls, 0);
        expect(s.lastLevel, DjVoiceLevel.localCache);
        expect(player.played.single, endsWith('dj_voice_cache/$hash.mp3'));
      },
    );

    test(
      'miss → descarga → guarda en disco → la segunda vez es hit sin red',
      () async {
        const text = 'Hacía tiempo que no sonaban: Juanes y Shakira.';
        final s = speaker();
        expect(await s.speak(text), isTrue);
        expect(netCalls, 1);
        expect(s.lastLevel, DjVoiceLevel.network);
        final hash = DjVoiceCache.hashFor(kDjVoiceId, text);
        expect(await cache.lookup(hash), isNotNull);
        net = (t, v, d) async => throw const SocketException('sin red');
        expect(await s.speak(text), isTrue);
        expect(netCalls, 1);
        expect(s.lastLevel, DjVoiceLevel.localCache);
      },
    );

    test('pide al Worker con la voz de Sofía y el texto normalizado', () async {
      String? gotText, gotVoice;
      net = (t, v, d) async {
        gotText = t;
        gotVoice = v;
        return fakeMp3();
      };
      await speaker().speak('  Hola   mundo ');
      expect(gotText, 'Hola mundo');
      expect(gotVoice, 'b2htR0pMe28pYwCY9gnP');
    });

    test(
      'frases de más de 220 caracteres no van a la red: clip empaquetado',
      () async {
        final s = speaker();
        await s.speak('a' * 221, cue: const DjVoiceCue.set(DjKind.energy));
        expect(netCalls, 0);
        expect(s.lastLevel, DjVoiceLevel.bundledClip);
        expect(player.played.single, contains('assets/dj_voice/set_energy_'));
      },
    );
  });

  group('fallback offline a clips de ElevenLabs', () {
    test(
      'sin red → clip empaquetado de la categoría (nunca voz robótica)',
      () async {
        net = (t, v, d) async => null;
        final s = speaker();
        expect(
          await s.speak(
            'Desempolvamos éxitos de Maná.',
            cue: const DjVoiceCue.set(DjKind.forgotten),
          ),
          isTrue,
        );
        expect(s.lastLevel, DjVoiceLevel.bundledClip);
        expect(
          player.played.single,
          startsWith('asset:assets/dj_voice/set_forgotten_'),
        );
      },
    );

    test(
      'Worker lento (timeout) → clip al instante, sin esperar de más',
      () async {
        net = (t, v, d) => Completer<Uint8List?>().future; // nunca responde
        final s = speaker();
        final sw = Stopwatch()..start();
        await s.speak('Algo lento', cue: const DjVoiceCue.transition());
        expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
        expect(s.lastLevel, DjVoiceLevel.bundledClip);
        expect(player.played.single, contains('switch_vibe_'));
      },
    );

    test('error de red → clip; archivo en caché dañado → clip', () async {
      net = (t, v, d) async => throw const SocketException('x');
      final s = speaker();
      await s.speak('Uno', cue: const DjVoiceCue.greeting(8));
      expect(player.played.last, contains('greeting_morning_'));
      final hash = DjVoiceCache.hashFor(kDjVoiceId, 'Dos');
      await cache.save(hash, fakeMp3());
      player.failFiles = true;
      expect(
        await s.speak('Dos', cue: const DjVoiceCue.set(DjKind.relax)),
        isTrue,
      );
      expect(player.played.last, contains('set_chill_'));
      expect(s.lastLevel, DjVoiceLevel.bundledClip);
    });

    test('prepare resuelve antes y speak no vuelve a pedir a la red', () async {
      final s = speaker();
      await s.prepare('Preparada', cue: const DjVoiceCue.transition());
      expect(netCalls, 1);
      await s.speak('Preparada');
      expect(netCalls, 1);
      expect(s.lastLevel, DjVoiceLevel.network);
    });

    test(
      'pre-caché del próximo set: queda en disco y luego suena sin red',
      () async {
        final s = speaker();
        expect(await s.prefetch('Próximo set con Peso Pluma.'), isTrue);
        expect(netCalls, 1);
        expect(player.played, isEmpty); // no suena al pre-cachear
        // Pedirla otra vez no gasta.
        expect(await s.prefetch('Próximo set con Peso Pluma.'), isTrue);
        expect(netCalls, 1);
        net = (t, v, d) async => null;
        await s.speak('Próximo set con Peso Pluma.');
        expect(s.lastLevel, DjVoiceLevel.localCache);
      },
    );

    test(
      'descargas simultáneas de la misma frase gastan una sola vez',
      () async {
        final gate = Completer<Uint8List?>();
        net = (t, v, d) => gate.future;
        final s = speaker();
        final a = s.prefetch('Misma frase');
        final b = s.prefetch('Misma frase');
        gate.complete(fakeMp3());
        expect(await a, isTrue);
        expect(await b, isTrue);
        expect(netCalls, 1);
      },
    );
  });

  group('clips empaquetados', () {
    test('selección por categoría, hora y transición', () {
      String p(DjVoiceCue c) => DjClipLibrary.prefixFor(c);
      expect(p(const DjVoiceCue.greeting(7)), 'greeting_morning');
      expect(p(const DjVoiceCue.greeting(15)), 'greeting_afternoon');
      expect(p(const DjVoiceCue.greeting(21)), 'greeting_night');
      expect(p(const DjVoiceCue.greeting(2)), 'greeting_night');
      expect(p(const DjVoiceCue.transition(to: DjKind.energy)), 'switch_vibe');
      expect(p(const DjVoiceCue.set(DjKind.favorites)), 'set_favorites');
      expect(p(const DjVoiceCue.set(DjKind.fresh)), 'set_discovery');
      expect(p(const DjVoiceCue.set(DjKind.forgotten)), 'set_forgotten');
      expect(p(const DjVoiceCue.set(DjKind.energy)), 'set_energy');
      expect(p(const DjVoiceCue.set(DjKind.relax)), 'set_chill');
      expect(p(const DjVoiceCue.set(DjKind.noRepeat)), 'set_no_repeat');
      expect(
        p(const DjVoiceCue.set(DjKind.style, styleId: 'rap')),
        'set_style_rap',
      );
      expect(
        p(const DjVoiceCue.set(DjKind.style, styleId: 'regional')),
        'set_style_regional',
      );
      expect(
        p(const DjVoiceCue.set(DjKind.style, styleId: 'urbano')),
        'set_style_urbano',
      );
      expect(
        p(const DjVoiceCue.set(DjKind.style, styleId: 'rock')),
        'set_style_generic',
      );
      expect(DjClipLibrary.prefixFor(null), 'switch_vibe');
    });

    test('no repite el mismo clip dos veces seguidas si hay opciones', () {
      final r = Random(3);
      var prev = '';
      for (var i = 0; i < 20; i++) {
        final c = DjClipLibrary.pick(const DjVoiceCue.transition(), rng: r);
        expect(c, isNot(prev));
        prev = c;
      }
    });

    test('los 30 clips existen, son MP3 válidos y están en pubspec', () {
      final all = DjClipLibrary.all;
      expect(all.length, 30);
      var total = 0;
      for (final a in all) {
        final f = File(a);
        expect(f.existsSync(), isTrue, reason: a);
        final b = f.readAsBytesSync();
        total += b.length;
        expect(b.length, greaterThan(3 * 1024), reason: a);
        final id3 = b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33;
        final sync = b[0] == 0xFF && (b[1] & 0xE0) == 0xE0;
        expect(id3 || sync, isTrue, reason: a);
      }
      expect(total, lessThan(1024 * 1024));
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains('- assets/dj_voice/'),
      );
    });
  });

  group('modos y volumen', () {
    late List<String> log;
    late DjVoiceMode mode;
    DjVoicePipeline pipeline(DjSpeaker s) => DjVoicePipeline(
      speaker: s,
      duck: () async => log.add('duck'),
      restore: () async => log.add('restore'),
      mode: () => mode,
    );

    setUp(() {
      log = [];
      mode = DjVoiceMode.voice;
    });

    test('«Con voz»: baja a 0.22, habla y restaura', () async {
      expect(DjVoicePipeline.duckLevel, 0.22);
      final s = speaker();
      expect(
        await pipeline(s).run('Hola', cue: const DjVoiceCue.greeting(9)),
        isTrue,
      );
      expect(log, ['duck', 'restore']);
      expect(player.played, hasLength(1));
    });

    test('«Solo texto» y «Silencioso»: ni voz, ni red, ni volumen', () async {
      for (final m in [DjVoiceMode.textOnly, DjVoiceMode.silent]) {
        mode = m;
        final s = speaker();
        expect(await pipeline(s).run('Hola'), isFalse);
      }
      expect(log, isEmpty);
      expect(player.played, isEmpty);
      expect(netCalls, 0);
    });

    test(
      'cambiar a «Silencioso» mientras se prepara: no habla ni baja volumen',
      () async {
        final gate = Completer<Uint8List?>();
        net = (t, v, d) => gate.future;
        final s = speaker();
        final f = pipeline(s)
            .run('Frase', netTimeout: const Duration(seconds: 2));
        mode = DjVoiceMode.silent;
        gate.complete(fakeMp3());
        expect(await f, isFalse);
        expect(log, isEmpty);
        expect(player.played, isEmpty);
      },
    );

    test(
      'si la voz falla o tarda de más, el volumen igual se restaura',
      () async {
        final s = speaker();
        player.delay = const Duration(seconds: 5);
        final ok = await pipeline(s)
            .run('Hola', cap: const Duration(milliseconds: 200));
        expect(ok, isFalse);
        expect(log, ['duck', 'restore']);
        expect(player.stops, greaterThan(0));
      },
    );

    test('sin canción sonando (ready=false) no baja el volumen', () async {
      final s = speaker();
      expect(await pipeline(s).run('Hola', ready: () async => false), isFalse);
      expect(log, isEmpty);
    });
  });
}
