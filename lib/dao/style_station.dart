import 'dart:math' as math;

import '../dto/track_dto.dart';
import 'music_styles.dart';
import 'track_dedupe.dart';

/// v1.0.6: arma la cola de una estación «Por estilo y vibra»: canciones
/// semilla del propio estilo del usuario + canciones SIMILARES NUEVAS de la
/// radio de YouTube Music de esos artistas, sin mezclar otros estilos.
class StyleStation {
  StyleStation._();

  static Future<List<TrackDto>> build({
    required StyleCluster cluster,
    required Future<List<TrackDto>> Function(TrackDto seed) radio,
    required bool Function(TrackDto) isBlocked,
    required double Function(TrackDto) affinity,
    required Set<String> knownKeys,
    Map<String, String> learnedStyles = const {},

    /// Filtro extra (estados de ánimo: energía alta / baja).
    bool Function(TrackDto)? accept,

    /// false en estados de ánimo (no son un género).
    bool enforceStyle = true,
    int seed = 1,
    int size = 30,
    int seedCount = 4,
    int maxPerArtist = 3,
  }) async {
    final rng = math.Random(seed);
    bool style(TrackDto t) {
      final s = MusicStyles.ofTrack(t, learned: learnedStyles);
      if (!enforceStyle) return true;
      return s == null ||
          s.id ==
              cluster.style.id; // lo desconocido pasa; otro estilo conocido no
    }

    final familiar = [
      for (final t in cluster.seeds)
        if (!isBlocked(t) && (accept == null || accept(t))) t,
    ];
    if (familiar.isEmpty) return const [];

    // Semillas: las más escuchadas con algo de rotación, artistas distintos.
    final seedScore = {
      for (final t in familiar) t.id: affinity(t) + rng.nextDouble(),
    };
    final weighted = [...familiar]
      ..sort((a, b) => seedScore[b.id]!.compareTo(seedScore[a.id]!));
    final seeds = <TrackDto>[];
    final seedArtists = <String>{};
    for (final t in weighted) {
      final a = t.artists.isEmpty
          ? t.id
          : TrackDedupe.normalize(t.artists.first.name);
      if (!seedArtists.add(a)) continue;
      seeds.add(t);
      if (seeds.length >= seedCount) break;
    }

    final results = await Future.wait([
      for (final s in seeds)
        radio(s).then((v) => v, onError: (_) => <TrackDto>[]),
    ]);

    // Nuevas: de la radio, del mismo estilo, que el usuario no conoce.
    final used = <String>{
      for (final t in familiar) TrackDedupe.titleArtistKey(t),
    };
    final fresh = <TrackDto>[];
    for (final list in results) {
      for (final t in list) {
        if (t.id.isEmpty || t.isLocal || isBlocked(t) || !style(t)) continue;
        if (accept != null && !accept(t)) continue;
        final k = TrackDedupe.titleArtistKey(t);
        if (knownKeys.contains(k) || !used.add(k)) continue;
        fresh.add(t);
      }
    }
    final freshScore = {
      for (final t in fresh) t.id: affinity(t) + rng.nextDouble() * 0.5,
    };
    fresh.sort((a, b) => freshScore[b.id]!.compareTo(freshScore[a.id]!));

    // Empieza con una que conoce y alterna 1 conocida : 2 nuevas.
    final known = [...seeds, ...familiar.where((t) => !seeds.contains(t))];
    final out = <TrackDto>[];
    final perArtist = <String, int>{};
    bool add(TrackDto t) {
      final a = t.artists.isEmpty
          ? ''
          : TrackDedupe.normalize(t.artists.first.name);
      if (a.isNotEmpty && (perArtist[a] ?? 0) >= maxPerArtist) return false;
      perArtist[a] = (perArtist[a] ?? 0) + 1;
      out.add(t);
      return true;
    }

    var ki = 0, fi = 0, n = 0;
    while (out.length < size && (ki < known.length || fi < fresh.length)) {
      final wantKnown = n % 3 == 0;
      if ((wantKnown && ki < known.length) || fi >= fresh.length) {
        add(known[ki++]);
      } else {
        add(fresh[fi++]);
      }
      n++;
    }
    return out;
  }
}
