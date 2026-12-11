import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:apple_ytm/dao/audio_proxy_dao.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/stream_dao.dart';
import 'package:apple_ytm/dao/ytm_dao.dart';
import 'package:apple_ytm/dto/stream_dto.dart';

void main() {
  HttpOverrides.global = null;
  test('Buscar → resolver → proxy local como ExoPlayer', () async {
    final api = InnerTubeDao();
    final ytm = YtmDao(api);
    final stream = StreamDao(api);
    stream.substituteSearch = (q) async => (await ytm.searchTracks(q));
    final proxy = AudioProxyDao(stream);
    for (final q in ['Shakira Acróstico', 'Rosalía Despechá', 'Peso Pluma Ella Baila Sola', 'Bad Bunny Monaco', 'Feid Normal']) {
      final res = await ytm.searchAll(q);
      final pools = {'songs': res.tracks, 'videos': res.videos, 'sinfiltro': res.unfilteredTracks};
      for (final e in pools.entries) {
        if (e.value.isEmpty) continue;
        final t = e.value.first;
        for (final quality in StreamQuality.values) {
          final sw = Stopwatch()..start();
          try {
            final r = await stream.resolveAudio(t.id, preferOpus: true, track: t, quality: quality);
            final ms = sw.elapsedMilliseconds;
            final uri = await proxy.register(r);
            final c = HttpClient();
            // 1) como ExoPlayer: Range abierto desde 0
            final req = await c.getUrl(uri);
            req.headers.set('Range', 'bytes=0-');
            final sw2 = Stopwatch()..start();
            final resp = await req.close();
            var got = 0;
            await for (final chunk in resp) {
              got += chunk.length;
              if (got >= 600 * 1024) break;
            }
            // 2) salto profundo (seek)
            final req2 = await c.getUrl(uri);
            final mid = r.sizeBytes > 0 ? (r.sizeBytes * 0.6).toInt() : 1500000;
            req2.headers.set('Range', 'bytes=$mid-');
            final resp2 = await req2.close();
            var got2 = 0;
            await for (final chunk in resp2) {
              got2 += chunk.length;
              if (got2 >= 300 * 1024) break;
            }
            // ignore: avoid_print
            print('[$q/${e.key}/${quality.name}] id=${t.id} ${ms}ms client=${r.client} itag=${r.itag} hls=${r.isHls} size=${r.sizeBytes} mime=${r.mimeType} -> proxy ${resp.statusCode} ${got}B en ${sw2.elapsedMilliseconds}ms; seek ${resp2.statusCode} ${got2}B');
            c.close(force: true);
          } catch (err) {
            // ignore: avoid_print
            print('[$q/${e.key}/${quality.name}] id=${t.id} FALLÓ (${sw.elapsedMilliseconds}ms): $err');
          }
        }
      }
    }
    await proxy.dispose();
  }, timeout: const Timeout(Duration(minutes: 8)));
}
