import 'dart:math';

import 'package:apple_ytm/controller/volume_guard.dart';
import 'package:apple_ytm/dao/dj_scripts.dart';
import 'package:apple_ytm/dao/dj_sets.dart';
import 'package:apple_ytm/dao/dj_voice.dart';
import 'package:apple_ytm/dao/music_styles.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

int _n = 0;
TrackDto tr(String title, String artist, {String? id}) => TrackDto(
  id: id ?? 'dj${_n++}',
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
);

List<TrackDto> many(String artist, int n, {String prefix = 'Tema'}) => [
  for (var i = 0; i < n; i++) tr('$prefix $artist $i', artist),
];

DjFilters filters({
  Set<String> blocked = const {},
  Map<String, double> scores = const {},
  double Function(TrackDto)? energy,
}) => DjFilters(
  isBlocked: (t) => blocked.contains(t.id),
  trackScore: (id) => scores[id] ?? 0,
  energy: energy ?? (t) => 0.5,
);

/// Pools realistas: favoritas de rap y regional, olvidadas, nuevas y relleno.
DjPools pools() {
  final rap = [
    ...many('Green A', 3, prefix: 'Rap'),
    ...many('Solitario', 3, prefix: 'Rap'),
    ...many('Kendrick Lamar', 2, prefix: 'Rap'),
  ];
  final reg = [
    ...many('Peso Pluma', 3, prefix: 'Corrido'),
    ...many('Junior H', 3, prefix: 'Corrido'),
  ];
  final fresh = [
    ...many('Canserbero', 2, prefix: 'Rap nuevo'),
    ...many('Residente', 2, prefix: 'Rap nuevo'),
    ...many('Natanael Cano', 2, prefix: 'Corrido nuevo'),
    ...many('Xavi', 2, prefix: 'Corrido nuevo'),
    ...many('Artista Nuevo', 3, prefix: 'Pop nuevo'),
  ];
  final forgotten = [
    ...many('Maná', 3, prefix: 'Olvidada'),
    ...many('Soda Stereo', 3, prefix: 'Olvidada'),
  ];
  return DjPools(
    favorites: [...rap, ...reg],
    forgotten: forgotten,
    fresh: fresh,
    extras: [
      for (var a = 0; a < 4; a++) ...many('DJ Fiesta$a', 2, prefix: 'Perreo'),
      for (var a = 0; a < 4; a++) ...many('Calma$a', 2, prefix: 'Lofi suave'),
    ],
    clusters: [
      StyleCluster(
        style: MusicStyles.rap,
        weight: 10,
        artists: const ['green a', 'solitario'],
        seeds: rap,
      ),
      StyleCluster(
        style: MusicStyles.regional,
        weight: 6,
        artists: const ['peso pluma'],
        seeds: reg,
      ),
    ],
  );
}

void main() {
  group('Motor de sets', () {
    test('un set tiene 4–5 canciones, título y etiqueta de progreso', () {
      for (var seed = 1; seed < 30; seed++) {
        final s = DjSetEngine.build(
          const DjRequest(DjKind.favorites),
          pools(),
          filters: filters(),
          seed: seed,
        )!;
        expect(s.length, inInclusiveRange(4, 5));
        expect(s.title, 'Tus más repetidas');
        expect(
          s.progressLabel(1),
          'Canción 2 de ${s.length} · Set de tus más repetidas',
        );
        expect(s.artists, isNotEmpty);
      }
    });

    test('cada tipo etiqueta la razón real de cada canción', () {
      DjSet b(DjKind k, {String? style}) => DjSetEngine.build(
        DjRequest(k, styleId: style),
        pools(),
        filters: filters(),
        seed: 3,
      )!;
      expect(b(DjKind.favorites).tracks.map((t) => t.reason).toSet(), {
        DjReason.favorite,
      });
      expect(b(DjKind.fresh).tracks.map((t) => t.reason).toSet(), {
        DjReason.fresh,
      });
      expect(b(DjKind.forgotten).tracks.map((t) => t.reason).toSet(), {
        DjReason.forgotten,
      });
      expect(DjReason.favorite.label, 'Tu favorita');
      expect(DjReason.fresh.label, 'Nueva para ti');
      expect(DjReason.forgotten.label, 'Olvidada');
      expect(DjReason.sameVibe.label, 'Misma vibra');
    });

    test(
      'set de estilo: semillas del usuario + nuevas, sin mezclar géneros',
      () {
        for (var seed = 1; seed < 25; seed++) {
          final s = DjSetEngine.build(
            const DjRequest(DjKind.style, styleId: 'rap'),
            pools(),
            filters: filters(),
            seed: seed,
          )!;
          expect(s.title, 'Sesión de Rap conciencia');
          expect(s.label, 'Set de Rap conciencia');
          expect(s.styleLabel, 'Rap conciencia');
          for (final t in s.tracks) {
            expect(
              MusicStyles.ofTrack(t.track)?.id,
              'rap',
              reason: t.track.title,
            );
          }
          final reasons = s.tracks.map((t) => t.reason).toList();
          expect(reasons, contains(DjReason.favorite));
          expect(reasons, contains(DjReason.fresh));
        }
        final reg = DjSetEngine.build(
          const DjRequest(DjKind.style, styleId: 'regional'),
          pools(),
          filters: filters(),
        )!;
        expect(reg.palette.name, 'Ámbar');
        for (final t in reg.tracks) {
          expect(MusicStyles.ofTrack(t.track)?.id, 'regional');
        }
      },
    );

    test(
      'excluye bloqueadas (No me gusta), ya usadas, duplicadas y mal puntuadas',
      () {
        final p = pools();
        final blocked = {for (final t in p.favorites.take(6)) t.id};
        final used = {for (final t in p.favorites.skip(6).take(2)) t.id};
        final bad = {p.favorites[8].id: -9.0};
        final dup = tr(
          'Rap Green A 0',
          'Green A',
        ); // mismo título + artista que otro
        final withDup = DjPools(
          favorites: [dup, ...p.favorites],
          clusters: p.clusters,
        );
        final s = DjSetEngine.build(
          const DjRequest(DjKind.favorites),
          withDup,
          filters: filters(blocked: blocked, scores: bad),
          used: used,
          seed: 5,
        )!;
        final ids = s.tracks.map((t) => t.track.id).toList();
        expect(ids.toSet().length, ids.length);
        for (final id in ids) {
          expect(blocked, isNot(contains(id)));
          expect(used, isNot(contains(id)));
          expect(bad.keys, isNot(contains(id)));
        }
        final keys = s.tracks
            .map((t) => '${t.track.title}|${t.track.artistLine}')
            .toList();
        expect(keys.toSet().length, keys.length);
      },
    );

    test('máx. 2 por artista y sin el mismo artista seguido', () {
      for (var seed = 1; seed < 25; seed++) {
        final s = DjSetEngine.build(
          const DjRequest(DjKind.favorites),
          pools(),
          filters: filters(),
          seed: seed,
        )!;
        final count = <String, int>{};
        for (final t in s.tracks) {
          count[t.track.artistLine] = (count[t.track.artistLine] ?? 0) + 1;
        }
        expect(count.values.every((c) => c <= 2), isTrue);
        for (var i = 1; i < s.tracks.length; i++) {
          expect(
            s.tracks[i].track.artistLine,
            isNot(s.tracks[i - 1].track.artistLine),
          );
        }
      }
    });

    test('más prendido / relajado respetan la energía', () {
      double energy(TrackDto t) {
        if (t.title.contains('Perreo') || t.title.contains('Corrido'))
          return 0.85;
        if (t.title.contains('Lofi') || t.title.contains('Olvidada'))
          return 0.2;
        return 0.5;
      }

      final hot = DjSetEngine.build(
        const DjRequest(DjKind.energy),
        pools(),
        filters: filters(energy: energy),
        seed: 2,
      )!;
      expect(hot.palette.name, 'Energía');
      for (final t in hot.tracks) {
        expect(energy(t.track), greaterThanOrEqualTo(0.55));
      }
      final calm = DjSetEngine.build(
        const DjRequest(DjKind.relax),
        pools(),
        filters: filters(energy: energy),
        seed: 2,
      )!;
      expect(calm.palette.name, 'Noche chill');
      for (final t in calm.tracks) {
        expect(energy(t.track), lessThanOrEqualTo(0.5));
      }
    });

    test('«Sin repetir» no incluye lo escuchado recientemente', () {
      final p = pools();
      final recent = {for (final t in p.favorites) t.id};
      final np = DjPools(
        favorites: p.favorites,
        forgotten: p.forgotten,
        fresh: p.fresh,
        recentIds: recent,
        clusters: p.clusters,
      );
      final s = DjSetEngine.build(
        const DjRequest(DjKind.noRepeat),
        np,
        filters: filters(),
        seed: 4,
      )!;
      for (final t in s.tracks) {
        expect(recent, isNot(contains(t.track.id)));
        expect(t.reason, isNot(DjReason.favorite));
      }
    });

    test('devuelve null si no hay suficientes canciones válidas', () {
      final few = DjPools(forgotten: many('Maná', 3));
      expect(
        DjSetEngine.build(
          const DjRequest(DjKind.forgotten),
          few,
          filters: filters(),
        ),
        isNull,
      );
      expect(
        DjSetEngine.build(
          const DjRequest(DjKind.forgotten),
          few,
          filters: filters(),
          minTracks: 3,
        )!.length,
        3,
      );
    });

    test('cada tipo tiene su paleta de colores', () {
      expect(
        DjPalette.forRequest(const DjRequest(DjKind.style, styleId: 'rap'))
            .name,
        'Índigo',
      );
      expect(
        DjPalette.forRequest(const DjRequest(DjKind.style, styleId: 'regional'))
            .name,
        'Ámbar',
      );
      expect(
        DjPalette.forRequest(const DjRequest(DjKind.energy)).name,
        'Energía',
      );
      expect(
        DjPalette.forRequest(const DjRequest(DjKind.relax)).name,
        'Noche chill',
      );
      expect(
        DjPalette.forRequest(const DjRequest(DjKind.fresh)).name,
        'Descubrimientos',
      );
      expect(
        DjPalette.forRequest(const DjRequest(DjKind.forgotten)).name,
        'Olvidados',
      );
      for (final k in DjKind.values) {
        expect(DjPalette.forRequest(DjRequest(k)).colors.length, 3);
      }
    });
  });

  group('Rotación al pulsar «Cambiar vibra»', () {
    test('nunca repite el set que acabas de saltar', () {
      final p = pools();
      final all = DjSetEngine.possibleRequests(p);
      for (final cur in all) {
        for (var seed = 1; seed < 15; seed++) {
          final order = DjSetEngine.rotationOrder(
            all,
            currentKey: cur.key,
            seed: seed,
          );
          expect(order.first.key, isNot(cur.key));
          expect(order.where((r) => r.key == cur.key), isEmpty);
        }
      }
    });

    test('evita también los últimos sets si hay alternativas', () {
      final all = DjSetEngine.possibleRequests(pools());
      final recent = [all[0].key, all[1].key, all[2].key];
      for (var seed = 1; seed < 20; seed++) {
        final order = DjSetEngine.rotationOrder(
          all,
          currentKey: all[3].key,
          recentKeys: recent,
          seed: seed,
        );
        final firstRecentAt = order.indexWhere((r) => recent.contains(r.key));
        final lastFreshAt = order.lastIndexWhere(
          (r) => !recent.contains(r.key),
        );
        expect(lastFreshAt, lessThan(firstRecentAt));
      }
    });

    test('simulación: 40 cambios seguidos, set distinto cada vez y sin repetir canciones', () {
      // Pools grandes para que alcance.
      final big = DjPools(
        favorites: [
          for (var a = 0; a < 12; a++) ...many('Fav$a', 5, prefix: 'Fav$a'),
        ],
        forgotten: [
          for (var a = 0; a < 12; a++) ...many('Olv$a', 4, prefix: 'Olvidada'),
        ],
        fresh: [
          for (var a = 0; a < 12; a++) ...many('Nue$a', 4, prefix: 'Nueva'),
        ],
        extras: [
          for (var a = 0; a < 6; a++) ...many('Ext$a', 4, prefix: 'Perreo'),
        ],
      );
      final used = <String>{};
      final recent = <String>[];
      String? cur;
      for (var i = 0; i < 40; i++) {
        final s = DjSetEngine.nextSet(
          big,
          filters: filters(
            energy: (t) => t.title.contains('Perreo') ? 0.9 : 0.3,
          ),
          used: used,
          currentKey: cur,
          recentKeys: recent,
          seed: 100 + i,
          minTracks: 4,
        );
        if (s == null) break;
        if (cur != null) expect(s.key, isNot(cur), reason: 'cambio $i');
        for (final t in s.tracks) {
          expect(used.add(t.track.id), isTrue, reason: 'canción repetida');
        }
        cur = s.key;
        recent.add(s.key);
        expect(s.length, inInclusiveRange(4, 5));
      }
      expect(recent.length, greaterThan(10));
    });

    test('de noche pesa más lo relajado que lo prendido', () {
      final all = DjSetEngine.possibleRequests(pools());
      var relaxFirst = 0, energyFirst = 0;
      for (var seed = 1; seed < 400; seed++) {
        final first = DjSetEngine.rotationOrder(
          all,
          hour: 23,
          seed: seed,
        ).first;
        if (first.kind == DjKind.relax) relaxFirst++;
        if (first.kind == DjKind.energy) energyFirst++;
      }
      expect(relaxFirst, greaterThan(energyFirst));
    });

    test('nextSet respeta el primero pedido y cae a otro si no se puede', () {
      final p = pools();
      final s = DjSetEngine.nextSet(
        p,
        filters: filters(),
        first: const DjRequest(DjKind.fresh),
        seed: 9,
      )!;
      expect(s.kind, DjKind.fresh);
      final onlyFav = DjPools(favorites: p.favorites);
      final f = DjSetEngine.nextSet(
        onlyFav,
        filters: filters(),
        first: const DjRequest(DjKind.fresh),
        seed: 9,
      )!;
      expect(f.kind, isNot(DjKind.fresh));
    });
  });

  group('Guiones del DJ', () {
    DjSet set(DjKind k, {String? style}) => DjSetEngine.build(
      DjRequest(k, styleId: style),
      pools(),
      filters: filters(energy: (t) => t.title.contains('Perreo') ? 0.9 : 0.2),
      seed: 7,
    )!;

    test('todos los tipos tienen varias frases (intro y transición)', () {
      for (final k in DjKind.values) {
        expect(
          DjScripts.introVariants(k),
          greaterThanOrEqualTo(5),
          reason: '$k',
        );
        expect(
          DjScripts.transitionVariants(k),
          greaterThanOrEqualTo(4),
          reason: '$k',
        );
      }
    });

    test('nunca repite la misma frase dos veces seguidas', () {
      final s = set(DjKind.favorites);
      final memory = DjPhraseMemory();
      String? prev;
      final seen = <String>{};
      for (var i = 0; i < 60; i++) {
        final p = DjScripts.intro(s, memory: memory, rng: _R(i));
        expect(p, isNot(prev));
        seen.add(p);
        prev = p;
      }
      expect(
        seen.length,
        greaterThanOrEqualTo(DjScripts.introVariants(DjKind.favorites)),
      );
    });

    test('con memoria no repite hasta agotar las variantes', () {
      final s = set(DjKind.fresh);
      final memory = DjPhraseMemory(keep: 6);
      final window = <String>[];
      for (var i = 0; i < 24; i++) {
        final p = DjScripts.intro(s, memory: memory, rng: _R(i * 3));
        expect(window.contains(p), isFalse, reason: 'se repitió "$p"');
        window.add(p);
        if (window.length > 5) window.removeAt(0);
      }
    });

    test('usa artistas reales, el estilo y el conteo del set', () {
      final fav = set(DjKind.favorites);
      final text = DjScripts.intro(fav, rng: _R(1));
      expect(
        fav.artists.any(text.contains) ||
            text.contains('${fav.length}') ||
            text.contains('tu '),
        isTrue,
      );
      final st = set(DjKind.style, style: 'rap');
      final joined = [
        for (var i = 0; i < 20; i++) DjScripts.intro(st, rng: _R(i)),
      ].join(' ');
      expect(joined, contains('Rap conciencia'));
    });

    test('se adapta a la hora del día y al nombre', () {
      final s = set(DjKind.favorites);
      expect(DjScripts.greeting(8), 'Buenos días');
      expect(DjScripts.greeting(15), 'Buenas tardes');
      expect(DjScripts.greeting(22), 'Buenas noches');
      expect(DjScripts.greeting(2), 'Buenas noches');
      final night = DjScripts.intro(
        s,
        name: 'Alex',
        hour: 22,
        first: true,
        rng: _R(2),
      );
      expect(night, contains('Buenas noches, Alex'));
      final morning = DjScripts.intro(
        s,
        name: 'Alex',
        hour: 9,
        first: true,
        rng: _R(2),
      );
      expect(morning, contains('Buenos días'));
      final noName = DjScripts.intro(s, hour: 15, first: true, rng: _R(5));
      expect(noName, isNot(contains(', null')));
      final relax = set(DjKind.relax);
      final texts = [
        for (var i = 0; i < 30; i++)
          DjScripts.intro(relax, hour: 23, rng: _R(i)),
      ];
      expect(texts.any((t) => t.contains('noche')), isTrue);
    });

    test('cleanName ignora nombres genéricos', () {
      expect(DjScripts.cleanName('alex henriquez'), 'Alex');
      expect(DjScripts.cleanName('Perfil principal'), isNull);
      expect(DjScripts.cleanName('  '), isNull);
      expect(DjScripts.cleanName(null), isNull);
    });

    test('la transición nombra el destino y varía', () {
      final energy = set(DjKind.energy);
      final fresh = set(DjKind.fresh);
      final rap = set(DjKind.style, style: 'rap');
      final memory = DjPhraseMemory();
      final e = {
        for (var i = 0; i < 40; i++)
          DjScripts.transition(energy, memory: memory, rng: _R(i)),
      };
      expect(e.length, greaterThanOrEqualTo(3));
      expect(
        e.any(
          (t) =>
              t.contains('prendido') ||
              t.contains('ritmo') ||
              t.contains('energía') ||
              t.contains('movido'),
        ),
        isTrue,
      );
      final f = {
        for (var i = 0; i < 40; i++) DjScripts.transition(fresh, rng: _R(i)),
      };
      expect(f.any((t) => t.contains('descubrimientos')), isTrue);
      final r = {
        for (var i = 0; i < 40; i++) DjScripts.transition(rap, rng: _R(i)),
      };
      expect(r.every((t) => t.contains('Rap conciencia')), isTrue);
      String? prev;
      for (var i = 0; i < 30; i++) {
        final t = DjScripts.transition(energy, memory: memory, rng: _R(i));
        expect(t, isNot(prev));
        prev = t;
      }
    });
  });

  group('Modos de voz y preferencias', () {
    test(
      '3 modos: con voz habla y muestra; solo texto muestra; silencioso no',
      () {
        expect(DjVoiceMode.values.length, 3);
        expect(DjVoiceMode.voice.speaks, isTrue);
        expect(DjVoiceMode.voice.showsText, isTrue);
        expect(DjVoiceMode.textOnly.speaks, isFalse);
        expect(DjVoiceMode.textOnly.showsText, isTrue);
        expect(DjVoiceMode.silent.speaks, isFalse);
        expect(DjVoiceMode.silent.showsText, isFalse);
        expect(DjVoiceMode.values.map((m) => m.label), [
          'Con voz',
          'Solo texto',
          'Silencioso',
        ]);
      },
    );

    test('se persiste y se recupera sin perder la última vibra', () {
      var raw = DjPrefs.encode(null, lastVibe: 'energia');
      raw = DjPrefs.encode(raw, voiceMode: DjVoiceMode.textOnly);
      var p = DjPrefs.decode(raw);
      expect(p.voiceMode, DjVoiceMode.textOnly);
      expect(p.lastVibe, 'energia');
      raw = DjPrefs.encode(raw, lastVibe: 'chill');
      p = DjPrefs.decode(raw);
      expect(p.voiceMode, DjVoiceMode.textOnly);
      expect(p.lastVibe, 'chill');
      raw = DjPrefs.encode(raw, voiceMode: DjVoiceMode.silent);
      expect(DjPrefs.decode(raw).voiceMode, DjVoiceMode.silent);
    });

    test('valores raros o archivo roto vuelven a «Con voz»', () {
      expect(DjPrefs.decode(null).voiceMode, DjVoiceMode.voice);
      expect(DjPrefs.decode('{{no json').voiceMode, DjVoiceMode.voice);
      expect(
        DjPrefs.decode('{"voice_mode":"otro"}').voiceMode,
        DjVoiceMode.voice,
      );
      expect(
        DjPrefs.encode('basura{', voiceMode: DjVoiceMode.silent),
        contains('silent'),
      );
    });
  });

  group('Audio ducking seguro', () {
    test('baja → habla → restaura, en ese orden', () async {
      final log = <String>[];
      final d = DjDucker(
        duck: () async => log.add('duck'),
        restore: () async => log.add('restore'),
        speak: (t) async {
          log.add('speak:$t');
          return true;
        },
        stopSpeaking: () async => log.add('stop'),
      );
      expect(await d.run('hola'), isTrue);
      expect(log, ['duck', 'speak:hola', 'restore']);
    });

    test('si el TTS falla (devuelve false) restaura igual', () async {
      var restored = 0;
      final d = DjDucker(
        duck: () async {},
        restore: () async => restored++,
        speak: (_) async => false,
        stopSpeaking: () async {},
      );
      expect(await d.run('x'), isFalse);
      expect(restored, 1);
    });

    test(
      'si el TTS lanza una excepción restaura y no propaga el error',
      () async {
        var restored = 0, stopped = 0;
        final d = DjDucker(
          duck: () async {},
          restore: () async => restored++,
          speak: (_) async => throw StateError('tts roto'),
          stopSpeaking: () async => stopped++,
        );
        expect(await d.run('x'), isFalse);
        expect(restored, 1);
        expect(stopped, 1);
      },
    );

    test(
      'si el TTS se cuelga: corta por tiempo, lo detiene y restaura',
      () async {
        var restored = 0, stopped = 0;
        final d = DjDucker(
          duck: () async {},
          restore: () async => restored++,
          speak: (_) =>
              Future<bool>.delayed(const Duration(seconds: 30), () => true),
          stopSpeaking: () async => stopped++,
        );
        final r = await d.run('x', cap: const Duration(milliseconds: 40));
        expect(r, isFalse);
        expect(stopped, greaterThanOrEqualTo(1));
        expect(restored, 1);
      },
    );

    test('si duck falla o se cuelga igual habla y restaura; si restore falla no lanza', () async {
      var spoke = 0;
      final d = DjDucker(
        duck: () async => throw StateError('sin player'),
        restore: () async => throw StateError('otra falla'),
        speak: (_) async {
          spoke++;
          return true;
        },
        stopSpeaking: () async {},
      );
      expect(await d.run('x'), isTrue);
      expect(spoke, 1);
    });

    test('el tiempo máximo crece con la frase pero está acotado', () {
      expect(DjDucker.maxSpeech('hola').inSeconds, 3);
      expect(DjDucker.maxSpeech('a' * 110).inSeconds, 13);
      expect(DjDucker.maxSpeech('a' * 2000).inSeconds, 18);
    });

    test('reglas del guard de volumen (v1.0.2 + ducking)', () {
      expect(
        VolumeGuard.canDuck(
          loading: false,
          tailActive: false,
          crossfading: false,
          playing: true,
        ),
        isTrue,
      );
      expect(
        VolumeGuard.canDuck(
          loading: true,
          tailActive: false,
          crossfading: false,
          playing: true,
        ),
        isFalse,
      );
      expect(
        VolumeGuard.canDuck(
          loading: false,
          tailActive: true,
          crossfading: false,
          playing: true,
        ),
        isFalse,
      );
      expect(
        VolumeGuard.canDuck(
          loading: false,
          tailActive: false,
          crossfading: true,
          playing: true,
        ),
        isFalse,
      );
      expect(
        VolumeGuard.canDuck(
          loading: false,
          tailActive: false,
          crossfading: false,
          playing: false,
        ),
        isFalse,
      );
      // Si estaba casi mudo, vuelve a 1: nunca queda mudo.
      expect(VolumeGuard.restoreTarget(0.0), 1.0);
      expect(VolumeGuard.restoreTarget(0.3), 1.0);
      expect(VolumeGuard.restoreTarget(0.8), 0.8);
      expect(VolumeGuard.restoreTarget(1.0), 1.0);
      expect(
        VolumeGuard.shouldRestoreAfterDuck(
          sameGeneration: true,
          tailActive: false,
          crossfading: false,
        ),
        isTrue,
      );
      // Otra carga: ya empieza a volumen 1, no se toca.
      expect(
        VolumeGuard.shouldRestoreAfterDuck(
          sameGeneration: false,
          tailActive: false,
          crossfading: false,
        ),
        isFalse,
      );
      expect(
        VolumeGuard.shouldRestoreAfterDuck(
          sameGeneration: true,
          tailActive: true,
          crossfading: false,
        ),
        isFalse,
      );
    });
  });
}

/// Random determinista para pruebas.
Random _R(int seed) => Random(seed);
