import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../dto/track_dto.dart';
import 'android_auto_tree.dart';

/// Background AudioHandler backed by `audio_service` + `just_audio`.
/// Powers continuous background playback when the app is closed/swiped away
/// and renders the native Apple Music-style media controls on the lock screen
/// and notification shade (artwork, scrubber, previous / play-pause / next).
class ApoloAudioHandler extends BaseAudioHandler with SeekHandler {
  /// System equalizer attached to the player (Android only).
  final AndroidEqualizer equalizer = AndroidEqualizer();

  /// v1.0.14 · Normalización de volumen (LoudnessEnhancer de Android). Va en
  /// el mismo pipeline del reproductor, así que también suena en Android
  /// Auto sin la app abierta.
  final AndroidLoudnessEnhancer loudness = AndroidLoudnessEnhancer();

  /// iOS: start as soon as AVPlayer can play instead of waiting to buffer
  /// a large chunk first (that wait made every song take seconds to begin).
  static const AudioLoadConfiguration loadConfiguration =
      AudioLoadConfiguration(
        darwinLoadControl: DarwinLoadControl(
          automaticallyWaitsToMinimizeStalling: false,
        ),
      );

  late final AudioPlayer player = AudioPlayer(
    audioLoadConfiguration: loadConfiguration,
    audioPipeline: AudioPipeline(
      androidAudioEffects: Platform.isAndroid ? [loudness, equalizer] : const [],
    ),
  );

  /// v1.0.5: «Hey Google, reproduce … en Pulso Music» (MediaSession
  /// `playFromSearch`: Asistente, Android Auto). Si llega antes de que la app
  /// termine de iniciar, se guarda y se entrega al registrar el manejador.
  Future<void> Function(String query, Map<String, dynamic>? extras)?
  _onPlayFromSearch;
  ({String query, Map<String, dynamic>? extras})? _pendingSearch;

  set onPlayFromSearch(
    Future<void> Function(String query, Map<String, dynamic>? extras)? h,
  ) {
    _onPlayFromSearch = h;
    final p = _pendingSearch;
    if (h != null && p != null) {
      _pendingSearch = null;
      unawaited(h(p.query, p.extras));
    }
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final h = _onPlayFromSearch;
    if (h == null) {
      _pendingSearch = (query: query, extras: extras);
      return;
    }
    await h(query, extras);
  }

  // ------------------------------------------ v1.0.9 · Android Auto (diseño)

  /// Máximo de ítems por carpeta (Android Auto recomienda listas cortas).
  static const int autoLimit = 100;

  /// Canciones de cada carpeta: «recent», «downloads», «liked», «forgotten»,
  /// «discoveries», «replay» y «playlist:<id>». La app lo conecta con el
  /// historial, las descargas, los Me gusta y los descubrimientos.
  List<TrackDto> Function(String folder)? autoTracks;

  /// Estaciones reales del usuario (estilos detectados).
  List<AutoStation> Function()? autoStations;

  /// Playlists del usuario.
  List<AutoPlaylist> Function()? autoPlaylists;

  /// Reproduce [queue] empezando en [index] (la cola de esa carpeta).
  Future<void> Function(List<TrackDto> queue, int index)? onAutoPlayQueue;

  /// Órdenes del DJ desde el carro: `dj:start`, `dj:switch`,
  /// `dj:mood:<ánimo>` y `style:<id>`.
  Future<void> Function(String command)? onAutoCommand;

  /// Id de un ítem de canción: `carpeta/idDeLaCanción`.
  static String autoItemId(String folder, String trackId) =>
      AutoTree.itemId(folder, trackId);

  static (String?, String) parseAutoItemId(String mediaId) =>
      AutoTree.parseItemId(mediaId);

  // ------------------------------------- v1.0.12 · búsqueda en Android Auto

  /// Lupa / micrófono de la pantalla del carro. La app lo conecta con
  /// [AutoSearch.resolve] (biblioteca primero, luego YouTube Music).
  Future<List<TrackDto>> Function(String query)? autoSearch;

  /// Últimos resultados: al tocar uno, suena con el resto como cola.
  List<TrackDto> _lastSearch = const [];
  List<TrackDto> get lastSearchResults => _lastSearch;

  /// Acciones que la sesión anuncia siempre (Android Auto muestra la
  /// búsqueda y el dictado solo si existe ACTION_PLAY_FROM_SEARCH).
  static const Set<MediaAction> baseSystemActions = {
    MediaAction.seek,
    MediaAction.seekForward,
    MediaAction.seekBackward,
    MediaAction.skipToNext,
    MediaAction.skipToPrevious,
    MediaAction.playPause,
    MediaAction.playFromSearch,
    MediaAction.prepareFromSearch,
    MediaAction.playFromMediaId,
    MediaAction.skipToQueueItem,
    // v1.0.14: aleatorio y repetir de la pantalla de bloqueo / notificación.
    MediaAction.setShuffleMode,
    MediaAction.setRepeatMode,
  };

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final fn = autoSearch;
    if (fn == null || query.trim().isEmpty) return const [];
    try {
      final found = await fn(query).timeout(const Duration(seconds: 9));
      final seen = <String>{};
      _lastSearch = [
        for (final t in found)
          if (t.id.isNotEmpty && seen.add(t.id)) t,
      ].take(autoLimit).toList();
    } catch (_) {
      _lastSearch = const [];
    }
    return AutoTree.folder(AutoIds.search, _lastSearch);
  }

  List<TrackDto> _folderTracks(String folder, {int limit = autoLimit}) {
    if (folder == AutoIds.search) return _lastSearch.take(limit).toList();
    try {
      final all = autoTracks?.call(folder) ?? const <TrackDto>[];
      final seen = <String>{};
      return [
        for (final t in all)
          if (t.id.isNotEmpty && seen.add(t.id)) t,
      ].take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  List<AutoStation> _stations() {
    try {
      return autoStations?.call() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  List<AutoPlaylist> _playlists() {
    try {
      return autoPlaylists?.call() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Árbol de la pantalla del carro: 4 pestañas (Inicio, Biblioteca, Sin
  /// conexión, DJ Pulso) con secciones visuales y canciones reales.
  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    switch (parentMediaId) {
      case AudioService.browsableRootId:
        return AutoTree.roots();
      case AudioService.recentRootId:
        return AutoTree.folder(
          AutoIds.recent,
          _folderTracks(AutoIds.recent).take(10).toList(),
        );
      case AutoIds.rootHome:
        return AutoTree.home(
          stations: _stations(),
          replay: _folderTracks(AutoIds.replay, limit: 12),
          discoveries: _folderTracks(AutoIds.discoveries, limit: 12),
        );
      case AutoIds.rootLibrary:
        return AutoTree.library(playlists: _playlists());
      case AutoIds.rootOffline:
        return AutoTree.offline(
          downloads: _folderTracks(AutoIds.downloads, limit: 300),
          limit: autoLimit,
          carMix: _folderTracks(AutoIds.carMix).length,
        );
      case AutoIds.rootDj:
        return AutoTree.dj(
          stations: _stations(),
          upNext: _folderTracks(AutoIds.upNext).length,
        );
    }
    if (parentMediaId == autoDj) {
      return AutoTree.dj(
        stations: _stations(),
        upNext: _folderTracks(AutoIds.upNext).length,
      );
    }
    if (parentMediaId.startsWith(AutoIds.playlistPrefix)) {
      final id = parentMediaId.substring(AutoIds.playlistPrefix.length);
      final folder = 'playlist:$id';
      final tracks = _folderTracks(folder);
      return [
        AutoTree.card(
          parentMediaId,
          'Reproducir playlist',
          AutoIds.artPulso,
          subtitle: '${tracks.length} canciones',
          group: 'Playlist',
        ),
        ...AutoTree.folder(folder, tracks),
      ];
    }
    if (AutoTree.isFolder(parentMediaId)) {
      return AutoTree.folder(parentMediaId, _folderTracks(parentMediaId));
    }
    return const [];
  }

  /// Compatibilidad: id antiguo del ítem «Iniciar DJ».
  static const String autoDj = 'dj';

  /// Un toque en la pantalla del carro: canción (con la cola de su
  /// carpeta), DJ, estación, ánimo, playlist o «Reproducir todo sin conexión».
  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    if (mediaId == AutoIds.djStart ||
        mediaId == autoDj ||
        mediaId == '$autoDj/$autoDj') {
      await onAutoCommand?.call('dj:start');
      return;
    }
    if (mediaId == AutoIds.djSwitch) {
      await onAutoCommand?.call('dj:switch');
      return;
    }
    if (mediaId.startsWith(AutoIds.moodPrefix)) {
      await onAutoCommand?.call(
        'dj:mood:${mediaId.substring(AutoIds.moodPrefix.length)}',
      );
      return;
    }
    if (mediaId.startsWith(AutoIds.activityPrefix)) {
      await onAutoCommand?.call(
        'dj:activity:${mediaId.substring(AutoIds.activityPrefix.length)}',
      );
      return;
    }
    if (mediaId.startsWith(AutoIds.stylePrefix)) {
      await onAutoCommand?.call(
        'style:${mediaId.substring(AutoIds.stylePrefix.length)}',
      );
      return;
    }
    if (mediaId == AutoIds.offlineAll) {
      final all = _folderTracks(AutoIds.downloads, limit: 300)..shuffle();
      if (all.isNotEmpty) await onAutoPlayQueue?.call(all, 0);
      return;
    }
    if (mediaId.startsWith(AutoIds.playlistPrefix)) {
      final list = _folderTracks(
        'playlist:${mediaId.substring(AutoIds.playlistPrefix.length)}',
      );
      if (list.isNotEmpty) await onAutoPlayQueue?.call(list, 0);
      return;
    }
    final (folder, trackId) = parseAutoItemId(mediaId);
    // v1.0.13: tocar una canción de «A continuación» salta a ella SIN
    // reemplazar la cola.
    if (folder == AutoIds.upNext) {
      final i = _folderTracks(
        AutoIds.upNext,
      ).indexWhere((t) => t.id == trackId);
      if (i >= 0) await onSkipToQueueItem?.call(i + 1);
      return;
    }
    final folders = folder != null
        ? [folder]
        : const [
            AutoIds.recent,
            AutoIds.downloads,
            AutoIds.liked,
            AutoIds.replay,
            AutoIds.discoveries,
            AutoIds.forgotten,
          ];
    for (final f in folders) {
      final list = _folderTracks(f);
      final i = list.indexWhere((t) => t.id == trackId);
      if (i >= 0) {
        await onAutoPlayQueue?.call(list, i);
        return;
      }
    }
  }

  Future<void> Function()? onSkipNext;
  Future<void> Function()? onSkipPrevious;

  // ------------------------------- v1.0.13 · cola nativa del MediaSession

  /// Salta a la canción [offset] posiciones después de la actual (0 = la
  /// actual). La app lo conecta con PlayerController.jumpToIndex.
  Future<void> Function(int offset)? onSkipToQueueItem;

  /// Máximo de canciones publicadas en la cola nativa (actual + próximas).
  static const int queueWindow = 30;
  String _queueSig = '';
  bool _queuePublished = false;

  /// Ítems de la cola nativa: la actual y las próximas (ventana corta).
  static List<MediaItem> queueItems(List<TrackDto> tracks, int currentIndex) {
    if (currentIndex < 0 || currentIndex >= tracks.length) return const [];
    final end = (currentIndex + queueWindow).clamp(0, tracks.length);
    return [
      for (final t in tracks.sublist(currentIndex, end))
        AutoTree.track(AutoIds.upNext, t, group: 'A continuación'),
    ];
  }

  /// Mantiene sincronizada la cola del MediaSession (Android Auto y la
  /// notificación la muestran). Solo publica si cambió.
  void syncQueue(List<TrackDto> tracks, int currentIndex) {
    try {
      // Firma barata primero (el reproductor avisa muchas veces por segundo).
      final end = currentIndex < 0 || currentIndex >= tracks.length
          ? currentIndex
          : (currentIndex + queueWindow).clamp(0, tracks.length);
      final sb = StringBuffer();
      for (var i = currentIndex < 0 ? 0 : currentIndex; i < end; i++) {
        sb
          ..write(tracks[i].id)
          ..write('|');
      }
      final sig = sb.toString();
      if (sig == _queueSig) return;
      _queueSig = sig;
      final items = queueItems(tracks, currentIndex);
      _queuePublished = items.isNotEmpty;
      queue.add(items);
      if (items.isNotEmpty) {
        playbackState.add(playbackState.value.copyWith(queueIndex: 0));
      }
    } catch (_) {}
  }

  /// Tocar una canción de la cola en la pantalla del carro.
  @override
  Future<void> skipToQueueItem(int index) async {
    await onSkipToQueueItem?.call(index);
  }

  // ------------------- v1.0.14 · controles fuera de la app (bloqueo/notif.)

  /// «Play» desde fuera de la app cuando el reproductor quedó sin canción
  /// cargada (idle: tras un error, un stop o que Android liberó el audio).
  /// La app lo conecta con PlayerController.playFromSystem.
  Future<void> Function()? onPlayRequest;

  /// v1.0.16: guardar la sesión antes de que la app se cierre.
  Future<void> Function()? onBeforeTaskRemoved;

  /// Botón aleatorio (pantalla de bloqueo, notificación, Bluetooth, Auto).
  Future<void> Function(bool enabled)? onSetShuffle;

  /// Botón repetir (fuera de la app).
  Future<void> Function(AudioServiceRepeatMode mode)? onSetRepeat;

  bool _shuffle = false;
  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  bool get shuffleEnabled => _shuffle;
  AudioServiceRepeatMode get repeatMode => _repeat;

  /// La app avisa el estado real de aleatorio / repetir para el ícono.
  void setShuffleState(bool value, {AudioServiceRepeatMode? repeat}) {
    final r = repeat ?? _repeat;
    if (_shuffle == value && _repeat == r) return;
    _shuffle = value;
    _repeat = r;
    _broadcastState(player.playbackEvent);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode != AudioServiceShuffleMode.none;
    _shuffle = on;
    _broadcastState(player.playbackEvent);
    await onSetShuffle?.call(on);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode;
    _broadcastState(player.playbackEvent);
    await onSetRepeat?.call(repeatMode);
  }

  /// Star button in the notification / lock screen: adds or removes the
  /// current song from "Favoritos".
  Future<void> Function()? onToggleFavorite;
  static const String favoriteAction = 'favorite';
  bool _favorite = false;

  // v1.0.8 · botones personalizados de Android Auto / notificación.
  static const String likeAction = 'com.nexodigital.pulsomusic.action.LIKE';
  static const String dislikeAction =
      'com.nexodigital.pulsomusic.action.DISLIKE';
  static const String djSwitchVibeAction =
      'com.nexodigital.pulsomusic.action.DJ_SWITCH_VIBE';
  bool _liked = false;
  bool _djActive = false;

  /// Alterna «Me gusta» en la canción actual.
  Future<void> Function()? onToggleLike;

  /// Marca «No me gusta» la canción actual y salta a la siguiente.
  Future<void> Function()? onDislike;

  /// «Cambiar vibra» del DJ (o iniciar el DJ si no está activo).
  Future<void> Function()? onDjSwitchVibe;

  /// Me gusta de la canción actual: cambia el ícono (relleno / contorno).
  void setLiked(bool value) {
    if (_liked == value) return;
    _liked = value;
    _broadcastState(player.playbackEvent);
  }

  /// Vuelve a publicar el estado (y sus botones) actual.
  void refreshControls() => _broadcastState(player.playbackEvent);

  bool get liked => _liked;
  bool get djActive => _djActive;

  /// DJ Pulso activo: muestra (y prioriza) el botón «Cambiar vibra».
  void setDjActive(bool value) {
    if (_djActive == value) return;
    _djActive = value;
    _broadcastState(player.playbackEvent);
  }

  /// Botones personalizados según el estado actual. Con el DJ activo
  /// «Cambiar vibra» va primero (junto a los controles de transporte); si no,
  /// queda al final para poder iniciar o cambiar la vibra del DJ.
  static List<MediaControl> customControls({
    required bool liked,
    required bool djActive,
  }) {
    final like = MediaControl.custom(
      androidIcon: liked
          ? 'drawable/ic_aa_thumb_up_filled'
          : 'drawable/ic_aa_thumb_up_outline',
      label: liked ? 'Quitar Me gusta' : 'Me gusta',
      name: likeAction,
    );
    final dislike = MediaControl.custom(
      androidIcon: 'drawable/ic_aa_thumb_down',
      label: 'No me gusta',
      name: dislikeAction,
    );
    final vibe = MediaControl.custom(
      androidIcon: 'drawable/ic_aa_dj_vibe',
      label: djActive ? 'Cambiar vibra' : 'DJ Pulso',
      name: djSwitchVibeAction,
    );
    return djActive ? [vibe, like, dislike] : [like, dislike, vibe];
  }

  /// Shows the star filled or empty for the current song.
  void setFavorite(bool value) {
    if (_favorite == value) return;
    _favorite = value;
    _broadcastState(player.playbackEvent);
  }

  /// True while the app swaps one song for the next. The player is briefly
  /// paused/idle then, but we keep telling Android we're playing: with
  /// `androidStopForegroundOnPause` a reported pause drops the foreground
  /// service, and with the screen locked Android won't let the app start it
  /// again (nor reach the network reliably), so the next song never started
  /// until the user pressed play.
  bool _transitioning = false;

  /// Bumps on every pause request (notification, headphones, app button),
  /// so a song still loading knows not to start on its own.
  int pauseCount = 0;

  /// Keeps the media session "playing" while the next song loads.
  void beginTransition() {
    if (_transitioning) return;
    _transitioning = true;
    _broadcastState(player.playbackEvent);
  }

  /// Ends [beginTransition]; the real player state is reported again.
  void endTransition() {
    if (!_transitioning) return;
    _transitioning = false;
    _broadcastState(player.playbackEvent);
  }

  ApoloAudioHandler() {
    // v1.0.12: desde el arranque (aún sin música) se anuncia la búsqueda.
    playbackState.add(
      playbackState.value.copyWith(systemActions: baseSystemActions),
    );
    player.playbackEventStream.listen(_broadcastState);
    player.playerStateStream.listen(
      (_) => _broadcastState(player.playbackEvent),
    );
    player.durationStream.listen((dur) {
      final current = mediaItem.value;
      if (current == null || dur == null) return;
      final fixed = current.id.startsWith(TrackDto.localPrefix)
          ? dur
          : saneDuration(dur, current.duration);
      if (fixed != null && fixed != current.duration) {
        mediaItem.add(current.copyWith(duration: fixed));
      }
    });
  }

  /// Publishes rich metadata (title, artist, album, duration, artwork) to the
  /// OS MediaSession for the lock screen and notification media widget.
  void updateNowPlaying(TrackDto track, {Uri? artUri, Duration? duration}) {
    final resolvedDuration =
        duration ??
        (track.durationSeconds != null && track.durationSeconds! > 0
            ? Duration(seconds: track.durationSeconds!)
            : null);

    mediaItem.add(
      MediaItem(
        id: track.id,
        title: track.title,
        artist: track.artistLine.isNotEmpty ? track.artistLine : 'Pulso Music',
        album: track.album?.name ?? 'Pulso Music',
        duration: resolvedDuration,
        artUri: artUri,
      ),
    );
  }

  void _broadcastState(PlaybackEvent event) {
    try {
      final playing = player.playing || _transitioning;
      var procState =
          const {
            ProcessingState.idle: AudioProcessingState.idle,
            ProcessingState.loading: AudioProcessingState.loading,
            ProcessingState.buffering: AudioProcessingState.buffering,
            ProcessingState.ready: AudioProcessingState.ready,
            ProcessingState.completed: AudioProcessingState.completed,
          }[player.processingState] ??
          AudioProcessingState.idle;
      if (_transitioning && procState != AudioProcessingState.ready) {
        procState = AudioProcessingState.buffering;
      }

      playbackState.add(
        playbackState.value.copyWith(
          controls: [
            MediaControl.skipToPrevious,
            playing ? MediaControl.pause : MediaControl.play,
            MediaControl.skipToNext,
            MediaControl.custom(
              androidIcon: _favorite
                  ? 'drawable/ic_notif_star'
                  : 'drawable/ic_notif_star_outline',
              label: _favorite ? 'Quitar de Favoritos' : 'Agregar a Favoritos',
              name: favoriteAction,
            ),
            // v1.0.8: Me gusta, No me gusta y Cambiar vibra (Android Auto).
            ...customControls(liked: _liked, djActive: _djActive),
          ],
          systemActions: baseSystemActions,
          androidCompactActionIndices: const [0, 1, 2],
          processingState: procState,
          playing: playing,
          updatePosition: player.position,
          bufferedPosition: player.bufferedPosition,
          speed: player.speed,
          // v1.0.13: la cola publicada siempre empieza en la actual.
          queueIndex: _queuePublished ? 0 : (event.currentIndex ?? 0),
          shuffleMode: _shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
          repeatMode: _repeat,
        ),
      );
    } catch (_) {}
  }

  @override
  Future<void> play() async {
    // v1.0.14: sin canción cargada, player.play() no hacía nada (el botón
    // de la notificación / pantalla de bloqueo parecía muerto).
    final req = onPlayRequest;
    if (req != null && player.processingState == ProcessingState.idle) {
      await req();
      return;
    }
    unawaited(player.play());
  }

  @override
  Future<void> pause() {
    pauseCount++;
    _transitioning = false;
    return player.pause();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (onSkipNext != null) {
      await onSkipNext!();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (onSkipPrevious != null) {
      await onSkipPrevious!();
    }
  }

  @override
  Future<void> stop() async {
    _transitioning = false;
    await player.stop();
    await super.stop();
  }

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    if (name == favoriteAction) {
      await onToggleFavorite?.call();
      return null;
    }
    if (name == likeAction) {
      await onToggleLike?.call();
      return null;
    }
    if (name == dislikeAction) {
      await onDislike?.call();
      return null;
    }
    if (name == djSwitchVibeAction) {
      await onDjSwitchVibe?.call();
      return null;
    }
    return super.customAction(name, extras);
  }

  @override
  Future<void> onTaskRemoved() async {
    // v1.0.16: guardar cola, canción y segundo antes de cerrar.
    try {
      await onBeforeTaskRemoved?.call();
    } catch (_) {}
    // Keep music playing in background when the user closes/swipes away the app.
    if (!player.playing) {
      await stop();
    }
  }
}

/// The player's [reported] length unless it is far from the [expected] one
/// (YouTube's metadata). AVPlayer on iOS sometimes reports twice the real
/// length for YouTube's fragmented .m4a audio.
Duration? saneDuration(Duration? reported, Duration? expected) {
  if (reported == null || expected == null || expected <= Duration.zero) {
    return reported;
  }
  final diff = (reported - expected).inMilliseconds.abs();
  return diff > expected.inMilliseconds * 0.25 ? expected : reported;
}
