import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../dto/track_dto.dart';

/// Background AudioHandler backed by `audio_service` + `just_audio`.
/// Powers continuous background playback when the app is closed/swiped away
/// and renders the native Apple Music-style media controls on the lock screen
/// and notification shade (artwork, scrubber, previous / play-pause / next).
class ApoloAudioHandler extends BaseAudioHandler with SeekHandler {
  /// System equalizer attached to the player (Android only).
  final AndroidEqualizer equalizer = AndroidEqualizer();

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
      androidAudioEffects: Platform.isAndroid ? [equalizer] : const [],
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

  // ------------------------------------------------ v1.0.7 · Android Auto

  /// Carpetas de la pantalla del carro.
  static const String autoRecent = 'recent';
  static const String autoDownloads = 'downloads';
  static const String autoLiked = 'liked';
  static const String autoDj = 'dj';

  /// Máximo de ítems por carpeta (Android Auto recomienda listas cortas).
  static const int autoLimit = 100;

  /// Canciones de cada carpeta («recent», «downloads», «liked»). La app lo
  /// conecta con el historial, las descargas y los Me gusta.
  List<TrackDto> Function(String folder)? autoTracks;

  /// Reproduce [queue] empezando en [index] (la cola de esa carpeta).
  Future<void> Function(List<TrackDto> queue, int index)? onAutoPlayQueue;

  /// «Iniciar DJ» desde la pantalla del carro.
  Future<void> Function()? onAutoStartDj;

  static const Map<String, String> _autoTitles = {
    autoRecent: 'Recientes',
    autoDownloads: 'Descargadas',
    autoLiked: 'Me gusta',
    autoDj: 'DJ Pulso',
  };

  /// Id de un ítem de canción: `carpeta/idDeLaCanción`.
  static String autoItemId(String folder, String trackId) => '$folder/$trackId';

  /// (carpeta, idDeLaCanción) de un ítem; la carpeta es null si el id es
  /// solo el de una canción.
  static (String?, String) parseAutoItemId(String mediaId) {
    final i = mediaId.indexOf('/');
    if (i > 0) {
      final folder = mediaId.substring(0, i);
      if (_autoTitles.containsKey(folder)) {
        return (folder, mediaId.substring(i + 1));
      }
    }
    return (null, mediaId);
  }

  static MediaItem autoFolderItem(String id) => MediaItem(
    id: id,
    title: _autoTitles[id] ?? id,
    playable: id == autoDj,
    extras: const {
      // Lista (no cuadrícula) para carpetas y canciones en Android Auto.
      'android.media.browse.CONTENT_STYLE_BROWSABLE_HINT': 1,
      'android.media.browse.CONTENT_STYLE_PLAYABLE_HINT': 1,
    },
  );

  static MediaItem autoTrackItem(String folder, TrackDto t) {
    final art = t.thumbs.isEmpty ? null : t.thumbs.last.url;
    return MediaItem(
      id: autoItemId(folder, t.id),
      title: t.title,
      artist: t.artistLine,
      album: t.album?.name,
      duration: t.durationSeconds == null || t.durationSeconds! <= 0
          ? null
          : Duration(seconds: t.durationSeconds!),
      artUri: art != null && art.startsWith('http') ? Uri.tryParse(art) : null,
      playable: true,
    );
  }

  List<TrackDto> _folderTracks(String folder) {
    try {
      final all = autoTracks?.call(folder) ?? const <TrackDto>[];
      final seen = <String>{};
      return [
        for (final t in all)
          if (t.id.isNotEmpty && seen.add(t.id)) t,
      ].take(autoLimit).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Árbol de la pantalla del carro: raíz con 4 entradas y, dentro de cada
  /// carpeta, sus canciones reales (reproducibles).
  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    if (parentMediaId == AudioService.browsableRootId ||
        parentMediaId == AudioService.recentRootId) {
      if (parentMediaId == AudioService.recentRootId) {
        return [
          for (final t in _folderTracks(autoRecent).take(10))
            autoTrackItem(autoRecent, t),
        ];
      }
      return [
        autoFolderItem(autoRecent).copyWith(playable: false),
        autoFolderItem(autoDownloads).copyWith(playable: false),
        autoFolderItem(autoLiked).copyWith(playable: false),
        // DJ: ítem reproducible directo.
        MediaItem(
          id: autoDj,
          title: 'DJ Pulso · Iniciar DJ',
          artist: 'Sets con tu música, sin parar',
          playable: true,
        ),
      ];
    }
    if (parentMediaId == autoDj) {
      return [
        const MediaItem(
          id: autoDj,
          title: 'Iniciar DJ',
          artist: 'DJ Pulso',
          playable: true,
        ),
      ];
    }
    if (_autoTitles.containsKey(parentMediaId)) {
      return [
        for (final t in _folderTracks(parentMediaId))
          autoTrackItem(parentMediaId, t),
      ];
    }
    return const [];
  }

  /// Un toque en la pantalla del carro: una canción (con la cola de su
  /// carpeta) o «Iniciar DJ».
  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    if (mediaId == autoDj || mediaId == '$autoDj/$autoDj') {
      await onAutoStartDj?.call();
      return;
    }
    final (folder, trackId) = parseAutoItemId(mediaId);
    final folders = folder != null
        ? [folder]
        : const [autoRecent, autoDownloads, autoLiked];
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
          systemActions: const {
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
            MediaAction.skipToNext,
            MediaAction.skipToPrevious,
            MediaAction.playPause,
          },
          androidCompactActionIndices: const [0, 1, 2],
          processingState: procState,
          playing: playing,
          updatePosition: player.position,
          bufferedPosition: player.bufferedPosition,
          speed: player.speed,
          queueIndex: event.currentIndex ?? 0,
        ),
      );
    } catch (_) {}
  }

  @override
  Future<void> play() async {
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
