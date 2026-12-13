import 'dart:io';

import 'package:apple_ytm/dao/android_auto_tree.dart';
import 'package:apple_ytm/dao/apolo_audio_handler.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto tr(String id, String title, String artist, {int? secs = 200}) =>
    TrackDto(
      id: id,
      title: title,
      artists: [MediaLinkDto(name: artist)],
      durationSeconds: secs,
      thumbs: [
        ThumbDto(url: 'https://img.example/$id.jpg', width: 226, height: 226),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ApoloAudioHandler h;
  late Map<String, List<TrackDto>> folders;
  List<TrackDto>? playedQueue;
  int? playedIndex;
  final commands = <String>[];

  setUp(() {
    h = ApoloAudioHandler();
    folders = {
      AutoIds.recent: [
        tr('r1', 'Reciente 1', 'Artista A'),
        tr('r2', 'Reciente 2', 'Artista B'),
      ],
      AutoIds.downloads: [
        for (var i = 0; i < 150; i++) tr('d$i', 'Descarga $i', 'Artista D'),
      ],
      AutoIds.liked: [
        tr('l1', 'Me gusta 1', 'Artista L'),
        tr('r1', 'Reciente 1', 'Artista A'),
      ],
      AutoIds.replay: [
        for (var i = 0; i < 15; i++) tr('p$i', 'Replay $i', 'R'),
      ],
      AutoIds.discoveries: [
        for (var i = 0; i < 15; i++) tr('n$i', 'Nueva $i', 'N'),
      ],
      AutoIds.forgotten: [tr('f1', 'Olvidada', 'F')],
      'playlist:pl1': [tr('q1', 'De la lista', 'Q'), tr('q2', 'Otra', 'Q')],
    };
    playedQueue = null;
    playedIndex = null;
    commands.clear();
    h.autoTracks = (f) => folders[f] ?? const [];
    h.autoStations = () => const [
      AutoStation(
        id: 'aa:style:rap',
        title: 'Rap',
        artUrl: 'https://img.example/rapper.jpg',
        artAsset: 'aa_art_style_rap',
      ),
      AutoStation(
        id: 'aa:style:rock',
        title: 'Rock',
        artAsset: 'aa_art_style_rock',
      ),
      AutoStation(id: 'aa:style:chill', title: 'Chill'),
      AutoStation(id: 'aa:style:urbano', title: 'Urbano'),
      AutoStation(id: 'aa:style:regional', title: 'Regional'),
    ];
    h.autoPlaylists = () => const [
      AutoPlaylist(id: 'pl1', name: 'Mi lista', count: 2),
    ];
    h.onAutoPlayQueue = (q, i) async {
      playedQueue = q;
      playedIndex = i;
    };
    h.onAutoCommand = (c) async => commands.add(c);
  });

  group('Android Auto · pestañas raíz', () {
    test('4 pestañas con título e ícono propio', () async {
      final root = await h.getChildren(AudioService.browsableRootId);
      expect(root.map((m) => m.id), [
        'root_home',
        'root_library',
        'root_offline',
        'root_dj',
      ]);
      expect(root.map((m) => m.title), [
        'Inicio',
        'Biblioteca',
        'Sin conexión',
        'DJ Pulso',
      ]);
      expect(root.every((m) => m.playable == false), isTrue);
      expect(root.map((m) => m.artUri.toString()), [
        'android.resource://com.nexodigital.pulsomusic/drawable/ic_aa_tab_home',
        'android.resource://com.nexodigital.pulsomusic/drawable/ic_aa_tab_library',
        'android.resource://com.nexodigital.pulsomusic/drawable/ic_aa_tab_offline',
        'android.resource://com.nexodigital.pulsomusic/drawable/ic_aa_tab_dj',
      ]);
      expect(
        root.every((m) => m.extras?[AutoTree.supportedKey] == true),
        isTrue,
      );
    });

    test('Inicio: DJ, estaciones y ánimos agrupados; luego volver a escuchar y descubrimientos', () async {
      final home = await h.getChildren('root_home');
      expect(home.first.id, 'aa:dj:start');
      expect(home.first.title, 'DJ Pulso');
      expect(home.first.playable, isTrue);
      expect(home.first.extras?[AutoTree.groupKey], 'DJ y tu vibra');
      expect(
        home.where((m) => m.id.startsWith('aa:style:')).length,
        4, // máximo 4 estaciones en Inicio
      );
      expect(
        home.map((m) => m.title),
        containsAll(['Con energía', 'Para relajarse']),
      );
      final replay = home.where((m) => m.id.startsWith('replay/')).toList();
      final disc = home.where((m) => m.id.startsWith('discoveries/')).toList();
      expect(replay.length, 12);
      expect(disc.length, 12);
      expect(replay.first.extras?[AutoTree.groupKey], 'Volver a escuchar');
      expect(disc.first.extras?[AutoTree.groupKey], 'Descubrimientos para ti');
      // Las secciones salen una tras otra, sin mezclarse.
      final groups = [for (final m in home) m.extras?[AutoTree.groupKey]];
      final order = <Object?>[];
      for (final g in groups) {
        if (order.isEmpty || order.last != g) order.add(g);
      }
      expect(order, [
        'DJ y tu vibra',
        'Volver a escuchar',
        'Descubrimientos para ti',
      ]);
    });

    test('Inicio sin datos no revienta: solo DJ y ánimos', () async {
      final bare = ApoloAudioHandler();
      final home = await bare.getChildren('root_home');
      expect(home.map((m) => m.id), [
        'aa:dj:start',
        'aa:dj:mood:energy',
        'aa:dj:mood:relax',
      ]);
    });

    test(
      'Biblioteca: colección y playlists en cuadrícula con portada propia',
      () async {
        final lib = await h.getChildren('root_library');
        expect(lib.map((m) => m.id), [
          'liked',
          'recent',
          'forgotten',
          'aa:playlist:pl1',
        ]);
        expect(lib.every((m) => m.playable == false), isTrue);
        expect(lib.first.title, 'Me gusta');
        expect(lib.first.extras?[AutoTree.groupKey], 'Tu colección');
        expect(lib.last.title, 'Mi lista');
        expect(lib.last.artist, '2 canciones');
        expect(lib.last.extras?[AutoTree.groupKey], 'Tus playlists');
        expect(lib.every((m) => m.artUri != null), isTrue);
      },
    );

    test(
      'Sin conexión: «reproducir todo» y descargas marcadas como descargadas',
      () async {
        final off = await h.getChildren('root_offline');
        expect(off.first.id, 'aa:offline:all');
        expect(off.first.playable, isTrue);
        expect(off.first.artist, '150 canciones descargadas');
        final songs = off.skip(1).toList();
        expect(songs.length, ApoloAudioHandler.autoLimit);
        expect(
          songs.every(
            (m) => m.extras?[AutoTree.downloadKey] == AutoTree.statusDownloaded,
          ),
          isTrue,
        );
        folders[AutoIds.downloads] = [];
        final empty = await h.getChildren('root_offline');
        expect(empty.single.artist, 'Aún no hay descargas');
      },
    );

    test('DJ Pulso: iniciar, cambiar vibra, estaciones y 4 ánimos', () async {
      final dj = await h.getChildren('root_dj');
      expect(dj.map((m) => m.id), [
        'aa:dj:start',
        'aa:dj:switch',
        'aa:style:rap',
        'aa:style:rock',
        'aa:style:chill',
        'aa:style:urbano',
        'aa:style:regional',
        'aa:dj:mood:energy',
        'aa:dj:mood:fresh',
        'aa:dj:mood:relax',
        'aa:dj:mood:forgotten',
        // v1.0.13: modos rápidos de actividad.
        'aa:dj:activity:manejo',
        'aa:dj:activity:enfoque',
        'aa:dj:activity:entreno',
        'aa:dj:activity:chill',
      ]);
      expect(dj.every((m) => m.playable == true), isTrue);
      expect(
        dj
            .take(11)
            .every((m) => m.extras?[AutoTree.groupKey] == 'Elige la vibra'),
        isTrue,
      );
      expect(
        dj
            .skip(11)
            .every((m) => m.extras?[AutoTree.groupKey] == 'Modos de actividad'),
        isTrue,
      );
      // Estación con foto de artista usa la foto; sin ella, arte propio.
      expect(dj[2].artUri.toString(), 'https://img.example/rapper.jpg');
      expect(
        dj[3].artUri.toString(),
        'android.resource://com.nexodigital.pulsomusic/drawable/aa_art_style_rock',
      );
    });

    test('el ítem «dj» heredado también abre el menú del DJ', () async {
      final dj = await h.getChildren('dj');
      expect(dj.first.id, 'aa:dj:start');
    });
  });

  group('Android Auto · carpetas', () {
    test(
      'cada carpeta lista canciones reales y reproducibles con todos los datos',
      () async {
        final recent = await h.getChildren('recent');
        expect(recent.length, 2);
        final m = recent.first;
        expect(m.id, 'recent/r1');
        expect(m.title, 'Reciente 1');
        expect(m.artist, 'Artista A');
        expect(m.duration, const Duration(seconds: 200));
        expect(m.artUri.toString(), 'https://img.example/r1.jpg');
        expect(m.playable, isTrue);
        expect(m.extras?[AutoTree.playableKey], AutoTree.list);
        final liked = await h.getChildren('liked');
        expect(liked.map((e) => e.id), ['liked/l1', 'liked/r1']);
        final forgotten = await h.getChildren('forgotten');
        expect(forgotten.single.id, 'forgotten/f1');
      },
    );

    test(
      'las playlists abren con «Reproducir playlist» y sus canciones',
      () async {
        final pl = await h.getChildren('aa:playlist:pl1');
        expect(pl.map((e) => e.id), [
          'aa:playlist:pl1',
          'playlist:pl1/q1',
          'playlist:pl1/q2',
        ]);
        expect(pl.first.playable, isTrue);
        expect(pl.first.artist, '2 canciones');
      },
    );

    test('descargadas se marcan como descargadas', () async {
      final dl = await h.getChildren('downloads');
      expect(dl.first.extras?[AutoTree.downloadKey], 2);
      final rec = await h.getChildren('recent');
      expect(rec.first.extras?.containsKey(AutoTree.downloadKey), isFalse);
    });

    test(
      'limita a 100 ítems por carpeta, sin duplicados y sin ids vacíos',
      () async {
        final dl = await h.getChildren('downloads');
        expect(dl.length, ApoloAudioHandler.autoLimit);
        folders['recent'] = [
          tr('x', 'X', 'A'),
          tr('x', 'X otra vez', 'A'),
          tr('', 'Sin id', 'A'),
        ];
        final r = await h.getChildren('recent');
        expect(r.map((e) => e.id), ['recent/x']);
      },
    );

    test('sin carátula usa el arte propio; carpeta vacía o desconocida → []', () async {
      folders['recent'] = [const TrackDto(id: 'z', title: 'Sin datos')];
      final r = (await h.getChildren('recent')).single;
      expect(r.duration, isNull);
      expect(
        r.artUri.toString(),
        'android.resource://com.nexodigital.pulsomusic/drawable/aa_art_recent',
      );
      expect(await h.getChildren('no_existe'), isEmpty);
      folders['liked'] = [];
      expect(await h.getChildren('liked'), isEmpty);
    });

    test('un error del proveedor da lista vacía, no una excepción', () async {
      h.autoTracks = (_) => throw StateError('sin datos');
      h.autoStations = () => throw StateError('sin datos');
      h.autoPlaylists = () => throw StateError('sin datos');
      expect(await h.getChildren('recent'), isEmpty);
      // v1.0.13: + 4 modos de actividad (Manejo, Enfoque, Entreno, Chill).
      expect((await h.getChildren('root_dj')).length, 10);
      expect((await h.getChildren('root_library')).length, 3);
    });

    test(
      '«recientes» de la raíz de reanudación trae pocas canciones',
      () async {
        final r = await h.getChildren(AudioService.recentRootId);
        expect(r.length, 2);
      },
    );
  });

  group('Android Auto · arte y recursos', () {
    test(
      'todo el arte propio está protegido en keep.xml y existe como PNG',
      () {
        final keep = File('android/app/src/main/res/raw/keep.xml')
            .readAsStringSync();
        for (final a in AutoIds.allArt) {
          expect(
            File('android/app/src/main/res/drawable-nodpi/$a.png').existsSync(),
            isTrue,
            reason: a,
          );
          expect(keep.contains('@drawable/$a'), isTrue, reason: a);
        }
        for (final i in AutoIds.tabIcons.values) {
          expect(
            File('android/app/src/main/res/drawable/$i.xml').existsSync(),
            isTrue,
            reason: i,
          );
          expect(keep.contains('@drawable/$i'), isTrue, reason: i);
        }
      },
    );

    test('manifiesto: tema del carro declarado y existente', () {
      final m = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(
        m.contains('com.google.android.gms.car.application.theme'),
        isTrue,
      );
      expect(m.contains('@style/PulsoCarTheme'), isTrue);
      final st = File('android/app/src/main/res/values/styles.xml')
          .readAsStringSync();
      expect(st.contains('name="PulsoCarTheme"'), isTrue);
    });

    test('un estilo sin arte propio cae al arte de Pulso', () {
      expect(AutoIds.artStyle('rap'), 'aa_art_style_rap');
      expect(AutoIds.artStyle('inventado'), 'aa_art_pulso');
    });
  });

  group('Android Auto · playFromMediaId', () {
    test('una canción arma la cola de su carpeta y empieza en ella', () async {
      await h.playFromMediaId('downloads/d7');
      expect(playedQueue!.length, ApoloAudioHandler.autoLimit);
      expect(playedIndex, 7);
      expect(playedQueue![7].id, 'd7');
      await h.playFromMediaId('recent/r2');
      expect(playedQueue!.map((t) => t.id), ['r1', 'r2']);
      expect(playedIndex, 1);
      await h.playFromMediaId('discoveries/n3');
      expect(playedIndex, 3);
      await h.playFromMediaId('playlist:pl1/q2');
      expect(playedQueue!.map((t) => t.id), ['q1', 'q2']);
      expect(playedIndex, 1);
    });

    test('la misma canción en dos carpetas usa la carpeta pedida', () async {
      await h.playFromMediaId('liked/r1');
      expect(playedQueue!.map((t) => t.id), ['l1', 'r1']);
      expect(playedIndex, 1);
    });

    test('un id suelto (sin carpeta) se busca en todas las carpetas', () async {
      await h.playFromMediaId('l1');
      expect(playedQueue!.first.id, 'l1');
      await h.playFromMediaId('d3');
      expect(playedIndex, 3);
      await h.playFromMediaId('f1');
      expect(playedQueue!.single.id, 'f1');
    });

    test('DJ: iniciar (también con ids heredados), cambiar vibra, ánimos y estaciones', () async {
      await h.playFromMediaId('aa:dj:start');
      await h.playFromMediaId('dj');
      await h.playFromMediaId('dj/dj');
      await h.playFromMediaId('aa:dj:switch');
      await h.playFromMediaId('aa:dj:mood:energy');
      await h.playFromMediaId('aa:dj:mood:forgotten');
      await h.playFromMediaId('aa:style:rap');
      expect(commands, [
        'dj:start',
        'dj:start',
        'dj:start',
        'dj:switch',
        'dj:mood:energy',
        'dj:mood:forgotten',
        'style:rap',
      ]);
      expect(playedQueue, isNull);
    });

    test('«Reproducir todo sin conexión» mezcla las descargas', () async {
      await h.playFromMediaId('aa:offline:all');
      expect(playedQueue!.length, 150);
      expect(playedQueue!.map((t) => t.id).toSet().length, 150);
      expect(playedIndex, 0);
      folders[AutoIds.downloads] = [];
      playedQueue = null;
      await h.playFromMediaId('aa:offline:all');
      expect(playedQueue, isNull);
    });

    test('«Reproducir playlist» arma la cola desde el inicio', () async {
      await h.playFromMediaId('aa:playlist:pl1');
      expect(playedQueue!.map((t) => t.id), ['q1', 'q2']);
      expect(playedIndex, 0);
    });

    test('ids desconocidos o sin enganchar no hacen nada ni lanzan', () async {
      await h.playFromMediaId('recent/nope');
      await h.playFromMediaId('???');
      expect(playedQueue, isNull);
      expect(commands, isEmpty);
      final bare = ApoloAudioHandler();
      await bare.playFromMediaId('aa:dj:start');
      await bare.playFromMediaId('aa:offline:all');
      await bare.playFromMediaId('recent/r1');
      expect(await bare.getChildren('recent'), isEmpty);
    });

    test('parseAutoItemId separa carpeta e id (ids con / se conservan)', () {
      expect(ApoloAudioHandler.parseAutoItemId('recent/abc'), (
        'recent',
        'abc',
      ));
      expect(ApoloAudioHandler.parseAutoItemId('local:/sdcard/a.mp3'), (
        null,
        'local:/sdcard/a.mp3',
      ));
      expect(ApoloAudioHandler.parseAutoItemId('downloads/local:/x/y.mp3'), (
        'downloads',
        'local:/x/y.mp3',
      ));
      expect(ApoloAudioHandler.parseAutoItemId('playlist:a/b'), (
        'playlist:a',
        'b',
      ));
      expect(ApoloAudioHandler.parseAutoItemId('otra/abc'), (null, 'otra/abc'));
    });
  });
}
