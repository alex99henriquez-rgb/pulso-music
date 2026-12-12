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
  var djStarted = 0;

  setUp(() {
    h = ApoloAudioHandler();
    folders = {
      ApoloAudioHandler.autoRecent: [
        tr('r1', 'Reciente 1', 'Artista A'),
        tr('r2', 'Reciente 2', 'Artista B'),
      ],
      ApoloAudioHandler.autoDownloads: [
        for (var i = 0; i < 150; i++) tr('d$i', 'Descarga $i', 'Artista D'),
      ],
      ApoloAudioHandler.autoLiked: [
        tr('l1', 'Me gusta 1', 'Artista L'),
        tr('r1', 'Reciente 1', 'Artista A'),
      ],
    };
    playedQueue = null;
    playedIndex = null;
    djStarted = 0;
    h.autoTracks = (f) => folders[f] ?? const [];
    h.onAutoPlayQueue = (q, i) async {
      playedQueue = q;
      playedIndex = i;
    };
    h.onAutoStartDj = () async => djStarted++;
  });

  group('Android Auto · getChildren', () {
    test(
      'raíz: Recientes, Descargadas, Me gusta (carpetas) y DJ (reproducible)',
      () async {
        final root = await h.getChildren(AudioService.browsableRootId);
        expect(root.map((m) => m.id), ['recent', 'downloads', 'liked', 'dj']);
        expect(root.map((m) => m.title), [
          'Recientes',
          'Descargadas',
          'Me gusta',
          'DJ Pulso · Iniciar DJ',
        ]);
        expect(root.take(3).every((m) => m.playable == false), isTrue);
        expect(root.last.playable, isTrue);
      },
    );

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
        final liked = await h.getChildren('liked');
        expect(liked.map((e) => e.id), ['liked/l1', 'liked/r1']);
      },
    );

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

    test('duración o carátula ausentes no rompen; carpeta vacía o desconocida → []', () async {
      folders['recent'] = [const TrackDto(id: 'z', title: 'Sin datos')];
      final r = (await h.getChildren('recent')).single;
      expect(r.duration, isNull);
      expect(r.artUri, isNull);
      expect(await h.getChildren('no_existe'), isEmpty);
      folders['liked'] = [];
      expect(await h.getChildren('liked'), isEmpty);
    });

    test('el ítem DJ también se puede abrir como carpeta y un error del proveedor da lista vacía', () async {
      final dj = await h.getChildren('dj');
      expect(dj.single.id, 'dj');
      expect(dj.single.playable, isTrue);
      h.autoTracks = (_) => throw StateError('sin datos');
      expect(await h.getChildren('recent'), isEmpty);
    });

    test(
      '«recientes» de la raíz de reanudación trae pocas canciones',
      () async {
        final r = await h.getChildren(AudioService.recentRootId);
        expect(r.length, 2);
      },
    );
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
    });

    test('la misma canción en dos carpetas usa la carpeta pedida', () async {
      await h.playFromMediaId('liked/r1');
      expect(playedQueue!.map((t) => t.id), ['l1', 'r1']);
      expect(playedIndex, 1);
    });

    test('un id suelto (sin carpeta) se busca en Recientes, Descargadas y Me gusta', () async {
      await h.playFromMediaId('l1');
      expect(playedQueue!.first.id, 'l1');
      expect(playedIndex, 0);
      await h.playFromMediaId('d3');
      expect(playedIndex, 3);
    });

    test('«Iniciar DJ» inicia el DJ y no toca la cola', () async {
      await h.playFromMediaId('dj');
      expect(djStarted, 1);
      expect(playedQueue, isNull);
      await h.playFromMediaId('dj/dj');
      expect(djStarted, 2);
    });

    test('ids desconocidos o sin enganchar no hacen nada ni lanzan', () async {
      await h.playFromMediaId('recent/nope');
      await h.playFromMediaId('???');
      expect(playedQueue, isNull);
      expect(djStarted, 0);
      final bare = ApoloAudioHandler();
      await bare.playFromMediaId('dj');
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
      expect(ApoloAudioHandler.parseAutoItemId('otra/abc'), (null, 'otra/abc'));
    });
  });
}
