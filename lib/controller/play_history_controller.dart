import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/backup_dao.dart';
import '../dao/track_dedupe.dart';
import '../dto/track_dto.dart';
import 'player_controller.dart';
import 'profile_controller.dart';

class PlayHistoryEntry {
  final TrackDto track;
  final DateTime lastPlayed;
  final int plays;

  const PlayHistoryEntry({
    required this.track,
    required this.lastPlayed,
    required this.plays,
  });

  Map<String, dynamic> toJson() => {
    'track': track.toJson(),
    'last': lastPlayed.toIso8601String(),
    'plays': plays,
  };

  static PlayHistoryEntry? fromJson(Map<String, dynamic> json) {
    try {
      return PlayHistoryEntry(
        track: TrackDto.fromJson(
          Map<String, dynamic>.from(json['track'] as Map),
        ),
        lastPlayed: DateTime.parse(json['last'] as String),
        plays: (json['plays'] as num?)?.toInt() ?? 1,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Local listening history per profile (`ytm_profiles/<id>/history.json`,
/// included in the regular backup). A song counts as played after
/// [_countAfter] of actual playback. Feeds the Home screen.
class PlayHistoryController extends ChangeNotifier {
  final PlayerController _player;
  final ProfileController _profiles;

  static const int _maxEntries = 150;
  static const Duration _countAfter = Duration(seconds: 20);

  final List<PlayHistoryEntry> _entries = [];
  String? _profileId;
  String? _pendingTrackId;
  String? _countedTrackId;
  Timer? _countTimer;
  bool _loaded = false;

  PlayHistoryController(this._player, this._profiles) {
    _player.addListener(_onPlayer);
    _profiles.addListener(_onProfiles);
  }

  /// Most recent first.
  List<PlayHistoryEntry> get entries => List.unmodifiable(_entries);
  bool get loaded => _loaded;

  List<TrackDto> recentTracks({int limit = 20}) =>
      _entries.take(limit).map((e) => e.track).toList();

  /// Most played in the last [days] days.
  List<PlayHistoryEntry> topTracks({int limit = 10, int days = 30}) {
    final since = DateTime.now().subtract(Duration(days: days));
    final list = _entries.where((e) => e.lastPlayed.isAfter(since)).toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));
    return list.take(limit).toList();
  }

  Future<void> init() async {
    await _switchTo(_profiles.activeProfileId);
  }

  void _onProfiles() {
    final id = _profiles.activeProfileId;
    if (id != _profileId) unawaited(_switchTo(id));
  }

  void _onPlayer() {
    final track = _player.currentTrack;
    if (track == null) {
      _countTimer?.cancel();
      _pendingTrackId = null;
      return;
    }
    if (track.id != _pendingTrackId) {
      _pendingTrackId = track.id;
      _countedTrackId = null;
      _countTimer?.cancel();
      _countTimer = null;
    }
    if (_countedTrackId == track.id) return;
    // Count only while actually playing; pausing restarts the wait.
    if (_player.isPlaying && _countTimer == null) {
      _countTimer = Timer(_countAfter, () {
        _countTimer = null;
        final now = _player.currentTrack;
        if (now != null && now.id == track.id && _player.isPlaying) {
          _record(now);
        }
      });
    } else if (!_player.isPlaying && (_countTimer?.isActive ?? false)) {
      _countTimer!.cancel();
      _countTimer = null;
    }
  }

  void _record(TrackDto track) {
    // La misma canción con otro id (título + artista) suma a la misma fila.
    final key = TrackDedupe.titleArtistKey(track);
    var i = _entries.indexWhere((e) => e.track.id == track.id);
    if (i < 0 && key != '|') {
      i = _entries.indexWhere(
        (e) => TrackDedupe.titleArtistKey(e.track) == key,
      );
    }
    final plays = i >= 0 ? _entries[i].plays + 1 : 1;
    if (i >= 0) _entries.removeAt(i);
    _entries.insert(
      0,
      PlayHistoryEntry(track: track, lastPlayed: DateTime.now(), plays: plays),
    );
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
    // One count per play; changing song and coming back counts again.
    _countedTrackId = track.id;
    _countTimer = null;
    notifyListeners();
    unawaited(_save());
  }

  /// Pulso: agrega canciones de otra fuente (historial de la cuenta de
  /// YouTube Music) que aún no están, sin duplicar. [tracks] va de la más
  /// escuchada a la menos.
  void importExternal(List<TrackDto> tracks) {
    if (!_loaded || tracks.isEmpty) return;
    final have = {for (final e in _entries) e.track.id};
    final now = DateTime.now();
    var added = 0;
    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      if (t.isLocal || !have.add(t.id)) continue;
      _entries.add(
        PlayHistoryEntry(
          track: t,
          lastPlayed: now.subtract(Duration(hours: 1 + i)),
          plays: (tracks.length - i) > tracks.length * 0.66 ? 3 : 2,
        ),
      );
      added++;
    }
    if (added == 0) return;
    _entries.sort((a, b) => b.lastPlayed.compareTo(a.lastPlayed));
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
    notifyListeners();
    unawaited(_save());
  }

  /// Pulso: restaura el historial de un respaldo .json (combina sin repetir).
  Future<int> restoreEntries(List<dynamic> raw) async {
    final byId = {for (final e in _entries) e.track.id: e};
    var n = 0;
    for (final m in raw.whereType<Map>()) {
      final e = PlayHistoryEntry.fromJson(Map<String, dynamic>.from(m));
      if (e == null) continue;
      final old = byId[e.track.id];
      if (old == null || e.plays > old.plays) {
        byId[e.track.id] = e;
        n++;
      }
    }
    _entries
      ..clear()
      ..addAll(
        byId.values.toList()
          ..sort((a, b) => b.lastPlayed.compareTo(a.lastPlayed)),
      );
    if (_entries.length > _maxEntries) {
      _entries.removeRange(_maxEntries, _entries.length);
    }
    notifyListeners();
    await _save();
    return n;
  }

  Future<File?> _file(String profileId) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final safe = profileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final folder = Directory('${dir.path}/ytm_profiles/$safe');
      await folder.create(recursive: true);
      return File('${folder.path}/history.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _switchTo(String profileId) async {
    _profileId = profileId;
    _entries.clear();
    _loaded = false;
    notifyListeners();
    try {
      final f = await _file(profileId);
      if (f != null && await f.exists()) {
        final data = jsonDecode(await f.readAsString());
        if (data is List && _profileId == profileId) {
          for (final m in data.whereType<Map>()) {
            final e = PlayHistoryEntry.fromJson(Map<String, dynamic>.from(m));
            if (e != null) _entries.add(e);
          }
        }
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final id = _profileId;
    if (id == null) return;
    final f = await _file(id);
    if (f == null) return;
    try {
      await f.writeAsString(
        jsonEncode(_entries.map((e) => e.toJson()).toList()),
      );
      // Include the history in the persistent backup (survives reinstall).
      BackupDao.scheduleBackup(reason: 'history');
    } catch (_) {}
  }

  @override
  void dispose() {
    _countTimer?.cancel();
    _player.removeListener(_onPlayer);
    _profiles.removeListener(_onProfiles);
    super.dispose();
  }
}
