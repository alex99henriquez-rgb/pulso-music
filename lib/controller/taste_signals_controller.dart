import 'dart:async';

import 'package:flutter/foundation.dart';

import '../dao/taste_signals_dao.dart';
import '../dto/track_dto.dart';
import 'download_controller.dart';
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
        _flushCurrent();
        _track = t;
      }
      _maxPos = pos;
    }
    if (_player.duration > Duration.zero) _duration = _player.duration;
  }

  void _flushCurrent() {
    final t = _track;
    if (t == null || t.isLocal) return;
    final durMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : (t.durationSeconds ?? 0) * 1000;
    if (durMs <= 0) return;
    final fraction = (_maxPos.inMilliseconds / durMs).clamp(0.0, 1.0);
    lastSignal = TasteSignals.I.recordListen(t, fraction: fraction, seconds: _maxPos.inSeconds);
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

  /// "No me gusta": no se vuelve a recomendar; si es la que suena, pasa a la
  /// siguiente.
  Future<void> toggleDislike(TrackDto t) async {
    final disliked = !isDisliked(t);
    TasteSignals.I.setDisliked(t, disliked);
    if (disliked && _playlists.isFavorite(t.id)) {
      await _playlists.toggleFavorite(t);
    }
    notifyListeners();
    if (disliked && _player.currentTrack?.id == t.id) {
      _track = null; // ya contó como "No me gusta"
      await _player.skipNext();
    }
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
