import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/ytm_dao.dart';
import '../dto/track_dto.dart';

enum SearchTab { all, songs, albums, artists, playlists, videos }

class MusicSearchController extends ChangeNotifier {
  static const int maxHistoryItems = 12;

  final YtmDao _ytmDao;

  String _query = '';
  SearchTab _tab = SearchTab.all;
  List<SearchSuggestionDto> _suggestions = const [];
  List<String> _history = [];
  SearchResultsDto? _results;
  bool _searching = false;
  bool _loadingMore = false;
  String? _error;
  Timer? _debounce;
  int _suggestRound = 0;

  MusicSearchController(this._ytmDao) {
    _loadHistory();
  }

  String get query => _query;
  SearchTab get tab => _tab;
  List<SearchSuggestionDto> get suggestions => _suggestions;
  List<String> get history => List.unmodifiable(_history);
  SearchResultsDto? get results => _results;
  bool get searching => _searching;
  bool get loadingMore => _loadingMore;
  String? get error => _error;

  bool get canLoadMoreForCurrentTab {
    final r = _results;
    if (r == null) return false;
    return switch (_tab) {
      SearchTab.all || SearchTab.songs => r.tracksContinuation != null,
      SearchTab.videos => r.videosContinuation != null,
      SearchTab.albums => r.albumsContinuation != null,
      SearchTab.artists => r.artistsContinuation != null,
      SearchTab.playlists => r.playlistsContinuation != null,
    };
  }

  Future<void> loadMoreForCurrentTab() async {
    final r = _results;
    if (r == null || _loadingMore) return;

    _loadingMore = true;
    notifyListeners();
    try {
      switch (_tab) {
        case SearchTab.all:
        case SearchTab.songs:
          final token = r.tracksContinuation;
          if (token == null) return;
          final more = await _ytmDao.searchTracksMore(token);
          final seen = r.tracks.map((t) => t.id).toSet();
          final merged = [
            ...r.tracks,
            for (final t in more.items)
              if (seen.add(t.id)) t,
          ];
          final seenUnf = r.unfilteredTracks.map((t) => t.id).toSet();
          final mergedUnf = [
            ...r.unfilteredTracks,
            for (final t in more.items)
              if (seenUnf.add(t.id)) t,
          ];
          _results = SearchResultsDto(
            query: r.query,
            tracks: merged,
            videos: r.videos,
            albums: r.albums,
            artists: r.artists,
            playlists: r.playlists,
            unfilteredCards: r.unfilteredCards,
            unfilteredTracks: mergedUnf,
            tracksContinuation: more.continuation,
            videosContinuation: r.videosContinuation,
            albumsContinuation: r.albumsContinuation,
            artistsContinuation: r.artistsContinuation,
            playlistsContinuation: r.playlistsContinuation,
          );
        case SearchTab.videos:
          final token = r.videosContinuation;
          if (token == null) return;
          final more = await _ytmDao.searchTracksMore(token);
          final seen = r.videos.map((t) => t.id).toSet();
          _results = r.copyWith(
            videos: [
              ...r.videos,
              for (final t in more.items)
                if (seen.add(t.id)) t,
            ],
            videosContinuation: more.continuation,
            clearVideosCont: more.continuation == null,
          );
        case SearchTab.albums:
          final token = r.albumsContinuation;
          if (token == null) return;
          final more = await _ytmDao.searchCardsMore(token);
          _results = r.copyWith(
            albums: [...r.albums, ...more.items],
            albumsContinuation: more.continuation,
            clearAlbumsCont: more.continuation == null,
          );
        case SearchTab.artists:
          final token = r.artistsContinuation;
          if (token == null) return;
          final more = await _ytmDao.searchCardsMore(token);
          _results = r.copyWith(
            artists: [...r.artists, ...more.items],
            artistsContinuation: more.continuation,
            clearArtistsCont: more.continuation == null,
          );
        case SearchTab.playlists:
          final token = r.playlistsContinuation;
          if (token == null) return;
          final more = await _ytmDao.searchCardsMore(token);
          _results = r.copyWith(
            playlists: [...r.playlists, ...more.items],
            playlistsContinuation: more.continuation,
            clearPlaylistsCont: more.continuation == null,
          );
      }
    } catch (_) {
    } finally {
      _loadingMore = false;
      notifyListeners();
    }
  }

  Future<File?> _historyFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/apolo_search_history.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadHistory() async {
    try {
      final f = await _historyFile();
      if (f == null || !await f.exists()) return;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is List) {
        _history = decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .take(maxHistoryItems)
            .toList();
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _saveHistory() async {
    try {
      final f = await _historyFile();
      if (f == null) return;
      await f.writeAsString(jsonEncode(_history), flush: true);
    } catch (_) {}
  }

  void _recordHistory(String q) {
    final trimmed = q.trim();
    if (trimmed.isEmpty) return;
    _history.removeWhere((item) => item.toLowerCase() == trimmed.toLowerCase());
    _history.insert(0, trimmed);
    if (_history.length > maxHistoryItems) {
      _history = _history.sublist(0, maxHistoryItems);
    }
    unawaited(_saveHistory());
  }

  void removeHistoryItem(String q) {
    _history.remove(q);
    unawaited(_saveHistory());
    notifyListeners();
  }

  void clearHistory() {
    _history.clear();
    unawaited(_saveHistory());
    notifyListeners();
  }

  void setTab(SearchTab tab) {
    if (_tab == tab) return;
    _tab = tab;
    notifyListeners();
  }

  void onQueryChanged(String value) {
    _query = value;
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      _suggestions = const [];
      _results = null;
      _error = null;
      notifyListeners();
      return;
    }
    notifyListeners();
    _debounce = Timer(const Duration(milliseconds: 260), () async {
      final round = ++_suggestRound;
      try {
        final list = await _ytmDao.suggestions(value.trim());
        if (round == _suggestRound) {
          _suggestions = list;
          notifyListeners();
        }
      } catch (_) {}
    });
  }

  Future<void> submitSearch(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    _query = q;
    _recordHistory(q);
    _suggestions = const [];
    _searching = true;
    _error = null;
    notifyListeners();

    try {
      _results = await _ytmDao.searchAll(q);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('SocketException') ||
          msg.contains('Failed host lookup') ||
          msg.contains('ClientException') ||
          msg.contains('TimeoutException')) {
        _error = 'Sin conexión a internet. Revisa tu red para buscar música.';
      } else {
        _error = 'No se pudo completar la búsqueda. Intenta de nuevo.';
      }
    } finally {
      _searching = false;
      notifyListeners();
    }
  }

  void clear() {
    _debounce?.cancel();
    _query = '';
    _suggestions = const [];
    _results = null;
    _error = null;
    _searching = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

