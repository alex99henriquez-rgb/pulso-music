import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/innertube_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/track_dto.dart';
import 'play_history_controller.dart';

/// "Conectar YouTube Music": guarda la sesión (cookies) SOLO en el
/// almacenamiento privado de la app, firma las llamadas InnerTube de la
/// cuenta con SAPISIDHASH y sincroniza el historial y los "Me gusta" para
/// alimentar Inicio, Mixes, DJ Pulso y Tu Pulso.
class YtmAccountController extends ChangeNotifier {
  final InnerTubeDao _innerTube;
  final YtmDao _ytm;
  final PlayHistoryController _history;

  static const MethodChannel _cookies = MethodChannel('pulso/cookies');
  static const String ytmUrl = 'https://music.youtube.com';

  YtmAccountController(this._innerTube, this._ytm, this._history);

  bool _connected = false;
  bool _syncing = false;
  String? _accountName;
  DateTime? _lastSync;
  String? _error;
  List<TrackDto> _liked = const [];
  List<TrackDto> _historyTracks = const [];
  int _historyAnalyzed = 0;
  final Set<String> _importedHistoryIds = {};
  final Set<String> _importedLikedIds = {};

  bool get connected => _connected;
  bool get syncing => _syncing;
  String? get accountName => _accountName;
  DateTime? get lastSync => _lastSync;
  String? get error => _error;
  List<TrackDto> get liked => _liked;
  List<TrackDto> get historyTracks => _historyTracks;
  int get historyAnalyzed => _historyAnalyzed;

  /// Canciones del historial de la cuenta ordenadas por cuántas veces
  /// aparecen (las "más escuchadas").
  List<TrackDto> get mostPlayed => _rankByFrequency(_historyTracks);

  /// Artistas más presentes en el historial de la cuenta.
  List<(String, int)> get topArtists {
    final count = <String, int>{};
    for (final t in _historyTracks) {
      for (final a in t.artists.take(1)) {
        if (a.name.trim().isEmpty) continue;
        count[a.name] = (count[a.name] ?? 0) + 1;
      }
    }
    final list = count.entries.map((e) => (e.key, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return list.take(10).toList();
  }

  // ----------------------------------------------------------- Archivos

  static Future<File> _sessionFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/pulso_ytm_session.json');
  }

  static Future<File> _syncFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/pulso_ytm_sync.json');
  }

  Future<void> init() async {
    try {
      final f = await _sessionFile();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final cookie = (j['cookie'] as String? ?? '').trim();
        if (hasAuthCookies(cookie)) {
          _innerTube.setSession(cookie: cookie, sessionIndex: (j['index'] as num?)?.toInt() ?? 0);
          _connected = true;
          _accountName = j['name'] as String?;
        }
      }
      final s = await _syncFile();
      if (await s.exists()) {
        final j = jsonDecode(await s.readAsString()) as Map<String, dynamic>;
        _lastSync = DateTime.tryParse(j['last'] as String? ?? '');
        _historyAnalyzed = (j['analyzed'] as num?)?.toInt() ?? 0;
        _liked = _tracks(j['liked']);
        _historyTracks = _tracks(j['history']);
        _importedHistoryIds.addAll((j['imported_history'] as List? ?? const []).whereType<String>());
        _importedLikedIds.addAll((j['imported_liked'] as List? ?? const []).whereType<String>());
      }
    } catch (_) {}
    notifyListeners();
    // Sincroniza sola una vez al día al abrir la app.
    if (_connected && (_lastSync == null || DateTime.now().difference(_lastSync!) > const Duration(hours: 20))) {
      unawaited(sync());
    }
  }

  static List<TrackDto> _tracks(Object? raw) {
    final out = <TrackDto>[];
    for (final m in (raw as List? ?? const []).whereType<Map>()) {
      try {
        out.add(TrackDto.fromJson(Map<String, dynamic>.from(m)));
      } catch (_) {}
    }
    return out;
  }

  static bool hasAuthCookies(String cookie) =>
      RegExp(r'(^|;\s*)(SAPISID|__Secure-3PAPISID|__Secure-1PAPISID)=').hasMatch(cookie);

  // ------------------------------------------------------------ Sesión

  /// Cookies actuales del WebView para music.youtube.com (null si no hay).
  static Future<String?> readWebViewCookies() async {
    try {
      return await _cookies.invokeMethod<String>('get', {'url': ytmUrl});
    } catch (_) {
      return null;
    }
  }

  /// Conecta con un encabezado Cookie (del WebView o pegado a mano).
  Future<bool> connectWithCookie(String raw) async {
    final cookie = raw.trim().replaceFirst(RegExp(r'^cookie:\s*', caseSensitive: false), '');
    if (!hasAuthCookies(cookie)) {
      _error = 'No encontramos la sesión (falta la cookie SAPISID). Inicia sesión de nuevo.';
      notifyListeners();
      return false;
    }
    _innerTube.setSession(cookie: cookie);
    _connected = true;
    _error = null;
    notifyListeners();
    _accountName = await _ytm.fetchAccountName();
    await _saveSession(cookie);
    unawaited(sync());
    return true;
  }

  Future<void> _saveSession(String cookie) async {
    try {
      final f = await _sessionFile();
      await f.writeAsString(jsonEncode({'cookie': cookie, 'index': 0, 'name': _accountName}), flush: true);
    } catch (_) {}
  }

  /// Borra cookies locales, la sesión del WebView y lo sincronizado.
  Future<void> disconnect() async {
    _innerTube.signOut();
    _connected = false;
    _accountName = null;
    _liked = const [];
    _historyTracks = const [];
    _historyAnalyzed = 0;
    _lastSync = null;
    _importedHistoryIds.clear();
    _importedLikedIds.clear();
    try {
      await _cookies.invokeMethod<bool>('clear', {
        'urls': [
          'https://music.youtube.com',
          'https://www.youtube.com',
          'https://accounts.google.com',
          'https://www.google.com',
          'https://accounts.youtube.com',
        ],
      });
    } catch (_) {}
    for (final f in [await _sessionFile(), await _syncFile()]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ Sincronizar

  Future<void> sync() async {
    if (!_connected || _syncing) return;
    _syncing = true;
    _error = null;
    notifyListeners();
    try {
      final history = await _ytm.fetchAccountTracks('FEmusic_history', maxPages: 6);
      final liked = await _ytm.fetchAccountTracks('FEmusic_liked_videos', maxPages: 12);
      if (history.isEmpty && liked.isEmpty) {
        _error = 'YouTube Music no devolvió datos. Si cerraste sesión en Google, conéctate de nuevo.';
      }
      _historyTracks = history;
      _historyAnalyzed = history.length;
      _liked = liked;
      _lastSync = DateTime.now();
      _accountName ??= await _ytm.fetchAccountName();
      _inject();
      await _saveSync();
    } on InnerTubeHttpException catch (e) {
      _error = e.status == 401 || e.status == 403
          ? 'La sesión de YouTube Music venció. Desconecta y vuelve a iniciar sesión.'
          : 'No se pudo sincronizar (${e.status}). Intenta más tarde.';
    } catch (_) {
      _error = 'No se pudo sincronizar. Revisa tu conexión.';
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  /// Lleva lo nuevo del historial y los "Me gusta" a los gustos locales
  /// (cada canción una sola vez, para no inflar la afinidad al re-sincronizar).
  void _inject() {
    final signals = TasteSignals.I;
    final freshHistory = _historyTracks.where((t) => !_importedHistoryIds.contains(t.id)).toList();
    for (final t in freshHistory) {
      signals.recordListen(t, fraction: 1, seconds: 180);
    }
    _importedHistoryIds.addAll(freshHistory.map((t) => t.id));
    _history.importExternal(_rankByFrequency(_historyTracks).take(80).toList());

    for (final t in _liked.where((t) => !_importedLikedIds.contains(t.id))) {
      if (!signals.isDisliked(t.id)) signals.setLiked(t, true);
      _importedLikedIds.add(t.id);
    }
  }

  static List<TrackDto> _rankByFrequency(List<TrackDto> tracks) {
    final count = <String, int>{};
    final first = <String, TrackDto>{};
    for (final t in tracks) {
      count[t.id] = (count[t.id] ?? 0) + 1;
      first.putIfAbsent(t.id, () => t);
    }
    final ids = first.keys.toList()
      ..sort((a, b) => (count[b] ?? 0).compareTo(count[a] ?? 0));
    return [for (final id in ids) first[id]!];
  }

  Future<void> _saveSync() async {
    try {
      final f = await _syncFile();
      await f.writeAsString(jsonEncode({
        'last': _lastSync?.toIso8601String(),
        'analyzed': _historyAnalyzed,
        'liked': _liked.map((t) => t.toJson()).toList(),
        'history': _historyTracks.take(300).map((t) => t.toJson()).toList(),
        'imported_history': _importedHistoryIds.toList(),
        'imported_liked': _importedLikedIds.toList(),
      }));
    } catch (_) {}
  }
}
