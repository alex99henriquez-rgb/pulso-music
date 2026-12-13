import 'dart:async';

import '../dto/track_dto.dart';
import 'track_dedupe.dart';
import 'voice_query.dart';

/// v1.0.12 · Búsqueda desde la pantalla de Android Auto (lupa / micrófono).
///
/// 1. Primero lo que ya tienes (descargas, música del teléfono, Me gusta,
///    historial): aparece al instante y suena sin internet.
/// 2. Luego YouTube Music (con tope de tiempo para no colgar el carro).
/// 3. Sin repetidos, sin «No me gusta» ni bloqueados, con tope de cantidad.
class AutoSearch {
  AutoSearch._();

  static const int defaultLimit = 30;
  static const int localLimit = 10;

  /// Texto limpio del pedido («pon Hotel California en Pulso Music» →
  /// «hotel california»). Si el parser lo vacía, se usa el texto original.
  static String cleanQuery(String query) {
    final raw = query.trim();
    if (raw.isEmpty) return '';
    try {
      final t = VoiceQuery.parse(raw).text.trim();
      return t.isEmpty ? raw : t;
    } catch (_) {
      return raw;
    }
  }

  static Future<List<TrackDto>> resolve(
    String query, {
    required List<TrackDto> local,
    Future<List<TrackDto>> Function(String query)? online,
    bool Function(TrackDto t)? isExcluded,
    Duration onlineTimeout = const Duration(seconds: 7),
    int limit = defaultLimit,
  }) async {
    final q = cleanQuery(query);
    if (q.isEmpty) return const [];
    bool ok(TrackDto t) {
      if (t.id.isEmpty) return false;
      try {
        return !(isExcluded?.call(t) ?? false);
      } catch (_) {
        return true;
      }
    }

    final scored = <(TrackDto, double)>[
      for (final t in local)
        if (ok(t)) (t, VoiceMatch.score(t, q)),
    ].where((e) => e.$2 >= 0.5).toList()..sort((a, b) => b.$2.compareTo(a.$2));
    final localHits = [for (final e in scored) e.$1];

    var remote = const <TrackDto>[];
    if (online != null) {
      try {
        remote = (await online(q).timeout(onlineTimeout))
            .where((t) => ok(t) && !t.video)
            .toList();
      } catch (_) {}
    }

    final ids = <String>{};
    final keys = <String>{};
    final out = <TrackDto>[];
    void add(TrackDto t) {
      if (out.length >= limit) return;
      final key = TrackDedupe.titleArtistKey(t);
      if (!ids.add(t.id) || !keys.add(key)) return;
      out.add(t);
    }

    for (final t in localHits.take(localLimit)) {
      add(t);
    }
    for (final t in remote) {
      add(t);
    }
    return out;
  }
}
