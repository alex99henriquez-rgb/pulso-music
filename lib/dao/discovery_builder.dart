import 'dart:math' as math;

import '../dto/track_dto.dart';
import 'track_dedupe.dart';

/// v1.0.6: «Descubrimientos para ti». Música NUEVA (relacionada / radio de
/// YouTube Music de lo que más escuchas) que no está en tu historial, tus
/// Me gusta ni tus descargas, y nunca algo con «No me gusta».
class DiscoveryBuilder {
  DiscoveryBuilder._();

  /// Una canción semilla por cada uno de tus artistas top, rotando cuáles
  /// con [seed] (cada sesión / franja / refresco salen otros).
  static List<TrackDto> seeds({
    required List<TrackDto> history, // de la más escuchada a la menos
    required List<TrackDto> liked,
    required List<String> topArtists,
    required int seed,
    int count = 4,
  }) {
    final rng = math.Random(seed);
    final pool = [...history, ...liked];
    final byArtist = <String, List<TrackDto>>{};
    for (final t in pool) {
      if (t.artists.isEmpty || t.isLocal) continue;
      byArtist
          .putIfAbsent(TrackDedupe.normalize(t.artists.first.name), () => [])
          .add(t);
    }
    final ranked = [
      for (final a in topArtists)
        if (byArtist.containsKey(TrackDedupe.normalize(a)))
          TrackDedupe.normalize(a),
    ];
    // Los 3 primeros fijos pesan más; el resto rota.
    final head = ranked.take(3).toList();
    final tail = ranked.skip(3).toList()..shuffle(rng);
    final order = [...head..shuffle(rng), ...tail];
    final out = <TrackDto>[];
    for (final a in order) {
      final list = byArtist[a]!;
      out.add(list[rng.nextInt(math.min(list.length, 4))]);
      if (out.length >= count) break;
    }
    return out;
  }

  /// Deja solo lo realmente nuevo: nada del historial, Me gusta, descargas ni
  /// «No me gusta» (por id y por título + artista), sin artistas bloqueados.
  static List<TrackDto> onlyNew(
    Iterable<TrackDto> candidates, {
    required Set<String> knownIds,
    required Set<String> knownKeys,
    required bool Function(TrackDto) isBlocked,
    int maxPerArtist = 3,
    int limit = 60,
  }) {
    final out = <TrackDto>[];
    final seenIds = <String>{};
    final seenKeys = <String>{};
    final perArtist = <String, int>{};
    for (final t in candidates) {
      if (t.id.isEmpty || t.isLocal) continue;
      final key = TrackDedupe.titleArtistKey(t);
      if (knownIds.contains(t.id) || knownKeys.contains(key)) continue;
      if (isBlocked(t)) continue;
      if (!seenIds.add(t.id) || !seenKeys.add(key)) continue;
      final a = t.artists.isEmpty
          ? ''
          : TrackDedupe.normalize(t.artists.first.name);
      if (a.isNotEmpty && (perArtist[a] ?? 0) >= maxPerArtist) continue;
      perArtist[a] = (perArtist[a] ?? 0) + 1;
      out.add(t);
      if (out.length >= limit) break;
    }
    return out;
  }

  static Future<List<TrackDto>> buildPool({
    required List<TrackDto> seeds,
    required Future<List<TrackDto>> Function(TrackDto seed) radio,
    required Set<String> knownIds,
    required Set<String> knownKeys,
    required bool Function(TrackDto) isBlocked,
    int limit = 60,
  }) async {
    final results = await Future.wait([
      for (final s in seeds)
        radio(s).then((v) => v, onError: (_) => <TrackDto>[]),
    ]);
    // Intercalar las radios para que ningún artista domine.
    final merged = <TrackDto>[];
    for (var i = 0; merged.length < limit * 3; i++) {
      var any = false;
      for (final r in results) {
        if (i < r.length) {
          merged.add(r[i]);
          any = true;
        }
      }
      if (!any) break;
    }
    return onlyNew(
      merged,
      knownIds: knownIds,
      knownKeys: knownKeys,
      isBlocked: isBlocked,
      limit: limit,
    );
  }
}
