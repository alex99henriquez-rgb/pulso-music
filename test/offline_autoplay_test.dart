import 'package:apple_ytm/dao/music_styles.dart';
import 'package:apple_ytm/dao/next_queue_ranker.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto tr(String id, String title, String artist) => TrackDto(
  id: id,
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
);

/// 40 descargadas: 4 artistas de rap, 4 de regional y 4 sin estilo conocido.
List<TrackDto> downloads() {
  final rap = ['Green A', 'Solitario', 'Kendrick Lamar', 'Residente'];
  final reg = ['Peso Pluma', 'Junior H', 'Natanael Cano', 'Xavi'];
  final other = ['Artista X', 'Artista Y', 'Artista Z', 'Artista W'];
  final out = <TrackDto>[];
  var n = 0;
  for (final group in [rap, reg, other]) {
    for (final a in group) {
      for (var i = 0; i < 3; i++) {
        out.add(tr('dl${n++}', 'Canción $a $i', a));
      }
    }
  }
  return out;
}

Future<List<TrackDto>> run({
  required List<TrackDto> pool,
  required List<TrackDto> queue,
  required int index,
  Future<List<TrackDto>> Function()? online,
  Set<String> disliked = const {},
  Map<String, double> scores = const {},
  int seed = 1,
  Duration timeout = const Duration(seconds: 5),
}) => NextQueueRanker.autoplayBatch(
  current: queue[index],
  fetchOnline: online ?? () async => throw Exception('sin internet'),
  offlinePool: () => pool,
  queue: queue,
  currentIndex: index,
  isBlocked: (t) => disliked.contains(t.id),
  affinity: (t) => scores[t.id] ?? 0,
  trackScore: (id) => scores[id] ?? 0,
  isKnown: (_) => true,
  seed: seed,
  onlineTimeout: timeout,
);

void main() {
  group('Autoplay ∞ sin conexión: sigue con descargadas y locales', () {
    test('sin internet (el fetcher falla) agrega 10–15 descargadas sin repetir la cola', () async {
      final pool = downloads();
      final queue = pool.take(6).toList(); // ya sonando / en cola
      for (var seed = 1; seed < 15; seed++) {
        final batch = await run(pool: pool, queue: queue, index: 5, seed: seed);
        expect(batch.length, inInclusiveRange(10, 15));
        final ids = batch.map((t) => t.id).toList();
        expect(ids.toSet().length, ids.length, reason: 'sin duplicados');
        for (final t in batch) {
          expect(queue.map((q) => q.id), isNot(contains(t.id)));
        }
      }
    });

    test('con la radio online vacía también cae a descargadas', () async {
      final pool = downloads();
      final queue = [pool.first];
      final batch = await run(
        pool: pool,
        queue: queue,
        index: 0,
        online: () async => const [],
      );
      expect(batch, isNotEmpty);
      expect(batch.every((t) => pool.any((p) => p.id == t.id)), isTrue);
    });

    test('si la red se cuelga, corta por tiempo y usa descargadas', () async {
      final pool = downloads();
      final batch = await run(
        pool: pool,
        queue: [pool.first],
        index: 0,
        online: () => Future<List<TrackDto>>.delayed(
          const Duration(seconds: 30),
          () => [tr('yt1', 'Online', 'Alguien')],
        ),
        timeout: const Duration(milliseconds: 50),
      );
      expect(batch, isNotEmpty);
      expect(batch.any((t) => t.id == 'yt1'), isFalse);
    });

    test('con internet usa la radio y no toca las descargadas', () async {
      final pool = downloads();
      final online = [
        for (var i = 0; i < 8; i++) tr('yt$i', 'Rap $i', 'Cantante $i'),
      ];
      final batch = await run(
        pool: pool,
        queue: [pool.first],
        index: 0,
        online: () async => online,
      );
      expect(batch, isNotEmpty);
      expect(batch.every((t) => t.id.startsWith('yt')), isTrue);
    });

    test('respeta «No me gusta» (también al reciclar)', () async {
      final pool = downloads();
      final disliked = {for (final t in pool.take(20)) t.id}..remove('dl0');
      final queue = [pool.first];
      final batch = await run(
        pool: pool,
        queue: queue,
        index: 0,
        disliked: disliked,
      );
      expect(batch, isNotEmpty);
      for (final t in batch) {
        expect(disliked, isNot(contains(t.id)));
      }
      // Artista bloqueado completo: ninguna de sus canciones.
      final blocked = {
        for (final t in pool.where((t) => t.artistLine == 'Green A')) t.id,
      };
      final b2 = await run(
        pool: pool,
        queue: queue,
        index: 0,
        disliked: blocked,
      );
      for (final t in b2) {
        expect(blocked, isNot(contains(t.id)));
      }
    });

    test(
      'mantiene la vibra: desde rap sigue con rap si hay descargado',
      () async {
        final pool = downloads();
        final current = pool.first; // Green A (rap)
        for (var seed = 1; seed < 10; seed++) {
          final batch = await run(
            pool: pool,
            queue: [current],
            index: 0,
            seed: seed,
          );
          for (final t in batch) {
            final st = MusicStyles.ofTrack(t);
            expect(st == null || st.id == 'rap', isTrue, reason: t.artistLine);
          }
        }
      },
    );

    test('tope por artista en el lote', () async {
      final pool = downloads();
      final batch = await run(pool: pool, queue: [pool[12]], index: 0);
      final count = <String, int>{};
      for (final t in batch) {
        count[t.artistLine] = (count[t.artistLine] ?? 0) + 1;
      }
      expect(count.values.every((c) => c <= 3), isTrue);
    });

    test('la afinidad aprendida manda: sube las que más escuchas', () async {
      final pool = downloads();
      final scores = {'dl1': 8.0, 'dl2': 8.0};
      var hits = 0;
      for (var seed = 1; seed < 20; seed++) {
        final batch = await run(
          pool: pool,
          queue: [pool.first],
          index: 0,
          scores: scores,
          seed: seed,
        );
        if (batch.take(4).any((t) => scores.containsKey(t.id))) hits++;
      }
      expect(hits, greaterThan(15));
    });

    test('ya recorrió todas las descargadas: recicla las más antiguas sin las últimas 20', () async {
      final pool = downloads(); // 36
      // Todas sonaron ya, en orden; vamos por la última.
      final queue = List<TrackDto>.of(pool);
      final batch = await run(pool: pool, queue: queue, index: pool.length - 1);
      expect(batch, isNotEmpty);
      final last20 = queue.sublist(queue.length - 20).map((t) => t.id).toSet();
      for (final t in batch) {
        expect(
          last20,
          isNot(contains(t.id)),
          reason: 'no recicla las últimas 20',
        );
      }
      expect(batch.length, inInclusiveRange(10, 15));
    });

    test('con muy pocas descargadas nunca se queda vacía', () async {
      final pool = downloads().take(3).toList();
      final queue = List<TrackDto>.of(pool);
      final batch = await run(pool: pool, queue: queue, index: 2);
      expect(batch, isNotEmpty);
      expect(
        batch.any((t) => t.id == queue[2].id),
        isFalse,
        reason: 'no repite la actual',
      );
    });

    test('sin descargadas ni locales devuelve vacío (no inventa)', () async {
      final batch = await run(
        pool: const [],
        queue: [tr('a', 'A', 'B')],
        index: 0,
      );
      expect(batch, isEmpty);
    });

    test('un fallo al leer el pool offline no rompe el autoplay', () async {
      final batch = await NextQueueRanker.autoplayBatch(
        current: tr('a', 'A', 'B'),
        fetchOnline: () async => throw Exception('x'),
        offlinePool: () => throw StateError('disco'),
        queue: [tr('a', 'A', 'B')],
        currentIndex: 0,
        isBlocked: (_) => false,
        affinity: (_) => 0,
        trackScore: (_) => 0,
        isKnown: (_) => true,
      );
      expect(batch, isEmpty);
    });
  });
}
