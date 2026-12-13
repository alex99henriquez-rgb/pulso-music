import 'dart:math' as math;

import '../dto/track_dto.dart';
import 'track_dedupe.dart';

/// v1.0.13 · Las 4 señales reales con las que se reacomoda la cola viva.
enum QueueSignalKind {
  /// Escuchada completa (≥ 85 %) o repetida: refuerza esa dirección.
  complete,

  /// Escucha parcial (25 %–70 %): no es rechazo, pero ese ritmo ya cumplió.
  partial,

  /// Salto rápido (< 20 %): fuera lo muy parecido, otra línea al frente.
  quickSkip,

  /// Salto de algo que SÍ le gusta: protege el gusto global y reorienta
  /// solo esta sesión hacia otro ánimo / subestilo.
  contextualSkip,
}

class QueueSignal {
  final TrackDto track;
  final QueueSignalKind kind;
  const QueueSignal(this.track, this.kind);

  static const double completeAt = 0.85;
  static const double partialFrom = 0.25;
  static const double partialTo = 0.70;
  static const double quickSkipBelow = 0.20;

  /// Clasifica una escucha. Devuelve null en las zonas neutras (20–25 % y
  /// 70–85 %): ahí la cola no se mueve. [loved] = ya le gustaba (Me gusta o
  /// afinidad alta) → un salto es contextual, no rechazo.
  static QueueSignalKind? classify(
    double fraction, {
    bool repeated = false,
    bool loved = false,
  }) {
    if (repeated || fraction >= completeAt) return QueueSignalKind.complete;
    if (fraction < quickSkipBelow) {
      return loved ? QueueSignalKind.contextualSkip : QueueSignalKind.quickSkip;
    }
    if (fraction >= partialFrom && fraction <= partialTo) {
      return QueueSignalKind.partial;
    }
    return null;
  }
}

/// Resultado de reacomodar la cola que viene (sin la canción que suena).
class AdaptiveQueueResult {
  final List<TrackDto> upcoming;
  final bool changed;
  final Set<String> removedIds;
  final String? note;
  const AdaptiveQueueResult(
    this.upcoming, {
    this.changed = false,
    this.removedIds = const {},
    this.note,
  });
}

/// Rasgos de una canción que el motor necesita (inyectados: sin red ni
/// plugins, 100 % testeable).
class QueueFeatures {
  /// Afinidad aprendida del usuario con la canción (puede ser negativa).
  final double Function(TrackDto) score;

  /// Energía estimada 0..1.
  final double Function(TrackDto) energy;

  /// Estilo / subestilo (id) o null si no se sabe.
  final String? Function(TrackDto) styleOf;

  /// Nunca conocida por el usuario (para «algo más fresco»).
  final bool Function(TrackDto)? isFresh;

  const QueueFeatures({
    required this.score,
    required this.energy,
    required this.styleOf,
    this.isFresh,
  });
}

/// v1.0.13 · Cola visible viva y adaptable.
///
/// * Ventana estable: las próximas [stableCount] canciones después de la
///   actual no se tocan (la pre-carga y la pantalla del carro no brincan).
/// * Cola viva: de la #3 en adelante se recalcula con cada señal.
/// * Fijadas por el usuario: lo que tocó, agregó («A continuación») o
///   reordenó a mano queda en su lugar exacto y nunca se borra.
///
/// Guarda memoria de la SESIÓN (artistas reforzados, estilos que ya
/// cumplieron, estilos a evitar por saltos contextuales); el gusto global
/// vive en TasteSignals y aquí no se modifica.
class AdaptiveQueueEngine {
  AdaptiveQueueEngine({this.stableCount = 2});

  final int stableCount;

  final Map<String, double> _artistBoost = {};
  final Map<String, double> _styleBoost = {};
  final Set<String> _sessionAvoidStyles = {};
  double? _energyDrift;
  int adjustments = 0;

  static String artistKey(TrackDto t) =>
      t.artists.isEmpty ? '' : TrackDedupe.normalize(t.artists.first.name);

  Set<String> get sessionAvoidStyles => Set.unmodifiable(_sessionAvoidStyles);

  void reset() {
    _artistBoost.clear();
    _styleBoost.clear();
    _sessionAvoidStyles.clear();
    _energyDrift = null;
    adjustments = 0;
  }

  /// ¿Son «muy parecidas»? Mismo artista, o mismo estilo con energía casi
  /// igual (misma vibra).
  static bool similar(TrackDto a, TrackDto b, QueueFeatures f) {
    final ka = artistKey(a);
    if (ka.isNotEmpty && ka == artistKey(b)) return true;
    final sa = f.styleOf(a);
    if (sa == null || sa != f.styleOf(b)) return false;
    return (f.energy(a) - f.energy(b)).abs() <= 0.12;
  }

  /// Reacomoda [upcoming] (lo que viene después de la canción actual).
  AdaptiveQueueResult adapt(
    List<TrackDto> upcoming,
    QueueSignal signal, {
    required QueueFeatures features,
    Set<String> pinnedIds = const {},
    int minLive = 3,
  }) {
    final f = features;
    final src = signal.track;
    final srcArtist = artistKey(src);
    final srcStyle = f.styleOf(src);
    final srcEnergy = f.energy(src);

    // 1) Memoria de sesión.
    switch (signal.kind) {
      case QueueSignalKind.complete:
        if (srcArtist.isNotEmpty) {
          _artistBoost[srcArtist] = (_artistBoost[srcArtist] ?? 0) + 1.0;
        }
        if (srcStyle != null) {
          _styleBoost[srcStyle] = (_styleBoost[srcStyle] ?? 0) + 0.8;
          _sessionAvoidStyles.remove(srcStyle);
        }
        _energyDrift = srcEnergy;
      case QueueSignalKind.partial:
        if (srcStyle != null) {
          _styleBoost[srcStyle] = (_styleBoost[srcStyle] ?? 0) - 0.4;
        }
        _energyDrift = null;
      case QueueSignalKind.quickSkip:
        if (srcArtist.isNotEmpty) {
          _artistBoost[srcArtist] = (_artistBoost[srcArtist] ?? 0) - 1.5;
        }
        if (srcStyle != null) {
          _styleBoost[srcStyle] = (_styleBoost[srcStyle] ?? 0) - 0.6;
        }
        _energyDrift = null;
      case QueueSignalKind.contextualSkip:
        if (srcStyle != null) _sessionAvoidStyles.add(srcStyle);
        _energyDrift = null;
    }

    final stable = math.min(stableCount, upcoming.length);
    final head = upcoming.sublist(0, stable);
    final tail = upcoming.sublist(stable);
    if (tail.isEmpty) return AdaptiveQueueResult(List.of(upcoming));

    // Fijadas: conservan su posición exacta dentro de la cola viva.
    final pinnedAt = <int, TrackDto>{};
    final live = <(TrackDto, int)>[];
    for (var i = 0; i < tail.length; i++) {
      final t = tail[i];
      if (pinnedIds.contains(t.id)) {
        pinnedAt[i] = t;
      } else {
        live.add((t, i));
      }
    }

    // 2) Salto rápido: fuera lo muy parecido (sin vaciar la cola).
    final removed = <String>{};
    if (signal.kind == QueueSignalKind.quickSkip) {
      final keep = <(TrackDto, int)>[];
      final drop = <(TrackDto, int)>[];
      for (final c in live) {
        (similar(c.$1, src, f) ? drop : keep).add(c);
      }
      // Si quitarlo todo deja la cola casi vacía, conserva las mejores.
      while (keep.length < minLive && drop.isNotEmpty) {
        drop.sort((a, b) => f.score(b.$1).compareTo(f.score(a.$1)));
        keep.add(drop.removeAt(0));
      }
      for (final d in drop) {
        removed.add(d.$1.id);
      }
      live
        ..clear()
        ..addAll(keep);
    }

    // 3) Puntaje de cada canción viva.
    double rank((TrackDto, int) c) {
      final t = c.$1;
      final a = artistKey(t);
      final st = f.styleOf(t);
      final e = f.energy(t);
      // Orden original como prior suave (no reacomoda por capricho).
      var s = -c.$2 * 0.12 + f.score(t) * 0.25;
      s += (_artistBoost[a] ?? 0) * 0.6;
      if (st != null) s += (_styleBoost[st] ?? 0) * 0.6;
      if (st != null && _sessionAvoidStyles.contains(st)) s -= 2.5;
      switch (signal.kind) {
        case QueueSignalKind.complete:
          if (a.isNotEmpty && a == srcArtist) s += 0.8;
          if (st != null && st == srcStyle) s += 1.2;
          s += (1 - (e - srcEnergy).abs()) * 1.0;
        case QueueSignalKind.partial:
          if (a.isNotEmpty && a == srcArtist) s -= 0.6;
          if (st != null && st == srcStyle) s -= 0.5;
          s += (e - srcEnergy).abs() * 0.8; // gira hacia otro ritmo
          if (f.isFresh?.call(t) ?? false) s += 0.7;
        case QueueSignalKind.quickSkip:
          // Otra línea aprendida: distinto estilo / energía y buen gusto.
          if (st != null && st != srcStyle) s += 0.9;
          s += (e - srcEnergy).abs() * 1.2;
          s += f.score(t) * 0.25;
        case QueueSignalKind.contextualSkip:
          if (st != null && st == srcStyle) s -= 1.5;
          s += (e - srcEnergy).abs() * 1.0;
      }
      if (_energyDrift != null && signal.kind != QueueSignalKind.complete) {
        s += (1 - (e - _energyDrift!).abs()) * 0.2;
      }
      return s;
    }

    final scored = <(TrackDto, int), double>{for (final c in live) c: rank(c)};
    final ordered = live.toList()
      ..sort((x, y) {
        final d = scored[y]!.compareTo(scored[x]!);
        return d != 0 ? d : x.$2.compareTo(y.$2);
      });

    // 4) Reconstruye la cola viva respetando las fijadas.
    final newTail = <TrackDto>[];
    var it = 0;
    final total = ordered.length + pinnedAt.length;
    final placed = <int>{};
    for (var i = 0; i < total; i++) {
      final p = pinnedAt[i];
      if (p != null) {
        newTail.add(p);
        placed.add(i);
      } else if (it < ordered.length) {
        newTail.add(ordered[it++].$1);
      }
    }
    // Fijadas cuyo índice quedó más allá (porque se quitaron canciones).
    final lateKeys = pinnedAt.keys.where((k) => !placed.contains(k)).toList()
      ..sort();
    for (final k in lateKeys) {
      newTail.add(pinnedAt[k]!);
    }

    final next = [...head, ...newTail];
    var changed = next.length != upcoming.length;
    if (!changed) {
      for (var i = 0; i < next.length; i++) {
        if (next[i].id != upcoming[i].id) {
          changed = true;
          break;
        }
      }
    }
    if (changed) adjustments++;
    return AdaptiveQueueResult(
      next,
      changed: changed,
      removedIds: removed,
      note: changed ? noteFor(signal.kind) : null,
    );
  }

  static String noteFor(QueueSignalKind k) => switch (k) {
    QueueSignalKind.complete => 'Cola ajustada según lo que acabas de escuchar',
    QueueSignalKind.partial => 'Cola ajustada: algo más fresco para seguir',
    QueueSignalKind.quickSkip =>
      'Cola ajustada: quité lo parecido a lo que saltaste',
    QueueSignalKind.contextualSkip =>
      'Cola ajustada a otro ánimo para esta sesión',
  };
}
