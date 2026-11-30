import 'track_dto.dart';

/// A song as listed by Spotify (metadata only, Spotify never gives us audio).
class SpotifyTrackDto {
  final String id; // bare Spotify track id (no `spotify:track:` prefix)
  final String title;
  final List<String> artists;
  final int durationMs;
  final bool explicit;

  const SpotifyTrackDto({
    required this.id,
    required this.title,
    required this.artists,
    required this.durationMs,
    this.explicit = false,
  });

  String get artistLine => artists.join(', ');
  int get durationSeconds => (durationMs / 1000).round();
}

/// A public Spotify playlist read from its embed page.
class SpotifyPlaylistDto {
  final String id;
  final String name;
  final String owner;
  final String? coverUrl;
  final List<SpotifyTrackDto> tracks;

  const SpotifyPlaylistDto({
    required this.id,
    required this.name,
    required this.owner,
    required this.coverUrl,
    required this.tracks,
  });

  /// Spotify's embed stops at 100 songs; bigger playlists come back cut.
  bool get maybeTruncated => tracks.length >= 100;
}

enum ImportMatchStatus { pending, matched, review, notFound }

/// One row of the import: the Spotify song and what we found for it.
class ImportItemDto {
  final SpotifyTrackDto spotify;
  final ImportMatchStatus status;

  /// Up to 3 best YouTube Music candidates, best first.
  final List<TrackDto> candidates;

  /// Song that will go into the playlist (null = skipped / not found).
  final TrackDto? chosen;
  final double score;
  final bool fromCache;

  const ImportItemDto({
    required this.spotify,
    this.status = ImportMatchStatus.pending,
    this.candidates = const [],
    this.chosen,
    this.score = 0,
    this.fromCache = false,
  });

  ImportItemDto copyWith({
    ImportMatchStatus? status,
    List<TrackDto>? candidates,
    TrackDto? chosen,
    bool clearChosen = false,
    double? score,
    bool? fromCache,
  }) =>
      ImportItemDto(
        spotify: spotify,
        status: status ?? this.status,
        candidates: candidates ?? this.candidates,
        chosen: clearChosen ? null : (chosen ?? this.chosen),
        score: score ?? this.score,
        fromCache: fromCache ?? this.fromCache,
      );
}
