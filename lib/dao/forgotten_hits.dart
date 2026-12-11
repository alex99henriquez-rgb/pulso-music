import '../dto/track_dto.dart';

/// v1.0.2 · «Éxitos olvidados»: canciones que te gustaban o escuchaste varias
/// veces hace tiempo, pero que no has escuchado recientemente.
class ForgottenHits {
  /// [liked]: Me gusta (YouTube Music / Pulso).
  /// [ytmHistory]: historial de YouTube Music, lo más reciente primero.
  /// [pulsoHistory]: reproducciones en Pulso (id, veces, última vez).
  /// [recentPulsoIds]: reproducidas en Pulso en los últimos 14 días.
  /// [isDisliked]: excluye «No me gusta».
  static List<TrackDto> compute({
    required List<TrackDto> liked,
    required List<TrackDto> ytmHistory,
    required List<(TrackDto, int, DateTime)> pulsoHistory,
    required Set<String> recentPulsoIds,
    required bool Function(String id) isDisliked,
    int recentYtm = 30,
    int limit = 30,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final recentCut = today.subtract(const Duration(days: 14));
    final recent = <String>{
      ...recentPulsoIds,
      for (final t in ytmHistory.take(recentYtm)) t.id,
      for (final (t, _, last) in pulsoHistory)
        if (last.isAfter(recentCut)) t.id,
    };
    final likedIds = {for (final t in liked) t.id};
    final score = <String, double>{};
    final byId = <String, TrackDto>{};

    void add(TrackDto t, double s) {
      if (t.id.isEmpty || recent.contains(t.id) || isDisliked(t.id) || t.isLocal) return;
      byId.putIfAbsent(t.id, () => t);
      score[t.id] = (score[t.id] ?? 0) + s;
    }

    // Favoritos antiguos: los últimos de la lista de Me gusta suelen ser los
    // más viejos, así que pesan un poco más.
    for (var i = 0; i < liked.length; i++) {
      add(liked[i], 3 + 2 * (liked.length <= 1 ? 0 : i / (liked.length - 1)));
    }
    // Historial profundo de YouTube Music: la parte más antigua.
    final deepStart = ytmHistory.length > recentYtm ? recentYtm : ytmHistory.length;
    final deepLen = ytmHistory.length - deepStart;
    for (var i = deepStart; i < ytmHistory.length; i++) {
      final depth = deepLen <= 1 ? 1.0 : (i - deepStart) / (deepLen - 1);
      add(ytmHistory[i], 1 + depth + (likedIds.contains(ytmHistory[i].id) ? 2 : 0));
    }
    // Reproducciones pasadas en Pulso (hace más de 14 días), varias veces.
    for (final (t, plays, last) in pulsoHistory) {
      if (plays < 2 || last.isAfter(recentCut)) continue;
      add(t, 1.5 + plays.clamp(0, 10) * 0.5 + (likedIds.contains(t.id) ? 2 : 0));
    }

    final ids = score.keys.toList()
      ..sort((a, b) {
        final c = score[b]!.compareTo(score[a]!);
        return c != 0 ? c : a.compareTo(b);
      });
    return [for (final id in ids.take(limit)) byId[id]!];
  }
}
