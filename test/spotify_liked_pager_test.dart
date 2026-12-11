import 'package:apple_ytm/dao/spotify_web_dao.dart';
import 'package:apple_ytm/dto/spotify_import_dto.dart';
import 'package:flutter_test/flutter_test.dart';

SpotifyTrackDto s(int i) => SpotifyTrackDto(id: 'sp$i', title: 'Canción $i', artists: const ['A'], durationMs: 1000);

void main() {
  test('Spotify: pagina todos los Me gusta de 50 en 50 (más de 50)', () async {
    const total = 137;
    final offsets = <int>[];
    final all = await SpotifyLikedPager.fetchAll((offset, limit) async {
      offsets.add(offset);
      return [for (var i = offset; i < total && i < offset + limit; i++) s(i)];
    });
    expect(all.length, 137);
    expect(offsets, [0, 50, 100]);
    expect(all.map((e) => e.id).toSet().length, 137);
  });

  test('Spotify: se detiene en el máximo y ante errores conserva lo leído', () async {
    final capped = await SpotifyLikedPager.fetchAll(
      (o, l) async => [for (var i = o; i < o + l; i++) s(i)],
      maxItems: 200,
    );
    expect(capped.length, 200);
    var calls = 0;
    final partial = await SpotifyLikedPager.fetchAll((o, l) async {
      calls++;
      if (o >= 50) throw Exception('red');
      return [for (var i = 0; i < 50; i++) s(i)];
    });
    expect(partial.length, 50);
    expect(calls, 2);
  });

  test('Spotify: una página llena con repetidos internos no corta la paginación', () async {
    final all = await SpotifyLikedPager.fetchAll((o, l) async {
      if (o == 0) return SpotifyLikedPager.keepPageSize([for (var i = 0; i < 49; i++) s(i)], 50);
      if (o == 50) return [s(100)];
      return const [];
    });
    expect(all.length, 50);
  });
}
