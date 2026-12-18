import 'dart:async';

import 'playback_retry_policy.dart';
import 'volume_guard.dart';

import 'dart:io';
import 'dart:math';

import 'package:audio_session/audio_session.dart';
import 'package:audio_service/audio_service.dart' show AudioServiceRepeatMode;
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../app/pulso_services.dart';
import '../dao/adaptive_queue.dart';
import '../dao/home_blocks.dart';
import '../dao/infinite_queue.dart';
import '../dao/listening_context.dart';
import '../dao/music_styles.dart';
import '../dao/next_queue_ranker.dart';
import '../dao/no_fit.dart';
import '../dao/apolo_audio_handler.dart';
import '../dao/art_dao.dart';
import '../dao/audio_proxy_dao.dart';
import '../dao/download_dao.dart';
import '../dao/error_report_dao.dart';
import '../dao/network_dao.dart';
import '../dao/playback_resume_dao.dart';
import '../dao/playback_settings_dao.dart';
import '../dao/stream_dao.dart';
import '../dao/taste_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/download_dto.dart';
import '../dto/stream_dto.dart';
import '../dto/track_dto.dart';
import 'equalizer_controller.dart';
import 'local_music_controller.dart';
import 'sleep_timer_controller.dart';
import '../dao/taste_signals_dao.dart';

/// off → all (loop the queue) → once (play this song one more time, then
/// carry on) → one (loop this song) → off.
enum PlaybackRepeatMode {
  off,
  all,
  once,
  one;

  /// Short label for the UI.
  String get label => switch (this) {
    PlaybackRepeatMode.off => 'Sin repetir',
    PlaybackRepeatMode.all => 'Repetir todo',
    PlaybackRepeatMode.once => 'Repetir 1 vez',
    PlaybackRepeatMode.one => 'Repetir en bucle',
  };

  /// The current song plays again instead of advancing.
  bool get repeatsSong =>
      this == PlaybackRepeatMode.once || this == PlaybackRepeatMode.one;
}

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

  /// v1.0.15: cambia cada vez que la cola se reemplaza por otra (para no
  /// pegar un relleno ∞ viejo en una cola nueva).
  int _queueEpoch = 0;
  int _currentIndex = -1;
  bool _loadingTrack = false;
  bool _isBuffering = false;
  bool _shuffle = false;
  PlaybackRepeatMode _repeat = PlaybackRepeatMode.off;
  bool _autoplayRadio = true;
  PlaybackSettings _settings = const PlaybackSettings();

  /// Next song's stream resolved ahead of time (cuts the gap between songs).
  final Map<String, ({ResolvedAudioDto stream, DateTime at})> _prefetched = {};
  String? _prefetchingId;

  /// Songs whose prefetch failed: not retried (they resolve when played).
  final Set<String> _prefetchFailed = {};

  /// Generation whose fade-out into the next song already started.
  int _crossfadeGen = -1;

  /// Fade-in length for the next load (longer after a crossfade).
  Duration? _nextFadeIn;

  /// What the main player is playing now, so a crossfade can hand the tail
  /// of the song over to [_tailPlayer].
  ({Uri uri, Map<String, String>? headers})? _currentSource;

  /// Second player that keeps the outgoing song's last seconds playing
  /// (fading out) while the main player fades the next song in.
  AudioPlayer? _tailPlayer;
  int _tailId = 0;

  /// The queue was started from a single song and is being filled with its
  /// radio (similar songs); it keeps growing as it runs out.
  bool _radioMode = false;
  bool _radioFetching = false;
  String? _error;
  String? _statusHint;
  ArtPaletteDto _palette = ArtPaletteDto.fallback;
  ResolvedAudioDto? _currentStreamField;
  ResolvedAudioDto? get _currentStream => _currentStreamField;

  /// v1.0.14: cada canción resuelta ajusta la normalización de volumen.
  set _currentStream(ResolvedAudioDto? v) {
    _currentStreamField = v;
    if (v != null) equalizer.setTrackLoudness(v.loudnessDb);
  }
  ActiveCollectionContext? _activeCollection;
  int _playGeneration = 0;
  int _completedGeneration = -1;
  int _autoRecoveryAttempts = 0;
  Duration _lastKnownPosition = Duration.zero;
  Timer? _stallWatchdog;

  /// True when the next load comes from a song ending on its own (not a tap).
  bool _autoAdvance = false;

  /// Songs skipped in a row because they failed to load during auto-advance.
  int _autoSkipFailures = 0;

  /// Direction of the last track change: 1 = forward (next / finished),
  /// -1 = back (previous), 0 = a new selection. The UI uses it to slide the
  /// artwork the right way.
  int _lastChangeDirection = 0;

  /// Index shuffle will play next, chosen ahead of time so the UI can show it.
  int? _shuffleNextIndex;

  /// When true, playback stops when the current song ends (sleep timer).
  bool _stopAfterCurrent = false;

  /// Bumps on every volume ramp so an older ramp stops when a new one starts.
  int _volumeRampId = 0;

  late final SleepTimerController sleepTimer = SleepTimerController(this);

  /// Android system equalizer applied to everything Apolo plays.
  late final EqualizerController equalizer = EqualizerController(
    _audioHandler.equalizer,
    _audioHandler.loudness,
  );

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
    unawaited(equalizer.init());
    unawaited(_loadSettings());
    _audioHandler.onSkipNext = skipNext;
    _audioHandler.onSkipPrevious = skipPrevious;
    // v1.0.14: play / aleatorio / repetir desde la pantalla de bloqueo.
    _audioHandler.onPlayRequest = playFromSystem;
    _audioHandler.onSetShuffle = (on) async {
      if (_shuffle != on) toggleShuffle();
    };
    _audioHandler.onSetRepeat = (mode) async {
      _repeat = switch (mode) {
        AudioServiceRepeatMode.none => PlaybackRepeatMode.off,
        AudioServiceRepeatMode.one => PlaybackRepeatMode.one,
        _ => PlaybackRepeatMode.all,
      };
      _publishModes();
      notifyListeners();
    };
    _initAudioSession();
    // v1.0.16: mientras suena, guardar cada 10 s (si Android mata la app
    // tras un rato, se pierde como mucho eso).
    _resumeTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) {
        if (_isPlaying && !_loadingTrack) unawaited(saveResumeState());
      },
    );
    _subs.add(
      _player.positionStream.listen((pos) {
        // v1.0.16: sesión restaurada aún sin cargar: el reproductor vacío
        // no debe pisar el segundo guardado.
        if (_restoredPending &&
            _player.processingState == ProcessingState.idle) {
          return;
        }
        _position = pos;
        if (pos > Duration.zero) {
          _lastKnownPosition = pos;
        }
        _onPositionTick(pos);
        notifyListeners();
      }),
    );
    _subs.add(
      _player.bufferedPositionStream.listen((buf) {
        _buffered = buf;
        notifyListeners();
      }),
    );
    _subs.add(
      _player.durationStream.listen((dur) {
        if (dur != null) {
          _duration = _expectedDuration(dur);
          notifyListeners();
        }
      }),
    );
    _subs.add(
      _player.playbackEventStream.listen(
        (_) {},
        onError: (Object err, StackTrace _) {
          _handlePlaybackStreamError(err);
        },
      ),
    );
    _subs.add(
      _player.playerStateStream.listen((state) {
        _watchUnexpectedPause(state);
        // v1.0.16: al pausar se guarda el segundo exacto.
        if (_isPlaying && !state.playing && !_loadingTrack) {
          unawaited(saveResumeState(force: true));
        }
        _isPlaying = state.playing;
        final bufferingNow =
            state.processingState == ProcessingState.buffering ||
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
            if (state.playing && !_loadingTrack) {
              _autoSkipFailures = 0;
              _audioHandler.endTransition();
            }
          }
        }

        if (_loadingTrack &&
            (state.playing || state.processingState == ProcessingState.ready)) {
          _loadingTrack = false;
        }
        // Re-arm the completion guard once playback leaves `completed` (e.g.
        // repeat-one seeks back to 0 without starting a new generation), so the
        // next natural end is handled again instead of silently pausing.
        if (state.processingState != ProcessingState.completed) {
          _completedGeneration = -1;
        }
        if (state.processingState == ProcessingState.completed &&
            _completedGeneration != _playGeneration &&
            !_loadingTrack) {
          _completedGeneration = _playGeneration;
          unawaited(_onTrackCompleted());
        }
        notifyListeners();
      }),
    );
  }

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      // v1.0.11: saber cuándo OTRA app tiene el foco (llamada, Asistente,
      // navegación) o se desconectaron los auriculares, para no confundir
      // esas pausas legítimas con una pausa que nadie pidió.
      _subs.add(
        session.interruptionEventStream.listen((e) {
          if (e.type == AudioInterruptionType.duck) return;
          _interrupted = e.begin;
        }),
      );
      _subs.add(
        session.becomingNoisyEventStream.listen((_) {
          _noisyAt = DateTime.now();
        }),
      );
    } catch (_) {}
  }

  // v1.0.11 · Pausa inesperada --------------------------------------------
  bool _interrupted = false;
  DateTime? _noisyAt;
  bool _wasPlaying = false;
  int _seenPauseCount = 0;
  DateTime? _userPauseAt;
  int _resumeGen = -1;
  int _resumes = 0;

  void _watchUnexpectedPause(PlayerState state) {
    final wasPlaying = _wasPlaying;
    _wasPlaying = state.playing;
    final pauses = _audioHandler.pauseCount;
    if (pauses != _seenPauseCount) _userPauseAt = DateTime.now();
    _seenPauseCount = pauses;
    final upAt = _userPauseAt;
    final userPaused =
        upAt != null &&
        DateTime.now().difference(upAt) < const Duration(seconds: 3);
    if (!wasPlaying || state.playing) return;
    if (_resumeGen != _playGeneration) {
      _resumeGen = _playGeneration;
      _resumes = 0;
    }
    final noisyAt = _noisyAt;
    bool ok() => UnexpectedPauseGuard.shouldResume(
      wasPlaying: true,
      playingNow: _player.playing,
      ready: _player.processingState == ProcessingState.ready,
      loading: _loadingTrack,
      userPaused: userPaused || _audioHandler.pauseCount != pauses,
      interrupted: _interrupted,
      noisy:
          noisyAt != null &&
          DateTime.now().difference(noisyAt) < const Duration(seconds: 5),
      sameGeneration: _resumeGen == _playGeneration,
      resumesSoFar: _resumes,
    );
    if (!ok()) return;
    final gen = _playGeneration;
    Timer(const Duration(milliseconds: 1200), () {
      if (gen != _playGeneration || !ok()) return;
      _resumes++;
      unawaited(_audioHandler.play());
    });
  }

  TrackDto? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
      ? _queue[_currentIndex]
      : null;

  List<TrackDto> get queue => List.unmodifiable(_queue);

  // ------------------------------------- v1.0.13 · Cola visible adaptable

  final AdaptiveQueueEngine _adaptive = AdaptiveQueueEngine(stableCount: 2);
  final Set<String> _pinned = {};
  String? _queueNote;
  DateTime? _queueNoteAt;

  /// Canciones que el usuario fijó (tocó, agregó o reordenó a mano): el
  /// motor de la cola no las mueve ni las borra.
  Set<String> get pinnedIds => Set.unmodifiable(_pinned);
  bool isPinned(String id) => _pinned.contains(id);

  /// Lo que viene después de la que suena.
  List<TrackDto> get upcoming => _currentIndex < 0 || _currentIndex >= _queue.length
      ? const []
      : List.unmodifiable(_queue.sublist(_currentIndex + 1));

  /// Etiqueta discreta («Cola ajustada según lo que acabas de escuchar»)
  /// visible un rato después de que el motor reordenó la cola.
  String? get queueAdjustedNote {
    final at = _queueNoteAt;
    if (_queueNote == null || at == null) return null;
    if (DateTime.now().difference(at) > const Duration(seconds: 45)) {
      return null;
    }
    return _queueNote;
  }

  int get queueAdjustments => _adaptive.adjustments;

  QueueFeatures get _queueFeatures {
    final signals = TasteSignals.I;
    final learned = PulsoServices.ready
        ? (PulsoServices.I.discovery?.styles.learned ?? const <String, String>{})
        : const <String, String>{};
    return QueueFeatures(
      score: (t) =>
          signals.trackAffinity(t.id) + (signals.isLiked(t.id) ? 2 : 0),
      energy: HomeEnergy.score,
      styleOf: (t) => MusicStyles.ofTrack(t, learned: learned)?.id,
      isFresh: (t) => signals.trackAffinity(t.id) == 0 && !signals.isLiked(t.id),
    );
  }

  /// Llamado al terminar / saltar cada canción con la parte REAL escuchada
  /// (TasteSignalsController). Reordena de la #3 en adelante.
  void onListenSignal(
    TrackDto track,
    double fraction, {
    bool loved = false,
    bool repeated = false,
  }) {
    final kind = QueueSignal.classify(
      fraction,
      repeated: repeated,
      loved: loved,
    );
    if (kind == null) return;
    adaptUpcoming(QueueSignal(track, kind));
  }

  /// Aplica una señal a la cola viva (público para pruebas y «No encaja»).
  bool adaptUpcoming(QueueSignal signal) {
    if (_shuffle || _currentIndex < 0 || _currentIndex >= _queue.length) {
      return false;
    }
    final up = _queue.sublist(_currentIndex + 1);
    if (up.length <= _adaptive.stableCount) return false;
    final res = _adaptive.adapt(
      up,
      signal,
      features: _queueFeatures,
      pinnedIds: _pinned,
    );
    if (!res.changed) return false;
    _queue = [..._queue.sublist(0, _currentIndex + 1), ...res.upcoming];
    _queueNote = res.note;
    _queueNoteAt = DateTime.now();
    notifyListeners();
    Timer(const Duration(seconds: 46), notifyListeners);
    return true;
  }

  /// v1.0.13 · «No encaja aquí»: sin tocar el gusto global, saca la canción
  /// de la sesión / contexto, debilita su asociación con el estilo, salta
  /// a la siguiente y recalcula la cola.
  Future<void> noFitCurrent({String? fallbackContextKey}) async {
    final t = currentTrack;
    if (t == null) return;
    NoFit.apply(
      t,
      context: ListeningContext.current,
      fallbackKey: fallbackContextKey,
    );
    removeUpcoming(t.id);
    // Lo de la vibra / estilo de esa canción se reacomoda en esta sesión.
    adaptUpcoming(QueueSignal(t, QueueSignalKind.contextualSkip));
    await skipNext();
  }
  int get currentIndex => _currentIndex;
  bool get loadingTrack => _loadingTrack;
  bool get isBuffering => _isBuffering;
  bool get isPlaying => _isPlaying;
  bool get shuffle => _shuffle;
  PlaybackRepeatMode get repeat => _repeat;
  bool get autoplayRadio => _autoplayRadio;

  /// Sesión iniciada como radio (una canción suelta, DJ o «Similares»).
  bool get radioMode => _radioMode;
  PlaybackSettings get settings => _settings;

  Future<void> _loadSettings() async {
    _settings = await PlaybackSettingsDao.load();
    _autoplayRadio = _settings.autoplayRadio;
    if (_settings.speed != 1.0) {
      try {
        await _player.setSpeed(_settings.speed);
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Vuelve a leer los ajustes de reproducción (tras restaurar un respaldo).
  Future<void> reloadSettings() => _loadSettings();

  // ------------------------------------------------ Pulso: velocidad, cola, DJ

  /// Velocidades disponibles en el selector del reproductor.
  static const List<double> speedOptions = [0.75, 1.0, 1.25, 1.5];

  double get speed => _settings.speed;

  /// Cambia la velocidad de reproducción (se guarda en los ajustes).
  Future<void> setSpeed(double value) async {
    final v = value.clamp(0.5, 2.0).toDouble();
    try {
      await _player.setSpeed(v);
    } catch (_) {}
    _saveSettings(_settings.copyWith(speed: v));
  }

  /// Mueve una canción de la cola (arrastrar para reordenar). La canción
  /// que suena sigue sonando sin cortes.
  void moveQueueItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex > oldIndex) newIndex -= 1; // semántica de ReorderableList
    newIndex = newIndex.clamp(0, _queue.length - 1);
    if (newIndex == oldIndex) return;
    final currentId = currentTrack?.id;
    final cur = _currentIndex;
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);
    _pinned.add(item.id); // v1.0.13: reordenada a mano → fijada
    if (oldIndex == cur) {
      _currentIndex = newIndex;
    } else {
      var c = cur;
      if (oldIndex < c) c--;
      if (newIndex <= c) c++;
      _currentIndex = c;
    }
    assert(currentId == null || _queue[_currentIndex].id == currentId);
    if (_shuffle) _pickShuffleNext();
    notifyListeners();
  }

  /// Quita una canción de la cola (no la que está sonando).
  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length || index == _currentIndex) return;
    _queue.removeAt(index);
    if (index < _currentIndex) _currentIndex--;
    if (_shuffle) _pickShuffleNext();
    notifyListeners();
  }

  /// Pulso: quita de lo que viene TODAS las apariciones de [trackId]
  /// (no la que suena). Devuelve las posiciones quitadas (para Deshacer).
  List<int> removeUpcoming(String trackId) {
    final removed = <int>[];
    for (var i = _queue.length - 1; i > _currentIndex; i--) {
      if (_queue[i].id == trackId) {
        _queue.removeAt(i);
        removed.add(i);
      }
    }
    if (removed.isNotEmpty) {
      if (_shuffle) _pickShuffleNext();
      notifyListeners();
    }
    return removed.reversed.toList();
  }

  /// Pulso: vuelve a poner [track] justo después de la que suena.
  void insertNext(TrackDto track) {
    if (_queue.isEmpty) return;
    final at = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(at, track);
    _pinned.add(track.id);
    if (_shuffle) _pickShuffleNext();
    notifyListeners();
  }

  /// Limpia lo que viene después de la canción actual.
  void clearUpNext() {
    if (_currentIndex < 0 || _currentIndex >= _queue.length) return;
    _queue = _queue.sublist(0, _currentIndex + 1);
    if (_shuffle) _pickShuffleNext();
    notifyListeners();
  }

  /// Reproduce una sesión continua (DJ Pulso): al acabarse la cola se sigue
  /// llenando sola con canciones similares (radio infinita).
  Future<void> playEndlessSession(
    List<TrackDto> tracks, {
    String? title,
  }) async {
    if (tracks.isEmpty) return;
    await playQueue(tracks);
    _radioMode = true;
    if (!_autoplayRadio) {
      _autoplayRadio = true;
      _saveSettings(_settings.copyWith(autoplayRadio: true));
    }
    _maybeExtendRadio();
  }

  /// Agrega al final de la cola canciones similares a la actual ("Similares").
  Future<int> appendSimilar() async {
    final t = currentTrack;
    if (t == null || t.isLocal) return 0;
    final before = _queue.length;
    await _appendRadio(t.id);
    return _queue.length - before;
  }

  void _saveSettings(PlaybackSettings next) {
    _settings = next;
    notifyListeners();
    unawaited(PlaybackSettingsDao.save(next));
  }

  void setCrossfade(int seconds) =>
      _saveSettings(_settings.copyWith(crossfadeSeconds: seconds.clamp(0, 12)));

  void setWifiQuality(StreamQuality q) {
    _prefetched.clear();
    _saveSettings(_settings.copyWith(wifiQuality: q));
  }

  void setMobileQuality(StreamQuality q) {
    _prefetched.clear();
    _saveSettings(_settings.copyWith(mobileQuality: q));
  }

  void setOfflineSkip(bool value) =>
      _saveSettings(_settings.copyWith(offlineSkip: value));
  String? get error => _error;
  String? get statusHint {
    if (_statusHint != null) return _statusHint;
    final until = _noticeUntil;
    if (_notice != null && until != null && DateTime.now().isBefore(until)) {
      return _notice;
    }
    return null;
  }

  /// Short message that outlives the loading hints (e.g. offline skip).
  String? _notice;
  DateTime? _noticeUntil;

  /// Aviso corto desde fuera (p. ej. petición de voz sin resultados).
  void showNotice(String text) => _showNotice(text);

  void _showNotice(String text) {
    _notice = text;
    _noticeUntil = DateTime.now().add(const Duration(seconds: 6));
    Timer(const Duration(seconds: 6, milliseconds: 100), notifyListeners);
  }

  /// [reported] checked against the song's known length (see saneDuration).
  /// Local files are trusted as-is: their tags may be wrong, the file isn't.
  Duration _expectedDuration(Duration reported) {
    final track = currentTrack;
    if (track == null || track.isLocal) return reported;
    final ms = _currentStream?.durationMs ?? 0;
    final expected = ms > 0
        ? Duration(milliseconds: ms)
        : Duration(seconds: track.durationSeconds ?? 0);
    return saneDuration(reported, expected) ?? reported;
  }

  Duration get lastKnownPosition => _lastKnownPosition;
  ArtPaletteDto get palette => _palette;
  ResolvedAudioDto? get currentStream => _currentStream;
  ActiveCollectionContext? get activeCollection => _activeCollection;
  Duration get position => _position;
  Duration get buffered => _buffered;
  Duration get duration => _duration;

  Stream<Duration> get positionStream => _player.positionStream;

  int get lastChangeDirection => _lastChangeDirection;

  /// Song that "Siguiente" would play, or null if there's none.
  TrackDto? get peekNext {
    if (_queue.isEmpty) return null;
    if (_shuffle && _queue.length > 1) {
      final i = _shuffleNextIndex;
      return (i != null && i < _queue.length) ? _queue[i] : null;
    }
    if (_currentIndex + 1 < _queue.length) return _queue[_currentIndex + 1];
    if (_repeat == PlaybackRepeatMode.all && _queue.length > 1) {
      return _queue.first;
    }
    return null;
  }

  /// Song that "Anterior" would go back to, or null if there's none.
  TrackDto? get peekPrevious {
    if (_currentIndex > 0 && _currentIndex - 1 < _queue.length) {
      return _queue[_currentIndex - 1];
    }
    if (_repeat == PlaybackRepeatMode.all && _queue.length > 1) {
      return _queue.last;
    }
    return null;
  }

  bool get stopAfterCurrent => _stopAfterCurrent;
  set stopAfterCurrent(bool value) {
    if (_stopAfterCurrent == value) return;
    _stopAfterCurrent = value;
    notifyListeners();
  }

  /// Smoothly changes the player volume (not the device volume).
  Future<void> _rampVolume(double to, Duration over) async {
    final id = ++_volumeRampId;
    final from = _player.volume;
    const step = Duration(milliseconds: 16);
    final steps = (over.inMilliseconds / step.inMilliseconds).ceil().clamp(
      1,
      1000,
    );
    for (var i = 1; i <= steps; i++) {
      if (id != _volumeRampId) return;
      final t = i / steps;
      // Ease-in-out so the fade sounds natural.
      final eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2;
      try {
        await _player.setVolume(from + (to - from) * eased);
      } catch (_) {
        return;
      }
      await Future<void>.delayed(step);
    }
  }

  /// Fades out over [over] and pauses; used by the sleep timer.
  Future<void> fadeOutAndPause({
    Duration over = const Duration(seconds: 8),
  }) async {
    if (!_isPlaying) return;
    final gen = _playGeneration;
    await _rampVolume(0, over);
    // Cancelled (song changed or timer cancelled) if the volume didn't reach 0.
    if (gen != _playGeneration || _player.volume > 0.05) return;
    await _audioHandler.pause();
    ++_volumeRampId;
    await _player.setVolume(1);
  }

  // v1.0.7 · ducking para la voz del DJ -----------------------------------

  bool _duckActive = false;
  int _duckGen = -1;
  double _duckBefore = 1;

  bool get isDucked => _duckActive;

  /// ¿Se puede bajar el volumen ahora para que hable el DJ?
  bool get canDuck => VolumeGuard.canDuck(
    loading: _loadingTrack,
    tailActive: _tailPlayer != null,
    crossfading: _crossfadeGen == _playGeneration,
    playing: _player.playing,
  );

  /// Baja suave el volumen del reproductor (no el del teléfono).
  Future<void> duckVolume({
    double level = 0.26,
    Duration over = const Duration(milliseconds: 320),
  }) async {
    if (_duckActive || !canDuck) return;
    _duckActive = true;
    _duckGen = _playGeneration;
    _duckBefore = VolumeGuard.restoreTarget(_player.volume);
    await _rampVolume(level, over);
  }

  /// Devuelve el volumen con una rampa suave; nunca deja la canción baja.
  Future<void> restoreFromDuck({
    Duration over = const Duration(milliseconds: 520),
  }) async {
    if (!_duckActive) return;
    _duckActive = false;
    final same = VolumeGuard.shouldRestoreAfterDuck(
      sameGeneration: _duckGen == _playGeneration,
      tailActive: _tailPlayer != null,
      crossfading: _crossfadeGen == _playGeneration,
    );
    if (!same) return;
    await _rampVolume(_duckBefore, over);
    // Por si otra rampa cortó la nuestra a medias.
    if (_duckGen == _playGeneration &&
        _tailPlayer == null &&
        _player.volume < _duckBefore - 0.02) {
      ++_volumeRampId;
      try {
        await _player.setVolume(_duckBefore);
      } catch (_) {}
    }
  }

  /// Stops a sleep-timer fade-out in progress and restores the volume.
  Future<void> cancelFadeOut() async {
    ++_volumeRampId;
    try {
      await _player.setVolume(1);
    } catch (_) {}
  }

  void _pickShuffleNext() {
    if (!_shuffle || _queue.length < 2) {
      _shuffleNextIndex = null;
      return;
    }
    final rng = Random();
    int idx;
    do {
      idx = rng.nextInt(_queue.length);
    } while (idx == _currentIndex);
    _shuffleNextIndex = idx;
  }

  Future<void> playTrack(
    TrackDto track, {
    List<TrackDto>? contextQueue,
    ActiveCollectionContext? collection,
  }) async {
    _activeCollection = collection;
    _lastChangeDirection = 0;
    _radioMode = false;
    if (contextQueue != null && contextQueue.isNotEmpty) {
      _queueEpoch++;
      _queue = List<TrackDto>.from(contextQueue);
      final idx = _queue.indexWhere((t) => t.id == track.id);
      if (idx >= 0) {
        _currentIndex = idx;
      } else {
        _queue.insert(0, track);
        _currentIndex = 0;
      }
    } else {
      _queueEpoch++;
      _queue = [track];
      _currentIndex = 0;
    }
    await _loadAndPlayCurrent();

    // Seed radio automatically if playing a single track
    if ((contextQueue == null || contextQueue.length <= 1) &&
        _autoplayRadio &&
        !track.isLocal) {
      _radioMode = true;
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
    _lastChangeDirection = 0;
    _radioMode = false;
    _queueEpoch++;
    _queue = List<TrackDto>.from(tracks);
    _shuffle = shuffled;
    // v1.0.13: cola nueva → memoria de la cola viva desde cero.
    _pinned.clear();
    _adaptive.reset();
    _queueNote = null;
    if (shuffled) {
      _queue.shuffle(Random());
      _currentIndex = 0;
    } else {
      _currentIndex = startIndex.clamp(0, _queue.length - 1);
    }
    await _loadAndPlayCurrent();
  }

  /// [pin]: la agregó el usuario a mano (no la mueve la cola adaptable).
  void addToQueue(TrackDto track, {bool pin = false}) {
    _queue.add(track);
    if (pin) _pinned.add(track.id);
    notifyListeners();
  }

  void playNextInQueue(TrackDto track) {
    if (_queue.isEmpty) {
      playTrack(track);
      return;
    }
    final insertAt = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertAt, track);
    _pinned.add(track.id); // «A continuación» → fijada por el usuario
    notifyListeners();
  }

  Future<void> jumpToIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _lastChangeDirection = index > _currentIndex
        ? 1
        : (index < _currentIndex ? -1 : 0);
    _currentIndex = index;
    await _loadAndPlayCurrent();
  }

  /// Hay canción en la cola pero el reproductor no la tiene cargada.
  bool get _idleWithTrack =>
      currentTrack != null &&
      !_loadingTrack &&
      _player.processingState == ProcessingState.idle;

  /// Segundo desde el que reintentar una carga que falló.
  Duration? get _retryPosition {
    final p = _position > Duration.zero ? _position : _lastKnownPosition;
    return p > Duration.zero ? p : null;
  }

  Future<void> togglePlayPause() async {
    if (_isPlaying) {
      await _audioHandler.pause();
    } else if (_restoredPending ||
        _idleWithTrack ||
        (_restoreFuture == null && _queue.isEmpty)) {
      // v1.0.16: canción restaurada, todavía no cargada en el reproductor
      // (o la carga anterior falló, p. ej. sin internet).
      if (_restoreFuture == null && _queue.isEmpty) {
        try {
          await _beforeRestore?.call().timeout(const Duration(seconds: 8));
        } catch (_) {}
      }
      await restoreLastSession();
      if (_restoredPending) {
        await _resumeRestored(autoplay: true);
      } else if (_idleWithTrack) {
        await _loadAndPlayCurrent(resumeAt: _retryPosition);
      }
    } else {
      await _audioHandler.play();
    }
  }

  Future<void> seek(Duration pos) async {
    if (_restoredPending) {
      // v1.0.16: mover la barra antes de darle Play a la canción restaurada.
      _resumeAt = pos < Duration.zero ? Duration.zero : pos;
      _position = _resumeAt!;
      _lastKnownPosition = _position;
      notifyListeners();
      unawaited(saveResumeState(force: true));
      return;
    }
    await _audioHandler.seek(pos);
    unawaited(saveResumeState(force: true));
  }

  /// Player (software) volume, 0..1. Desktop has no hardware volume keys
  /// wired to the app, so the desktop player bar drives this instead.
  double get volume => _player.volume;

  Future<void> setVolume(double value) async {
    await _player.setVolume(value.clamp(0.0, 1.0));
    notifyListeners();
  }

  Future<void> skipNext() async {
    if (_queue.isEmpty) return;
    _lastChangeDirection = 1;
    if (_shuffle && _queue.length > 1) {
      if (_shuffleNextIndex == null || _shuffleNextIndex! >= _queue.length) {
        _pickShuffleNext();
      }
      _currentIndex = _shuffleNextIndex!;
      await _loadAndPlayCurrent();
      return;
    }
    // v1.0.15: con ∞ activo, en la última canción se rellena YA (esperando
    // la petición en curso si la hay) y se avanza; antes solo pasaba en
    // «modo radio» o sin internet y la reproducción se quedaba trabada.
    if (_currentIndex + 1 >= _queue.length &&
        _autoplayRadio &&
        _repeat != PlaybackRepeatMode.one) {
      final epoch = _queueEpoch;
      final growable = List<TrackDto>.from(_queue);
      final before = growable.length;
      await _filler.advance(
        queue: growable,
        currentIndex: _currentIndex,
        autoplay: true,
      );
      if (epoch == _queueEpoch && growable.length > before) {
        _queue.addAll(growable.sublist(before));
        if (_shuffle) _pickShuffleNext();
        notifyListeners();
      }
    }
    if (_currentIndex + 1 < _queue.length) {
      _currentIndex++;
      _maybeExtendRadio();
      await _loadAndPlayCurrent();
    } else if (_repeat == PlaybackRepeatMode.all) {
      _currentIndex = 0;
      await _loadAndPlayCurrent();
    }
  }

  /// Goes back one song. With [restartIfPlayed] (the button), a song that has
  /// played more than 3 s restarts instead; swiping always changes song.
  Future<void> skipPrevious({bool restartIfPlayed = true}) async {
    if (restartIfPlayed && _position.inSeconds > 3) {
      if (_restoredPending) {
        _resumeAt = Duration.zero;
        _position = Duration.zero;
        notifyListeners();
        unawaited(saveResumeState(force: true));
        return;
      }
      await _player.seek(Duration.zero);
      return;
    }
    _lastChangeDirection = -1;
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
    _pickShuffleNext();
    _publishModes();
    notifyListeners();
    unawaited(saveResumeState(force: true));
  }

  /// v1.0.14: aleatorio / repetir visibles en la notificación y el bloqueo.
  void _publishModes() {
    _audioHandler.setShuffleState(
      _shuffle,
      repeat: switch (_repeat) {
        PlaybackRepeatMode.off => AudioServiceRepeatMode.none,
        PlaybackRepeatMode.all => AudioServiceRepeatMode.all,
        _ => AudioServiceRepeatMode.one,
      },
    );
  }

  /// v1.0.14 · «Play» desde fuera de la app con el reproductor vacío (idle):
  /// vuelve a cargar la canción actual en vez de no hacer nada.
  Future<void> playFromSystem() async {
    // Si todavía no empezó a restaurar (Play desde Android Auto apenas
    // arranca el servicio), esperar a que la app termine de cargar.
    if (_restoreFuture == null && _queue.isEmpty) {
      try {
        await _beforeRestore?.call().timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
    await restoreLastSession();
    if (_currentIndex < 0 || _currentIndex >= _queue.length) {
      unawaited(_player.play().catchError((_) {}));
      return;
    }
    if (_restoredPending) {
      // v1.0.16: Play desde notificación, bloqueo, audífonos o Android Auto
      // después de que Android cerró la app.
      await _resumeRestored(autoplay: true);
      return;
    }
    if (_player.processingState == ProcessingState.idle) {
      // v1.0.16: si el reproductor se detuvo (p. ej. se cerró la app en
      // pausa), seguir desde el segundo donde iba, no desde el inicio.
      await _loadAndPlayCurrent(resumeAt: _retryPosition);
    } else {
      unawaited(_player.play().catchError((_) {}));
    }
  }

  void cycleRepeat() {
    _repeat = switch (_repeat) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.once,
      PlaybackRepeatMode.once => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.off,
    };
    _publishModes();
    notifyListeners();
  }

  void setVinyl(bool value) => _saveSettings(_settings.copyWith(vinyl: value));

  void setCanvasMode(CanvasMode mode) =>
      _saveSettings(_settings.copyWith(canvas: mode));

  /// Song id → its Canvas video id (null: it has none), so each song is
  /// looked up once per session.
  final Map<String, String?> _canvasIds = {};

  /// Local URL of [track]'s Canvas: its official video, video only (720p on
  /// Wi-Fi, 480p on mobile data), served through the loopback proxy. Null
  /// when there's none, Canvas is off, or it's Wi-Fi only and the
  /// connection is metered.
  Future<Uri?> resolveCanvas(TrackDto track) async {
    if (track.isLocal || _settings.canvas == CanvasMode.off) return null;
    final net = await NetworkDao.status();
    final onWifi = net.connected && !net.metered;
    if (_settings.canvas == CanvasMode.wifi && !onWifi) return null;
    try {
      final String? videoId;
      if (_canvasIds.containsKey(track.id)) {
        videoId = _canvasIds[track.id];
      } else {
        videoId = await _ytmDao.fetchVideoCounterpart(track);
        _canvasIds[track.id] = videoId;
      }
      if (videoId == null) return null;
      final stream = await _streamDao.resolveCanvasVideo(
        videoId,
        highQuality: onWifi,
      );
      if (stream == null) return null;
      return await _audioProxy.register(stream);
    } catch (_) {
      return null;
    }
  }

  void toggleAutoplayRadio() {
    _autoplayRadio = !_autoplayRadio;
    _saveSettings(_settings.copyWith(autoplayRadio: _autoplayRadio));
  }

  // ------------------------------------------------ Crossfade & prefetch

  /// Runs on every position update: pre-resolves the next song near the end
  /// and starts the fade into it when crossfade is on.
  void _onPositionTick(Duration pos) {
    if (!_isPlaying || _loadingTrack || _duration <= Duration.zero) return;
    final remaining = _duration - pos;

    if (remaining <= const Duration(seconds: 25)) {
      final next = peekNext;
      if (next != null) unawaited(_prefetch(next));
    }

    final fade = _settings.crossfadeSeconds;
    if (fade <= 0 ||
        _crossfadeGen == _playGeneration ||
        _repeat.repeatsSong ||
        _stopAfterCurrent ||
        peekNext == null ||
        _duration < Duration(seconds: fade * 3) ||
        remaining > Duration(seconds: fade)) {
      return;
    }
    _crossfadeGen = _playGeneration;
    unawaited(_crossfadeIntoNext(remaining));
  }

  Future<void> _crossfadeIntoNext(Duration remaining) async {
    final gen = _playGeneration;
    final fade = Duration(seconds: _settings.crossfadeSeconds);
    // Real crossfade: the outgoing song's tail moves to a second player and
    // fades out there while the main player loads and fades in the next one.
    if (await _startTail(remaining)) {
      if (gen != _playGeneration) return;
      _autoAdvance = true;
      _nextFadeIn = fade;
      await skipNext();
      return;
    }
    // Fallback (tail player unavailable): fade out, then fade the next one in.
    final over = remaining - const Duration(milliseconds: 250);
    if (over > Duration.zero) await _rampVolume(0, over);
    // The user skipped, paused or seeked back meanwhile.
    final seekedBack =
        _duration - _position > fade + const Duration(seconds: 1);
    if (gen != _playGeneration || !_isPlaying || seekedBack) {
      if (gen == _playGeneration) {
        ++_volumeRampId;
        unawaited(_player.setVolume(1).catchError((_) {}));
        _crossfadeGen = -1;
      }
      return;
    }
    _autoAdvance = true;
    _nextFadeIn = Duration(milliseconds: (fade.inMilliseconds * 0.6).round());
    await skipNext();
  }

  /// Starts playing the current song's tail on [_tailPlayer], in sync with the
  /// main player, then mutes the main player. Returns false if it couldn't.
  Future<bool> _startTail(Duration remaining) async {
    final src = _currentSource;
    if (src == null) return false;
    final gen = _playGeneration;
    final id = ++_tailId;
    await _stopTail();
    AudioPlayer? tail;
    try {
      tail = AudioPlayer(
        audioLoadConfiguration: ApoloAudioHandler.loadConfiguration,
        handleInterruptions: false,
        handleAudioSessionActivation: false,
      );
      _tailPlayer = tail;
      await tail
          .setAudioSource(AudioSource.uri(src.uri, headers: src.headers))
          .timeout(const Duration(seconds: 3));
      if (gen != _playGeneration || id != _tailId || !_isPlaying) {
        throw StateError('cancelled');
      }
      final volume = _player.volume;
      await tail.setVolume(volume);
      if (_settings.speed != 1.0) await tail.setSpeed(_settings.speed);
      await tail.seek(_player.position).timeout(const Duration(seconds: 2));
      if (gen != _playGeneration || id != _tailId || !_isPlaying) {
        throw StateError('cancelled');
      }
      unawaited(tail.play().catchError((_) {}));
      // Hand over: the tail player carries the song from here.
      ++_volumeRampId;
      await _player.setVolume(0);
      final left = _duration - _player.position;
      unawaited(
        _fadeOutTail(
          tail,
          id,
          volume,
          left > Duration.zero ? left : remaining,
          _audioHandler.pauseCount,
        ),
      );
      return true;
    } catch (_) {
      if (_tailPlayer == tail) _tailPlayer = null;
      unawaited(tail?.dispose().catchError((_) {}));
      return false;
    }
  }

  Future<void> _fadeOutTail(
    AudioPlayer tail,
    int id,
    double from,
    Duration over,
    int pauseMark,
  ) async {
    const step = Duration(milliseconds: 40);
    final steps = (over.inMilliseconds / step.inMilliseconds).ceil().clamp(
      1,
      1000,
    );
    for (var i = 1; i <= steps; i++) {
      // Superseded, or the user paused: stop the tail right away.
      if (id != _tailId || _audioHandler.pauseCount != pauseMark) break;
      final t = i / steps;
      final eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2;
      try {
        await tail.setVolume(from * (1 - eased));
      } catch (_) {
        break;
      }
      await Future<void>.delayed(step);
    }
    if (_tailPlayer == tail) _tailPlayer = null;
    try {
      await tail.stop();
    } catch (_) {}
    unawaited(tail.dispose().catchError((_) {}));
  }

  /// Stops a crossfade tail still playing (song changed by hand, pause...).
  Future<void> _stopTail() async {
    final tail = _tailPlayer;
    _tailPlayer = null;
    if (tail == null) return;
    try {
      await tail.stop();
    } catch (_) {}
    unawaited(tail.dispose().catchError((_) {}));
  }

  Future<StreamQuality> _currentQuality([NetworkStatus? net]) async {
    final n = net ?? await NetworkDao.status();
    return n.metered ? _settings.mobileQuality : _settings.wifiQuality;
  }

  Future<void> _prefetch(TrackDto track) async {
    if (track.isLocal ||
        _prefetchingId == track.id ||
        _prefetched.containsKey(track.id) ||
        _prefetchFailed.contains(track.id) ||
        _downloadDao.isDownloaded(track.id)) {
      return;
    }
    _prefetchingId = track.id;
    try {
      final net = await NetworkDao.status();
      if (!net.connected) {
        _prefetchFailed.add(track.id);
        return;
      }
      final stream = await _streamDao.resolveAudio(
        track.id,
        preferOpus: true,
        track: track,
        quality: await _currentQuality(net),
      );
      _prefetched
        ..removeWhere(
          (k, v) =>
              DateTime.now().difference(v.at) > const Duration(minutes: 30),
        )
        ..[track.id] = (stream: stream, at: DateTime.now());
    } catch (_) {
      // It'll be resolved normally when it plays.
      if (_prefetchFailed.length > 200) _prefetchFailed.clear();
      _prefetchFailed.add(track.id);
    } finally {
      if (_prefetchingId == track.id) _prefetchingId = null;
    }
  }

  /// Index of the next song that can play without internet, or null.
  int? _nextOfflineIndex() {
    if (_queue.isEmpty) return null;
    final n = _queue.length;
    final wrap = _repeat == PlaybackRepeatMode.all;
    for (var step = 1; step < n; step++) {
      final i = _currentIndex + step;
      if (i >= n && !wrap) break;
      final t = _queue[i % n];
      if (t.isLocal || _downloadDao.isDownloaded(t.id)) return i % n;
    }
    return null;
  }

  /// No internet and the song isn't downloaded: jump to the next one that is.
  bool _skipToOfflineWouldApply(TrackDto failed) =>
      _settings.offlineSkip && _nextOfflineIndex() != null;

  bool _skipToOffline(TrackDto failed) {
    if (!_settings.offlineSkip) return false;
    final idx = _nextOfflineIndex();
    if (idx == null) return false;
    _showNotice('Sin conexión: reproduciendo solo tus descargas.');
    _currentIndex = idx;
    _lastChangeDirection = 1;
    _autoAdvance = true;
    notifyListeners();
    unawaited(_loadAndPlayCurrent());
    return true;
  }

  Future<void> _onTrackCompleted() async {
    if (_stopAfterCurrent) {
      _stopAfterCurrent = false;
      sleepTimer.onStoppedAfterTrack();
      await _audioHandler.pause();
      await _audioHandler.seek(Duration.zero);
      notifyListeners();
      return;
    }
    if (_repeat.repeatsSong) {
      // "Repetir 1 vez" is used up by this replay; afterwards play on.
      if (_repeat == PlaybackRepeatMode.once) {
        _repeat = PlaybackRepeatMode.off;
        notifyListeners();
      }
      await _audioHandler.seek(Duration.zero);
      await _audioHandler.play();
      return;
    }
    if (_currentIndex + 1 < _queue.length ||
        _repeat == PlaybackRepeatMode.all ||
        _shuffle ||
        // v1.0.15: ∞ activo siempre sigue (skipNext rellena si hace falta).
        _autoplayRadio) {
      _autoAdvance = true;
      await skipNext();
    }
  }

  void _armStallWatchdog() {
    _stallWatchdog?.cancel();
    final gen = _playGeneration;
    _stallWatchdog = Timer(const Duration(seconds: 9), () {
      if (gen != _playGeneration) return;
      if (!_isBuffering || !_isPlaying || _loadingTrack) return;
      _handlePlaybackStreamError(
        TimeoutException('Reproducción detenida por conexión lenta'),
      );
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

    final resumePos = _position > Duration.zero
        ? _position
        : _lastKnownPosition;

    // Auto-recover up to 2 times from the exact timestamp where playback stalled,
    // switching to HLS if progressive streaming throttled/stalled.
    if (_autoRecoveryAttempts < 2) {
      _autoRecoveryAttempts++;
      final preferHls = _currentStream?.isHls == false;
      _statusHint = 'Reconectando desde ${_fmtShort(resumePos)}...';
      _error = null;
      notifyListeners();
      unawaited(_loadAndPlayCurrent(resumeAt: resumePos, forceHls: preferHls));
      return;
    }

    _cancelStallWatchdog();
    if (!_isNetworkError(err)) {
      ErrorReportDao.report(
        err,
        StackTrace.current,
        tipo: 'reproduccion',
        extra: {
          'video_id': track.id,
          'detalle': 'Se detuvo tras 2 reintentos',
          'posicion_s': resumePos.inSeconds,
          'hls': _currentStream?.isHls,
        },
      );
    }
    _isBuffering = false;
    _statusHint = null;
    _error =
        'La reproducción se detuvo en ${_fmtShort(resumePos)}. Toca Reintentar para continuar.';
    notifyListeners();
  }

  static String _fmtShort(Duration d) {
    final secs = d.inSeconds.clamp(0, 86400);
    return '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
  }

  /// Loads and plays the current song.
  ///
  /// [skipOffline] ignores a downloaded file (used when it failed to play),
  /// [skipClients] avoids InnerTube clients whose stream already failed, and
  /// [altRetried] marks the one retry with an alternate source.
  Future<void> _loadAndPlayCurrent({
    Duration? resumeAt,
    bool forceHls = false,
    bool skipOffline = false,
    Set<String> skipClients = const {},
    bool altRetried = false,
    bool forceSubstitute = false,
    int? pauseMark,
    // v1.0.16: dejar la canción cargada y pausada (sesión restaurada).
    bool startPaused = false,
  }) async {
    final pauses = pauseMark ?? _audioHandler.pauseCount;
    final track = currentTrack;
    if (track == null) return;
    // v1.0.16: cualquier carga nueva (otra canción elegida, siguiente…)
    // reemplaza la sesión restaurada que estaba esperando Play.
    _restoredPending = false;
    final automatic = _autoAdvance;
    _autoAdvance = false;
    if (!automatic) {
      _nextFadeIn = null;
      ++_tailId;
      unawaited(_stopTail());
    }
    final gen = ++_playGeneration;
    _duckActive = false; // una carga nueva empieza a volumen 1
    ResolvedAudioDto? attempted;
    _cancelStallWatchdog();
    _pickShuffleNext();
    var fadedIn = false;

    _loadingTrack = true;
    _isBuffering = false;
    _error = null;
    // v1.0.6: la etiqueta de calidad (OPUS HQ…) es de la canción que suena;
    // no se arrastra la de la anterior mientras esta carga o si falla.
    _currentStream = null;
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
    _currentSource = null;
    notifyListeners();

    // Keep Android's media session (and its foreground service) "playing"
    // while the song loads, so it survives a locked screen.
    _audioHandler.beginTransition();

    // Update lock screen / notification MediaItem right away
    _publishMediaItem(track);

    // Update dynamic Apple Music palette in background
    _updatePalette(track);

    try {
      // Pause safely instead of hard-stopping to avoid ExoPlayer race crashes
      // when transitioning between playlist tracks while minimized.
      // A short fade-out keeps track changes from cutting off abruptly.
      try {
        if (_player.playing) {
          // A song that just finished has nothing left to fade.
          if (resumeAt == null &&
              _player.processingState != ProcessingState.completed) {
            await _rampVolume(0, const Duration(milliseconds: 180));
            if (gen != _playGeneration) return;
          }
          await _player.pause();
        }
      } catch (_) {}
      if (gen != _playGeneration) return;

      // 0. "Música local": a file of the user's own; never goes online.
      final localPath = track.localPath;
      if (localPath != null) {
        if (!File(localPath).existsSync()) {
          _statusHint = null;
          _error = 'Este archivo ya no está en tu teléfono.';
          return;
        }
        _currentStream = attempted = ResolvedAudioDto(
          sourceType: AudioSourceType.localFile,
          urlOrPath: localPath,
          durationMs: (track.durationSeconds ?? 0) * 1000,
        );
        await _player.setFilePath(localPath);
        _currentSource = (uri: Uri.file(localPath), headers: null);
        if (gen != _playGeneration) return;
        if (resumeAt != null && resumeAt > Duration.zero) {
          await _player.seek(resumeAt);
        }
        _loadingTrack = false;
        _statusHint = null;
        notifyListeners();
        fadedIn = true;
        if (startPaused) {
          await _stayPaused(gen);
        } else {
          unawaited(_playWithFadeIn(gen, pauses));
        }
        return;
      }

      // 1. Offline downloaded file takes priority
      await _downloadDao.init();
      final offline = skipOffline ? null : _downloadDao.getEntry(track.id);
      if (offline != null) {
        _currentStream = attempted = ResolvedAudioDto(
          sourceType: AudioSourceType.localFile,
          urlOrPath: offline.audioPath,
          durationMs: offline.durationMs,
          loudnessDb: offline.loudnessDb,
        );
        await _player.setFilePath(offline.audioPath);
        _currentSource = (uri: Uri.file(offline.audioPath), headers: null);
        if (gen != _playGeneration) return;
        if (resumeAt != null && resumeAt > Duration.zero) {
          await _player.seek(resumeAt);
        }
        _loadingTrack = false;
        _statusHint = null;
        notifyListeners();
        fadedIn = true;
        if (startPaused) {
          await _stayPaused(gen);
        } else {
          unawaited(_playWithFadeIn(gen, pauses));
        }
        return;
      }

      // 2. Online resolution (quality per Wi-Fi / mobile data setting)
      // via local 127.0.0.1 range proxy -> fallback HLS
      final net = await NetworkDao.status();
      if (gen != _playGeneration) return;
      if (!net.connected) {
        if (_skipToOffline(track)) return;
        throw const SocketException('Sin conexión');
      }
      final pre = _prefetched.remove(track.id);
      final ResolvedAudioDto resolved;
      if (pre != null &&
          !forceHls &&
          skipClients.isEmpty &&
          DateTime.now().difference(pre.at) < const Duration(minutes: 30)) {
        resolved = pre.stream;
      } else {
        resolved = await _streamDao.resolveAudio(
          track.id,
          preferOpus: true,
          preferHls: forceHls,
          skipClients: skipClients,
          track: track,
          quality: await _currentQuality(net),
          forceSubstitute: forceSubstitute,
        );
      }
      if (gen != _playGeneration) return;
      _currentStream = attempted = resolved;
      if (resolved.substituteVideoId != null) {
        // v1.0.6: la subida original no entrega audio completo (p. ej. «hecho
        // para niños»): suena otra subida de la misma canción.
        _showNotice(
          'Reproduciendo otra subida de «${track.title}» (la original no se puede abrir).',
        );
      }

      try {
        if (resolved.isHls) {
          await _player.setAudioSource(
            AudioSource.uri(
              Uri.parse(resolved.urlOrPath),
              headers: resolved.headers,
            ),
          );
          _currentSource = (
            uri: Uri.parse(resolved.urlOrPath),
            headers: resolved.headers,
          );
        } else {
          final proxyUri = await _audioProxy.register(
            resolved,
            refresh: () async {
              try {
                return await _streamDao.resolveAudio(
                  track.id,
                  preferOpus: resolved.isOpus,
                  track: track,
                  quality: await _currentQuality(net),
                );
              } catch (_) {
                return null;
              }
            },
          );
          if (gen != _playGeneration) return;
          await _player.setAudioSource(AudioSource.uri(proxyUri));
          _currentSource = (uri: proxyUri, headers: null);
        }
      } catch (_) {
        // Fallback to VISIONOS HLS if progressive proxy failed
        if (!resolved.isHls) {
          final hls = await _streamDao.resolveHlsAudio(track.id);
          if (gen != _playGeneration) return;
          _currentStream = attempted = hls;
          // v1.0.2: si el HLS tarda demasiado en abrir, no quedarse en
          // «Cargando canción…»: error → reintento con audio directo.
          await _player
              .setAudioSource(
                AudioSource.uri(Uri.parse(hls.urlOrPath), headers: hls.headers),
              )
              .timeout(const Duration(seconds: 12));
          _currentSource = (
            uri: Uri.parse(hls.urlOrPath),
            headers: hls.headers,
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
      fadedIn = true;
      if (startPaused) {
        await _stayPaused(gen);
      } else {
        unawaited(_playWithFadeIn(gen, pauses));
      }
    } on PlayerInterruptedException {
      // Normal when user or playlist rapidly switches tracks; ignore cleanly.
    } catch (e, st) {
      if (track.isLocal) {
        // A local file has no online fallback (and its id is a file path).
        if (gen == _playGeneration) {
          _statusHint = null;
          _error = 'No se pudo reproducir este archivo de tu música local.';
          if (automatic && _autoSkipFailures < 3 && peekNext != null) {
            _autoSkipFailures++;
            _autoAdvance = true;
            unawaited(skipNext());
          }
        }
        return;
      }
      if (gen == _playGeneration) {
        final network = _isNetworkError(e);
        // Age-restricted with no other upload found: retrying with another
        // client or reporting it won't change anything.
        final ageGate = e is StreamRefusedException && e.isAgeGate;

        // One more try with a different source before giving up: a broken
        // download falls back to streaming; a stream that ExoPlayer couldn't
        // open/decode switches progressive <-> HLS and InnerTube client.
        final plan = PlaybackRetryPolicy.plan(
          error: e,
          ageGate: ageGate,
          altRetried: altRetried,
          attemptedLocal: attempted?.isLocal == true,
          attemptedHls: attempted?.isHls == true,
          forceHls: forceHls,
          client: attempted?.client,
          skipClients: skipClients,
          substituteTried: forceSubstitute,
        );
        if (plan != null && !(network && _skipToOfflineWouldApply(track))) {
          _autoAdvance = automatic;
          unawaited(
            _loadAndPlayCurrent(
              resumeAt: resumeAt,
              forceHls: plan.forceHls,
              skipOffline: skipOffline || plan.skipOffline,
              skipClients: plan.skipClients,
              altRetried: true,
              forceSubstitute: plan.substitute,
              pauseMark: pauses,
            ),
          );
          return;
        }

        if (network && _skipToOffline(track)) return;

        if (!network && !ageGate) {
          ErrorReportDao.report(
            e,
            st,
            tipo: 'reproduccion',
            extra: {
              'video_id': track.id,
              'fuente': attempted?.sourceType.name,
              'hls': attempted?.isHls,
              'cliente': attempted?.client,
              'itag': attempted?.itag,
              'reintento_alterno': altRetried,
              'automatico': automatic,
            },
          );
        }

        // In the background (song ended on its own) don't stall the whole
        // playlist on one bad song: move on to the next one.
        if (automatic &&
            !network &&
            _autoSkipFailures < 3 &&
            peekNext != null) {
          _autoSkipFailures++;
          _statusHint =
              'No se pudo reproducir "${track.title}". Pasando a la siguiente...';
          notifyListeners();
          _autoAdvance = true;
          unawaited(skipNext());
          return;
        }

        _statusHint = null;
        _error = _friendlyError(e);
        if (!network && !ageGate) {
          // v1.0.5: dejar a la vista qué falló (cliente, directo/HLS, motivo).
          _error =
              '$_error (${PlaybackRetryPolicy.describe(e, client: attempted?.client, hls: attempted?.isHls)})';
        }
      }
    } finally {
      if (gen == _playGeneration) {
        if (!fadedIn) {
          // Never leave the player muted after a failed load.
          ++_volumeRampId;
          unawaited(_player.setVolume(1).catchError((_) {}));
          _audioHandler.endTransition();
        }
        if (_loadingTrack) {
          _loadingTrack = false;
          notifyListeners();
        }
      }
    }
  }

  /// v1.0.16: la canción quedó cargada en su segundo; no empieza sola.
  Future<void> _stayPaused(int gen) async {
    _audioHandler.endTransition();
    ++_volumeRampId;
    try {
      await _player.setVolume(1);
    } catch (_) {}
    if (gen != _playGeneration) return;
    _isPlaying = false;
    notifyListeners();
  }

  Future<void> _playWithFadeIn(int gen, int pauseMark) async {
    // Pulso v1.0.2: una carga vieja (p. ej. el crossfade que arrancó justo
    // antes de pulsar DJ) no debe tocar el volumen de la canción nueva.
    if (!VolumeGuard.mayMute(gen: gen, currentGen: _playGeneration)) return;
    // The user paused (notification / headphones) while the song loaded.
    if (_audioHandler.pauseCount != pauseMark) {
      _audioHandler.endTransition();
      ++_volumeRampId;
      try {
        await _player.setVolume(1);
      } catch (_) {}
      return;
    }
    try {
      ++_volumeRampId;
      await _player.setVolume(0);
    } catch (_) {}
    if (gen != _playGeneration) {
      // Nos reemplazaron mientras bajábamos el volumen: si la carga nueva ya
      // terminó de entrar, no la dejamos muda.
      _unmuteIfOrphaned();
      return;
    }
    unawaited(_audioHandler.play());
    if (gen != _playGeneration) {
      _unmuteIfOrphaned();
      return;
    }
    final fadeIn = _nextFadeIn ?? const Duration(milliseconds: 520);
    _nextFadeIn = null;
    await _rampVolume(1, fadeIn);
    if (gen != _playGeneration) _unmuteIfOrphaned();
    _scheduleAudibleCheck(gen, pauseMark);
  }

  /// La canción actual ya terminó de cargar y suena (o debería), pero el
  /// volumen quedó en 0 sin un crossfade que lo justifique.
  void _unmuteIfOrphaned() {
    if (!VolumeGuard.shouldUnmuteOrphan(
      loading: _loadingTrack,
      tailActive: _tailPlayer != null,
      playing: _player.playing,
      volume: _player.volume,
    )) {
      return;
    }
    ++_volumeRampId;
    unawaited(_player.setVolume(1).catchError((_) {}));
  }

  /// Red de seguridad: unos segundos después de empezar una canción, si
  /// sigue siendo la actual, nadie la pausó y no hay crossfade en curso,
  /// el volumen vuelve a 1 y, si quedó detenida sin motivo, se reanuda.
  void _scheduleAudibleCheck(int gen, int pauseMark) {
    Timer(const Duration(seconds: 4), () {
      if (gen != _playGeneration || _loadingTrack) return;
      if (_audioHandler.pauseCount != pauseMark) return;
      if (_duckActive) return; // el DJ está hablando: se restaura al terminar
      if (VolumeGuard.shouldRestoreLater(
            sameGeneration: true,
            loading: false,
            userPaused: false,
            tailActive: _tailPlayer != null,
            crossfading: _crossfadeGen == _playGeneration,
            volume: _player.volume,
          ) &&
          _player.volume < 0.95) {
        ++_volumeRampId;
        unawaited(_player.setVolume(1).catchError((_) {}));
      }
      // Quedó cargada pero detenida sin que nadie la pausara: reanudar.
      if (!_player.playing &&
          _tailPlayer == null &&
          _player.processingState == ProcessingState.ready &&
          _error == null) {
        unawaited(_audioHandler.play());
      }
    });
  }

  static bool _isNetworkError(Object e) =>
      PlaybackRetryPolicy.isNetworkError(e);

  /// Retries loading and playing the current track from where it left off.
  Future<void> retryCurrent() {
    final resumePos = _position > Duration.zero
        ? _position
        : _lastKnownPosition;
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
    if (e is StreamRefusedException && e.isAgeGate) {
      return 'YouTube marcó esta canción con restricción de edad y no encontramos otra versión para reproducirla.';
    }
    return 'No se pudo reproducir esta canción. Intenta de nuevo.';
  }

  void _publishMediaItem(TrackDto track) {
    try {
      Uri? artUri;
      final offline = _downloadDao.getEntry(track.id);
      if (offline?.coverPath != null &&
          File(offline!.coverPath!).existsSync()) {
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

  /// In radio mode, fetches more similar songs when 3 or fewer are left.
  void _maybeExtendRadio() {
    unawaited(_ensureUpcoming());
  }

  // ------------------------------------------- v1.0.15 · Cola infinita (∞)

  late final InfiniteQueueFiller _filler = InfiniteQueueFiller(
    stages: _refillStages(),
  );
  bool _refillScheduled = false;

  /// ¿Se está buscando más música para la cola ∞?
  bool get refillingQueue => _filler.inFlight;

  /// Fuente que trajo el último relleno (radio, búsqueda, gustos, rotación).
  String? get lastRefillSource => _filler.lastStage;

  bool get _needsRefill => InfiniteQueueFiller.needsRefill(
    queueLength: _queue.length,
    currentIndex: _currentIndex,
    autoplay: _autoplayRadio,
    repeatOne: _repeat == PlaybackRepeatMode.one,
    minAhead: _filler.minAhead,
  );

  @override
  void notifyListeners() {
    super.notifyListeners();
    _scheduleRefill();
    _scheduleResumeSaveOnChange();
  }

  Timer? _resumeChangeDebounce;

  /// v1.0.16: cambio de canción o de cola → guardar pronto (agrupado).
  void _scheduleResumeSaveOnChange() {
    if (!_restoreDone && _restoreFuture != null) return;
    if (_queue.isEmpty || _currentIndex < 0) return;
    if (_lastSavedIndex == _currentIndex &&
        _lastSavedQueueLen == _queue.length &&
        _lastSavedEpoch == _queueEpoch) {
      return;
    }
    _resumeChangeDebounce?.cancel();
    _resumeChangeDebounce = Timer(const Duration(milliseconds: 800), () {
      unawaited(saveResumeState(force: true));
    });
  }

  /// Revisión barata en cada cambio (empezar, saltar, reordenar, quitar,
  /// activar ∞, cola adaptable): si quedan 3 o menos, rellena en segundo plano.
  void _scheduleRefill() {
    if (_refillScheduled || !_needsRefill) return;
    if (_filler.inFlight || _filler.inBackoff()) return;
    _refillScheduled = true;
    scheduleMicrotask(() {
      _refillScheduled = false;
      unawaited(_ensureUpcoming());
    });
  }

  /// Agrega canciones a «A continuación» si quedan pocas. Devuelve true si
  /// agregó alguna.
  Future<bool> _ensureUpcoming({bool force = false}) async {
    if (!_needsRefill) return false;
    final epoch = _queueEpoch;
    final fresh = await _filler.refill(
      queue: _queue,
      currentIndex: _currentIndex,
      force: force,
    );
    if (fresh.isEmpty || epoch != _queueEpoch || _queue.isEmpty) return false;
    final current = currentTrack?.id;
    final upcomingIds = {
      for (final t in _queue.sublist(_currentIndex.clamp(0, _queue.length))) t.id,
    };
    final add = [
      for (final t in fresh)
        if (t.id != current && upcomingIds.add(t.id)) t,
    ];
    if (add.isEmpty) return false;
    _queue.addAll(add);
    if (_shuffle) _pickShuffleNext();
    notifyListeners();
    return true;
  }

  /// Cascada de fuentes del ∞ (neutral por usuario):
  /// 1. Radio / Similares de YouTube Music de la canción actual.
  /// 2. Radio de otra canción de la cola (si la primera viene vacía o repetida).
  /// 3. Búsqueda relacionada por artista y título.
  /// 4. Afines del propio usuario: Me gusta, playlists e historial.
  /// 5. Último recurso: descargadas, locales, historial o canciones viejas de
  ///    la cola (nunca la actual ni las recién escuchadas).
  List<RefillStage> _refillStages() {
    final signals = TasteSignals.I;
    List<TrackDto> clean(List<TrackDto> l, Set<String> exclude) => [
      for (final t in signals.filter(l))
        if (!exclude.contains(t.id)) t,
    ];
    return [
      RefillStage('radio', (seed, exclude) async {
        if (seed.isLocal || await _isOffline()) return const [];
        final ranked = await NextQueueRanker.autoplayBatch(
          current: seed,
          fetchOnline: () async =>
              signals.filter(await _ytmDao.fetchRadio(seed.id, limit: 25)),
          offlinePool: () => const [],
          queue: [..._queue, for (final id in exclude) TrackDto(id: id, title: '')],
          currentIndex: _currentIndex,
          isBlocked: signals.isBlocked,
          affinity: signals.affinity,
          trackScore: signals.trackAffinity,
          isKnown: (t) => signals.isLiked(t.id) || signals.trackAffinity(t.id) > 0,
          learnedStyles: PulsoServices.ready
              ? (PulsoServices.I.discovery?.styles.learned ?? const {})
              : const {},
          seed: DateTime.now().millisecondsSinceEpoch & 0x3fffffff,
        );
        return ranked;
      }),
      RefillStage('radio-cola', (seed, exclude) async {
        if (await _isOffline()) return const [];
        final others = _queue.where((t) => !t.isLocal && t.id != seed.id).toList();
        if (others.isEmpty) return const [];
        others.shuffle();
        return clean(await _ytmDao.fetchRadio(others.first.id, limit: 25), exclude);
      }),
      RefillStage('busqueda', (seed, exclude) async {
        if (await _isOffline()) return const [];
        final artist = seed.artists.isEmpty ? '' : seed.artists.first.name;
        final q = artist.isNotEmpty ? artist : seed.title;
        if (q.trim().isEmpty) return const [];
        final found = await _ytmDao.searchTracks(q);
        return clean(found, exclude).where((t) => t.title != seed.title).toList();
      }),
      RefillStage('gustos', (seed, exclude) async {
        final offline = await _isOffline();
        final playable = offline ? {for (final t in _offlinePool()) t.id} : null;
        final pool = <String, TrackDto>{};
        for (final t in signals.likedTracks) {
          pool[t.id] = t;
        }
        if (PulsoServices.ready) {
          for (final p in PulsoServices.I.playlists.playlists) {
            for (final t in p.tracks) {
              pool.putIfAbsent(t.id, () => t);
            }
          }
          for (final e in PulsoServices.I.history.entries.take(150)) {
            pool.putIfAbsent(e.track.id, () => e.track);
          }
        }
        final list = clean(pool.values.toList(), exclude)
            .where((t) => playable == null || playable.contains(t.id))
            .toList()
          ..shuffle();
        list.sort((a, b) {
          double score(TrackDto t) =>
              signals.trackAffinity(t.id) + (signals.isLiked(t.id) ? 1.5 : 0);
          return score(b).compareTo(score(a));
        });
        final top = list.take(30).toList()..shuffle();
        return top;
      }),
      RefillStage('rotacion', (seed, exclude) async {
        final pool = <String, TrackDto>{};
        for (final t in _offlinePool()) {
          pool[t.id] = t;
        }
        final offline = await _isOffline();
        if (!offline) {
          if (PulsoServices.ready) {
            for (final e in PulsoServices.I.history.entries.take(100)) {
              pool.putIfAbsent(e.track.id, () => e.track);
            }
          }
          for (final t in _queue) {
            pool.putIfAbsent(t.id, () => t);
          }
        }
        final list = [
          for (final t in pool.values)
            if (!exclude.contains(t.id) && !signals.isBlocked(t)) t,
        ]..shuffle();
        return list;
      }, allowQueueRepeats: true),
    ];
  }

  /// Descargadas y locales que existen en el disco (pool del autoplay sin
  /// conexión). En pruebas se reemplaza con [offlinePoolProvider].
  List<TrackDto> _offlinePool() {
    final custom = offlinePoolProvider;
    if (custom != null) return custom();
    final seen = <String>{};
    final out = <TrackDto>[];
    try {
      if (PulsoServices.ready) {
        for (final d in PulsoServices.I.downloads.downloads) {
          if (d.audioPath.isNotEmpty &&
              File(d.audioPath).existsSync() &&
              seen.add(d.track.id)) {
            out.add(d.track);
          }
        }
      }
    } catch (_) {}
    try {
      for (final t in LocalMusicController.instance.tracks) {
        final path = t.localPath;
        if (path != null && File(path).existsSync() && seen.add(t.id)) {
          out.add(t);
        }
      }
    } catch (_) {}
    return out;
  }

  /// Reemplaza el pool offline (solo pruebas).
  @visibleForTesting
  List<TrackDto> Function()? offlinePoolProvider;

  /// ¿No hay internet ahora? (para que el autoplay ∞ siga con descargadas).
  Future<bool> _isOffline() async {
    try {
      return !(await NetworkDao.status()).connected;
    } catch (_) {
      return false;
    }
  }


  Future<void> _appendRadio(String seedVideoId) async {
    if (_radioFetching) return;
    _radioFetching = true;
    try {
      final seed = _queue.where((t) => t.id == seedVideoId).firstOrNull;
      final current = seed ?? currentTrack;
      if (current == null) return;
      final signals = TasteSignals.I;
      // v1.0.6: la cola «Siguiente» aprende de lo que escuchas (misma vibra,
      // afinidad aprendida, saltos, No me gusta, conocidas + nuevas).
      // v1.0.7: si la radio online falla o llega vacía (sin internet), sigue
      // con descargadas y locales para que el ∞ nunca deje la cola vacía.
      final fresh = await NextQueueRanker.autoplayBatch(
        current: current,
        fetchOnline: () async {
          final tracks = await _ytmDao.fetchRadio(seedVideoId, limit: 20);
          return signals.filter(tracks);
        },
        offlinePool: _offlinePool,
        queue: _queue,
        currentIndex: _currentIndex,
        isBlocked: signals.isBlocked,
        affinity: signals.affinity,
        trackScore: signals.trackAffinity,
        isKnown: (t) =>
            signals.isLiked(t.id) || signals.trackAffinity(t.id) > 0,
        // Radio drifts (rap mexicano → corridos): when the song it started
        // from is inside the profile's circle, keep only songs from there.
        refineOnline: (list) {
          final circle = TasteDao.active.value?.circle;
          if (circle != null &&
              !circle.isEmpty &&
              seed != null &&
              seed.artists.any(circle.containsArtist)) {
            final inCircle = list.where(circle.containsTrack).toList();
            if (inCircle.isNotEmpty) return inCircle;
          }
          return list;
        },
        learnedStyles: PulsoServices.ready
            ? (PulsoServices.I.discovery?.styles.learned ?? const {})
            : const {},
        seed: DateTime.now().millisecondsSinceEpoch & 0x3fffffff,
      );
      if (fresh.isNotEmpty) {
        final have = {for (final t in _queue) t.id};
        _queue.addAll(fresh.where((t) => have.add(t.id)));
        if (_shuffle) _pickShuffleNext();
        notifyListeners();
      }
    } catch (_) {
    } finally {
      _radioFetching = false;
    }
  }

  /// Called when the active user profile changes: stops playback and clears
  /// any queue items so a profile never plays tracks saved in another profile.
  Future<void> onProfileSwitched() async {
    ++_playGeneration;
    sleepTimer.cancel();
    _loadingTrack = false;
    _error = null;
    _queueEpoch++;
    _queue = [];
    _currentIndex = -1;
    _restoredPending = false;
    _resumeAt = null;
    // v1.0.16: la sesión guardada era del perfil anterior.
    unawaited(PlaybackResumeDao.clear());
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


  // v1.0.16 · Seguir donde se quedó --------------------------------------
  //
  // Guarda la cola, la canción y el segundo en disco, y al abrir la app de
  // nuevo (arranque en frío) los restaura SIN reproducir: el mini
  // reproductor muestra la canción pausada y, al darle Play, se carga
  // (archivo descargado o stream nuevo de YouTube) y sigue en ese segundo.

  Timer? _resumeTimer;

  /// La cola se restauró del disco pero la canción aún no se cargó en el
  /// reproductor (processingState idle).
  bool _restoredPending = false;
  bool get restoredPending => _restoredPending;

  /// Segundo donde seguir al cargar la canción restaurada.
  Duration? _resumeAt;

  Future<void>? _restoreFuture;

  /// v1.0.16: inicialización de la app (respaldo, perfiles) que debe
  /// terminar antes de leer la sesión guardada.
  Future<void> Function()? _beforeRestore;
  void bindRestoreGate(Future<void> Function() gate) => _beforeRestore = gate;
  bool _restoreDone = false;
  int _lastSavedPositionMs = -1;
  int _lastSavedIndex = -1;
  int _lastSavedQueueLen = -1;
  int _lastSavedEpoch = -1;

  /// Carga la última sesión guardada si el reproductor está vacío. Se puede
  /// llamar varias veces: solo corre una vez.
  Future<void> restoreLastSession() => _restoreFuture ??= _restoreLastSession();

  Future<void> _restoreLastSession() async {
    try {
      if (_queue.isNotEmpty || _loadingTrack) return;
      final snap = await PlaybackResumeDao.load();
      if (snap == null) return;
      // El usuario ya eligió algo mientras se leía el archivo.
      if (_queue.isNotEmpty || _loadingTrack) return;
      final profile = await PlaybackResumeDao.activeProfileId();
      if (snap.profileId != profile) return;
      if (_queue.isNotEmpty || _loadingTrack) return;

      _queueEpoch++;
      _queue = List<TrackDto>.from(snap.queue);
      _currentIndex = snap.index;
      _shuffle = snap.shuffle;
      _repeat = PlaybackRepeatMode.values.firstWhere(
        (m) => m.name == snap.repeat,
        orElse: () => PlaybackRepeatMode.off,
      );
      _radioMode = snap.radioMode;
      _pinned
        ..clear()
        ..addAll(snap.pinned);
      final track = currentTrack;
      if (track == null) return;
      var pos = Duration(milliseconds: snap.positionMs);
      final len = track.durationSeconds ?? 0;
      // Si se guardó casi al final, empezar la canción de nuevo.
      if (len > 0 && pos >= Duration(seconds: len) - const Duration(seconds: 3)) {
        pos = Duration.zero;
      }
      _resumeAt = pos;
      _position = pos;
      _lastKnownPosition = pos;
      _duration = Duration(seconds: len);
      _isPlaying = false;
      _restoredPending = true;
      _lastSavedPositionMs = pos.inMilliseconds;
      _lastSavedIndex = _currentIndex;
      _lastSavedQueueLen = _queue.length;
      _lastSavedEpoch = _queueEpoch;
      _publishModes();
      _publishMediaItem(track);
      unawaited(_updatePalette(track));
      notifyListeners();
    } catch (_) {
    } finally {
      _restoreDone = true;
    }
  }

  /// Carga la canción restaurada en el segundo guardado.
  /// [autoplay] false: queda lista y pausada.
  Future<void> _resumeRestored({required bool autoplay}) async {
    if (!_restoredPending) return;
    final at = _resumeAt ?? _position;
    _restoredPending = false;
    _resumeAt = null;
    if (currentTrack == null) return;
    await _loadAndPlayCurrent(
      resumeAt: at > Duration.zero ? at : null,
      startPaused: !autoplay,
    );
  }

  /// Guarda la sesión actual (cola, índice, segundo, modos).
  Future<void> saveResumeState({bool force = false}) async {
    try {
      if (!_restoreDone && _restoreFuture != null) return;
      if (_queue.isEmpty || currentTrack == null) return;
      Duration pos;
      if (_restoredPending) {
        pos = _resumeAt ?? _position;
      } else if (_loadingTrack) {
        pos = _position;
      } else {
        pos = _player.position;
        if (pos <= Duration.zero && _position > Duration.zero) pos = _position;
      }
      final ms = pos.inMilliseconds;
      if (!force &&
          (ms - _lastSavedPositionMs).abs() < 2000 &&
          _lastSavedIndex == _currentIndex &&
          _lastSavedQueueLen == _queue.length &&
          _lastSavedEpoch == _queueEpoch) {
        return;
      }
      _lastSavedPositionMs = ms;
      _lastSavedIndex = _currentIndex;
      _lastSavedQueueLen = _queue.length;
      _lastSavedEpoch = _queueEpoch;
      await PlaybackResumeDao.save(
        PlaybackResumeSnapshot(
          profileId: await PlaybackResumeDao.activeProfileId(),
          queue: List<TrackDto>.from(_queue),
          index: _currentIndex,
          positionMs: ms,
          shuffle: _shuffle,
          repeat: _repeat.name,
          autoplayRadio: _autoplayRadio,
          radioMode: _radioMode,
          pinned: _pinned.toList(),
          savedAt: DateTime.now(),
        ),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _resumeChangeDebounce?.cancel();
    _cancelStallWatchdog();
    ++_tailId;
    unawaited(_stopTail());
    sleepTimer.dispose();
    equalizer.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    // Keep _audioHandler.player alive so background audio survives UI detach.
    super.dispose();
  }
}
