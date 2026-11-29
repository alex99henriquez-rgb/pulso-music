import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/backup_dao.dart';
import '../dao/download_dao.dart';
import '../dao/lyrics_dao.dart';
import '../dto/lyrics_dto.dart';
import '../dto/track_dto.dart';

/// Lyrics & Apple Music karaoke sync controller
/// (timing offsets ported from ytm-rs/src/ui/karaoke.rs).
class LyricsController extends ChangeNotifier {
  /// Visual lead compensation matching Better Lyrics / ytm-rs:
  /// +150 ms for word/syllable sync, +115 ms for line sync.
  static const int wordSyncLeadMs = 150;
  static const int lineSyncLeadMs = 115;

  final LyricsDao _lyricsDao;
  final DownloadDao _downloadDao;

  String? _currentVideoId;
  LyricsSetDto _lyricsSet = const LyricsSetDto();
  LyricsProvider? _selectedProvider;
  bool _loading = false;
  bool _translating = false;
  bool _showTranslation = false;
  LyricsExtrasDto? _extras;

  /// Per-song|provider manual timing offset in milliseconds.
  final Map<String, int> _offsetsMs = {};

  LyricsDisplayStyle _displayStyle = LyricsDisplayStyle.appleMusic;

  LyricsController(this._lyricsDao, this._downloadDao) {
    _loadDisplayStyle();
  }

  LyricsDisplayStyle get displayStyle => _displayStyle;

  void setDisplayStyle(LyricsDisplayStyle style) {
    if (_displayStyle == style) return;
    _displayStyle = style;
    notifyListeners();
    _saveDisplayStyle();
  }

  Future<File> _styleFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/apolo_lyrics_style.txt');
  }

  Future<void> _loadDisplayStyle() async {
    try {
      final f = await _styleFile();
      if (!await f.exists()) return;
      final s = LyricsDisplayStyle.fromName((await f.readAsString()).trim());
      if (s != _displayStyle) {
        _displayStyle = s;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _saveDisplayStyle() async {
    try {
      final f = await _styleFile();
      await f.writeAsString(_displayStyle.name, flush: true);
      BackupDao.scheduleBackup(reason: 'lyrics_style');
    } catch (_) {}
  }

  LyricsSetDto get lyricsSet => _lyricsSet;
  bool get loading => _loading;
  bool get translating => _translating;
  bool get showTranslation => _showTranslation;
  LyricsExtrasDto? get extras => _extras;

  LyricsDto? get activeLyrics {
    if (_lyricsSet.isEmpty) return null;
    if (_selectedProvider != null) {
      final found = _lyricsSet.getByProvider(_selectedProvider!);
      if (found != null) return found;
    }
    return _lyricsSet.sources.first;
  }

  int get currentOffsetMs {
    final vid = _currentVideoId;
    final prov = activeLyrics?.provider;
    if (vid == null || prov == null) return 0;
    return _offsetsMs['$vid|${prov.key}'] ?? 0;
  }

  /// Saves user-authored / synced lyrics locally and switches to display them immediately.
  Future<void> saveCustomLyrics(TrackDto track, LyricsDto customLyrics) async {
    await _downloadDao.saveCustomLyrics(track.id, customLyrics);
    if (_currentVideoId == track.id) {
      final merged = <LyricsDto>[
        customLyrics,
        ..._lyricsSet.sources.where((s) => s.provider != LyricsProvider.custom),
      ];
      _lyricsSet = LyricsSetDto(sources: merged);
      _selectedProvider = LyricsProvider.custom;
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> loadForTrack(TrackDto track, {bool force = false}) async {
    if (!force && _currentVideoId == track.id) return;
    _currentVideoId = track.id;
    _loading = true;
    _lyricsSet = const LyricsSetDto();
    _selectedProvider = null;
    _extras = null;
    _showTranslation = false;
    notifyListeners();

    try {
      // 1. Offline lyrics first if downloaded
      final offline = await _downloadDao.loadOfflineLyrics(track.id);
      if (offline != null && !offline.isEmpty && _currentVideoId == track.id) {
        _lyricsSet = offline;
        _selectedProvider = offline.sources.first.provider;
        _loading = false;
        notifyListeners();
        return;
      }

      // 2. Fetch online in parallel (Unison + LRCLib + YTM)
      final online = await _lyricsDao.fetchLyrics(track);
      if (_currentVideoId == track.id) {
        _lyricsSet = online;
        _selectedProvider =
            online.sources.isNotEmpty ? online.sources.first.provider : null;
        if (!online.isEmpty && _downloadDao.isDownloaded(track.id)) {
          await _downloadDao.saveOfflineLyrics(track.id, online);
        }
      }
    } catch (_) {
    } finally {
      if (_currentVideoId == track.id) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  void selectProvider(LyricsProvider provider) {
    if (_selectedProvider == provider) return;
    _selectedProvider = provider;
    _extras = null;
    _showTranslation = false;
    notifyListeners();
  }

  void adjustOffsetMs(int deltaMs) {
    final vid = _currentVideoId;
    final prov = activeLyrics?.provider;
    if (vid == null || prov == null) return;
    final key = '$vid|${prov.key}';
    _offsetsMs[key] = ((_offsetsMs[key] ?? 0) + deltaMs).clamp(-5000, 5000);
    notifyListeners();
  }

  Future<void> toggleTranslation({String targetLang = 'es'}) async {
    final l = activeLyrics;
    if (l == null) return;
    if (_showTranslation) {
      _showTranslation = false;
      notifyListeners();
      return;
    }
    _showTranslation = true;
    if (_extras != null) {
      notifyListeners();
      return;
    }
    _translating = true;
    notifyListeners();
    try {
      final rawLines = l.lines.map((e) => e.text).toList();
      _extras = await _lyricsDao.translateLines(
        rawLines,
        sourceLang: l.language,
        targetLang: targetLang,
      );
    } finally {
      _translating = false;
      notifyListeners();
    }
  }

  /// Computes effective display timestamp (ms) including perceptual lead + manual offset.
  int effectiveTimeMs(Duration playbackPos) {
    final l = activeLyrics;
    if (l == null) return playbackPos.inMilliseconds;
    final lead = switch (l.sync) {
      LyricsSyncType.word => wordSyncLeadMs,
      LyricsSyncType.line => lineSyncLeadMs,
      LyricsSyncType.none => 0,
    };
    return playbackPos.inMilliseconds + lead - currentOffsetMs;
  }

  /// Returns the index of the currently active lyric line, or -1 if unsynced/none.
  int activeLineIndex(Duration playbackPos) {
    final l = activeLyrics;
    if (l == null || l.sync == LyricsSyncType.none || l.lines.isEmpty) return -1;
    final t = effectiveTimeMs(playbackPos);
    var active = -1;
    for (var i = 0; i < l.lines.length; i++) {
      if (l.lines[i].startMs <= t) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }
}

