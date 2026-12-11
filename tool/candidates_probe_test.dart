import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/stream_dao.dart';
import 'package:apple_ytm/dao/ytm_dao.dart';

void main() {
  HttpOverrides.global = null;
  test('candidatos', () async {
    final api = InnerTubeDao();
    final ytm = YtmDao(api);
    final s = StreamDao(api);
    for (final q in (Platform.environment['Q'] ?? 'Mi Pollito Amarillito El Reino Infantil').split('|')) {
      final res = await ytm.searchAll(q);
      final all = [...res.tracks.take(6), ...res.videos.take(6)];
      print('=== $q');
      for (final t in all) {
        final sw = Stopwatch()..start();
        try {
          final r = await s.resolveAudio(t.id, preferOpus: true);
          print('  OK  ${t.id} "${t.title}" — ${t.artistLine} (${t.durationSeconds}s) client=${r.client} itag=${r.itag} hls=${r.isHls} ${sw.elapsedMilliseconds}ms');
        } catch (e) {
          print('  ERR ${t.id} "${t.title}" — ${t.artistLine} (${t.durationSeconds}s): $e');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
