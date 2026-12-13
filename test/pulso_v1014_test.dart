import 'dart:convert';
import 'dart:io';

import 'package:apple_ytm/app/app_version.dart';
import 'package:apple_ytm/controller/cloud_sync_controller.dart';
import 'package:apple_ytm/controller/equalizer_controller.dart';
import 'package:apple_ytm/dao/apolo_audio_handler.dart';
import 'package:apple_ytm/dao/lrclib_client.dart';
import 'package:apple_ytm/dao/lyrics_dao.dart';
import 'package:apple_ytm/dao/monthly_pulse.dart';
import 'package:apple_ytm/dao/playlist_share.dart';
import 'package:apple_ytm/dao/sync_merge.dart';
import 'package:apple_ytm/dto/lyrics_dto.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:apple_ytm/view/about_view.dart';
import 'package:apple_ytm/view/widgets/equalizer_sheet.dart';
import 'package:apple_ytm/view/widgets/tu_pulso_card.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';

TrackDto _t(String id, String title, String artist, {int dur = 200}) => TrackDto(
      id: id,
      title: title,
      artists: [MediaLinkDto(name: artist)],
      durationSeconds: dur,
      thumbs: [ThumbDto(url: 'https://img/${id}.jpg', width: 120, height: 120)],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('versión 1.0.14 (25) en app_version.dart y pubspec', () {
    expect(kPulsoVersion, '1.0.14');
    expect(kPulsoVersionCode, 25);
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: 1.0.14+25'));
  });

  // ------------------------------------------------------- 7. Ecualizador
  group('7 · Ecualizador y normalización', () {
    test('presets de la entrega: Plana, Carro, Bajo potente, Urbano/Reggaetón, Pop, Rock, Vocal/Acústico', () {
      final names = EqualizerController.presets.map((p) => p.name).toList();
      expect(names, ['Plana', 'Carro', 'Bajo potente', 'Urbano / Reggaetón', 'Pop', 'Rock', 'Vocal / Acústico']);
      final ids = EqualizerController.presets.map((p) => p.id).toSet();
      expect(ids.length, EqualizerController.presets.length);
      expect(ids.contains(EqualizerController.customId), isFalse);
      for (final p in EqualizerController.presets) {
        expect(p.gainsDb.length, 5);
        expect(p.gainsDb.every((g) => g.abs() <= 12), isTrue);
      }
      // Bajo potente realza graves más que Plana.
      final bass = EqualizerController.presets.firstWhere((p) => p.id == 'graves');
      expect(bass.gainsDb.first, greaterThan(4));
    });

    test('LoudnessPolicy: sube canciones bajas, baja las muy fuertes, con límites', () {
      const lvl = NormalizeLevel.equilibrado;
      expect(LoudnessPolicy.gainFor(-6, lvl), greaterThan(0));
      expect(LoudnessPolicy.gainFor(9, lvl), lessThan(0));
      expect(LoudnessPolicy.gainFor(-30, lvl), LoudnessPolicy.maxGainDb);
      expect(LoudnessPolicy.gainFor(30, lvl), LoudnessPolicy.minGainDb);
      expect(LoudnessPolicy.gainFor(null, lvl), lvl.fallbackDb);
      expect(LoudnessPolicy.gainFor(-6, lvl, enabled: false), 0);
      // Carro más alto que equilibrado, y este más que suave.
      expect(LoudnessPolicy.gainFor(0, NormalizeLevel.carro),
          greaterThan(LoudnessPolicy.gainFor(0, NormalizeLevel.equilibrado)));
      expect(LoudnessPolicy.gainFor(0, NormalizeLevel.equilibrado),
          greaterThan(LoudnessPolicy.gainFor(0, NormalizeLevel.suave)));
      // Dos canciones con distinto volumen terminan más parejas.
      final quiet = -4 + LoudnessPolicy.gainFor(-4, lvl);
      final loud = 7 + LoudnessPolicy.gainFor(7, lvl);
      expect((loud - quiet).abs(), lessThan(11));
    });

    test('estado persistente: ida y vuelta JSON, ids viejos y normalización por canción', () {
      final eq = EqualizerController(AndroidEqualizer(), AndroidLoudnessEnhancer());
      eq.applyJson({'enabled': true, 'preset': 'voz', 'normalize': true, 'normalize_level': 'carro'});
      expect(eq.presetId, 'acustico');
      expect(eq.normalizeLevel, NormalizeLevel.carro);
      final j = eq.toJson();
      expect(j['normalize'], isTrue);
      expect(j['normalize_level'], 'carro');
      final eq2 = EqualizerController(AndroidEqualizer());
      eq2.applyJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
      expect(eq2.presetId, 'acustico');
      expect(eq2.enabled, isTrue);
      eq2.setTrackLoudness(-8);
      final gQuiet = eq2.normalizeGainDb;
      eq2.setTrackLoudness(8);
      expect(eq2.normalizeGainDb, lessThan(gQuiet));
      eq2.applyJson({'preset': 'desconocido'});
      expect(eq2.presetId, 'plano');
    });

    testWidgets('hoja del ecualizador: presets y switch de normalización', (tester) async {
      final eq = EqualizerController(AndroidEqualizer());
      await tester.pumpWidget(CupertinoApp(home: CupertinoPageScaffold(child: Align(alignment: Alignment.bottomCenter, child: EqualizerSheet(eq: eq)))));
      expect(find.text('Normalizar volumen'), findsOneWidget);
      expect(find.text('Carro'), findsWidgets);
      expect(find.text('Plana'), findsOneWidget);
      expect(eq.normalize, isTrue);
      await tester.tap(find.byKey(const Key('eq_normalize_switch')));
      await tester.pump();
      expect(eq.normalize, isFalse);
      expect(eq.normalizeGainDb, 0);
    });
  });

  // ------------------------------------------------------------ 8. Letras
  group('8 · Letras sincronizadas (lrclib)', () {
    test('limpia ruido de títulos y artistas', () {
      expect(LyricsTitleCleaner.title('Bichiyal (Official Video)'), 'Bichiyal');
      expect(LyricsTitleCleaner.title('Es Épico [Lyrics]'), 'Es Épico');
      expect(LyricsTitleCleaner.title('Canserbero - Mundo de Piedra (Letra)'), 'Mundo de Piedra');
      expect(LyricsTitleCleaner.title('Tití Me Preguntó (Video Oficial) ft. Alguien'), 'Tití Me Preguntó');
      expect(LyricsTitleCleaner.title('Ojitos Lindos | Audio'), 'Ojitos Lindos');
      expect(LyricsTitleCleaner.artist('Bad Bunny - Topic'), 'Bad Bunny');
      expect(LyricsTitleCleaner.artist('Canserbero, Lil Supa'), 'Canserbero');
      expect(LyricsTitleCleaner.artist('Green A feat. Solitario'), 'Green A');
    });

    test('find: /api/get exacto con título limpio y duración', () async {
      Uri? asked;
      final client = MockClient((req) async {
        asked = req.url;
        if (req.url.path == '/api/get') {
          return http.Response(jsonEncode({'trackName': 'Bichiyal', 'duration': 200, 'syncedLyrics': '[00:01.00]Hola\n[00:03.00]Mundo', 'plainLyrics': 'Hola\nMundo'}), 200);
        }
        return http.Response('[]', 200);
      });
      final hit = await LrclibClient(client).find(rawTitle: 'Bichiyal (Official Video)', rawArtist: 'Bad Bunny - Topic', durationSec: 200);
      expect(hit, isNotNull);
      expect(asked!.path, '/api/get');
      expect(asked!.queryParameters['track_name'], 'Bichiyal');
      expect(asked!.queryParameters['artist_name'], 'Bad Bunny');
      expect(asked!.queryParameters['duration'], '200');
      final lyr = LyricsDao.lrclibToLyrics(hit!, 200);
      expect(lyr.first.provider, LyricsProvider.lrclibSynced);
      expect(lyr.first.sync, isNot(LyricsSyncType.none));
      expect(lyr.any((l) => l.provider == LyricsProvider.lrclibPlain), isTrue);
    });

    test('find: si /api/get no encuentra, /api/search elige sincronizada y duración cercana', () async {
      final paths = <String>[];
      final client = MockClient((req) async {
        paths.add(req.url.path);
        if (req.url.path == '/api/get') return http.Response('{"code":404}', 404);
        return http.Response(jsonEncode([
          {'duration': 260, 'syncedLyrics': '[00:01.00]lejos', 'plainLyrics': 'lejos'},
          {'duration': 201, 'syncedLyrics': '', 'plainLyrics': 'solo texto'},
          {'duration': 199, 'syncedLyrics': '[00:01.00]cerca', 'plainLyrics': 'cerca'},
          {'duration': 200, 'instrumental': true},
        ]), 200);
      });
      final hit = await LrclibClient(client).find(rawTitle: 'Canción', rawArtist: 'Artista', durationSec: 200);
      expect(paths, ['/api/get', '/api/search']);
      expect(hit!['syncedLyrics'], '[00:01.00]cerca');
    });

    test('respaldo limpio a letra simple cuando no hay sincronizada', () {
      final lyr = LyricsDao.lrclibToLyrics({'duration': 180, 'syncedLyrics': '', 'plainLyrics': 'línea 1\nlínea 2'}, 180);
      expect(lyr.length, 1);
      expect(lyr.single.provider, LyricsProvider.lrclibPlain);
      expect(lyr.single.sync, LyricsSyncType.none);
    });

    test('caché en disco: funciona sin internet y se marca vencida a los 30 días', () async {
      final dir = await Directory.systemTemp.createTemp('pulso_lyrics');
      final cache = LyricsDiskCache(dir: () async => dir);
      final set = LyricsSetDto(sources: LyricsDao.lrclibToLyrics({'duration': 10, 'syncedLyrics': '[00:01.00]a\n[00:02.00]b', 'plainLyrics': 'a\nb'}, 10));
      final t0 = DateTime(2026, 12, 1);
      await cache.write('vid1', set, now: t0);
      await cache.write('vacía', const LyricsSetDto(), now: t0);
      final fresh = await cache.read('vid1', now: t0.add(const Duration(days: 2)));
      expect(fresh, isNotNull);
      expect(fresh!.$2, isFalse);
      expect(fresh.$1.sources.length, set.sources.length);
      final stale = await cache.read('vid1', now: t0.add(const Duration(days: 31)));
      expect(stale!.$2, isTrue);
      expect(await cache.read('vacía'), isNull);
      await dir.delete(recursive: true);
    });

    test('LRC: tiempos ordenados para resaltar y saltar a la línea', () {
      final lines = LyricsDao.parseLrc('[00:01.50]cero\n[00:05.00]uno\n[00:09.00]dos', 12000);
      final starts = lines.where((l) => !l.instrumental).map((l) => l.startMs).toList();
      expect(starts, [1500, 5000, 9000]);
    });
  });

  // ------------------------------------------------------ 9. Sincronización
  group('9 · Sincronización en la nube', () {
    test('sellos: mismo contenido conserva la fecha; un cambio la renueva', () {
      final s = SyncStamps();
      final a = s.touch('dj', {'x': 1, 'y': 2}, now: DateTime.utc(2026, 1, 1));
      final b = s.touch('dj', {'y': 2, 'x': 1}, now: DateTime.utc(2026, 2, 1));
      expect(b.at, a.at);
      final c = s.touch('dj', {'x': 2}, now: DateTime.utc(2026, 3, 1));
      expect(c.at, DateTime.utc(2026, 3, 1));
      final back = SyncStamps.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back['dj']!.hash, c.hash);
    });

    test('ajustes (DJ / audio): gana el más reciente; empate gana el teléfono', () {
      final old = SyncMerge.envelope({'preset': 'rock'}, DateTime.utc(2026, 1, 1));
      final nw = SyncMerge.envelope({'preset': 'carro'}, DateTime.utc(2026, 2, 1));
      expect(SyncMerge.section('audio', old, nw).$1, {'preset': 'carro'});
      expect(SyncMerge.section('audio', old, nw).$2, SyncWinner.remote);
      expect(SyncMerge.section('audio', nw, old).$2, SyncWinner.local);
      expect(SyncMerge.section('audio', old, old).$2, SyncWinner.local);
      expect(SyncMerge.section('audio', null, nw).$2, SyncWinner.remote);
      expect(SyncMerge.section('audio', old, null).$2, SyncWinner.local);
    });

    test('Me gusta y «No encaja aquí»: se unen sin perder datos y manda la decisión más reciente', () {
      final local = SyncMerge.envelope({
        'liked': {'a': {'id': 'a'}, 'b': {'id': 'b'}},
        'disliked': {'x': {'id': 'x'}},
        'style_vetoes': {'tracks': {'rap': ['t1']}},
      }, DateTime.utc(2026, 1, 1));
      final remote = SyncMerge.envelope({
        'liked': {'c': {'id': 'c'}, 'x': {'id': 'x'}},
        'disliked': {'b': {'id': 'b'}},
        'style_vetoes': {'tracks': {'rap': ['t2']}},
      }, DateTime.utc(2026, 2, 1));
      final (merged, w) = SyncMerge.section('taste_signals', local, remote);
      expect(w, SyncWinner.merged);
      final m = merged as Map<String, dynamic>;
      expect((m['liked'] as Map).keys.toSet(), {'a', 'c', 'x'});
      expect((m['disliked'] as Map).keys.toSet(), {'b'});
      expect(((m['style_vetoes'] as Map)['tracks'] as Map)['rap'], containsAll(['t1', 't2']));
    });

    test('playlists: canciones unidas, nombre del más reciente, ninguna se pierde', () {
      final local = [
        {'id': 'p1', 'name': 'Viejo', 'updatedAt': '2026-01-01T00:00:00Z', 'tracks': [{'id': 'a'}, {'id': 'b'}]},
        {'id': 'solo-local', 'name': 'L', 'updatedAt': '2026-01-01T00:00:00Z', 'tracks': []},
      ];
      final remote = [
        {'id': 'p1', 'name': 'Nuevo', 'updatedAt': '2026-02-01T00:00:00Z', 'tracks': [{'id': 'b'}, {'id': 'c'}]},
        {'id': 'solo-nube', 'name': 'N', 'updatedAt': '2026-01-01T00:00:00Z', 'tracks': []},
      ];
      final out = SyncMerge.playlists(local, remote);
      expect(out.map((p) => p['id']), ['p1', 'solo-local', 'solo-nube']);
      expect(out.first['name'], 'Nuevo');
      expect((out.first['tracks'] as List).map((t) => (t as Map)['id']).toSet(), {'a', 'b', 'c'});
    });

    test('servidor configurable y servidor caído sin romper nada', () async {
      expect(CloudSyncController.normalizeServer('mi-sync.ejemplo.workers.dev/'), 'https://mi-sync.ejemplo.workers.dev');
      expect(CloudSyncController.normalizeServer(''), '');
      expect(CloudSyncController.normalizeServer('no valido'), isNull);
      expect(CloudSyncController.baseUrl, startsWith('https://pulso-music-sync.'));
      final c = CloudSyncController.I;
      c.httpClient = MockClient((_) async => throw const SocketException('caído'));
      expect(await c.checkServer(), isFalse);
      expect(c.serverUp, isFalse);
      c.httpClient = MockClient((_) async => http.Response('{"ok":true,"service":"pulso-music-sync"}', 200));
      expect(await c.checkServer(), isTrue);
      // Sin sesión no hay sincronización automática.
      expect(c.signedIn, isFalse);
      expect(c.shouldAutoSync(), isFalse);
    });
  });

  // -------------------------------------------- 10. Playlists y Tu Pulso
  group('10 · Compartir playlists y tarjeta «Tu Pulso»', () {
    final tracks = [
      _t('v1', 'Mundo de Piedra', 'Canserbero'),
      _t('v2', 'Es Épico', 'Canserbero'),
      _t('v3', 'Bichiyal', 'Bad Bunny'),
      const TrackDto(id: 'local:/sdcard/x.mp3', title: 'Mi archivo'),
    ];

    test('mensaje con resumen + código importable (ida y vuelta)', () {
      final text = PlaylistShare.shareText('Rap del bueno', tracks);
      expect(text, contains('«Rap del bueno»'));
      expect(text, contains('4 canciones'));
      expect(text, contains('Canserbero'));
      expect(text, contains(PlaylistShare.prefix));
      final shared = PlaylistShare.decode('Mira esta lista 👇\n${text}\nsaludos');
      expect(shared, isNotNull);
      expect(shared!.name, 'Rap del bueno');
      expect(shared.tracks.map((t) => t.id), ['v1', 'v2', 'v3']); // la local no viaja
      expect(shared.tracks.first.artistLine, 'Canserbero');
      final a = PlaylistShare.toPlaylist(shared, now: DateTime(2026));
      final b = PlaylistShare.toPlaylist(PlaylistShare.decode(text)!, now: DateTime(2026));
      expect(a.id, b.id);
      expect(a.id, startsWith('shared-'));
      expect(PlaylistShare.decode('sin código'), isNull);
      expect(PlaylistShare.decode('PULSO-PL1:basura!!'), isNull);
    });

    test('registro mensual → tarjeta: minutos, top, estilo dominante y hora pico', () {
      final log = MonthlyPulseLog();
      final night = DateTime(2026, 12, 3, 22);
      for (var i = 0; i < 600; i++) {
        log.tick(tracks[0], night, countPlay: i == 25);
      }
      for (var i = 0; i < 300; i++) {
        log.tick(tracks[2], DateTime(2026, 12, 4, 9), countPlay: i == 25);
      }
      log.tick(tracks[1], DateTime(2026, 11, 30, 10), countPlay: true);
      final back = MonthlyPulseLog()..load(jsonDecode(jsonEncode(log.toJson())));
      final card = TuPulsoCardData.build(back.months['2026-12'], DateTime(2026, 12, 12),
          styleOf: (a) => a == 'Canserbero' ? 'Rap' : 'Urbano');
      expect(card.minutes, 15);
      expect(card.songs, 2);
      expect(card.plays, 2);
      expect(card.topArtists.first.name, 'Canserbero');
      expect(card.topSongs.first.title, 'Mundo de Piedra');
      expect(card.dominantStyle, 'Rap');
      expect(card.peakHour, 22);
      expect(card.vibe, 'Alma nocturna');
      expect(card.monthLabel, 'Diciembre 2026');
      expect(TuPulsoCardSheet.previousMonth(DateTime(2026, 1, 15)), DateTime(2025, 12));
      final empty = TuPulsoCardData.build(null, DateTime(2026, 10));
      expect(empty.isEmpty, isTrue);
    });

    testWidgets('tarjeta se dibuja y se exporta a PNG 1080×1920', (tester) async {
      final log = MonthlyPulseLog();
      for (var i = 0; i < 120; i++) {
        log.tick(tracks[0], DateTime(2026, 12, 3, 21), countPlay: i == 30);
      }
      final data = TuPulsoCardData.build(log.months['2026-12'], DateTime(2026, 12));
      final key = GlobalKey();
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(CupertinoApp(
        home: Center(child: RepaintBoundary(key: key, child: TuPulsoCard(data: data, userName: 'Alex'))),
      ));
      expect(find.text('TU PULSO'), findsOneWidget);
      expect(find.text('2'), findsWidgets);
      expect(find.text('Mundo de Piedra'), findsOneWidget);
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 3));
      expect(image!.width, 1080);
      expect(image.height, 1920);
    });
  });

  // ---------------------------------------------- Información · licencias
  group('Información · créditos en enlace discreto', () {
    test('ya no está el bloque grande; queda el enlace «Licencias»', () {
      final src = File('lib/view/about_view.dart').readAsStringSync();
      expect(src.contains("header('CRÉDITOS Y LICENCIA')"), isFalse);
      expect(src, contains('about_licenses_link'));
      expect(src, contains('PulsoLicensesSheet.show'));
    });

    testWidgets('la hoja de licencias muestra créditos, código fuente y GPL v3.0', (tester) async {
      await tester.pumpWidget(const CupertinoApp(home: CupertinoPageScaffold(child: PulsoLicensesSheet())));
      expect(find.text('Créditos y licencia'), findsOneWidget);
      expect(find.text('Código fuente de Pulso Music'), findsOneWidget);
      expect(find.text('ytm-rs'), findsOneWidget);
      expect(find.text('Licencia GNU GPL v3.0'), findsOneWidget);
      expect(find.textContaining('Basado en'), findsOneWidget);
    });
  });

  // ------------------- Bug: botones de notificación / pantalla de bloqueo
  group('Controles fuera de la app (sin UI)', () {
    late ApoloAudioHandler h;
    setUp(() => h = ApoloAudioHandler());

    test('play, pause, siguiente, anterior, seek, favorito y aleatorio se ejecutan sin la app abierta', () async {
      var next = 0, prev = 0, fav = 0, playReq = 0;
      final shuffles = <bool>[];
      final repeats = <AudioServiceRepeatMode>[];
      h.onSkipNext = () async => next++;
      h.onSkipPrevious = () async => prev++;
      h.onToggleFavorite = () async => fav++;
      h.onPlayRequest = () async => playReq++;
      h.onSetShuffle = (on) async => shuffles.add(on);
      h.onSetRepeat = (m) async => repeats.add(m);

      await h.skipToNext();
      await h.skipToPrevious();
      expect(next, 1);
      expect(prev, 1);

      // Reproductor sin canción cargada: «play» recarga en vez de no hacer nada.
      await h.play();
      expect(playReq, 1);
      // Botón play/pausa de auriculares / Bluetooth.
      await h.click();
      expect(playReq, 2);

      final pauses = h.pauseCount;
      await h.pause().timeout(const Duration(seconds: 2));
      expect(h.pauseCount, pauses + 1);
      expect(h.playbackState.value.playing, isFalse);

      await h.seek(const Duration(seconds: 30)).timeout(const Duration(seconds: 2), onTimeout: () {});

      await h.customAction(ApoloAudioHandler.favoriteAction);
      expect(fav, 1);

      await h.setShuffleMode(AudioServiceShuffleMode.all);
      expect(shuffles, [true]);
      expect(h.playbackState.value.shuffleMode, AudioServiceShuffleMode.all);
      await h.setShuffleMode(AudioServiceShuffleMode.none);
      expect(shuffles, [true, false]);
      expect(h.playbackState.value.shuffleMode, AudioServiceShuffleMode.none);

      await h.setRepeatMode(AudioServiceRepeatMode.all);
      expect(repeats, [AudioServiceRepeatMode.all]);
      expect(h.playbackState.value.repeatMode, AudioServiceRepeatMode.all);
    });

    test('la sesión anuncia todas las acciones externas y los botones de transporte', () {
      final actions = h.playbackState.value.systemActions;
      for (final a in [
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
        MediaAction.seek,
        MediaAction.playPause,
        MediaAction.setShuffleMode,
        MediaAction.setRepeatMode,
      ]) {
        expect(actions, contains(a));
      }
      h.refreshControls();
      final controls = h.playbackState.value.controls;
      expect(controls.take(3).map((c) => c.action),
          [MediaAction.skipToPrevious, MediaAction.play, MediaAction.skipToNext]);
      expect(controls.any((c) => c.customAction?.name == ApoloAudioHandler.favoriteAction), isTrue);
    });

    test('estado de aleatorio que avisa la app se refleja en la notificación', () {
      h.setShuffleState(true, repeat: AudioServiceRepeatMode.one);
      expect(h.playbackState.value.shuffleMode, AudioServiceShuffleMode.all);
      expect(h.playbackState.value.repeatMode, AudioServiceRepeatMode.one);
    });

    test('la cola nativa sigue publicándose (Android Auto) sin cambiar los comandos', () {
      h.syncQueue(List.generate(5, (i) => _t('q${i}', 'T${i}', 'A')), 1);
      expect(h.queue.value.length, 4);
      expect(h.playbackState.value.queueIndex, 0);
    });

    test('parche nativo de audio_service: un solo hilo para metadatos y cola', () {
      final plugin = File('third_party/audio_service/android/src/main/java/com/ryanheise/audioservice/AudioServicePlugin.java').readAsStringSync();
      expect(plugin, contains('METADATA_EXECUTOR.execute('));
      expect(plugin.contains('Executors.newSingleThreadExecutor().execute('), isFalse);
      final service = File('third_party/audio_service/android/src/main/java/com/ryanheise/audioservice/AudioService.java').readAsStringSync();
      expect(service, contains('ConcurrentHashMap'));
      expect(File('pubspec.yaml').readAsStringSync(), contains('path: third_party/audio_service'));
    });
  });
}
