// PRUEBA REAL DE RED (no corre en CI). Uso:
//   flutter test tool/stream_probe_test.dart
// Con el mismo flujo de la app (StreamDao → AudioProxyDao / DownloadDao):
//  1. reproducción: descarga completa por el proxy local (HTTP 200) y seek
//     real con `Range: bytes=500000-1000000` (HTTP 206, 500001 bytes);
//  2. descarga: DownloadDao.fetchAudio baja el archivo completo sin 403;
//  3. respaldo HLS: DownloadDao.downloadHls baja todos los segmentos;
//  4. todo SIN cuenta y CON una sesión de cuenta puesta (que /player ignora).
// Guarda la URL resuelta en /tmp/pulso_stream_urls.txt para probarla con curl.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:apple_ytm/dao/audio_proxy_dao.dart';
import 'package:apple_ytm/dao/download_dao.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/lyrics_dao.dart';
import 'package:apple_ytm/dao/stream_dao.dart';
import 'package:apple_ytm/dao/ytm_dao.dart';

Future<(int, int, String?)> _get(Uri u, {String? range}) async {
  final c = HttpClient();
  final req = await c.getUrl(u);
  if (range != null) req.headers.set('Range', range);
  final resp = await req.close();
  var n = 0;
  await for (final b in resp) {
    n += b.length;
  }
  c.close();
  return (resp.statusCode, n, resp.headers.value('content-range'));
}

void main() {
  HttpOverrides.global = null;
  final urls = File('/tmp/pulso_stream_urls.txt')..writeAsStringSync('');
  final queries = [
    'Mi Versión De Ti DAAZ',
    'Adiós Don Omar',
    'La peor adicción Green A',
  ];
  for (final signed in [false, true]) {
    for (final q in queries) {
      test('${signed ? "CON" : "SIN"} cuenta · $q', () async {
        final api = InnerTubeDao();
        if (signed) {
          api.setSession(
            cookie: 'SAPISID=probe; __Secure-3PAPISID=probe; SID=probe',
          );
        }
        final ytm = YtmDao(InnerTubeDao());
        final stream = StreamDao(api);
        final proxy = AudioProxyDao(stream);
        final dl = DownloadDao(stream, LyricsDao(ytm));
        final t = (await ytm.searchTracks(q)).first;

        // 1. Reproducción (preferOpus como el reproductor).
        final r = await stream.resolveAudio(t.id, preferOpus: true, track: t);
        urls.writeAsStringSync(
          '${t.id}\t${r.headers['User-Agent']}\t${r.sizeBytes}\t${r.urlOrPath}\n',
          mode: FileMode.append,
        );
        if (r.isHls) {
          // Respaldo HLS (ExoPlayer lo reproduce directo, con seek por segmentos).
          // ignore: avoid_print
          print(
            '${t.id} ${t.title} · ${r.client} HLS (progresivo no pasó la prueba profunda)',
          );
          expect(await stream.probeHls(r), isTrue);
        } else {
          final url = await proxy.register(
            r,
            refresh: () => stream.resolveAudio(t.id, preferOpus: true),
          );
          final full = await _get(url);
          final seek = await _get(url, range: 'bytes=500000-1000000');
          // ignore: avoid_print
          print(
            '${t.id} ${t.title} · ${r.client} itag ${r.itag}: completo HTTP ${full.$1} '
            '${full.$2}/${r.sizeBytes} · seek HTTP ${seek.$1} ${seek.$2} B (${seek.$3})',
          );
          expect(full.$1, 200);
          expect(full.$2, r.sizeBytes);
          expect(full.$2, greaterThan(1000000));
          expect(seek.$1, 206);
          expect(seek.$2, 500001);
        }

        // 2. Descarga como DownloadDao.
        final (ds, bytes) = await dl.fetchAudio(t);
        // ignore: avoid_print
        print(
          '  descarga: ${ds.client} itag ${ds.itag} ${bytes.length}/${ds.sizeBytes} bytes',
        );
        expect(bytes.length, greaterThan(1000000));
        if (!ds.isHls) expect(bytes.length, ds.sizeBytes);

        // 3. Respaldo HLS.
        final h = await stream.resolveAudio(t.id, preferHls: true);
        if (h.isHls) {
          final hb = await dl.downloadHls(h);
          // ignore: avoid_print
          print(
            '  HLS: ${hb.length} bytes, ADTS=${hb[0] == 0xFF && (hb[1] & 0xF6) == 0xF0}',
          );
          expect(hb.length, greaterThan(1000000));
          expect(hb[0], 0xFF);
        }
        await proxy.dispose();
      }, timeout: const Timeout(Duration(minutes: 4)));
    }
  }
}
