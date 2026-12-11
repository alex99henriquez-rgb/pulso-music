import 'package:apple_ytm/controller/play_history_controller.dart';
import 'package:apple_ytm/controller/profile_stats.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto tr(
  String id,
  String title,
  String artist, {
  List<ThumbDto> thumbs = const [],
}) => TrackDto(
  id: id,
  title: title,
  artists: [MediaLinkDto(name: artist)],
  durationSeconds: 200,
  thumbs: thumbs,
);

PlayHistoryEntry en(TrackDto t, int plays, DateTime last) =>
    PlayHistoryEntry(track: t, lastPlayed: last, plays: plays);

void main() {
  final now = DateTime(2026, 12, 11, 12);

  test('dos ids con mismo título y artista salen una sola vez en «Canciones que más repites»', () {
    final stats = ProfileStats.from([
      en(tr('a1', 'Mi Versión De Ti', 'DAAZ'), 6, now),
      en(
        tr('a2', 'Mi Versión De Ti', 'DAAZ'),
        6,
        now.subtract(const Duration(minutes: 1)),
      ),
      en(tr('b1', 'Te Ves Fatal', 'El Trono De México'), 5, now),
      en(tr('b2', 'Te Ves Fatal', 'El Trono De México'), 5, now),
      en(tr('c1', 'Otra', 'Alguien'), 2, now),
    ], null);
    final titles = stats.tracks.map((e) => e.track.title).toList();
    expect(titles, ['Mi Versión De Ti', 'Te Ves Fatal', 'Otra']);
    // La misma reproducción registrada dos veces no se infla.
    expect(stats.tracks[0].plays, 6);
    expect(stats.tracks[1].plays, 5);
  });

  test('normaliza tildes, mayúsculas, espacios y sufijos (Official Video)', () {
    final merged = PlayHistoryMerge.byTitleArtist([
      en(tr('x1', 'Mi Versión de Ti', 'Daaz'), 3, now),
      en(tr('x2', 'mi version  de ti (Official Video)', 'DAAZ'), 3, now),
    ]);
    expect(merged.length, 1);
  });

  test('escuchas distintas (conteos o fechas diferentes) se suman', () {
    final merged = PlayHistoryMerge.byTitleArtist([
      en(tr('x1', 'Canción', 'Artista'), 4, now),
      en(
        tr('x2', 'Canción', 'Artista'),
        2,
        now.subtract(const Duration(days: 3)),
      ),
    ]);
    expect(merged.single.plays, 6);
    expect(merged.single.track.id, 'x1'); // la más reciente
  });

  test('conserva la mejor portada', () {
    final merged = PlayHistoryMerge.byTitleArtist([
      en(tr('x1', 'Canción', 'Artista'), 4, now),
      en(
        tr(
          'x2',
          'Canción',
          'Artista',
          thumbs: [ThumbDto(url: 'http://big', width: 544, height: 544)],
        ),
        4,
        now.subtract(const Duration(days: 1)),
      ),
    ]);
    expect(merged.single.track.id, 'x1');
    expect(merged.single.track.thumbs.single.url, 'http://big');
  });

  test('«Artistas que más escuchas» no repite el mismo artista', () {
    final stats = ProfileStats.from([
      en(tr('1', 'Uno', 'Bad Bunny'), 3, now),
      en(tr('2', 'Dos', 'bad bunny '), 2, now),
      en(tr('3', 'Tres', 'Bád  Bunny'), 1, now),
      en(tr('4', 'Cuatro', 'Karol G'), 1, now),
    ], null);
    expect(stats.artists.length, 2);
    expect(stats.artists.first.plays, 6);
    expect(stats.plays, 7);
  });

  test('canciones distintas del mismo artista no se fusionan', () {
    final merged = PlayHistoryMerge.byTitleArtist([
      en(tr('1', 'Uno', 'Artista'), 3, now),
      en(tr('2', 'Dos', 'Artista'), 3, now),
    ]);
    expect(merged.length, 2);
  });
}
