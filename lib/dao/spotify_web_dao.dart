import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../dto/spotify_import_dto.dart';

/// Pulso v1.0.2 · Sesión web de Spotify.
///
/// Spotify cerró `open.spotify.com/get_access_token` (responde 403 «URL
/// Blocked») y `/api/token` exige ahora un TOTP. Además `api.spotify.com/v1`
/// responde 429 a los tokens del reproductor web. El reproductor web usa
/// `open.spotify.com/api/token` con TOTP y la API GraphQL
/// `api-partner.spotify.com/pathfinder`.
class SpotifyWebDao {
  SpotifyWebDao({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;

  static const String ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  /// Secretos TOTP del reproductor web (versión → secreto ofuscado), extraídos
  /// del bundle público de open.spotify.com (dic 2026). Se prueban en orden.
  static const List<(int, String)> totpSecrets = [
    (61, ',7/*F("rLJ2oxaKL^f+E1xvP@N'),
    (60, 'OmE{ZA.J^":0FG\\Uz?[@WW'),
    (59, '{iOFn;4}<1PFYKPV?5{%u14]M>/V0hDH'),
  ];

  /// Desofusca el secreto: cada carácter XOR (índice % 33 + 9), se concatenan
  /// los números en decimal y eso, en UTF-8, es la clave HMAC.
  static Uint8List decodeSecret(String s) {
    final nums = <int>[];
    for (var i = 0; i < s.length; i++) {
      nums.add(s.codeUnitAt(i) ^ ((i % 33) + 9));
    }
    final joined = nums.join();
    final hex = utf8.encode(joined).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// TOTP SHA-1, 6 dígitos, periodo 30 s.
  static String totp(Uint8List key, DateTime at) {
    final counter = at.millisecondsSinceEpoch ~/ 1000 ~/ 30;
    final msg = ByteData(8)..setUint64(0, counter);
    final h = Hmac(sha1, key).convert(msg.buffer.asUint8List()).bytes;
    final o = h[h.length - 1] & 0x0f;
    final code = ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
    return (code % 1000000).toString().padLeft(6, '0');
  }

  /// Último código HTTP visto (diagnóstico).
  int? lastStatus;
  String? lastDetail;

  /// Token de acceso del usuario a partir de la cookie `sp_dc`.
  /// Devuelve null si la cookie ya no vale (anónimo) o Spotify no responde.
  Future<SpotifyWebToken?> tokenFromCookie(String spDc) async {
    final now = DateTime.now();
    for (final (ver, secret) in totpSecrets) {
      final code = totp(decodeSecret(secret), now);
      final uri = Uri.https('open.spotify.com', '/api/token', {
        'reason': 'transport',
        'productType': 'web-player',
        'totp': code,
        'totpServer': code,
        'totpVer': '$ver',
      });
      try {
        final r = await _http.get(uri, headers: {
          'Cookie': 'sp_dc=$spDc',
          'User-Agent': ua,
          'Accept': 'application/json',
          'Referer': 'https://open.spotify.com/',
        }).timeout(const Duration(seconds: 12));
        lastStatus = r.statusCode;
        if (r.statusCode != 200) continue;
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is! Map) continue;
        final tok = j['accessToken'] as String?;
        if (tok == null || tok.isEmpty) continue;
        if (j['isAnonymous'] == true) {
          lastDetail = 'anonymous';
          return null; // la cookie no tiene sesión iniciada
        }
        final ms = (j['accessTokenExpirationTimestampMs'] as num?)?.toInt();
        return SpotifyWebToken(
          tok,
          ms == null
              ? DateTime.now().add(const Duration(minutes: 50))
              : DateTime.fromMillisecondsSinceEpoch(ms).subtract(const Duration(minutes: 2)),
        );
      } catch (_) {
        lastStatus = null;
      }
    }
    return null;
  }

  // ------------------------------------------------------------- Pathfinder

  static const Map<String, (String, String)> operations = {
    'profile': ('profileAttributes', '08ffb4730af3746e04a8301396f20875dbbce10c75243803091a9274eacc8ac0'),
    'liked': ('fetchLibraryTracks', '087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240'),
    'library': ('libraryV3', '83c39c86ce0bd2f045ba068154ef1bf7a75483951fa1c7f1bf28a77b9540f38c'),
    'recents': ('recents', '94be830be40f0f3759ef83a4ea6e4dd1bef1f6108f7502c11ee1fa7fb1bb1658'),
  };

  Future<Map<String, dynamic>?> pathfinder(String token, String key, Map<String, dynamic> vars) async {
    final (op, hash) = operations[key]!;
    final uri = Uri.https('api-partner.spotify.com', '/pathfinder/v1/query', {
      'operationName': op,
      'variables': jsonEncode(vars),
      'extensions': jsonEncode({
        'persistedQuery': {'version': 1, 'sha256Hash': hash},
      }),
    });
    try {
      final r = await _http.get(uri, headers: {
        'Authorization': 'Bearer $token',
        'User-Agent': ua,
        'Accept': 'application/json',
        'app-platform': 'WebPlayer',
      }).timeout(const Duration(seconds: 15));
      lastStatus = r.statusCode;
      if (r.statusCode != 200) {
        lastDetail = 'pathfinder $op HTTP ${r.statusCode}';
        return null;
      }
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  static String _idFromUri(Object? uri) {
    final s = uri?.toString() ?? '';
    final i = s.lastIndexOf(':');
    return i < 0 ? s : s.substring(i + 1);
  }

  static List<String> _artists(Object? a) {
    final items = a is Map ? a['items'] : a;
    return [
      for (final x in (items is List ? items : const []))
        if (x is Map)
          ((x['profile'] is Map ? (x['profile'] as Map)['name'] : x['name']) as String? ?? '').trim(),
    ].where((n) => n.isNotEmpty).toList();
  }

  /// Convierte un nodo de track de GraphQL (data de Track) en SpotifyTrackDto.
  static SpotifyTrackDto? parseTrackNode(Object? uri, Object? data) {
    if (data is! Map) return null;
    if (data['__typename'] != null && data['__typename'] != 'Track') return null;
    final id = (data['id'] as String?) ?? _idFromUri(uri);
    final name = (data['name'] as String? ?? '').trim();
    if (id.isEmpty || name.isEmpty) return null;
    final dur = data['duration'];
    final ms = dur is Map
        ? (dur['totalMilliseconds'] as num?)?.toInt() ?? 0
        : (data['duration_ms'] as num?)?.toInt() ?? (data['trackDuration'] is Map ? ((data['trackDuration'] as Map)['totalMilliseconds'] as num?)?.toInt() ?? 0 : 0);
    return SpotifyTrackDto(
      id: id,
      title: name,
      artists: _artists(data['artists'] ?? data['firstArtist']),
      durationMs: ms,
    );
  }

  /// fetchLibraryTracks → «Me gusta».
  static List<SpotifyTrackDto> parseLiked(Map<String, dynamic>? j) {
    final items = (((j?['data'] as Map?)?['me'] as Map?)?['library'] as Map?)?['tracks'];
    final list = items is Map ? items['items'] : null;
    final out = <SpotifyTrackDto>[];
    final seen = <String>{};
    for (final it in (list is List ? list : const [])) {
      final tr = it is Map ? it['track'] : null;
      if (tr is! Map) continue;
      final t = parseTrackNode(tr['_uri'] ?? tr['uri'], tr['data']);
      if (t != null && seen.add(t.id)) out.add(t);
    }
    return out;
  }

  /// recents (spotify:list:recents:page) → escuchadas hace poco + artistas.
  static (List<SpotifyTrackDto>, List<String>) parseRecents(Map<String, dynamic>? j) {
    final lists = (j?['data'] as Map?)?['lists'];
    final first = lists is List && lists.isNotEmpty ? lists.first : null;
    final items = first is Map && first['items'] is Map ? (first['items'] as Map)['items'] : null;
    final tracks = <SpotifyTrackDto>[];
    final artists = <String>[];
    final seen = <String>{};
    for (final it in (items is List ? items : const [])) {
      final item = it is Map ? it['item'] : null;
      final data = item is Map ? item['data'] : null;
      if (data is! Map) continue;
      final type = data['__typename'];
      if (type == 'Track') {
        final t = parseTrackNode(item is Map ? item['_uri'] : null, data);
        if (t != null && seen.add(t.id)) tracks.add(t);
      } else if (type == 'Artist') {
        final n = ((data['profile'] is Map ? (data['profile'] as Map)['name'] : data['name']) as String? ?? '').trim();
        if (n.isNotEmpty && !artists.contains(n)) artists.add(n);
      }
    }
    return (tracks, artists);
  }

  /// libraryV3 → playlists del usuario.
  static List<(String, String, int, String?)> parseLibraryPlaylists(Map<String, dynamic>? j) {
    final lib = ((j?['data'] as Map?)?['me'] as Map?)?['libraryV3'];
    final items = lib is Map ? lib['items'] : null;
    final out = <(String, String, int, String?)>[];
    for (final it in (items is List ? items : const [])) {
      final item = it is Map ? it['item'] : null;
      final data = item is Map ? item['data'] : null;
      if (data is! Map || data['__typename'] != 'Playlist') continue;
      final uri = (item as Map)['_uri']?.toString() ?? '';
      final id = _idFromUri(uri);
      if (id.isEmpty) continue;
      final name = (data['name'] as String? ?? 'Playlist').trim();
      final count = data['count'];
      final total = data['content'] is Map ? ((data['content'] as Map)['totalCount'] as num?)?.toInt() ?? 0 : 0;
      String? cover;
      final images = data['images'];
      final imgItems = images is Map ? images['items'] : null;
      if (imgItems is List && imgItems.isNotEmpty && imgItems.first is Map) {
        final sources = (imgItems.first as Map)['sources'];
        if (sources is List && sources.isNotEmpty && sources.first is Map) {
          cover = (sources.first as Map)['url'] as String?;
        }
      }
      out.add((id, name, count is num ? count.toInt() : total, cover));
    }
    return out;
  }

  /// profileAttributes → nombre visible.
  static String? parseProfileName(Map<String, dynamic>? j) {
    final p = ((j?['data'] as Map?)?['me'] as Map?)?['profile'];
    if (p is! Map) return null;
    final n = (p['name'] as String?) ?? (p['username'] as String?);
    return n == null || n.trim().isEmpty ? null : n.trim();
  }

  /// ¿La respuesta indica que el token no está autorizado?
  static bool unauthorized(Map<String, dynamic>? j) {
    final errs = j?['errors'];
    if (errs is! List) return false;
    return errs.any((e) => e is Map && '${e['message']}'.toLowerCase().contains('not authorized'));
  }
}

class SpotifyWebToken {
  final String token;
  final DateTime expiry;
  const SpotifyWebToken(this.token, this.expiry);
}

/// v1.0.4: paginación de «Me gusta» de Spotify.
class SpotifyLikedPager {
  SpotifyLikedPager._();

  static const int pageSize = 50;
  static const int maxItems = 2000;

  /// Pide páginas de [pageSize] en [pageSize] hasta que una venga incompleta,
  /// vacía, repetida o falle, o se llegue a [maxItems]. [fetchPage] recibe
  /// offset y limit y devuelve las canciones de esa página (null = error).
  static Future<List<SpotifyTrackDto>> fetchAll(
    Future<List<SpotifyTrackDto>?> Function(int offset, int limit) fetchPage, {
    int pageSize = pageSize,
    int maxItems = maxItems,
  }) async {
    final out = <SpotifyTrackDto>[];
    final seen = <String>{};
    for (var offset = 0; offset < maxItems; offset += pageSize) {
      List<SpotifyTrackDto>? page;
      try {
        page = await fetchPage(offset, pageSize);
      } catch (_) {
        page = null;
      }
      if (page == null || page.isEmpty) break;
      var added = 0;
      for (final t in page) {
        if (t.id.isNotEmpty && !t.id.startsWith('\u0000') && seen.add(t.id)) {
          out.add(t);
          added++;
        }
      }
      // Página incompleta = última. Página sin nada nuevo = la API repite.
      if (page.length < pageSize || added == 0) break;
    }
    return out.length > maxItems ? out.sublist(0, maxItems) : out;
  }

  static const SpotifyTrackDto _filler = SpotifyTrackDto(id: '\u0000filler', title: '', artists: [], durationMs: 0);

  /// Si el lector quitó repetidos dentro de la página, se rellena hasta el
  /// tamaño real para no confundirla con la última página.
  static List<SpotifyTrackDto> keepPageSize(List<SpotifyTrackDto> parsed, int rawCount) =>
      rawCount > parsed.length ? [...parsed, ...List.filled(rawCount - parsed.length, _filler)] : parsed;

  /// Cuántos elementos trae una respuesta pathfinder fetchLibraryTracks.
  static int pathfinderCount(Map<String, dynamic>? j) {
    final items = (((j?['data'] as Map?)?['me'] as Map?)?['library'] as Map?)?['tracks'];
    final list = items is Map ? items['items'] : null;
    return list is List ? list.length : 0;
  }
}
