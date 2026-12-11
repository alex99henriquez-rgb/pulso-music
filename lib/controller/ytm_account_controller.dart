import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/account_merge.dart';
import '../dao/webview_session_dao.dart';
import '../dao/innertube_dao.dart';
import '../dao/taste_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/track_dto.dart';
import 'play_history_controller.dart';

/// Una cuenta de YouTube Music conectada (todo guardado SOLO en el teléfono).
class YtmAccount {
  final String id;
  String label;
  String? name;
  String cookie;
  int index;
  DateTime? lastSync;
  List<TrackDto> history;
  List<TrackDto> liked;
  String? error;
  bool syncing = false;

  YtmAccount({
    required this.id,
    required this.label,
    required this.cookie,
    this.name,
    this.index = 0,
    this.lastSync,
    this.history = const [],
    this.liked = const [],
  });

  /// Nombre visible: el real de la cuenta o la etiqueta (Personal, Trabajo…).
  String get display => (name != null && name!.trim().isNotEmpty) ? name!.trim() : label;

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'name': name,
        'cookie': cookie,
        'index': index,
        'last': lastSync?.toIso8601String(),
        'history': history.map((t) => t.toJson()).toList(),
        'liked': liked.map((t) => t.toJson()).toList(),
      };

  static YtmAccount? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final cookie = (raw['cookie'] as String? ?? '').trim();
    final id = raw['id'] as String? ?? '';
    if (id.isEmpty || !YtmAccountController.hasAuthCookies(cookie)) return null;
    return YtmAccount(
      id: id,
      label: raw['label'] as String? ?? 'Cuenta',
      name: raw['name'] as String?,
      cookie: cookie,
      index: (raw['index'] as num?)?.toInt() ?? 0,
      lastSync: DateTime.tryParse(raw['last'] as String? ?? ''),
      history: YtmAccountController._tracks(raw['history']),
      liked: YtmAccountController._tracks(raw['liked']),
    );
  }
}

/// "Conectar YouTube Music" con VARIAS cuentas (Personal, Trabajo…): cada
/// una guarda sus cookies en el almacenamiento privado de la app, se
/// sincroniza o desconecta por separado y la vista "Todas" fusiona su
/// historial y Me gusta sin duplicados (por id y por título + artista),
/// sumando frecuencias para el motor de gustos, Tu Pulso y DJ Pulso.
///
/// Las cookies SOLO se usan para `browse` de la cuenta (historial, Me gusta,
/// nombre). Nunca para `/player` ni para descargar audio.
class YtmAccountController extends ChangeNotifier {
  final InnerTubeDao _innerTube;
  final YtmDao _ytm;
  final PlayHistoryController _history;

  static const MethodChannel _cookies = MethodChannel('pulso/cookies');
  static const String ytmUrl = 'https://music.youtube.com';
  static const List<String> googleUrls = [
    'https://music.youtube.com',
    'https://www.youtube.com',
    'https://accounts.google.com',
    'https://www.google.com',
    'https://accounts.youtube.com',
  ];

  /// Historial: hasta 40 páginas / 2000 canciones por cuenta.
  static const int historyMaxPages = 40;
  static const int historyMaxItems = 2000;

  YtmAccountController(this._innerTube, this._ytm, this._history);

  final List<YtmAccount> _accounts = [];
  String? _selectedId; // null = "Todas"
  String? _error;
  bool _syncLock = false;
  final Set<String> _importedHistoryIds = {};
  final Set<String> _importedLikedIds = {};

  List<YtmAccount> get accounts => List.unmodifiable(_accounts);
  bool get connected => _accounts.isNotEmpty;
  bool get syncing => _accounts.any((a) => a.syncing);
  String? get selectedId => _selectedId;
  YtmAccount? get selected => _selectedId == null ? null : _byId(_selectedId!);

  /// Cuentas que forman la vista actual (una o todas).
  List<YtmAccount> get _scope {
    final s = selected;
    return s != null ? [s] : _accounts;
  }

  String? get accountName {
    if (_accounts.isEmpty) return null;
    final s = selected;
    if (s != null) return s.display;
    if (_accounts.length == 1) return _accounts.first.display;
    return '${_accounts.length} cuentas';
  }

  DateTime? get lastSync {
    DateTime? best;
    for (final a in _scope) {
      final l = a.lastSync;
      if (l != null && (best == null || l.isAfter(best))) best = l;
    }
    return best;
  }

  String? get error => selected?.error ?? _error ?? _scope.map((a) => a.error).whereType<String>().firstOrNull;

  // Las vistas fusionadas se calculan una vez por cambio (no en cada build).
  final Map<String, Object> _memo = {};
  T _m<T extends Object>(String k, T Function() f) => _memo.putIfAbsent(k, f) as T;

  @override
  void notifyListeners() {
    _memo.clear();
    super.notifyListeners();
  }

  /// Me gusta de la vista actual, fusionados sin duplicados.
  List<TrackDto> get liked =>
      _m('liked', () => AccountMerge.mergeTracks({for (final a in _scope) a.id: a.liked}));

  /// Historial completo (lo más reciente primero, sin duplicados).
  List<TrackDto> get historyTracks => _m(
      'history',
      () => AccountMerge.mergeTracks({for (final a in _scope) a.id: a.history})
        ..sort((x, y) => _recency(x).compareTo(_recency(y))));

  final Map<String, int> _recencyCache = {};
  int _recency(TrackDto t) => _recencyCache[t.id] ?? 1 << 30;

  /// Más escuchadas: frecuencia SUMADA entre cuentas (historial + Me gusta),
  /// y luego la posición en el historial.
  List<TrackDto> get mostPlayed => _m('most', () {
        final out = <TrackDto>[];
        for (final m in AccountMerge.merge({
          for (final a in _scope) a.id: a.history,
          // Lo que además tiene Me gusta sube (cuenta una vez más).
          for (final a in _scope) '${a.id}:liked': _likedInHistory(a),
        })) {
          out.add(m.track);
        }
        return out;
      });

  static List<TrackDto> _likedInHistory(YtmAccount a) {
    final ids = {for (final t in a.history) t.id};
    return [for (final t in a.liked) if (ids.contains(t.id)) t];
  }

  /// Canciones únicas analizadas (historial + Me gusta de la vista actual).
  int get historyAnalyzed => _m(
      'analyzed',
      () => AccountMerge.merge({
            for (final a in _scope) a.id: a.history,
            for (final a in _scope) '${a.id}:l': a.liked,
          }).length);

  /// Artistas más presentes (sumando todas las cuentas de la vista).
  List<(String, int)> get topArtists => _m('artists', _topArtists);

  List<(String, int)> _topArtists() {
    final count = <String, int>{};
    final display = <String, String>{};
    for (final m in AccountMerge.merge({
      for (final a in _scope) a.id: a.history,
      for (final a in _scope) '${a.id}:l': a.liked,
    })) {
      final t = m.track;
      if (t.artists.isEmpty) continue;
      final n = AccountMerge.normArtist(t.artists.first.name);
      if (n.isEmpty) continue;
      display.putIfAbsent(n, () => t.artists.first.name);
      count[n] = (count[n] ?? 0) + m.count;
    }
    final list = count.entries.map((e) => (display[e.key]!, e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return list.take(10).toList();
  }

  YtmAccount? _byId(String id) {
    for (final a in _accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  void select(String? id) {
    _selectedId = (id != null && _byId(id) != null) ? id : null;
    notifyListeners();
  }

  // ----------------------------------------------------------- Archivos

  static Future<Directory> _dir() => getApplicationSupportDirectory();
  static Future<File> _accountsFile() async => File('${(await _dir()).path}/pulso_ytm_accounts.json');
  static Future<File> _legacySession() async => File('${(await _dir()).path}/pulso_ytm_session.json');
  static Future<File> _legacySync() async => File('${(await _dir()).path}/pulso_ytm_sync.json');

  Future<void> init() async {
    try {
      final f = await _accountsFile();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        for (final raw in (j['accounts'] as List? ?? const [])) {
          final a = YtmAccount.fromJson(raw);
          if (a != null) _accounts.add(a);
        }
        _selectedId = j['selected'] as String?;
        if (_selectedId != null && _byId(_selectedId!) == null) _selectedId = null;
        _importedHistoryIds.addAll((j['imported_history'] as List? ?? const []).whereType<String>());
        _importedLikedIds.addAll((j['imported_liked'] as List? ?? const []).whereType<String>());
      } else {
        await _migrateLegacy();
      }
    } catch (_) {}
    _rebuildRecency();
    _applyPrimarySession();
    notifyListeners();
    // Cada cuenta se sincroniza sola una vez al día al abrir la app.
    final stale = _accounts
        .where((a) => a.lastSync == null || DateTime.now().difference(a.lastSync!) > const Duration(hours: 20))
        .map((a) => a.id)
        .toList();
    if (stale.isNotEmpty) unawaited(_syncIds(stale));
  }

  /// v1.0.0 guardaba UNA cuenta en dos archivos: se convierte en la primera.
  Future<void> _migrateLegacy() async {
    final s = await _legacySession();
    if (!await s.exists()) return;
    try {
      final j = jsonDecode(await s.readAsString()) as Map<String, dynamic>;
      final cookie = (j['cookie'] as String? ?? '').trim();
      if (!hasAuthCookies(cookie)) return;
      final acc = YtmAccount(
        id: 'ytm1',
        label: 'Personal',
        name: j['name'] as String?,
        cookie: cookie,
        index: (j['index'] as num?)?.toInt() ?? 0,
      );
      final sync = await _legacySync();
      if (await sync.exists()) {
        final d = jsonDecode(await sync.readAsString()) as Map<String, dynamic>;
        acc.lastSync = DateTime.tryParse(d['last'] as String? ?? '');
        acc.history = _tracks(d['history']);
        acc.liked = _tracks(d['liked']);
        for (final id in (d['imported_history'] as List? ?? const []).whereType<String>()) {
          _importedHistoryIds.add('${acc.id}:$id');
        }
        for (final id in (d['imported_liked'] as List? ?? const []).whereType<String>()) {
          _importedLikedIds.add('${acc.id}:$id');
        }
      }
      _accounts.add(acc);
      await _save();
      for (final f in [s, sync]) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final f = await _accountsFile();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({
        'v': 2,
        'selected': _selectedId,
        'accounts': _accounts.map((a) => a.toJson()).toList(),
        'imported_history': _importedHistoryIds.toList(),
        'imported_liked': _importedLikedIds.toList(),
      }), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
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

  static String? _sapisid(String cookie) =>
      RegExp(r'(?:^|;\s*)(?:SAPISID|__Secure-3PAPISID)=([^;]+)').firstMatch(cookie)?.group(1);

  void _rebuildRecency() {
    _recencyCache.clear();
    for (final a in _accounts) {
      for (var i = 0; i < a.history.length; i++) {
        final id = a.history[i].id;
        final cur = _recencyCache[id];
        if (cur == null || i < cur) _recencyCache[id] = i;
      }
    }
  }

  /// La primera cuenta queda como sesión activa de InnerTube.
  void _applyPrimarySession() {
    if (_accounts.isEmpty) {
      _innerTube.signOut();
    } else {
      final a = _accounts.first;
      _innerTube.setSession(cookie: a.cookie, sessionIndex: a.index);
    }
  }

  // ------------------------------------------------------------ Sesión

  /// Cookies actuales del WebView para music.youtube.com (null si no hay).
  static Future<String?> readWebViewCookies() async {
    try {
      return await _cookies.invokeMethod<String>('get', {'url': ytmUrl});
    } catch (_) {
      return null;
    }
  }

  /// Antes de "Agregar otra cuenta": borra las cookies de Google del WebView
  /// (las sesiones ya guardadas siguen en el JSON privado de la app) para
  /// que el inicio de sesión pida la otra cuenta.
  static Future<void> prepareAddAccount() async {
    try {
      // v1.0.2: borrar TODAS las cookies del WebView (removeAllCookies).
      await WebViewSessionDao.clearAll();
    } catch (_) {}
  }

  /// Conecta (o renueva) una cuenta con un encabezado Cookie.
  Future<bool> connectWithCookie(String raw, {String? label}) async {
    final cookie = raw.trim().replaceFirst(RegExp(r'^cookie:\s*', caseSensitive: false), '');
    if (!hasAuthCookies(cookie)) {
      _error = 'No encontramos la sesión (falta la cookie SAPISID). Inicia sesión de nuevo.';
      notifyListeners();
      return false;
    }
    _error = null;
    final sap = _sapisid(cookie);
    YtmAccount? acc;
    for (final a in _accounts) {
      if (sap != null && _sapisid(a.cookie) == sap) acc = a;
    }
    if (acc != null) {
      acc.cookie = cookie;
      acc.error = null;
    } else {
      var n = _accounts.length + 1;
      while (_byId('ytm$n') != null) {
        n++;
      }
      acc = YtmAccount(
        id: 'ytm$n',
        label: (label != null && label.trim().isNotEmpty)
            ? label.trim()
            : (_accounts.isEmpty ? 'Personal' : 'Cuenta $n'),
        cookie: cookie,
      );
      _accounts.add(acc);
    }
    notifyListeners();
    // Nombre real de la cuenta (con su propia sesión).
    _innerTube.setSession(cookie: acc.cookie, sessionIndex: acc.index);
    try {
      acc.name = await _ytm.fetchAccountName() ?? acc.name;
    } catch (_) {}
    _applyPrimarySession();
    // Si ese nombre ya existía en otra cuenta, es la misma: se fusionan.
    // v1.0.4: el mismo nombre NO basta para fusionar. Dos cuentas distintas
    // del mismo dueño (o de la familia) pueden llamarse igual, y antes la
    // nueva desaparecía dentro de la anterior. Solo se fusiona si además es
    // la misma sesión de Google (mismo SAPISID).
    final dup = _accounts
        .where((a) =>
            a != acc &&
            a.name != null &&
            a.name == acc!.name &&
            sap != null &&
            _sapisid(a.cookie) == sap)
        .firstOrNull;
    if (dup != null) {
      dup.cookie = acc.cookie;
      _accounts.remove(acc);
      acc = dup;
    }
    await _save();
    unawaited(sync(accountId: acc.id));
    return true;
  }

  void rename(String id, String label) {
    final a = _byId(id);
    if (a == null || label.trim().isEmpty) return;
    a.label = label.trim();
    notifyListeners();
    unawaited(_save());
  }

  /// Desconecta UNA cuenta ([accountId]) o, sin id, la seleccionada / todas.
  Future<void> disconnect({String? accountId}) async {
    final ids = accountId != null
        ? [accountId]
        : (_selectedId != null ? [_selectedId!] : _accounts.map((a) => a.id).toList());
    for (final id in ids) {
      _accounts.removeWhere((a) => a.id == id);
      _importedHistoryIds.removeWhere((k) => k.startsWith('$id:'));
      _importedLikedIds.removeWhere((k) => k.startsWith('$id:'));
    }
    if (_selectedId != null && _byId(_selectedId!) == null) _selectedId = null;
    _rebuildRecency();
    _applyPrimarySession();
    if (_accounts.isEmpty) {
      await prepareAddAccount();
      _error = null;
    }
    await _save();
    notifyListeners();
  }

  // ------------------------------------------------------------ Sincronizar

  /// Sincroniza una cuenta, la seleccionada o (sin selección) todas.
  Future<void> sync({String? accountId}) {
    final ids = accountId != null
        ? [accountId]
        : (_selectedId != null ? [_selectedId!] : _accounts.map((a) => a.id).toList());
    return _syncIds(ids);
  }

  /// «Sincronizar todas».
  Future<void> syncAll() => _syncIds(_accounts.map((a) => a.id).toList());

  Future<void> _syncIds(List<String> ids) async {
    if (_syncLock) return;
    _syncLock = true;
    var changed = false;
    try {
      for (final id in ids) {
        final a = _byId(id);
        if (a == null) continue;
        a.syncing = true;
        a.error = null;
        notifyListeners();
        try {
          // Sesión de ESTA cuenta solo durante su lectura.
          _innerTube.setSession(cookie: a.cookie, sessionIndex: a.index);
          final history = await _ytm.fetchAccountTracks('FEmusic_history',
              maxPages: historyMaxPages, maxItems: historyMaxItems);
          final liked = await _ytm.fetchAccountTracks('FEmusic_liked_videos',
              maxPages: historyMaxPages, maxItems: historyMaxItems);
          if (history.isEmpty && liked.isEmpty) {
            a.error = 'YouTube Music no devolvió datos. Si cerraste sesión en Google, vuelve a conectar esta cuenta.';
          } else {
            a.history = history;
            a.liked = liked;
            a.lastSync = DateTime.now();
            changed = true;
          }
          a.name ??= await _ytm.fetchAccountName();
        } on InnerTubeHttpException catch (e) {
          a.error = e.status == 401 || e.status == 403
              ? 'La sesión de ${a.display} venció. Vuelve a iniciar sesión con esa cuenta.'
              : 'No se pudo sincronizar (${e.status}). Intenta más tarde.';
        } catch (_) {
          a.error = 'No se pudo sincronizar ${a.display}. Revisa tu conexión.';
        } finally {
          a.syncing = false;
          _applyPrimarySession();
          notifyListeners();
        }
      }
      if (changed) {
        _rebuildRecency();
        _inject();
        await _save();
        // Inicio, Mixes del día y Radar se rehacen con los gustos nuevos.
        TasteDao.revision.value++;
      }
    } finally {
      _syncLock = false;
      notifyListeners();
    }
  }

  /// Lleva lo nuevo de CADA cuenta a los gustos locales. La clave es
  /// `cuenta:canción`, así que una canción escuchada en dos cuentas suma dos
  /// veces (frecuencias sumadas), pero re-sincronizar no infla nada.
  void _inject() {
    final signals = TasteSignals.I;
    for (final a in _accounts) {
      for (final t in a.history) {
        if (_importedHistoryIds.add('${a.id}:${t.id}')) {
          signals.recordListen(t, fraction: 1, seconds: 180);
        }
      }
      for (final t in a.liked) {
        if (_importedLikedIds.add('${a.id}:${t.id}') && !signals.isDisliked(t.id)) {
          signals.setLiked(t, true);
        }
      }
    }
    final all = AccountMerge.merge({for (final a in _accounts) a.id: a.history});
    _history.importExternal([for (final m in all.take(150)) m.track]);
  }
}
