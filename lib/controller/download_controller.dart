import 'package:flutter/foundation.dart';

import '../dao/download_dao.dart';
import '../dto/download_dto.dart';
import '../dto/track_dto.dart';

/// Progress of downloading a whole playlist or album.
class CollectionDownloadJob {
  final String id;
  final String title;
  final int total;
  int done = 0;
  int failed = 0;
  bool cancelled = false;

  CollectionDownloadJob({required this.id, required this.title, required this.total});

  int get finished => done + failed;
  double get progress => total == 0 ? 1 : finished / total;
}

class DownloadController extends ChangeNotifier {
  final DownloadDao _downloadDao;

  final Map<String, DownloadTaskDto> _activeTasks = {};
  final Map<String, CollectionDownloadJob> _jobs = {};
  List<DownloadEntryDto> _downloads = const [];
  bool _ready = false;

  DownloadController(this._downloadDao);

  bool get ready => _ready;
  List<DownloadEntryDto> get downloads => _downloads;
  Map<String, DownloadTaskDto> get activeTasks => Map.unmodifiable(_activeTasks);

  Future<void> init({String? profileId}) async {
    await _downloadDao.init(profileId: profileId);
    _downloads = _downloadDao.allDownloads;
    _ready = true;
    notifyListeners();
  }

  /// Switches the active profile's isolated download library.
  Future<void> switchProfile(String profileId) async {
    for (final job in _jobs.values) {
      job.cancelled = true;
    }
    _activeTasks.clear();
    await _downloadDao.switchProfile(profileId);
    _downloads = _downloadDao.allDownloads;
    _ready = true;
    notifyListeners();
  }

  bool isDownloaded(String videoId) => _downloadDao.isDownloaded(videoId);

  DownloadTaskDto? taskFor(String videoId) => _activeTasks[videoId];

  /// Collection downloads in progress (playlist / album id → job).
  List<CollectionDownloadJob> get collectionJobs => List.unmodifiable(_jobs.values);
  CollectionDownloadJob? jobFor(String collectionId) => _jobs[collectionId];

  /// True when every song of [tracks] is already saved on the phone.
  bool allDownloaded(List<TrackDto> tracks) =>
      tracks.isNotEmpty && tracks.every((t) => _downloadDao.isDownloaded(t.id));

  /// Downloads a whole playlist/album one song at a time. Pending songs show
  /// as "queued" right away so the user sees what's coming.
  Future<void> downloadCollection({
    required String id,
    required String title,
    required List<TrackDto> tracks,
  }) async {
    if (_jobs.containsKey(id)) return;
    final pending = <TrackDto>[];
    final seen = <String>{};
    for (final t in tracks) {
      if (!seen.add(t.id) || _downloadDao.isDownloaded(t.id)) continue;
      pending.add(t);
    }
    if (pending.isEmpty) return;

    final job = CollectionDownloadJob(id: id, title: title, total: pending.length);
    _jobs[id] = job;
    for (final t in pending) {
      _activeTasks.putIfAbsent(
        t.id,
        () => DownloadTaskDto(track: t, status: DownloadStatus.queued),
      );
    }
    notifyListeners();

    try {
      for (final t in pending) {
        if (job.cancelled) break;
        await downloadTrack(t);
        if (_downloadDao.isDownloaded(t.id)) {
          job.done++;
        } else {
          job.failed++;
        }
        notifyListeners();
      }
    } finally {
      if (job.cancelled) {
        // Drop songs that were still waiting; finished ones stay.
        _activeTasks.removeWhere(
          (_, task) =>
              task.status == DownloadStatus.queued &&
              pending.any((t) => t.id == task.track.id),
        );
      }
      _jobs.remove(id);
      notifyListeners();
    }
  }

  /// Stops a collection download after the song currently downloading.
  void cancelCollection(String id) {
    final job = _jobs[id];
    if (job == null) return;
    job.cancelled = true;
    notifyListeners();
  }

  Future<void> downloadTrack(TrackDto track) async {
    if (_downloadDao.isDownloaded(track.id)) {
      _activeTasks.remove(track.id);
      return;
    }
    if (_activeTasks[track.id]?.status == DownloadStatus.downloading) return;

    _activeTasks[track.id] = DownloadTaskDto(
      track: track,
      status: DownloadStatus.downloading,
      progress: 0.0,
    );
    notifyListeners();

    try {
      await _downloadDao.downloadTrack(
        track,
        onProgress: (p) {
          _activeTasks[track.id] = DownloadTaskDto(
            track: track,
            status: DownloadStatus.downloading,
            progress: p,
          );
          notifyListeners();
        },
      );
      _activeTasks.remove(track.id);
      _downloads = _downloadDao.allDownloads;
    } catch (e) {
      _activeTasks[track.id] = DownloadTaskDto(
        track: track,
        status: DownloadStatus.failed,
        error: e.toString(),
      );
    }
    notifyListeners();
  }

  Future<void> downloadMany(List<TrackDto> tracks) async {
    for (final t in tracks) {
      if (!_downloadDao.isDownloaded(t.id)) {
        await downloadTrack(t);
      }
    }
  }

  Future<void> deleteDownload(String videoId) async {
    await _downloadDao.deleteDownload(videoId);
    _downloads = _downloadDao.allDownloads;
    notifyListeners();
  }

  // ---------------------------------------------------------- Recovery

  bool _recovering = false;
  int _recoverTotal = 0;
  int _recoverDone = 0;
  int _recoverFailed = 0;

  bool get recovering => _recovering;
  int get recoverTotal => _recoverTotal;
  int get recoverDone => _recoverDone;
  int get recoverFailed => _recoverFailed;

  /// Songs that were downloaded before but whose files are gone.
  Future<List<TrackDto>> missingDownloads() => _downloadDao.missingDownloads();

  /// Recovers lost downloads: first looks for the files in folders of
  /// previous versions, then re-downloads whatever is still missing.
  /// Returns how many songs are back in the library.
  Future<int> recoverMissingDownloads() async {
    if (_recovering) return 0;
    _recovering = true;
    _recoverDone = 0;
    _recoverFailed = 0;
    _recoverTotal = 0;
    notifyListeners();
    var recovered = 0;
    try {
      recovered += await importFromOtherVersions();
      final missing = await _downloadDao.missingDownloads();
      _recoverTotal = missing.length;
      notifyListeners();
      for (final track in missing) {
        await downloadTrack(track);
        if (_downloadDao.isDownloaded(track.id)) {
          recovered++;
        } else {
          _recoverFailed++;
        }
        _recoverDone++;
        notifyListeners();
      }
    } finally {
      _recovering = false;
      _downloads = _downloadDao.allDownloads;
      notifyListeners();
    }
    return recovered;
  }

  /// Imports downloaded songs, covers, and lyrics from previous Apolo versions.
  Future<int> importFromOtherVersions() async {
    final count = await _downloadDao.importFromOtherVersions();
    if (count > 0) {
      _downloads = _downloadDao.allDownloads;
      notifyListeners();
    }
    return count;
  }
}

