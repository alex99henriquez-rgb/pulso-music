import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../dto/stream_dto.dart';
import '../dto/track_dto.dart';
import 'innertube_dao.dart';

/// Resultado de probar un stream directo de googlevideo.
enum ProbeResult { ok, forbidden, slow, unreachable }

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

  /// Song search used to find another upload of an age-restricted track
  /// (wired to `YtmDao.searchTracks` in main).
  Future<List<TrackDto>> Function(String query)? substituteSearch;

  /// InnerTube clients tried in order. VISIONOS is the main one (also gives
  /// HLS); IOS and ANDROID_VR return plain URLs too and are used when YouTube
  /// answers VISIONOS with "Sign in to confirm you're not a bot".
  static const List<_YtClient> _clients = [
    _YtClient(
      name: 'VISIONOS',
      id: '101',
      version: '1.02',
      userAgent: visionOsUa,
      extra: {
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
      },
    ),
    _YtClient(
      name: 'IOS',
      id: '5',
      version: '20.10.4',
      userAgent: 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
      extra: {
        'deviceMake': 'Apple',
        'deviceModel': 'iPhone16,2',
        'osName': 'iPhone',
        'osVersion': '18.3.2.22D82',
      },
    ),
    _YtClient(
      name: 'ANDROID_VR',
      id: '28',
      version: '1.62.27',
      userAgent: 'com.google.android.apps.youtube.vr.oculus/1.62.27 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
      extra: {
        'deviceMake': 'Oculus',
        'deviceModel': 'Quest 3',
        'androidSdkVersion': 32,
        'osName': 'Android',
        'osVersion': '12L',
      },
    ),
  ];

  /// Resolves the highest-quality audio stream for [videoId].
  /// Prefers 256k AAC (141) -> 160k Opus (251) -> 128k AAC (140) when streaming,
  /// and 256k AAC (141) -> 128k AAC (140) -> 160k Opus (251) for `.m4a` downloads.
  /// Avoids low-bitrate 48k HE-AAC (139) unless no higher-quality stream exists.
  ///
  /// [skipClients] lets a caller retry with a different client than the one
  /// whose stream just failed to play.
  ///
  /// When YouTube asks to confirm the age (no anonymous client can play it)
  /// and [track] is given, another upload of the same song is looked up and
  /// its audio is returned instead.
  Future<ResolvedAudioDto> resolveAudio(
    String videoId, {
    bool preferOpus = false,
    bool preferHls = false,
    Set<String> skipClients = const {},
    TrackDto? track,
    StreamQuality quality = StreamQuality.high,
    bool forceSubstitute = false,
  }) async {
    // v1.0.6: reintento final del reproductor (la subida original ya falló
    // al abrirse con directo y con HLS): se va directo a otra subida.
    if (forceSubstitute && track != null) {
      final sub = await _resolveSubstitute(
        track,
        preferOpus: preferOpus,
        preferHls: preferHls,
        quality: quality,
      );
      if (sub != null) return sub;
    }
    try {
      return await _resolveAudio(
        videoId,
        preferOpus: preferOpus,
        preferHls: preferHls,
        skipClients: skipClients,
        quality: quality,
      );
    } on StreamRefusedException catch (e, st) {
      // Restricción de edad O «este video no está disponible» (p. ej. hecho
      // para niños: VISIONOS y ANDROID_VR lo rechazan): otra subida.
      if (track == null || e.isBotCheck) rethrow;
      final sub = await _resolveSubstitute(
        track,
        preferOpus: preferOpus,
        preferHls: preferHls,
        quality: quality,
      );
      if (sub == null) Error.throwWithStackTrace(e, st);
      return sub;
    } catch (e, st) {
      // Ningún cliente entregó un stream completo (todos rechazados o
      // cortados a ~1 min sin PO Token): otra subida de la misma canción.
      if (track == null || !isNoFullStream(e)) rethrow;
      final sub = await _resolveSubstitute(
        track,
        preferOpus: preferOpus,
        preferHls: preferHls,
        quality: quality,
      );
      if (sub == null) Error.throwWithStackTrace(e, st);
      return sub;
    }
  }

  /// true si el error significa «esta subida no tiene audio completo»
  /// (y no «no hay internet»).
  static bool isNoFullStream(Object e) {
    final m = e.toString();
    return m.contains('No se pudo abrir el audio directo') ||
        m.contains('No se encontró stream');
  }

  /// Otras subidas de la misma canción, de la más parecida a la menos:
  /// 1) mismo título y artista; 2) otro artista/canal pero título y duración
  /// (±5 s) iguales. Excluye la subida original.
  static List<TrackDto> pickSubstitutes(
    TrackDto track,
    Iterable<TrackDto> found, {
    int limit = 5,
  }) {
    final artist = track.artists.isNotEmpty ? track.artists.first.name : '';
    final wantTitle = _norm(track.title);
    final wantArtist = _norm(artist);
    if (wantTitle.isEmpty) return const [];
    final a = track.durationSeconds;
    final sameArtist = <TrackDto>[];
    final other = <TrackDto>[];
    final seen = <String>{track.id};
    for (final t in found) {
      if (t.isLocal || !seen.add(t.id)) continue;
      final title = _norm(t.title);
      if (title.isEmpty ||
          !(title.contains(wantTitle) || wantTitle.contains(title)))
        continue;
      final b = t.durationSeconds;
      final hasDur = a != null && a > 0 && b != null && b > 0;
      final artistOk =
          wantArtist.isEmpty ||
          t.artists.any((x) {
            final n = _norm(x.name);
            return n.isNotEmpty &&
                (n.contains(wantArtist) || wantArtist.contains(n));
          });
      if (artistOk) {
        if (hasDur && (a - b).abs() > 10) continue;
        sameArtist.add(t);
      } else {
        // Otro canal: solo con duración conocida y casi idéntica.
        if (!hasDur || (a - b).abs() > 5) continue;
        other.add(t);
      }
    }
    return [...sameArtist, ...other].take(limit).toList();
  }

  /// Busca otras subidas de [track] y devuelve el primer audio completo y
  /// verificado de ellas (o null).
  Future<ResolvedAudioDto?> _resolveSubstitute(
    TrackDto track, {
    required bool preferOpus,
    required bool preferHls,
    StreamQuality quality = StreamQuality.high,
  }) async {
    final search = substituteSearch;
    if (search == null) return null;
    final artist = track.artists.isNotEmpty ? track.artists.first.name : '';
    final found = <TrackDto>[];
    for (final q in {'${track.title} $artist'.trim(), track.title.trim()}) {
      if (q.isEmpty) continue;
      try {
        found.addAll(await search(q));
      } catch (_) {}
      if (pickSubstitutes(track, found).isNotEmpty) break;
    }
    for (final c in pickSubstitutes(track, found)) {
      try {
        final r = await _resolveAudio(
          c.id,
          preferOpus: preferOpus,
          preferHls: preferHls,
          quality: quality,
        );
        return r.withSubstitute(c.id, c.title);
      } catch (_) {}
    }
    return null;
  }

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  Future<ResolvedAudioDto> _resolveAudio(
    String videoId, {
    required bool preferOpus,
    required bool preferHls,
    Set<String> skipClients = const {},
    StreamQuality quality = StreamQuality.high,
  }) async {
    // Pulso v1.0.1: algunos clientes (IOS, ANDROID_VR) entregan URLs sin
    // PO Token que responden el primer ~1 MB y luego HTTP 403: la canción
    // suena unos segundos, se traba y no deja adelantar, y la descarga falla
    // con 403. Cada stream se valida con un rango PROFUNDO antes de usarlo
    // y, si falla, se pasa al siguiente cliente (nunca se devuelve una URL
    // que ya sabemos rota). Las llamadas a /player NUNCA llevan cookies de
    // la cuenta de YouTube Music.
    final tried = <String>{...skipClients};
    Object? lastError;
    ResolvedAudioDto? hlsCandidate;
    ResolvedAudioDto? softCandidate;
    final fast = _lastFastClient;
    final order = fast == null
        ? _clients
        : [
            ..._clients.where((c) => c.name == fast),
            ..._clients.where((c) => c.name != fast),
          ];
    for (var round = 0; round < _clients.length; round++) {
      final Map<String, dynamic> resp;
      final _YtClient client;
      try {
        (resp, client) = await _playerWithFallback(
          videoId,
          tried,
          order: order,
        );
      } catch (e) {
        if (lastError != null) break;
        rethrow;
      }
      // _playerWithFallback vuelve al primero cuando ya se probaron todos.
      if (tried.contains(client.name)) break;
      tried.add(client.name);

      // v1.0.2: primero el audio directo (audio/webm, audio/mp4); HLS solo si
      // ningún cliente entrega uno válido... salvo en un REINTENTO explícito
      // ([preferHls]): ahí se intenta HLS primero, porque el directo acaba de
      // fallar en el reproductor.
      final progressive = _extractProgressiveAudio(
        resp,
        client,
        preferOpus: preferOpus,
        quality: quality,
      );
      Future<ResolvedAudioDto?> safeHls() async {
        try {
          return await _extractHlsAudio(resp, client);
        } catch (_) {
          return null;
        }
      }

      // Reintento explícito: primero HLS (la descarga del manifiesto solo se
      // hace aquí o cuando el directo no sirvió; nunca retrasa el caso normal).
      ResolvedAudioDto? hlsFallback;
      if (preferHls) {
        hlsFallback = await safeHls();
        if (hlsFallback != null && await probeHls(hlsFallback))
          return hlsFallback;
      }

      if (progressive != null) {
        final probe = await probeProgressiveDetailed(progressive);
        if (probe == ProbeResult.ok) {
          _lastFastClient = client.name;
          return progressive;
        }
        // v1.0.5: red lenta ≠ URL rota. El cliente que sabemos que sirve
        // completo (VISIONOS) se acepta si el inicio respondió; con otros
        // clientes se guarda como respaldo por si ninguno pasa la prueba.
        if (probe == ProbeResult.slow) {
          if (client.name == 'VISIONOS') {
            _lastFastClient = client.name;
            return progressive;
          }
          softCandidate ??= progressive;
        }
      }

      // Guardar el HLS válido por si ningún cliente da directo.
      if (!preferHls && hlsCandidate == null) {
        final h = await safeHls();
        if (h != null && await probeHls(h)) hlsCandidate = h;
      }

      lastError = Exception(
        'No se pudo abrir el audio directo del cliente ${client.name} (rechazado o sin respuesta)',
      );
    }
    if (softCandidate != null) return softCandidate;
    if (hlsCandidate != null) return hlsCandidate;
    throw lastError ??
        Exception('No se encontró stream de audio para $videoId');
  }

  /// Comprueba que un manifiesto HLS responda (playlist y primer segmento).
  Future<bool> probeHls(ResolvedAudioDto hls) async {
    try {
      final pl = await _http
          .get(Uri.parse(hls.urlOrPath), headers: hls.headers)
          .timeout(const Duration(seconds: 4));
      if (pl.statusCode != 200) return false;
      final seg = pl.body
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.startsWith('http'), orElse: () => '');
      if (seg.isEmpty) return pl.body.contains('#EXT');
      final req = http.Request('GET', Uri.parse(seg))
        ..headers.addAll(hls.headers);
      final resp = await _http.send(req).timeout(const Duration(seconds: 4));
      final ok = resp.statusCode >= 200 && resp.statusCode < 300;
      unawaited(resp.stream.drain<void>().catchError((_) {}));
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Low-resolution, video-only MP4 (H.264, up to 360p) of [videoId] for
  /// the Canvas behind Now Playing: a few hundred kbps, no sound.
  Future<ResolvedAudioDto?> resolveCanvasVideo(
    String videoId, {
    bool highQuality = false,
  }) async {
    final (resp, client) = await _playerWithFallback(videoId, const {});
    final streaming = resp['streamingData'] as Map<String, dynamic>?;
    final formats =
        (streaming?['adaptiveFormats'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .where((f) {
              final url = f['url'] as String?;
              final mime = (f['mimeType'] as String? ?? '').toLowerCase();
              return url != null &&
                  url.isNotEmpty &&
                  mime.startsWith('video/mp4') &&
                  mime.contains('avc1');
            })
            .toList();
    // Wi-Fi: 720p, then 480p; mobile data: 480p. 360p/240p as last resort.
    final itags = highQuality
        ? const [136, 135, 134, 133]
        : const [135, 134, 133];
    for (final itag in itags) {
      for (final f in formats) {
        if ((f['itag'] as num?)?.toInt() != itag) continue;
        final stream = ResolvedAudioDto(
          sourceType: AudioSourceType.visionOsProgressive,
          urlOrPath: f['url'] as String,
          headers: {'User-Agent': client.userAgent},
          sizeBytes: int.tryParse('${f['contentLength'] ?? ''}') ?? 0,
          durationMs: int.tryParse('${f['approxDurationMs'] ?? ''}') ?? 0,
          itag: itag,
          client: client.name,
          mimeType: 'video/mp4',
        );
        if (stream.sizeBytes > 0 && await probeProgressive(stream)) {
          return stream;
        }
      }
    }
    return null;
  }

  /// Resolves specifically the HLS audio rendition (itag 234, AAC-LC) when a network
  /// throttles or cuts progressive googlevideo URLs at 1 MiB.
  Future<ResolvedAudioDto> resolveHlsAudio(String videoId) async {
    // Only VISIONOS and IOS return an HLS manifest.
    final (resp, client) = await _playerWithFallback(videoId, const {
      'ANDROID_VR',
    });
    final hls = await _extractHlsAudio(resp, client);
    if (hls == null) {
      throw Exception('No hay manifiesto HLS disponible para $videoId');
    }
    return hls;
  }

  /// Calls `/player` with each client in turn until one returns a playable
  /// response. A refusal (bot check, region block...) moves to the next
  /// client; a transport error is retried once with fresh visitorData.
  /// Último cliente InnerTube cuyo audio directo pasó la prueba (se intenta primero).
  String? _lastFastClient;

  Future<(Map<String, dynamic>, _YtClient)> _playerWithFallback(
    String videoId,
    Set<String> skipClients, {
    List<_YtClient>? order,
  }) async {
    final clients = (order ?? _clients)
        .where((c) => !skipClients.contains(c.name))
        .toList();
    if (clients.isEmpty) clients.add(_clients.first);

    Object? firstError;
    StackTrace? firstStack;
    var freshTried = false;
    for (final client in clients) {
      try {
        final vd = await _api.getVisitorData();
        return (await _player(videoId, vd, client), client);
      } on StreamRefusedException catch (e, st) {
        firstError ??= e;
        firstStack ??= st;
        if (e.isBotCheck && !freshTried) {
          // El "no eres un bot" suele depender del visitorData: se reintenta
          // el MISMO cliente con uno nuevo antes de bajar a otro cliente.
          freshTried = true;
          try {
            final vd = await _api.getVisitorData(fresh: true);
            return (await _player(videoId, vd, client), client);
          } catch (_) {}
        }
      } catch (e, st) {
        firstError ??= e;
        firstStack ??= st;
        if (!freshTried) {
          // Retry once with a fresh visitorData (as ytm-rs does).
          freshTried = true;
          try {
            final vd = await _api.getVisitorData(fresh: true);
            return (await _player(videoId, vd, client), client);
          } catch (_) {}
        }
      }
    }

    // Every client refused with the bot check: a new visitorData sometimes
    // clears it.
    if (!freshTried &&
        firstError is StreamRefusedException &&
        firstError.isBotCheck) {
      try {
        final vd = await _api.getVisitorData(fresh: true);
        return (await _player(videoId, vd, clients.first), clients.first);
      } catch (_) {}
    }
    Error.throwWithStackTrace(firstError!, firstStack!);
  }

  /// Verifies that a progressive googlevideo URL accepts `&range=0-16383`
  /// AND a deep range (past the first MiB): URLs without PO Token answer the
  /// beginning and then 403, which is exactly what froze playback.
  Future<bool> probeProgressive(ResolvedAudioDto stream) async =>
      (await probeProgressiveDetailed(stream)) == ProbeResult.ok;

  /// v1.0.5: la prueba ya no confunde «red lenta» con «URL rota».
  /// - [ProbeResult.ok]: el inicio y el rango profundo responden.
  /// - [ProbeResult.forbidden]: googlevideo respondió 403/404/410 (URL mala).
  /// - [ProbeResult.slow]: el inicio responde pero el rango profundo no llegó
  ///   a tiempo (red lenta o móvil): el stream probablemente sirve.
  /// - [ProbeResult.unreachable]: ni el inicio respondió a tiempo.
  Future<ProbeResult> probeProgressiveDetailed(ResolvedAudioDto stream) async {
    Future<ProbeResult> at(int start) async {
      try {
        final res = await fetchRangeChunk(
          stream.urlOrPath,
          start,
          start + 16383,
          headers: stream.headers,
          maxAttempts: 2,
          timeout: const Duration(seconds: 3),
        );
        return res.bytes.isNotEmpty ? ProbeResult.ok : ProbeResult.unreachable;
      } catch (e) {
        return classifyProbeError(e);
      }
    }

    final size = stream.sizeBytes;
    final deep = size > 0
        ? math.max(0, math.min(size - 16384, 1300000))
        : 1300000;
    final results = await Future.wait([at(0), if (deep > 0) at(deep)]);
    return combineProbe(
      results.first,
      results.length > 1 ? results[1] : ProbeResult.ok,
    );
  }

  /// 403/404/410 = URL mala; cualquier otra cosa (timeout, reset, 5xx) = red.
  static ProbeResult classifyProbeError(Object e) {
    final m = e.toString();
    if (m.contains('HTTP 403') ||
        m.contains('HTTP 404') ||
        m.contains('HTTP 410')) {
      return ProbeResult.forbidden;
    }
    return ProbeResult.unreachable;
  }

  static ProbeResult combineProbe(ProbeResult start, ProbeResult deep) {
    if (start == ProbeResult.forbidden || deep == ProbeResult.forbidden) {
      return ProbeResult.forbidden;
    }
    if (start == ProbeResult.ok && deep == ProbeResult.ok)
      return ProbeResult.ok;
    if (start == ProbeResult.ok) return ProbeResult.slow;
    return ProbeResult.unreachable;
  }

  /// Fetches byte range `[start, end]` from a googlevideo URL using `&range=start-end`
  /// with automatic retries and `secondHostUrl` CDN fallback (ported from ytm-rs/src/stream.rs).
  Future<({Uint8List bytes, String usedUrl})> fetchRangeChunk(
    String url,
    int start,
    int end, {
    Map<String, String> headers = const {'User-Agent': visionOsUa},
    int maxAttempts = 4,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    var currentUrl = url;
    var switchedHost = false;
    Object? lastErr;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final rangedUrl = '$currentUrl&range=$start-$end';
      try {
        final resp = await _http
            .get(Uri.parse(rangedUrl), headers: headers)
            .timeout(timeout);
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
    _YtClient client,
  ) async {
    final body = {
      'context': {
        'client': {
          'clientName': client.name,
          'clientVersion': client.version,
          ...client.extra,
          'userAgent': client.userAgent,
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
          Uri.parse(
            'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
          ),
          headers: {
            'User-Agent': client.userAgent,
            'X-YouTube-Client-Name': client.id,
            'X-YouTube-Client-Version': client.version,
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
      final reason =
          (playability?['reason'] as String?) ?? 'No playable stream';
      throw StreamRefusedException(status, reason);
    }
    return json;
  }

  ResolvedAudioDto? _extractProgressiveAudio(
    Map<String, dynamic> resp,
    _YtClient client, {
    required bool preferOpus,
    StreamQuality quality = StreamQuality.high,
  }) {
    final streaming = resp['streamingData'] as Map<String, dynamic>?;
    final formats = (streaming?['adaptiveFormats'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((f) {
          final url = f['url'] as String?;
          final mime = (f['mimeType'] as String? ?? '').toLowerCase();
          if (url == null || url.isEmpty || !mime.startsWith('audio/')) {
            return false;
          }
          // AVPlayer cannot decode Opus/WebM: iOS only gets AAC (audio/mp4).
          return !Platform.isIOS || mime.startsWith('audio/mp4');
        })
        .toList();

    if (formats.isEmpty) return null;

    // Prefer highest-quality bitrates first:
    // 141 = 256kbps AAC-LC, 251 = 160kbps Opus, 140 = 128kbps AAC-LC,
    // 250 = 70kbps Opus, 139 = 48kbps HE-AAC (last resort only).
    // Data saver: 249/250 = ~50/70 kbps Opus, 139 = 48 kbps HE-AAC.
    final itags = switch (quality) {
      StreamQuality.saver => const [250, 249, 139, 140, 251, 141],
      StreamQuality.normal =>
        preferOpus
            ? const [140, 251, 250, 141, 139]
            : const [140, 141, 251, 250, 139],
      StreamQuality.high =>
        preferOpus
            ? const [141, 251, 140, 250, 139]
            : const [141, 140, 251, 250, 139],
    };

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
        final aRate =
            (a['averageBitrate'] as num?)?.toInt() ??
            (a['bitrate'] as num?)?.toInt() ??
            0;
        final bRate =
            (b['averageBitrate'] as num?)?.toInt() ??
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
        headers: {'User-Agent': client.userAgent},
        sizeBytes: size,
        durationMs: durMs,
        loudnessDb: _extractLoudness(resp, f),
        isOpus: wanted == 251 || wanted == 250,
        itag: wanted,
        client: client.name,
      );
    }

    // Generic fallback: pick highest-bitrate audio format available
    formats.sort((a, b) {
      final aRate =
          (a['averageBitrate'] as num?)?.toInt() ??
          (a['bitrate'] as num?)?.toInt() ??
          0;
      final bRate =
          (b['averageBitrate'] as num?)?.toInt() ??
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
      headers: {'User-Agent': client.userAgent},
      sizeBytes: int.tryParse('${best['contentLength'] ?? ''}') ?? 0,
      durationMs: int.tryParse('${best['approxDurationMs'] ?? ''}') ?? 0,
      loudnessDb: _extractLoudness(resp, best),
      isOpus: mime.contains('opus') || mime.contains('webm'),
      itag: bestItag,
      client: client.name,
    );
  }

  Future<ResolvedAudioDto?> _extractHlsAudio(
    Map<String, dynamic> resp,
    _YtClient client,
  ) async {
    final streaming = resp['streamingData'] as Map<String, dynamic>?;
    final masterUrl = streaming?['hlsManifestUrl'] as String?;
    if (masterUrl == null || masterUrl.isEmpty) return null;

    final masterResp = await _http
        .get(Uri.parse(masterUrl), headers: {'User-Agent': client.userAgent})
        .timeout(const Duration(seconds: 8));
    if (masterResp.statusCode < 200 || masterResp.statusCode >= 300) {
      return null;
    }

    final mediaUrl =
        _findHlsAudioPlaylist(masterResp.body, '234') ??
        _findHlsAudioPlaylist(masterResp.body, '233') ??
        masterUrl;

    final formats =
        (streaming?['adaptiveFormats'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
    final aac = formats
        .where((f) => (f['itag'] as num?)?.toInt() == 140)
        .firstOrNull;
    final durMs = int.tryParse('${aac?['approxDurationMs'] ?? ''}') ?? 0;

    return ResolvedAudioDto(
      sourceType: AudioSourceType.visionOsHls,
      urlOrPath: mediaUrl,
      headers: {'User-Agent': client.userAgent},
      durationMs: durMs,
      loudnessDb: _extractLoudness(resp, aac),
      isOpus: false,
      itag: 234,
      client: client.name,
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
    final track =
        (audioCfg['trackAbsoluteLoudnessLkfs'] as num?)?.toDouble() ??
        (audioCfg['perceptualLoudnessDb'] as num?)?.toDouble();
    if (track == null) return null;
    final target =
        (audioCfg['loudnessTargetLkfs'] as num?)?.toDouble() ?? -14.0;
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
    final clusters = mnRaw
        .replaceAll('%2C', ',')
        .replaceAll('%2c', ',')
        .split(',');
    if (clusters.length < 2) return null;
    final cluster = clusters[1];
    if (!cluster.startsWith('sn-')) return null;
    final nextHost = 'rr$fvip---$cluster.googlevideo.com';
    if (nextHost == uri.host) return null;
    return uri.replace(host: nextHost).toString();
  }
}

class _YtClient {
  final String name;
  final String id;
  final String version;
  final String userAgent;
  final Map<String, Object> extra;

  const _YtClient({
    required this.name,
    required this.id,
    required this.version,
    required this.userAgent,
    this.extra = const {},
  });
}
