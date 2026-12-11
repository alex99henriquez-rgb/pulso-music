import 'package:apple_ytm/controller/voice_command_controller.dart';
import 'package:apple_ytm/dao/apolo_audio_handler.dart';
import 'package:apple_ytm/dao/voice_query.dart';
import 'package:apple_ytm/dao/voice_search_dao.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto tr(String id, String title, String artist) => TrackDto(
  id: id,
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('VoiceQuery.parse', () {
    test('título + artista se combinan', () {
      final r = VoiceQuery.parse('otra cosa', {
        VoiceQuery.kTitle: 'Hawái',
        VoiceQuery.kArtist: 'Maluma',
      });
      expect(r.text, 'Hawái Maluma');
      expect(r.artistFocus, false);
    });

    test('solo título → título; con álbum se agrega', () {
      expect(VoiceQuery.parse('x', {VoiceQuery.kTitle: 'Hawái'}).text, 'Hawái');
      expect(
        VoiceQuery.parse('', {
          VoiceQuery.kTitle: 'Hawái',
          VoiceQuery.kAlbum: 'Papi Juancho',
        }).text,
        'Hawái Papi Juancho',
      );
    });

    test('sin extras usa la query y limpia muletillas', () {
      expect(
        VoiceQuery.parse('reproduce Bohemian Rhapsody en Pulso Music').text,
        'Bohemian Rhapsody',
      );
      expect(
        VoiceQuery.parse('play Blinding Lights on Pulso Music').text,
        'Blinding Lights',
      );
      expect(VoiceQuery.parse('  Gasolina  ').text, 'Gasolina');
    });

    test('solo artista o focus artista = pedido de artista', () {
      final a = VoiceQuery.parse('', {VoiceQuery.kArtist: 'Bad Bunny'});
      expect(a.text, 'Bad Bunny');
      expect(a.artistFocus, true);
      final b = VoiceQuery.parse('Karol G', {
        VoiceQuery.kFocus: 'vnd.android.cursor.item/artist',
      });
      expect(b.artistFocus, true);
    });

    test('query vacía o genérica → vacío («pon música»)', () {
      expect(VoiceQuery.parse('').isEmpty, true);
      expect(VoiceQuery.parse(null).isEmpty, true);
      expect(VoiceQuery.parse('música en Pulso Music').isEmpty, true);
      expect(VoiceQuery.parse('algo').isEmpty, true);
      expect(VoiceQuery.parse('', {VoiceQuery.kTitle: '  '}).isEmpty, true);
    });

    test('la query llega también dentro de extras', () {
      expect(
        VoiceQuery.parse(null, {
          VoiceQuery.kQuery: 'Gasolina Daddy Yankee',
        }).text,
        'Gasolina Daddy Yankee',
      );
    });
  });

  group('VoiceSearchDao.parseArgs', () {
    test('mapa del intent → query + extras de MediaStore', () {
      final (q, e) = VoiceSearchDao.parseArgs({
        'query': 'Hawái Maluma',
        'title': 'Hawái',
        'artist': 'Maluma',
      });
      expect(q, 'Hawái Maluma');
      expect(VoiceQuery.parse(q, e).text, 'Hawái Maluma');
    });
    test('texto suelto o null', () {
      expect(VoiceSearchDao.parseArgs('Gasolina').$1, 'Gasolina');
      expect(VoiceSearchDao.parseArgs(null).$1, '');
    });
  });

  group('VoiceMatch', () {
    test('coincidencia fuerte exige todas las palabras', () {
      final t = tr('a', 'Hawái', 'Maluma');
      expect(VoiceMatch.isStrong(t, 'hawai maluma'), true);
      expect(VoiceMatch.isStrong(t, 'hawai'), true); // título exacto
      expect(VoiceMatch.isStrong(t, 'hawai bad bunny'), false);
      expect(VoiceMatch.score(t, 'otra cosa'), 0);
    });
  });

  group('VoiceCommandController', () {
    late List<TrackDto> local;
    late List<TrackDto> online;
    late List<String> searches;
    late List<(TrackDto, int)> played;
    late List<String> notices;
    var resumable = true;
    var djStarted = 0;
    var failSearch = false;
    late VoiceCommandController c;

    VoiceCommandController mk(Duration w) {
      return VoiceCommandController(
        dedupeWindow: w,
        localTracks: () => local,
        searchOnline: (q) async {
          searches.add(q);
          if (failSearch) throw Exception('sin red');
          return online;
        },
        play: (t, q) async => played.add((t, q.length)),
        resume: () async => resumable,
        startDj: () async => djStarted++,
        notify: notices.add,
      );
    }

    setUp(() {
      local = [tr('l1', 'Hawái', 'Maluma')];
      online = [
        tr('o1', 'Gasolina (Remix)', 'Otro'),
        tr('o2', 'Gasolina', 'Daddy Yankee'),
      ];
      searches = [];
      played = [];
      notices = [];
      resumable = true;
      djStarted = 0;
      failSearch = false;
      c = mk(Duration.zero);
    });

    test('query vacía reanuda; si no hay nada, inicia el DJ', () async {
      expect(await c.handle(''), VoiceOutcome.resumed);
      expect(played, isEmpty);
      resumable = false;
      expect(await c.handle('música en Pulso Music'), VoiceOutcome.startedDj);
      expect(djStarted, 1);
    });

    test(
      'canción descargada con coincidencia fuerte no busca en línea',
      () async {
        expect(await c.handle('Hawái Maluma'), VoiceOutcome.playedLocal);
        expect(played.single.$1.id, 'l1');
        expect(searches, isEmpty);
      },
    );

    test(
      'si no está descargada busca en línea y toma el mejor resultado',
      () async {
        expect(
          await c.handle('Gasolina Daddy Yankee'),
          VoiceOutcome.playedOnline,
        );
        expect(searches, ['Gasolina Daddy Yankee']);
        expect(played.single.$1.id, 'o2');
      },
    );

    test('extras título + artista forman la búsqueda', () async {
      await c.handle('', {
        VoiceQuery.kTitle: 'Gasolina',
        VoiceQuery.kArtist: 'Daddy Yankee',
      });
      expect(searches, ['Gasolina Daddy Yankee']);
    });

    test('artista: reproduce su música de corrido', () async {
      online = [
        tr('b1', 'Tití Me Preguntó', 'Bad Bunny'),
        tr('b2', 'Dákiti', 'Bad Bunny'),
        tr('x', 'Otra', 'Alguien'),
      ];
      expect(
        await c.handle('', {VoiceQuery.kArtist: 'Bad Bunny'}),
        VoiceOutcome.playedOnline,
      );
      expect(played.single.$1.id, 'b1');
      expect(played.single.$2, 2);
    });

    test('sin internet usa la mejor coincidencia local razonable', () async {
      failSearch = true;
      expect(await c.handle('Hawái'), VoiceOutcome.playedLocal);
    });

    test('sin resultados avisa', () async {
      failSearch = true;
      expect(await c.handle('canción inexistente xyz'), VoiceOutcome.notFound);
      expect(notices.single, contains('canción inexistente xyz'));
      expect(played, isEmpty);
    });

    test('el mismo pedido repetido enseguida se ignora', () async {
      c = mk(const Duration(seconds: 4));
      await c.handle('Gasolina Daddy Yankee');
      expect(await c.handle('Gasolina Daddy Yankee'), VoiceOutcome.ignored);
      expect(played.length, 1);
    });
  });

  test('playFromSearch del AudioHandler llega al manejador (también si llegó antes)', () async {
    final h = ApoloAudioHandler();
    await h.playFromSearch('antes', null);
    final got = <String>[];
    h.onPlayFromSearch = (q, e) async => got.add(q);
    await Future<void>.delayed(Duration.zero);
    await h.playFromSearch('después', {'android.intent.extra.title': 'x'});
    expect(got, ['antes', 'después']);
  });
}
