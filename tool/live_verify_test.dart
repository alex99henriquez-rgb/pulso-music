import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:apple_ytm/dao/audio_proxy_dao.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/stream_dao.dart';
import 'package:apple_ytm/dao/ytm_dao.dart';

void main() {
  HttpOverrides.global = null;
  test('verificación en vivo', () async {
    final api = InnerTubeDao();
    final ytm = YtmDao(api);
    final s = StreamDao(api)..substituteSearch = (q) => ytm.searchTracks(q);
    final proxy = AudioProxyDao(s);
    for (final q in ['Mi Pollito Amarillito El Reino Infantil', 'Mi Pollito Amarillito El Reino Infantil La Granja de Zenón', 'La Granja de Zenón El Pollito Pío', 'Peso Pluma Ella Baila Sola', 'Bad Bunny Monaco official video', 'Shakira Acróstico']) {
      final res = await ytm.searchAll(q);
      final t = res.tracks.firstWhere((x) => x.title.toLowerCase().contains('pollito amarillito') && x.artistLine.contains('Reino'), orElse: () => res.tracks.first);
      final sw = Stopwatch()..start();
      try {
        final r = await s.resolveAudio(t.id, preferOpus: true, track: t);
        final uri = await proxy.register(r);
        final c = HttpClient();
        Future<String> read(String range, {int max = 100000000}) async {
          final rq = await c.getUrl(uri);
          rq.headers.set('Range', range);
          final rp = await rq.close();
          var n = 0;
          await for (final ch in rp) { n += ch.length; if (n >= max) break; }
          return '${rp.statusCode}/${n}B';
        }
        // como ExoPlayer: desde 0, hasta el final, y un salto al 90 %
        final full = await read('bytes=0-');
        final seek = await read('bytes=${(r.sizeBytes * 0.9).toInt()}-');
        // y la URL directa con los mismos headers (Range de cabecera)
        final g = await HttpClient().getUrl(Uri.parse(r.urlOrPath));
        r.headers.forEach(g.headers.set);
        g.headers.set('Range', 'bytes=0-65535');
        final gr = await g.close();
        var gn = 0; await for (final ch in gr) { gn += ch.length; }
        print('[$q] "${t.title}" ${t.id} → client=${r.client} itag=${r.itag} hls=${r.isHls} sustituta=${r.substituteVideoId} size=${r.sizeBytes} (${sw.elapsedMilliseconds}ms) | proxy completo=$full seek90%=$seek | directa Range 0-65535 con UA=${r.headers['User-Agent']!.substring(0, 20)}… → ${gr.statusCode}/${gn}B');
        c.close(force: true);
      } catch (e) {
        print('[$q] "${t.title}" ${t.id} FALLÓ: $e');
      }
    }
    await proxy.dispose();
  }, timeout: const Timeout(Duration(minutes: 8)));
}
