import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/monthly_pulse.dart';

import '../dao/track_dedupe.dart';
import '../dto/track_dto.dart';
import 'player_controller.dart';
import 'profile_controller.dart';
import 'profile_stats.dart';

/// Tiempo escuchado de una canción (para "Tu Pulso").
class TrackListenStat {
  final TrackDto track;
  final int seconds;
  final int plays;
  const TrackListenStat(this.track, this.seconds, this.plays);
}

/// Tiempo escuchado de un artista.
class ArtistListenStat {
  final String name;
  final int seconds;
  final int plays;
  const ArtistListenStat(this.name, this.seconds, this.plays);
}

/// "Tu Pulso": registra en el teléfono (por perfil) los segundos realmente
/// escuchados, las reproducciones por canción y artista, y los días con
/// música para calcular la racha. Nada sale del teléfono.
///
/// Archivo: `ytm_profiles/<perfil>/pulso_stats.json`.
class ListeningStatsController extends ChangeNotifier {
  final PlayerController _player;
  final ProfileController _profiles;

  static const Duration _countPlayAfter = Duration(seconds: 20);
  static const int _maxTracks = 600;

  ListeningStatsController(this._player, this._profiles) {
    _profiles.addListener(_onProfiles);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  Timer? _ticker;
  String? _profileId;
  bool _loaded = false;
  bool _dirty = false;
  int _sinceSave = 0;

  int _totalSeconds = 0;
  final Map<String, int> _daySeconds = {}; // yyyy-MM-dd -> segundos
  final Map<String, Map<String, dynamic>> _tracks = {}; // id -> {t, s, p, last}
  final Map<String, List<int>> _artists = {}; // nombre -> [segundos, plays]
  DateTime? _since;

  /// v1.0.14: escucha por mes (tarjeta «Tu Pulso»).
  final MonthlyPulseLog months = MonthlyPulseLog();

  /// Tarjeta del mes de [month] (mes actual o anterior).
  TuPulsoCardData cardFor(DateTime month) =>
      TuPulsoCardData.build(months.months[MonthlyPulseLog.keyOf(month)], month);

  String? _sessionTrackId;
  int _sessionSeconds = 0;
  bool _sessionCounted = false;

  bool get loaded => _loaded;
  int get totalSeconds => _totalSeconds;
  int get totalMinutes => _totalSeconds ~/ 60;
  DateTime? get since => _since;
  int get daysWithMusic => _daySeconds.values.where((s) => s >= 60).length;

  Future<void> init() => _switchTo(_profiles.activeProfileId);

  void _onProfiles() {
    final id = _profiles.activeProfileId;
    if (id != _profileId) unawaited(_switchTo(id));
  }

  static String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _tick() {
    if (!_loaded || !_player.isPlaying || _player.isBuffering) return;
    final track = _player.currentTrack;
    if (track == null) return;

    if (track.id != _sessionTrackId) {
      _sessionTrackId = track.id;
      _sessionSeconds = 0;
      _sessionCounted = false;
    }
    _sessionSeconds++;
    _totalSeconds++;
    final now = DateTime.now();
    _since ??= now;
    final key = _dayKey(now);
    _daySeconds[key] = (_daySeconds[key] ?? 0) + 1;

    final entry = _tracks.putIfAbsent(
      track.id,
      () => {
        't': _compact(track),
        's': 0,
        'p': 0,
        'last': now.toIso8601String(),
      },
    );
    entry['s'] = ((entry['s'] as num?)?.toInt() ?? 0) + 1;
    entry['last'] = now.toIso8601String();

    final countNow =
        !_sessionCounted && _sessionSeconds >= _countPlayAfter.inSeconds;
    if (countNow) {
      _sessionCounted = true;
      entry['p'] = ((entry['p'] as num?)?.toInt() ?? 0) + 1;
    }
    months.tick(track, now, countPlay: countNow);
    for (final a in track.artists) {
      final name = a.name.trim();
      if (name.isEmpty) continue;
      final v = _artists.putIfAbsent(name, () => [0, 0]);
      v[0]++;
      if (countNow) v[1]++;
    }

    _dirty = true;
    if (++_sinceSave >= 30) {
      _sinceSave = 0;
      unawaited(_save());
    }
    // Refresca la pantalla como mucho cada 5 s.
    if (_totalSeconds % 5 == 0) notifyListeners();
  }

  static Map<String, dynamic> _compact(TrackDto t) {
    final thumbs = [...t.thumbs]..sort((a, b) => a.width.compareTo(b.width));
    return TrackDto(
      id: t.id,
      title: t.title,
      artists: t.artists,
      album: t.album,
      durationSeconds: t.durationSeconds,
      thumbs: thumbs.isEmpty ? const [] : [thumbs.last],
      musicVideo: t.musicVideo,
      video: t.video,
      explicit: t.explicit,
    ).toJson();
  }

  /// Segundos escuchados en los últimos [days] días (0 = todo).
  int secondsInLast(int days) {
    if (days <= 0) return _totalSeconds;
    final now = DateTime.now();
    var total = 0;
    for (var i = 0; i < days; i++) {
      total += _daySeconds[_dayKey(now.subtract(Duration(days: i)))] ?? 0;
    }
    return total;
  }

  /// Minutos por día de los últimos 7 días (del más antiguo a hoy).
  List<({String label, int minutes})> lastWeek() {
    const names = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    final now = DateTime.now();
    return [
      for (var i = 6; i >= 0; i--)
        () {
          final d = now.subtract(Duration(days: i));
          return (
            label: names[d.weekday - 1],
            minutes: (_daySeconds[_dayKey(d)] ?? 0) ~/ 60,
          );
        }(),
    ];
  }

  /// Días seguidos (hasta hoy o ayer) con al menos 1 minuto de música.
  int get currentStreak {
    final now = DateTime.now();
    var day = now;
    if ((_daySeconds[_dayKey(day)] ?? 0) < 60) {
      day = day.subtract(const Duration(days: 1));
    }
    var streak = 0;
    while ((_daySeconds[_dayKey(day)] ?? 0) >= 60) {
      streak++;
      day = day.subtract(const Duration(days: 1));
    }
    return streak;
  }

  /// La racha más larga registrada.
  int get bestStreak {
    if (_daySeconds.isEmpty) return 0;
    final days =
        _daySeconds.entries
            .where((e) => e.value >= 60)
            .map((e) => DateTime.tryParse(e.key))
            .whereType<DateTime>()
            .toList()
          ..sort();
    var best = 0, run = 0;
    DateTime? prev;
    for (final d in days) {
      run = (prev != null && d.difference(prev).inDays == 1) ? run + 1 : 1;
      if (run > best) best = run;
      prev = d;
    }
    return best;
  }

  List<TrackListenStat> topTracks({int limit = 10}) {
    // v1.0.5: una canción con dos ids (mismo título + artista) es una sola fila.
    final byKey = <String, TrackListenStat>{};
    for (final e in _tracks.values) {
      try {
        final t = TrackDto.fromJson(Map<String, dynamic>.from(e['t'] as Map));
        final s = (e['s'] as num?)?.toInt() ?? 0;
        final p = (e['p'] as num?)?.toInt() ?? 0;
        final title = TrackDedupe.normalize(t.title);
        final key = title.isEmpty
            ? 'id:${t.id}'
            : TrackDedupe.titleArtistKey(t);
        final old = byKey[key];
        if (old == null) {
          byKey[key] = TrackListenStat(t, s, p);
        } else {
          // Segundos y reproducciones de cada id son escuchas reales: se suman;
          // se queda el id con más tiempo escuchado.
          final keep = s > old.seconds ? t : old.track;
          byKey[key] = TrackListenStat(keep, old.seconds + s, old.plays + p);
        }
      } catch (_) {}
    }
    final list = byKey.values.toList();
    list.sort((a, b) {
      final c = b.plays.compareTo(a.plays);
      return c != 0 ? c : b.seconds.compareTo(a.seconds);
    });
    return list.take(limit).toList();
  }

  List<ArtistListenStat> topArtists({int limit = 10}) {
    // v1.0.5: «Bad Bunny», «bad bunny » y «Bád Bunny» son el mismo artista.
    final merged = <String, ArtistListenStat>{};
    final best = <String, int>{};
    for (final e in _artists.entries) {
      final k = ProfileStats.artistKey(e.key);
      final old = merged[k];
      if (old == null) {
        merged[k] = ArtistListenStat(e.key, e.value[0], e.value[1]);
        best[k] = e.value[0];
      } else {
        final name = e.value[0] > (best[k] ?? 0) ? e.key : old.name;
        if (e.value[0] > (best[k] ?? 0)) best[k] = e.value[0];
        merged[k] = ArtistListenStat(
          name,
          old.seconds + e.value[0],
          old.plays + e.value[1],
        );
      }
    }
    final list = merged.values.toList()
      ..sort((a, b) => b.seconds.compareTo(a.seconds));
    return list.take(limit).toList();
  }

  /// Hora del día en que más escuchas (aprox., por las canciones recientes).
  String get topTrackCountLabel => '${_tracks.length} canciones distintas';

  // ------------------------------------------------------------ Persistencia

  Future<File?> _file(String profileId) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final safe = profileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final folder = Directory('${dir.path}/ytm_profiles/$safe');
      await folder.create(recursive: true);
      return File('${folder.path}/pulso_stats.json');
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
    'v': 1,
    'total': _totalSeconds,
    'since': _since?.toIso8601String(),
    'days': _daySeconds,
    'tracks': _tracks,
    'artists': _artists,
    'months': months.toJson(),
  };

  void _fromJson(Map<String, dynamic> j) {
    months.load(j['months']);
    _totalSeconds = (j['total'] as num?)?.toInt() ?? 0;
    _since = DateTime.tryParse(j['since'] as String? ?? '');
    final days = j['days'];
    if (days is Map) {
      days.forEach((k, v) {
        if (k is String && v is num) _daySeconds[k] = v.toInt();
      });
    }
    final tracks = j['tracks'];
    if (tracks is Map) {
      tracks.forEach((k, v) {
        if (k is String && v is Map) _tracks[k] = Map<String, dynamic>.from(v);
      });
    }
    final artists = j['artists'];
    if (artists is Map) {
      artists.forEach((k, v) {
        if (k is String && v is List && v.length >= 2) {
          _artists[k] = [(v[0] as num).toInt(), (v[1] as num).toInt()];
        }
      });
    }
  }

  /// Reemplaza las estadísticas (restaurar respaldo JSON).
  Future<void> restoreFrom(Map<String, dynamic> j) async {
    _clear();
    _fromJson(j);
    _dirty = true;
    await _save();
    notifyListeners();
  }

  void _clear() {
    _totalSeconds = 0;
    _since = null;
    _daySeconds.clear();
    _tracks.clear();
    _artists.clear();
    months.months.clear();
    _sessionTrackId = null;
  }

  Future<void> reset() async {
    _clear();
    _dirty = true;
    await _save();
    notifyListeners();
  }

  Future<void> _switchTo(String profileId) async {
    if (_profileId != null && _dirty) await _save();
    _profileId = profileId;
    _loaded = false;
    _clear();
    notifyListeners();
    try {
      final f = await _file(profileId);
      if (f != null && await f.exists()) {
        final data = jsonDecode(await f.readAsString());
        if (data is Map && _profileId == profileId) {
          _fromJson(Map<String, dynamic>.from(data));
        }
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> flush() => _save();

  Future<void> _save() async {
    final id = _profileId;
    if (id == null || !_dirty) return;
    // Limita el tamaño: conserva las canciones más escuchadas.
    if (_tracks.length > _maxTracks) {
      final keep = _tracks.entries.toList()
        ..sort(
          (a, b) => ((b.value['s'] as num?) ?? 0).compareTo(
            (a.value['s'] as num?) ?? 0,
          ),
        );
      _tracks
        ..clear()
        ..addEntries(keep.take(_maxTracks));
    }
    final f = await _file(id);
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()), flush: true);
      await tmp.rename(f.path);
      _dirty = false;
    } catch (_) {}
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_save());
    _profiles.removeListener(_onProfiles);
    super.dispose();
  }
}
