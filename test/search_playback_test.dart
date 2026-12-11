import 'dart:async';
import 'dart:convert';

import 'package:apple_ytm/controller/playback_retry_policy.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/stream_dao.dart';
import 'package:apple_ytm/dto/track_dto.dart';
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
            if (hls[name] == true)
              'hlsManifestUrl':
                  'https://manifest.googlevideo.com/$name/master.m3u8',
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
      return http.Response(
        '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="234",URI="https://hls.googlevideo.com/seg.m3u8"\n',
        200,
      );
    }
    if (url.contains('hls.googlevideo.com')) {
      return http.Response(
        '#EXTM3U\n#EXTINF:5,\nhttps://hls.googlevideo.com/seg0.ts\n',
        200,
      );
    }
    if (url.contains('googlevideo.com/audio/')) {
      final name = RegExp(r'/audio/(\w+)').firstMatch(url)!.group(1)!;
      final range = RegExp(r'range=(\d+)-(\d+)').firstMatch(url);
      final start = int.parse(range!.group(1)!);
      final mode = behavior[name] ?? 'ok';
      if (mode == '403') return http.Response('forbidden', 403);
      if (mode == 'deep403' && start > 1000000)
        return http.Response('forbidden', 403);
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
      final d = dao(
        fakeYoutube(behavior: {'VISIONOS': 'ok'}, hls: {'VISIONOS': true}),
      );
      final sw = Stopwatch()..start();
      final r = await d.resolveAudio('nueva123', preferOpus: true);
      expect(r.client, 'VISIONOS');
      expect(r.isHls, isFalse);
      expect(sw.elapsedMilliseconds, lessThan(3000));
    });

    test('red lenta (rango profundo tarda) NO descarta el stream bueno de VISIONOS', () async {
      final d = dao(
        fakeYoutube(
          behavior: {'VISIONOS': 'slow', 'IOS': '403', 'ANDROID_VR': '403'},
        ),
      );
      final r = await d.resolveAudio('nueva123', preferOpus: true);
      expect(r.client, 'VISIONOS');
      expect(r.isHls, isFalse);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test(
      'si VISIONOS da 403 profundo pasa a otro cliente; si todos fallan, HLS',
      () async {
        final d = dao(
          fakeYoutube(
            behavior: {
              'VISIONOS': 'deep403',
              'IOS': 'deep403',
              'ANDROID_VR': '403',
            },
            hls: {'VISIONOS': true},
          ),
        );
        final r = await d.resolveAudio('nueva123', preferOpus: true);
        expect(r.isHls, isTrue);
      },
    );

    test(
      'reintento (preferHls) intenta HLS primero y no se salta VISIONOS',
      () async {
        final d = dao(
          fakeYoutube(behavior: {'VISIONOS': 'ok'}, hls: {'VISIONOS': true}),
        );
        final r = await d.resolveAudio(
          'nueva123',
          preferOpus: true,
          preferHls: true,
        );
        expect(r.isHls, isTrue);
        expect(r.client, 'VISIONOS');
      },
    );

    test('ProbeResult: 403 = rota, timeout = lenta', () {
      expect(
        StreamDao.classifyProbeError(Exception('HTTP 403')),
        ProbeResult.forbidden,
      );
      expect(
        StreamDao.classifyProbeError(TimeoutException('x')),
        ProbeResult.unreachable,
      );
      expect(
        StreamDao.combineProbe(ProbeResult.ok, ProbeResult.unreachable),
        ProbeResult.slow,
      );
      expect(
        StreamDao.combineProbe(ProbeResult.ok, ProbeResult.forbidden),
        ProbeResult.forbidden,
      );
      expect(
        StreamDao.combineProbe(ProbeResult.ok, ProbeResult.ok),
        ProbeResult.ok,
      );
      expect(
        StreamDao.combineProbe(ProbeResult.unreachable, ProbeResult.ok),
        ProbeResult.unreachable,
      );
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
      // v1.0.6: tras el reintento queda UN último recurso (otra subida); luego ya no hay más.
      final last = PlaybackRetryPolicy.plan(
        error: Exception('x'),
        ageGate: false,
        altRetried: true,
        attemptedLocal: false,
        attemptedHls: false,
        forceHls: false,
      )!;
      expect(last.substitute, isTrue);
      expect(
        PlaybackRetryPolicy.plan(
          error: Exception('x'),
          ageGate: false,
          altRetried: true,
          attemptedLocal: false,
          attemptedHls: false,
          forceHls: false,
          substituteTried: true,
        ),
        isNull,
      );
      expect(
        PlaybackRetryPolicy.plan(
          error: Exception('x'),
          ageGate: true,
          altRetried: false,
          attemptedLocal: false,
          attemptedHls: false,
          forceHls: false,
        ),
        isNull,
      );
    });

    test('el aviso de error dice qué cliente y qué falló', () {
      final t = PlaybackRetryPolicy.describe(
        Exception('HTTP 403: cortado'),
        client: 'VISIONOS',
        hls: false,
      );
      expect(t, contains('VISIONOS'));
      expect(t, contains('directo'));
      expect(t, contains('403'));
    });
  });

  group(
    'v1.0.6: «Mi Pollito Amarillito» (hecho para niños) y varios candidatos',
    () {
      TrackDto tr(String id, String title, String artist, int dur) => TrackDto(
        id: id,
        title: title,
        artists: [MediaLinkDto(name: artist)],
        durationSeconds: dur,
      );

      /// Video «hecho para niños»: VISIONOS y ANDROID_VR lo rechazan, IOS corta el
      /// rango profundo con 403 (sin PO Token). Otra subida (alt) sí sirve completa.
      http.Client kidsYoutube() => MockClient((req) async {
        final url = req.url.toString();
        if (url.contains('/youtubei/v1/player')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final name = body['context']['client']['clientName'] as String;
          final vid = body['videoId'] as String;
          final kids = vid == 'KIDS';
          if (kids && name != 'IOS') {
            return http.Response(
              jsonEncode({
                'playabilityStatus': {
                  'status': 'UNPLAYABLE',
                  'reason': 'This video is not available',
                },
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 251,
                    'url': 'https://rr1.googlevideo.com/audio/$name/$vid?x=1',
                    'mimeType': 'audio/webm; codecs="opus"',
                    'contentLength': '1800000',
                    'approxDurationMs': '108000',
                    'bitrate': 160000,
                  },
                ],
              },
            }),
            200,
          );
        }
        if (url.contains('googlevideo.com/audio/')) {
          final m = RegExp(r'/audio/(\w+)/(\w+)').firstMatch(url)!;
          final start = int.parse(
            RegExp(r'range=(\d+)-').firstMatch(url)!.group(1)!,
          );
          if (m.group(2) == 'KIDS' && start > 1000000)
            return http.Response('forbidden', 403);
          return http.Response.bytes(List.filled(16384, 7), 200);
        }
        return http.Response('nope', 404);
      });

      final kidsTrack = tr(
        'KIDS',
        'Mi Pollito Amarillito',
        'El Reino Infantil',
        108,
      );

      test('sin otra subida, el original capado a ~1 min NO se acepta (no se cuelga a medio tema)', () async {
        final d = dao(kidsYoutube());
        await expectLater(
          d.resolveAudio('KIDS', preferOpus: true, track: kidsTrack),
          throwsA(isA<Exception>()),
        );
      });

      test('cae a otra subida de la misma canción (otro canal, misma duración) y devuelve audio completo', () async {
        final d = dao(kidsYoutube())
          ..substituteSearch = (q) async => [
            tr('KIDS', 'Mi Pollito Amarillito', 'El Reino Infantil', 108),
            tr('OTRA_CANCION', 'Los Pollitos Dicen', 'Alguien', 108),
            tr('ALT', 'Pollito Amarillito', 'Gallina Pintadita', 108),
          ];
        final r = await d.resolveAudio(
          'KIDS',
          preferOpus: true,
          track: kidsTrack,
        );
        expect(r.substituteVideoId, 'ALT');
        expect(r.client, 'VISIONOS');
        expect(r.urlOrPath, contains('/ALT'));
        expect(r.headers['User-Agent'], StreamDao.visionOsUa);
      });

      test(
        'una subida de otro canal con duración distinta NO sirve de sustituta',
        () {
          final subs = StreamDao.pickSubstitutes(kidsTrack, [
            tr('X', 'Pollito Amarillito', 'Gallina Pintadita', 140),
            tr('Y', 'Pollito Amarillito', 'Gallina Pintadita', 110),
            tr('Z', 'Mi Pollito Amarillito (Video)', 'El Reino Infantil', 105),
          ]);
          expect(subs.map((e) => e.id), ['Z', 'Y']); // mismo artista primero
        },
      );

      test('forceSubstitute (último recurso del reproductor) va directo a otra subida', () async {
        final d = dao(fakeYoutube(behavior: {'VISIONOS': 'ok'}))
          ..substituteSearch = (q) async => [
            tr('ALT2', 'Mi Pollito Amarillito', 'Otro Canal', 108),
          ];
        final r = await d.resolveAudio(
          'nueva123',
          preferOpus: true,
          track: tr(
            'nueva123',
            'Mi Pollito Amarillito',
            'El Reino Infantil',
            108,
          ),
          forceSubstitute: true,
        );
        expect(r.substituteVideoId, 'ALT2');
      });

      test('cadena del reproductor: directo → HLS → otra subida → error', () {
        RetryPlan? step({
          required bool alt,
          bool hls = false,
          bool subTried = false,
          bool wasHls = false,
        }) => PlaybackRetryPolicy.plan(
          error: Exception('(0) Source error'),
          ageGate: false,
          altRetried: alt,
          attemptedLocal: false,
          attemptedHls: wasHls,
          forceHls: hls,
          client: 'IOS',
          substituteTried: subTried,
        );
        final p1 = step(alt: false)!; // falló el directo OPUS HQ → HLS
        expect(p1.forceHls, isTrue);
        expect(p1.substitute, isFalse);
        final p2 = step(
          alt: true,
          hls: true,
          wasHls: true,
        )!; // falló también HLS → otra subida
        expect(p2.substitute, isTrue);
        expect(
          step(alt: true, subTried: true),
          isNull,
        ); // ya no queda nada: recién ahí el aviso
      });
    },
  );
}
