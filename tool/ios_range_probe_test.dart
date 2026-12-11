import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:apple_ytm/dao/innertube_dao.dart';

void main() {
  HttpOverrides.global = null;
  test('rangos IOS', () async {
    final api = InnerTubeDao();
    final h = http.Client();
    final vd = await api.getVisitorData();
    const ua = 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
    for (final id in (Platform.environment['IDS'] ?? 'E9PO7TaCA_g').split(',')) {
      final body = {'context': {'client': {'clientName': 'IOS', 'clientVersion': '20.10.4', 'deviceMake': 'Apple', 'deviceModel': 'iPhone16,2', 'osName': 'iPhone', 'osVersion': '18.3.2.22D82', 'userAgent': ua, 'hl': 'en', 'gl': 'US', 'visitorData': vd}}, 'videoId': id, 'contentCheckOk': true, 'racyCheckOk': true};
      final r = await h.post(Uri.parse('https://www.youtube.com/youtubei/v1/player?prettyPrint=false'), headers: {'User-Agent': ua, 'X-YouTube-Client-Name': '5', 'X-YouTube-Client-Version': '20.10.4', 'X-Goog-Visitor-Id': vd, 'Origin': 'https://www.youtube.com', 'Content-Type': 'application/json'}, body: jsonEncode(body));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      print('== $id status=${j['playabilityStatus']?['status']}');
      final fm = ((j['streamingData']?['adaptiveFormats'] as List?) ?? []).whereType<Map>().where((f) => f['url'] != null && '${f['mimeType']}'.startsWith('audio/'));
      for (final f in fm) {
        final url = f['url'] as String; final size = int.parse('${f['contentLength']}');
        Future<String> t(String label, String u, Map<String, String> hd) async {
          try {
            final req = http.Request('GET', Uri.parse(u))..headers.addAll(hd);
            final resp = await h.send(req).timeout(const Duration(seconds: 10));
            var n = 0;
            await for (final c in resp.stream) { n += c.length; if (n > 3000000) break; }
            return '$label=${resp.statusCode}/${n}B';
          } catch (e) { return '$label=ERR'; }
        }
        final offs = [0, 100000, 300000, 500000, 600000, 640000, 700000, 900000, 1000000, 1048576, 1100000, 1300000, 1500000];
        final out = <String>[];
        for (final o in offs) {
          if (o + 16384 > size) continue;
          out.add(await t('@$o', '$url&range=$o-${o + 16383}', {'User-Agent': ua}));
        }
        print('  itag=${f['itag']} size=$size ${out.join(' ')}');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
