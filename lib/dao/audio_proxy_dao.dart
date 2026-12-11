import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import '../dto/stream_dto.dart';
import 'stream_dao.dart';

/// Local loopback (`127.0.0.1`) HTTP proxy for `just_audio` / ExoPlayer on Android.
///
/// Mirrors `ytm-rs/src/stream.rs`: serves proper `Content-Type`, `Content-Length`,
/// and `206 Partial Content` responses to ExoPlayer while fetching `googlevideo.com`
/// in 256 KiB chunks via Dart's HTTP stack using `&range={start}-{end}` query params
/// and automatic `secondHostUrl` fallback. This eliminates ExoPlayer `(0) Source error`
/// caused by direct googlevideo requests, missing file extensions, or TLS/Range quirks.
class AudioProxyDao {
  static const int _chunkSize = 256 * 1024;

  final StreamDao _streamDao;
  HttpServer? _server;
  int _nextId = 0;
  final Map<String, ResolvedAudioDto> _entries = {};
  final Map<String, Future<ResolvedAudioDto?> Function()> _refreshers = {};

  AudioProxyDao(this._streamDao);

  /// Último error al servir un stream (diagnóstico).
  static Object? lastError;

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handleRequest);
  }

  /// Registers [stream] and returns a local `http://127.0.0.1:{port}/stream/{id}.{ext}` URL.
  ///
  /// [refresh] (Pulso) re-resolves the same song when googlevideo answers
  /// 403 in the middle (expired URL, IP change): playback continues from the
  /// same byte instead of freezing.
  Future<Uri> register(
    ResolvedAudioDto stream, {
    Future<ResolvedAudioDto?> Function()? refresh,
  }) async {
    await _ensureStarted();
    // Keep only the last few registered streams to avoid unbounded memory growth.
    if (_entries.length > 16) {
      final old = _entries.keys.first;
      _entries.remove(old);
      _refreshers.remove(old);
    }
    final id = (++_nextId).toString();
    _entries[id] = stream;
    if (refresh != null) _refreshers[id] = refresh;
    final ext = stream.mimeType == 'video/mp4'
        ? 'mp4'
        : stream.isOpus
        ? 'webm'
        : 'm4a';
    return Uri.parse('http://127.0.0.1:${_server!.port}/stream/$id.$ext');
  }

  Future<void> _handleRequest(HttpRequest req) async {
    // Prevent unhandled async SocketException (Broken pipe) when ExoPlayer
    // disconnects early during a playlist track transition.
    unawaited(req.response.done.catchError((_) {}));
    try {
      final segs = req.uri.pathSegments;
      if (segs.length < 2 || segs[0] != 'stream') {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      final id = segs[1].split('.').first;
      final stream = _entries[id];
      if (stream == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      final total = stream.sizeBytes;
      final mime =
          stream.mimeType ?? (stream.isOpus ? 'audio/webm' : 'audio/mp4');

      var start = 0;
      var end = total > 0 ? total - 1 : 0;
      var isRange = false;

      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        isRange = true;
        final spec = rangeHeader.substring(6).split(',').first.trim();
        final parts = spec.split('-');
        if (parts.length == 2) {
          final parsedStart = int.tryParse(parts[0].trim());
          final parsedEnd = int.tryParse(parts[1].trim());
          if (parsedStart != null) start = parsedStart;
          if (parsedEnd != null && (total == 0 || parsedEnd < total)) {
            end = parsedEnd;
          } else if (total > 0) {
            end = total - 1;
          }
        }
      }

      if (total > 0 && start >= total) {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await req.response.close();
        return;
      }

      req.response.headers.set(HttpHeaders.contentTypeHeader, mime);
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

      if (total > 0) {
        final contentLen = end - start + 1;
        req.response.headers.set(HttpHeaders.contentLengthHeader, contentLen);
        if (isRange) {
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/$total',
          );
        } else {
          req.response.statusCode = HttpStatus.ok;
        }
      } else {
        req.response.statusCode = HttpStatus.ok;
      }

      if (req.method == 'HEAD') {
        await req.response.close();
        return;
      }

      // Stream chunks from googlevideo using `&range=a-b`
      var cursor = start;
      var activeUrl = stream.urlOrPath;
      var activeHeaders = stream.headers;
      var refreshes = 0;
      while (total == 0 || cursor <= end) {
        final chunkEnd =
            total > 0 ? math.min(cursor + _chunkSize - 1, end) : cursor + _chunkSize - 1;
        ({List<int> bytes, String usedUrl}) res;
        try {
          res = await _streamDao.fetchRangeChunk(
            activeUrl,
            cursor,
            chunkEnd,
            headers: activeHeaders,
          );
        } catch (e) {
          final refresh = _refreshers[id];
          if (refresh == null || refreshes >= 2) rethrow;
          refreshes++;
          final fresh = await refresh();
          // Only a stream with the exact same bytes can be spliced in.
          if (fresh == null || fresh.isHls || (total > 0 && fresh.sizeBytes != total)) {
            rethrow;
          }
          _entries[id] = fresh;
          activeUrl = fresh.urlOrPath;
          activeHeaders = fresh.headers;
          continue;
        }
        activeUrl = res.usedUrl;
        if (res.bytes.isEmpty) break;
        req.response.add(res.bytes);
        await req.response.flush();
        cursor += res.bytes.length;
        if (res.bytes.length < (chunkEnd - (cursor - res.bytes.length) + 1)) {
          break;
        }
      }
      await req.response.close();
    } catch (e) {
      lastError = e;
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
    _entries.clear();
  }
}

