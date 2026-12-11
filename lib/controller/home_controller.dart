import 'dart:math';

import 'package:flutter/foundation.dart';

import '../dao/ytm_dao.dart';
import '../dto/download_dto.dart';
import '../dto/playlist_dto.dart';
import '../dto/track_dto.dart';
import '../app/pulso_services.dart';
import '../dao/taste_dao.dart';
import '../dao/taste_signals_dao.dart';

class HomeController extends ChangeNotifier {
  final YtmDao _ytmDao;

  HomePageDto _page = const HomePageDto();
  List<ShelfDto> _personalizedShelves = const [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _isOfflineMode = false;
  String? _error;
  String? _activeChipParams;

  HomeController(this._ytmDao);

  HomePageDto get page => HomePageDto(
        chips: _page.chips,
        shelves: _filterShelves(_withoutGenericPicks(_page.shelves)),
        continuation: _page.continuation,
      );

  /// Estantes genéricos de YouTube Music sin sesión ("Mixes de canciones",
  /// "Selección rápida"...) que parecen personales pero son tendencias del
  /// país: con gustos reales del perfil se ocultan para no confundirlos.
  static final RegExp _fakePersonal = RegExp(
    r'mix|para ti|for you|quick picks|selecci|recomendad|escuchar de nuevo|listen again|supermix',
    caseSensitive: false,
  );

  List<ShelfDto> _withoutGenericPicks(List<ShelfDto> shelves) {
    if (_personalizedShelves.isEmpty || _activeChipParams != null) return shelves;
    return [
      for (final s in shelves)
        if (!(s.kind == ShelfKind.songs && _fakePersonal.hasMatch(s.title))) s,
    ];
  }
  List<ShelfDto> get personalizedShelves => _filterShelves(_personalizedShelves);

  /// Pulso: quita de Inicio las canciones con "No me gusta", de artistas
  /// bloqueados o que el usuario siempre salta.
  static List<ShelfDto> _filterShelves(List<ShelfDto> shelves) {
    final signals = TasteSignals.I;
    return [
      for (final s in shelves)
        if (s.kind == ShelfKind.songs)
          ShelfDto.songs(
            title: s.title,
            strapline: s.strapline,
            tracks: signals.filter(s.tracks),
            rows: s.rows,
          )
        else
          s,
    ];
  }
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  bool get isOfflineMode => _isOfflineMode;
  String? get error => _error;
  String? get activeChipParams => _activeChipParams;

  /// Loads YouTube Music Home and, when online with no mood filter active,
  /// injects personalized recommendation shelves computed from the active
  /// profile's saved downloads and custom playlists.
  /// Falls back cleanly to Offline Mode when there is no internet connection.
  Future<void> load({
    String? chipParams,
    String? profileName,
    List<DownloadEntryDto> profileDownloads = const [],
    List<LocalPlaylistDto> profilePlaylists = const [],
  }) async {
    _loading = true;
    _error = null;
    _isOfflineMode = false;
    _activeChipParams = chipParams;
    notifyListeners();

    try {
      final homeFuture = _ytmDao.fetchHome(params: chipParams);
      final recFuture = (chipParams == null)
          ? _buildPersonalizedShelves(
              profileName: profileName ?? 'ti',
              downloads: profileDownloads,
              playlists: profilePlaylists,
            )
          : Future.value(const <ShelfDto>[]);

      final results = await Future.wait([homeFuture, recFuture]);
      _page = results[0] as HomePageDto;
      _personalizedShelves = results[1] as List<ShelfDto>;
      _isOfflineMode = false;
    } catch (e) {
      final msg = e.toString();
      final isNetworkError = msg.contains('SocketException') ||
          msg.contains('Failed host lookup') ||
          msg.contains('ClientException') ||
          msg.contains('TimeoutException') ||
          msg.contains('HandshakeException');

      if (isNetworkError) {
        _isOfflineMode = true;
        _personalizedShelves = const [];
        _error = 'Sin conexión a internet.';
      } else {
        _error = 'No se pudo cargar el inicio. Toca Reintentar.';
      }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Refreshes only the personalized recommendation shelves (e.g. after
  /// switching profiles or downloading new tracks) without blocking the feed.
  Future<void> refreshRecommendations({
    required String profileName,
    required List<DownloadEntryDto> profileDownloads,
    required List<LocalPlaylistDto> profilePlaylists,
  }) async {
    if (_isOfflineMode || _activeChipParams != null) return;
    try {
      _personalizedShelves = await _buildPersonalizedShelves(
        profileName: profileName,
        downloads: profileDownloads,
        playlists: profilePlaylists,
      );
      notifyListeners();
    } catch (_) {}
  }

  /// Pulso v1.0.1: gustos reales del perfil, de TODAS las fuentes locales:
  /// artistas elegidos, señales (Me gusta / escuchas), historial, cuentas de
  /// YouTube Music y Spotify sincronizadas, descargas y playlists. Devuelve
  /// artistas ordenados por peso y canciones semilla para radios.
  Future<(List<String>, List<TrackDto>)> _tasteSeeds({
    required List<DownloadEntryDto> downloads,
    required List<LocalPlaylistDto> playlists,
  }) async {
    final signals = TasteSignals.I;
    final blocked = {for (final a in signals.blockedArtists) TasteSignals.norm(a)};
    final weight = <String, double>{};
    final display = <String, String>{};
    void add(String name, double w) {
      final n = TasteSignals.norm(name.trim());
      if (n.length < 2 || blocked.contains(n)) return;
      display.putIfAbsent(n, () => name.trim());
      weight[n] = (weight[n] ?? 0) + w;
    }

    final seedTracks = <TrackDto>[];
    void seed(TrackDto t) {
      if (!t.isLocal && t.id.isNotEmpty && !signals.isBlocked(t)) seedTracks.add(t);
    }

    for (final (name, score) in signals.topArtistAffinity(limit: 15)) {
      add(name, score.clamp(0.5, 8.0).toDouble());
    }
    if (PulsoServices.ready) {
      final s = PulsoServices.I;
      try {
        final taste = await TasteDao.load(s.profiles.activeProfileId);
        for (final a in taste?.artists ?? const []) {
          add(a.name, 5);
        }
      } catch (_) {}
      for (final e in s.history.topTracks(limit: 40, days: 120)) {
        if (e.track.artists.isNotEmpty) add(e.track.artists.first.name, 0.6 * e.plays);
        seed(e.track);
      }
      final ytmTop = s.account.mostPlayed.take(60).toList();
      for (var i = 0; i < ytmTop.length; i++) {
        final t = ytmTop[i];
        if (t.artists.isNotEmpty) add(t.artists.first.name, i < 20 ? 1.5 : 0.8);
        if (i < 15) seed(t);
      }
      for (final t in s.account.liked.take(40)) {
        if (t.artists.isNotEmpty) add(t.artists.first.name, 1.2);
        seed(t);
      }
      final sp = s.spotify.topArtists;
      for (var i = 0; i < sp.length; i++) {
        add(sp[i], i < 10 ? 4 : 2);
      }
    }
    for (final t in [for (final d in downloads) d.track, for (final pl in playlists) ...pl.tracks]) {
      if (t.artists.isNotEmpty) add(t.artists.first.name, 0.5);
      seed(t);
    }
    final ranked = weight.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final seen = <String>{};
    final uniqueSeeds = [for (final t in seedTracks) if (seen.add(t.id)) t];
    return ([for (final e in ranked) display[e.key]!], uniqueSeeds);
  }

  /// True when the profile has real tastes (so generic YouTube shelves must
  /// never be shown as "para ti").
  bool get hasPersonalization => _personalizedShelves.isNotEmpty;

  Future<List<ShelfDto>> _buildPersonalizedShelves({
    required String profileName,
    required List<DownloadEntryDto> downloads,
    required List<LocalPlaylistDto> playlists,
  }) async {
    final (rankedArtists, seedPool) =
        await _tasteSeeds(downloads: downloads, playlists: playlists);
    if (rankedArtists.isEmpty && seedPool.isEmpty) return const [];
    final n = profileName.trim();
    final who = (n.isEmpty || n == 'Mi perfil' || n == 'Principal') ? 'ti' : n;

    final rng = Random();
    final owned = {for (final d in downloads) d.track.id};
    final shelves = <ShelfDto>[];

    // 1. "Tu selección": canciones de TUS artistas + radio de tus canciones.
    final topSeeds = seedPool.take(12).toList()..shuffle(rng);
    final seeds = topSeeds.take(3).toList();
    final artists = rankedArtists.take(8).toList();
    final results = await Future.wait([
      for (final a in artists) _songsOf(a),
      for (final s in seeds)
        _ytmDao.fetchRadio(s.id, limit: 16).catchError((_) => const <TrackDto>[]),
    ]);
    final byArtist = results.take(artists.length).toList();
    final radios = results.skip(artists.length).toList();
    final radioTracks = <TrackDto>[for (final r in radios) ...r.skip(1)]..shuffle(rng);

    final picked = <TrackDto>[];
    final seen = <String>{};
    final seenKey = <String>{};
    bool take(TrackDto t) {
      final key = '${TasteSignals.norm(t.title)}|${t.artists.isEmpty ? '' : TasteSignals.norm(t.artists.first.name)}';
      if (t.isLocal || !seen.add(t.id) || !seenKey.add(key)) return false;
      if (TasteSignals.I.isBlocked(t)) return false;
      picked.add(t);
      return true;
    }

    // Alterna: 2 de tus artistas, 1 de radio, hasta 24.
    var ai = 0, ri = 0, round = 0;
    while (picked.length < 24 && round < 40) {
      round++;
      var added = 0;
      for (var k = 0; k < 2 && byArtist.isNotEmpty; k++) {
        final list = byArtist[ai % byArtist.length];
        ai++;
        final idx = round - 1;
        if (idx < list.length && take(list[idx])) added++;
      }
      while (ri < radioTracks.length) {
        if (take(radioTracks[ri++])) {
          added++;
          break;
        }
      }
      if (added == 0 && ri >= radioTracks.length && round > 8) break;
    }
    final mine = TasteSignals.I.filter(picked);
    if (mine.length >= 3) {
      shelves.add(ShelfDto.songs(
        title: 'Tu selección',
        strapline: 'Seleccionado para $who',
        tracks: mine,
      ));
    }

    // 2. "Recomendado": radio de tus canciones que no tienes descargadas.
    final rec = [
      for (final t in radioTracks)
        if (!owned.contains(t.id) && !seen.contains(t.id)) t,
    ];
    if (rec.length >= 4) {
      shelves.add(ShelfDto.songs(
        title: 'Recomendado para $who',
        strapline: 'SEGÚN LO QUE ESCUCHAS',
        tracks: TasteSignals.I.filter(rec).take(12).toList(),
      ));
    }

    // 3. "Porque escuchas a <artista>": álbumes / playlists del #1.
    if (rankedArtists.isNotEmpty) {
      final topArtist = rankedArtists.first;
      try {
        final albums = await _ytmDao.searchCards(topArtist, filter: SearchFilter.albums);
        final unfiltered = await _ytmDao.searchUnfiltered(topArtist);
        final cards = <CardDto>[];
        final seenCard = <String>{};
        for (final c in [...albums, ...unfiltered.cards]) {
          final k = c.target.id ?? c.title;
          if (seenCard.add(k)) cards.add(c);
        }
        if (cards.isNotEmpty) {
          shelves.add(ShelfDto.cards(
            title: 'Porque escuchas a $topArtist',
            strapline: 'BASADO EN TUS GUSTOS',
            cards: cards.take(12).toList(),
          ));
        }
      } catch (_) {}
    }
    return shelves;
  }

  /// Canciones que son realmente del artista (no covers ni homónimos).
  Future<List<TrackDto>> _songsOf(String artist) async {
    try {
      final n = TasteSignals.norm(artist);
      final list = await _ytmDao.searchTracks(artist);
      return list
          .where((t) => t.artists.any((a) => TasteSignals.norm(a.name) == n))
          .take(6)
          .toList()
        ..shuffle();
    } catch (_) {
      return const [];
    }
  }

  Future<void> loadMore() async {
    final token = _page.continuation;
    if (_loadingMore || token == null || token.isEmpty) return;
    _loadingMore = true;
    notifyListeners();
    try {
      final more = await _ytmDao.fetchHomeMore(token);
      _page = HomePageDto(
        chips: _page.chips,
        shelves: [..._page.shelves, ...more.shelves],
        continuation: more.continuation,
      );
    } catch (_) {
    } finally {
      _loadingMore = false;
      notifyListeners();
    }
  }
}
