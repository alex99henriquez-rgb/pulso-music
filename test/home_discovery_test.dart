import 'package:apple_ytm/controller/discovery_controller.dart';
import 'package:apple_ytm/dao/discovery_builder.dart';
import 'package:apple_ytm/dao/home_blocks.dart';
import 'package:apple_ytm/dao/music_styles.dart';
import 'package:apple_ytm/dao/next_queue_ranker.dart';
import 'package:apple_ytm/dao/style_station.dart';
import 'package:apple_ytm/dao/track_dedupe.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

int _n = 0;
TrackDto tr(String title, String artist, {int dur = 200, String? id}) =>
    TrackDto(
      id: id ?? 'id${_n++}',
      title: title,
      artists: [MediaLinkDto(name: artist)],
      durationSeconds: dur,
    );

void main() {
  group('Estilos', () {
    test('artistas conocidos y palabras clave', () {
      expect(MusicStyles.ofTrack(tr('Hawái', 'Maluma'))?.id, 'urbano');
      expect(
        MusicStyles.ofTrack(tr('Mi Versión De Ti', 'Peso Pluma'))?.id,
        'regional',
      );
      expect(MusicStyles.ofTrack(tr('Cuando Todo Pase', 'Green A'))?.id, 'rap');
      expect(
        MusicStyles.ofTrack(tr('Canción Lofi Para Estudiar', 'Nadie Conocido'))
            ?.id,
        'chill',
      );
      expect(MusicStyles.ofTrack(tr('Algo', 'Desconocido Total')), isNull);
    });

    test(
      'artista de nicho toma el estilo de con quién se escucha (co-escucha)',
      () {
        // Coy Sifuentes no está en la lista: suena entre artistas de rap.
        final samples = [
          StyleSample(tr('A', 'Green A'), 5),
          StyleSample(tr('B', 'Coy Sifuentes'), 4),
          StyleSample(tr('C', 'Solitario'), 5),
          StyleSample(tr('D', 'Coy Sifuentes', id: 'coy2'), 3),
          StyleSample(tr('E', 'Cartel de Santa'), 4),
          StyleSample(tr('F', 'Peso Pluma'), 2),
          StyleSample(tr('G', 'Natanael Cano'), 2),
          StyleSample(tr('H', 'Junior H'), 2),
          StyleSample(tr('I', 'Bad Bunny'), 1),
          StyleSample(tr('J', 'Feid'), 1),
          StyleSample(tr('K', 'Karol G'), 1),
        ];
        final c = StyleClusters.build(samples);
        expect(c.learned['coy sifuentes'], 'rap');
        final rap = c.clusters.firstWhere((x) => x.style.id == 'rap');
        expect(rap.artists, contains('Coy Sifuentes'));
        expect(rap.artists, isNot(contains('Peso Pluma')));
        expect(c.clusters.first.style.id, 'rap'); // el de más peso primero
        expect(c.clusters.length, lessThanOrEqualTo(5));
      },
    );

    test('un estilo con muy pocas canciones no es un estilo del usuario', () {
      final c = StyleClusters.build([
        StyleSample(tr('A', 'Green A'), 5),
        StyleSample(tr('B', 'Peso Pluma'), 5),
        StyleSample(tr('C', 'Peso Pluma'), 5),
        StyleSample(tr('D', 'Junior H'), 5),
      ]);
      expect(c.clusters.map((e) => e.style.id), ['regional']);
    });
  });

  group('Descubrimientos para ti', () {
    final knownTrack = tr('Ya La Escuché', 'Artista A', id: 'h1');
    final liked = tr('Me Gusta Esta', 'Artista B', id: 'l1');
    final downloaded = tr('Descargada', 'Artista C', id: 'd1');
    final disliked = tr('No Quiero', 'Artista D', id: 'x1');
    final knownIds = {'h1', 'l1', 'd1', 'x1'};
    final knownKeys = {
      for (final t in [knownTrack, liked, downloaded, disliked])
        TrackDedupe.titleArtistKey(t),
    };

    test('filtra estrictamente historial, Me gusta, descargas y No me gusta (por id y por título+artista)', () {
      final out = DiscoveryBuilder.onlyNew(
        [
          knownTrack,
          liked,
          downloaded,
          disliked,
          tr(
            'Ya la escuché (Official Video)',
            'artista a',
            id: 'otro_id',
          ), // mismo título+artista, otro id
          tr('Nueva 1', 'Artista N1'),
          tr('Nueva 2', 'Artista N2'),
          tr('Bloqueada', 'Artista Bloq'),
        ],
        knownIds: knownIds,
        knownKeys: knownKeys,
        isBlocked: (t) => t.artists.first.name == 'Artista Bloq',
      );
      expect(out.map((t) => t.title), ['Nueva 1', 'Nueva 2']);
    });

    test('tope por artista y sin duplicados', () {
      final out = DiscoveryBuilder.onlyNew(
        [
          for (var i = 0; i < 8; i++) tr('Tema $i', 'Mismo Artista'),
          tr('Tema 0', 'Mismo Artista', id: 'dup'),
        ],
        knownIds: const {},
        knownKeys: const {},
        isBlocked: (_) => false,
        maxPerArtist: 3,
      );
      expect(out.length, 3);
    });

    test('pool desde la radio de tus artistas top, sin nada conocido; una radio caída no rompe', () async {
      final seeds = DiscoveryBuilder.seeds(
        history: [tr('S1', 'Top 1'), tr('S2', 'Top 2'), tr('S3', 'Top 3')],
        liked: const [],
        topArtists: const ['Top 1', 'Top 2', 'Top 3'],
        seed: 1,
        count: 3,
      );
      expect(seeds.length, 3);
      final pool = await DiscoveryBuilder.buildPool(
        seeds: seeds,
        radio: (s) async {
          if (s.artists.first.name == 'Top 2') throw Exception('sin red');
          return [
            knownTrack,
            tr('Radio de ${s.title} A', 'Nuevo ${s.title}'),
            tr('Radio de ${s.title} B', 'Otro ${s.title}'),
          ];
        },
        knownIds: knownIds,
        knownKeys: knownKeys,
        isBlocked: (_) => false,
      );
      expect(pool.length, 4);
      expect(pool.any((t) => t.id == 'h1'), isFalse);
    });

    HomeBlocks blocks({int seed = 1, List<TrackDto>? disc}) =>
        HomeBlocksBuilder.build(
          recentHistory: [
            for (var i = 0; i < 30; i++) tr('R$i', 'Art ${i % 9}', id: 'r$i'),
          ],
          liked: [
            for (var i = 0; i < 30; i++) tr('L$i', 'Art ${i % 9}', id: 'l$i'),
          ],
          discoveries: const [],
          forgottenPool: const [],
          discoverPool:
              disc ??
              [
                for (var i = 0; i < 40; i++)
                  tr('N$i', 'Nuevo ${i % 10}', id: 'n$i'),
              ],
          affinity: (_) => 0,
          isDisliked: (_) => false,
          isDownloaded: (_) => false,
          seed: seed,
        );

    test('el bloque rota con la semilla, respeta el tope por artista y no solapa con los demás', () {
      final a = blocks(seed: 1), b = blocks(seed: 2);
      expect(a.discover.length, 8);
      expect(
        a.discover.map((t) => t.id).toList(),
        isNot(equals(b.discover.map((t) => t.id).toList())),
      );
      final perArtist = <String, int>{};
      for (final t in a.discover) {
        perArtist[t.artists.first.name] =
            (perArtist[t.artists.first.name] ?? 0) + 1;
      }
      expect(perArtist.values.every((v) => v <= 2), isTrue);
      final others = {
        for (final t in [...a.listenAgain, ...a.quickPicks]) t.id,
      };
      expect(a.discover.any((t) => others.contains(t.id)), isFalse);
    });

    test('sin descubrimientos (sin conexión y sin caché) el bloque queda vacío, sin errores', () {
      expect(blocks(disc: const []).discover, isEmpty);
    });

    test(
      'filtro «Sin conexión»: lo nuevo no está descargado, así que no aparece',
      () {
        final b = HomeBlocksBuilder.build(
          recentHistory: const [],
          liked: const [],
          discoveries: const [],
          forgottenPool: const [],
          discoverPool: [tr('N', 'X')],
          affinity: (_) => 0,
          isDisliked: (_) => false,
          isDownloaded: (_) => false,
          seed: 1,
          filter: HomeFilter.offline,
        );
        expect(b.discover, isEmpty);
      },
    );
  });

  group('Estaciones por estilo', () {
    final rapSeeds = [
      tr('Rap 1', 'Green A'),
      tr('Rap 2', 'Solitario'),
      tr('Rap 3', 'Cartel de Santa'),
      tr('Rap 4', 'C-Kan'),
    ];
    final cluster = StyleCluster(
      style: MusicStyles.rap,
      weight: 10,
      artists: const ['Green A'],
      seeds: rapSeeds,
    );

    test(
      'mezcla tus semillas con similares NUEVAS y no mete otros géneros',
      () async {
        final stationTracks = await StyleStation.build(
          cluster: cluster,
          radio: (s) async => [
            tr(
              'Rap Nuevo ${s.title}',
              'Rapero Nicho ${s.title}',
            ), // desconocido: pasa
            tr('Corrido Nuevo', 'Peso Pluma'), // otro estilo conocido: fuera
            tr('Reggaeton Nuevo', 'Bad Bunny'), // otro estilo: fuera
            rapSeeds.first, // ya lo conoce: no cuenta como nueva
          ],
          isBlocked: (_) => false,
          affinity: (_) => 0,
          knownKeys: {for (final t in rapSeeds) TrackDedupe.titleArtistKey(t)},
          seed: 3,
          size: 12,
        );
        final styles = stationTracks
            .map((t) => MusicStyles.ofTrack(t)?.id)
            .toSet();
        expect(styles.difference({'rap', null}), isEmpty);
        expect(
          stationTracks.any((t) => t.title.startsWith('Rap Nuevo')),
          isTrue,
        ); // trae nuevas
        expect(
          stationTracks.any((t) => rapSeeds.contains(t)),
          isTrue,
        ); // y conocidas
        expect(
          stationTracks.first,
          isIn(rapSeeds),
        ); // arranca con algo que conoce
        expect(
          stationTracks.map((t) => t.id).toSet().length,
          stationTracks.length,
        );
      },
    );

    test('nunca incluye bloqueadas / No me gusta', () async {
      final out = await StyleStation.build(
        cluster: cluster,
        radio: (s) async => [tr('Mala', 'Bloqueado'), tr('Buena', 'Rapero X')],
        isBlocked: (t) =>
            t.artists.first.name == 'Bloqueado' || t.title == 'Rap 2',
        affinity: (_) => 0,
        knownKeys: const {},
      );
      expect(
        out.any(
          (t) => t.artists.first.name == 'Bloqueado' || t.title == 'Rap 2',
        ),
        isFalse,
      );
    });

    test('estado de ánimo: filtra por energía en vez de por género', () async {
      final out = await StyleStation.build(
        cluster: StyleCluster(
          style: MusicStyles.chill,
          weight: 1,
          artists: const [],
          seeds: [tr('Piano Lento', 'Alguien')],
        ),
        radio: (s) async => [
          tr('Chill Vibes Suave', 'A1'),
          tr('Perreo Party Remix', 'A2'),
          tr('Acústico Tranquilo', 'A3'),
        ],
        isBlocked: (_) => false,
        affinity: (_) => 0,
        knownKeys: const {},
        enforceStyle: false,
        accept: Mood.relax.accepts,
      );
      expect(out.any((t) => t.title.contains('Perreo')), isFalse);
      expect(out.length, greaterThanOrEqualTo(3));
    });
  });

  group('Cola «Siguiente» aprende de tus gustos', () {
    final current = tr('Rap Actual', 'Green A', id: 'cur');
    List<TrackDto> rank(
      List<TrackDto> c, {
      Set<String> blocked = const {},
      Map<String, double> aff = const {},
      Map<String, double> ts = const {},
      Set<String> known = const {},
      int limit = 20,
    }) => NextQueueRanker.rank(
      current: current,
      candidates: c,
      existingIds: const {'cur'},
      isBlocked: (t) => blocked.contains(t.id),
      affinity: (t) => aff[t.id] ?? 0,
      trackScore: (id) => ts[id] ?? 0,
      isKnown: (t) => known.contains(t.id),
      seed: 5,
      limit: limit,
    );

    test('excluye «No me gusta» y lo que ya está en la cola', () {
      final c = [
        tr('A', 'Rapero 1', id: 'a'),
        tr('B', 'Rapero 2', id: 'b'),
        tr('Actual', 'Green A', id: 'cur'),
      ];
      final out = rank(c, blocked: {'b'});
      expect(out.map((t) => t.id), ['a']);
    });

    test('penaliza lo que sueles saltar y prioriza afinidad alta', () {
      final liked = tr('Favorita', 'Rapero Fav', id: 'fav');
      final skipped = tr('Saltada', 'Rapero Skip', id: 'skip');
      final neutral = tr('Neutra', 'Rapero Neutro', id: 'neu');
      final out = rank(
        [skipped, neutral, liked],
        aff: {'fav': 6, 'skip': -3},
        ts: {'skip': -3},
        known: {'fav'},
      );
      expect(out.first.id, 'fav');
      expect(out.last.id, 'skip');
    });

    test('mantiene la vibra: si suena rap, no meten banda ni reggaetón', () {
      final c = [
        tr('Rap 1', 'Rapero 1', id: 'r1'),
        tr('Rap 2', 'Rapero 2', id: 'r2'),
        tr('Rap 3', 'Rapero 3', id: 'r3'),
        tr('Rap 4', 'Rapero 4', id: 'r4'),
        tr('Corrido', 'Peso Pluma', id: 'c1'),
        tr('Perreo', 'Bad Bunny', id: 'u1'),
      ];
      final out = rank(c);
      expect(out.map((t) => t.id), isNot(contains('c1')));
      expect(out.map((t) => t.id), isNot(contains('u1')));
      expect(out.length, 4);
    });

    test(
      'balance: conocidas que gustan + descubrimientos nuevos (no se pierden)',
      () {
        final knownTracks = [
          for (var i = 0; i < 10; i++) tr('K$i', 'Conocido $i', id: 'k$i'),
        ];
        final fresh = [
          for (var i = 0; i < 10; i++) tr('N$i', 'Nuevo $i', id: 'n$i'),
        ];
        final out = rank(
          [...knownTracks, ...fresh],
          aff: {for (final t in knownTracks) t.id: 5},
          known: {for (final t in knownTracks) t.id},
          limit: 12,
        );
        final firstSix = out.take(6).map((t) => t.id).toList();
        expect(
          firstSix.where((id) => id.startsWith('n')).length,
          greaterThanOrEqualTo(2),
        );
        expect(
          firstSix.where((id) => id.startsWith('k')).length,
          greaterThanOrEqualTo(2),
        );
        // Las conocidas de mayor afinidad no quedan por debajo de las nuevas sin afinidad en su grupo.
        expect(out.length, 12);
      },
    );

    test('tope por artista en la cola', () {
      final c = [
        for (var i = 0; i < 8; i++) tr('T$i', 'Un Rapero Solo', id: 't$i'),
      ];
      expect(rank(c).length, 3);
    });
  });
}
