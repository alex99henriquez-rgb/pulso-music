import '../dto/track_dto.dart';

/// Una canción de la vista unificada de varias cuentas.
class MergedTrack {
  final TrackDto track;

  /// En cuántas fuentes (cuentas / listas) aparece.
  final int count;

  /// Ids de las cuentas donde aparece.
  final Set<String> sources;

  /// Mejor posición relativa (0 = primera) entre las fuentes.
  final double rank;

  const MergedTrack(this.track, this.count, this.sources, this.rank);
}

/// Pulso v1.0.1: fusiona el historial / Me gusta / playlists de varias
/// cuentas (YouTube Music y Spotify) sin duplicados: por `track.id` y por
/// `título + artista` normalizados (sin tildes, sin "(Official Video)",
/// "feat.", etc.). Las frecuencias se SUMAN entre cuentas.
class AccountMerge {
  AccountMerge._();

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[áàäâã]'), 'a')
      .replaceAll(RegExp(r'[éèëê]'), 'e')
      .replaceAll(RegExp(r'[íìïî]'), 'i')
      .replaceAll(RegExp(r'[óòöôõ]'), 'o')
      .replaceAll(RegExp(r'[úùüû]'), 'u')
      .replaceAll('ñ', 'n')
      .replaceAll('ç', 'c');

  /// Título normalizado: sin paréntesis/corchetes, "feat." ni puntuación.
  static String normTitle(String title) {
    var t = _plain(title);
    t = t.replaceAll(RegExp(r'[\(\[][^\)\]]*[\)\]]'), ' ');
    t = t.replaceAll(RegExp(r'\s(feat\.?|ft\.?|featuring|con)\s.*$'), ' ');
    t = t.replaceAll(RegExp(r'\s-\s.*(video|audio|lyric|letra|remaster|official|oficial).*$'), ' ');
    t = t.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return t;
  }

  static String normArtist(String name) =>
      _plain(name).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  /// Clave `título|artista principal` normalizada.
  static String key(TrackDto t) =>
      '${normTitle(t.title)}|${t.artists.isEmpty ? '' : normArtist(t.artists.first.name)}';

  /// [bySource]: id de cuenta → sus canciones en orden (más relevante primero).
  /// Devuelve la lista unificada ordenada por frecuencia sumada y posición.
  static List<MergedTrack> merge(Map<String, List<TrackDto>> bySource) {
    final tracks = <TrackDto>[];
    final counts = <int>[];
    final sources = <Set<String>>[];
    final ranks = <double>[];
    final byId = <String, int>{};
    final byKey = <String, int>{};

    for (final entry in bySource.entries) {
      final list = entry.value;
      final seenHere = <int>{};
      for (var i = 0; i < list.length; i++) {
        final t = list[i];
        if (t.id.isEmpty) continue;
        final k = key(t);
        final hasKey = k.length > 1 && !k.startsWith('|');
        var idx = byId[t.id] ?? (hasKey ? byKey[k] : null);
        final rank = list.length <= 1 ? 0.0 : i / list.length;
        if (idx == null) {
          idx = tracks.length;
          tracks.add(t);
          counts.add(0);
          sources.add(<String>{});
          ranks.add(rank);
        }
        byId[t.id] = idx;
        if (hasKey) byKey[k] = idx;
        // Una vez por fuente (dos videos de la misma canción en la misma
        // cuenta no cuentan doble).
        if (seenHere.add(idx)) {
          counts[idx]++;
          sources[idx].add(entry.key);
          if (rank < ranks[idx]) ranks[idx] = rank;
        }
      }
    }
    final order = List<int>.generate(tracks.length, (i) => i)
      ..sort((a, b) {
        final c = counts[b].compareTo(counts[a]);
        if (c != 0) return c;
        final r = ranks[a].compareTo(ranks[b]);
        return r != 0 ? r : a.compareTo(b);
      });
    return [
      for (final i in order) MergedTrack(tracks[i], counts[i], sources[i], ranks[i]),
    ];
  }

  /// Igual que [merge] pero solo las canciones.
  static List<TrackDto> mergeTracks(Map<String, List<TrackDto>> bySource) =>
      [for (final m in merge(bySource)) m.track];

  /// Quita duplicados de una lista manteniendo el orden.
  static List<TrackDto> dedupe(List<TrackDto> list) => mergeTracks({'_': list});
}
