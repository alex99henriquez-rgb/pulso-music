import 'dart:async';
import 'dart:io';

import 'package:apple_ytm/app/app_version.dart';
import 'package:apple_ytm/dao/infinite_queue.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto _t(String id, String title, String artist) => TrackDto(
  id: id,
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
);

/// La cola exacta de la captura de Alex (5 canciones, suena la #5).
List<TrackDto> _alexQueue() => [
  _t('a1', 'Si Fuera Mujer', 'Sargentorap'),
  _t('a2', 'Danzar Kuduro', 'Don Omar'),
  _t('a3', 'Triple Lavada', 'Esau Ortiz'),
  _t('a4', 'Ángel', 'Elefante'),
  _t('a5', 'Volvere A Amar', 'Valentín Elizalde'),
];

List<TrackDto> _batch(String p, int n) => [
  for (var i = 0; i < n; i++)
    _t('${p}${i}', 'Canción ${p}${i}', 'Artista ${p}'),
];

void main() {
  test('versión 1.0.15 (26) o posterior', () {
    expect(kPulsoVersionCode, greaterThanOrEqualTo(26));
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: $kPulsoVersion+$kPulsoVersionCode'),
    );
  });

  group('∞ · relleno proactivo', () {
    test('con 3 o menos por delante pide más; con más de 3 no', () {
      expect(
        InfiniteQueueFiller.needsRefill(
          queueLength: 5,
          currentIndex: 4,
          autoplay: true,
        ),
        isTrue,
      );
      expect(
        InfiniteQueueFiller.needsRefill(
          queueLength: 5,
          currentIndex: 1,
          autoplay: true,
        ),
        isTrue,
      ); // quedan 3
      expect(
        InfiniteQueueFiller.needsRefill(
          queueLength: 10,
          currentIndex: 1,
          autoplay: true,
        ),
        isFalse,
      );
      expect(
        InfiniteQueueFiller.needsRefill(
          queueLength: 5,
          currentIndex: 4,
          autoplay: false,
        ),
        isFalse,
      );
      expect(
        InfiniteQueueFiller.needsRefill(
          queueLength: 5,
          currentIndex: 4,
          autoplay: true,
          repeatOne: true,
        ),
        isFalse,
      );
      // Al empezar una lista corta también.
      expect(
        InfiniteQueueFiller.needsRefill(
          queueLength: 2,
          currentIndex: 0,
          autoplay: true,
        ),
        isTrue,
      );
    });

    test('escenario de Alex: en la última de 5 con ∞ agrega varias (≥5 visibles) sin duplicar', () async {
      final q = _alexQueue();
      final f = InfiniteQueueFiller(
        stages: [
          RefillStage('radio', (seed, ex) async {
            expect(seed.title, 'Volvere A Amar');
            return [
              ...q.take(3),
              ..._batch('r', 12),
            ]; // trae repetidas de la cola
          }),
        ],
      );
      final fresh = await f.refill(queue: q, currentIndex: 4);
      expect(fresh.length, greaterThanOrEqualTo(5));
      expect(
        fresh.map((t) => t.id).toSet().intersection(q.map((t) => t.id).toSet()),
        isEmpty,
      );
      expect(fresh.map((t) => t.id).toSet().length, fresh.length);
      expect(f.lastStage, 'radio');
      expect(f.inFlight, isFalse);
    });

    test(
      'peticiones simultáneas comparten una sola (no se spamea la red)',
      () async {
        var calls = 0;
        final gate = Completer<void>();
        final f = InfiniteQueueFiller(
          stages: [
            RefillStage('radio', (s, e) async {
              calls++;
              await gate.future;
              return _batch('r', 8);
            }),
          ],
        );
        final a = f.refill(queue: _alexQueue(), currentIndex: 4);
        final b = f.refill(queue: _alexQueue(), currentIndex: 4);
        expect(f.inFlight, isTrue);
        gate.complete();
        expect(await a, same(await b));
        expect(calls, 1);
        expect(f.inFlight, isFalse);
      },
    );
  });

  group('∞ · cascada de respaldos', () {
    test('Similares vacío / con error / todo duplicado → búsqueda → gustos → rotación', () async {
      final q = _alexQueue();
      final order = <String>[];
      final f = InfiniteQueueFiller(
        stages: [
          RefillStage('radio', (s, e) async {
            order.add('radio');
            return q; // todo duplicado
          }),
          RefillStage('radio-cola', (s, e) async {
            order.add('radio-cola');
            throw const SocketException('sin red');
          }),
          RefillStage('busqueda', (s, e) async {
            order.add('busqueda');
            return const [];
          }),
          RefillStage('gustos', (s, e) async {
            order.add('gustos');
            return _batch('g', 2);
          }),
          RefillStage('rotacion', (s, e) async {
            order.add('rotacion');
            return [...q, ..._batch('o', 10)];
          }, allowQueueRepeats: true),
        ],
      );
      final fresh = await f.refill(queue: q, currentIndex: 4);
      expect(order, ['radio', 'radio-cola', 'busqueda', 'gustos', 'rotacion']);
      expect(fresh.take(2).map((t) => t.id), ['g0', 'g1']);
      expect(fresh.length, greaterThanOrEqualTo(5));
      // La rotación nunca repite la actual ni las recién escuchadas.
      expect(
        fresh.any(
          (t) => t.id == 'a5' || t.id == 'a4' || t.id == 'a3' || t.id == 'a2',
        ),
        isFalse,
      );
      expect(f.lastStage, 'rotacion');
    });

    test('sin internet y sin nada nuevo: rota canciones viejas de la cola, nunca la actual', () async {
      final q = [..._batch('h', 6), ..._alexQueue()];
      final f = InfiniteQueueFiller(
        stages: [
          RefillStage('radio', (s, e) async => throw TimeoutException('x')),
          RefillStage(
            'rotacion',
            (s, e) async => List.of(q),
            allowQueueRepeats: true,
          ),
        ],
      );
      final fresh = await f.refill(queue: q, currentIndex: q.length - 1);
      expect(fresh, isNotEmpty);
      expect(fresh.any((t) => t.id == 'a5'), isFalse);
      expect(fresh.every((t) => t.id.startsWith('h') || t.id == 'a1'), isTrue);
    });

    test(
      'una fuente que nunca responde expira y pasa a la siguiente',
      () async {
        final f = InfiniteQueueFiller(
          stageTimeout: const Duration(milliseconds: 50),
          stages: [
            RefillStage('radio', (s, e) => Completer<List<TrackDto>>().future),
            RefillStage('gustos', (s, e) async => _batch('g', 6)),
          ],
        );
        final fresh = await f.refill(queue: _alexQueue(), currentIndex: 4);
        expect(fresh.length, 6);
        expect(f.inFlight, isFalse);
      },
    );
  });

  group('∞ · «Siguiente» y fin de pista en la última canción', () {
    test('next()/skipToNext en la #5 de 5 con ∞: rellena y avanza a una canción nueva', () async {
      final q = _alexQueue();
      final f = InfiniteQueueFiller(
        stages: [RefillStage('radio', (s, e) async => _batch('r', 10))],
      );
      final idx = await f.advance(queue: q, currentIndex: 4, autoplay: true);
      expect(idx, 5);
      expect(q[5].id, 'r0');
      expect(q.length, greaterThan(5));
    });

    test(
      'fin de pista mientras ya había un relleno en curso: espera ese y avanza',
      () async {
        final q = _alexQueue();
        final gate = Completer<void>();
        final f = InfiniteQueueFiller(
          stages: [
            RefillStage('radio', (s, e) async {
              await gate.future;
              return _batch('r', 8);
            }),
          ],
        );
        unawaited(f.refill(queue: q, currentIndex: 4)); // proactivo en curso
        final next = f.advance(queue: q, currentIndex: 4, autoplay: true);
        gate.complete();
        expect(await next, 5);
      },
    );

    test('si el relleno en curso llegó vacío, «Siguiente» intenta otra vez y avanza', () async {
      final q = _alexQueue();
      var n = 0;
      final gate = Completer<void>();
      final f = InfiniteQueueFiller(
        stages: [
          RefillStage('radio', (s, e) async {
            n++;
            if (n == 1) {
              await gate.future;
              return const [];
            }
            return _batch('r', 5);
          }),
        ],
      );
      unawaited(f.refill(queue: q, currentIndex: 4));
      final next = f.advance(queue: q, currentIndex: 4, autoplay: true);
      gate.complete();
      expect(await next, 5);
      expect(n, 2);
    });

    test('sin ∞ o con «repetir una» no inventa canciones', () async {
      final f = InfiniteQueueFiller(
        stages: [RefillStage('radio', (s, e) async => _batch('r', 5))],
      );
      expect(
        await f.advance(queue: _alexQueue(), currentIndex: 4, autoplay: false),
        isNull,
      );
      expect(
        await f.advance(
          queue: _alexQueue(),
          currentIndex: 4,
          autoplay: true,
          repeatOne: true,
        ),
        isNull,
      );
      expect(
        await f.advance(queue: _alexQueue(), currentIndex: 2, autoplay: false),
        3,
      );
    });
  });

  group('∞ · el indicador de carga nunca queda colgado', () {
    test('error en todas las fuentes: se limpia, entra en backoff corto y «Siguiente» fuerza reintento', () async {
      var now = DateTime(2026, 12, 13, 9);
      var fail = true;
      var calls = 0;
      final f = InfiniteQueueFiller(
        clock: () => now,
        stages: [
          RefillStage('radio', (s, e) async {
            calls++;
            if (fail) throw StateError('getRelated falló');
            return _batch('r', 6);
          }),
        ],
      );
      expect(await f.refill(queue: _alexQueue(), currentIndex: 4), isEmpty);
      expect(f.inFlight, isFalse);
      expect(f.failures, 1);
      expect(f.inBackoff(), isTrue);
      // Proactivo durante el backoff: no spamea.
      expect(await f.refill(queue: _alexQueue(), currentIndex: 4), isEmpty);
      expect(calls, 1);
      fail = false;
      // «Siguiente» fuerza aunque esté en backoff.
      expect(
        await f.advance(queue: _alexQueue(), currentIndex: 4, autoplay: true),
        5,
      );
      expect(calls, 2);
      expect(f.inBackoff(), isFalse);
      // Pasado el backoff, el proactivo vuelve a intentar.
      fail = true;
      await f.refill(queue: _alexQueue(), currentIndex: 4);
      now = now.add(const Duration(seconds: 7));
      expect(f.inBackoff(), isFalse);
    });

    test('timeout total: el flag se limpia', () async {
      final f = InfiniteQueueFiller(
        stageTimeout: const Duration(milliseconds: 30),
        stages: [
          RefillStage('radio', (s, e) => Completer<List<TrackDto>>().future),
        ],
      );
      expect(await f.refill(queue: _alexQueue(), currentIndex: 4), isEmpty);
      expect(f.inFlight, isFalse);
    });
  });

  group('Integración con el reproductor (código)', () {
    final src = File('lib/controller/player_controller.dart')
        .readAsStringSync();

    test(
      'skipNext rellena con ∞ sin exigir modo radio ni estar sin internet',
      () {
        expect(src, contains('_filler.advance('));
        expect(src.contains('(_radioMode || await _isOffline())'), isFalse);
      },
    );

    test('fin de pista con ∞ siempre avanza', () {
      expect(src.contains('(_radioMode && _autoplayRadio) ||'), isFalse);
      expect(src, contains('_autoplayRadio) {\n      _autoAdvance = true;'));
    });

    test('revisión proactiva en cada cambio (incluye cola adaptable) y cascada de 5 fuentes', () {
      expect(src, contains('void notifyListeners()'));
      expect(src, contains('_scheduleRefill();'));
      for (final s in [
        "'radio'",
        "'radio-cola'",
        "'busqueda'",
        "'gustos'",
        "'rotacion'",
      ]) {
        expect(src, contains('RefillStage(${s}'));
      }
    });
  });
}
