import 'dart:async';

import 'package:apple_ytm/controller/player_controller.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:apple_ytm/view/widgets/canvas_background.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Reproductor de video falso: permite simular que el Canvas arranca bien y
/// luego falla (p. ej. la fuente del video se corta a mitad de canción).
class _FakeVideo extends VideoPlayerPlatform {
  final events = <int, StreamController<VideoEvent>>{};
  final positions = <int, Duration>{};
  int next = 1;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions o) async {
    final id = next++;
    events[id] = StreamController<VideoEvent>();
    positions[id] = Duration.zero;
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int id) => events[id]!.stream;
  @override
  Future<void> dispose(int id) async {}
  @override
  Future<void> setLooping(int id, bool l) async {}
  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> setVolume(int id, double v) async {}
  @override
  Future<void> seekTo(int id, Duration p) async => positions[id] = p;
  @override
  Future<void> setPlaybackSpeed(int id, double s) async {}
  @override
  Future<Duration> getPosition(int id) async => positions[id] ?? Duration.zero;
  @override
  Future<void> setMixWithOthers(bool m) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions o) => const SizedBox.expand();
}

class _FakePlayer extends ChangeNotifier implements PlayerController {
  @override
  TrackDto? currentTrack;
  @override
  bool isPlaying = true;
  @override
  Future<Uri?> resolveCanvas(TrackDto t) async => Uri.parse('http://127.0.0.1:1/stream/${t.id}.mp4');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _FakeVideo video;

  setUp(() {
    CanvasBackground.debugSupportedOverride = true;
    CanvasBackground.debugResetFailures();
    video = _FakeVideo();
    VideoPlayerPlatform.instance = video;
  });

  Future<List<bool>> start(WidgetTester t, _FakePlayer p) async {
    final ready = <bool>[];
    await t.pumpWidget(CupertinoApp(
      home: CanvasBackground(player: p, visible: true, onReadyChanged: ready.add),
    ));
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    for (final c in video.events.values) {
      c.add(VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 200),
        size: const Size(1280, 720),
      ));
    }
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
    return ready;
  }

  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
  }

  testWidgets('Canvas que falla a mitad de canción devuelve la carátula', (t) async {
    final p = _FakePlayer()..currentTrack = const TrackDto(id: 'offline1', title: 'La peor adicción');
    final ready = await start(t, p);
    expect(ready, [true]);

    // La fuente del video se corta después de reproducir un rato.
    video.events[1]!.addError(PlatformException(code: 'VideoError', message: 'Source error'));
    await settle(t);
    expect(ready.last, isFalse, reason: 'al fallar el video, la carátula debe volver');
  });

  testWidgets('Canvas congelado (sin avanzar) devuelve la carátula', (t) async {
    final p = _FakePlayer()..currentTrack = const TrackDto(id: 'offline2', title: 'Mi Versión De Ti');
    final ready = await start(t, p);
    expect(ready, [true]);
    // La posición nunca avanza aunque la música suena.
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(seconds: 2));
    }
    await settle(t);
    expect(ready.last, isFalse);
  });

  testWidgets('Canvas sano que avanza sigue mostrándose', (t) async {
    final p = _FakePlayer()..currentTrack = const TrackDto(id: 'ok', title: 'OK');
    final ready = await start(t, p);
    expect(ready, [true]);
    for (var i = 0; i < 6; i++) {
      video.positions[1] = video.positions[1]! + const Duration(seconds: 2);
      await t.pump(const Duration(seconds: 2));
    }
    await settle(t);
    expect(ready.last, isTrue);
  });
}
