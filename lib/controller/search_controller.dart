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
  String? get error => _error;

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

