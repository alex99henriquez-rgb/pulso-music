import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/stream_dao.dart';
import 'package:apple_ytm/dao/ytm_dao.dart';

void main() {
  HttpOverrides.global = null;
  test('Almas Gemelas', () async {
    final ytm = YtmDao(InnerTubeDao());
    final stream = StreamDao(InnerTubeDao());
    final found = await ytm.searchTracks('Almas Gemelas El Trono de Mx');
    for (final t in found.take(3)) {
      // ignore: avoid_print
      print('cand ${t.id} ${t.title} · ${t.artistLine} · ${t.durationSeconds}s');
    }
    final t = found.first;
    final sw = Stopwatch()..start();
    final r = await stream.resolveAudio(t.id, preferOpus: true, track: t);
    // ignore: avoid_print
    print('RESUELTO ${t.id} client=${r.client} itag=${r.itag} hls=${r.isHls} size=${r.sizeBytes} en ${sw.elapsedMilliseconds} ms');
    File('/tmp/almas.txt').writeAsStringSync('${r.urlOrPath}\n${r.headers['User-Agent']}\n${r.isHls}\n');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
