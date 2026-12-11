/// Pulso v1.0.2: reglas para que el reproductor nunca se quede mudo.
///
/// Causa del silencio tras pulsar DJ: una entrada con fundido (fade-in) de
/// una carga anterior —p. ej. el crossfade que arrancó justo antes— seguía
/// en curso, ponía el volumen en 0 y luego salía al ver que otra carga (la
/// del DJ) la había reemplazado, dejando la canción nueva muda.
class VolumeGuard {
  /// Una entrada con fundido solo puede bajar el volumen si su carga sigue
  /// siendo la actual.
  static bool mayMute({required int gen, required int currentGen}) => gen == currentGen;

  /// Tras detectar que nos reemplazaron, hay que devolver el volumen a 1 si
  /// la canción actual ya cargó, está sonando y quedó en silencio sin que un
  /// crossfade (tail) lo justifique.
  static bool shouldUnmuteOrphan({
    required bool loading,
    required bool tailActive,
    required bool playing,
    required double volume,
  }) =>
      !loading && !tailActive && playing && volume <= 0.05;

  /// Revisión de seguridad unos segundos después de empezar: restaurar el
  /// volumen si quedó bajo sin pausa del usuario ni crossfade en curso.
  static bool shouldRestoreLater({
    required bool sameGeneration,
    required bool loading,
    required bool userPaused,
    required bool tailActive,
    required bool crossfading,
    required double volume,
  }) =>
      sameGeneration && !loading && !userPaused && !tailActive && !crossfading && volume < 0.95;
}
