import 'dart:io';

import 'package:apple_ytm/app/app_version.dart';
import 'package:apple_ytm/dao/playback_resume_dao.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto _t(String id, String title, String artist) => TrackDto(
  id: id,
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
);

void main() {
  test('versión 1.0.16 (27)', () {
    expect(kPulsoVersion, '1.0.16');
    expect(kPulsoVersionCode, 27);
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: 1.0.16+27'),
    );
  });

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('pulso_resume_');
    PlaybackResumeDao.overrideDir = tmp;
  });

  tearDown(() async {
    PlaybackResumeDao.overrideDir = null;
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  PlaybackResumeSnapshot snap({int index = 2, int pos = 83456}) =>
      PlaybackResumeSnapshot(
        profileId: 'default',
        queue: [
          _t('a1', 'Si Fuera Mujer', 'Sargentorap'),
          _t('a2', 'Danzar Kuduro', 'Don Omar'),
          _t('a3', 'Triple Lavada', 'Esau Ortiz'),
          _t('local:/sdcard/Music/x.mp3', 'Local', 'Yo'),
        ],
        index: index,
        positionMs: pos,
        shuffle: true,
        repeat: 'all',
        autoplayRadio: true,
        radioMode: true,
        pinned: const ['a2'],
        savedAt: DateTime(2026, 12, 17, 22, 0),
      );

  test('la sesión guardada conserva cola, índice, segundo y modos', () {
    final back = PlaybackResumeSnapshot.decode(
      PlaybackResumeSnapshot.encode(snap()),
    );
    expect(back, isNotNull);
    expect(back!.queue.map((t) => t.id).toList(), [
      'a1',
      'a2',
      'a3',
      'local:/sdcard/Music/x.mp3',
    ]);
    expect(back.queue[1].title, 'Danzar Kuduro');
    expect(back.index, 2);
    expect(back.positionMs, 83456);
    expect(back.shuffle, isTrue);
    expect(back.repeat, 'all');
    expect(back.autoplayRadio, isTrue);
    expect(back.radioMode, isTrue);
    expect(back.pinned, ['a2']);
  });

  test('contenido dañado o vacío no rompe el arranque', () {
    expect(PlaybackResumeSnapshot.decode('no es json'), isNull);
    expect(PlaybackResumeSnapshot.decode('{"queue": []}'), isNull);
    expect(PlaybackResumeSnapshot.decode('[]'), isNull);
    final bad = PlaybackResumeSnapshot.decode(
      '{"queue": [{"id": "a1", "title": "x"}], "index": 9, "positionMs": -5}',
    );
    expect(bad!.index, 0);
    expect(bad.positionMs, 0);
  });

  test('guardar y leer desde disco; escrituras seguidas quedan en orden', () async {
    expect(await PlaybackResumeDao.load(), isNull);
    final f1 = PlaybackResumeDao.save(snap(index: 1, pos: 1000));
    final f2 = PlaybackResumeDao.save(snap(index: 3, pos: 2000));
    await Future.wait([f1, f2]);
    final back = await PlaybackResumeDao.load();
    expect(back!.index, 3);
    expect(back.positionMs, 2000);
    expect(await File('${tmp.path}/pulso_resume.json.tmp').exists(), isFalse);
    await PlaybackResumeDao.clear();
    expect(await PlaybackResumeDao.load(), isNull);
  });

  test('perfil activo leído de profiles.json', () async {
    expect(await PlaybackResumeDao.activeProfileId(), 'default');
    final dir = Directory('${tmp.path}/ytm_profiles');
    await dir.create();
    await File('${dir.path}/profiles.json').writeAsString(
      '{"activeProfileId": "p2", "profiles": []}',
    );
    expect(await PlaybackResumeDao.activeProfileId(), 'p2');
  });
}
