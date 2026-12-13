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

  // ---------------------------------------------------------- v1.0.7 · ducking

  /// Solo se baja el volumen para que hable el DJ si hay una canción sonando
  /// de verdad (nada cargando, ni crossfade o cola de fundido en curso).
  static bool canDuck({
    required bool loading,
    required bool tailActive,
    required bool crossfading,
    required bool playing,
  }) =>
      !loading && !tailActive && !crossfading && playing;

  /// A qué volumen se vuelve tras hablar: el de antes, salvo que estuviera
  /// casi en silencio (entonces 1, para no dejarlo mudo).
  static double restoreTarget(double before) => before < 0.5 ? 1.0 : before;

  /// Tras hablar solo se restaura con rampa si seguimos en la MISMA carga y
  /// sin crossfade (una carga nueva ya empieza a volumen 1 por sí sola).
  static bool shouldRestoreAfterDuck({
    required bool sameGeneration,
    required bool tailActive,
    required bool crossfading,
  }) =>
      sameGeneration && !tailActive && !crossfading;
}

/// v1.0.11 · Pausas que nadie pidió (Android Auto / DJ).
///
/// La música se detenía sola al rato de empezar desde el carro y había que
/// darle Play en el teléfono. Si el reproductor pasa de sonar a detenido
/// con la canción lista, sin que el usuario pausara (notificación, carro,
/// auriculares), sin otra app con el foco de audio (llamada, Asistente) y
/// sin una carga en curso, se reanuda solo (con tope por canción).
class UnexpectedPauseGuard {
  UnexpectedPauseGuard._();

  static const int maxResumesPerTrack = 3;

  static bool shouldResume({
    required bool wasPlaying,
    required bool playingNow,
    required bool ready,
    required bool loading,
    required bool userPaused,
    required bool interrupted,
    required bool noisy,
    required bool sameGeneration,
    required int resumesSoFar,
  }) =>
      wasPlaying &&
      !playingNow &&
      ready &&
      !loading &&
      !userPaused &&
      !interrupted &&
      !noisy &&
      sameGeneration &&
      resumesSoFar < maxResumesPerTrack;
}
