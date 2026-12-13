import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../dto/lyrics_dto.dart';

/// v1.0.14 · Limpia títulos y artistas antes de buscar letras: quita
/// "(Official Video)", "[Lyrics]", "(Letra)", "ft. …", "- Topic", "VEVO", etc.
class LyricsTitleCleaner {
  LyricsTitleCleaner._();

  static final RegExp _noiseGroup = RegExp(
    r'[\(\[\{][^\)\]\}]*\b(official|oficial|video|v[ií]deo|lyrics?|letras?|audio|visuali[sz]er|music video|videoclip|clip|hd|hq|4k|remaster(ed)?|live|en vivo|directo|explicit|color coded|karaoke|prod\.?|lyric video)\b[^\)\]\}]*[\)\]\}]',
    caseSensitive: false,
  );
  static final RegExp _feat = RegExp(
    r'\s*[\(\[]?\s*\b(ft\.?|feat\.?|featuring|con)\s+[^\)\]\-|]*[\)\]]?',
    caseSensitive: false,
  );
  static final RegExp _trailingNoise = RegExp(
    r'\s*[-–|:]\s*(official|oficial|lyrics?|letras?|video|v[ií]deo|audio)\b.*$',
    caseSensitive: false,
  );

  /// Título limpio para buscar.
  static String title(String raw) {
    var s = raw;
    s = s.replaceAll(_noiseGroup, ' ');
    s = s.replaceAll(_trailingNoise, ' ');
    s = s.replaceAll(_feat, ' ');
    // "Artista - Canción" (subidas de canales): queda la parte de la canción.
    final dash = RegExp(r'^\s*[^-–]+\s[-–]\s(.+)$').firstMatch(s);
    if (dash != null) s = dash.group(1)!;
    s = s.split('|').first;
    s = s.replaceAll(RegExp(r'[\(\[]\s*[\)\]]'), ' ');
    s = s.replaceAll(RegExp(r'["“”«»]'), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Artista principal limpio.
  static String artist(String raw) {
    var s = raw
        .split(RegExp(r',|&| x |\s+(ft\.?|feat\.?|y)\s+', caseSensitive: false))
        .first;
    s = s.replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'vevo$', caseSensitive: false), '');
    s = s.replaceAll(
      RegExp(r'\s*\(?oficial\)?$|\s*official$', caseSensitive: false),
      '',
    );
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

/// v1.0.14 · Cliente de lrclib.net (sin clave): primero /api/get (coincidencia
/// exacta con duración), luego /api/search.
class LrclibClient {
  static const String getUrl = 'https://lrclib.net/api/get';
  static const String searchUrl = 'https://lrclib.net/api/search';
  static const Map<String, String> _headers = {
    'User-Agent': 'PulsoMusic/1.0.14 (https://github.com/alex99henriquez-rgb/pulso-music)',
  };

  final http.Client _http;
  LrclibClient([http.Client? client]) : _http = client ?? http.Client();

  static bool _usable(Map<String, dynamic> h) =>
      h['instrumental'] != true &&
      (((h['syncedLyrics'] as String?) ?? '').trim().isNotEmpty ||
          ((h['plainLyrics'] as String?) ?? '').trim().isNotEmpty);

  Future<Map<String, dynamic>?> get({
    required String track,
    required String artist,
    String? album,
    required int durationSec,
  }) async {
    if (track.isEmpty || artist.isEmpty || durationSec <= 0) return null;
    final uri = Uri.parse(getUrl).replace(
      queryParameters: {
        'track_name': track,
        'artist_name': artist,
        if (album != null && album.isNotEmpty) 'album_name': album,
        'duration': '$durationSec',
      },
    );
    final resp = await _http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(resp.bodyBytes));
    if (j is! Map) return null;
    final m = Map<String, dynamic>.from(j);
    return _usable(m) ? m : null;
  }

  Future<List<Map<String, dynamic>>> search({
    String? track,
    String? artist,
    String? q,
  }) async {
    final params = <String, String>{
      if (q != null && q.isNotEmpty) 'q': q,
      if (track != null && track.isNotEmpty) 'track_name': track,
      if (artist != null && artist.isNotEmpty) 'artist_name': artist,
    };
    if (params.isEmpty) return const [];
    final uri = Uri.parse(searchUrl).replace(queryParameters: params);
    final resp = await _http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];
    final j = jsonDecode(utf8.decode(resp.bodyBytes));
    if (j is! List) return const [];
    return j.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  /// Mejor resultado: con letra sincronizada y duración más cercana (±3 s
  /// cuando conocemos la duración).
  static Map<String, dynamic>? pickBest(
    List<Map<String, dynamic>> hits,
    int durationSec,
  ) {
    final durMs = durationSec * 1000;
    Map<String, dynamic>? best;
    var bestDiff = 1 << 30;
    var bestSynced = false;
    for (final h in hits) {
      if (!_usable(h)) continue;
      final d = (((h['duration'] as num?)?.toDouble() ?? 0) * 1000).round();
      final diff = durMs > 0 ? (d - durMs).abs() : 0;
      if (durMs > 0 && diff > 3000) continue;
      final synced = ((h['syncedLyrics'] as String?) ?? '').trim().isNotEmpty;
      if (best == null ||
          (synced && !bestSynced) ||
          (synced == bestSynced && diff < bestDiff)) {
        best = h;
        bestDiff = diff;
        bestSynced = synced;
      }
    }
    return best;
  }

  /// get → search (título+artista) → search libre (q). Títulos ya limpios.
  Future<Map<String, dynamic>?> find({
    required String rawTitle,
    required String rawArtist,
    String? album,
    required int durationSec,
  }) async {
    final track = LyricsTitleCleaner.title(rawTitle);
    final artist = LyricsTitleCleaner.artist(rawArtist);
    if (track.isEmpty) return null;
    try {
      final exact = await get(
        track: track,
        artist: artist,
        album: album,
        durationSec: durationSec,
      );
      if (exact != null) return exact;
    } catch (_) {}
    try {
      final hit = pickBest(
        await search(track: track, artist: artist),
        durationSec,
      );
      if (hit != null) return hit;
    } catch (_) {}
    final hits = await search(q: '$track $artist'.trim());
    return pickBest(hits, durationSec);
  }
}

/// v1.0.14 · Caché en disco de letras (funciona sin internet). Un archivo
/// JSON por canción; se refresca pasada [maxAge] pero la copia vieja sigue
/// sirviendo si no hay conexión.
class LyricsDiskCache {
  static const Duration maxAge = Duration(days: 30);
  final Future<Directory> Function() _dir;

  LyricsDiskCache({Future<Directory> Function()? dir})
    : _dir = dir ?? _defaultDir;

  static Future<Directory> _defaultDir() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/pulso_lyrics_cache');
  }

  static String keyFor(String trackId) =>
      sha1.convert(utf8.encode(trackId)).toString();

  Future<File> _file(String trackId) async {
    final d = await _dir();
    if (!await d.exists()) await d.create(recursive: true);
    return File('${d.path}/${keyFor(trackId)}.json');
  }

  /// (letras, ¿vencida?) o null.
  Future<(LyricsSetDto, bool)?> read(String trackId, {DateTime? now}) async {
    try {
      final f = await _file(trackId);
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map || j['set'] is! Map) return null;
      final set = LyricsSetDto.fromJson(
        Map<String, dynamic>.from(j['set'] as Map),
      );
      if (set.isEmpty) return null;
      final saved =
          DateTime.tryParse(j['saved'] as String? ?? '') ?? DateTime(2000);
      final stale = (now ?? DateTime.now()).difference(saved) > maxAge;
      return (set, stale);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String trackId, LyricsSetDto set, {DateTime? now}) async {
    if (set.isEmpty) return;
    try {
      final f = await _file(trackId);
      await f.writeAsString(
        jsonEncode({
          'saved': (now ?? DateTime.now()).toIso8601String(),
          'set': set.toJson(),
        }),
        flush: true,
      );
    } catch (_) {}
  }
}
