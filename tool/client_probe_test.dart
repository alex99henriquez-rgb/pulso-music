import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:apple_ytm/dao/audio_proxy_dao.dart';
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/stream_dao.dart';

void main() {
  HttpOverrides.global = null;
  test('clientes', () async {
    final s = StreamDao(InnerTubeDao());
    final proxy = AudioProxyDao(s);
    for (final skip in [<String>{}, {'VISIONOS'}, {'VISIONOS', 'IOS'}]) {
      for (final id in ['XM2pMIf6vMQ', 'wPie3dXaaTc']) {
        try {
          final r = await s.resolveAudio(id, preferOpus: true, skipClients: skip);
          final u = await proxy.register(r);
          final c = HttpClient();
          var n = 0;
          Object? err;
          try {
            final resp = await (await c.getUrl(u)).close();
            await for (final b in resp) { n += b.length; }
          } catch (e) { err = e; }
          var seek = -1;
          try {
            final rq = await c.getUrl(u);
            rq.headers.set('Range', 'bytes=1500000-2000000');
            final resp = await rq.close();
            seek = 0;
            await for (final b in resp) { seek += b.length; }
          } catch (_) {}
          c.close();
          // ignore: avoid_print
          print('skip=$skip $id ${r.client} itag=${r.itag} hls=${r.isHls} $n/${r.sizeBytes} seek=$seek ${err == null ? "ok" : "FALLO ${AudioProxyDao.lastError}"}');
          AudioProxyDao.lastError = null;
        } catch (e) {
          // ignore: avoid_print
          print('skip=$skip $id resolve error $e');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
