import '../dto/track_dto.dart';
import 'listening_context.dart';
import 'music_styles.dart';
import 'taste_signals_dao.dart';

/// Qué hizo «No encaja aquí».
class NoFitResult {
  final String contextKey;
  final String? styleId;
  const NoFitResult(this.contextKey, this.styleId);
}

/// v1.0.13 · «No encaja aquí» (distinto a «No me gusta»).
///
/// * NO baja el gusto global, NO marca «No me gusta», NO bloquea al artista.
/// * Saca la canción de este contexto (estilo / ánimo / sesión del DJ) y
///   debilita su asociación aprendida con el estilo (con 2 veces del mismo
///   artista en ese estilo, la asociación aprendida se descarta).
/// * La escucha cortada de esa canción no se registra como salto.
///
/// El salto a la siguiente y el recálculo de la cola los hace el
/// reproductor (PlayerController.noFitCurrent).
class NoFit {
  NoFit._();

  /// Clave de contexto cuando no hay estilo / ánimo activo (sesión del DJ
  /// o reproducción normal).
  static const String sessionKey = 'session';

  static NoFitResult apply(
    TrackDto track, {
    ListenContext? context,
    String? fallbackKey,
    ContextSkips? skips,
    StyleVetoes? vetoes,
    TasteSignals? signals,
  }) {
    final key = context?.key ?? fallbackKey ?? sessionKey;
    (skips ?? ContextSkips.I).add(key, track.id);
    if (key != sessionKey) (skips ?? ContextSkips.I).add(sessionKey, track.id);
    final styleId = context?.styleId;
    if (styleId != null) {
      (vetoes ?? StyleVetoes.I).onContextSkip(styleId, track);
    }
    (signals ?? TasteSignals.I).ignoreNextListen(track.id);
    return NoFitResult(key, styleId);
  }
}
