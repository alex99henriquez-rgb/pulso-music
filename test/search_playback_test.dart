import 'dart:async';
import 'dart:convert';

import 'package:apple_ytm/controller/playback_retry_policy.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/stream_dao.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Api extends InnerTubeDao {
  _Api(http.Client c) : super(client: c);
  @override
  Future<String> getVisitorData({bool fresh = false}) async => 'VD';
}

/// Simula YouTube: /player por cliente + googlevideo con reglas por cliente.
http.Client fakeYoutube({
  /// cliente → cómo responde googlevideo a un rango: 'ok' | '403' | 'slow' | 'deep403'
  required Map<String, String> behavior,
  Map<String, bool> hls = const {},
}) {
  return MockClient((req) async {
    final url = req.url.toString();
    if (url.contains('/youtubei/v1/player')) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final name = (body['context']['client']['clientName']) as String;
      return http.Response(
        jsonEncode({
          'playabilityStatus': {'status': 'OK'},
          'streamingData': {
            if (hls[name] == true) 'hlsManifestUrl': 'https://manifest.googlevideo.com/$name/master.m3u8',
            'adaptiveFormats': [
              {
                'itag': 251,
                'url': 'https://rr1.googlevideo.com/audio/$name?x=1',
                'mimeType': 'audio/webm; codecs="opus"',
                'contentLength': '3000000',
                'approxDurationMs': '180000',
                'bitrate': 160000,
              },
            ],
          },
        }),
        200,
      );
    }
    if (url.contains('manifest.googlevideo.com')) {
      return http.Response('#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="234",URI="https://hls.googlevideo.com/seg.m3u8"\n', 200);
    }
    if (url.contains('hls.googlevideo.com')) {
      return http.Response('#EXTM3U\n#EXTINF:5,\nhttps://hls.googlevideo.com/seg0.ts\n', 200);
    }
    if (url.contains('googlevideo.com/audio/')) {
      final name = RegExp(r'/audio/(\w+)').firstMatch(url)!.group(1)!;
      final range = RegExp(r'range=(\d+)-(\d+)').firstMatch(url);
      final start = int.parse(range!.group(1)!);
      final mode = behavior[name] ?? 'ok';
      if (mode == '403') return http.Response('forbidden', 403);
      if (mode == 'deep403' && start > 1000000) return http.Response('forbidden', 403);
      if (mode == 'slow' && start > 1000000) {
        await Future<void>.delayed(const Duration(seconds: 5));
        return http.Response('late', 200);
      }
      return http.Response.bytes(List.filled(16384, 7), 200);
    }
    return http.Response('nope', 404);
  });
}

StreamDao dao(http.Client c) => StreamDao(_Api(c), client: c);

void main() {
  group('Reproducir desde Buscar: resolución de stream', () {
    test('canción nueva: VISIONOS directo y rápido (sin HLS)', () async {
      final d = dao(fakeYoutube(behavior: {'VISIONOS': 'ok'}, hls: {'VISIONOS': true}));
      final sw = Stopwatch()..start();
      final r = await d.resolveAudio('nueva123', preferOpus: true);
      expect(r.client, 'VISIONOS');
      expect(r.isHls, isFalse);
      expect(sw.elapsedMilliseconds, lessThan(3000));
    });

    test('red lenta (rango profundo tarda) NO descarta el stream bueno de VISIONOS', () async {
      final d = dao(fakeYoutube(behavior: {'VISIONOS': 'slow', 'IOS': '403', 'ANDROID_VR': '403'}));
      final r = await d.resolveAudio('nueva123', preferOpus: true);
      expect(r.client, 'VISIONOS');
      expect(r.isHls, isFalse);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('si VISIONOS da 403 profundo pasa a otro cliente; si todos fallan, HLS', () async {
      final d = dao(fakeYoutube(
        behavior: {'VISIONOS': 'deep403', 'IOS': 'deep403', 'ANDROID_VR': '403'},
        hls: {'VISIONOS': true},
      ));
      final r = await d.resolveAudio('nueva123', preferOpus: true);
      expect(r.isHls, isTrue);
    });

    test('reintento (preferHls) intenta HLS primero y no se salta VISIONOS', () async {
      final d = dao(fakeYoutube(behavior: {'VISIONOS': 'ok'}, hls: {'VISIONOS': true}));
      final r = await d.resolveAudio('nueva123', preferOpus: true, preferHls: true);
      expect(r.isHls, isTrue);
      expect(r.client, 'VISIONOS');
    });

    test('ProbeResult: 403 = rota, timeout = lenta', () {
      expect(StreamDao.classifyProbeError(Exception('HTTP 403')), ProbeResult.forbidden);
      expect(StreamDao.classifyProbeError(TimeoutException('x')), ProbeResult.unreachable);
      expect(StreamDao.combineProbe(ProbeResult.ok, ProbeResult.unreachable), ProbeResult.slow);
      expect(StreamDao.combineProbe(ProbeResult.ok, ProbeResult.forbidden), ProbeResult.forbidden);
      expect(StreamDao.combineProbe(ProbeResult.ok, ProbeResult.ok), ProbeResult.ok);
      expect(StreamDao.combineProbe(ProbeResult.unreachable, ProbeResult.ok), ProbeResult.unreachable);
    });
  });

  group('Reproducir desde Buscar: reintento del reproductor', () {
    test('falla el directo con error de ExoPlayer: HLS primero SIN excluir VISIONOS', () {
      final plan = PlaybackRetryPolicy.plan(
        error: Exception('(0) Source error'),
        ageGate: false,
        altRetried: false,
        attemptedLocal: false,
        attemptedHls: false,
        forceHls: false,
        client: 'VISIONOS',
      )!;
      expect(plan.forceHls, isTrue);
      expect(plan.skipClients, isEmpty);
    });

    test('si googlevideo dio 403, ese cliente sí se excluye', () {
      final plan = PlaybackRetryPolicy.plan(
        error: Exception('HTTP 403'),
        ageGate: false,
        altRetried: false,
        attemptedLocal: false,
        attemptedHls: false,
        forceHls: false,
        client: 'IOS',
      )!;
      expect(plan.skipClients, {'IOS'});
    });

    test('un cortón de red o timeout también se reintenta una vez', () {
      final plan = PlaybackRetryPolicy.plan(
        error: TimeoutException('HLS'),
        ageGate: false,
        altRetried: false,
        attemptedLocal: false,
        attemptedHls: true,
        forceHls: true,
        client: 'VISIONOS',
      )!;
      expect(plan.forceHls, isFalse);
      expect(plan.skipClients, isEmpty);
    });

    test('falla HLS → directo; ya reintentado → no hay más; restricción de edad → no', () {
      final p = PlaybackRetryPolicy.plan(
        error: Exception('x'),
        ageGate: false,
        altRetried: false,
        attemptedLocal: false,
        attemptedHls: true,
        forceHls: true,
      )!;
      expect(p.forceHls, isFalse);
      expect(
        PlaybackRetryPolicy.plan(
            error: Exception('x'), ageGate: false, altRetried: true, attemptedLocal: false, attemptedHls: false, forceHls: false),
        isNull,
      );
      expect(
        PlaybackRetryPolicy.plan(
            error: Exception('x'), ageGate: true, altRetried: false, attemptedLocal: false, attemptedHls: false, forceHls: false),
        isNull,
      );
    });

    test('el aviso de error dice qué cliente y qué falló', () {
      final t = PlaybackRetryPolicy.describe(Exception('HTTP 403: cortado'), client: 'VISIONOS', hls: false);
      expect(t, contains('VISIONOS'));
      expect(t, contains('directo'));
      expect(t, contains('403'));
    });
  });
}
