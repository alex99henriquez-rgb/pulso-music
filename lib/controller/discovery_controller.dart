import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/listening_context.dart';
import '../dao/discovery_builder.dart';
import '../dao/home_blocks.dart';
import '../dao/music_styles.dart';
import '../dao/network_dao.dart';
import '../dao/playlist_dao.dart';
import '../dao/style_station.dart';
import '../dao/taste_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dao/track_dedupe.dart';
import '../dao/ytm_dao.dart';
import '../dto/track_dto.dart';
import 'download_controller.dart';
import 'play_history_controller.dart';
import 'player_controller.dart';
import 'playlist_controller.dart';
import 'profile_controller.dart';

/// Estado de ánimo de una estación (no es un género).
enum Mood {
  relax('Para relajarse', [
    'chill vibes',
    'lofi relajante',
    'acústico tranquilo',
  ]),
  energy('Con energía', [
    'éxitos para entrenar',
    'música urbana bailable',
    'electro pop hits',
  ]);

  final String label;
  final List<String> queries;
  const Mood(this.label, this.queries);

  bool accepts(TrackDto t) {
    final e = HomeEnergy.score(t);
    return this == Mood.relax ? e <= 0.55 : e >= 0.5;
  }
}

/// v1.0.6: «Descubrimientos para ti» y estaciones «Por estilo y vibra».
///
/// - El pool de descubrimientos sale de la radio de YouTube Music de tus
///   artistas top, SIN nada de tu historial, Me gusta, descargas ni «No me
///   gusta». Se guarda en el teléfono: sin internet se muestra lo último
///   guardado (nunca un error).
/// - Los estilos se detectan de lo que de verdad escuchas (con co-escucha para
///   artistas de nicho) y cada estación mezcla tus semillas de ESE estilo con
///   canciones nuevas parecidas.
class DiscoveryController extends ChangeNotifier {
  final YtmDao _ytm;
  final PlayHistoryController _history;
  final DownloadController _downloads;
  final ProfileController _profiles;
  final PlayerController _player;
  final PlaylistController _playlists;

  DiscoveryController(
    this._ytm,
    this._history,
    this._downloads,
    this._profiles,
    this._player,
    this._playlists,
  );

  List<TrackDto> _pool = const [];
  String? _builtKey;
  String? _loadedProfile;
  bool _loading = false;
  bool _offlineShown = false;

  /// Estación en armado (id de estilo o de ánimo) para mostrar progreso.
  String? _buildingStation;
  String? _message;

  List<TrackDto> get pool => _pool;
  bool get loading => _loading;
  String? get buildingStation => _buildingStation;
  String? get message => _message;
  bool get showingCached => _offlineShown;

  void clearMessage() => _message = null;

  // ------------------------------------------------------------- Conocido

  List<TrackDto> get _liked => [
    ...TasteSignals.I.likedTracks,
    for (final p in _playlists.playlists)
      if (p.id == PlaylistDao.favoritesId) ...p.tracks,
  ];

  /// Todo lo que el usuario ya conoce o rechazó (ids y título + artista).
  ({Set<String> ids, Set<String> keys}) get known {
    final ids = <String>{};
    final keys = <String>{};
    void add(TrackDto t) {
      ids.add(t.id);
      keys.add(TrackDedupe.titleArtistKey(t));
    }

    for (final e in _history.entries) {
      add(e.track);
    }
    for (final t in _liked) {
      add(t);
    }
    for (final d in _downloads.downloads) {
      add(d.track);
    }
    for (final t in TasteSignals.I.dislikedTracks) {
      add(t);
    }
    return (ids: ids, keys: keys);
  }

  bool _blocked(TrackDto t) => TasteSignals.I.isBlocked(t);

  List<String> _topArtistNames() {
    final w = <String, double>{};
    for (final (name, score) in TasteSignals.I.topArtistAffinity(limit: 10)) {
      w[name] = (w[name] ?? 0) + score;
    }
    for (final a in TasteDao.active.value?.artists ?? const []) {
      w[a.name] = (w[a.name] ?? 0) + 3;
    }
    for (final e in _history.entries.take(80)) {
      for (final a in e.track.artists.take(1)) {
        if (a.name.trim().isEmpty) continue;
        w[a.name] = (w[a.name] ?? 0) + e.plays;
      }
    }
    final names =
        w.keys
            .where(
              (n) =>
                  !TasteSignals.I.isArtistBlocked(n) &&
                  TasteSignals.I.artistAffinity(n) > -1,
            )
            .toList()
          ..sort((a, b) => w[b]!.compareTo(w[a]!));
    return names.take(8).toList();
  }

  // ------------------------------------------------------- Descubrimientos

  /// Rehace el pool si cambió la franja (6 h), el perfil o se pide [force].
  Future<void> ensureFresh({bool force = false, int refresh = 0}) async {
    if (_loading) return;
    final profile = _profiles.activeProfileId;
    if (_loadedProfile != profile) {
      _loadedProfile = profile;
      _pool = const [];
      _builtKey = null;
      await _loadCache(profile);
    }
    final now = DateTime.now();
    final key =
        '$profile|${now.year}-${now.month}-${now.day}|${now.hour ~/ 6}|$refresh';
    if (!force && _builtKey == key && _pool.isNotEmpty) return;
    _loading = true;
    notifyListeners();
    try {
      final net = await NetworkDao.status();
      if (!net.connected) {
        // Sin conexión: solo lo guardado, sin errores.
        _offlineShown = _pool.isNotEmpty;
        return;
      }
      final k = known;
      final entries = [..._history.entries]
        ..sort((a, b) => b.plays.compareTo(a.plays));
      final seeds = DiscoveryBuilder.seeds(
        history: [for (final e in entries.take(60)) e.track],
        liked: _liked.take(40).toList(),
        topArtists: _topArtistNames(),
        seed: HomeBlocksBuilder.seedFor(
          sessionSeed: _sessionSeed,
          refreshCount: refresh,
          now: now,
        ),
        count: 4,
      );
      if (seeds.isEmpty) return;
      final fresh = await DiscoveryBuilder.buildPool(
        seeds: seeds,
        radio: (s) => _ytm
            .fetchRadio(s.id, limit: 25)
            .timeout(const Duration(seconds: 12)),
        knownIds: k.ids,
        knownKeys: k.keys,
        isBlocked: _blocked,
      );
      if (fresh.isNotEmpty) {
        _pool = fresh;
        _builtKey = key;
        _offlineShown = false;
        unawaited(_saveCache(profile));
      }
    } catch (_) {
      // Se queda lo que había.
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  static final int _sessionSeed =
      DateTime.now().microsecondsSinceEpoch & 0x3fffffff;

  /// El pool sin lo que acabas de conocer, escuchar o rechazar.
  List<TrackDto> get freshPool {
    final k = known;
    return DiscoveryBuilder.onlyNew(
      _pool,
      knownIds: k.ids,
      knownKeys: k.keys,
      isBlocked: _blocked,
    );
  }

  Future<File?> _file(String profileId) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final safe = profileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final folder = Directory('${dir.path}/ytm_profiles/$safe');
      await folder.create(recursive: true);
      return File('${folder.path}/discoveries.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadCache(String profileId) async {
    try {
      final f = await _file(profileId);
      if (f == null || !await f.exists()) return;
      final data = jsonDecode(await f.readAsString());
      if (data is! List) return;
      final out = <TrackDto>[];
      for (final m in data.whereType<Map>()) {
        try {
          out.add(TrackDto.fromJson(Map<String, dynamic>.from(m)));
        } catch (_) {}
      }
      if (_loadedProfile == profileId) {
        _pool = out;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _saveCache(String profileId) async {
    try {
      final f = await _file(profileId);
      await f?.writeAsString(jsonEncode([for (final t in _pool) t.toJson()]));
    } catch (_) {}
  }

  // --------------------------------------------------------------- Estilos

  List<StyleSample> _samples() {
    final out = <StyleSample>[];
    for (final e in _history.entries) {
      if (e.track.isLocal) continue;
      out.add(StyleSample(e.track, e.plays.toDouble()));
    }
    for (final t in _liked) {
      if (!t.isLocal) out.add(StyleSample(t, 2));
    }
    return out;
  }

  Map<String, String> _onboardingStyles() {
    final m = <String, String>{};
    final taste = TasteDao.active.value;
    for (final a in [...?taste?.artists, ...?taste?.related]) {
      for (final g in a.genres) {
        final id = switch (g) {
          'rap_mx' => 'rap',
          'urbano' => 'urbano',
          'corridos' || 'regional' => 'regional',
          _ => null,
        };
        if (id != null) {
          m[TrackDedupe.normalize(a.name)] = id;
          break;
        }
      }
    }
    return m;
  }

  StyleClustering? _clusterCache;
  int _clusterKey = -1;

  /// Los 3–5 estilos reales del usuario.
  StyleClustering get styles {
    final key = Object.hash(
      _history.entries.length,
      _history.entries.isEmpty ? 0 : _history.entries.first.track.id,
      _liked.length,
      TasteDao.active.value?.artists.length ?? 0,
    );
    if (_clusterCache == null || _clusterKey != key) {
      _clusterCache = StyleClusters.build(
        _samples(),
        extraArtistStyles: _onboardingStyles(),
      );
      _clusterKey = key;
    }
    return _clusterCache!;
  }

  // -------------------------------------------------------------- Estaciones

  Future<List<TrackDto>> _radio(TrackDto s) =>
      _ytm.fetchRadio(s.id, limit: 25).timeout(const Duration(seconds: 12));

  Future<void> startStyle(StyleCluster cluster) => _runStation(
    id: cluster.style.id,
    title: cluster.style.short,
    cluster: cluster,
    enforceStyle: true,
    accept: null,
  );

  Future<void> startMood(Mood mood) async {
    // Semillas del usuario con esa energía; si hay pocas, búsqueda de respaldo.
    var seeds = [
      for (final s in _samples())
        if (mood.accepts(s.track) && !_blocked(s.track)) s.track,
    ];
    seeds = TrackDedupe.unique(seeds);
    if (seeds.length < 2) {
      for (final q in mood.queries) {
        try {
          seeds.addAll((await _ytm.searchTracks(q)).take(4));
        } catch (_) {}
        if (seeds.length >= 6) break;
      }
      seeds = TrackDedupe.unique(seeds);
    }
    final cluster = StyleCluster(
      style: mood == Mood.relax ? MusicStyles.chill : MusicStyles.electronica,
      weight: 1,
      artists: const [],
      seeds: seeds,
    );
    await _runStation(
      id: mood.name,
      title: mood.label,
      cluster: cluster,
      enforceStyle: false,
      accept: mood.accepts,
    );
  }

  Future<void> _runStation({
    required String id,
    required String title,
    required StyleCluster cluster,
    required bool enforceStyle,
    required bool Function(TrackDto)? accept,
  }) async {
    if (_buildingStation != null) return;
    _buildingStation = id;
    _message = null;
    notifyListeners();
    try {
      final net = await NetworkDao.status();
      if (!net.connected) {
        // Sin conexión: solo lo del estilo que ya está en el teléfono.
        final local = [
          for (final d in _downloads.downloads)
            if (!_blocked(d.track) &&
                (accept?.call(d.track) ??
                    MusicStyles.ofTrack(d.track, learned: styles.learned)?.id ==
                        cluster.style.id))
              d.track,
        ];
        if (local.length < 3) {
          _message = 'Sin conexión: no hay suficientes descargas de «$title».';
          return;
        }
        await _player.playQueue(local..shuffle());
        return;
      }
      final k = known;
      final tracks = await StyleStation.build(
        cluster: cluster,
        radio: _radio,
        isBlocked: _blocked,
        affinity: TasteSignals.I.affinity,
        knownKeys: k.keys,
        learnedStyles: styles.learned,
        accept: accept,
        enforceStyle: enforceStyle,
        seed: DateTime.now().millisecondsSinceEpoch & 0x3fffffff,
      );
      if (tracks.isEmpty) {
        _message = 'No pude armar «$title» ahora. Intenta de nuevo.';
        return;
      }
      // v1.0.11: los saltos en esta estación se leen según su estilo/ánimo.
      ListeningContext.set(
        ListenContext(
          enforceStyle ? 'style:${cluster.style.id}' : 'mood:$id',
          styleId: enforceStyle ? cluster.style.id : null,
        ),
        [for (final t in tracks) t.id],
      );
      await _player.playEndlessSession(tracks, title: 'Estación · $title');
    } catch (_) {
      _message = 'No pude armar «$title». Revisa tu conexión.';
    } finally {
      _buildingStation = null;
      notifyListeners();
    }
  }
}
