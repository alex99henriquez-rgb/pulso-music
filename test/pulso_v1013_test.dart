import 'dart:math';

import 'package:apple_ytm/app/app_version.dart';
import 'package:apple_ytm/controller/car_daily_mix.dart';
import 'package:apple_ytm/dao/adaptive_queue.dart';
import 'package:apple_ytm/dao/android_auto_tree.dart';
import 'package:apple_ytm/dao/apolo_audio_handler.dart';
import 'package:apple_ytm/dao/dj_modes.dart';
import 'package:apple_ytm/dao/dj_sets.dart';
import 'package:apple_ytm/dao/dj_voice.dart';
import 'package:apple_ytm/dao/listening_context.dart';
import 'package:apple_ytm/dao/music_styles.dart';
import 'package:apple_ytm/dao/network_dao.dart';
import 'package:apple_ytm/dao/no_fit.dart';
import 'package:apple_ytm/dao/taste_dao.dart';
import 'package:apple_ytm/dao/taste_quick_start.dart';
import 'package:apple_ytm/dao/taste_signals_dao.dart';
import 'package:apple_ytm/dto/taste_dto.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';

int _n = 0;
TrackDto tr(String title, String artist, {String? id}) => TrackDto(
  id: id ?? 'v13_${_n++}',
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
);

/// Rasgos de prueba: estilo y energía por id.
QueueFeatures feats({
  Map<String, String> style = const {},
  Map<String, double> energy = const {},
  Map<String, double> score = const {},
  Set<String> fresh = const {},
}) => QueueFeatures(
  score: (t) => score[t.id] ?? 0,
  energy: (t) => energy[t.id] ?? 0.5,
  styleOf: (t) => style[t.id],
  isFresh: (t) => fresh.contains(t.id),
);

DjFilters djFilters({
  Map<String, double> energy = const {},
  Map<String, double> scores = const {},
  bool Function(String, String)? avoid,
}) => DjFilters(
  isBlocked: (_) => false,
  trackScore: (id) => scores[id] ?? 0,
  energy: (t) => energy[t.id] ?? 0.5,
  avoidInContext: avoid,
);

List<String> ids(List<TrackDto> l) => [for (final t in l) t.id];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    StyleVetoes.I = StyleVetoes();
    ContextSkips.I.clear();
    ListeningContext.clear();
  });

  test('versión 1.0.13 (24) o posterior en app_version.dart', () {
    // v1.0.14 subió la versión; la prueba exacta vive en pulso_v1014_test.
    expect(kPulsoVersionCode, greaterThanOrEqualTo(24));
    expect(kPulsoVersion.compareTo('1.0.13') >= 0, isTrue);
  });

  // ------------------------------------------------ 1. Onboarding rápido
  group('1 · Onboarding rápido de gustos (neutral)', () {
    test('géneros equilibrados: pop, rock, urbano, regional, tropical, rap, electrónica, baladas e indie', () {
      final idsG = TasteQuickStart.genres.map((g) => g.id).toList();
      expect(idsG, [
        'pop',
        'rock',
        'urbano',
        'regional',
        'tropical',
        'rap',
        'electronica',
        'baladas',
        'indie',
      ]);
      for (final g in TasteQuickStart.genres) {
        // Cada género alimenta un estilo real del motor (Home y DJ).
        expect(
          MusicStyles.fromPickerGenre(g.pickerGenres.first),
          isNotNull,
          reason: g.id,
        );
        for (final pg in g.pickerGenres) {
          expect(TasteDao.genreById(pg), isNotNull, reason: pg);
        }
      }
    });

    test('artistas sugeridos: varios por género, sin repetir y sin gustos de una persona', () {
      final all = <String>[];
      for (final g in TasteQuickStart.genres) {
        final s = TasteQuickStart.suggestedArtists(g.id);
        expect(s.length, greaterThanOrEqualTo(4), reason: g.id);
        expect(s.toSet().length, s.length);
        all.addAll(s);
      }
      // Ningún género domina la lista (todos aportan lo mismo).
      final counts = {
        for (final g in TasteQuickStart.genres)
          g.id: TasteQuickStart.suggestedArtists(g.id).length,
      };
      expect(counts.values.toSet().length, 1);
      // Nada fijo de los gustos personales del dueño de la app.
      for (final personal in ['Green A', 'Solitario', 'Coy Sifuentes']) {
        expect(all, isNot(contains(personal)));
      }
    });

    test('solo se muestra a quien no tiene nada y con la app en pantalla', () {
      bool show({
        bool fg = true,
        bool done = false,
        bool taste = false,
        int history = 0,
        int liked = 0,
      }) => TasteQuickStart.shouldShow(
        foreground: fg,
        doneOrSkipped: done,
        hasTaste: taste,
        historyCount: history,
        likedCount: liked,
      );
      expect(show(), isTrue);
      expect(show(fg: false), isFalse, reason: 'Android Auto / segundo plano');
      expect(show(done: true), isFalse, reason: 'ya completado u omitido');
      expect(show(taste: true), isFalse);
      expect(show(history: 3), isFalse);
      expect(show(liked: 1), isFalse);
    });

    test('3–5 géneros (o 3 artistas) para guardar', () {
      expect(TasteQuickStart.canSave({'pop', 'rock'}, {}), isFalse);
      expect(TasteQuickStart.canSave({'pop', 'rock', 'rap'}, {}), isTrue);
      expect(
        TasteQuickStart.canSave({'pop', 'rock', 'rap', 'indie', 'baladas'}, {}),
        isTrue,
      );
      expect(
        TasteQuickStart.canSave({
          'pop',
          'rock',
          'rap',
          'indie',
          'baladas',
          'tropical',
        }, {}),
        isFalse,
      );
      expect(TasteQuickStart.canSave({'pop'}, {'A', 'B', 'C'}), isTrue);
    });

    test(
      'al guardar alimenta el perfil: pesos por género y artistas etiquetados',
      () {
        final p = TasteQuickStart.buildProfile(
          genreIds: {'rock', 'tropical', 'electronica'},
          artistGenre: {'Artista Rock': 'rock', 'Grupo Cumbia': 'tropical'},
        );
        expect(p.isEmpty, isFalse);
        expect(p.genres['rock_es'], greaterThanOrEqualTo(2));
        expect(p.genres['rock'], greaterThanOrEqualTo(2));
        expect(p.genres['cumbia'], greaterThanOrEqualTo(2));
        expect(p.genres['electronica'], greaterThanOrEqualTo(2));
        final rock = p.artists.firstWhere((a) => a.name == 'Artista Rock');
        expect(rock.genres, contains('rock_es'));
        expect(TasteQuickStart.isQuickId(rock.id), isTrue);
        // Se convierte en estilo para Home / DJ (por nombre).
        expect(MusicStyles.fromPickerGenre(rock.genres.first), 'rock');
      },
    );

    test('sin artistas elegidos siembra 2 sugeridos por género', () {
      final p = TasteQuickStart.buildProfile(
        genreIds: {'pop', 'rap', 'indie'},
        artistGenre: const {},
      );
      expect(p.artists.length, 6);
      expect(p.topGenres, isNotEmpty);
    });

    test('reabrirlo desde Ajustes fusiona con lo que ya había', () {
      final existing = TasteProfileDto.fromArtists([
        const TasteArtistDto(
          id: 'UC1',
          name: 'Artista Previo',
          thumbs: [],
          genres: ['pop'],
        ),
      ]);
      final p = TasteQuickStart.buildProfile(
        genreIds: {'baladas', 'regional', 'urbano'},
        artistGenre: {'Nuevo Regional': 'regional'},
        existing: existing,
      );
      expect(
        p.artists.map((a) => a.name),
        containsAll(['Artista Previo', 'Nuevo Regional']),
      );
      expect(p.artists.firstWhere((a) => a.name == 'Artista Previo').id, 'UC1');
    });
  });

  // ------------------------------------------------ 2. No encaja aquí
  group('2 · «No encaja aquí» (no es «No me gusta»)', () {
    test(
      'no baja el gusto global, no marca No me gusta ni bloquea al artista',
      () {
        final signals = TasteSignals.I;
        final t = tr('Tema Querido', 'Artista Nofit', id: 'nofit_1');
        signals.recordListen(t, fraction: 1, seconds: 200);
        signals.recordListen(t, fraction: 1, seconds: 200);
        final before = signals.trackAffinity(t.id);
        expect(before, greaterThan(0));
        const ctx = ListenContext('style:rap', styleId: 'rap');
        final r = NoFit.apply(t, context: ctx);
        expect(r.contextKey, 'style:rap');
        // La escucha cortada por el salto NO se registra.
        final sig = signals.recordListen(
          t,
          fraction: 0.05,
          seconds: 9,
          context: ctx,
        );
        expect(sig, isNull);
        expect(signals.trackAffinity(t.id), before);
        expect(signals.isDisliked(t.id), isFalse);
        expect(signals.isArtistBlocked('Artista Nofit'), isFalse);
        // Sale de este contexto y de la sesión.
        expect(ContextSkips.I.contains('style:rap', t.id), isTrue);
        expect(ContextSkips.I.contains(NoFit.sessionKey, t.id), isTrue);
        // Debilita la asociación aprendida con el estilo.
        expect(StyleVetoes.I.isTrackVetoed('rap', t.id), isTrue);
        // Solo se ignora UNA escucha: la siguiente vuelve a contar.
        signals.recordListen(t, fraction: 1, seconds: 200);
        expect(signals.trackAffinity(t.id), greaterThan(before));
      },
    );

    test('dos veces del mismo artista en el estilo descartan la asociación aprendida', () {
      const ctx = ListenContext('style:rap', styleId: 'rap');
      NoFit.apply(tr('A', 'Artista Aprendido', id: 'nf_a'), context: ctx);
      expect(StyleVetoes.I.isArtistVetoed('rap', 'artista aprendido'), isFalse);
      NoFit.apply(tr('B', 'Artista Aprendido', id: 'nf_b'), context: ctx);
      expect(StyleVetoes.I.isArtistVetoed('rap', 'artista aprendido'), isTrue);
    });

    test('sin estilo activo usa la sesión (fallback del DJ)', () {
      final t = tr('X', 'Y', id: 'nf_session');
      final r = NoFit.apply(t, fallbackKey: 'favorites');
      expect(r.contextKey, 'favorites');
      expect(r.styleId, isNull);
      expect(ContextSkips.I.contains('favorites', t.id), isTrue);
    });

    test('el DJ ya no la pone en ese estilo / ánimo', () {
      final t = tr('Fuera', 'Alguien', id: 'nf_dj');
      NoFit.apply(t, context: const ListenContext('energy'));
      final pool = [
        t,
        for (var i = 0; i < 8; i++) tr('Prendida $i', 'Artista $i'),
      ];
      for (var seed = 1; seed < 20; seed++) {
        final set = DjSetEngine.build(
          const DjRequest(DjKind.energy),
          DjPools(favorites: pool),
          filters: djFilters(avoid: ContextSkips.I.contains),
          seed: seed,
        );
        expect(set!.plainTracks.map((x) => x.id), isNot(contains('nf_dj')));
      }
    });
  });

  // ------------------------------------- 3. Momento del día y actividad
  group('3 · DJ por momento del día y actividad', () {
    test('partes del día por hora local', () {
      expect(DjDayPart.forHour(2), DjDayPart.madrugada);
      expect(DjDayPart.forHour(7), DjDayPart.manana);
      expect(DjDayPart.forHour(15), DjDayPart.tarde);
      expect(DjDayPart.forHour(22), DjDayPart.noche);
    });

    test(
      'mañana arranca progresivo; tarde constante; noche y madrugada relajado',
      () {
        final m0 = DjEnergyProfile.forHour(8, setIndex: 0).target;
        final m3 = DjEnergyProfile.forHour(8, setIndex: 3).target;
        expect(m3, greaterThan(m0));
        final t0 = DjEnergyProfile.forHour(16, setIndex: 0).target;
        final t5 = DjEnergyProfile.forHour(16, setIndex: 5).target;
        expect(t0, t5);
        expect(DjEnergyProfile.forHour(22).target, lessThan(t0));
        expect(
          DjEnergyProfile.forHour(3).target,
          lessThan(DjEnergyProfile.forHour(22).target + 0.01),
        );
        // Siempre suave: el gusto manda.
        for (final h in [3, 8, 16, 22]) {
          expect(DjEnergyProfile.forHour(h).weight, lessThanOrEqualTo(1.5));
        }
      },
    );

    test(
      '4 modos: Manejo, Enfoque, Entreno y Chill con energía y paleta propias',
      () {
        expect(DjActivity.values.map((a) => a.label), [
          'Manejo',
          'Enfoque',
          'Entreno',
          'Chill',
        ]);
        expect(
          DjActivity.entreno.energy.target,
          greaterThan(DjActivity.manejo.energy.target),
        );
        expect(
          DjActivity.manejo.energy.target,
          greaterThan(DjActivity.enfoque.energy.target),
        );
        expect(
          DjActivity.enfoque.energy.target,
          greaterThan(DjActivity.chill.energy.target),
        );
        expect(DjActivity.values.map((a) => a.palette.name).toSet().length, 4);
        expect(DjActivity.parse('entreno'), DjActivity.entreno);
        expect(DjActivity.parse('x'), isNull);
      },
    );

    double avgEnergy(DjActivity a, List<TrackDto> pool, Map<String, double> e) {
      var sum = 0.0, n = 0;
      for (var seed = 1; seed <= 40; seed++) {
        final set = DjSetEngine.build(
          const DjRequest(DjKind.favorites),
          DjPools(favorites: pool),
          filters: djFilters(energy: e),
          seed: seed,
          tuning: DjTuning(activity: a),
        )!;
        for (final t in set.plainTracks) {
          sum += e[t.id]!;
          n++;
        }
        expect(set.palette, a.palette);
      }
      return sum / n;
    }

    test('Entreno elige más energía que Chill con las MISMAS canciones del usuario', () {
      final pool = <TrackDto>[];
      final e = <String, double>{};
      for (var i = 0; i < 20; i++) {
        final t = tr('Tema $i', 'Artista $i');
        pool.add(t);
        e[t.id] = i / 19;
      }
      final hot = avgEnergy(DjActivity.entreno, pool, e);
      final calm = avgEnergy(DjActivity.chill, pool, e);
      expect(hot, greaterThan(calm + 0.25));
    });

    test('la rotación respeta el modo (Entreno prioriza sets prendidos)', () {
      final available = [
        const DjRequest(DjKind.favorites),
        const DjRequest(DjKind.energy),
        const DjRequest(DjKind.relax),
        const DjRequest(DjKind.fresh),
      ];
      var energyFirst = 0, relaxFirst = 0;
      for (var seed = 1; seed <= 200; seed++) {
        final o = DjSetEngine.rotationOrder(
          available,
          seed: seed,
          tuning: const DjTuning(activity: DjActivity.entreno),
        );
        if (o.first.kind == DjKind.energy) energyFirst++;
        if (o.first.kind == DjKind.relax) relaxFirst++;
      }
      expect(energyFirst, greaterThan(relaxFirst * 3));
    });

    test(
      'con modo de actividad un set de estilo sigue siendo de ese estilo',
      () {
        final learned = {'mc estilo uno': 'rap', 'mc estilo dos': 'rap'};
        final inStyle = [
          for (var i = 0; i < 6; i++)
            tr('Barras $i', i.isEven ? 'MC Estilo Uno' : 'MC Estilo Dos'),
        ];
        final outStyle = [
          for (var i = 0; i < 6; i++) tr('Pop $i', 'Popero $i'),
        ];
        final set = DjSetEngine.build(
          const DjRequest(DjKind.style, styleId: 'rap'),
          DjPools(favorites: [...inStyle, ...outStyle], learnedStyles: learned),
          filters: djFilters(),
          seed: 3,
          minTracks: 2,
          tuning: const DjTuning(activity: DjActivity.entreno),
        );
        expect(set, isNotNull);
        for (final t in set!.plainTracks) {
          expect(
            MusicStyles.matches(t, MusicStyles.byId('rap')!, learned: learned),
            isTrue,
          );
        }
      },
    );
  });

  // ---------------------------------------------- 4. Variedad del DJ
  group('4 · Control de variedad del DJ', () {
    double freshShare(DjVariety v) {
      final fav = [for (var i = 0; i < 10; i++) tr('Fav $i', 'Fav Art $i')];
      final fresh = [
        for (var i = 0; i < 10; i++) tr('Nueva $i', 'Nuevo Art $i'),
      ];
      final freshIds = ids(fresh).toSet();
      var f = 0, n = 0;
      for (var seed = 1; seed <= 60; seed++) {
        final set = DjSetEngine.build(
          const DjRequest(DjKind.noRepeat),
          DjPools(favorites: fav, fresh: fresh),
          filters: djFilters(scores: {for (final t in fav) t.id: 2.0}),
          seed: seed,
          tuning: DjTuning(variety: v),
        )!;
        for (final t in set.plainTracks) {
          if (freshIds.contains(t.id)) f++;
          n++;
        }
      }
      return f / n;
    }

    test('3 niveles: familiar < equilibrado < descubrir', () {
      final a = freshShare(DjVariety.familiar);
      final b = freshShare(DjVariety.balanced);
      final c = freshShare(DjVariety.discover);
      expect(a, lessThan(b));
      expect(b, lessThan(c));
      expect(c, greaterThan(0.5));
      expect(a, lessThan(0.3));
    });

    test('pesos por razón conectados al motor', () {
      expect(DjVariety.familiar.reasonBonus(DjReason.favorite), greaterThan(0));
      expect(DjVariety.familiar.reasonBonus(DjReason.fresh), lessThan(0));
      expect(
        DjVariety.balanced.reasonBonus(DjReason.fresh),
        0.6,
      ); // como v1.0.12
      expect(DjVariety.discover.reasonBonus(DjReason.fresh), greaterThan(2));
      expect(DjVariety.discover.kindWeight(DjKind.fresh), greaterThan(0));
      expect(DjVariety.familiar.kindWeight(DjKind.favorites), greaterThan(0));
    });

    test('se guarda: Equilibrado por defecto y conserva otras claves', () {
      expect(DjPrefs.decode(null).variety, DjVariety.balanced);
      final raw = DjPrefs.encode(
        '{"voice_mode":"silent"}',
        variety: DjVariety.discover,
      );
      final p = DjPrefs.decode(raw);
      expect(p.variety, DjVariety.discover);
      expect(p.voiceMode, DjVoiceMode.silent);
      expect(DjVariety.parse('nada'), DjVariety.balanced);
    });
  });

  // ------------------------------------------- 5. Cola visible viva
  group('5 · Cola visible viva y adaptable', () {
    late List<TrackDto> up;
    late Map<String, String> style;
    late Map<String, double> energy;
    setUp(() {
      up = [
        tr('S1', 'Fijo Uno', id: 's1'),
        tr('S2', 'Fijo Dos', id: 's2'),
        tr('Rap A', 'Rapero', id: 'r1'),
        tr('Pop A', 'Popera', id: 'p1'),
        tr('Rap B', 'Rapero', id: 'r2'),
        tr('Pop B', 'Popero Dos', id: 'p2'),
        tr('Rap C', 'Otro Rapero', id: 'r3'),
        tr('Chill A', 'Chillero', id: 'c1'),
      ];
      style = {
        's1': 'pop',
        's2': 'rap',
        'r1': 'rap',
        'r2': 'rap',
        'r3': 'rap',
        'p1': 'pop',
        'p2': 'pop',
        'c1': 'chill',
      };
      energy = {
        'r1': 0.7,
        'r2': 0.72,
        'r3': 0.68,
        'p1': 0.5,
        'p2': 0.45,
        'c1': 0.15,
      };
    });

    test('umbrales: ≥85 % completa, 25–70 % parcial, <20 % salto, contextual si ya gustaba', () {
      expect(QueueSignal.classify(0.9), QueueSignalKind.complete);
      expect(QueueSignal.classify(0.85), QueueSignalKind.complete);
      expect(
        QueueSignal.classify(0.3, repeated: true),
        QueueSignalKind.complete,
      );
      expect(QueueSignal.classify(0.5), QueueSignalKind.partial);
      expect(QueueSignal.classify(0.25), QueueSignalKind.partial);
      expect(QueueSignal.classify(0.70), QueueSignalKind.partial);
      expect(QueueSignal.classify(0.1), QueueSignalKind.quickSkip);
      expect(
        QueueSignal.classify(0.1, loved: true),
        QueueSignalKind.contextualSkip,
      );
      expect(QueueSignal.classify(0.22), isNull);
      expect(QueueSignal.classify(0.78), isNull);
    });

    test('ventana estable: las próximas 2 NUNCA se mueven (4 señales)', () {
      final src = tr('Rap fuente', 'Rapero', id: 'src');
      final f = feats(
        style: {...style, 'src': 'rap'},
        energy: {...energy, 'src': 0.7},
      );
      for (final k in QueueSignalKind.values) {
        final e = AdaptiveQueueEngine();
        final r = e.adapt(up, QueueSignal(src, k), features: f);
        expect(ids(r.upcoming).take(2), ['s1', 's2'], reason: k.name);
        // Aunque la de la ventana sea del mismo artista saltado.
      }
      final upSame = [tr('Mismo', 'Rapero', id: 'same'), ...up.skip(1)];
      final r = AdaptiveQueueEngine().adapt(
        upSame,
        QueueSignal(src, QueueSignalKind.quickSkip),
        features: f,
      );
      expect(r.upcoming.first.id, 'same');
    });

    test('1) completa: sube lo afín (mismo estilo / energía) a los primeros puestos vivos', () {
      final src = tr('Rap fuente', 'Rapero Nuevo', id: 'src');
      final f = feats(
        style: {...style, 'src': 'rap'},
        energy: {...energy, 'src': 0.7},
      );
      final r = AdaptiveQueueEngine().adapt(
        up,
        QueueSignal(src, QueueSignalKind.complete),
        features: f,
      );
      final live = ids(r.upcoming).skip(2).toList();
      expect(live.take(3).toSet(), {'r1', 'r2', 'r3'});
      expect(r.changed, isTrue);
      expect(r.note, 'Cola ajustada según lo que acabas de escuchar');
      expect(r.upcoming.length, up.length, reason: 'no quita nada');
    });

    test('2) parcial: no castiga (no quita nada) y gira a algo más fresco', () {
      final src = tr('Rap fuente', 'Rapero', id: 'src');
      final f = feats(
        style: {...style, 'src': 'rap'},
        energy: {...energy, 'src': 0.7},
        fresh: {'c1', 'p2'},
      );
      final r = AdaptiveQueueEngine().adapt(
        up,
        QueueSignal(src, QueueSignalKind.partial),
        features: f,
      );
      expect(r.upcoming.length, up.length);
      expect(r.removedIds, isEmpty);
      final live = ids(r.upcoming).skip(2).toList();
      // Lo distinto / fresco va antes que más de lo mismo.
      expect(live.indexOf('c1'), lessThan(live.indexOf('r2')));
      expect(live.first, isNot('r1'));
    });

    test('3) salto rápido: saca lo muy parecido (mismo artista / vibra) y trae otra línea', () {
      final src = tr('Rap fuente', 'Rapero', id: 'src');
      final f = feats(
        style: {...style, 'src': 'rap'},
        energy: {...energy, 'src': 0.7},
      );
      final r = AdaptiveQueueEngine().adapt(
        up,
        QueueSignal(src, QueueSignalKind.quickSkip),
        features: f,
      );
      expect(r.removedIds, containsAll(['r1', 'r2'])); // mismo artista
      expect(r.removedIds, contains('r3')); // misma vibra (rap, 0.68)
      final live = ids(r.upcoming).skip(2).toList();
      expect(live, isNot(contains('r1')));
      expect(live.first, isIn(['c1', 'p1', 'p2']));
      expect(r.note, contains('quité'));
    });

    test('3b) salto rápido nunca vacía la cola viva (mínimo 3)', () {
      final allRap = [
        tr('S1', 'X', id: 'x1'),
        tr('S2', 'X2', id: 'x2'),
        for (var i = 0; i < 5; i++) tr('Rap $i', 'Rapero', id: 'rr$i'),
      ];
      final src = tr('Rap fuente', 'Rapero', id: 'src');
      final r = AdaptiveQueueEngine().adapt(
        allRap,
        QueueSignal(src, QueueSignalKind.quickSkip),
        features: feats(),
      );
      expect(r.upcoming.length, 2 + 3);
    });

    test('4) salto contextual: protege el gusto (no quita) y reorienta la sesión a otro ánimo', () {
      final src = tr('Rap querido', 'Rapero Querido', id: 'src');
      final f = feats(
        style: {...style, 'src': 'rap'},
        energy: {...energy, 'src': 0.7},
      );
      final e = AdaptiveQueueEngine();
      final r = e.adapt(
        up,
        QueueSignal(src, QueueSignalKind.contextualSkip),
        features: f,
      );
      expect(r.removedIds, isEmpty);
      expect(r.upcoming.length, up.length);
      final live = ids(r.upcoming).skip(2).toList();
      expect(live.take(3).toSet(), {'p1', 'p2', 'c1'});
      expect(e.sessionAvoidStyles, contains('rap'));
      expect(r.note, contains('otro ánimo'));
      // La sesión lo recuerda en la siguiente señal (completa de pop).
      final r2 = e.adapt(
        r.upcoming,
        QueueSignal(tr('Pop ok', 'Popera', id: 'pp'), QueueSignalKind.complete),
        features: feats(
          style: {...style, 'pp': 'pop'},
          energy: {...energy, 'pp': 0.5},
        ),
      );
      final live2 = ids(r2.upcoming).skip(2).toList();
      expect(live2.indexOf('r1'), greaterThan(live2.indexOf('p1')));
    });

    test(
      'fijadas a mano: ni se mueven ni se borran (aunque se salte su artista)',
      () {
        final src = tr('Rap fuente', 'Rapero', id: 'src');
        final f = feats(
          style: {...style, 'src': 'rap'},
          energy: {...energy, 'src': 0.7},
        );
        for (final k in QueueSignalKind.values) {
          final r = AdaptiveQueueEngine().adapt(
            up,
            QueueSignal(src, k),
            features: f,
            pinnedIds: {'r1', 'c1'},
          );
          final out = ids(r.upcoming);
          expect(out, contains('r1'), reason: k.name);
          expect(out, contains('c1'), reason: k.name);
          expect(r.removedIds, isNot(contains('r1')));
          if (k != QueueSignalKind.quickSkip) {
            expect(out.indexOf('r1'), 2, reason: k.name);
            expect(out.indexOf('c1'), 7, reason: k.name);
          }
        }
      },
    );

    test('cola corta (solo la ventana estable) no cambia', () {
      final r = AdaptiveQueueEngine().adapt(
        up.take(2).toList(),
        QueueSignal(up.first, QueueSignalKind.complete),
        features: feats(),
      );
      expect(r.changed, isFalse);
    });

    test(
      'Android Auto: cola nativa del MediaSession sincronizada y tocable',
      () async {
        final h = ApoloAudioHandler();
        final q = [for (var i = 0; i < 40; i++) tr('Q$i', 'A$i', id: 'q$i')];
        h.syncQueue(q, 3);
        final items = h.queue.value;
        expect(items.first.id, 'upnext/q3'); // la actual primero
        expect(items.length, ApoloAudioHandler.queueWindow);
        expect(h.playbackState.value.queueIndex, 0);
        int? jumped;
        h.onSkipToQueueItem = (i) async => jumped = i;
        await h.skipToQueueItem(4);
        expect(jumped, 4);
        expect(
          ApoloAudioHandler.baseSystemActions,
          contains(MediaAction.skipToQueueItem),
        );
      },
    );

    test('Android Auto: carpeta «A continuación» navegable; tocar salta sin reemplazar la cola', () async {
      final h = ApoloAudioHandler();
      final next = [for (var i = 0; i < 3; i++) tr('N$i', 'B$i', id: 'n$i')];
      h.autoTracks = (f) => f == AutoIds.upNext ? next : const [];
      final dj = await h.getChildren(AutoIds.rootDj);
      expect(dj.map((m) => m.id), contains(AutoIds.upNext));
      final folder = await h.getChildren(AutoIds.upNext);
      expect(folder.map((m) => m.id), ['upnext/n0', 'upnext/n1', 'upnext/n2']);
      int? jumped;
      List<TrackDto>? replaced;
      h.onSkipToQueueItem = (i) async => jumped = i;
      h.onAutoPlayQueue = (q, i) async => replaced = q;
      await h.playFromMediaId('upnext/n1');
      expect(jumped, 2); // 0 = actual, 1 = n0, 2 = n1
      expect(replaced, isNull);
    });

    test('Android Auto: modos de actividad mandan la orden al DJ', () async {
      final h = ApoloAudioHandler();
      String? cmd;
      h.onAutoCommand = (c) async => cmd = c;
      await h.playFromMediaId('${AutoIds.activityPrefix}entreno');
      expect(cmd, 'dj:activity:entreno');
    });
  });

  // -------------------------------------- 6. Mezcla diaria del carro
  group('6 · Mezcla diaria del carro en Wi-Fi', () {
    final now = DateTime(2026, 12, 12, 18);
    const wifi = NetworkStatus(connected: true, metered: false);
    const mobile = NetworkStatus(connected: true, metered: true);
    const off = NetworkStatus(connected: false, metered: false);

    test(
      'solo Wi-Fi sin medición, 1 vez cada 24 h, activada y con espacio',
      () {
        CarMixGate g({
          bool enabled = true,
          NetworkStatus net = wifi,
          DateTime? last,
          int free = 8 * 1024 * 1024 * 1024,
        }) => CarMixPolicy.decide(
          enabled: enabled,
          net: net,
          now: now,
          lastRun: last,
          freeBytes: free,
        );
        expect(g(), CarMixGate.run);
        expect(g(net: mobile), CarMixGate.metered);
        expect(g(net: off), CarMixGate.offline);
        expect(g(enabled: false), CarMixGate.disabled);
        expect(
          g(last: now.subtract(const Duration(hours: 23))),
          CarMixGate.tooSoon,
        );
        expect(
          g(last: now.subtract(const Duration(hours: 25))),
          CarMixGate.run,
        );
        expect(g(free: 500 * 1024 * 1024), CarMixGate.lowSpace);
        expect(
          g(free: -1),
          CarMixGate.run,
          reason: 'si no se sabe, tope normal',
        );
      },
    );

    test('modo conservador: hasta 20 y lo que quepa dejando reserva', () {
      expect(CarMixPolicy.maxTracks, 20);
      expect(CarMixPolicy.budget(-1), 20);
      expect(CarMixPolicy.budget(10 * 1024 * 1024 * 1024), 20);
      final tight = CarMixPolicy.reserveBytes + 5 * CarMixPolicy.perTrackBytes;
      expect(CarMixPolicy.budget(tight), 5);
      expect(CarMixPolicy.budget(CarMixPolicy.reserveBytes), 0);
    });

    test('mezcla fresca: sin lo de ayer, sin duplicados, sin excluidas y máx. 2 por artista', () {
      final familiar = [
        for (var i = 0; i < 30; i++)
          tr('Fam $i', 'Fam Art ${i % 6}', id: 'f$i'),
        tr('Fam 0', 'Fam Art 0', id: 'f0dup'), // misma canción, otro id
      ];
      final fresh = [
        for (var i = 0; i < 15; i++) tr('New $i', 'New Art $i', id: 'n$i'),
      ];
      final mix = CarMixPolicy.pick(
        familiar: familiar,
        fresh: fresh,
        yesterdayIds: {'f1', 'n1'},
        isExcluded: (t) => t.id == 'n2',
        seed: 7,
      );
      expect(mix.length, 20);
      final mixIds = ids(mix);
      expect(mixIds, isNot(contains('f1')));
      expect(mixIds, isNot(contains('n1')));
      expect(mixIds, isNot(contains('n2')));
      expect(mixIds.toSet().length, mixIds.length);
      final per = <String, int>{};
      for (final t in mix) {
        per[t.artists.first.name] = (per[t.artists.first.name] ?? 0) + 1;
      }
      expect(per.values.every((c) => c <= 2), isTrue);
      expect(
        mix.any((t) => t.id.startsWith('n')),
        isTrue,
        reason: 'incluye descubrimientos',
      );
    });

    test('cambia de un día a otro (semillas distintas)', () {
      final familiar = [
        for (var i = 0; i < 60; i++) tr('F $i', 'A $i', id: 'ff$i'),
      ];
      final a = ids(
        CarMixPolicy.pick(familiar: familiar, fresh: const [], seed: 1),
      );
      final b = ids(
        CarMixPolicy.pick(
          familiar: familiar,
          fresh: const [],
          seed: 2,
          yesterdayIds: a.toSet(),
        ),
      );
      expect(a.toSet().intersection(b.toSet()), isEmpty);
    });

    test('rotación: solo borra lo que bajó la mezcla, no está hoy y el usuario no guardó', () {
      final drop = CarMixPolicy.rotation(
        owned: {'old1', 'old2', 'kept', 'today'},
        todayIds: {'today', 'new'},
        keptByUser: (id) => id == 'kept',
      );
      expect(drop, {'old1', 'old2'});
      // Una descarga manual nunca está en «owned»: nunca se borra.
      expect(
        CarMixPolicy.rotation(
          owned: const {},
          todayIds: const {},
          keptByUser: (_) => false,
        ),
        isEmpty,
      );
    });

    test(
      'visible en Sin conexión de Android Auto como «Mezcla diaria del carro»',
      () async {
        final h = ApoloAudioHandler();
        final mix = [for (var i = 0; i < 4; i++) tr('M$i', 'C$i', id: 'm$i')];
        h.autoTracks = (f) => f == AutoIds.carMix ? mix : const [];
        final offline = await h.getChildren(AutoIds.rootOffline);
        final card = offline.firstWhere((m) => m.id == AutoIds.carMix);
        expect(card.title, 'Mezcla diaria del carro');
        expect(card.playable, isFalse); // navegable
        final folder = await h.getChildren(AutoIds.carMix);
        expect(folder.length, 4);
        expect(
          AutoTree.folderTitles[AutoIds.carMix],
          'Mezcla diaria del carro',
        );
        // Tocar una canción de la mezcla suena con la mezcla como cola.
        List<TrackDto>? q;
        int? idx;
        h.onAutoPlayQueue = (l, i) async {
          q = l;
          idx = i;
        };
        await h.playFromMediaId('carmix/m2');
        expect(ids(q!), ['m0', 'm1', 'm2', 'm3']);
        expect(idx, 2);
      },
    );
  });

  test('semilla aleatoria no rompe el motor con colas grandes', () {
    final rng = Random(5);
    final big = [
      for (var i = 0; i < 60; i++)
        tr('T$i', 'Art ${rng.nextInt(10)}', id: 'b$i'),
    ];
    final e = AdaptiveQueueEngine();
    var q = big;
    for (var i = 0; i < 30; i++) {
      final k = QueueSignalKind.values[rng.nextInt(4)];
      final r = e.adapt(
        q,
        QueueSignal(big[rng.nextInt(big.length)], k),
        features: feats(),
        pinnedIds: {'b5', 'b9'},
      );
      expect(ids(r.upcoming).take(2), ids(q).take(2));
      expect(ids(r.upcoming), containsAll(['b5', 'b9']));
      q = r.upcoming;
    }
  });
}
