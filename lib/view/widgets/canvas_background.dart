import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:video_player/video_player.dart';

import '../../controller/player_controller.dart';

/// Canvas: a muted 8-second loop of the song's official video, full-bleed
/// behind Now Playing (like Spotify). Loads only while Now Playing is open,
/// follows play/pause and fades in once ready; songs without an official
/// video simply keep the usual animated backdrop. Android/iOS only.
class CanvasBackground extends StatefulWidget {
  final PlayerController player;

  /// False hides it (lyrics or queue on screen) without dropping the video.
  final bool visible;

  /// Told whether a video is ready for the current song, so Now Playing can
  /// swap the cover for it (and bring the cover back when there's none).
  final ValueChanged<bool>? onReadyChanged;

  const CanvasBackground({
    super.key,
    required this.player,
    required this.visible,
    this.onReadyChanged,
  });

  static bool get supported =>
      debugSupportedOverride ?? (Platform.isAndroid || Platform.isIOS);

  /// Solo para pruebas: simula Android/iOS en la VM de tests.
  @visibleForTesting
  static bool? debugSupportedOverride;

  /// Canciones cuyo Canvas falló en esta sesión: no se reintenta (evita el
  /// parpadeo carátula → negro → carátula).
  static final Set<String> _failedTracks = {};

  @visibleForTesting
  static void debugResetFailures() => _failedTracks.clear();


  @override
  State<CanvasBackground> createState() => _CanvasBackgroundState();
}

class _CanvasBackgroundState extends State<CanvasBackground> {
  static const Duration _loop = Duration(seconds: 8);

  VideoPlayerController? _video;
  String? _trackId;
  Duration _start = Duration.zero;
  bool _ready = false;
  int _loadId = 0;

  /// Vigilancia: si el video deja de avanzar (se cortó la fuente, error
  /// silencioso, textura perdida) se descarta y vuelve la carátula.
  Timer? _watchdog;
  Duration _lastPos = Duration.zero;
  int _stalledTicks = 0;
  static const Duration _watchEvery = Duration(seconds: 2);
  static const int _stallLimit = 3; // ~6 s sin avanzar

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayer);
    _onPlayer();
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayer);
    _watchdog?.cancel();
    _loadId++;
    unawaited(_video?.dispose());
    super.dispose();
  }

  void _onPlayer() {
    final track = widget.player.currentTrack;
    if (track?.id != _trackId) {
      _trackId = track?.id;
      unawaited(_load());
      return;
    }
    final v = _video;
    if (v == null || !_ready) return;
    if (widget.player.isPlaying && !v.value.isPlaying) {
      unawaited(v.play());
    } else if (!widget.player.isPlaying && v.value.isPlaying) {
      unawaited(v.pause());
    }
  }

  Future<void> _load() async {
    final id = ++_loadId;
    final old = _video;
    _video = null;
    if (mounted && _ready) {
      setState(() => _ready = false);
      _report(false);
    }
    _ready = false;
    unawaited(old?.dispose());

    final track = widget.player.currentTrack;
    if (track == null || !CanvasBackground.supported) return;
    if (CanvasBackground._failedTracks.contains(track.id)) return;
    final uri = await widget.player.resolveCanvas(track);
    if (uri == null || id != _loadId || !mounted) return;

    final v = VideoPlayerController.networkUrl(
      uri,
      // Android: keeps the muted video from taking audio focus from the music.
      // iOS: mixWithOthers puts the shared audio session in "mix" mode, and
      // iOS then hides Apolo from the lock screen / Control Center.
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: !Platform.isIOS),
    );
    try {
      await v.initialize();
      if (id != _loadId || !mounted) {
        await v.dispose();
        return;
      }
      await v.setVolume(0);
      final total = v.value.duration;
      // Somewhere past the intro, where the video is usually going.
      var start = total * 0.3;
      if (start + _loop > total) start = Duration.zero;
      _start = start;
      await v.seekTo(start);
      v.addListener(() => _onVideo(v));
      if (widget.player.isPlaying) await v.play();
      if (id != _loadId || !mounted) {
        await v.dispose();
        return;
      }
      setState(() {
        _video = v;
        _ready = true;
      });
      _report(true);
      _startWatchdog(v);
    } catch (_) {
      await v.dispose();
    }
  }

  /// Outside the current frame: the parent may be building right now.
  void _report(bool ready) {
    final cb = widget.onReadyChanged;
    if (cb == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _ready == ready) cb(ready);
    });
  }

  /// El video falló: se quita y la carátula y el fondo vuelven.
  void _fail(VideoPlayerController v) {
    if (v != _video) return;
    final id = _trackId;
    if (id != null) CanvasBackground._failedTracks.add(id);
    _watchdog?.cancel();
    _watchdog = null;
    _video = null;
    _ready = false;
    unawaited(v.dispose().catchError((_) {}));
    if (mounted) setState(() {});
    _report(false);
  }

  void _onVideo(VideoPlayerController v) {
    if (v != _video) return;
    if (v.value.hasError) {
      _fail(v);
      return;
    }
    _keepLooping(v);
  }

  void _startWatchdog(VideoPlayerController v) {
    _watchdog?.cancel();
    _lastPos = v.value.position;
    _stalledTicks = 0;
    _watchdog = Timer.periodic(_watchEvery, (_) {
      if (v != _video || !_ready) return;
      if (v.value.hasError) {
        _fail(v);
        return;
      }
      // En pausa no se vigila: el video también está pausado a propósito.
      if (!widget.player.isPlaying) {
        _stalledTicks = 0;
        _lastPos = v.value.position;
        return;
      }
      final pos = v.value.position;
      final moved = (pos - _lastPos).abs() > const Duration(milliseconds: 150);
      _lastPos = pos;
      if (moved && !v.value.isBuffering) {
        _stalledTicks = 0;
        return;
      }
      _stalledTicks++;
      if (_stalledTicks >= _stallLimit) _fail(v);
    });
  }

  void _keepLooping(VideoPlayerController v) {
    if (v != _video) return;
    final pos = v.value.position;
    if (pos >= _start + _loop || v.value.isCompleted) {
      unawaited(v.seekTo(_start));
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _video;
    final show = _ready && v != null && widget.visible;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: show ? 1 : 0,
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOut,
        child: v == null || !_ready
            ? const SizedBox.expand()
            : Stack(
                fit: StackFit.expand,
                children: [
                  FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: v.value.size.width,
                      height: v.value.size.height,
                      child: VideoPlayer(v),
                    ),
                  ),
                  // Keeps titles and controls readable over any video.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x59000000),
                          Color(0x14000000),
                          Color(0x99000000),
                          Color(0xE6000000),
                        ],
                        stops: [0, 0.35, 0.7, 1],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
