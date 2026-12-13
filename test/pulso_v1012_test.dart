import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:apple_ytm/app/app_version.dart';
import 'package:apple_ytm/dao/android_auto_tree.dart';
import 'package:apple_ytm/dao/apolo_audio_handler.dart';
import 'package:apple_ytm/dao/auto_search.dart';
import 'package:apple_ytm/dao/dj_sets.dart';
import 'package:apple_ytm/dao/listening_context.dart';
import 'package:apple_ytm/dao/music_styles.dart';
import 'package:apple_ytm/dao/taste_dao.dart';
import 'package:apple_ytm/dao/update_dao.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:audio_service/audio_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

int _n = 0;
TrackDto tr(String title, String artist, {String? id}) => TrackDto(
  id: id ?? 'v12_${_n++}',
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
  thumbs: [ThumbDto(url: 'https://img.example/x.jpg', width: 226, height: 226)],
);

List<TrackDto> many(String artist, int n, {String prefix = 'Tema'}) => [
  for (var i = 0; i < n; i++) tr('$prefix $artist $i', artist),
];

DjFilters filters() => DjFilters(
  isBlocked: (_) => false,
  trackScore: (_) => 0,
  energy: (_) => 0.5,
);

/// Artistas personales de Alex: nunca deben aparecer a otro usuario.
const alexArtists = ['green a', 'solitario', 'coy sifuentes'];

bool hasAlexArtist(Iterable<TrackDto> ts) => ts.any(
  (t) =>
      t.artists.any((a) => alexArtists.contains(a.name.trim().toLowerCase())),
);

Map<String, dynamic> release({
  String tag = 'v1.0.12',
  int? code = 23,
  List<Map<String, dynamic>>? assets,
  bool draft = false,
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': false,
  'body':
      'Notas de la versión\n\n' + (code == null ? '' : 'versionCode: $code'),
  'assets':
      assets ??
      [
        {
          'name': 'Pulso-Music-v1.0.12.apk.sha256',
          'browser_download_url': 'https://x/Pulso-Music-v1.0.12.apk.sha256',
          'size': 99,
        },
        {
          'name': 'Pulso-Music-v1.0.12.apk',
          'browser_download_url': 'https://x/Pulso-Music-v1.0.12.apk',
          'size': 1234567,
        },
      ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    StyleVetoes.I = StyleVetoes();
    ContextSkips.I.clear();
    ListeningContext.clear();
  });

  // ------------------------------------------------------------------ 1
  group('Versión real y comparación semver', () {
    test('la versión compilada coincide con pubspec.yaml (nunca 1.0.0)', () {
      final pub = File('pubspec.yaml').readAsStringSync();
      final m = RegExp(
        r'^version:\s*(\S+)\+(\d+)',
        multiLine: true,
      ).firstMatch(pub)!;
      expect(kPulsoVersion, m.group(1));
      expect(kPulsoVersionCode, int.parse(m.group(2)!));
      expect(kPulsoVersion, isNot('1.0.0'));
      // Sin respuesta de Android se usa la versión compilada.
      expect(UpdateDao.currentVersion, kPulsoVersion);
      expect(UpdateDao.currentVersionCode, kPulsoVersionCode);
    });

    test('comparación numérica, no alfabética', () {
      expect(UpdateLogic.compareSemver('1.0.10', '1.0.9'), greaterThan(0));
      expect(UpdateLogic.compareSemver('1.0.12', '1.0.11'), greaterThan(0));
      expect(UpdateLogic.compareSemver('v1.0.12', '1.0.12+23'), 0);
      expect(UpdateLogic.compareSemver('1.0.9', '1.0.10'), lessThan(0));
      expect(UpdateLogic.compareSemver('2.0.0', '1.9.99'), greaterThan(0));
    });

    test('isNewer: versionCode manda; misma versión no dispara', () {
      bool n(String rv, int rc, String iv, int ic) => UpdateLogic.isNewer(
        remoteVersion: rv,
        remoteCode: rc,
        installedVersion: iv,
        installedCode: ic,
      );
      expect(n('1.0.10', 21, '1.0.9', 20), isTrue);
      expect(n('1.0.12', 23, '1.0.11', 22), isTrue);
      expect(n('1.0.12', 23, '1.0.12', 23), isFalse);
      expect(n('1.0.11', 22, '1.0.12', 23), isFalse);
      // Sin versionCode en la release: semver.
      expect(n('1.0.12', 0, '1.0.11', 22), isTrue);
      expect(n('1.0.12', 0, '1.0.12', 23), isFalse);
    });

    test('el bug viejo: instalada «1.0.0»/código 0 veía TODO como nuevo', () {
      // Con la versión real ya no pasa.
      expect(
        UpdateLogic.parseRelease(
          release(),
          installedVersion: '1.0.12',
          installedCode: 23,
        ),
        isNull,
      );
      expect(
        UpdateLogic.parseRelease(
          release(tag: 'v1.0.11', code: 22),
          installedVersion: '1.0.12',
          installedCode: 23,
        ),
        isNull,
      );
    });
  });

  // ------------------------------------------------------------------ 2
  group('Actualizador: release, asset .apk, verificación y limpieza', () {
    test('elige el .apk (no el .apk.sha256) y su .sha256', () {
      final p = UpdateLogic.parseRelease(
        release(),
        installedVersion: '1.0.11',
        installedCode: 22,
      )!;
      expect(p.info.version, '1.0.12');
      expect(p.info.versionCode, 23);
      expect(p.info.downloadUrl, endsWith('Pulso-Music-v1.0.12.apk'));
      expect(p.info.sizeBytes, 1234567);
      expect(p.shaUrl, endsWith('Pulso-Music-v1.0.12.apk.sha256'));
      expect(p.info.releaseNotes, isNot(contains('versionCode')));
    });

    test('digest de GitHub evita bajar el .sha256', () {
      final sha = 'a' * 64;
      final p = UpdateLogic.parseRelease(
        release(
          assets: [
            {
              'name': 'otro.apk',
              'browser_download_url': 'https://x/otro.apk',
              'size': 10,
            },
            {
              'name': 'Pulso-Music-v1.0.12.apk',
              'browser_download_url': 'https://x/p.apk',
              'size': 10,
              'digest': 'sha256:$sha',
            },
          ],
        ),
        installedVersion: '1.0.11',
        installedCode: 22,
      )!;
      expect(p.info.downloadUrl, 'https://x/p.apk');
      expect(p.info.sha256, sha);
      expect(p.shaUrl, isNull);
    });

    test('borrador o sin APK no se ofrece', () {
      expect(
        UpdateLogic.parseRelease(
          release(draft: true),
          installedVersion: '1.0.0',
          installedCode: 1,
        ),
        isNull,
      );
      expect(
        UpdateLogic.parseRelease(
          release(assets: []),
          installedVersion: '1.0.0',
          installedCode: 1,
        ),
        isNull,
      );
      expect(UpdateLogic.parseShaFile('${'b' * 64}  Pulso.apk\n'), 'b' * 64);
      expect(UpdateLogic.parseShaFile('nada'), '');
    });

    test('checkForUpdate con un cliente HTTP falso', () async {
      UpdateDao.debugSetInstalled('1.0.11', 22);
      final sha = 'c' * 64;
      final client = MockClient((req) async {
        if (req.url.path.endsWith('.sha256')) {
          return http.Response('$sha  Pulso-Music-v1.0.12.apk', 200);
        }
        return http.Response(jsonEncode(release()), 200);
      });
      final info = await UpdateDao.checkForUpdate(
        client: client,
        isAndroid: true,
      );
      expect(info, isNotNull);
      expect(info!.version, '1.0.12');
      expect(info.sha256, sha);
      UpdateDao.debugSetInstalled('1.0.12', 23);
      expect(
        await UpdateDao.checkForUpdate(client: client, isAndroid: true),
        isNull,
      );
      UpdateDao.debugSetInstalled(kPulsoVersion, kPulsoVersionCode);
    });

    test('verificación: SHA-256, tamaño exacto y cabecera ZIP', () async {
      final dir = await Directory.systemTemp.createTemp('pulso_upd');
      final bytes = [0x50, 0x4B, ...List.filled(4000, 7)];
      final f = File('${dir.path}/pulso-music-1.0.12.apk')
        ..writeAsBytesSync(bytes);
      AppUpdateInfo info(String sha, int size) => AppUpdateInfo(
        version: '1.0.12',
        versionCode: 23,
        releaseNotes: '',
        downloadUrl: '',
        sha256: sha,
        sizeBytes: size,
        mandatory: false,
      );
      final good = sha256.convert(bytes).toString();
      expect(await UpdateDao.verifyApk(f, info(good, bytes.length)), isTrue);
      expect(
        await UpdateDao.verifyApk(f, info('d' * 64, bytes.length)),
        isFalse,
      );
      expect(await UpdateDao.verifyApk(f, info(good, 10)), isFalse);
      expect(await UpdateDao.verifyApk(f, info('', bytes.length)), isTrue);
      final bad = File('${dir.path}/x.apk')
        ..writeAsBytesSync(List.filled(4000, 1));
      expect(await UpdateDao.verifyApk(bad, info('', 0)), isFalse);
      await dir.delete(recursive: true);
    });

    test('limpia APKs viejos y conserva el de la versión nueva', () async {
      final dir = await Directory.systemTemp.createTemp('pulso_clean');
      for (final n in [
        'pulso-music-1.0.10.apk',
        'pulso-music-1.0.11.apk',
        'pulso-music-1.0.12.apk',
        'pulso-music-1.0.13.apk',
        'pulso-music-1.0.13.apk.part',
        'raro.apk',
        'notas.txt',
      ]) {
        File('${dir.path}/$n').writeAsStringSync('x');
      }
      // Ya se instaló la 1.0.12 → fuera 1.0.10–1.0.12 y lo irreconocible.
      final removed = await UpdateDao.cleanupDir(
        dir,
        installedVersion: '1.0.12',
      );
      expect(removed, 4);
      final left = dir.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(left, {
        'pulso-music-1.0.13.apk',
        'pulso-music-1.0.13.apk.part',
        'notas.txt',
      });
      // Bajando la 1.0.14: la 1.0.13 sobra.
      await UpdateDao.cleanupDir(
        dir,
        installedVersion: '1.0.12',
        keepVersion: '1.0.14',
      );
      expect(dir.listSync().map((e) => e.uri.pathSegments.last).toSet(), {
        'notas.txt',
      });
      await dir.delete(recursive: true);
    });

    test('descarga automática: Wi-Fi por defecto, datos solo avisa', () {
      bool go({
        bool auto = true,
        bool wifi = true,
        bool conn = true,
        bool metered = false,
        bool mand = false,
      }) => UpdateLogic.shouldAutoDownload(
        autoDownload: auto,
        wifiOnly: wifi,
        connected: conn,
        metered: metered,
        mandatory: mand,
      );
      expect(const UpdatePrefs().autoDownload, isTrue);
      expect(const UpdatePrefs().wifiOnly, isTrue);
      expect(go(), isTrue);
      expect(go(metered: true), isFalse);
      expect(go(metered: true, wifi: false), isTrue);
      expect(go(auto: false), isFalse);
      expect(go(conn: false), isFalse);
      expect(go(auto: false, metered: true, mand: true), isTrue);
    });
  });

  // ------------------------------------------------------------------ 3
  group('Gustos 100% por usuario (sin sesgo a los artistas de Alex)', () {
    List<StyleSample> listen(List<TrackDto> ts) => [
      for (final t in ts) StyleSample(t, 3),
    ];

    final users = <String, (List<TrackDto>, String)>{
      'rock/pop': (
        [
          ...many('Soda Stereo', 4),
          ...many('Coldplay', 4),
          ...many('Caifanes', 3),
          ...many('Morat', 3),
          ...many('Reik', 3),
        ],
        'rock',
      ),
      'regional': (
        [
          ...many('Peso Pluma', 4),
          ...many('Grupo Frontera', 4),
          ...many('Carin Leon', 4),
          ...many('Calibre 50', 3),
        ],
        'regional',
      ),
      'reggaetón': (
        [
          ...many('Bad Bunny', 5),
          ...many('Karol G', 4),
          ...many('Feid', 4),
          ...many('Myke Towers', 3),
        ],
        'urbano',
      ),
      'salsa': (
        [
          ...many('Marc Anthony', 4),
          ...many('Grupo Niche', 4),
          ...many('Hector Lavoe', 3),
          ...many('Juan Luis Guerra', 3),
        ],
        'tropical',
      ),
    };

    for (final e in users.entries) {
      test('usuario ${e.key}: su estilo, su DJ y sus búsquedas', () {
        final (history, expected) = e.value;
        final c = StyleClusters.build(listen(history));
        expect(c.clusters, isNotEmpty);
        expect(c.clusters.first.style.id, expected);
        expect(c.clusters.any((x) => x.style.id == 'rap'), isFalse);

        final top = c.clusters.first;
        final pools = DjPools(
          favorites: history,
          clusters: c.clusters,
          learnedStyles: c.learned,
        );
        for (var seed = 1; seed < 25; seed++) {
          for (final req in [
            DjRequest(DjKind.style, styleId: top.style.id),
            const DjRequest(DjKind.favorites),
          ]) {
            final s = DjSetEngine.build(
              req,
              pools,
              filters: filters(),
              seed: seed,
            );
            expect(s, isNotNull);
            expect(hasAlexArtist(s!.plainTracks), isFalse);
            final ids = history.map((t) => t.id).toSet();
            for (final t in s.plainTracks) {
              expect(ids, contains(t.id), reason: 'solo música del usuario');
            }
          }
        }

        final qs = MusicStyles.sessionQueries(
          top.style,
          userArtists: top.artists,
          rng: Random(3),
        );
        expect(qs.length, 3);
        // Primero los artistas del propio usuario.
        expect(top.artists, contains(qs.first));
        expect(top.artists, contains(qs[1]));
        for (final q in qs) {
          for (final a in alexArtists) {
            expect(q.toLowerCase(), isNot(contains(a)));
          }
        }
      });
    }

    test('escucha cercana aprende cualquier género (no solo rap)', () {
      // Artistas de nicho sin estilo conocido entre referentes del usuario.
      final seq = <TrackDto>[];
      for (var i = 0; i < 4; i++) {
        seq
          ..add(tr('Corrido $i', 'Peso Pluma'))
          ..add(tr('Nuevo $i', 'Los Del Rancho Chico'))
          ..add(tr('Sierreño $i', 'Junior H'))
          ..add(tr('Salsa $i', 'Grupo Niche'))
          ..add(tr('Son $i', 'La Orquesta Del Barrio'))
          ..add(tr('Salsa B $i', 'Marc Anthony'));
      }
      final c = StyleClusters.build(listen(seq));
      expect(c.learned['los del rancho chico'], 'regional');
      expect(c.learned['la orquesta del barrio'], 'tropical');
    });

    test(
      'Rap conciencia: respaldo variado; primero los raperos del usuario',
      () {
        final generic = <String>{};
        for (var s = 0; s < 60; s++) {
          final qs = MusicStyles.sessionQueries(
            MusicStyles.rap,
            rng: Random(s),
          );
          generic.addAll(qs);
          for (final q in qs) {
            for (final a in alexArtists) {
              expect(q.toLowerCase(), isNot(contains(a)));
            }
          }
        }
        expect(generic.length, greaterThanOrEqualTo(10));
        final mine = MusicStyles.sessionQueries(
          MusicStyles.rap,
          userArtists: const ['Akapellah', 'Residente', 'Akapellah'],
          rng: Random(1),
        );
        expect(mine.take(2).toSet(), {'Akapellah', 'Residente'});
        for (final a in alexArtists) {
          expect(
            MusicStyles.rap.allQueries.join(' ').toLowerCase(),
            isNot(contains(a)),
          );
        }
      },
    );

    test('todos los estilos tienen búsquedas variadas y equilibradas', () {
      expect(
        MusicStyles.all.map((s) => s.id),
        containsAll([
          'rap',
          'regional',
          'urbano',
          'romantico',
          'rock',
          'electronica',
          'chill',
          'tropical',
        ]),
      );
      for (final s in MusicStyles.all) {
        expect(s.allQueries.length, greaterThanOrEqualTo(8), reason: s.id);
        expect(s.artists.length, greaterThanOrEqualTo(7), reason: s.id);
      }
    });

    test('todos los géneros del onboarding siembran un estilo', () {
      for (final g in TasteDao.genres) {
        expect(MusicStyles.fromPickerGenre(g.id), isNotNull, reason: g.id);
        expect(MusicStyles.byId(MusicStyles.fromPickerGenre(g.id)!), isNotNull);
      }
      expect(MusicStyles.fromPickerGenre('cumbia'), 'tropical');
      expect(MusicStyles.fromPickerGenre('rock_es'), 'rock');
    });
  });

  // ------------------------------------------------------------------ 4
  group('Android Auto: lupa y dictado', () {
    test(
      'biblioteca primero, luego YouTube Music, sin repetidos ni vetados',
      () async {
        final mine = tr('Hotel California', 'Eagles', id: 'local1');
        final other = tr('Otra cosa', 'Nadie', id: 'local2');
        final banned = tr('Hotel California (Live)', 'Eagles', id: 'ban');
        final online = [
          tr('Hotel California', 'Eagles', id: 'yt_dup'),
          banned,
          tr('Hotel California - Remaster', 'Eagles', id: 'yt2'),
          TrackDto(id: 'vid', title: 'Hotel California video', video: true),
        ];
        final r = await AutoSearch.resolve(
          'pon hotel california en pulso music',
          local: [other, mine],
          online: (q) async {
            expect(q.toLowerCase(), contains('hotel california'));
            return online;
          },
          isExcluded: (t) => t.id == 'ban',
        );
        expect(r.first.id, 'local1');
        expect(r.map((t) => t.id), isNot(contains('yt_dup')));
        expect(r.map((t) => t.id), isNot(contains('ban')));
        expect(r.map((t) => t.id), isNot(contains('vid')));
        expect(r.map((t) => t.id), contains('yt2'));
        expect(r.map((t) => t.id), isNot(contains('local2')));
      },
    );

    test('sin internet (o lento) igual responde con lo local', () async {
      final r = await AutoSearch.resolve(
        'Bad Bunny',
        local: [tr('Tití me preguntó', 'Bad Bunny', id: 'l')],
        online: (q) => Completer<List<TrackDto>>().future,
        onlineTimeout: const Duration(milliseconds: 50),
      );
      expect(r.map((t) => t.id), ['l']);
      expect(await AutoSearch.resolve('   ', local: const []), isEmpty);
    });

    test(
      'search() devuelve ítems reproducibles y el toque los reproduce',
      () async {
        final h = ApoloAudioHandler();
        final found = [
          tr('Uno', 'A', id: 'local:/storage/emulated/0/Music/uno.mp3'),
          tr('Dos', 'B', id: 'yt_dos'),
        ];
        h.autoSearch = (q) async => found;
        List<TrackDto>? played;
        int? idx;
        h.onAutoPlayQueue = (q, i) async {
          played = q;
          idx = i;
        };
        final items = await h.search('uno');
        expect(items.length, 2);
        expect(items.every((m) => m.playable == true), isTrue);
        expect(items.first.title, 'Uno');
        expect(items.first.artist, 'A');
        expect(items.first.artUri, isNotNull);
        expect(items[1].id, 'search/yt_dos');
        await h.playFromMediaId(items[1].id);
        expect(played!.map((t) => t.id), found.map((t) => t.id));
        expect(idx, 1);
        await h.playFromMediaId(items[0].id);
        expect(idx, 0);
      },
    );

    test('sin manejador o con error no revienta', () async {
      final h = ApoloAudioHandler();
      expect(await h.search('x'), isEmpty);
      h.autoSearch = (q) async => throw Exception('red');
      expect(await h.search('x'), isEmpty);
    });

    test('la sesión anuncia búsqueda por voz y la raíz SEARCH_SUPPORTED', () {
      expect(
        ApoloAudioHandler.baseSystemActions,
        contains(MediaAction.playFromSearch),
      );
      expect(
        ApoloAudioHandler.baseSystemActions,
        contains(MediaAction.playFromMediaId),
      );
      final h = ApoloAudioHandler();
      expect(
        h.playbackState.value.systemActions,
        contains(MediaAction.playFromSearch),
      );
      expect(
        AutoTree.searchSupportedKey,
        'android.media.browse.SEARCH_SUPPORTED',
      );
      expect(AutoTree.isFolder(AutoIds.search), isTrue);
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('AutoTree.searchSupportedKey: true'));
    });
  });
}
