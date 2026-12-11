import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:apple_ytm/dao/innertube_dao.dart';
import 'package:apple_ytm/dao/ytm_dao.dart';

const clients = <Map<String, Object>>[
  {'name': 'VISIONOS', 'id': '101', 'v': '1.02', 'ua': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15', 'extra': {'deviceMake': 'Apple', 'deviceModel': 'RealityDevice17,1', 'osName': 'visionOS', 'osVersion': '26.5.23O471'}},
  {'name': 'IOS', 'id': '5', 'v': '20.10.4', 'ua': 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)', 'extra': {'deviceMake': 'Apple', 'deviceModel': 'iPhone16,2', 'osName': 'iPhone', 'osVersion': '18.3.2.22D82'}},
  {'name': 'ANDROID_VR', 'id': '28', 'v': '1.62.27', 'ua': 'com.google.android.apps.youtube.vr.oculus/1.62.27 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip', 'extra': {'deviceMake': 'Oculus', 'deviceModel': 'Quest 3', 'androidSdkVersion': 32, 'osName': 'Android', 'osVersion': '12L'}},
  {'name': 'ANDROID_MUSIC', 'id': '21', 'v': '7.27.52', 'ua': 'com.google.android.apps.youtube.music/7.27.52 (Linux; U; Android 14; es_US) gzip', 'extra': {'androidSdkVersion': 34, 'osName': 'Android', 'osVersion': '14'}},
  {'name': 'TVHTML5_SIMPLY_EMBEDDED_PLAYER', 'id': '85', 'v': '2.0', 'ua': 'Mozilla/5.0 (PlayStation; PlayStation 4/12.00) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.4 Safari/605.1.15', 'extra': {}},
  {'name': 'WEB_REMIX', 'id': '67', 'v': '1.20250310.01.00', 'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36', 'extra': {}},
  {'name': 'ANDROID', 'id': '3', 'v': '20.10.38', 'ua': 'com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip', 'extra': {'androidSdkVersion': 34, 'osName': 'Android', 'osVersion': '14'}},
  {'name': 'IOS_MUSIC', 'id': '26', 'v': '7.24.2', 'ua': 'com.google.ios.youtubemusic/7.24.2 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)', 'extra': {'deviceMake': 'Apple', 'deviceModel': 'iPhone16,2', 'osName': 'iPhone', 'osVersion': '18.3.2.22D82'}},
  {'name': 'ANDROID_CREATOR', 'id': '14', 'v': '23.47.101', 'ua': 'com.google.android.apps.youtube.creator/23.47.101 (Linux; U; Android 14) gzip', 'extra': {'androidSdkVersion': 34, 'osName': 'Android', 'osVersion': '14'}},
  {'name': 'WEB_EMBEDDED_PLAYER', 'id': '56', 'v': '1.20250310.01.00', 'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36', 'extra': {}},
  {'name': 'WEB_CREATOR', 'id': '62', 'v': '1.20250310.01.00', 'ua': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36', 'extra': {}},
  {'name': 'TVHTML5', 'id': '7', 'v': '7.20250312.16.00', 'ua': 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version', 'extra': {}},
  {'name': 'ANDROID_UNPLUGGED', 'id': '29', 'v': '8.49.0', 'ua': 'com.google.android.apps.youtube.unplugged/8.49.0 (Linux; U; Android 14) gzip', 'extra': {'androidSdkVersion': 34, 'osName': 'Android', 'osVersion': '14'}},
  {'name': 'MWEB', 'id': '2', 'v': '2.20250310.01.00', 'ua': 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1', 'extra': {}},
];

void main() {
  HttpOverrides.global = null;
  test('probe multi cliente', () async {
    final api = InnerTubeDao();
    final ytm = YtmDao(api);
    final h = http.Client();
    final vd = await api.getVisitorData();
    final queries = (Platform.environment['Q'] ?? 'Mi Pollito Amarillito El Reino Infantil|La Granja de Zenón El Pollito Pio|Peso Pluma Ella Baila Sola|Shakira Acróstico official video').split('|');
    for (final q in queries) {
      final res = await ytm.searchAll(q);
      final pools = {'songs': res.tracks, 'videos': res.videos};
      for (final e in pools.entries) {
        if (e.value.isEmpty) continue;
        for (final t in (Platform.environment['VID'] != null ? e.value.where((x) => x.id == Platform.environment['VID']).toList() : e.value.take(int.parse(Platform.environment['N'] ?? '1')))) {
        print('\n=== "$q" [${e.key}] ${t.id} "${t.title}" — ${t.artistLine} dur=${t.durationSeconds}');
        for (final c in clients) {
          final body = {
            'context': {'client': {'clientName': c['name'], 'clientVersion': c['v'], ...Map<String, Object>.from(c['extra'] as Map), 'userAgent': c['ua'], 'hl': 'en', 'gl': 'US', 'visitorData': vd}},
            'videoId': t.id, 'contentCheckOk': true, 'racyCheckOk': true,
          };
          try {
            final r = await h.post(Uri.parse('https://www.youtube.com/youtubei/v1/player?prettyPrint=false'), headers: {'User-Agent': c['ua'] as String, 'X-YouTube-Client-Name': c['id'] as String, 'X-YouTube-Client-Version': c['v'] as String, 'X-Goog-Visitor-Id': vd, 'Origin': 'https://www.youtube.com', 'Content-Type': 'application/json'}, body: jsonEncode(body)).timeout(const Duration(seconds: 12));
            final j = jsonDecode(r.body) as Map<String, dynamic>;
            final ps = j['playabilityStatus'] as Map<String, dynamic>?;
            final fmts = ((j['streamingData']?['adaptiveFormats'] as List?) ?? const []).whereType<Map>().where((f) => '${f['mimeType']}'.startsWith('audio/')).toList();
            final withUrl = fmts.where((f) => f['url'] != null).toList();
            final vdet = j['videoDetails'] as Map?;
            print('  [${c['name']}] http=${r.statusCode} status=${ps?['status']} reason=${ps?['reason']} madeForKids=${j['microformat']?['playerMicroformatRenderer']?['isFamilySafe']} audioFmts=${fmts.map((f) => f['itag']).toList()} conUrl=${withUrl.length} hls=${j['streamingData']?['hlsManifestUrl'] != null} kids=${vdet?['isKids'] ?? ''}');
            for (final f in withUrl.take(3)) {
              final url = f['url'] as String;
              final out = StringBuffer('     itag=${f['itag']} ${f['mimeType']} size=${f['contentLength']}: ');
              // 1) Range header como ExoPlayer, con UA del cliente
              try {
                final g = await h.get(Uri.parse(url), headers: {'User-Agent': c['ua'] as String, 'Range': 'bytes=0-65535'}).timeout(const Duration(seconds: 8));
                out.write('Range+UA=${g.statusCode}/${g.bodyBytes.length}B ct=${g.headers['content-type']} ');
              } catch (err) { out.write('Range+UA=ERR($err) '); }
              // 2) sin UA propio (default dart)
              try {
                final g = await h.get(Uri.parse(url), headers: {'Range': 'bytes=0-65535'}).timeout(const Duration(seconds: 8));
                out.write('Range sinUA=${g.statusCode}/${g.bodyBytes.length}B ');
              } catch (err) { out.write('sinUA=ERR '); }
              // 3) rangos profundos (&range=)
              final size = int.tryParse('${f['contentLength']}') ?? 0;
              for (final deep in [if (size > 1300000) 1300000, if (size > 40000) size - 20000]) {
                try {
                  final g = await h.get(Uri.parse('$url&range=$deep-${deep + 16383}'), headers: {'User-Agent': c['ua'] as String}).timeout(const Duration(seconds: 8));
                  out.write('deep@$deep=${g.statusCode} ');
                } catch (err) { out.write('deep=ERR '); }
              }
              print(out);
            }
          } catch (err) { print('  [${c['name']}] ERR $err'); }
        }
      }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
