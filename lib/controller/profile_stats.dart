import '../dao/track_dedupe.dart';
import '../dto/taste_dto.dart';
import '../dto/track_dto.dart';
import 'play_history_controller.dart';

/// v1.0.5: junta en una sola fila las entradas del historial que son la misma
/// canción con distinto `id` (p. ej. el id de la canción y el de su video, o
/// un id distinto tras importar/sincronizar): se agrupan por título + artista
/// normalizados (minúsculas, sin tildes, sin espacios extra, sin «(Official
/// Video)»…).
///
/// Conteo: si dos entradas son la misma reproducción registrada dos veces
/// (mismo número de reproducciones y última vez casi a la vez) se cuenta una
/// sola; si no, son escuchas distintas y se suman. Se conserva el `id` más
/// reciente (el que se puede reproducir) y la mejor portada.
class PlayHistoryMerge {
  PlayHistoryMerge._();

  static const Duration sameEventWindow = Duration(minutes: 10);

  static String _key(TrackDto t) {
    final title = TrackDedupe.normalize(t.title);
    if (title.isEmpty) return 'id:${t.id}';
    return TrackDedupe.titleArtistKey(t);
  }

  static int _coverScore(TrackDto t) => t.thumbs.isEmpty
      ? 0
      : t.thumbs.map((e) => e.width * e.height).reduce((a, b) => a > b ? a : b);

  static List<PlayHistoryEntry> byTitleArtist(
    Iterable<PlayHistoryEntry> entries,
  ) {
    final groups = <String, List<PlayHistoryEntry>>{};
    for (final e in entries) {
      groups.putIfAbsent(_key(e.track), () => []).add(e);
    }
    final out = <PlayHistoryEntry>[];
    for (final g in groups.values) {
      if (g.length == 1) {
        out.add(g.first);
        continue;
      }
      g.sort((a, b) => b.lastPlayed.compareTo(a.lastPlayed));
      var base = g.first; // el más reciente: su id es el reproducible
      var plays = base.plays;
      var cover = base.track;
      for (final e in g.skip(1)) {
        final sameEvent =
            e.plays == plays &&
            base.lastPlayed.difference(e.lastPlayed).abs() <= sameEventWindow;
        if (!sameEvent) plays += e.plays;
        if (_coverScore(e.track) > _coverScore(cover)) cover = e.track;
      }
      final track =
          cover.id == base.track.id ||
              _coverScore(cover) <= _coverScore(base.track)
          ? base.track
          : TrackDto(
              id: base.track.id,
              title: base.track.title,
              artists: base.track.artists,
              album: base.track.album,
              durationSeconds: base.track.durationSeconds,
              thumbs: cover.thumbs,
              musicVideo: base.track.musicVideo,
              video: base.track.video,
              explicit: base.track.explicit,
            );
      base = PlayHistoryEntry(
        track: track,
        lastPlayed: base.lastPlayed,
        plays: plays,
      );
      out.add(base);
    }
    out.sort((a, b) => b.lastPlayed.compareTo(a.lastPlayed));
    return out;
  }
}

class ArtistStat {
  final String? id;
  final String name;
  final List<ThumbDto> thumbs;
  int plays;

  ArtistStat({
    required this.id,
    required this.name,
    required this.thumbs,
    required this.plays,
  });
}

/// Numbers for the profile page, from the listening history kept on the
/// phone (the last songs played, with how many times each).
class ProfileStats {
  final int plays;
  final int minutes;
  final List<ArtistStat> artists;
  final List<PlayHistoryEntry> tracks;

  const ProfileStats({
    required this.plays,
    required this.minutes,
    required this.artists,
    required this.tracks,
  });

  ArtistStat? get topArtist => artists.isEmpty ? null : artists.first;

  /// Clave de artista: sin mayúsculas, tildes ni espacios de más.
  static String artistKey(String name) {
    final k = TrackDedupe.normalize(name);
    return k.isEmpty ? name.trim().toLowerCase() : k;
  }

  factory ProfileStats.from(
    List<PlayHistoryEntry> rawEntries,
    TasteProfileDto? taste,
  ) {
    // Una canción con dos ids es una sola fila.
    final entries = PlayHistoryMerge.byTitleArtist(rawEntries);
    var plays = 0;
    var seconds = 0;
    final byArtist = <String, ArtistStat>{};
    // Photos of the artists picked in "Tus artistas favoritos", by name.
    final photos = <String, TasteArtistDto>{
      for (final a in [...?taste?.artists, ...?taste?.related])
        artistKey(a.name): a,
    };
    for (final e in entries) {
      plays += e.plays;
      seconds += e.plays * (e.track.durationSeconds ?? 180);
      if (e.track.artists.isEmpty) continue;
      final artist = e.track.artists.first;
      final name = artist.name.trim();
      if (name.isEmpty) continue;
      final key = artistKey(name);
      final known = photos[key];
      final stat = byArtist.putIfAbsent(
        key,
        () => ArtistStat(
          id: artist.id ?? known?.id,
          name: name,
          // Their photo when we have it, else the cover of their song.
          thumbs: known?.thumbs ?? e.track.thumbs,
          plays: 0,
        ),
      );
      stat.plays += e.plays;
    }
    final artists = byArtist.values.toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));
    final tracks = entries.toList()..sort((a, b) => b.plays.compareTo(a.plays));
    return ProfileStats(
      plays: plays,
      minutes: seconds ~/ 60,
      artists: artists.take(10).toList(),
      tracks: tracks.take(5).toList(),
    );
  }
}
