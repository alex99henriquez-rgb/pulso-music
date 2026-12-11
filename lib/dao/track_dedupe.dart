import '../dto/track_dto.dart';

/// v1.0.4: quita canciones repetidas de las listas de Inicio («Volver a
/// escuchar», «Selecciones rápidas», «Éxitos olvidados»).
///
/// Una canción se considera repetida si ya apareció el mismo `id`/`videoId`
/// o el mismo título + artista normalizados (minúsculas, sin tildes, sin
/// puntuación, sin espacios extra ni sufijos como «(Official Video)»).
class TrackDedupe {
  TrackDedupe._();

  static const _accents = {
    'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a',
    'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
    'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i',
    'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o',
    'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u',
    'ñ': 'n', 'ç': 'c',
  };

  static String normalize(String s) {
    var t = s.toLowerCase();
    final b = StringBuffer();
    for (final ch in t.split('')) {
      b.write(_accents[ch] ?? ch);
    }
    t = b.toString();
    t = t.replaceAll(RegExp(r'[\(\[][^\)\]]*(official|video|audio|lyric|letra|visualizer|hd|4k|remaster)[^\)\]]*[\)\]]'), ' ');
    t = t.replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
    return t.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String titleArtistKey(TrackDto t) => '${normalize(t.title)}|${normalize(t.artistLine)}';

  /// Conserva la primera aparición de cada canción y el orden original.
  static List<TrackDto> unique(Iterable<TrackDto> tracks) {
    final ids = <String>{};
    final keys = <String>{};
    final out = <TrackDto>[];
    for (final t in tracks) {
      final key = titleArtistKey(t);
      if (t.id.isNotEmpty && !ids.add(t.id)) continue;
      if (key != '|' && !keys.add(key)) continue;
      out.add(t);
    }
    return out;
  }
}
