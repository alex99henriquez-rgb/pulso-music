import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/ytm_dao.dart';
import '../dto/track_dto.dart';
import 'play_history_controller.dart';
import 'profile_controller.dart';

/// One automatically built mix ("Mix diario 1", "Descubrimiento").
class DailyMixDto {
  final String id;
  final String title;
  final String subtitle;
  final List<TrackDto> tracks;

  /// Only songs the user hasn't played yet.
  final bool discovery;

  const DailyMixDto({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.tracks,
    this.discovery = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'discovery': discovery,
        'tracks': tracks.map((t) => t.toJson()).toList(),
      };

  static DailyMixDto fromJson(Map<String, dynamic> j) => DailyMixDto(
        id: j['id'] as String,
        title: j['title'] as String,
        subtitle: j['subtitle'] as String? ?? '',
        discovery: j['discovery'] as bool? ?? false,
        tracks: (j['tracks'] as List)
            .map((e) => TrackDto.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

/// Builds up to three "Mix diario" from the artists the profile listens to
/// most (familiar songs mixed with YouTube Music radio), plus a
/// "Descubrimiento" of songs never played. Built once a day per profile and
/// cached in `ytm_profiles/<id>/daily_mixes.json`, so they stay the same all
/// day and cost no requests after the first build.
class DailyMixController extends ChangeNotifier {
  final YtmDao _ytm;
  final PlayHistoryController _history;
  final ProfileController _profiles;

  static const int _mixSize = 25;
  static const int _minHistoryTracks = 6;

  List<DailyMixDto> _mixes = const [];
  String? _builtKey;
  bool _building = false;
  DateTime? _lastAttempt;

  String _profileId;

  DailyMixController(this._ytm, this._history, this._profiles)
      : _profileId = _profiles.activeProfileId {
    _profiles.addListener(_onProfile);
  }

  List<DailyMixDto> get mixes => _mixes;
  bool get building => _building;

  DailyMixDto? byId(String id) {
    for (final m in _mixes) {
      if (m.id == id) return m;
    }
    return null;
  }

  static String _today() {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  void _onProfile() {
    if (_profiles.activeProfileId == _profileId) return;
    _profileId = _profiles.activeProfileId;
    _mixes = const [];
    _builtKey = null;
    _lastAttempt = null;
    notifyListeners();
    unawaited(ensureFresh());
  }

  Future<File?> _file(String profileId) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final safe = profileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final folder = Directory('${dir.path}/ytm_profiles/$safe');
      await folder.create(recursive: true);
      return File('${folder.path}/daily_mixes.json');
    } catch (_) {
      return null;
    }
  }

  /// Loads today's mixes from disk, or builds them (needs internet).
  Future<void> ensureFresh() async {
    final profileId = _profiles.activeProfileId;
    final key = '$profileId|${_today()}';
    if (_builtKey == key || _building) return;
    // A failed build (offline, little history) waits a while before retrying.
    final last = _lastAttempt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 10)) {
      return;
    }
    _lastAttempt = DateTime.now();
    _building = true;
    try {
      final file = await _file(profileId);
      if (file != null && await file.exists()) {
        try {
          final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
          final cached = (j['mixes'] as List)
              .map((e) => DailyMixDto.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
          if (j['date'] == _today()) {
            _mixes = cached;
            _builtKey = key;
            notifyListeners();
            return;
          }
          // Yesterday's mixes are better than nothing while today's build.
          if (_mixes.isEmpty) {
            _mixes = cached;
            notifyListeners();
          }
        } catch (_) {}
      }

      final built = await _build();
      if (_profiles.activeProfileId != profileId) return;
      if (built.isEmpty) return; // offline or not enough history: retry later
      _mixes = built;
      _builtKey = key;
      notifyListeners();
      try {
        await file?.writeAsString(jsonEncode({
          'date': _today(),
          'mixes': built.map((m) => m.toJson()).toList(),
        }));
      } catch (_) {}
    } finally {
      _building = false;
      // The profile changed while building: build for the new one.
      if (_profiles.activeProfileId != profileId) {
        _lastAttempt = null;
        unawaited(ensureFresh());
      }
    }
  }

  Future<List<DailyMixDto>> _build() async {
    final since = DateTime.now().subtract(const Duration(days: 60));
    final history = _history.entries
        .where((e) => !e.track.isLocal && e.lastPlayed.isAfter(since))
        .toList();
    if (history.length < _minHistoryTracks) return const [];

    // Same order all day, different every day.
    final rng = Random(_today().hashCode ^ _profiles.activeProfileId.hashCode);
    final heard = {for (final e in _history.entries) e.track.id};

    // Artists ranked by plays (main artist of each song).
    final byArtist = <String, List<PlayHistoryEntry>>{};
    for (final e in history) {
      if (e.track.artists.isEmpty) continue;
      final name = e.track.artists.first.name.trim();
      if (name.length < 2) continue;
      byArtist.putIfAbsent(name, () => []).add(e);
    }
    int score(List<PlayHistoryEntry> l) => l.fold(0, (s, e) => s + e.plays);
    final artists = byArtist.entries.toList()
      ..sort((a, b) => score(b.value).compareTo(score(a.value)));

    final used = <String>{};
    final mixes = <DailyMixDto>[];

    for (final artist in artists.take(3)) {
      final own = [...artist.value]..sort((a, b) => b.plays.compareTo(a.plays));
      final seeds = own.take(2).map((e) => e.track).toList();
      final radio = await _radios(seeds);
      if (radio.isEmpty) continue;

      // ~30% songs you already love, the rest new from the radio.
      final familiar = own.map((e) => e.track).where((t) => !used.contains(t.id)).take(7).toList();
      final fresh = radio.where((t) => !used.contains(t.id)).toList()..shuffle(rng);
      final tracks = <TrackDto>[];
      final seen = <String>{};
      var fi = 0, ri = 0;
      while (tracks.length < _mixSize && (fi < familiar.length || ri < fresh.length)) {
        // One familiar song every three.
        final takeFamiliar = fi < familiar.length && (tracks.length % 3 == 0 || ri >= fresh.length);
        final t = takeFamiliar ? familiar[fi++] : fresh[ri++];
        if (seen.add(t.id)) tracks.add(t);
      }
      if (tracks.length < 8) continue;
      used.addAll(seen);
      mixes.add(DailyMixDto(
        id: 'mix${mixes.length + 1}',
        title: 'Mix diario ${mixes.length + 1}',
        subtitle: _subtitle(tracks),
        tracks: tracks,
      ));
    }

    // Discovery: radio from a few favorites, only songs never played.
    final favs = [...history]..sort((a, b) => b.plays.compareTo(a.plays));
    final pool = favs.take(12).map((e) => e.track).toList()..shuffle(rng);
    final discovery = (await _radios(pool.take(3).toList()))
        .where((t) => !heard.contains(t.id) && !used.contains(t.id))
        .toList()
      ..shuffle(rng);
    if (discovery.length >= 8) {
      final tracks = discovery.take(_mixSize).toList();
      mixes.add(DailyMixDto(
        id: 'discovery',
        title: 'Descubrimiento',
        subtitle: 'Canciones nuevas para ti · ${_subtitle(tracks)}',
        tracks: tracks,
        discovery: true,
      ));
    }
    return mixes;
  }

  Future<List<TrackDto>> _radios(List<TrackDto> seeds) async {
    final batches = await Future.wait(seeds.map(
      (s) => _ytm.fetchRadio(s.id, limit: 25).catchError((_) => const <TrackDto>[]),
    ));
    final out = <TrackDto>[];
    final seen = <String>{};
    for (final b in batches) {
      for (final t in b) {
        if (!t.isLocal && seen.add(t.id)) out.add(t);
      }
    }
    return out;
  }

  /// "Bad Bunny, Karol G, Feid y más".
  static String _subtitle(List<TrackDto> tracks) {
    final names = <String>[];
    for (final t in tracks) {
      if (t.artists.isEmpty) continue;
      final n = t.artists.first.name;
      if (!names.contains(n)) names.add(n);
      if (names.length == 3) break;
    }
    if (names.isEmpty) return '';
    return names.length < 3 ? names.join(', ') : '${names.join(', ')} y más';
  }

  @override
  void dispose() {
    _profiles.removeListener(_onProfile);
    super.dispose();
  }
}
