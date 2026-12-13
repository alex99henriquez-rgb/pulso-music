import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../dto/track_dto.dart';
import 'backup_dao.dart';
import 'listening_context.dart';
import 'music_styles.dart';

/// Cómo se escuchó una canción antes de pasar a otra.
enum ListenSignal { complete, partial, skip }

/// Motor de gustos de Pulso Music (por perfil, solo en el teléfono):
///
/// * **Me gusta / No me gusta**: canciones marcadas y artistas bloqueados
///   ("No volver a recomendar").
/// * **Señales de escucha**: cada canción suma o resta afinidad según cómo
///   se escuchó (completa ≥ 75 %, por partes 25–74 %, salto < 25 % o < 30 s),
///   y lo mismo, más suave, para su artista.
///
/// Inicio, Mixes, Radio/Similares y DJ Pulso usan [isBlocked], [filter] y
/// [affinity] para recomendar mejor. Archivo:
/// `ytm_profiles/<perfil>/pulso_taste_signals.json` (va en el respaldo).
class TasteSignals extends ChangeNotifier {
  TasteSignals._();
  static final TasteSignals I = TasteSignals._();

  static const double _min = -10, _max = 25;

  String? _profileId;
  final Map<String, double> _trackScore = {};
  final Map<String, double> _artistScore = {};
  final Map<String, Map<String, dynamic>> _disliked = {}; // id -> track json
  final Map<String, Map<String, dynamic>> _liked = {}; // id -> track json
  final Map<String, String> _blockedArtists = {}; // norm -> nombre visible
  int completes = 0, partials = 0, skips = 0;
  Timer? _saveTimer;

  static String norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[áàä]'), 'a')
      .replaceAll(RegExp(r'[éèë]'), 'e')
      .replaceAll(RegExp(r'[íìï]'), 'i')
      .replaceAll(RegExp(r'[óòö]'), 'o')
      .replaceAll(RegExp(r'[úùü]'), 'u')
      .replaceAll(RegExp(r'[^a-z0-9ñ ]'), '')
      .trim();

  // ---------------------------------------------------------------- Lectura

  bool isDisliked(String trackId) => _disliked.containsKey(trackId);
  bool isLiked(String trackId) => _liked.containsKey(trackId);
  bool isArtistBlocked(String name) => _blockedArtists.containsKey(norm(name));

  /// Canción con "No me gusta" o de un artista bloqueado.
  bool isBlocked(TrackDto t) =>
      _disliked.containsKey(t.id) ||
      (_blockedArtists.isNotEmpty && t.artists.any((a) => isArtistBlocked(a.name)));

  /// Quita lo bloqueado y lo que el usuario salta una y otra vez.
  List<TrackDto> filter(List<TrackDto> tracks, {bool dropSkipped = true}) {
    if (_disliked.isEmpty && _blockedArtists.isEmpty && (!dropSkipped || _trackScore.isEmpty)) {
      return tracks;
    }
    return [
      for (final t in tracks)
        if (!isBlocked(t) && (!dropSkipped || (_trackScore[t.id] ?? 0) > -4.5)) t,
    ];
  }

  double trackAffinity(String id) => _trackScore[id] ?? 0;

  double artistAffinity(String name) => _artistScore[norm(name)] ?? 0;

  /// Afinidad total de una canción (canción + 40 % de sus artistas).
  double affinity(TrackDto t) {
    var s = _trackScore[t.id] ?? 0;
    for (final a in t.artists) {
      s += 0.4 * (_artistScore[norm(a.name)] ?? 0);
    }
    if (_liked.containsKey(t.id)) s += 6;
    return s;
  }

  /// Ordena por afinidad conservando el orden original en empates.
  List<TrackDto> rank(List<TrackDto> tracks) {
    final indexed = [for (var i = 0; i < tracks.length; i++) (i, tracks[i], affinity(tracks[i]))];
    indexed.sort((a, b) {
      final c = b.$3.compareTo(a.$3);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  List<TrackDto> get dislikedTracks => [
        for (final j in _disliked.values)
          if (_safeTrack(j) case final t?) t,
      ];

  List<TrackDto> get likedTracks => [
        for (final j in _liked.values)
          if (_safeTrack(j) case final t?) t,
      ];

  List<String> get blockedArtists => _blockedArtists.values.toList();

  /// Artistas con más y menos afinidad (para "Tu Pulso").
  List<(String, double)> topArtistAffinity({int limit = 5, bool negative = false}) {
    final names = <String, String>{};
    for (final e in _artistNames.entries) {
      names[e.key] = e.value;
    }
    final list = _artistScore.entries
        .where((e) => negative ? e.value < 0 : e.value > 0)
        .map((e) => (names[e.key] ?? e.key, e.value))
        .toList()
      ..sort((a, b) => negative ? a.$2.compareTo(b.$2) : b.$2.compareTo(a.$2));
    return list.take(limit).toList();
  }

  final Map<String, String> _artistNames = {};

  static TrackDto? _safeTrack(Map<String, dynamic> j) {
    try {
      return TrackDto.fromJson(j);
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------- Escritura

  /// Registra cómo se escuchó [track]. [fraction] = parte escuchada (0–1).
  ///
  /// v1.0.11 · [context]: sesión de estilo / ánimo en la que sonó. Saltar
  /// una canción que ya te gusta dentro de un estilo o ánimo NO la castiga
  /// como si la odiaras: casi no baja su gusto global, sale de esa sesión y,
  /// si estaba en el estilo solo por aprendizaje, se suelta de ese estilo
  /// («me gusta, pero no para Rap conciencia»).
  ListenSignal? recordListen(
    TrackDto track, {
    required double fraction,
    required int seconds,
    ListenContext? context,
  }) {
    if (track.id.isEmpty) return null;
    // v1.0.13 · «No encaja aquí»: ese salto no toca el gusto global.
    if (_ignoreNext.remove(track.id)) return null;
    if (seconds < 2) return null;
    final ListenSignal signal;
    if (fraction >= 0.75) {
      signal = ListenSignal.complete;
    } else if (fraction < 0.25 || seconds < 30) {
      signal = ListenSignal.skip;
    } else {
      signal = ListenSignal.partial;
    }
    var (trackDelta, artistDelta) = switch (signal) {
      ListenSignal.complete => (2.0, 1.0),
      ListenSignal.partial => (0.3, 0.1),
      ListenSignal.skip => (-1.5, -0.4),
    };
    if (signal == ListenSignal.skip && context != null) {
      if (isAlreadyLoved(track)) {
        (trackDelta, artistDelta) = contextSkipDelta;
      }
      ContextSkips.I.add(context.key, track.id);
      final style = context.styleId;
      if (style != null) StyleVetoes.I.onContextSkip(style, track);
    }
    switch (signal) {
      case ListenSignal.complete:
        completes++;
      case ListenSignal.partial:
        partials++;
      case ListenSignal.skip:
        skips++;
    }
    _bump(_trackScore, track.id, trackDelta);
    for (final a in track.artists.take(2)) {
      final key = norm(a.name);
      if (key.isEmpty) continue;
      _artistNames[key] = a.name;
      _bump(_artistScore, key, artistDelta);
    }
    _changed();
    return signal;
  }

  final Set<String> _ignoreNext = {};

  /// v1.0.13 · La próxima escucha registrada de [trackId] se ignora (la
  /// canción se sacó con «No encaja aquí», no porque no guste).
  void ignoreNextListen(String trackId) {
    if (trackId.isNotEmpty) _ignoreNext.add(trackId);
  }

  bool willIgnore(String trackId) => _ignoreNext.contains(trackId);

  /// Penalización amortiguada de un salto contextual de algo que te gusta.
  static const (double, double) contextSkipDelta = (-0.3, 0.0);

  /// Ya te gusta: Me gusta, buena afinidad de la canción o de su artista.
  bool isAlreadyLoved(TrackDto t) {
    if (_liked.containsKey(t.id)) return true;
    if ((_trackScore[t.id] ?? 0) >= 2) return true;
    for (final a in t.artists.take(2)) {
      if ((_artistScore[norm(a.name)] ?? 0) >= 3) return true;
    }
    return false;
  }

  void _bump(Map<String, double> map, String key, double delta) {
    final v = ((map[key] ?? 0) + delta).clamp(_min, _max).toDouble();
    if (v.abs() < 0.05) {
      map.remove(key);
    } else {
      map[key] = v;
    }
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
      explicit: t.explicit,
    ).toJson();
  }

  /// "Me gusta": afinidad fuerte para la canción y su artista.
  void setLiked(TrackDto t, bool liked) {
    if (liked) {
      _liked[t.id] = _compact(t);
      _disliked.remove(t.id);
      _bump(_trackScore, t.id, 4);
      for (final a in t.artists.take(2)) {
        final key = norm(a.name);
        if (key.isEmpty) continue;
        _artistNames[key] = a.name;
        _bump(_artistScore, key, 2);
      }
    } else {
      _liked.remove(t.id);
    }
    _changed();
  }

  /// "No me gusta": no se vuelve a recomendar.
  void setDisliked(TrackDto t, bool disliked) {
    if (disliked) {
      _disliked[t.id] = _compact(t);
      _liked.remove(t.id);
      _trackScore[t.id] = _min;
      for (final a in t.artists.take(1)) {
        final key = norm(a.name);
        if (key.isEmpty) continue;
        _artistNames[key] = a.name;
        _bump(_artistScore, key, -1);
      }
    } else {
      _disliked.remove(t.id);
      _trackScore.remove(t.id);
    }
    _changed();
  }

  /// Pulso: afinidad que llega de otra fuente (p. ej. tus artistas top de
  /// Spotify). [delta] positivo acerca al artista; se limita como el resto.
  void boostArtist(String name, double delta) {
    final key = norm(name);
    if (key.isEmpty || _blockedArtists.containsKey(key)) return;
    _artistNames[key] = name;
    _bump(_artistScore, key, delta);
    _changed();
  }

  void setArtistBlocked(String name, bool blocked) {
    final key = norm(name);
    if (key.isEmpty) return;
    if (blocked) {
      _blockedArtists[key] = name;
    } else {
      _blockedArtists.remove(key);
    }
    _changed();
  }

  void _changed() {
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () => unawaited(save()));
  }

  // ---------------------------------------------------------- Persistencia

  static Future<File?> _file(String profileId) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final safe = profileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final folder = Directory('${dir.path}/ytm_profiles/$safe');
      await folder.create(recursive: true);
      return File('${folder.path}/pulso_taste_signals.json');
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'tracks': _trackScore,
        'artists': _artistScore,
        'artist_names': _artistNames,
        'disliked': _disliked,
        'liked': _liked,
        'blocked_artists': _blockedArtists,
        'counts': [completes, partials, skips],
        'style_vetoes': StyleVetoes.I.toJson(),
      };

  void _fromJson(Map<String, dynamic> j) {
    void doubles(Object? src, Map<String, double> dst) {
      if (src is Map) {
        src.forEach((k, v) {
          if (k is String && v is num) dst[k] = v.toDouble();
        });
      }
    }

    void maps(Object? src, Map<String, Map<String, dynamic>> dst) {
      if (src is Map) {
        src.forEach((k, v) {
          if (k is String && v is Map) dst[k] = Map<String, dynamic>.from(v);
        });
      }
    }

    void strings(Object? src, Map<String, String> dst) {
      if (src is Map) {
        src.forEach((k, v) {
          if (k is String && v is String) dst[k] = v;
        });
      }
    }

    doubles(j['tracks'], _trackScore);
    doubles(j['artists'], _artistScore);
    strings(j['artist_names'], _artistNames);
    maps(j['disliked'], _disliked);
    maps(j['liked'], _liked);
    strings(j['blocked_artists'], _blockedArtists);
    StyleVetoes.I.load(j['style_vetoes']);
    final c = j['counts'];
    if (c is List && c.length == 3) {
      completes = (c[0] as num).toInt();
      partials = (c[1] as num).toInt();
      skips = (c[2] as num).toInt();
    }
  }

  void _clear() {
    _trackScore.clear();
    _artistScore.clear();
    _artistNames.clear();
    _disliked.clear();
    _liked.clear();
    _blockedArtists.clear();
    completes = partials = skips = 0;
    StyleVetoes.I.clear();
  }

  Future<void> loadProfile(String profileId) async {
    if (_profileId != null && _profileId != profileId) await save();
    _profileId = profileId;
    _clear();
    try {
      final f = await _file(profileId);
      if (f != null && await f.exists()) {
        final data = jsonDecode(await f.readAsString());
        if (data is Map && _profileId == profileId) {
          _fromJson(Map<String, dynamic>.from(data));
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> restoreFrom(Map<String, dynamic> j) async {
    _clear();
    _fromJson(j);
    notifyListeners();
    await save();
  }

  Future<void> save() async {
    _saveTimer?.cancel();
    final id = _profileId;
    if (id == null) return;
    final f = await _file(id);
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()), flush: true);
      await tmp.rename(f.path);
      BackupDao.scheduleBackup(reason: 'taste_signals');
    } catch (_) {}
  }
}
