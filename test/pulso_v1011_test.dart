import 'dart:async';
import 'dart:math';

import 'package:apple_ytm/controller/volume_guard.dart';
import 'package:apple_ytm/dao/auto_command_gate.dart';
import 'package:apple_ytm/dao/dj_history.dart';
import 'package:apple_ytm/dao/dj_sets.dart';
import 'package:apple_ytm/dao/dj_voice.dart';
import 'package:apple_ytm/dao/listening_context.dart';
import 'package:apple_ytm/dao/music_styles.dart';
import 'package:apple_ytm/dao/storage_access_dao.dart';
import 'package:apple_ytm/dao/taste_signals_dao.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

int _n = 0;
TrackDto tr(String title, String artist, {String? id}) => TrackDto(
  id: id ?? 'v11_${_n++}',
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
);

List<TrackDto> many(String artist, int n, {String prefix = 'Tema'}) => [
  for (var i = 0; i < n; i++) tr('$prefix $artist $i', artist),
];

DjFilters filters({
  Map<String, double> scores = const {},
  DjHistory? history,
  bool Function(String, String)? avoid,
}) {
  final now = DateTime.now();
  return DjFilters(
    isBlocked: (_) => false,
    trackScore: (id) => scores[id] ?? 0,
    energy: (_) => 0.5,
    recentPenalty: history == null ? null : (id) => history.penalty(id, now),
    isRecentOpener: history?.isRecentOpener,
    avoidInContext: avoid,
  );
}

void main() {
  setUp(() {
    StyleVetoes.I = StyleVetoes();
    ContextSkips.I.clear();
    ListeningContext.clear();
  });

  group('Permiso de almacenamiento (Guarda tu música para siempre)', () {
    test('si ya está concedido NUNCA se muestra', () {
      for (final fg in [true, false]) {
        for (final snoozed in [true, false]) {
          expect(
            StoragePromptPolicy.shouldShow(
              isAndroid: true,
              hasAccess: true,
              foreground: fg,
              snoozed: snoozed,
            ),
            isFalse,
          );
        }
      }
    });

    test(
      'estado desconocido (motor de Android Auto sin canal) no pregunta',
      () {
        expect(
          StoragePromptPolicy.shouldShow(
            isAndroid: true,
            hasAccess: null,
            foreground: true,
            snoozed: false,
          ),
          isFalse,
        );
      },
    );

    test('solo con la app visible y sin «Ahora no» reciente', () {
      expect(
        StoragePromptPolicy.shouldShow(
          isAndroid: true,
          hasAccess: false,
          foreground: false,
          snoozed: false,
        ),
        isFalse,
        reason: 'sin pantalla (Android Auto) jamás se abre la hoja',
      );
      expect(
        StoragePromptPolicy.shouldShow(
          isAndroid: true,
          hasAccess: false,
          foreground: true,
          snoozed: true,
        ),
        isFalse,
        reason: '«Ahora no» se respeta',
      );
      expect(
        StoragePromptPolicy.shouldShow(
          isAndroid: true,
          hasAccess: false,
          foreground: true,
          snoozed: false,
        ),
        isTrue,
      );
    });

    test(
      'el arranque solo espera en reinstalación con respaldo y pantalla',
      () {
        expect(
          StoragePromptPolicy.startupWait(
            hasAccess: true,
            restorePending: true,
            foreground: true,
          ),
          Duration.zero,
        );
        expect(
          StoragePromptPolicy.startupWait(
            hasAccess: false,
            restorePending: false,
            foreground: true,
          ),
          Duration.zero,
        );
        expect(
          StoragePromptPolicy.startupWait(
            hasAccess: null,
            restorePending: true,
            foreground: false,
          ),
          Duration.zero,
          reason: 'Android Auto sin pantalla nunca espera',
        );
        final w = StoragePromptPolicy.startupWait(
          hasAccess: false,
          restorePending: true,
          foreground: true,
        );
        expect(w, greaterThan(Duration.zero));
        expect(w, lessThanOrEqualTo(const Duration(minutes: 1)));
      },
    );

    test('startupGate no bloquea aunque la hoja nunca se responda', () async {
      StorageAccessDao.resetForTest();
      final sw = Stopwatch()..start();
      await StorageAccessDao.startupGate(
        access: () async => true,
        restorePending: () async => true,
        foreground: () => true,
      ).timeout(const Duration(seconds: 1));
      await StorageAccessDao.startupGate(
        access: () async => null,
        restorePending: () async => true,
        foreground: () => false,
      ).timeout(const Duration(seconds: 1));
      await StorageAccessDao.startupGate(
        access: () async => false,
        restorePending: () async => false,
        foreground: () => true,
      ).timeout(const Duration(seconds: 1));
      expect(sw.elapsedMilliseconds, lessThan(1000));
      expect(StorageAccessDao.isResolved, isFalse);
    });

    test('reinstalación con la app abierta: espera a la hoja', () async {
      StorageAccessDao.resetForTest();
      var done = false;
      final f = StorageAccessDao.startupGate(
        access: () async => false,
        restorePending: () async => true,
        foreground: () => true,
      ).then((_) => done = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(done, isFalse);
      StorageAccessDao.markResolved();
      await f.timeout(const Duration(seconds: 1));
      expect(done, isTrue);
    });
  });

  group('Android Auto sin pantalla y foco de audio', () {
    test('las órdenes del carro no esperan para siempre a la app', () async {
      final gate = AutoCommandGate();
      var ran = false;
      await gate
          .run(
            Completer<void>().future,
            () async => ran = true,
            maxWait: const Duration(milliseconds: 80),
          )
          .timeout(const Duration(seconds: 1));
      expect(ran, isTrue);
    });

    test('varios toques mientras carga: solo suena el último', () async {
      final gate = AutoCommandGate();
      final ready = Completer<void>();
      final runs = <String>[];
      final a = gate.run(ready.future, () async => runs.add('carpeta'));
      final b = gate.run(ready.future, () async => runs.add('dj'));
      final c = gate.run(ready.future, () async => runs.add('estilo:rap'));
      ready.complete();
      await Future.wait([a, b, c]);
      expect(runs, ['estilo:rap']);
    });

    test('la voz del DJ nunca pide el foco de audio (no pausa la música)', () {
      expect(DjVoiceAudio.handleAudioSessionActivation, isFalse);
      expect(DjVoiceAudio.handleInterruptions, isFalse);
    });

    test('pausa que nadie pidió: se reanuda sola', () {
      bool resume({
        bool userPaused = false,
        bool interrupted = false,
        bool noisy = false,
        bool loading = false,
        bool ready = true,
        int resumes = 0,
      }) => UnexpectedPauseGuard.shouldResume(
        wasPlaying: true,
        playingNow: false,
        ready: ready,
        loading: loading,
        userPaused: userPaused,
        interrupted: interrupted,
        noisy: noisy,
        sameGeneration: true,
        resumesSoFar: resumes,
      );
      expect(resume(), isTrue);
      expect(resume(userPaused: true), isFalse, reason: 'pausa del usuario');
      expect(resume(interrupted: true), isFalse, reason: 'llamada / Asistente');
      expect(resume(noisy: true), isFalse, reason: 'se desconectó el audio');
      expect(resume(loading: true), isFalse, reason: 'cambio de canción');
      expect(resume(ready: false), isFalse, reason: 'terminó / sin cargar');
      expect(
        resume(resumes: UnexpectedPauseGuard.maxResumesPerTrack),
        isFalse,
        reason: 'con tope por canción',
      );
    });
  });

  group('DJ Pulso: variedad y anti-repetición', () {
    DjPools bigPools() => DjPools(
      favorites: [
        for (var a = 0; a < 12; a++) ...many('Artista$a', 3, prefix: 'Fav'),
      ],
    );

    test('historial persistente: aperturas, reproducidas y arranques', () {
      final h = DjHistory();
      h.recordOpener('a');
      h.recordOpener('b');
      h.recordPlayed('x', DateTime.now());
      h.recordStart('favorites');
      final back = DjHistory.decode(h.encode());
      expect(back.openers, ['a', 'b']);
      expect(back.isRecentOpener('a'), isTrue);
      expect(back.penalty('x', DateTime.now()), greaterThan(0));
      expect(back.penalty('nunca', DateTime.now()), 0);
      expect(back.lastStart, 'favorites');
      expect(
        h.penalty('x', DateTime.now().add(const Duration(days: 10))),
        0,
        reason: 'a la semana ya puede volver',
      );
    });

    test(
      'nunca abre con una apertura reciente; cada sesión arranca distinto',
      () {
        final pools = bigPools();
        final top = pools.favorites.first;
        final scores = {top.id: 9.0};
        final h = DjHistory();
        final openers = <String>[];
        final lists = <String>{};
        for (var session = 0; session < 30; session++) {
          final s = DjSetEngine.build(
            const DjRequest(DjKind.favorites),
            pools,
            filters: filters(scores: scores, history: h),
            seed: 1000 + session * 7919,
          )!;
          final opener = s.plainTracks.first.id;
          expect(
            h.isRecentOpener(opener),
            isFalse,
            reason: 'sesión $session repitió apertura',
          );
          openers.add(opener);
          lists.add(s.plainTracks.map((t) => t.id).join(','));
          h.recordOpener(opener);
          for (final t in s.plainTracks) {
            h.recordPlayed(t.id, DateTime.now());
          }
        }
        expect(openers.toSet().length, greaterThanOrEqualTo(20));
        expect(lists.length, 30, reason: 'nunca la misma lista fija');
      },
    );

    test('sin historial: la selección ponderada varía (no siempre el #1)', () {
      final pools = bigPools();
      final firsts = <String>{};
      for (var seed = 1; seed <= 20; seed++) {
        final s = DjSetEngine.build(
          const DjRequest(DjKind.favorites),
          pools,
          filters: filters(),
          seed: seed,
        )!;
        firsts.add(s.plainTracks.first.id);
      }
      expect(firsts.length, greaterThan(5));
    });

    test('lo que más te gusta sigue saliendo más seguido', () {
      final rng = Random(3);
      var high = 0, low = 0;
      for (var i = 0; i < 2000; i++) {
        final a = DjSetEngine.weightedKey(6, rng);
        final b = DjSetEngine.weightedKey(0, rng);
        if (a > b) {
          high++;
        } else {
          low++;
        }
      }
      expect(high, greaterThan(low * 3));
      expect(low, greaterThan(0), reason: 'pero no determinístico');
    });

    test('no apila el mismo artista seguido', () {
      final pools = bigPools();
      for (var seed = 1; seed < 30; seed++) {
        final s = DjSetEngine.build(
          const DjRequest(DjKind.favorites),
          pools,
          filters: filters(),
          seed: seed,
        )!;
        for (var i = 1; i < s.length; i++) {
          expect(
            s.tracks[i].track.artists.first.name,
            isNot(s.tracks[i - 1].track.artists.first.name),
          );
        }
      }
    });
  });

  group('Rap conciencia: precisión de género', () {
    final daaz = tr('Mi versión de ti', 'DAAZ', id: 'daaz_mi_version');

    test('«Mi versión de ti» de DAAZ NO es rap conciencia', () {
      expect(MusicStyles.ofTrack(daaz)?.id, isNot('rap'));
      expect(
        MusicStyles.ofTrack(daaz, learned: const {'daaz': 'rap'})?.id,
        isNot('rap'),
      );
      expect(MusicStyles.isCore(daaz, MusicStyles.rap), isFalse);
    });

    test('referentes auténticos sí son rap conciencia', () {
      for (final a in [
        'Solitario',
        'Green A',
        'Coy Sifuentes',
        'Canserbero',
        'Nach',
        'Sharif',
        'Rafael Lechowski',
        'Rapsusklei',
        'Kase.O',
        'ToteKing',
        'Foyone',
        'Ambkor',
      ]) {
        final t = tr('Tema de $a', a);
        expect(MusicStyles.ofTrack(t)?.id, 'rap', reason: a);
        expect(MusicStyles.isCore(t, MusicStyles.rap), isTrue, reason: a);
      }
    });

    test('aprendizaje por escucha cercana se mantiene, pero inteligente', () {
      final seq = <StyleSample>[];
      for (var i = 0; i < 4; i++) {
        seq
          ..add(StyleSample(tr('Rap $i', 'Green A'), 3))
          ..add(StyleSample(tr('Mi versión de ti', 'DAAZ'), 3))
          ..add(StyleSample(tr('Rap b$i', 'Solitario'), 3))
          ..add(StyleSample(tr('Verso $i', 'Rapero Nicho'), 2))
          ..add(StyleSample(tr('Rap c$i', 'Canserbero'), 2));
      }
      final c = StyleClusters.build(seq);
      expect(c.learned['rapero nicho'], 'rap', reason: 'sigue aprendiendo');
      expect(c.learned.containsKey('daaz'), isFalse);
      final rap = c.clusters.firstWhere((x) => x.style.id == 'rap');
      expect(rap.seeds.where((t) => t.artists.first.name == 'DAAZ'), isEmpty);
    });

    test('lo aprendido no entra si trae señales de otro género', () {
      final learned = {'rapero nicho': 'rap'};
      expect(
        MusicStyles.ofTrack(
          tr('Verso real', 'Rapero Nicho'),
          learned: learned,
        )?.id,
        'rap',
      );
      expect(
        MusicStyles.ofTrack(
          tr('Te extraño (Versión Acústica)', 'Rapero Nicho'),
          learned: learned,
        )?.id,
        isNot('rap'),
      );
      expect(
        MusicStyles.ofTrack(tr('Sobreviviré (Cover)', 'Canserbero'))?.id,
        isNull,
        reason: 'covers fuera aunque el artista sea del estilo',
      );
    });

    test(
      'set de rap: rechaza semillas fuera de género y abre con referente',
      () {
        final rapSeeds = [
          daaz,
          ...many('Green A', 3, prefix: 'Rap'),
          ...many('Solitario', 3, prefix: 'Rap'),
          tr('Baby (Remix)', 'Bad Bunny'),
        ];
        final pools = DjPools(
          favorites: rapSeeds,
          fresh: [
            ...many('Canserbero', 2, prefix: 'Rap nuevo'),
            ...many('Nach', 2, prefix: 'Rap nuevo'),
          ],
          clusters: [
            StyleCluster(
              style: MusicStyles.rap,
              weight: 10,
              artists: const ['Green A'],
              seeds: rapSeeds,
            ),
          ],
          learnedStyles: const {'daaz': 'rap'},
        );
        for (var seed = 1; seed < 40; seed++) {
          final s = DjSetEngine.build(
            const DjRequest(DjKind.style, styleId: 'rap'),
            pools,
            filters: filters(scores: {daaz.id: 9}),
            seed: seed,
          )!;
          expect(s.plainTracks.map((t) => t.id), isNot(contains(daaz.id)));
          for (final t in s.plainTracks) {
            expect(t.artists.first.name, isNot('Bad Bunny'));
          }
          expect(
            MusicStyles.isCore(s.plainTracks.first, MusicStyles.rap),
            isTrue,
          );
        }
      },
    );

    test('búsquedas de rap ancladas a referentes del género (v1.0.12: sin '
        'artistas personales fijos)', () {
      final qs = MusicStyles.rap.allQueries.join(' ').toLowerCase();
      for (final a in ['canserbero', 'nach', 'kase.o', 'ana tijoux']) {
        expect(qs, contains(a));
      }
      for (final a in ['solitario', 'green a', 'coy sifuentes']) {
        expect(qs, isNot(contains(a)));
      }
    });
  });

  group('Saltos conscientes del contexto (estilo / ánimo)', () {
    test(
      'saltar una favorita en «Rap conciencia» casi no baja su gusto global',
      () {
        final signals = TasteSignals.I;
        final liked = tr(
          'Mi versión de ti',
          'Artista Querido',
          id: 'ctx_liked',
        );
        signals.setLiked(liked, true);
        final before = signals.trackAffinity(liked.id);
        const ctx = ListenContext('style:rap', styleId: 'rap');
        final sig = signals.recordListen(
          liked,
          fraction: 0.05,
          seconds: 10,
          context: ctx,
        );
        expect(sig, ListenSignal.skip);
        final drop = before - signals.trackAffinity(liked.id);
        expect(drop, closeTo(-TasteSignals.contextSkipDelta.$1, 0.01));
        expect(drop, lessThan(1.5), reason: 'no la castiga como si la odiara');

        final other = tr('Otra', 'Alguien Mas', id: 'ctx_plain');
        signals.recordListen(other, fraction: 0.05, seconds: 10);
        expect(signals.trackAffinity(other.id), closeTo(-1.5, 0.01));
      },
    );

    test('no vuelve a esa sesión y se suelta del estilo aprendido', () {
      final signals = TasteSignals.I;
      final learned = {'artista querido': 'rap'};
      final a = tr('Canción A', 'Artista Querido', id: 'ctx_a');
      final b = tr('Canción B', 'Artista Querido', id: 'ctx_b');
      signals.setLiked(a, true);
      expect(MusicStyles.ofTrack(a, learned: learned)?.id, 'rap');

      const ctx = ListenContext('style:rap', styleId: 'rap');
      signals.recordListen(a, fraction: 0.05, seconds: 8, context: ctx);
      expect(ContextSkips.I.contains('style:rap', a.id), isTrue);
      expect(StyleVetoes.I.isTrackVetoed('rap', a.id), isTrue);
      expect(MusicStyles.ofTrack(a, learned: learned)?.id, isNot('rap'));
      expect(MusicStyles.ofTrack(b, learned: learned)?.id, 'rap');
      signals.recordListen(b, fraction: 0.05, seconds: 8, context: ctx);
      expect(StyleVetoes.I.isArtistVetoed('rap', 'artista querido'), isTrue);
      expect(
        MusicStyles.ofTrack(
          tr('Canción C', 'Artista Querido'),
          learned: learned,
        )?.id,
        isNot('rap'),
      );
      expect(signals.isLiked(a.id), isTrue);
      expect(signals.trackAffinity(a.id), greaterThan(0));

      final pools = DjPools(
        favorites: [a, ...many('Green A', 3), ...many('Solitario', 3)],
        learnedStyles: learned,
      );
      for (var seed = 1; seed < 15; seed++) {
        final s = DjSetEngine.build(
          const DjRequest(DjKind.style, styleId: 'rap'),
          pools,
          filters: filters(avoid: ContextSkips.I.contains),
          seed: seed,
        );
        expect(
          s?.plainTracks.map((t) => t.id) ?? const <String>[],
          isNot(contains(a.id)),
        );
      }
    });

    test('un referente real saltado en su estilo solo sale de la sesión', () {
      final g = tr('Rap real', 'Green A', id: 'ctx_green');
      TasteSignals.I.recordListen(
        g,
        fraction: 0.05,
        seconds: 8,
        context: const ListenContext('style:rap', styleId: 'rap'),
      );
      expect(ContextSkips.I.contains('style:rap', g.id), isTrue);
      expect(StyleVetoes.I.isTrackVetoed('rap', g.id), isFalse);
      expect(MusicStyles.ofTrack(g)?.id, 'rap');
    });

    test(
      'ánimo («Para relajarse»): fuera de ese ánimo, no del gusto global',
      () {
        final t = tr('Prendida', 'Artista Fiesta', id: 'ctx_mood');
        TasteSignals.I.setLiked(t, true);
        final before = TasteSignals.I.trackAffinity(t.id);
        TasteSignals.I.recordListen(
          t,
          fraction: 0.1,
          seconds: 12,
          context: const ListenContext('relax'),
        );
        expect(ContextSkips.I.contains('relax', t.id), isTrue);
        expect(ContextSkips.I.contains('energy', t.id), isFalse);
        expect(before - TasteSignals.I.trackAffinity(t.id), lessThan(0.5));
        final pools = DjPools(
          favorites: [
            t,
            ...many('Calma', 2),
            ...many('Suave', 2),
            ...many('Paz', 2),
          ],
        );
        final s = DjSetEngine.build(
          const DjRequest(DjKind.relax),
          pools,
          filters: filters(avoid: ContextSkips.I.contains),
        );
        expect(
          s?.plainTracks.map((x) => x.id) ?? const <String>[],
          isNot(contains(t.id)),
        );
      },
    );

    test('el contexto solo aplica a canciones que entraron por él', () {
      ListeningContext.set(const ListenContext('style:rap', styleId: 'rap'), [
        'x1',
        'x2',
      ]);
      expect(ListeningContext.forTrack('x1')?.styleId, 'rap');
      expect(ListeningContext.forTrack('otra'), isNull);
      ListeningContext.clear();
      expect(ListeningContext.forTrack('x1'), isNull);
    });
  });
}
