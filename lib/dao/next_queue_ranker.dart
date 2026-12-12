import 'dart:math' as math;

import '../dto/track_dto.dart';
import 'music_styles.dart';
import 'track_dedupe.dart';

/// v1.0.6: ordena y filtra las candidatas de la cola «Siguiente» (radio de
/// YouTube Music de la canción que suena) con lo que el usuario ha ido
/// enseñando a la app: escuchas completas, repeticiones, Me gusta, saltos
/// tempranos y No me gusta (todo viene de `TasteSignals`).
///
/// 1. Excluye «No me gusta» y artistas bloqueados; no repite lo que ya está
///    en la cola.
/// 2. Coherencia: si la canción actual es de un estilo (rap conciencia,
///    banda…), se quitan las candidatas de OTRO estilo conocido.
/// 3. Prioriza afinidad alta y penaliza lo que el usuario suele saltar.
/// 4. Balance sano: mezcla conocidas que le gustan con descubrimientos
///    nuevos (siempre queda al menos ~1 de cada 3 nueva, si hay).
class NextQueueRanker {
  NextQueueRanker._();

  static List<TrackDto> rank({
    required TrackDto current,
    required List<TrackDto> candidates,
    required Set<String> existingIds,
    required bool Function(TrackDto) isBlocked,
    required double Function(TrackDto) affinity,
    required double Function(String trackId) trackScore,
    required bool Function(TrackDto) isKnown,
    Map<String, String> learnedStyles = const {},
    int seed = 1,
    int limit = 20,
    int maxPerArtist = 3,

    /// Parte de conocidas en la cola (el resto son descubrimientos).
    double knownShare = 0.45,
  }) {
    final rng = math.Random(seed);

    // 1) Limpieza: sin bloqueadas, sin repetidas, sin lo que ya está en cola.
    final seen = <String>{...existingIds};
    final keys = <String>{TrackDedupe.titleArtistKey(current)};
    var pool = <TrackDto>[];
    for (final t in candidates) {
      if (t.id.isEmpty || t.isLocal || isBlocked(t)) continue;
      if (!seen.add(t.id)) continue;
      if (!keys.add(TrackDedupe.titleArtistKey(t))) continue;
      pool.add(t);
    }

    // 2) Coherencia con la vibra de la canción actual.
    final style = MusicStyles.ofTrack(current, learned: learnedStyles);
    if (style != null) {
      final same = pool.where((t) {
        final s = MusicStyles.ofTrack(t, learned: learnedStyles);
        return s == null || s.id == style.id;
      }).toList();
      // Si quitar los otros estilos deja muy poco, no se pierde la cola.
      if (same.length >= math.min(4, pool.length)) pool = same;
    }
    if (pool.isEmpty) return const [];

    // 3) Puntaje: afinidad aprendida; los saltos tempranos pesan en contra.
    double score(TrackDto t) {
      var s = affinity(t);
      final ts = trackScore(t.id);
      if (ts < 0) s += ts * 1.5; // se suma a lo ya incluido en affinity
      return s + rng.nextDouble() * 0.6; // desempata y rota entre sesiones
    }

    final scored = {for (final t in pool) t.id: score(t)};
    int byScore(TrackDto a, TrackDto b) =>
        scored[b.id]!.compareTo(scored[a.id]!);
    final known = pool.where((t) => isKnown(t) || affinity(t) > 0.5).toList()
      ..sort(byScore);
    final fresh = pool.where((t) => !(isKnown(t) || affinity(t) > 0.5)).toList()
      ..sort(byScore);

    // 4) Intercalar: reparto conocidas / nuevas según [knownShare].
    final out = <TrackDto>[];
    final perArtist = <String, int>{};
    bool take(TrackDto t) {
      final a = t.artists.isEmpty
          ? ''
          : TrackDedupe.normalize(t.artists.first.name);
      if (a.isNotEmpty && (perArtist[a] ?? 0) >= maxPerArtist) return false;
      perArtist[a] = (perArtist[a] ?? 0) + 1;
      out.add(t);
      return true;
    }

    final ki = known.iterator;
    final fi = fresh.iterator;
    var kHas = ki.moveNext();
    var fHas = fi.moveNext();
    var knownTaken = 0;
    var step = 0;
    while (out.length < limit && (kHas || fHas)) {
      // ¿toca conocida? Mantiene knownTaken / total ≈ knownShare.
      final wantKnown = knownTaken < (step + 1) * knownShare;
      if ((wantKnown && kHas) || !fHas) {
        if (kHas) {
          if (take(ki.current)) {
            knownTaken++;
            step++;
          }
          kHas = ki.moveNext();
        }
      } else if (fHas) {
        if (take(fi.current)) step++;
        fHas = fi.moveNext();
      }
    }
    return out;
  }

  // ------------------------------------------------- v1.0.7 · sin conexión

  /// Lote de pistas para el autoplay (∞) SIN internet (o con la radio vacía):
  /// toma del pool de descargadas y locales, nunca las que ya están en la
  /// cola, nunca «No me gusta», y ordena con [rank] (misma vibra que la
  /// actual + afinidad aprendida + rotación ponderada, tope por artista).
  ///
  /// Si ya se recorrió todo lo descargado, recicla las más antiguas
  /// excluyendo las últimas [recentWindow] reproducidas, para que la cola
  /// nunca se quede vacía.
  static List<TrackDto> offlineFallback({
    required TrackDto current,
    required List<TrackDto> pool,
    required List<TrackDto> queue,
    required int currentIndex,
    required bool Function(TrackDto) isBlocked,
    required double Function(TrackDto) affinity,
    required double Function(String trackId) trackScore,
    Map<String, String> learnedStyles = const {},
    int seed = 1,
    int limit = 12,
    int recentWindow = 20,
    int maxPerArtist = 3,
  }) {
    // Limpieza del pool: sin bloqueadas, sin repetidas, sin la actual.
    final seen = <String>{current.id};
    final keys = <String>{TrackDedupe.titleArtistKey(current)};
    final clean = <TrackDto>[];
    for (final t in pool) {
      if (t.id.isEmpty || isBlocked(t)) continue;
      if (!seen.add(t.id)) continue;
      if (!keys.add(TrackDedupe.titleArtistKey(t))) continue;
      clean.add(t);
    }
    if (clean.isEmpty) return const [];

    final queueIds = {for (final t in queue) t.id};
    // Las últimas reproducidas (incluida la actual) no se reciclan.
    final upto = (currentIndex + 1).clamp(0, queue.length);
    final played = queue.sublist(0, upto);
    final recent = {
      for (final t in played.skip(math.max(0, played.length - recentWindow)))
        t.id,
    };

    final unseen = clean.where((t) => !queueIds.contains(t.id)).toList();
    var candidates = unseen;
    if (candidates.length < limit) {
      // Reciclar: las que ya sonaron hace tiempo (fuera de las últimas N).
      final old = clean
          .where((t) => queueIds.contains(t.id) && !recent.contains(t.id))
          .toList();
      candidates = [...unseen, ...old];
    }
    if (candidates.isEmpty) {
      // Muy pocas descargadas: todo menos la actual, para no cortar.
      candidates = clean;
    }

    bool isKnown(TrackDto t) => true; // todo lo descargado ya es del usuario
    var out = rank(
      current: current,
      candidates: candidates,
      existingIds: const {},
      isBlocked: isBlocked,
      affinity: affinity,
      trackScore: trackScore,
      isKnown: isKnown,
      learnedStyles: learnedStyles,
      seed: seed,
      limit: limit,
      maxPerArtist: maxPerArtist,
    );
    if (out.length < math.min(limit, candidates.length) && maxPerArtist < 99) {
      // El tope por artista dejó el lote corto (pocos artistas): se relaja.
      out = rank(
        current: current,
        candidates: candidates,
        existingIds: const {},
        isBlocked: isBlocked,
        affinity: affinity,
        trackScore: trackScore,
        isKnown: isKnown,
        learnedStyles: learnedStyles,
        seed: seed,
        limit: limit,
        maxPerArtist: 99,
      );
    }
    return out;
  }

  /// Siguiente lote del autoplay: primero la radio online (filtrada y
  /// ordenada con [rank]); si falla, tarda de más o llega vacía, cae al pool
  /// de descargadas/locales con [offlineFallback].
  static Future<List<TrackDto>> autoplayBatch({
    required TrackDto current,
    required Future<List<TrackDto>> Function() fetchOnline,
    required List<TrackDto> Function() offlinePool,
    required List<TrackDto> queue,
    required int currentIndex,
    required bool Function(TrackDto) isBlocked,
    required double Function(TrackDto) affinity,
    required double Function(String trackId) trackScore,
    required bool Function(TrackDto) isKnown,

    /// Ajustes extra sobre la radio (p. ej. círculo de artistas del perfil).
    List<TrackDto> Function(List<TrackDto>)? refineOnline,
    Map<String, String> learnedStyles = const {},
    int seed = 1,
    int limit = 20,
    int offlineLimit = 12,
    Duration onlineTimeout = const Duration(seconds: 10),
  }) async {
    var online = const <TrackDto>[];
    try {
      online = await fetchOnline().timeout(onlineTimeout);
    } catch (_) {
      online = const [];
    }
    if (online.isNotEmpty) {
      final existing = {for (final t in queue) t.id};
      var fresh = online.where((t) => !existing.contains(t.id)).toList();
      if (refineOnline != null) fresh = refineOnline(fresh);
      final ranked = rank(
        current: current,
        candidates: fresh,
        existingIds: existing,
        isBlocked: isBlocked,
        affinity: affinity,
        trackScore: trackScore,
        isKnown: isKnown,
        learnedStyles: learnedStyles,
        seed: seed,
        limit: limit,
      );
      if (ranked.isNotEmpty) return ranked;
    }
    List<TrackDto> pool;
    try {
      pool = offlinePool();
    } catch (_) {
      pool = const [];
    }
    return offlineFallback(
      current: current,
      pool: pool,
      queue: queue,
      currentIndex: currentIndex,
      isBlocked: isBlocked,
      affinity: affinity,
      trackScore: trackScore,
      learnedStyles: learnedStyles,
      seed: seed,
      limit: offlineLimit,
    );
  }
}
