import 'dart:async';

import '../dto/track_dto.dart';

/// Una fuente de canciones para la cola infinita (∞).
class RefillStage {
  final String name;

  /// Recibe la canción semilla y los ids que NO se deben repetir.
  final Future<List<TrackDto>> Function(TrackDto seed, Set<String> exclude)
  fetch;

  /// Último recurso: puede repetir canciones viejas de la cola (nunca la
  /// actual ni las últimas [InfiniteQueueFiller.recentGuard]).
  final bool allowQueueRepeats;

  const RefillStage(this.name, this.fetch, {this.allowQueueRepeats = false});
}

/// v1.0.15 · Relleno de la cola infinita (∞) que nunca deja la cola vacía.
///
/// Antes (hasta v1.0.14) el ∞ solo rellenaba en «modo radio» (al tocar UNA
/// canción suelta) o sin internet: al reproducir una lista o bloque de varias
/// canciones con internet, al llegar a la última no se pedía nada y la
/// reproducción se quedaba trabada. Además, si «Siguiente» llegaba mientras
/// ya había una petición en curso, no la esperaba y no avanzaba.
///
/// * [needsRefill]: quedan [minAhead] o menos canciones por delante.
/// * [refill]: una sola petición a la vez (las demás esperan la misma), con
///   timeout por fuente, cascada de fuentes, sin duplicados y con backoff
///   corto tras un fallo (salvo force, p. ej. al tocar «Siguiente»).
/// * El indicador de carga siempre se limpia en el finally.
class InfiniteQueueFiller {
  final List<RefillStage> stages;
  final int minAhead;
  final int target;
  final int recentGuard;
  final Duration stageTimeout;
  final Duration backoff;
  final DateTime Function() _now;

  InfiniteQueueFiller({
    required this.stages,
    this.minAhead = 3,
    this.target = 8,
    this.recentGuard = 4,
    this.stageTimeout = const Duration(seconds: 10),
    this.backoff = const Duration(seconds: 6),
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  Future<List<TrackDto>>? _inFlight;
  DateTime? _failedAt;
  String? _lastStage;
  int _failures = 0;

  bool get inFlight => _inFlight != null;
  String? get lastStage => _lastStage;
  int get failures => _failures;

  static int ahead(int queueLength, int currentIndex) =>
      currentIndex < 0 ? queueLength : queueLength - 1 - currentIndex;

  /// ¿Hay que rellenar? (∞ activo, sin «repetir una», pocas por delante).
  static bool needsRefill({
    required int queueLength,
    required int currentIndex,
    required bool autoplay,
    bool repeatOne = false,
    int minAhead = 3,
  }) {
    if (!autoplay || repeatOne || queueLength == 0) return false;
    return ahead(queueLength, currentIndex) <= minAhead;
  }

  bool inBackoff() {
    final f = _failedAt;
    return f != null && _now().difference(f) < backoff;
  }

  /// Canciones nuevas para agregar al final (no modifica [queue]).
  Future<List<TrackDto>> refill({
    required List<TrackDto> queue,
    required int currentIndex,
    bool force = false,
  }) {
    final running = _inFlight;
    if (running != null) return running;
    if (!force && inBackoff()) return Future.value(const []);
    if (queue.isEmpty) return Future.value(const []);
    final idx = currentIndex.clamp(0, queue.length - 1);
    final snapshot = List<TrackDto>.unmodifiable(queue);
    final f = _run(snapshot, idx);
    _inFlight = f;
    return f;
  }

  Future<List<TrackDto>> _run(List<TrackDto> queue, int idx) async {
    // Deja que refill() registre la petición antes de empezar.
    await Future<void>.value();
    try {
      final seed = queue[idx];
      final inQueue = {for (final t in queue) t.id};
      final want = (target - ahead(queue.length, idx)).clamp(1, target);
      final out = <TrackDto>[];
      final taken = <String>{};
      for (final stage in stages) {
        if (out.length >= want) break;
        final Set<String> exclude;
        if (stage.allowQueueRepeats) {
          final from = (queue.length - recentGuard).clamp(0, queue.length);
          exclude = {
            seed.id,
            for (final t in queue.sublist(from)) t.id,
            ...taken,
          };
        } else {
          exclude = {...inQueue, ...taken};
        }
        List<TrackDto> got;
        try {
          got = await stage.fetch(seed, exclude).timeout(stageTimeout);
        } catch (_) {
          got = const [];
        }
        var added = 0;
        for (final t in got) {
          if (out.length >= want) break;
          if (t.id.isEmpty || exclude.contains(t.id) || !taken.add(t.id))
            continue;
          out.add(t);
          added++;
        }
        if (added > 0) _lastStage = stage.name;
      }
      if (out.isEmpty) {
        _failures++;
        _failedAt = _now();
      } else {
        _failedAt = null;
      }
      return out;
    } catch (_) {
      _failures++;
      _failedAt = _now();
      return const [];
    } finally {
      _inFlight = null;
    }
  }

  /// «Siguiente» / fin de pista con ∞: si no hay siguiente, rellena YA
  /// (esperando la petición en curso si la hay) y agrega a [queue].
  /// Devuelve el índice al que avanzar, o null si no hay a dónde.
  Future<int?> advance({
    required List<TrackDto> queue,
    required int currentIndex,
    required bool autoplay,
    bool repeatOne = false,
  }) async {
    if (queue.isEmpty) return null;
    if (currentIndex + 1 < queue.length) return currentIndex + 1;
    if (!autoplay || repeatOne) return null;
    final wasRunning = inFlight;
    var fresh = await refill(
      queue: queue,
      currentIndex: currentIndex,
      force: true,
    );
    // Si solo esperamos una petición vieja que llegó vacía, se intenta otra.
    if (fresh.isEmpty && wasRunning) {
      fresh = await refill(
        queue: queue,
        currentIndex: currentIndex,
        force: true,
      );
    }
    final current = queue[currentIndex].id;
    final have = {for (final t in queue.sublist(currentIndex)) t.id};
    for (final t in fresh) {
      if (t.id != current && have.add(t.id)) queue.add(t);
    }
    return currentIndex + 1 < queue.length ? currentIndex + 1 : null;
  }
}
