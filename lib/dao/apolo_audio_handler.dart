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

  Future<void> Function()? onSkipNext;
  Future<void> Function()? onSkipPrevious;

  /// Star button in the notification / lock screen: adds or removes the
  /// current song from "Favoritos".
  Future<void> Function()? onToggleFavorite;
  static const String favoriteAction = 'favorite';
  bool _favorite = false;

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
