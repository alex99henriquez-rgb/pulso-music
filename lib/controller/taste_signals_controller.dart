import 'dart:async';

import 'package:flutter/foundation.dart';

import '../dao/listening_context.dart';
import '../dao/taste_signals_dao.dart';
import '../dto/track_dto.dart';
import 'download_controller.dart';
import 'smart_download_controller.dart';
import 'player_controller.dart';
import 'playlist_controller.dart';
import 'profile_controller.dart';

/// Observa el reproductor y convierte cada canción escuchada en una señal
/// de gusto (completa / por partes / salto) para [TasteSignals]. También
/// expone "Me gusta" y "No me gusta" para el reproductor y los menús.
class TasteSignalsController extends ChangeNotifier {
  final PlayerController _player;
  final ProfileController _profiles;
  final PlaylistController _playlists;
  final DownloadController _downloads;

  TasteSignalsController(this._player, this._profiles, this._playlists, this._downloads) {
    _player.addListener(_onPlayer);
    _profiles.addListener(_onProfiles);
    TasteSignals.I.addListener(notifyListeners);
  }

  String? _profileId;
  TrackDto? _track;
  Duration _maxPos = Duration.zero;
  Duration _duration = Duration.zero;
  ListenSignal? lastSignal;

  Future<void> init() async {
    _profileId = _profiles.activeProfileId;
    await TasteSignals.I.loadProfile(_profileId!);
  }

  void _onProfiles() {
    final id = _profiles.activeProfileId;
    if (id == _profileId) return;
    _flushCurrent();
    _profileId = id;
    unawaited(TasteSignals.I.loadProfile(id));
  }

  void _onPlayer() {
    final t = _player.currentTrack;
    if (t?.id != _track?.id) {
      _flushCurrent();
      _track = t;
      _maxPos = Duration.zero;
      _duration = Duration.zero;
    }
    if (t == null) return;
    final pos = _player.position;
    // Ignora saltos hacia adelante (seek) mayores a 5 s: no son escucha real.
    if (pos > _maxPos && pos - _maxPos < const Duration(seconds: 5)) {
      _maxPos = pos;
    } else if (pos < _maxPos && _maxPos - pos > const Duration(seconds: 5)) {
      // Repetición: la canción volvió a empezar tras escucharse completa.
      if (_duration > Duration.zero && _maxPos.inMilliseconds >= _duration.inMilliseconds * 0.75) {
        _flushCurrent(repeated: true);
        _track = t;
      }
      _maxPos = pos;
    }
    if (_player.duration > Duration.zero) _duration = _player.duration;
  }

  void _flushCurrent({bool repeated = false}) {
    final t = _track;
    if (t == null || t.isLocal) return;
    final durMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : (t.durationSeconds ?? 0) * 1000;
    if (durMs <= 0) return;
    final fraction = (_maxPos.inMilliseconds / durMs).clamp(0.0, 1.0);
    // v1.0.13 · ¿ya le gustaba? (antes de registrar): un salto rápido de
    // algo que le gusta es contextual para la cola viva.
    final ignored = TasteSignals.I.willIgnore(t.id);
    final loved = TasteSignals.I.isAlreadyLoved(t);
    lastSignal = TasteSignals.I.recordListen(
      t,
      fraction: fraction,
      seconds: _maxPos.inSeconds,
      // v1.0.11: el salto se lee según la sesión de estilo / ánimo.
      context: ListeningContext.forTrack(t.id),
    );
    // Descarga inteligente: escucha REAL (los saltos hacia el final no cuentan).
    SmartDownloadController.I.onListen(t, fraction);
    // v1.0.13 · Cola visible viva: reacomoda de la #3 en adelante.
    if (!ignored) {
      _player.onListenSignal(t, fraction, loved: loved, repeated: repeated);
    }
    _track = null;
  }

  // --------------------------------------------------------- Me gusta / no

  bool isLiked(TrackDto t) => TasteSignals.I.isLiked(t.id) || _playlists.isFavorite(t.id);
  bool isDisliked(TrackDto t) => TasteSignals.I.isDisliked(t.id);

  /// "Me gusta": guarda en Favoritos (y lo descarga, como la estrella) y
  /// sube la afinidad de la canción y su artista.
  Future<void> toggleLike(TrackDto t) async {
    final liked = !isLiked(t);
    TasteSignals.I.setLiked(t, liked);
    if (liked != _playlists.isFavorite(t.id)) {
      final nowFav = await _playlists.toggleFavorite(t);
      if (nowFav && !t.isLocal && !_downloads.isDownloaded(t.id)) {
        unawaited(_downloads.downloadTrack(t));
      }
    }
    notifyListeners();
  }

  /// "No me gusta": no se vuelve a recomendar (queda guardado aunque se
  /// reinicie la app), se quita de la cola del DJ y, si es la que suena, pasa
  /// a la siguiente. Se puede deshacer durante 5 s.
  ///
  /// Pulso v1.0.2: si la canción está descargada, su archivo se borra al
  /// terminar esos 5 s (cuando se cierra el aviso), salvo que se toque
  /// «Deshacer».
  Future<void> toggleDislike(TrackDto t) async {
    final disliked = !isDisliked(t);
    // Antes de cualquier await: la vista consulta esto justo después.
    if (disliked && !t.isLocal && _downloads.isDownloaded(t.id)) {
      _scheduleDelete(t.id);
    } else if (!disliked) {
      _cancelPendingDelete(t.id);
    }
    TasteSignals.I.setDisliked(t, disliked);
    var wasFavorite = false;
    if (disliked && _playlists.isFavorite(t.id)) {
      wasFavorite = true;
      await _playlists.toggleFavorite(t);
    }
    var wasPlaying = false;
    var removed = const <int>[];
    if (disliked) {
      removed = _player.removeUpcoming(t.id);
      wasPlaying = _player.currentTrack?.id == t.id;
      _lastDislike = (t, wasFavorite, wasPlaying || removed.isNotEmpty);
    } else {
      _lastDislike = null;
      _cancelPendingDelete(t.id);
    }
    notifyListeners();
    if (disliked && wasPlaying) {
      _track = null; // ya contó como "No me gusta"
      await _player.skipNext();
    }
  }

  (TrackDto, bool, bool)? _lastDislike;

  /// Descargas marcadas «No me gusta» que se borrarán al vencer los 5 s.
  final Map<String, Timer> _pendingDeletes = {};
  static const Duration undoWindow = Duration(seconds: 5);

  /// ¿Este «No me gusta» va a borrar la descarga al cerrarse el aviso?
  bool dislikeWillDeleteDownload(TrackDto t) => _pendingDeletes.containsKey(t.id);

  void _scheduleDelete(String id) {
    _pendingDeletes[id]?.cancel();
    _pendingDeletes[id] = Timer(undoWindow, () {
      _pendingDeletes.remove(id);
      // Solo si sigue marcada «No me gusta».
      if (!TasteSignals.I.isDisliked(id)) return;
      unawaited(_downloads.deleteDownload(id));
    });
  }

  void _cancelPendingDelete(String id) {
    _pendingDeletes.remove(id)?.cancel();
  }

  /// Hay un "No me gusta" reciente que se puede deshacer.
  bool get canUndoDislike => _lastDislike != null;

  /// «Deshacer»: quita el No me gusta, devuelve el favorito y la vuelve a
  /// poner a continuación en la cola si estaba en ella.
  Future<void> undoDislike() async {
    final last = _lastDislike;
    if (last == null) return;
    _lastDislike = null;
    final (t, wasFavorite, inQueue) = last;
    _cancelPendingDelete(t.id); // «Deshacer»: la descarga no se borra.
    TasteSignals.I.setDisliked(t, false);
    if (wasFavorite && !_playlists.isFavorite(t.id)) await _playlists.toggleFavorite(t);
    if (inQueue) _player.insertNext(t);
    notifyListeners();
  }

  void blockArtist(String name, bool blocked) {
    TasteSignals.I.setArtistBlocked(name, blocked);
    notifyListeners();
  }

  @override
  void dispose() {
    _flushCurrent();
    unawaited(TasteSignals.I.save());
    _player.removeListener(_onPlayer);
    _profiles.removeListener(_onProfiles);
    TasteSignals.I.removeListener(notifyListeners);
    super.dispose();
  }
}
