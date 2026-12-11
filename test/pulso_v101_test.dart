import 'dart:typed_data';

import 'package:apple_ytm/controller/dj_controller.dart';
import 'package:apple_ytm/controller/smart_download_controller.dart';
import 'package:apple_ytm/controller/spotify_account_controller.dart';
import 'package:apple_ytm/dao/account_merge.dart';
import 'package:apple_ytm/dao/download_dao.dart';
import 'package:apple_ytm/dao/snapshot_dao.dart';
import 'package:apple_ytm/dao/spotify_matcher.dart';
import 'package:apple_ytm/dto/spotify_import_dto.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto t(String id, String title, String artist) =>
    TrackDto(id: id, title: title, artists: [MediaLinkDto(name: artist)], durationSeconds: 200);

void main() {
  group('Multi-cuenta: vista Todas', () {
    test('sin duplicados por id ni por título+artista, frecuencias sumadas', () {
      final merged = AccountMerge.merge({
        'cuenta1': [t('a', 'Provenza', 'Karol G'), t('b', 'Tusa', 'Karol G')],
        'cuenta2': [t('a', 'Provenza', 'Karol G'), t('c', 'Provenza (Official Video)', 'KAROL G')],
        'cuenta3': [t('d', 'Tusa', 'Karol G')],
      });
      final ids = merged.map((m) => m.track.id).toList();
      expect(ids.toSet().length, ids.length);
      final provenza = merged.firstWhere((m) => m.track.id == 'a');
      expect(provenza.count, 2); // una vez por cuenta, aunque se repita
      expect(merged.length, 2);
      expect(merged.first.track.id, 'a');
      final tusa = merged.firstWhere((m) => m.track.title == 'Tusa');
      expect(tusa.count, 2);
    });

    test('mergeSpotify une cuentas sin repetir', () {
      const a = SpotifyTrackDto(id: '1', title: 'Flowers', artists: ['Miley Cyrus'], durationMs: 200000);
      const b = SpotifyTrackDto(id: '2', title: 'flowers', artists: ['Miley Cyrus'], durationMs: 200000);
      const c = SpotifyTrackDto(id: '3', title: 'Otra', artists: ['X'], durationMs: 100000);
      final out = SpotifyAccountController.mergeSpotify([
        [c, a],
        [b],
      ]);
      expect(out.length, 2);
      expect(out.first.id, '1'); // aparece en 2 cuentas
    });
  });

  group('Descarga inteligente', () {
    test('≥75 % en 2 días distintos y solo una vez', () {
      final r = SmartListenRule();
      final d1 = DateTime(2026, 12, 1, 10);
      final d2 = DateTime(2026, 12, 2, 10);
      expect(r.record('x', 0.5, d1), isFalse); // no cuenta
      expect(r.record('x', 0.9, d1), isFalse); // 1 día
      expect(r.record('x', 0.95, d1.add(const Duration(hours: 3))), isFalse); // mismo día
      expect(r.record('x', 0.8, d2), isTrue); // 2.º día → encolar
      expect(r.record('x', 1.0, DateTime(2026, 12, 3)), isFalse); // nunca dos veces
    });
  });

  group('DJ', () {
    test('sin repetir canción ni artista seguido si hay alternativa', () {
      final out = DjController.spaceArtists([
        t('1', 'A1', 'A'),
        t('2', 'A2', 'A'),
        t('3', 'A3', 'A'),
        t('4', 'B1', 'B'),
        t('5', 'C1', 'C'),
        t('1', 'A1', 'A'),
      ]);
      expect(out.map((e) => e.id).toSet().length, out.length);
      expect(out.length, 5);
      for (var i = 1; i < 4; i++) {
        expect(out[i].artists.first.name == out[i - 1].artists.first.name, isFalse,
            reason: 'artista repetido en $i');
      }
    });
  });

  group('Importar', () {
    test('remix / en vivo no sustituye a la versión de estudio', () {
      const sp = SpotifyTrackDto(id: 's', title: 'Provenza', artists: ['Karol G'], durationMs: 210000);
      final remix = TrackDto(id: 'r', title: 'Provenza (Remix)', artists: [MediaLinkDto(name: 'Karol G')], durationSeconds: 210);
      final live = TrackDto(id: 'l', title: 'Provenza (En Vivo)', artists: [MediaLinkDto(name: 'Karol G')], durationSeconds: 210);
      final studio = TrackDto(id: 'o', title: 'Provenza', artists: [MediaLinkDto(name: 'Karol G')], durationSeconds: 210);
      expect(SpotifyMatcher.isVariantMismatch(sp, remix), isTrue);
      expect(SpotifyMatcher.isVariantMismatch(sp, live), isTrue);
      expect(SpotifyMatcher.isVariantMismatch(sp, studio), isFalse);
      expect(SpotifyMatcher.statusFor(SpotifyMatcher.score(sp, remix)), isNot(ImportMatchStatus.matched));
      expect(SpotifyMatcher.statusFor(SpotifyMatcher.score(sp, studio)), ImportMatchStatus.matched);
    });
  });

  group('Descargas y nube', () {
    test('stripId3 quita la etiqueta ID3 de segmentos HLS', () {
      final id3 = [0x49, 0x44, 0x33, 4, 0, 0, 0, 0, 0, 3, 1, 2, 3];
      final aac = [0xFF, 0xF1, 0x50, 0x80];
      final out = DownloadDao.stripId3(Uint8List.fromList([...id3, ...aac]));
      expect(out.toList(), aac);
      expect(DownloadDao.stripId3(Uint8List.fromList(aac)).toList(), aac);
    });

    test('unionTracks junta sin duplicados', () {
      final u = SnapshotDao.unionTracks(
        [{'id': 'a'}, {'id': 'b'}],
        [{'id': 'b'}, {'id': 'c'}],
      );
      expect(u.map((e) => (e as Map)['id']).toList(), ['a', 'b', 'c']);
    });
  });
}
