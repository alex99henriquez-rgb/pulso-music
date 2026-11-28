import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../dto/stream_dto.dart';
import 'innertube_dao.dart';

/// Direct InnerTube `/player` DAO using VISIONOS client (ported from ytm-rs/src/innertube.rs).
/// Returns plain (unciphered) audio URLs and HLS audio playlists without requiring a PO token.
class StreamDao {
  static const String visionOsUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  final InnerTubeDao _api;
  final http.Client _http;

  StreamDao(this._api, {http.Client? client})
      : _http = client ?? _api.httpClient;

  /// Resolves the highest-quality audio stream for [videoId].
  /// Prefers 256k AAC (141) -> 160k Opus (251) -> 128k AAC (140) when streaming,
  /// and 256k AAC (141) -> 128k AAC (140) -> 160k Opus (251) for `.m4a` downloads.
  /// Avoids low-bitrate 48k HE-AAC (139) unless no higher-quality stream exists.
  Future<ResolvedAudioDto> resolveAudio(
    String videoId, {
    bool preferOpus = false,
    bool preferHls = false,
  }) async {
    Map<String, dynamic> resp;
    try {
      final vd = await _api.getVisitorData();
      resp = await _player(videoId, vd);
    } on StreamRefusedException {
      rethrow;
    } catch (_) {
      // Retry once with a fresh visitorData (as ytm-rs does).
      final vd = await _api.getVisitorData(fresh: true);
      resp = await _player(videoId, vd);
    }

    if (preferHls) {
      final hls = await _extractHlsAudio(resp);
      if (hls != null) return hls;
    }

    final progressive = _extractProgressiveAudio(resp, preferOpus: preferOpus);
    if (progressive != null) {
      // Quick probe of first 16 KiB to ensure googlevideo doesn't return 403 on this network
      if (await probeProgressive(progressive)) {
        return progressive;
      }
    }

    final hlsFallback = await _extractHlsAudio(resp);
    if (hlsFallback != null) return hlsFallback;

    if (progressive != null) return progressive;
    throw Exception('No se encontró stream de audio para $videoId');
  }

  /// Resolves specifically the HLS audio rendition (itag 234, AAC-LC) when a network
  /// throttles or cuts progressive googlevideo URLs at 1 MiB.
  Future<ResolvedAudioDto> resolveHlsAudio(String videoId) async {
    final vd = await _api.getVisitorData();
    final resp = await _player(videoId, vd);
    final hls = await _extractHlsAudio(resp);
    if (hls == null) {
      throw Exception('No hay manifiesto HLS disponible para $videoId');
    }
    return hls;
  }

  /// Verifies that a progressive googlevideo URL accepts `&range=0-16383`.
  Future<bool> probeProgressive(ResolvedAudioDto stream) async {
    try {
      final res = await fetchRangeChunk(
        stream.urlOrPath,
        0,
        16383,
        headers: stream.headers,
        maxAttempts: 2,
      );
      return res.bytes.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Fetches byte range `[start, end]` from a googlevideo URL using `&range=start-end`
  /// with automatic retries and `secondHostUrl` CDN fallback (ported from ytm-rs/src/stream.rs).
  Future<({Uint8List bytes, String usedUrl})> fetchRangeChunk(
    String url,
    int start,
    int end, {
    Map<String, String> headers = const {'User-Agent': visionOsUa},
    int maxAttempts = 4,
  }) async {
    var currentUrl = url;
    var switchedHost = false;
    Object? lastErr;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final rangedUrl = '$currentUrl&range=$start-$end';
      try {
        final resp = await _http
            .get(Uri.parse(rangedUrl), headers: headers)
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          return (bytes: resp.bodyBytes, usedUrl: currentUrl);
        }
        lastErr = Exception('HTTP ${resp.statusCode}');
        if (resp.statusCode == 403) {
          throw lastErr;
        }
      } catch (e) {
        lastErr = e;
        if (e.toString().contains('HTTP 403')) rethrow;
        if (!switchedHost) {
          final alt = secondHostUrl(currentUrl);
          if (alt != null) {
            currentUrl = alt;
            switchedHost = true;
            continue;
          }
        }
      }
      await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
    }
    throw lastErr ?? Exception('Error descargando bloque $start-$end');
  }

  Future<Map<String, dynamic>> _player(
    String videoId,
    String visitorData,
  ) async {
    final body = {
      'context': {
        'client': {
          'clientName': 'VISIONOS',
          'clientVersion': '1.02',
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice17,1',
          'userAgent': visionOsUa,
          'osName': 'visionOS',
          'osVersion': '26.5.23O471',
          'hl': 'en',
          'gl': 'US',
          'visitorData': visitorData,
        },
      },
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
    };

    final resp = await _http
        .post(
          Uri.parse('https://www.youtube.com/youtubei/v1/player?prettyPrint=false'),
          headers: {
            'User-Agent': visionOsUa,
            'X-YouTube-Client-Name': '101',
            'X-YouTube-Client-Version': '1.02',
            'X-Goog-Visitor-Id': visitorData,
            'Origin': 'https://www.youtube.com',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Player HTTP ${resp.statusCode}');
    }

    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final playability = json['playabilityStatus'] as Map<String, dynamic>?;
    final status = (playability?['status'] as String?) ?? 'UNPLAYABLE';
    if (status != 'OK') {
      final reason = (playability?['reason'] as String?) ?? 'No playable stream';
      throw StreamRefusedException(status, reason);
    }
    return json;
  }

  ResolvedAudioDto? _extractProgressiveAudio(
    Map<String, dynamic> resp, {
    required bool preferOpus,
  }) {
    final streaming = resp['streamingData'] as Map<String, dynamic>?;
    final formats = (streaming?['adaptiveFormats'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((f) {
          final url = f['url'] as String?;
          final mime = (f['mimeType'] as String? ?? '').toLowerCase();
          return url != null && url.isNotEmpty && mime.startsWith('audio/');
        })
        .toList();

    if (formats.isEmpty) return null;

    // Prefer highest-quality bitrates first:
    // 141 = 256kbps AAC-LC, 251 = 160kbps Opus, 140 = 128kbps AAC-LC,
    // 250 = 70kbps Opus, 139 = 48kbps HE-AAC (last resort only).
    final itags = preferOpus
        ? const [141, 251, 140, 250, 139]
        : const [141, 140, 251, 250, 139];

    for (final wanted in itags) {
      final matches = formats
          .where((f) => (f['itag'] as num?)?.toInt() == wanted)
          .toList();
      if (matches.isEmpty) continue;

      // Prefer original/default audio track and highest bitrate among matching itags
      matches.sort((a, b) {
        final aDef = (a['audioTrack']?['audioIsDefault'] == true) ? 1 : 0;
        final bDef = (b['audioTrack']?['audioIsDefault'] == true) ? 1 : 0;
        if (aDef != bDef) return bDef.compareTo(aDef);
        final aRate = (a['averageBitrate'] as num?)?.toInt() ??
            (a['bitrate'] as num?)?.toInt() ??
            0;
        final bRate = (b['averageBitrate'] as num?)?.toInt() ??
            (b['bitrate'] as num?)?.toInt() ??
            0;
        return bRate.compareTo(aRate);
      });

      final f = matches.first;
      final url = f['url'] as String;
      final size = int.tryParse('${f['contentLength'] ?? ''}') ?? 0;
      final durMs = int.tryParse('${f['approxDurationMs'] ?? ''}') ?? 0;
      return ResolvedAudioDto(
        sourceType: AudioSourceType.visionOsProgressive,
        urlOrPath: url,
        headers: const {'User-Agent': visionOsUa},
        sizeBytes: size,
        durationMs: durMs,
        loudnessDb: _extractLoudness(resp, f),
        isOpus: wanted == 251 || wanted == 250,
        itag: wanted,
      );
    }

    // Generic fallback: pick highest-bitrate audio format available
    formats.sort((a, b) {
      final aRate = (a['averageBitrate'] as num?)?.toInt() ??
          (a['bitrate'] as num?)?.toInt() ??
          0;
      final bRate = (b['averageBitrate'] as num?)?.toInt() ??
          (b['bitrate'] as num?)?.toInt() ??
          0;
      return bRate.compareTo(aRate);
    });
    final best = formats.first;
    final bestItag = (best['itag'] as num?)?.toInt() ?? 140;
    final mime = (best['mimeType'] as String? ?? '').toLowerCase();
    return ResolvedAudioDto(
      sourceType: AudioSourceType.visionOsProgressive,
      urlOrPath: best['url'] as String,
      headers: const {'User-Agent': visionOsUa},
      sizeBytes: int.tryParse('${best['contentLength'] ?? ''}') ?? 0,
      durationMs: int.tryParse('${best['approxDurationMs'] ?? ''}') ?? 0,
      loudnessDb: _extractLoudness(resp, best),
      isOpus: mime.contains('opus') || mime.contains('webm'),
      itag: bestItag,
    );
  }

  Future<ResolvedAudioDto?> _extractHlsAudio(Map<String, dynamic> resp) async {
    final streaming = resp['streamingData'] as Map<String, dynamic>?;
    final masterUrl = streaming?['hlsManifestUrl'] as String?;
    if (masterUrl == null || masterUrl.isEmpty) return null;

    final masterResp = await _http
        .get(Uri.parse(masterUrl), headers: const {'User-Agent': visionOsUa})
        .timeout(const Duration(seconds: 8));
    if (masterResp.statusCode < 200 || masterResp.statusCode >= 300) {
      return null;
    }

    final mediaUrl = _findHlsAudioPlaylist(masterResp.body, '234') ??
        _findHlsAudioPlaylist(masterResp.body, '233') ??
        masterUrl;

    final formats = (streaming?['adaptiveFormats'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final aac = formats.where((f) => (f['itag'] as num?)?.toInt() == 140).firstOrNull;
    final durMs = int.tryParse('${aac?['approxDurationMs'] ?? ''}') ?? 0;

    return ResolvedAudioDto(
      sourceType: AudioSourceType.visionOsHls,
      urlOrPath: mediaUrl,
      headers: const {'User-Agent': visionOsUa},
      durationMs: durMs,
      loudnessDb: _extractLoudness(resp, aac),
      isOpus: false,
      itag: 234,
    );
  }

  String? _findHlsAudioPlaylist(String master, String groupId) {
    final targetGroup = 'GROUP-ID="$groupId"';
    for (final raw in master.split('\n')) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-MEDIA:') &&
          line.contains('TYPE=AUDIO') &&
          line.contains(targetGroup)) {
        final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (uriMatch != null) return uriMatch.group(1);
      }
    }
    return null;
  }

  double? _extractLoudness(
    Map<String, dynamic> resp,
    Map<String, dynamic>? format,
  ) {
    final direct = (format?['loudnessDb'] as num?)?.toDouble();
    if (direct != null) return direct;
    final audioCfg =
        resp['playerConfig']?['audioConfig'] as Map<String, dynamic>?;
    if (audioCfg == null) return null;
    final track = (audioCfg['trackAbsoluteLoudnessLkfs'] as num?)?.toDouble() ??
        (audioCfg['perceptualLoudnessDb'] as num?)?.toDouble();
    if (track == null) return null;
    final target = (audioCfg['loudnessTargetLkfs'] as num?)?.toDouble() ?? -14.0;
    return track - target;
  }

  /// Fallback CDN host switcher ported from ytm-rs/src/stream.rs (`second_host`).
  /// Uses `mn=sn-a,sn-b` and `fvip=N` -> `rr{fvip}---{mn[1]}.googlevideo.com`.
  static String? secondHostUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.host.endsWith('.googlevideo.com')) return null;

    String? param(String name) {
      final fromQuery = uri.queryParameters[name];
      if (fromQuery != null && fromQuery.isNotEmpty) return fromQuery;
      final segs = uri.pathSegments;
      final idx = segs.indexOf(name);
      if (idx >= 0 && idx + 1 < segs.length) return segs[idx + 1];
      return null;
    }

    final mnRaw = param('mn');
    final fvip = param('fvip');
    if (mnRaw == null || fvip == null) return null;
    final clusters = mnRaw.replaceAll('%2C', ',').replaceAll('%2c', ',').split(',');
    if (clusters.length < 2) return null;
    final cluster = clusters[1];
    if (!cluster.startsWith('sn-')) return null;
    final nextHost = 'rr$fvip---$cluster.googlevideo.com';
    if (nextHost == uri.host) return null;
    return uri.replace(host: nextHost).toString();
  }
}
