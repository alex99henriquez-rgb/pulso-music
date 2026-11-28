import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../dao/apolo_audio_handler.dart';
import '../dao/art_dao.dart';
import '../dao/audio_proxy_dao.dart';
import '../dao/download_dao.dart';
import '../dao/stream_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/download_dto.dart';
import '../dto/stream_dto.dart';
import '../dto/track_dto.dart';

enum PlaybackRepeatMode { off, all, one }

/// Tracks the currently playing playlist or album so the user can jump back
/// to it from any tab or from the Now Playing sheet.
class ActiveCollectionContext {
  final String browseId;
  final bool isAlbum;
  final String title;

  const ActiveCollectionContext({
    required this.browseId,
    required this.isAlbum,
    required this.title,
  });
}

class PlayerController extends ChangeNotifier {
  final ApoloAudioHandler _audioHandler;
  final StreamDao _streamDao;
  final AudioProxyDao _audioProxy;
  final YtmDao _ytmDao;
  final DownloadDao _downloadDao;
  final ArtDao _artDao;

  AudioPlayer get _player => _audioHandler.player;

  List<TrackDto> _queue = [];
  int _currentIndex = -1;
  bool _loadingTrack = false;
  bool _isBuffering = false;
  bool _shuffle = false;
  PlaybackRepeatMode _repeat = PlaybackRepeatMode.off;
  bool _autoplayRadio = true;
  String? _error;
  String? _statusHint;
  ArtPaletteDto _palette = ArtPaletteDto.fallback;
  ResolvedAudioDto? _currentStream;
  ActiveCollectionContext? _activeCollection;
  int _playGeneration = 0;
  int _completedGeneration = -1;
  int _autoRecoveryAttempts = 0;
  Duration _lastKnownPosition = Duration.zero;
  Timer? _stallWatchdog;

  Duration _position = Duration.zero;
  Duration _buffered = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;

  final List<StreamSubscription<dynamic>> _subs = [];

  PlayerController(
    this._audioHandler,
    this._streamDao,
    this._audioProxy,
    this._ytmDao,
    this._downloadDao,
    this._artDao,
  ) {
    _audioHandler.onSkipNext = skipNext;
    _audioHandler.onSkipPrevious = skipPrevious;
    _initAudioSession();
    _subs.add(_player.positionStream.listen((pos) {
      _position = pos;
      if (pos > Duration.zero) {
        _lastKnownPosition = pos;
      }
      notifyListeners();
    }));
    _subs.add(_player.bufferedPositionStream.listen((buf) {
      _buffered = buf;
      notifyListeners();
    }));
    _subs.add(_player.durationStream.listen((dur) {
      if (dur != null) {
        _duration = dur;
        notifyListeners();
      }
    }));
    _subs.add(_player.playbackEventStream.listen(
      (_) {},
      onError: (Object err, StackTrace _) {
        _handlePlaybackStreamError(err);
      },
    ));
    _subs.add(_player.playerStateStream.listen((state) {
      _isPlaying = state.playing;
      final bufferingNow = state.processingState == ProcessingState.buffering ||
          state.processingState == ProcessingState.loading;
      _isBuffering = bufferingNow;

      if (bufferingNow && state.playing && !_loadingTrack) {
        _statusHint = 'Cargando audio...';
        _armStallWatchdog();
      } else {
        _cancelStallWatchdog();
        if (state.processingState == ProcessingState.ready) {
          _statusHint = null;
          _autoRecoveryAttempts = 0;
        }
      }

      if (_loadingTrack &&
          (state.playing || state.processingState == ProcessingState.ready)) {
        _loadingTrack = false;
      }
      if (state.processingState == ProcessingState.completed &&
          _completedGeneration != _playGeneration &&
          !_loadingTrack) {
        _completedGeneration = _playGeneration;
        unawaited(_onTrackCompleted());
      }
      notifyListeners();
    }));
  }

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}
  }

  TrackDto? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;

  List<TrackDto> get queue => List.unmodifiable(_queue);
  int get currentIndex => _currentIndex;
  bool get loadingTrack => _loadingTrack;
  bool get isBuffering => _isBuffering;
  bool get isPlaying => _isPlaying;
  bool get shuffle => _shuffle;
  PlaybackRepeatMode get repeat => _repeat;
  bool get autoplayRadio => _autoplayRadio;
  String? get error => _error;
  String? get statusHint => _statusHint;
  Duration get lastKnownPosition => _lastKnownPosition;
  ArtPaletteDto get palette => _palette;
  ResolvedAudioDto? get currentStream => _currentStream;
  ActiveCollectionContext? get activeCollection => _activeCollection;
  Duration get position => _position;
  Duration get buffered => _buffered;
  Duration get duration => _duration;

  Stream<Duration> get positionStream => _player.positionStream;

  Future<void> playTrack(
    TrackDto track, {
    List<TrackDto>? contextQueue,
    ActiveCollectionContext? collection,
  }) async {
    _activeCollection = collection;
    if (contextQueue != null && contextQueue.isNotEmpty) {
      _queue = List<TrackDto>.from(contextQueue);
      final idx = _queue.indexWhere((t) => t.id == track.id);
      if (idx >= 0) {
        _currentIndex = idx;
      } else {
        _queue.insert(0, track);
        _currentIndex = 0;
      }
    } else {
      _queue = [track];
      _currentIndex = 0;
    }
    await _loadAndPlayCurrent();

    // Seed radio automatically if playing a single track
    if ((contextQueue == null || contextQueue.length <= 1) && _autoplayRadio) {
      _appendRadio(track.id);
    }
  }

  Future<void> playQueue(
    List<TrackDto> tracks, {
    int startIndex = 0,
    bool shuffled = false,
    ActiveCollectionContext? collection,
  }) async {
    if (tracks.isEmpty) return;
    _activeCollection = collection;
    _queue = List<TrackDto>.from(tracks);
    _shuffle = shuffled;
    if (shuffled) {
      _queue.shuffle(Random());
      _currentIndex = 0;
    } else {
      _currentIndex = startIndex.clamp(0, _queue.length - 1);
    }
    await _loadAndPlayCurrent();
  }

  void addToQueue(TrackDto track) {
    _queue.add(track);
    notifyListeners();
  }

  void playNextInQueue(TrackDto track) {
    if (_queue.isEmpty) {
      playTrack(track);
      return;
    }
    final insertAt = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertAt, track);
    notifyListeners();
  }

  Future<void> jumpToIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _currentIndex = index;
    await _loadAndPlayCurrent();
  }

  Future<void> togglePlayPause() async {
    if (_isPlaying) {
      await _audioHandler.pause();
    } else {
      await _audioHandler.play();
    }
  }

  Future<void> seek(Duration pos) async {
    await _audioHandler.seek(pos);
  }

  Future<void> skipNext() async {
    if (_queue.isEmpty) return;
    if (_shuffle && _queue.length > 1) {
      final rng = Random();
      int nextIdx;
      do {
        nextIdx = rng.nextInt(_queue.length);
      } while (nextIdx == _currentIndex);
      _currentIndex = nextIdx;
      await _loadAndPlayCurrent();
      return;
    }
    if (_currentIndex + 1 < _queue.length) {
      _currentIndex++;
      await _loadAndPlayCurrent();
    } else if (_repeat == PlaybackRepeatMode.all) {
      _currentIndex = 0;
      await _loadAndPlayCurrent();
    }
  }

  Future<void> skipPrevious() async {
    if (_position.inSeconds > 3) {
      await _player.seek(Duration.zero);
      return;
    }
    if (_currentIndex > 0) {
      _currentIndex--;
      await _loadAndPlayCurrent();
    } else if (_repeat == PlaybackRepeatMode.all && _queue.isNotEmpty) {
      _currentIndex = _queue.length - 1;
      await _loadAndPlayCurrent();
    } else {
      await _player.seek(Duration.zero);
    }
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    notifyListeners();
  }

  void cycleRepeat() {
    _repeat = switch (_repeat) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.off,
    };
    notifyListeners();
  }

  void toggleAutoplayRadio() {
    _autoplayRadio = !_autoplayRadio;
    notifyListeners();
  }

  Future<void> _onTrackCompleted() async {
    if (_repeat == PlaybackRepeatMode.one) {
      await _audioHandler.seek(Duration.zero);
      await _audioHandler.play();
      return;
    }
    if (_currentIndex + 1 < _queue.length || _repeat == PlaybackRepeatMode.all || _shuffle) {
      await skipNext();
    }
  }

  void _armStallWatchdog() {
    _stallWatchdog?.cancel();
    final gen = _playGeneration;
    _stallWatchdog = Timer(const Duration(seconds: 9), () {
      if (gen != _playGeneration) return;
      if (!_isBuffering || !_isPlaying || _loadingTrack) return;
      _handlePlaybackStreamError(TimeoutException('Reproducción detenida por conexión lenta'));
    });
  }

  void _cancelStallWatchdog() {
    _stallWatchdog?.cancel();
    _stallWatchdog = null;
  }

  void _handlePlaybackStreamError(Object err) {
    final track = currentTrack;
    if (track == null || _loadingTrack) return;
    if (_currentStream?.isLocal == true) return;

    final resumePos = _position > Duration.zero ? _position : _lastKnownPosition;

    // Auto-recover up to 2 times from the exact timestamp where playback stalled,
    // switching to HLS if progressive streaming throttled/stalled.
    if (_autoRecoveryAttempts < 2) {
      _autoRecoveryAttempts++;
      final preferHls = _currentStream?.isHls == false;
      _statusHint = 'Reconectando desde ${_fmtShort(resumePos)}...';
      _error = null;
      notifyListeners();
      unawaited(
        _loadAndPlayCurrent(
          resumeAt: resumePos,
          forceHls: preferHls,
        ),
      );
      return;
    }

    _cancelStallWatchdog();
    _isBuffering = false;
    _statusHint = null;
    _error = 'La reproducción se detuvo en ${_fmtShort(resumePos)}. Toca Reintentar para continuar.';
    notifyListeners();
  }

  static String _fmtShort(Duration d) {
    final secs = d.inSeconds.clamp(0, 86400);
    return '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _loadAndPlayCurrent({
    Duration? resumeAt,
    bool forceHls = false,
  }) async {
    final track = currentTrack;
    if (track == null) return;
    final gen = ++_playGeneration;
    _cancelStallWatchdog();

    _loadingTrack = true;
    _isBuffering = false;
    _error = null;
    if (resumeAt == null) {
      _autoRecoveryAttempts = 0;
      _position = Duration.zero;
      _lastKnownPosition = Duration.zero;
      _statusHint = 'Cargando canción...';
    } else {
      _statusHint = 'Reconectando desde ${_fmtShort(resumeAt)}...';
    }
    _buffered = Duration.zero;
    _duration = Duration(seconds: track.durationSeconds ?? 0);
    notifyListeners();

    // Update lock screen / notification MediaItem right away
    _publishMediaItem(track);

    // Update dynamic Apple Music palette in background
    _updatePalette(track);

    try {
      // Pause safely instead of hard-stopping to avoid ExoPlayer race crashes
      // when transitioning between playlist tracks while minimized.
      try {
        if (_player.playing) {
          await _player.pause();
        }
      } catch (_) {}
      if (gen != _playGeneration) return;

      // 1. Offline downloaded file takes priority
      await _downloadDao.init();
      final offline = _downloadDao.getEntry(track.id);
      if (offline != null) {
        _currentStream = ResolvedAudioDto(
          sourceType: AudioSourceType.localFile,
          urlOrPath: offline.audioPath,
          durationMs: offline.durationMs,
          loudnessDb: offline.loudnessDb,
        );
        await _player.setFilePath(offline.audioPath);
        if (gen != _playGeneration) return;
        if (resumeAt != null && resumeAt > Duration.zero) {
          await _player.seek(resumeAt);
        }
        _loadingTrack = false;
        _statusHint = null;
        notifyListeners();
        unawaited(_audioHandler.play());
        return;
      }

      // 2. Online resolution: highest quality (256k AAC / 160k Opus / 128k AAC)
      // via local 127.0.0.1 range proxy -> fallback HLS
      final resolved = await _streamDao.resolveAudio(
        track.id,
        preferOpus: true,
        preferHls: forceHls,
      );
      if (gen != _playGeneration) return;
      _currentStream = resolved;

      try {
        if (resolved.isHls) {
          await _player.setAudioSource(
            AudioSource.uri(
              Uri.parse(resolved.urlOrPath),
              headers: resolved.headers,
            ),
          );
        } else {
          final proxyUri = await _audioProxy.register(resolved);
          if (gen != _playGeneration) return;
          await _player.setAudioSource(AudioSource.uri(proxyUri));
        }
      } catch (_) {
        // Fallback to VISIONOS HLS if progressive proxy failed
        if (!resolved.isHls) {
          final hls = await _streamDao.resolveHlsAudio(track.id);
          if (gen != _playGeneration) return;
          _currentStream = hls;
          await _player.setAudioSource(
            AudioSource.uri(Uri.parse(hls.urlOrPath), headers: hls.headers),
          );
        } else {
          rethrow;
        }
      }

      if (gen != _playGeneration) return;
      if (resumeAt != null && resumeAt > Duration.zero) {
        await _player.seek(resumeAt);
      }
      // Clear loading BEFORE triggering play(): just_audio's play() Future
      // does not resolve until playback finishes or pauses.
      _loadingTrack = false;
      _statusHint = null;
      notifyListeners();
      unawaited(_audioHandler.play());
    } on PlayerInterruptedException {
      // Normal when user or playlist rapidly switches tracks; ignore cleanly.
    } catch (e) {
      if (gen == _playGeneration) {
        _statusHint = null;
        _error = _friendlyError(e);
      }
    } finally {
      if (gen == _playGeneration && _loadingTrack) {
        _loadingTrack = false;
        notifyListeners();
      }
    }
  }

  /// Retries loading and playing the current track from where it left off.
  Future<void> retryCurrent() {
    final resumePos = _position > Duration.zero ? _position : _lastKnownPosition;
    _autoRecoveryAttempts = 0;
    return _loadAndPlayCurrent(
      resumeAt: resumePos > Duration.zero ? resumePos : null,
      forceHls: _currentStream?.isHls == false && resumePos > Duration.zero,
    );
  }

  static String _friendlyError(Object e) {
    final msg = e.toString();
    if (e is SocketException ||
        e is TimeoutException ||
        msg.contains('SocketException') ||
        msg.contains('Failed host lookup') ||
        msg.contains('ClientException') ||
        msg.contains('HandshakeException') ||
        msg.contains('Connection refused') ||
        msg.contains('Network is unreachable')) {
      return 'Sin conexión a internet. Verifica tu red o reproduce canciones descargadas en Biblioteca.';
    }
    return 'No se pudo reproducir esta canción. Intenta de nuevo.';
  }

  void _publishMediaItem(TrackDto track) {
    try {
      Uri? artUri;
      final offline = _downloadDao.getEntry(track.id);
      if (offline?.coverPath != null && File(offline!.coverPath!).existsSync()) {
        artUri = Uri.file(offline.coverPath!);
      } else {
        final coverUrl = ArtDao.bestCoverUrl(track.thumbs, px: 512);
        if (coverUrl != null && coverUrl.isNotEmpty) {
          artUri = Uri.tryParse(coverUrl);
        }
      }
      _audioHandler.updateNowPlaying(
        track,
        artUri: artUri,
        duration: track.durationSeconds != null && track.durationSeconds! > 0
            ? Duration(seconds: track.durationSeconds!)
            : null,
      );
    } catch (_) {}
  }

  Future<void> _updatePalette(TrackDto track) async {
    try {
      final offline = _downloadDao.getEntry(track.id);
      if (offline?.coverPath != null) {
        final f = File(offline!.coverPath!);
        if (await f.exists()) {
          final bytes = await f.readAsBytes();
          _palette = _artDao.extractPaletteFromBytes(bytes);
          notifyListeners();
          return;
        }
      }
      final coverUrl = ArtDao.bestCoverUrl(track.thumbs, px: 120);
      _palette = await _artDao.extractPaletteFromUrl(coverUrl);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _appendRadio(String seedVideoId) async {
    try {
      final tracks = await _ytmDao.fetchRadio(seedVideoId, limit: 20);
      final existingIds = _queue.map((t) => t.id).toSet();
      final fresh = tracks.where((t) => !existingIds.contains(t.id)).toList();
      if (fresh.isNotEmpty) {
        _queue.addAll(fresh);
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Called when the active user profile changes: stops playback and clears
  /// any queue items so a profile never plays tracks saved in another profile.
  Future<void> onProfileSwitched() async {
    ++_playGeneration;
    _loadingTrack = false;
    _error = null;
    _queue = [];
    _currentIndex = -1;
    _currentStream = null;
    _position = Duration.zero;
    _buffered = Duration.zero;
    _duration = Duration.zero;
    _isPlaying = false;
    try {
      await _audioHandler.stop();
    } catch (_) {}
    notifyListeners();
  }

  @override
  void dispose() {
    _cancelStallWatchdog();
    for (final s in _subs) {
      s.cancel();
    }
    // Keep _audioHandler.player alive so background audio survives UI detach.
    super.dispose();
  }
}
