import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../dao/spotify_import_dao.dart';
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
    try {
      return await _cookies.invokeMethod<String>('get', {'url': webUrl});
    } catch (_) {
      return null;
    }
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

  bool get connected => _spDc != null || _token != null;
  bool get syncing => _syncing;
  bool get needsLogin => _needsLogin;
  String? get accountName => _name;
  DateTime? get lastSync => _lastSync;
  String? get error => _error;
  List<SpotifyTrackDto> get liked => _liked;
  List<SpotifyTrackDto> get recent => _recent;
  List<SpotifyTrackDto> get topTracks => _topTracks;
  List<String> get topArtists => _topArtists;
  List<SpotifyAccountPlaylist> get playlists => _playlistsList;
  int get analyzed => {..._liked.map((t) => t.id), ..._recent.map((t) => t.id), ..._topTracks.map((t) => t.id)}.length;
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

  Future<void> init() async {
    try {
      final f = await _sessionFile();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _spDc = (j['sp_dc'] as String?)?.trim().isEmpty ?? true ? null : j['sp_dc'] as String;
        _token = j['token'] as String?;
        _tokenExpiry = DateTime.tryParse(j['exp'] as String? ?? '');
        _name = j['name'] as String?;
      }
      final s = await _syncFile();
      if (await s.exists()) {
        final j = jsonDecode(await s.readAsString()) as Map<String, dynamic>;
        _lastSync = DateTime.tryParse(j['last'] as String? ?? '');
        _liked = _tracksFrom(j['liked']);
        _recent = _tracksFrom(j['recent']);
        _topTracks = _tracksFrom(j['top']);
        _topArtists = (j['artists'] as List? ?? const []).whereType<String>().toList();
        _playlistsList = [
          for (final p in (j['playlists'] as List? ?? const []))
            if (SpotifyAccountPlaylist.fromJson(p) case final pl?) pl,
        ];
        _boostedArtists.addAll((j['boosted'] as List? ?? const []).whereType<String>());
      }
    } catch (_) {}
    notifyListeners();
    if (connected && (_lastSync == null || DateTime.now().difference(_lastSync!) > const Duration(hours: 20))) {
      unawaited(sync());
    }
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
    try {
      await (await _sessionFile()).writeAsString(jsonEncode({
        'sp_dc': _spDc,
        'token': _token,
        'exp': _tokenExpiry?.toIso8601String(),
        'name': _name,
      }), flush: true);
    } catch (_) {}
  }

  Future<void> _saveSync() async {
    try {
      await (await _syncFile()).writeAsString(jsonEncode({
        'last': _lastSync?.toIso8601String(),
        'liked': _tracksTo(_liked),
        'recent': _tracksTo(_recent),
        'top': _tracksTo(_topTracks),
        'artists': _topArtists,
        'playlists': _playlistsList.map((p) => p.toJson()).toList(),
        'boosted': _boostedArtists.toList(),
      }));
    } catch (_) {}
  }

  // ------------------------------------------------------------- Sesión

  /// Extrae `sp_dc` de un encabezado Cookie (WebView o pegado).
  static String? spDcFrom(String cookie) =>
      RegExp(r'(?:^|;\s*)sp_dc=([^;\s]+)').firstMatch(cookie)?.group(1);

  /// Guarda lo que llegó del WebView: token Bearer capturado y/o cookie.
  Future<bool> connect({String? token, String? cookie, Duration validFor = const Duration(minutes: 50)}) async {
    final dc = cookie == null ? null : spDcFrom(cookie);
    if (dc != null) _spDc = dc;
    if (token != null && token.trim().length > 40) {
      _token = token.trim().replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '');
      _tokenExpiry = DateTime.now().add(validFor);
    }
    if (!connected) {
      _error = 'No encontramos la sesión de Spotify. Inicia sesión de nuevo.';
      notifyListeners();
      return false;
    }
    _needsLogin = false;
    _error = null;
    notifyListeners();
    await _saveSession();
    unawaited(sync());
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

  /// Intenta renovar el token con la cookie `sp_dc` (endpoint web).
  /// Si Spotify ya no lo permite, pide volver a abrir el inicio de sesión
  /// (la sesión del WebView se conserva, así que es un toque).
  Future<bool> _ensureToken() async {
    if (tokenValid) return true;
    final dc = _spDc;
    if (dc != null) {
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
    if (r.statusCode == 401) {
      _token = null;
      throw const _Expired();
    }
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

  Future<void> sync() async {
    if (!connected || _syncing) return;
    _syncing = true;
    _error = null;
    notifyListeners();
    try {
      if (!await _ensureToken()) return;
      Future<void> run() async {
        final me = await _get('me');
        _name = (me?['display_name'] as String?) ?? (me?['id'] as String?) ?? _name;
        final recent = _items(await _get('me/player/recently-played?limit=50'), key: 'track');
        final liked = _items(await _get('me/tracks?limit=50'), key: 'track');
        final top = _items(await _get('me/top/tracks?limit=50&time_range=medium_term'));
        final artistsJson = await _get('me/top/artists?limit=50&time_range=medium_term');
        final artists = [
          for (final a in (artistsJson?['items'] as List? ?? const []))
            if (a is Map && (a['name'] as String? ?? '').isNotEmpty) a['name'] as String,
        ];
        final pls = await _get('me/playlists?limit=50');
        final playlists = <SpotifyAccountPlaylist>[
          for (final p in (pls?['items'] as List? ?? const []))
            if (p is Map && p['id'] is String)
              SpotifyAccountPlaylist(
                p['id'] as String,
                (p['name'] as String? ?? 'Playlist').trim(),
                _total(p['tracks'] ?? p['items']),
                _cover(p['images']),
              ),
        ];
        if (me == null && recent.isEmpty && liked.isEmpty && top.isEmpty) {
          _error = 'Spotify no devolvió datos. Si cerraste sesión, conéctate de nuevo.';
          return;
        }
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
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  /// Lleva tus artistas a los gustos locales (DJ Pulso, Inicio, Mixes).
  /// Cada artista suma una sola vez, para no inflar al re-sincronizar.
  void _injectTaste() {
    final signals = TasteSignals.I;
    for (var i = 0; i < _topArtists.length; i++) {
      final a = _topArtists[i];
      if (_boostedArtists.add('top:${TasteSignals.norm(a)}')) {
        signals.boostArtist(a, i < 10 ? 3 : (i < 25 ? 2 : 1));
      }
    }
    final count = <String, int>{};
    for (final t in [..._recent, ..._liked, ..._topTracks]) {
      if (t.artists.isEmpty) continue;
      count[t.artists.first] = (count[t.artists.first] ?? 0) + 1;
    }
    for (final e in count.entries) {
      final key = 'trk:${TasteSignals.norm(e.key)}:${e.value ~/ 3}';
      if (_boostedArtists.add(key)) signals.boostArtist(e.key, (0.4 * e.value).clamp(0.4, 2.5).toDouble());
    }
  }

  // ------------------------------------------------- Importar y descargar

  /// Busca [tracks] en el catálogo (matcher del importador), los guarda como
  /// playlist en Biblioteca y los descarga para escuchar sin conexión.
  Future<LocalPlaylistDto?> importAndDownload(String kind) async {
    if (_importing != null) return null;
    final source = kind == 'liked' ? _liked : _recent;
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
      unawaited(_downloads.downloadCollection(id: 'playlist:${pl.id}', title: title, tracks: tracks));
      return pl;
    } finally {
      dao.dispose();
      _importing = null;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------ Desconectar

  Future<void> disconnect() async {
    _token = null;
    _tokenExpiry = null;
    _spDc = null;
    _name = null;
    _lastSync = null;
    _error = null;
    _needsLogin = false;
    _liked = _recent = _topTracks = const [];
    _topArtists = const [];
    _playlistsList = const [];
    _boostedArtists.clear();
    try {
      await _cookies.invokeMethod<bool>('clear', {
        'urls': ['https://open.spotify.com', 'https://accounts.spotify.com', 'https://www.spotify.com'],
      });
    } catch (_) {}
    for (final f in [await _sessionFile(), await _syncFile()]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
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
