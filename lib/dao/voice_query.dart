import '../dto/track_dto.dart';
import 'track_dedupe.dart';

/// v1.0.5: una petición de voz («Hey Google, reproduce … en Pulso Music»)
/// ya interpretada. Llega de Android como `MEDIA_PLAY_FROM_SEARCH` (intent) o
/// como `playFromSearch` de la sesión de medios (Asistente, Android Auto).
class VoiceRequest {
  /// Texto final a buscar (vacío = «pon música»).
  final String text;
  final String? title;
  final String? artist;
  final String? album;

  /// El asistente pidió un artista (no una canción concreta).
  final bool artistFocus;

  const VoiceRequest({this.text = '', this.title, this.artist, this.album, this.artistFocus = false});

  bool get isEmpty => text.trim().isEmpty;

  @override
  String toString() => 'VoiceRequest("$text", artistFocus: $artistFocus)';
}

class VoiceQuery {
  VoiceQuery._();

  // Claves de MediaStore / SearchManager que manda Android.
  static const kTitle = 'android.intent.extra.title';
  static const kArtist = 'android.intent.extra.artist';
  static const kAlbum = 'android.intent.extra.album';
  static const kFocus = 'android.intent.extra.focus';
  static const kGenre = 'android.intent.extra.genre';
  static const kPlaylist = 'android.intent.extra.playlist';
  static const kQuery = 'query';

  static const _artistFocus = 'vnd.android.cursor.item/artist';

  /// Frases que no son una búsqueda: equivalen a «pon música».
  static const _generic = {
    '', 'musica', 'music', 'algo', 'something', 'una cancion', 'una canción', 'canciones', 'songs',
    'mi musica', 'my music', 'cualquier cosa', 'lo que sea',
  };

  /// Combina query + extras (título, artista, álbum) en un texto de búsqueda:
  /// título + artista si ambos vienen; si no, lo que haya; si no, `query`.
  static VoiceRequest parse(String? query, [Map<String, dynamic>? extras]) {
    String? s(Object? v) {
      final t = v?.toString().trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    final title = s(extras?[kTitle]);
    final artist = s(extras?[kArtist]);
    final album = s(extras?[kAlbum]);
    final extraQuery = s(extras?[kQuery]);
    final genre = s(extras?[kGenre]);
    final playlist = s(extras?[kPlaylist]);
    final focus = s(extras?[kFocus]);
    final raw = clean(s(query) ?? extraQuery ?? '');

    String text;
    if (title != null && artist != null) {
      text = '$title $artist';
    } else if (title != null) {
      text = album != null ? '$title $album' : title;
    } else if (artist != null && album != null) {
      text = '$artist $album';
    } else if (artist != null) {
      text = artist;
    } else if (album != null) {
      text = album;
    } else if (raw.isNotEmpty) {
      text = raw;
    } else {
      text = playlist ?? genre ?? '';
    }
    text = clean(text);
    if (_generic.contains(TrackDedupe.normalize(text))) text = '';

    final artistFocus = focus == _artistFocus || (title == null && album == null && artist != null);
    return VoiceRequest(text: text, title: title, artist: artist, album: album, artistFocus: artistFocus);
  }

  /// Quita muletillas que a veces se cuelan: «… en Pulso Music», «reproduce …».
  static String clean(String input) {
    var t = input.trim();
    t = t.replaceAll(
        RegExp(r'\s+(en|con|on|in|using|usando|desde|from)\s+pulso(\s+music)?\s*$', caseSensitive: false), '');
    t = t.replaceFirst(
        RegExp(r'^(reproduce|reproducir|pon|poner|ponme|play|escuchar|toca|tocar)\s+', caseSensitive: false), '');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

/// Qué tan bien coincide una canción con lo que se pidió.
class VoiceMatch {
  VoiceMatch._();

  static List<String> tokens(String s) =>
      TrackDedupe.normalize(s).split(' ').where((w) => w.isNotEmpty).toList();

  /// 0..1: fracción de palabras pedidas que aparecen en título + artista.
  /// Una coincidencia exacta de título vale 1.
  static double score(TrackDto t, String query) {
    final q = tokens(query);
    if (q.isEmpty) return 0;
    final title = TrackDedupe.normalize(t.title);
    if (title == TrackDedupe.normalize(query)) return 1;
    final hay = <String>{...tokens(t.title), ...tokens(t.artistLine)};
    var found = 0;
    for (final w in q) {
      if (hay.contains(w)) found++;
    }
    return found / q.length;
  }

  /// Coincidencia «muy fuerte»: todas las palabras (≥2) o título exacto.
  static bool isStrong(TrackDto t, String query) {
    final q = tokens(query);
    if (q.isEmpty) return false;
    final sc = score(t, query);
    return sc >= 1 && (q.length >= 2 || TrackDedupe.normalize(t.title) == TrackDedupe.normalize(query));
  }

  static TrackDto? best(Iterable<TrackDto> tracks, String query, {double minScore = 0}) {
    TrackDto? bestT;
    var bestS = -1.0;
    for (final t in tracks) {
      final sc = score(t, query);
      if (sc > bestS) {
        bestS = sc;
        bestT = t;
      }
    }
    return bestS >= minScore ? bestT : null;
  }
}
