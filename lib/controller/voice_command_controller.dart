import 'dart:async';

import '../dao/track_dedupe.dart';
import '../dao/voice_query.dart';
import '../dto/track_dto.dart';

enum VoiceOutcome {
  playedLocal,
  playedOnline,
  resumed,
  startedDj,
  notFound,
  ignored,
}

/// v1.0.5: ejecuta una petición de voz («reproduce [canción] en Pulso Music»).
///
/// 1. Texto vacío («pon música en Pulso Music») → reanuda; si no hay nada
///    que reanudar, inicia DJ Pulso.
/// 2. Si una descarga / canción local coincide muy fuerte → se reproduce esa.
/// 3. Si no, se busca en YouTube Music y se reproduce el mejor resultado por
///    la misma ruta de reproducción de Buscar.
/// 4. Sin internet o sin resultados: la mejor coincidencia local razonable.
class VoiceCommandController {
  /// Canciones de la biblioteca local (descargas + música del teléfono).
  final List<TrackDto> Function() localTracks;
  final Future<List<TrackDto>> Function(String query) searchOnline;
  final Future<void> Function(TrackDto track, List<TrackDto> queue) play;
  final Future<bool> Function() resume;
  final Future<void> Function() startDj;
  final void Function(String message) notify;

  VoiceCommandController({
    required this.localTracks,
    required this.searchOnline,
    required this.play,
    required this.resume,
    required this.startDj,
    required this.notify,
    this.dedupeWindow = const Duration(seconds: 4),
  });

  /// Ventana en la que un pedido idéntico se considera el mismo.
  final Duration dedupeWindow;

  String? _lastKey;
  DateTime? _lastAt;

  Future<VoiceOutcome> handle(
    String? query, [
    Map<String, dynamic>? extras,
  ]) async {
    final req = VoiceQuery.parse(query, extras);
    // El mismo pedido por dos caminos (intent + sesión de medios) no se repite.
    final key = '${req.text}|${req.artistFocus}';
    final now = DateTime.now();
    if (_lastKey == key &&
        _lastAt != null &&
        now.difference(_lastAt!) < dedupeWindow) {
      return VoiceOutcome.ignored;
    }
    _lastKey = key;
    _lastAt = now;

    if (req.isEmpty) {
      if (await resume()) return VoiceOutcome.resumed;
      await startDj();
      return VoiceOutcome.startedDj;
    }

    final local = localTracks();
    // Una canción concreta que ya tienes descargada: sin internet y al instante.
    if (!req.artistFocus) {
      final strong = local.where((t) => VoiceMatch.isStrong(t, req.text));
      final pick = VoiceMatch.best(strong, req.text);
      if (pick != null) {
        await play(pick, [pick]);
        return VoiceOutcome.playedLocal;
      }
    }

    List<TrackDto> found = const [];
    try {
      found = TrackDedupe.unique(await searchOnline(req.text))
          .take(20)
          .toList();
    } catch (_) {}

    if (found.isNotEmpty) {
      if (req.artistFocus) {
        // «Pon a [artista]»: su música de corrido.
        final a = TrackDedupe.normalize(req.artist ?? req.text);
        final byArtist = found
            .where((t) => TrackDedupe.normalize(t.artistLine).contains(a))
            .toList();
        final queue = byArtist.isNotEmpty ? byArtist : found;
        await play(queue.first, queue);
        return VoiceOutcome.playedOnline;
      }
      // El mejor por coincidencia; si ninguno coincide bien, el primero de YouTube Music.
      final pick =
          VoiceMatch.best(found.take(8), req.text, minScore: 0.5) ??
          found.first;
      await play(pick, [pick]);
      return VoiceOutcome.playedOnline;
    }

    // Sin resultados en línea (p. ej. sin internet): lo mejor que haya en el teléfono.
    final fallback = VoiceMatch.best(local, req.text, minScore: 0.6);
    if (fallback != null) {
      await play(fallback, [fallback]);
      return VoiceOutcome.playedLocal;
    }
    notify('No encontré «${req.text}» en Pulso Music.');
    return VoiceOutcome.notFound;
  }
}
