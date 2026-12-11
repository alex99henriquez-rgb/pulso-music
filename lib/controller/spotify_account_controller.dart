import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../dao/account_merge.dart';
import '../dao/spotify_web_dao.dart';
import '../dao/spotify_login_policy.dart';
import '../dao/webview_session_dao.dart';
import '../dao/spotify_import_dao.dart';
import '../dao/taste_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/playlist_dto.dart';
import '../dto/spotify_import_dto.dart';
import '../dto/track_dto.dart';
import 'download_controller.dart';
import 'playlist_controller.dart';

/// Una playlist de la cuenta de Spotify (solo lo necesario para mostrarla).
class SpotifyAccountPlaylist {
  final String id;
  final String name;
  final int total;
  final String? cover;
  const SpotifyAccountPlaylist(this.id, this.name, this.total, this.cover);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'total': total, 'cover': cover};
  static SpotifyAccountPlaylist? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'] as String? ?? '';
    if (id.isEmpty) return null;
    return SpotifyAccountPlaylist(id, j['name'] as String? ?? 'Playlist', (j['total'] as num?)?.toInt() ?? 0,
        j['cover'] as String?);
  }
}

/// Una cuenta de Spotify conectada (sesión y datos solo en el teléfono).
class SpotifyAccountData {
  final String id;
  String label;
  String? spDc;
  String? token;
  DateTime? exp;
  String? name;
  DateTime? last;
  List<SpotifyTrackDto> liked = const [];
  List<SpotifyTrackDto> recent = const [];
  List<SpotifyTrackDto> top = const [];
  List<String> artists = const [];
  List<SpotifyAccountPlaylist> playlists = const [];
  String? error;
  bool needsLogin = false;
  bool syncing = false;

  SpotifyAccountData(this.id, this.label);

  String get display => (name != null && name!.trim().isNotEmpty) ? name!.trim() : label;
  bool get hasSession => spDc != null || token != null;
}

/// "Conectar Spotify" (100 % local): guarda la cookie `sp_dc` y el token de
/// la sesión web SOLO en el almacenamiento privado del teléfono; con ese
/// token lee tu perfil, recientes, Me gusta, tops y playlists de la Web API
/// de Spotify, alimenta el motor de gustos / DJ Pulso y permite importar y
/// descargar tus Me gusta o Recientes (buscándolos en el catálogo).
class SpotifyAccountController extends ChangeNotifier {
  final YtmDao _ytm;
  final PlaylistController _playlists;
  final DownloadController _downloads;
  final http.Client _http = http.Client();
  static const MethodChannel _cookies = MethodChannel('pulso/cookies');

  /// Cookies del WebView para open.spotify.com.
  static Future<String?> readWebViewCookies() async {
    // v1.0.3: leer también accounts.spotify.com y unir, por si `sp_dc`
    // quedó solo ahí al volver de «Continuar con Google».
    final found = <String?>[];
    for (final url in SpotifyLoginPolicy.cookieUrls) {
      try {
        found.add(await _cookies.invokeMethod<String>('get', {'url': url}));
      } catch (_) {}
    }
    return SpotifyLoginPolicy.mergeCookies(found);
  }

  SpotifyAccountController(this._ytm, this._playlists, this._downloads);

  static const String webUrl = 'https://open.spotify.com';
  static const String _api = 'https://api.spotify.com/v1';
  static const String _ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  String? _token;
  DateTime? _tokenExpiry;
  String? _spDc;
  String? _name;
  DateTime? _lastSync;
  String? _error;
  bool _syncing = false;
  bool _needsLogin = false;

  List<SpotifyTrackDto> _liked = const [];
  List<SpotifyTrackDto> _recent = const [];
  List<SpotifyTrackDto> _topTracks = const [];
  List<String> _topArtists = const [];
  List<SpotifyAccountPlaylist> _playlistsList = const [];
  final Set<String> _boostedArtists = {};

  // Importación en curso (Me gusta / Recientes).
  String? _importing;
  int _importDone = 0, _importTotal = 0, _importFound = 0;

  // ----------------------------------------------------- Multicuenta
  final List<SpotifyAccountData> _accounts = [];
  String? _selectedId; // null = "Todas"
  String? _slotId; // cuenta cargada en los campos de trabajo
  String? _targetId; // «Renovar sesión» de esta cuenta
  bool _adding = false; // «Agregar otra cuenta»

  List<SpotifyAccountData> get accounts => List.unmodifiable(_accounts);
  String? get selectedId => _selectedId;
  SpotifyAccountData? get selected => _selectedId == null ? null : _byId(_selectedId!);
  List<SpotifyAccountData> get _scope => selected != null ? [selected!] : _accounts;
  SpotifyAccountData? _byId(String id) => _accounts.where((a) => a.id == id).firstOrNull;

  void select(String? id) {
    _selectedId = (id != null && _byId(id) != null) ? id : null;
    notifyListeners();
  }

  /// Antes de abrir el inicio de sesión para AGREGAR otra cuenta: borra las
  /// cookies de Spotify del WebView (las sesiones guardadas siguen en la app).
  Future<void> beginAddAccount() async {
    _adding = true;
    _targetId = null;
    try {
      await WebViewSessionDao.clearAll();
    } catch (_) {}
  }

  /// Antes de «Renovar sesión» de [id].
  void beginRenew(String id) {
    _adding = false;
    _targetId = id;
  }

  static const List<String> spotifyUrls = [
    'https://open.spotify.com',
    'https://accounts.spotify.com',
    'https://www.spotify.com',
  ];

  bool get connected => _accounts.isNotEmpty;
  bool get syncing => _accounts.any((a) => a.syncing);
  bool get needsLogin => _scope.any((a) => a.needsLogin);
  String? get accountName {
    if (_accounts.isEmpty) return null;
    if (selected != null) return selected!.display;
    if (_accounts.length == 1) return _accounts.first.display;
    return '${_accounts.length} cuentas';
  }

  DateTime? get lastSync {
    DateTime? best;
    for (final a in _scope) {
      if (a.last != null && (best == null || a.last!.isAfter(best))) best = a.last;
    }
    return best;
  }

  String? get error => _error ?? _scope.map((a) => a.error).whereType<String>().firstOrNull;

  /// Fusiona listas de varias cuentas sin duplicados (id o título + artista).
  static List<SpotifyTrackDto> mergeSpotify(List<List<SpotifyTrackDto>> lists) {
    final out = <SpotifyTrackDto>[];
    final count = <int>[];
    final byId = <String, int>{};
    final byKey = <String, int>{};
    for (final l in lists) {
      final here = <int>{};
      for (final t in l) {
        final k = '${AccountMerge.normTitle(t.title)}|${t.artists.isEmpty ? '' : AccountMerge.normArtist(t.artists.first)}';
        var i = byId[t.id] ?? byKey[k];
        if (i == null) {
          i = out.length;
          out.add(t);
          count.add(0);
        }
        byId[t.id] = i;
        byKey[k] = i;
        if (here.add(i)) count[i]++;
      }
    }
    final order = List<int>.generate(out.length, (i) => i)
      ..sort((a, b) => count[b] != count[a] ? count[b].compareTo(count[a]) : a.compareTo(b));
    return [for (final i in order) out[i]];
  }

  List<SpotifyTrackDto> get liked => mergeSpotify([for (final a in _scope) a.liked]);
  List<SpotifyTrackDto> get recent => mergeSpotify([for (final a in _scope) a.recent]);
  List<SpotifyTrackDto> get topTracks => mergeSpotify([for (final a in _scope) a.top]);

  /// Artistas top: posición sumada entre cuentas (aparece en dos = sube).
  List<String> get topArtists {
    final score = <String, double>{};
    final display = <String, String>{};
    for (final a in _scope) {
      for (var i = 0; i < a.artists.length; i++) {
        final n = AccountMerge.normArtist(a.artists[i]);
        display.putIfAbsent(n, () => a.artists[i]);
        score[n] = (score[n] ?? 0) + (a.artists.length - i) / a.artists.length + 1;
      }
    }
    final keys = score.keys.toList()..sort((x, y) => score[y]!.compareTo(score[x]!));
    return [for (final k in keys) display[k]!];
  }

  List<SpotifyAccountPlaylist> get playlists {
    final seen = <String>{};
    return [
      for (final a in _scope)
        for (final p in a.playlists)
          if (seen.add(p.id)) p,
    ];
  }

  int get analyzed => {
        for (final t in [...liked, ...recent, ...topTracks]) t.id,
      }.length;
  String? get importing => _importing;
  int get importDone => _importDone;
  int get importTotal => _importTotal;
  int get importFound => _importFound;
  bool get tokenValid => _token != null && (_tokenExpiry == null || DateTime.now().isBefore(_tokenExpiry!));

  // ------------------------------------------------------------- Archivos

  static Future<File> _sessionFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/pulso_spotify_session.json');
  static Future<File> _syncFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/pulso_spotify_sync.json');
  static Future<File> _accountsFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/pulso_spotify_accounts.json');

  Future<void> init() async {
    try {
      final f = await _accountsFile();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        for (final raw in (j['accounts'] as List? ?? const []).whereType<Map>()) {
          final d = _fromJson(raw);
          if (d != null) _accounts.add(d);
        }
        _selectedId = j['selected'] as String?;
        if (_selectedId != null && _byId(_selectedId!) == null) _selectedId = null;
        _boostedArtists.addAll((j['boosted'] as List? ?? const []).whereType<String>());
      } else {
        await _migrateLegacy();
      }
    } catch (_) {}
    notifyListeners();
    final stale = _accounts
        .where((a) => a.last == null || DateTime.now().difference(a.last!) > const Duration(hours: 20))
        .map((a) => a.id)
        .toList();
    if (stale.isNotEmpty) unawaited(_syncIds(stale));
  }

  /// v1.0.0 guardaba UNA cuenta en dos archivos: pasa a ser la primera.
  Future<void> _migrateLegacy() async {
    final f = await _sessionFile();
    if (!await f.exists()) return;
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final d = SpotifyAccountData('sp1', 'Personal')
        ..spDc = ((j['sp_dc'] as String?)?.trim().isEmpty ?? true) ? null : j['sp_dc'] as String
        ..token = j['token'] as String?
        ..exp = DateTime.tryParse(j['exp'] as String? ?? '')
        ..name = j['name'] as String?;
      final s = await _syncFile();
      if (await s.exists()) {
        final k = jsonDecode(await s.readAsString()) as Map<String, dynamic>;
        d.last = DateTime.tryParse(k['last'] as String? ?? '');
        d.liked = _tracksFrom(k['liked']);
        d.recent = _tracksFrom(k['recent']);
        d.top = _tracksFrom(k['top']);
        d.artists = (k['artists'] as List? ?? const []).whereType<String>().toList();
        d.playlists = [
          for (final p in (k['playlists'] as List? ?? const []))
            if (SpotifyAccountPlaylist.fromJson(p) case final pl?) pl,
        ];
        for (final b in (k['boosted'] as List? ?? const []).whereType<String>()) {
          _boostedArtists.add('sp1:$b');
        }
      }
      if (!d.hasSession) return;
      _accounts.add(d);
      await _save();
      for (final x in [f, s]) {
        try {
          if (await x.exists()) await x.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  static SpotifyAccountData? _fromJson(Map raw) {
    final id = raw['id'] as String? ?? '';
    if (id.isEmpty) return null;
    final d = SpotifyAccountData(id, raw['label'] as String? ?? 'Cuenta')
      ..spDc = raw['sp_dc'] as String?
      ..token = raw['token'] as String?
      ..exp = DateTime.tryParse(raw['exp'] as String? ?? '')
      ..name = raw['name'] as String?
      ..last = DateTime.tryParse(raw['last'] as String? ?? '')
      ..liked = _tracksFrom(raw['liked'])
      ..recent = _tracksFrom(raw['recent'])
      ..top = _tracksFrom(raw['top'])
      ..artists = (raw['artists'] as List? ?? const []).whereType<String>().toList()
      ..playlists = [
        for (final p in (raw['playlists'] as List? ?? const []))
          if (SpotifyAccountPlaylist.fromJson(p) case final pl?) pl,
      ];
    return d.hasSession ? d : null;
  }

  static Map<String, dynamic> _toJson(SpotifyAccountData d) => {
        'id': d.id,
        'label': d.label,
        'sp_dc': d.spDc,
        'token': d.token,
        'exp': d.exp?.toIso8601String(),
        'name': d.name,
        'last': d.last?.toIso8601String(),
        'liked': _tracksTo(d.liked),
        'recent': _tracksTo(d.recent),
        'top': _tracksTo(d.top),
        'artists': d.artists,
        'playlists': d.playlists.map((p) => p.toJson()).toList(),
      };

  Future<void> _save() async {
    try {
      final f = await _accountsFile();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({
        'v': 2,
        'selected': _selectedId,
        'accounts': _accounts.map(_toJson).toList(),
        'boosted': _boostedArtists.toList(),
      }), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  /// Carga una cuenta en los campos de trabajo (sync / token).
  void _load(SpotifyAccountData d) {
    _slotId = d.id;
    _spDc = d.spDc;
    _token = d.token;
    _tokenExpiry = d.exp;
    _name = d.name;
    _lastSync = d.last;
    _liked = d.liked;
    _recent = d.recent;
    _topTracks = d.top;
    _topArtists = d.artists;
    _playlistsList = d.playlists;
    _needsLogin = d.needsLogin;
  }

  /// Guarda los campos de trabajo en su cuenta.
  void _store(SpotifyAccountData d) {
    d.spDc = _spDc;
    d.token = _token;
    d.exp = _tokenExpiry;
    d.name = _name;
    d.last = _lastSync;
    d.liked = _liked;
    d.recent = _recent;
    d.top = _topTracks;
    d.artists = _topArtists;
    d.playlists = _playlistsList;
    d.needsLogin = _needsLogin;
  }

  void rename(String id, String label) {
    final d = _byId(id);
    if (d == null || label.trim().isEmpty) return;
    d.label = label.trim();
    notifyListeners();
    unawaited(_save());
  }

  static List<SpotifyTrackDto> _tracksFrom(Object? raw) => [
        for (final m in (raw as List? ?? const []).whereType<Map>())
          SpotifyTrackDto(
            id: m['id'] as String? ?? '',
            title: m['title'] as String? ?? '',
            artists: (m['artists'] as List? ?? const []).whereType<String>().toList(),
            durationMs: (m['ms'] as num?)?.toInt() ?? 0,
          ),
      ];

  static List<Map<String, dynamic>> _tracksTo(List<SpotifyTrackDto> l) => [
        for (final t in l) {'id': t.id, 'title': t.title, 'artists': t.artists, 'ms': t.durationMs},
      ];

  Future<void> _saveSession() async {
    final d = _slotId == null ? null : _byId(_slotId!);
    if (d != null) _store(d);
    await _save();
  }

  Future<void> _saveSync() => _saveSession();

  // ------------------------------------------------------------- Sesión

  /// Extrae `sp_dc` de un encabezado Cookie (WebView o pegado).
  static String? spDcFrom(String cookie) =>
      RegExp(r'(?:^|;\s*)sp_dc=([^;\s]+)').firstMatch(cookie)?.group(1);

  /// Guarda lo que llegó del WebView: token Bearer capturado y/o cookie.
  Future<bool> connect({String? token, String? cookie, Duration validFor = const Duration(minutes: 50)}) async {
    final dc = cookie == null ? null : spDcFrom(cookie);
    // ¿A qué cuenta va esta sesión? Misma sp_dc → esa cuenta; «Renovar
    // sesión» → la indicada; «Agregar» o primera vez → una nueva.
    SpotifyAccountData? target = dc == null ? null : _accounts.where((a) => a.spDc == dc).firstOrNull;
    target ??= _targetId != null ? _byId(_targetId!) : null;
    if (target == null && !_adding && _accounts.isNotEmpty && dc == null) {
      target = selected ?? _accounts.first;
    }
    var created = false;
    if (target == null) {
      var n = _accounts.length + 1;
      while (_byId('sp$n') != null) {
        n++;
      }
      target = SpotifyAccountData('sp$n', _accounts.isEmpty ? 'Personal' : 'Cuenta $n');
      created = true;
    }
    _adding = false;
    _targetId = null;
    _load(target);
    if (dc != null) _spDc = dc;
    if (token != null && token.trim().length > 40) {
      _token = token.trim().replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '');
      _tokenExpiry = DateTime.now().add(validFor);
    }
    if (_spDc == null && _token == null) {
      _error = 'No encontramos la sesión de Spotify. Inicia sesión de nuevo.';
      notifyListeners();
      return false;
    }
    _needsLogin = false;
    _error = null;
    if (created) _accounts.add(target);
    _store(target);
    target.error = null;
    notifyListeners();
    await _save();
    unawaited(sync(accountId: target.id));
    return true;
  }

  /// Opción avanzada: pega un token (`BQ…` / `Bearer …`) o la cookie `sp_dc`.
  Future<bool> connectWithPasted(String raw) {
    final text = raw.trim();
    if (text.contains('sp_dc=')) return connect(cookie: text);
    if (RegExp(r'^(Bearer\s+)?[A-Za-z0-9_\-]{60,}$').hasMatch(text)) {
      final isToken = text.startsWith('Bearer') || text.startsWith('BQ');
      return isToken ? connect(token: text) : connect(cookie: 'sp_dc=$text');
    }
    return connect(cookie: 'sp_dc=$text');
  }

  final SpotifyWebDao _web = SpotifyWebDao();

  /// Último código HTTP de la API clásica (diagnóstico).
  int? _lastApiStatus;

  /// Intenta renovar el token con la cookie `sp_dc`.
  /// v1.0.2: primero `/api/token` con TOTP (lo que usa hoy el reproductor
  /// web); si no, el antiguo `get_access_token`.
  /// Si Spotify ya no lo permite, pide volver a abrir el inicio de sesión
  /// (la sesión del WebView se conserva, así que es un toque).
  Future<bool> _ensureToken() async {
    if (tokenValid) return true;
    final dc = _spDc;
    if (dc != null) {
      final fresh = await _web.tokenFromCookie(dc);
      if (fresh != null) {
        _token = fresh.token;
        _tokenExpiry = fresh.expiry;
        _needsLogin = false;
        await _saveSession();
        return true;
      }
      if (_web.lastDetail == 'anonymous') {
        _needsLogin = true;
        _error = 'Spotify cerró esta sesión: toca «Renovar sesión» e inicia sesión de nuevo.';
        notifyListeners();
        return _token != null; // probar con el token guardado por si aún sirve
      }
      try {
        final r = await _http.get(
          Uri.parse('$webUrl/get_access_token?reason=transport&productType=web_player'),
          headers: {'Cookie': 'sp_dc=$dc', 'User-Agent': _ua, 'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 12));
        if (r.statusCode == 200) {
          final j = jsonDecode(r.body);
          final tok = j is Map ? j['accessToken'] as String? : null;
          if (tok != null && tok.isNotEmpty && j['isAnonymous'] != true) {
            _token = tok;
            final ms = (j['accessTokenExpirationTimestampMs'] as num?)?.toInt();
            _tokenExpiry = ms == null
                ? DateTime.now().add(const Duration(minutes: 50))
                : DateTime.fromMillisecondsSinceEpoch(ms).subtract(const Duration(minutes: 2));
            await _saveSession();
            return true;
          }
        }
      } catch (_) {}
    }
    _needsLogin = true;
    _error = 'La sesión de Spotify necesita renovarse: toca «Renovar sesión» (no tendrás que escribir tu contraseña).';
    notifyListeners();
    return false;
  }

  Future<Map<String, dynamic>?> _get(String path) async {
    final r = await _http.get(Uri.parse('$_api/$path'), headers: {
      'Authorization': 'Bearer $_token',
      'Accept': 'application/json',
      'User-Agent': _ua,
    }).timeout(const Duration(seconds: 15));
    _lastApiStatus = r.statusCode;
    if (r.statusCode == 401) {
      _token = null;
      throw const _Expired();
    }
    _lastApiStatus = r.statusCode;
    if (r.statusCode == 403 || r.statusCode == 404 || r.statusCode == 429) return null;
    if (r.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    return j is Map<String, dynamic> ? j : null;
  }

  static String? _cover(Object? images) {
    if (images is! List || images.isEmpty) return null;
    final first = images.first;
    return first is Map ? first['url'] as String? : null;
  }

  static int _total(Object? m) => m is Map ? ((m['total'] as num?)?.toInt() ?? 0) : 0;

  static SpotifyTrackDto? _track(Object? t) {
    if (t is! Map) return null;
    final id = t['id'] as String? ?? '';
    final name = (t['name'] as String? ?? '').trim();
    if (id.isEmpty || name.isEmpty || t['type'] == 'episode') return null;
    return SpotifyTrackDto(
      id: id,
      title: name,
      artists: [
        for (final a in (t['artists'] as List? ?? const []))
          if (a is Map && (a['name'] as String? ?? '').isNotEmpty) a['name'] as String,
      ],
      durationMs: (t['duration_ms'] as num?)?.toInt() ?? 0,
      explicit: t['explicit'] == true,
    );
  }

  static List<SpotifyTrackDto> _items(Map<String, dynamic>? j, {String? key}) {
    final out = <SpotifyTrackDto>[];
    final seen = <String>{};
    for (final it in (j?['items'] as List? ?? const [])) {
      final t = _track(key == null ? it : (it is Map ? it[key] : null));
      if (t != null && seen.add(t.id)) out.add(t);
    }
    return out;
  }

  /// Sincroniza una cuenta, la seleccionada o (sin selección) todas.
  Future<void> sync({String? accountId}) => _syncIds(accountId != null
      ? [accountId]
      : (_selectedId != null ? [_selectedId!] : _accounts.map((a) => a.id).toList()));

  /// «Sincronizar todas».
  Future<void> syncAll() => _syncIds(_accounts.map((a) => a.id).toList());

  Future<void> _syncIds(List<String> ids) async {
    if (_syncing) return;
    _syncing = true;
    var changed = false;
    try {
      for (final id in ids) {
        final d = _byId(id);
        if (d == null) continue;
        d.syncing = true;
        d.error = null;
        _error = null;
        _load(d);
        notifyListeners();
        final before = d.last;
        try {
          await _syncSlot();
        } finally {
          _store(d);
          d.error = _error;
          _error = null;
          d.syncing = false;
          if (d.last != before) changed = true;
          notifyListeners();
        }
      }
      if (changed) {
        await _save();
        TasteDao.revision.value++;
      }
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  /// Lee perfil, Me gusta, recientes y playlists con la API GraphQL del
  /// reproductor web. Null si no se pudo (token vencido → intenta renovarlo).
  Future<(List<SpotifyTrackDto>, List<SpotifyTrackDto>, List<String>, List<SpotifyAccountPlaylist>)?>
      _syncViaPathfinder({bool retry = true}) async {
    final tok = _token;
    if (tok == null) return null;
    final prof = await _web.pathfinder(tok, 'profile', const {});
    // v1.0.4: todos los Me gusta, de 50 en 50 (antes solo la primera página).
    Map<String, dynamic>? likedJ = await _web.pathfinder(tok, 'liked', const {'offset': 0, 'limit': 50});
    final likedAll = <SpotifyTrackDto>[];
    if (likedJ != null && !SpotifyWebDao.unauthorized(likedJ)) {
      final first = likedJ;
      final pages = await SpotifyLikedPager.fetchAll((offset, limit) async {
        if (offset == 0) return SpotifyWebDao.parseLiked(first);
        final j = await _web.pathfinder(tok, 'liked', {'offset': offset, 'limit': limit});
        if (j == null || SpotifyWebDao.unauthorized(j)) return null;
        // parseLiked quita repetidos dentro de la página; el tamaño real
        // de la página se respeta para saber si es la última.
        final p = SpotifyWebDao.parseLiked(j);
        return SpotifyLikedPager.keepPageSize(p, SpotifyLikedPager.pathfinderCount(j));
      });
      likedAll.addAll(pages);
    }
    final recJ = await _web.pathfinder(
        tok, 'recents', const {'uris': ['spotify:list:recents:page'], 'offset': 0, 'limit': 50});
    final libJ = await _web.pathfinder(tok, 'library', const {
      'filters': <String>[],
      'order': null,
      'textFilter': '',
      'features': ['LIKED_SONGS'],
      'limit': 50,
      'offset': 0,
    });
    if (prof == null && likedJ == null && recJ == null && libJ == null) return null;
    if (SpotifyWebDao.unauthorized(prof) || SpotifyWebDao.unauthorized(likedJ)) {
      if (retry && _spDc != null) {
        final fresh = await _web.tokenFromCookie(_spDc!);
        if (fresh != null) {
          _token = fresh.token;
          _tokenExpiry = fresh.expiry;
          await _saveSession();
          return _syncViaPathfinder(retry: false);
        }
      }
      _needsLogin = true;
      _error = 'Spotify cerró esta sesión: toca «Renovar sesión» e inicia sesión de nuevo.';
      return null;
    }
    final name = SpotifyWebDao.parseProfileName(prof);
    if (name != null) _name = name;
    final liked = likedAll.isNotEmpty ? likedAll : SpotifyWebDao.parseLiked(likedJ);
    final (recent, artists) = SpotifyWebDao.parseRecents(recJ);
    final playlists = [
      for (final p in SpotifyWebDao.parseLibraryPlaylists(libJ)) SpotifyAccountPlaylist(p.$1, p.$2, p.$3, p.$4),
    ];
    // Artistas de lo que más escuchas: los de Me gusta + recientes.
    final all = <String>[...artists];
    for (final t in [...liked, ...recent]) {
      for (final a in t.artists) {
        if (!all.contains(a)) all.add(a);
      }
    }
    return (liked, recent, all, playlists);
  }

  Future<void> _syncSlot() async {
    try {
      if (!await _ensureToken()) return;
      Future<void> run() async {
        _lastApiStatus = null;
        final me = await _get('me');
        _name = (me?['display_name'] as String?) ?? (me?['id'] as String?) ?? _name;
        final recent0 = _items(await _get('me/player/recently-played?limit=50'), key: 'track');
        // v1.0.4: paginar /v1/me/tracks de 50 en 50.
        Map<String, dynamic>? likedFirst;
        var likedFirstRead = false;
        final liked0 = await SpotifyLikedPager.fetchAll((offset, limit) async {
          final j = offset == 0 && likedFirstRead ? likedFirst : await _get('me/tracks?limit=$limit&offset=$offset');
          if (offset == 0) {
            likedFirst = j;
            likedFirstRead = true;
          }
          if (j == null) return offset == 0 ? const <SpotifyTrackDto>[] : null;
          final items = _items(j, key: 'track');
          final raw = (j['items'] as List?)?.length ?? items.length;
          // Conservar el tamaño real de la página aunque haya repetidos.
          return SpotifyLikedPager.keepPageSize(items, raw);
        });
        final top0 = _items(await _get('me/top/tracks?limit=50&time_range=medium_term'));
        final artistsJson = await _get('me/top/artists?limit=50&time_range=medium_term');
        final artists0 = [
          for (final a in (artistsJson?['items'] as List? ?? const []))
            if (a is Map && (a['name'] as String? ?? '').isNotEmpty) a['name'] as String,
        ];
        final pls = await _get('me/playlists?limit=50');
        final playlists0 = <SpotifyAccountPlaylist>[
          for (final p in (pls?['items'] as List? ?? const []))
            if (p is Map && p['id'] is String)
              SpotifyAccountPlaylist(
                p['id'] as String,
                (p['name'] as String? ?? 'Playlist').trim(),
                _total(p['tracks'] ?? p['items']),
                _cover(p['images']),
              ),
        ];
        var recentL = recent0, likedL = liked0, artistsL = artists0, playlistsL = playlists0;
        if (me == null && recent0.isEmpty && liked0.isEmpty && top0.isEmpty && _token != null) {
          // v1.0.2: api.spotify.com rechaza (429/403) los tokens del
          // reproductor web → usar la API GraphQL que usa open.spotify.com.
          final web = await _syncViaPathfinder();
          if (web == null) {
            if (_error == null) {
              _error = _lastApiStatus == 429
                  ? 'Spotify limitó las consultas (HTTP 429) y su API web no respondió. Intenta en unos minutos.'
                  : 'Spotify no devolvió datos${_lastApiStatus != null ? ' (HTTP $_lastApiStatus)' : ''}. Si cerraste sesión, conéctate de nuevo.';
            }
            return;
          }
          likedL = web.$1;
          recentL = web.$2;
          artistsL = web.$3.isEmpty ? artists0 : web.$3;
          playlistsL = web.$4.isEmpty ? playlists0 : web.$4;
          if (likedL.isEmpty && recentL.isEmpty && artistsL.isEmpty && playlistsL.isEmpty) {
            _error = 'Spotify respondió, pero esta cuenta no tiene Me gusta, recientes ni playlists.';
            return;
          }
        }
        final recent = recentL, liked = likedL, top = top0, artists = artistsL, playlists = playlistsL;
        _recent = recent;
        _liked = liked;
        _topTracks = top;
        _topArtists = artists;
        _playlistsList = playlists;
        _lastSync = DateTime.now();
        _injectTaste();
        await _saveSession();
        await _saveSync();
      }

      try {
        await run();
      } on _Expired {
        if (await _ensureToken()) await run();
      }
    } on TimeoutException {
      _error = 'Spotify tardó demasiado en responder. Intenta de nuevo.';
    } catch (_) {
      _error ??= 'No se pudo sincronizar con Spotify. Revisa tu conexión.';
    }
  }

  /// Lleva tus artistas a los gustos locales (DJ Pulso, Inicio, Mixes).
  /// Cada artista suma una sola vez, para no inflar al re-sincronizar.
  void _injectTaste() {
    final signals = TasteSignals.I;
    for (var i = 0; i < _topArtists.length; i++) {
      final a = _topArtists[i];
      if (_boostedArtists.add('$_slotId:top:${TasteSignals.norm(a)}')) {
        signals.boostArtist(a, i < 10 ? 3 : (i < 25 ? 2 : 1));
      }
    }
    final count = <String, int>{};
    for (final t in [..._recent, ..._liked, ..._topTracks]) {
      if (t.artists.isEmpty) continue;
      count[t.artists.first] = (count[t.artists.first] ?? 0) + 1;
    }
    for (final e in count.entries) {
      final key = '$_slotId:trk:${TasteSignals.norm(e.key)}:${e.value ~/ 3}';
      if (_boostedArtists.add(key)) signals.boostArtist(e.key, (0.4 * e.value).clamp(0.4, 2.5).toDouble());
    }
  }

  // v1.0.4: resultado del último «Importar y descargar».
  String? _lastImportJobId;
  int _lastImportSaved = 0;
  int _lastImportAlready = 0;
  String? _lastImportKind;
  String? get lastImportJobId => _lastImportJobId;
  String? get lastImportKind => _lastImportKind;
  int get lastImportSaved => _lastImportSaved;
  int get lastImportAlready => _lastImportAlready;

  // ------------------------------------------------- Importar y descargar

  /// Busca [tracks] en el catálogo (matcher del importador), los guarda como
  /// playlist en Biblioteca y los descarga para escuchar sin conexión.
  Future<LocalPlaylistDto?> importAndDownload(String kind) async {
    if (_importing != null) return null;
    final source = kind == 'liked' ? liked : recent;
    if (source.isEmpty) return null;
    final title = kind == 'liked' ? 'Me gusta de Spotify' : 'Recientes de Spotify';
    _importing = kind;
    _importDone = 0;
    _importFound = 0;
    _importTotal = source.length;
    notifyListeners();
    final dao = SpotifyImportDao(_ytm);
    final found = List<TrackDto?>.filled(source.length, null);
    try {
      var next = 0;
      Future<void> worker() async {
        while (true) {
          final i = next++;
          if (i >= source.length) return;
          final sp = source[i];
          TrackDto? t;
          try {
            t = await dao.cachedMatch(sp.id);
            if (t == null) {
              final m = await dao.match(sp);
              t = m.status == ImportMatchStatus.notFound ? null : m.chosen;
              if (t != null) await dao.remember(sp.id, t);
            }
          } catch (_) {}
          found[i] = t;
          _importDone++;
          if (t != null) _importFound++;
          notifyListeners();
        }
      }

      await Future.wait([worker(), worker()]);
      await dao.flushCache();
      final tracks = [
        for (final t in found)
          if (t != null && !TasteSignals.I.isBlocked(t)) t,
      ];
      if (tracks.isEmpty) return null;
      final pl = await _playlists.saveDownloadedCollection(
        sourceId: '${LocalPlaylistDto.spotifySourcePrefix}me-$kind',
        name: title,
        thumbs: tracks.first.thumbs,
        tracks: tracks,
      );
      // v1.0.4: encolar de verdad y dejar constancia para mostrar el progreso.
      final jobId = 'playlist:${pl.id}';
      final already = tracks.where((t) => _downloads.isDownloaded(t.id)).length;
      _lastImportJobId = jobId;
      _lastImportKind = kind;
      _lastImportSaved = tracks.length;
      _lastImportAlready = already;
      await _downloads.downloadCollection(id: jobId, title: title, tracks: tracks);
      return pl;
    } finally {
      dao.dispose();
      _importing = null;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------ Desconectar

  /// Desconecta UNA cuenta ([accountId]) o, sin id, la seleccionada / todas.
  Future<void> disconnect({String? accountId}) async {
    final ids = accountId != null
        ? [accountId]
        : (_selectedId != null ? [_selectedId!] : _accounts.map((a) => a.id).toList());
    for (final id in ids) {
      _accounts.removeWhere((a) => a.id == id);
      _boostedArtists.removeWhere((k) => k.startsWith('$id:'));
      if (_slotId == id) _slotId = null;
    }
    if (_selectedId != null && _byId(_selectedId!) == null) _selectedId = null;
    _token = null;
    _tokenExpiry = null;
    _spDc = null;
    _error = null;
    _needsLogin = false;
    if (_accounts.isEmpty) {
      try {
        await WebViewSessionDao.clearAll();
      } catch (_) {}
    }
    await _save();
    notifyListeners();
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }
}

class _Expired implements Exception {
  const _Expired();
}
