import 'package:apple_ytm/dao/spotify_web_dao.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Spotify web: TOTP', () {
    test('desofusca el secreto y genera el mismo código que el reproductor web', () {
      final k = SpotifyWebDao.decodeSecret(SpotifyWebDao.totpSecrets.first.$2);
      expect(SpotifyWebDao.totpSecrets.first.$1, 61);
      expect(
        String.fromCharCodes(k),
        '376136387538459893883312310911992847112448894410210511297108',
      );
      expect(SpotifyWebDao.totp(k, DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000, isUtc: true)), '371599');
      expect(SpotifyWebDao.totp(k, DateTime.fromMillisecondsSinceEpoch(1765400000 * 1000, isUtc: true)), '347341');
    });
  });

  group('Spotify web: respuestas GraphQL (pathfinder)', () {
    test('Me gusta (fetchLibraryTracks)', () {
      final liked = SpotifyWebDao.parseLiked({
        'data': {
          'me': {
            'library': {
              'tracks': {
                'items': [
                  {
                    'addedAt': '2026-01-01',
                    'track': {
                      '_uri': 'spotify:track:abc',
                      'data': {
                        '__typename': 'Track',
                        'name': 'Provenza',
                        'artists': {
                          'items': [
                            {'profile': {'name': 'Karol G'}},
                          ],
                        },
                        'duration': {'totalMilliseconds': 210000},
                      },
                    },
                  },
                  {
                    'track': {
                      '_uri': 'spotify:track:abc',
                      'data': {'__typename': 'Track', 'name': 'Provenza'},
                    },
                  },
                  {
                    'track': {
                      '_uri': 'spotify:episode:x',
                      'data': {'__typename': 'Episode', 'name': 'Podcast'},
                    },
                  },
                ],
              },
            },
          },
        },
      });
      expect(liked.length, 1);
      expect(liked.first.id, 'abc');
      expect(liked.first.title, 'Provenza');
      expect(liked.first.artists, ['Karol G']);
      expect(liked.first.durationMs, 210000);
    });

    test('Recientes (lista spotify:list:recents:page)', () {
      final (tracks, artists) = SpotifyWebDao.parseRecents({
        'data': {
          'lists': [
            {
              '__typename': 'List',
              'items': {
                'items': [
                  {
                    'item': {
                      '_uri': 'spotify:track:r1',
                      'data': {
                        '__typename': 'Track',
                        'name': 'Tusa',
                        'artists': {'items': [{'profile': {'name': 'Karol G'}}]},
                      },
                    },
                  },
                  {
                    'item': {
                      '_uri': 'spotify:artist:a1',
                      'data': {'__typename': 'Artist', 'profile': {'name': 'Feid'}},
                    },
                  },
                ],
              },
            },
          ],
        },
      });
      expect(tracks.map((t) => t.title), ['Tusa']);
      expect(artists, ['Feid']);
    });

    test('Playlists (libraryV3), perfil y sesión no autorizada', () {
      final pls = SpotifyWebDao.parseLibraryPlaylists({
        'data': {
          'me': {
            'libraryV3': {
              'items': [
                {
                  'item': {
                    '_uri': 'spotify:playlist:p1',
                    'data': {'__typename': 'Playlist', 'name': 'Gym', 'count': 12},
                  },
                },
                {
                  'item': {
                    '_uri': 'spotify:album:al',
                    'data': {'__typename': 'Album', 'name': 'Un álbum'},
                  },
                },
              ],
            },
          },
        },
      });
      expect(pls.length, 1);
      expect(pls.first.$1, 'p1');
      expect(pls.first.$2, 'Gym');
      expect(pls.first.$3, 12);
      expect(
        SpotifyWebDao.parseProfileName({
          'data': {'me': {'profile': {'name': 'Alex', 'username': 'alex'}}},
        }),
        'Alex',
      );
      expect(
        SpotifyWebDao.unauthorized({
          'data': {'me': null},
          'errors': [
            {'message': 'Exception while fetching data (/me) : User is not authorized'},
          ],
        }),
        isTrue,
      );
    });
  });
}
