import 'dart:math' as math;
import 'dart:ui' show Color;

import '../dto/track_dto.dart';
import 'dj_modes.dart';
import 'music_styles.dart';
import 'track_dedupe.dart';

/// v1.0.7 · DJ Pulso por sets: por qué entró cada canción a un set.
enum DjReason {
  favorite('Tu favorita'),
  fresh('Nueva para ti'),
  forgotten('Olvidada'),
  sameVibe('Misma vibra');

  final String label;
  const DjReason(this.label);
}

/// Tipo de set temático.
enum DjKind { favorites, fresh, forgotten, energy, relax, style, noRepeat }

/// Qué set se pide (o se rota): un tipo y, para `style`, el id del estilo.
class DjRequest {
  final DjKind kind;
  final String? styleId;
  const DjRequest(this.kind, {this.styleId});

  String get key => styleId == null ? kind.name : '${kind.name}:$styleId';

  @override
  bool operator ==(Object other) => other is DjRequest && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => 'DjRequest($key)';
}

/// Paleta del orbe según la vibra del set.
class DjPalette {
  final String name;
  final List<Color> colors;
  const DjPalette(this.name, this.colors);

  static const indigo = DjPalette('Índigo', [
    Color(0xFF4F46E5),
    Color(0xFF7C3AED),
    Color(0xFFA78BFA),
  ]);
  static const ambar = DjPalette('Ámbar', [
    Color(0xFFF59E0B),
    Color(0xFFB45309),
    Color(0xFFD97706),
  ]);
  static const energia = DjPalette('Energía', [
    Color(0xFFE11D8F),
    Color(0xFFFF2D55),
    Color(0xFFFF7A59),
  ]);
  static const noche = DjPalette('Noche chill', [
    Color(0xFF1E3A8A),
    Color(0xFF0EA5E9),
    Color(0xFF22D3EE),
  ]);
  static const esmeralda = DjPalette('Descubrimientos', [
    Color(0xFF059669),
    Color(0xFF14B8A6),
    Color(0xFF2DD4BF),
  ]);
  static const vino = DjPalette('Olvidados', [
    Color(0xFFE9C46A),
    Color(0xFFB8860B),
    Color(0xFF7F1D3F),
  ]);
  static const rosa = DjPalette('Románticas', [
    Color(0xFFEC4899),
    Color(0xFFBE185D),
    Color(0xFFF9A8D4),
  ]);
  static const rock = DjPalette('Rock', [
    Color(0xFFDC2626),
    Color(0xFF7F1D1D),
    Color(0xFFF97316),
  ]);
  static const mezcla = DjPalette('Tu mezcla', [
    Color(0xFFFF4D6D),
    Color(0xFF7C3AED),
    Color(0xFFE879C8),
  ]);

  static DjPalette forRequest(DjRequest r) {
    switch (r.kind) {
      case DjKind.favorites:
        return mezcla;
      case DjKind.fresh:
        return esmeralda;
      case DjKind.forgotten:
        return vino;
      case DjKind.energy:
        return energia;
      case DjKind.relax:
        return noche;
      case DjKind.noRepeat:
        return esmeralda;
      case DjKind.style:
        return switch (r.styleId) {
          'rap' => indigo,
          'regional' => ambar,
          'urbano' => energia,
          'romantico' => rosa,
          'rock' => rock,
          'electronica' => energia,
          'chill' => noche,
          _ => mezcla,
        };
    }
  }
}

class DjSetTrack {
  final TrackDto track;
  final DjReason reason;
  const DjSetTrack(this.track, this.reason);
}

/// Un set temático de 4–5 canciones con su motivo real.
class DjSet {
  final int serial;
  final DjRequest request;
  final String title;

  /// «Set de Rap conciencia», «Set de joyas nuevas»…
  final String label;
  final String? styleId;
  final String? styleLabel;
  final List<DjSetTrack> tracks;
  final DjPalette palette;

  /// Artistas distintos (máx. 3) para la frase del DJ.
  final List<String> artists;

  const DjSet({
    required this.serial,
    required this.request,
    required this.title,
    required this.label,
    required this.tracks,
    required this.palette,
    required this.artists,
    this.styleId,
    this.styleLabel,
  });

  DjKind get kind => request.kind;
  String get key => request.key;
  int get length => tracks.length;
  List<TrackDto> get plainTracks => [for (final t in tracks) t.track];

  int indexOf(String trackId) =>
      tracks.indexWhere((t) => t.track.id == trackId);

  /// «Canción 2 de 5 · Set de Rap conciencia».
  String progressLabel(int index) =>
      'Canción ${(index + 1).clamp(1, length)} de $length · $label';

  DjReason? reasonOf(String trackId) {
    final i = indexOf(trackId);
    return i < 0 ? null : tracks[i].reason;
  }
}

/// Canciones de las que sale cada set. Todas ya vienen del usuario
/// (`TasteSignals`, historial, Me gusta), de `DiscoveryController`
/// (descubrimientos) y de `ForgottenHits` (olvidadas).
class DjPools {
  /// Más repetidas / con más afinidad primero.
  final List<TrackDto> favorites;
  final List<TrackDto> forgotten;
  final List<TrackDto> fresh;

  /// Relleno (búsquedas por ánimo) — entra como «Misma vibra».
  final List<TrackDto> extras;
  final List<StyleCluster> clusters;
  final Map<String, String> learnedStyles;
  final Set<String> likedIds;

  /// Escuchadas hace poco (para «Sin repetir»).
  final Set<String> recentIds;

  const DjPools({
    this.favorites = const [],
    this.forgotten = const [],
    this.fresh = const [],
    this.extras = const [],
    this.clusters = const [],
    this.learnedStyles = const {},
    this.likedIds = const {},
    this.recentIds = const {},
  });

  bool get isEmpty =>
      favorites.isEmpty && forgotten.isEmpty && fresh.isEmpty && extras.isEmpty;
}

/// Filtros y señales que el motor necesita sin conocer `TasteSignals`.
class DjFilters {
  final bool Function(TrackDto) isBlocked;
  final double Function(String id) trackScore;
  final double Function(TrackDto) energy;

  /// v1.0.11 · Castigo por canciones que el DJ puso hace poco (otras
  /// sesiones), para no repetir la misma lista cada vez.
  final double Function(String id)? recentPenalty;

  /// v1.0.11 · Canciones con las que el DJ abrió hace poco: no abren otra vez.
  final bool Function(String id)? isRecentOpener;

  /// v1.0.11 · Saltada dentro de este contexto (estilo / ánimo): fuera de él.
  final bool Function(String contextKey, String id)? avoidInContext;

  const DjFilters({
    required this.isBlocked,
    required this.trackScore,
    required this.energy,
    this.recentPenalty,
    this.isRecentOpener,
    this.avoidInContext,
  });
}

/// Motor de sets del DJ (puro: sin red ni plugins, 100 % testeable).
class DjSetEngine {
  DjSetEngine._();

  static const int minSize = 4;
  static const int maxSize = 5;

  static String _artistKey(TrackDto t) =>
      t.artists.isEmpty ? '' : TrackDedupe.normalize(t.artists.first.name);

  /// Peticiones posibles con estos datos (estilos reales incluidos).
  static List<DjRequest> possibleRequests(DjPools p) => [
    const DjRequest(DjKind.favorites),
    const DjRequest(DjKind.fresh),
    const DjRequest(DjKind.forgotten),
    const DjRequest(DjKind.energy),
    const DjRequest(DjKind.relax),
    for (final c in p.clusters) DjRequest(DjKind.style, styleId: c.style.id),
  ];

  /// Arma un set del tipo pedido o devuelve null si no hay suficientes
  /// canciones válidas (nunca menos de [minTracks]).
  static DjSet? build(
    DjRequest req,
    DjPools pools, {
    required DjFilters filters,
    Set<String> used = const {},
    int seed = 1,
    int serial = 0,
    int minTracks = minSize,
    DjTuning tuning = DjTuning.none,
  }) {
    final rng = math.Random(seed);
    final size = math.min(
      maxSize,
      math.max(minTracks, minSize + rng.nextInt(maxSize - minSize + 1)),
    );

    final seenIds = <String>{...used};
    final seenKeys = <String>{};
    final contextual =
        req.kind == DjKind.style ||
        req.kind == DjKind.energy ||
        req.kind == DjKind.relax;
    bool fresh(TrackDto t) {
      if (t.id.isEmpty) return false;
      if (t.video || filters.isBlocked(t)) return false;
      if (filters.trackScore(t.id) <= -4.5) return false;
      if (contextual &&
          (filters.avoidInContext?.call(req.key, t.id) ?? false)) {
        return false;
      }
      return !seenIds.contains(t.id) &&
          !seenKeys.contains(TrackDedupe.titleArtistKey(t));
    }

    final candidates = <(TrackDto, DjReason)>[];
    List<(TrackDto, DjReason)> from(List<TrackDto> l, DjReason r) => [
      for (final t in l)
        if (fresh(t)) (t, r),
    ];

    String? styleLabel;
    String? styleId;
    MusicStyle? styleObj;
    String title;
    String label;
    switch (req.kind) {
      case DjKind.favorites:
        title = 'Tus más repetidas';
        label = 'Set de tus más repetidas';
        candidates.addAll(from(pools.favorites, DjReason.favorite));
      case DjKind.fresh:
        title = 'Joyas nuevas';
        label = 'Set de joyas nuevas';
        candidates.addAll(from(pools.fresh, DjReason.fresh));
      case DjKind.forgotten:
        title = 'Éxitos olvidados';
        label = 'Set de éxitos olvidados';
        candidates.addAll(from(pools.forgotten, DjReason.forgotten));
      case DjKind.energy:
        title = 'Tu lado más prendido';
        label = 'Set más prendido';
        candidates.addAll(_byEnergy(pools, filters, hot: true, fresh: fresh));
      case DjKind.relax:
        title = 'Un respiro';
        label = 'Set para relajarse';
        candidates.addAll(_byEnergy(pools, filters, hot: false, fresh: fresh));
      case DjKind.noRepeat:
        title = 'Sin repetir';
        label = 'Set sin repetir';
        bool notRecent(TrackDto t) => !pools.recentIds.contains(t.id);
        candidates.addAll([
          for (final t in pools.forgotten)
            if (fresh(t)) (t, DjReason.forgotten),
          for (final t in pools.fresh)
            if (fresh(t)) (t, DjReason.fresh),
          for (final t in pools.favorites)
            if (fresh(t) && notRecent(t)) (t, DjReason.favorite),
        ]);
      case DjKind.style:
        final cluster = pools.clusters
            .where((c) => c.style.id == req.styleId)
            .firstOrNull;
        final style = cluster?.style ?? MusicStyles.byId(req.styleId ?? '');
        if (style == null) return null;
        styleId = style.id;
        styleLabel = style.short;
        title = 'Sesión de ${style.short}';
        label = 'Set de ${style.short}';
        bool inStyle(TrackDto t) =>
            MusicStyles.matches(t, style, learned: pools.learnedStyles);
        styleObj = style;

        // Semillas del usuario (de ese estilo) → «Tu favorita».
        // v1.0.11: las semillas del grupo también pasan el filtro estricto
        // (antes entraban directo, así se coló «Mi versión de ti» de DAAZ).
        final seeds = <TrackDto>[
          for (final t in cluster?.seeds ?? const <TrackDto>[])
            if (inStyle(t)) t,
          for (final t in pools.favorites)
            if (inStyle(t)) t,
        ];
        candidates.addAll(from(seeds, DjReason.favorite));
        candidates.addAll([
          for (final t in pools.forgotten)
            if (inStyle(t) && fresh(t)) (t, DjReason.forgotten),
          for (final t in pools.fresh)
            if (inStyle(t) && fresh(t)) (t, DjReason.fresh),
          for (final t in pools.extras)
            if (inStyle(t) && fresh(t)) (t, DjReason.sameVibe),
        ]);
    }

    if (candidates.isEmpty) return null;

    // v1.0.13 · Modo de actividad: si hay suficientes canciones del usuario
    // cerca de la energía del modo, el set sale solo de ellas (coherente
    // con Entreno / Chill…); si no, se usan todas (nunca queda vacío).
    final act = tuning.activity;
    if (act != null) {
      final near = [
        for (final c in candidates)
          if ((filters.energy(c.$1) - act.energy.target).abs() <= 0.3) c,
      ];
      if (near.length >= math.max(size, minTracks)) {
        candidates
          ..clear()
          ..addAll(near);
      }
    }

    // v1.0.11 · Selección aleatoria PONDERADA (Efraimidis–Spirakis): los
    // que más te gustan salen más seguido, pero no siempre los mismos; lo
    // que el DJ puso en sesiones recientes pierde peso.
    double base((TrackDto, DjReason) c) {
      var s = filters.trackScore(c.$1.id);
      if (pools.likedIds.contains(c.$1.id)) s += 2;
      // v1.0.13 · Variedad del DJ (familiar / equilibrado / descubrir).
      s += tuning.variety.reasonBonus(c.$2);
      s -= filters.recentPenalty?.call(c.$1.id) ?? 0;
      // v1.0.13 · Energía por hora del día o modo de actividad (suave: el
      // gusto del usuario sigue mandando).
      final e = tuning.effectiveEnergy;
      if (e != null) s -= e.penalty(filters.energy(c.$1));
      return s;
    }

    final scored = <(TrackDto, DjReason), double>{
      for (final c in candidates) c: weightedKey(base(c), rng),
    };
    final order = candidates.toList()
      ..sort((a, b) => scored[b]!.compareTo(scored[a]!));

    // Selección: máx. 2 por artista; para estilo y mezcla se reparten razones.
    final picked = <(TrackDto, DjReason)>[];
    final perArtist = <String, int>{};
    final pickedIds = <String>{};
    void take(Iterable<(TrackDto, DjReason)> list, int cap, {int limit = 99}) {
      var added = 0;
      for (final c in list) {
        if (picked.length >= size || added >= limit) return;
        final id = c.$1.id;
        final key = TrackDedupe.titleArtistKey(c.$1);
        if (pickedIds.contains(id) || seenKeys.contains(key)) continue;
        final a = _artistKey(c.$1);
        if (a.isNotEmpty && (perArtist[a] ?? 0) >= cap) continue;
        picked.add(c);
        pickedIds.add(id);
        seenKeys.add(key);
        perArtist[a] = (perArtist[a] ?? 0) + 1;
        added++;
      }
    }

    if (req.kind == DjKind.style) {
      // 2 semillas del usuario + nuevas del mismo estilo + el resto.
      final v = tuning.variety;
      take(
        order.where((c) => c.$2 == DjReason.favorite),
        2,
        limit: v.favoriteSlots,
      );
      take(order.where((c) => c.$2 == DjReason.fresh), 2, limit: v.freshSlots);
    } else if (tuning.variety == DjVariety.discover) {
      take(order.where((c) => c.$2 == DjReason.fresh), 2, limit: 3);
    } else if (tuning.variety == DjVariety.familiar) {
      take(order.where((c) => c.$2 != DjReason.fresh), 2);
    }
    take(order, 2);
    if (picked.length < minTracks) take(order, 3); // relaja el tope de artista
    if (picked.length < minTracks) return null;

    final spread = _withOpener(
      _spread(picked),
      isRecentOpener: filters.isRecentOpener,
      core: styleObj != null && styleObj.strict
          ? (t) => MusicStyles.isCore(t, styleObj!)
          : null,
    );
    final artists = <String>[];
    for (final c in spread) {
      for (final a in c.$1.artists) {
        final n = a.name.trim();
        if (n.isNotEmpty && !artists.contains(n)) artists.add(n);
        break;
      }
      if (artists.length >= 3) break;
    }
    return DjSet(
      serial: serial,
      request: req,
      title: title,
      label: label,
      styleId: styleId,
      styleLabel: styleLabel,
      tracks: [for (final c in spread) DjSetTrack(c.$1, c.$2)],
      palette: tuning.activity?.palette ?? DjPalette.forRequest(req),
      artists: artists,
    );
  }

  /// Clave de orden aleatorio ponderado: peso = e^(puntaje/3).
  static double weightedKey(double score, math.Random rng) {
    final w = math.exp(score.clamp(-6.0, 9.0) / 3);
    final u = rng.nextDouble().clamp(1e-9, 1.0);
    return math.pow(u, 1 / w).toDouble();
  }

  /// v1.0.11 · Elige con qué abre el set: nunca una apertura reciente de
  /// otra sesión y, en un estilo estricto, un referente real del estilo.
  static List<(TrackDto, DjReason)> _withOpener(
    List<(TrackDto, DjReason)> list, {
    bool Function(String id)? isRecentOpener,
    bool Function(TrackDto)? core,
  }) {
    if (list.length < 2) return list;
    bool notRecent((TrackDto, DjReason) c) =>
        !(isRecentOpener?.call(c.$1.id) ?? false);
    var idx = list.indexWhere(
      (c) => notRecent(c) && (core?.call(c.$1) ?? true),
    );
    if (idx < 0 && core != null) idx = list.indexWhere((c) => core(c.$1));
    if (idx < 0) idx = list.indexWhere(notRecent);
    if (idx <= 0) return list;
    final first = list[idx];
    final rest = [...list]..removeAt(idx);
    return _spread(rest, prefix: first);
  }

  static List<(TrackDto, DjReason)> _byEnergy(
    DjPools pools,
    DjFilters filters, {
    required bool hot,
    required bool Function(TrackDto) fresh,
  }) {
    final all = <(TrackDto, DjReason)>[
      for (final t in pools.favorites)
        if (fresh(t)) (t, DjReason.favorite),
      for (final t in pools.forgotten)
        if (fresh(t)) (t, DjReason.forgotten),
      for (final t in pools.fresh)
        if (fresh(t)) (t, DjReason.fresh),
      for (final t in pools.extras)
        if (fresh(t)) (t, DjReason.sameVibe),
    ];
    final seen = <String>{};
    final unique = [
      for (final c in all)
        if (seen.add(c.$1.id)) c,
    ];
    bool ok((TrackDto, DjReason) c) {
      final e = filters.energy(c.$1);
      return hot ? e >= 0.55 : e <= 0.5;
    }

    final matching = unique.where(ok).toList();
    if (matching.length >= minSize) return matching;
    // Pocas coincidencias: las más cercanas al ánimo pedido.
    final sorted = unique.toList()
      ..sort((a, b) {
        final ea = filters.energy(a.$1), eb = filters.energy(b.$1);
        return hot ? eb.compareTo(ea) : ea.compareTo(eb);
      });
    final extra = sorted
        .where((c) => !matching.contains(c))
        .take(minSize - matching.length)
        .toList();
    // Solo si de verdad se inclinan al lado pedido.
    final okExtra = extra.where((c) {
      final e = filters.energy(c.$1);
      return hot ? e >= 0.5 : e <= 0.55;
    });
    return [...matching, ...okExtra];
  }

  /// Evita dos canciones seguidas del mismo artista cuando hay alternativa:
  /// siempre toma, de otro artista distinto al anterior, el que más le queda.
  static List<(TrackDto, DjReason)> _spread(
    List<(TrackDto, DjReason)> input, {
    (TrackDto, DjReason)? prefix,
  }) {
    final pending = [...input];
    final out = <(TrackDto, DjReason)>[?prefix];
    while (pending.isNotEmpty) {
      final prev = out.isEmpty ? null : _artistKey(out.last.$1);
      final remaining = <String, int>{};
      for (final c in pending) {
        final a = _artistKey(c.$1);
        remaining[a] = (remaining[a] ?? 0) + 1;
      }
      var best = -1;
      var bestLeft = -1;
      for (var i = 0; i < pending.length; i++) {
        final a = _artistKey(pending[i].$1);
        if (prev != null && prev.isNotEmpty && a == prev) continue;
        final left = remaining[a]!;
        if (left > bestLeft) {
          best = i;
          bestLeft = left;
        }
      }
      if (best < 0) best = 0; // no hay alternativa
      out.add(pending.removeAt(best));
    }
    return out;
  }

  // ---------------------------------------------------------------- Rotación

  /// Orden de peticiones para el siguiente set: nunca la actual ni las
  /// últimas [avoidRecent] (si hay alternativas), con peso por hora del día.
  static List<DjRequest> rotationOrder(
    List<DjRequest> available, {
    String? currentKey,
    List<String> recentKeys = const [],
    int avoidRecent = 3,
    int hour = 12,
    int seed = 1,
    DjTuning tuning = DjTuning.none,
  }) {
    final rng = math.Random(seed);
    final others = available.where((r) => r.key != currentKey).toList();
    if (others.isEmpty) return List.of(available);
    final recent = recentKeys.reversed.take(avoidRecent).toSet();
    final fresh = others.where((r) => !recent.contains(r.key)).toList();
    final stale = others.where((r) => recent.contains(r.key)).toList();

    double weight(DjRequest r) {
      var w = switch (r.kind) {
        DjKind.favorites => 1.0,
        DjKind.fresh => 1.2,
        DjKind.forgotten => 0.9,
        DjKind.energy => 0.8,
        DjKind.relax => 0.6,
        DjKind.style => 1.1,
        DjKind.noRepeat => 0.3,
      };
      final night = hour >= 21 || hour < 5;
      if (night && r.kind == DjKind.relax) w += 0.9;
      if (night && r.kind == DjKind.energy) w -= 0.3;
      if (hour >= 6 && hour < 18 && r.kind == DjKind.energy) w += 0.4;
      w += tuning.kindWeight(r.kind);
      return w.clamp(0.1, 3.0);
    }

    List<DjRequest> shuffled(List<DjRequest> l) {
      // Orden aleatorio ponderado (Efraimidis–Spirakis).
      final keyed = [
        for (final r in l)
          (r, math.pow(rng.nextDouble().clamp(1e-9, 1.0), 1 / weight(r))),
      ]..sort((a, b) => (b.$2 as double).compareTo(a.$2 as double));
      return [for (final k in keyed) k.$1];
    }

    return [...shuffled(fresh), ...shuffled(stale)];
  }

  /// Construye el siguiente set (el primero buildable de la rotación).
  static DjSet? nextSet(
    DjPools pools, {
    required DjFilters filters,
    Set<String> used = const {},
    String? currentKey,
    List<String> recentKeys = const [],
    int hour = 12,
    int seed = 1,
    int serial = 0,
    int minTracks = minSize,
    DjRequest? first,
    DjTuning tuning = DjTuning.none,
  }) {
    final order = <DjRequest>[
      ?first,
      ...rotationOrder(
        possibleRequests(pools),
        currentKey: currentKey,
        recentKeys: recentKeys,
        hour: hour,
        seed: seed,
        tuning: tuning,
      ),
    ];
    for (var i = 0; i < order.length; i++) {
      final s = build(
        order[i],
        pools,
        filters: filters,
        used: used,
        seed: seed + i * 31,
        serial: serial,
        minTracks: minTracks,
        tuning: tuning,
      );
      if (s != null) return s;
    }
    return null;
  }
}
