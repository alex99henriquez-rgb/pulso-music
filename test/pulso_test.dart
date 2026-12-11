import 'package:apple_ytm/dao/spotify_import_dao.dart';
import 'package:apple_ytm/dao/ytm_dao.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Pulso: importar lista de texto', () {
    test('Artista - Canción, numeración y viñetas', () {
      final t = SpotifyImportDao.parseTextList('''
1. Karol G - Provenza
2) Bad Bunny – Tití Me Preguntó
• Shakira ft. Bizarrap - Music Sessions 53
Hips Don't Lie de Shakira
https://ignorar.com/link

Karol G - Provenza
''');
      expect(t.length, 4);
      expect(t[0].artists, ['Karol G']);
      expect(t[0].title, 'Provenza');
      expect(t[1].artists, ['Bad Bunny']);
      expect(t[1].title, 'Tití Me Preguntó');
      expect(t[2].artists, ['Shakira', 'Bizarrap']);
      expect(t[3].title, "Hips Don't Lie");
      expect(t[3].artists, ['Shakira']);
      expect(t[0].id, startsWith('txt_'));
    });

    test('álbum de Spotify', () {
      expect(
        SpotifyImportDao.parseAlbumId('https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy?si=x'),
        '4aawyAB9vmqN3uQ7FjRGTy',
      );
      expect(SpotifyImportDao.parseAlbumId('https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M'), isNull);
    });
  });

  test('YtmDao existe (compila con las APIs de cuenta)', () {
    expect(YtmDao, isNotNull);
  });
}
