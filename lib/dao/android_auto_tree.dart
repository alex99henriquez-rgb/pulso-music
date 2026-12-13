import 'package:audio_service/audio_service.dart';

import '../dto/track_dto.dart';

/// v1.0.9 · Árbol de navegación de Android Auto (estilo Spotify / YouTube
/// Music): 4 pestañas raíz con íconos, secciones agrupadas, tarjetas en
/// cuadrícula con portadas y arte propio para que ninguna salga vacía.

/// Estación de DJ (estilo real del usuario).
class AutoStation {
  /// `aa:style:<id>`.
  final String id;
  final String title;
  final String subtitle;

  /// Portada de uno de sus artistas top (http), o null para usar el arte propio.
  final String? artUrl;

  /// Nombre del drawable de arte propio.
  final String artAsset;
  const AutoStation({
    required this.id,
    required this.title,
    this.subtitle = 'Estación',
    this.artUrl,
    this.artAsset = AutoIds.artPulso,
  });
}

class AutoPlaylist {
  /// Id de la playlist (sin prefijo).
  final String id;
  final String name;
  final int count;
  final String? coverUrl;
  const AutoPlaylist({
    required this.id,
    required this.name,
    this.count = 0,
    this.coverUrl,
  });
}

class AutoIds {
  AutoIds._();

  static const package = 'com.nexodigital.pulsomusic';

  // Pestañas raíz.
  static const rootHome = 'root_home';
  static const rootLibrary = 'root_library';
  static const rootOffline = 'root_offline';
  static const rootDj = 'root_dj';
  static const roots = [rootHome, rootLibrary, rootOffline, rootDj];

  // Carpetas de canciones.
  static const recent = 'recent';
  static const downloads = 'downloads';
  static const liked = 'liked';
  static const forgotten = 'forgotten';
  static const discoveries = 'discoveries';
  static const replay = 'replay';

  /// v1.0.12: resultados de la lupa / micrófono de Android Auto.
  static const search = 'search';

  /// v1.0.13: la cola viva («A continuación») y la mezcla diaria del carro.
  static const upNext = 'upnext';
  static const carMix = 'carmix';
  static const folders = [
    recent,
    downloads,
    liked,
    forgotten,
    discoveries,
    replay,
    search,
    upNext,
    carMix,
  ];

  /// v1.0.13 · Modos de actividad del DJ (id → título, arte).
  static const activityPrefix = 'aa:dj:activity:';
  static const activities = <(String, String, String)>[
    ('manejo', 'Manejo', artDj),
    ('enfoque', 'Enfoque', artRelax),
    ('entreno', 'Entreno', artEnergy),
    ('chill', 'Chill', artRelax),
  ];

  // Acciones.
  static const djStart = 'aa:dj:start';
  static const djSwitch = 'aa:dj:switch';
  static const moodPrefix = 'aa:dj:mood:';
  static const stylePrefix = 'aa:style:';
  static const offlineAll = 'aa:offline:all';
  static const playlistPrefix = 'aa:playlist:';

  // Arte propio (res/drawable-nodpi/*.png).
  static const artDj = 'aa_art_dj';
  static const artDiscover = 'aa_art_discover';
  static const artOffline = 'aa_art_offline';
  static const artLiked = 'aa_art_liked';
  static const artForgotten = 'aa_art_forgotten';
  static const artRecent = 'aa_art_recent';
  static const artPulso = 'aa_art_pulso';
  static const artEnergy = 'aa_art_energy';
  static const artRelax = 'aa_art_relax';
  static const artStyles = [
    'rap',
    'regional',
    'urbano',
    'romantico',
    'rock',
    'electronica',
    'chill',
  ];
  static String artStyle(String styleId) =>
      artStyles.contains(styleId) ? 'aa_art_style_$styleId' : artPulso;

  /// Todos los drawables que hay que proteger en `res/raw/keep.xml`.
  static List<String> get allArt => [
    artDj,
    artDiscover,
    artOffline,
    artLiked,
    artForgotten,
    artRecent,
    artPulso,
    artEnergy,
    artRelax,
    for (final s in artStyles) 'aa_art_style_$s',
  ];

  static const tabIcons = {
    rootHome: 'ic_aa_tab_home',
    rootLibrary: 'ic_aa_tab_library',
    rootOffline: 'ic_aa_tab_offline',
    rootDj: 'ic_aa_tab_dj',
  };

  /// Ánimos del DJ que se piden desde el carro (id → título, arte).
  static const moods = <(String, String, String)>[
    ('energy', 'Más prendido', artEnergy),
    ('fresh', 'Solo descubrimientos', artDiscover),
    ('relax', 'Relajado', artRelax),
    ('forgotten', 'Éxitos olvidados', artForgotten),
  ];

  static Uri resource(String name) =>
      Uri.parse('android.resource://$package/drawable/$name');
}

class AutoTree {
  AutoTree._();

  // Claves oficiales de Android Auto (media browse).
  static const supportedKey = 'android.media.browse.CONTENT_STYLE_SUPPORTED';
  static const browsableKey =
      'android.media.browse.CONTENT_STYLE_BROWSABLE_HINT';
  static const playableKey = 'android.media.browse.CONTENT_STYLE_PLAYABLE_HINT';
  static const groupKey = 'android.media.browse.CONTENT_STYLE_GROUP_TITLE_HINT';

  /// v1.0.12: la raíz avisa a Android Auto que la app acepta búsquedas
  /// (muestra la lupa / el micrófono en la pantalla del carro).
  static const searchSupportedKey = 'android.media.browse.SEARCH_SUPPORTED';
  static const downloadKey = 'android.media.extra.DOWNLOAD_STATUS';
  static const list = 1;
  static const grid = 2;
  static const statusDownloaded = 2;

  static const homeGroupDj = 'DJ y tu vibra';
  static const homeGroupReplay = 'Volver a escuchar';
  static const homeGroupDiscover = 'Descubrimientos para ti';
  static const libGroupCollection = 'Tu colección';
  static const libGroupPlaylists = 'Tus playlists';
  static const offlineGroup = 'Listo sin internet';
  static const djGroup = 'Elige la vibra';

  /// Extras de un ítem: estilo de lista/cuadrícula (para sus hijos), título
  /// de sección y estado de descarga.
  static Map<String, dynamic> extras({
    int browsable = grid,
    int playable = grid,
    String? group,
    bool downloaded = false,
  }) => {
    supportedKey: true,
    browsableKey: browsable,
    playableKey: playable,
    groupKey: ?group,
    if (downloaded) downloadKey: statusDownloaded,
  };

  /// Id de un ítem de canción: `carpeta/idDeLaCanción`.
  static String itemId(String folder, String trackId) => '$folder/$trackId';

  static bool isFolder(String f) =>
      AutoIds.folders.contains(f) || f.startsWith('playlist:');

  /// (carpeta, idDeLaCanción); la carpeta es null si es solo el id de una
  /// canción.
  static (String?, String) parseItemId(String mediaId) {
    final i = mediaId.indexOf('/');
    if (i > 0) {
      final folder = mediaId.substring(0, i);
      if (isFolder(folder)) return (folder, mediaId.substring(i + 1));
    }
    return (null, mediaId);
  }

  static Uri? _trackArt(TrackDto t) {
    if (t.thumbs.isEmpty) return null;
    final url = t.thumbs.last.url;
    return url.startsWith('http') ? Uri.tryParse(url) : null;
  }

  /// Canción reproducible (con arte propio de respaldo para no quedar vacía).
  static MediaItem track(
    String folder,
    TrackDto t, {
    String? group,
    int playableHint = list,
    bool downloaded = false,
    String fallbackArt = AutoIds.artPulso,
  }) => MediaItem(
    id: itemId(folder, t.id),
    title: t.title,
    artist: t.artistLine,
    album: t.album?.name,
    duration: t.durationSeconds == null || t.durationSeconds! <= 0
        ? null
        : Duration(seconds: t.durationSeconds!),
    artUri: _trackArt(t) ?? AutoIds.resource(fallbackArt),
    playable: true,
    extras: extras(
      browsable: playableHint,
      playable: playableHint,
      group: group,
      downloaded: downloaded,
    ),
  );

  /// Pestaña raíz (navegable) con su ícono blanco.
  static MediaItem tab(String id, String title) => MediaItem(
    id: id,
    title: title,
    artUri: AutoIds.resource(AutoIds.tabIcons[id]!),
    playable: false,
    extras: extras(
      browsable: id == AutoIds.rootLibrary ? grid : list,
      playable: id == AutoIds.rootOffline ? list : grid,
    ),
  );

  /// Tarjeta que se toca para reproducir (DJ, estación, ánimo, todo offline).
  static MediaItem card(
    String id,
    String title,
    String art, {
    String? subtitle,
    Uri? artUri,
    String? group,
  }) => MediaItem(
    id: id,
    title: title,
    artist: subtitle,
    artUri: artUri ?? AutoIds.resource(art),
    playable: true,
    extras: extras(group: group),
  );

  /// Tarjeta navegable (colección, playlist).
  static MediaItem folderCard(
    String id,
    String title,
    String art, {
    String? subtitle,
    Uri? artUri,
    String? group,
  }) => MediaItem(
    id: id,
    title: title,
    artist: subtitle,
    artUri: artUri ?? AutoIds.resource(art),
    playable: false,
    extras: extras(browsable: list, playable: list, group: group),
  );

  static const folderTitles = {
    AutoIds.recent: 'Recientes',
    AutoIds.downloads: 'Descargadas',
    AutoIds.liked: 'Me gusta',
    AutoIds.forgotten: 'Éxitos olvidados',
    AutoIds.discoveries: 'Descubrimientos para ti',
    AutoIds.replay: 'Volver a escuchar',
    AutoIds.upNext: 'A continuación',
    AutoIds.carMix: 'Mezcla diaria del carro',
  };

  static const _folderArt = {
    AutoIds.recent: AutoIds.artRecent,
    AutoIds.downloads: AutoIds.artOffline,
    AutoIds.liked: AutoIds.artLiked,
    AutoIds.forgotten: AutoIds.artForgotten,
    AutoIds.discoveries: AutoIds.artDiscover,
    AutoIds.replay: AutoIds.artRecent,
    AutoIds.upNext: AutoIds.artDj,
    AutoIds.carMix: AutoIds.artOffline,
  };

  static String folderArt(String folder) =>
      _folderArt[folder] ?? AutoIds.artPulso;

  // ---------------------------------------------------------------- Árbol

  static List<MediaItem> roots() => [
    tab(AutoIds.rootHome, 'Inicio'),
    tab(AutoIds.rootLibrary, 'Biblioteca'),
    tab(AutoIds.rootOffline, 'Sin conexión'),
    tab(AutoIds.rootDj, 'DJ Pulso'),
  ];

  static MediaItem _stationCard(AutoStation s, String group) => card(
    s.id,
    s.title,
    s.artAsset,
    subtitle: s.subtitle,
    artUri: s.artUrl != null && s.artUrl!.startsWith('http')
        ? Uri.tryParse(s.artUrl!)
        : null,
    group: group,
  );

  static MediaItem _mood(String id, String group, {String? title}) {
    final m = AutoIds.moods.firstWhere((e) => e.$1 == id);
    return card(
      '${AutoIds.moodPrefix}${m.$1}',
      title ?? m.$2,
      m.$3,
      subtitle: 'DJ Pulso',
      group: group,
    );
  }

  static List<MediaItem> home({
    required List<AutoStation> stations,
    required List<TrackDto> replay,
    required List<TrackDto> discoveries,
    int stationLimit = 4,
    int tracksLimit = 12,
  }) => [
    card(
      AutoIds.djStart,
      'DJ Pulso',
      AutoIds.artDj,
      subtitle: 'Iniciar DJ',
      group: homeGroupDj,
    ),
    for (final s in stations.take(stationLimit)) _stationCard(s, homeGroupDj),
    _mood('energy', homeGroupDj, title: 'Con energía'),
    _mood('relax', homeGroupDj, title: 'Para relajarse'),
    for (final t in replay.take(tracksLimit))
      track(
        AutoIds.replay,
        t,
        group: homeGroupReplay,
        playableHint: grid,
        fallbackArt: AutoIds.artRecent,
      ),
    for (final t in discoveries.take(tracksLimit))
      track(
        AutoIds.discoveries,
        t,
        group: homeGroupDiscover,
        playableHint: grid,
        fallbackArt: AutoIds.artDiscover,
      ),
  ];

  static List<MediaItem> library({required List<AutoPlaylist> playlists}) => [
    for (final f in const [AutoIds.liked, AutoIds.recent, AutoIds.forgotten])
      folderCard(
        f,
        folderTitles[f]!,
        folderArt(f),
        subtitle: 'Tu colección',
        group: libGroupCollection,
      ),
    for (final p in playlists)
      folderCard(
        '${AutoIds.playlistPrefix}${p.id}',
        p.name,
        AutoIds.artPulso,
        subtitle: p.count > 0 ? '${p.count} canciones' : 'Playlist',
        artUri: p.coverUrl != null && p.coverUrl!.startsWith('http')
            ? Uri.tryParse(p.coverUrl!)
            : null,
        group: libGroupPlaylists,
      ),
  ];

  static List<MediaItem> offline({
    required List<TrackDto> downloads,
    int limit = 100,
    int carMix = 0,
  }) => [
    // v1.0.13: «Mezcla diaria del carro» (lista sin internet).
    if (carMix > 0)
      folderCard(
        AutoIds.carMix,
        'Mezcla diaria del carro',
        AutoIds.artOffline,
        subtitle: '$carMix canciones listas',
        group: offlineGroup,
      ),
    card(
      AutoIds.offlineAll,
      'Reproducir todo sin conexión',
      AutoIds.artOffline,
      subtitle: downloads.isEmpty
          ? 'Aún no hay descargas'
          : '${downloads.length} canciones descargadas',
      group: offlineGroup,
    ),
    for (final t in downloads.take(limit))
      track(
        AutoIds.downloads,
        t,
        group: offlineGroup,
        downloaded: true,
        fallbackArt: AutoIds.artOffline,
      ),
  ];

  static List<MediaItem> dj({
    required List<AutoStation> stations,
    int upNext = 0,
  }) => [
    card(
      AutoIds.djStart,
      'Iniciar DJ Pulso',
      AutoIds.artDj,
      subtitle: 'Sets con tu música',
      group: djGroup,
    ),
    card(
      AutoIds.djSwitch,
      'Cambiar vibra',
      AutoIds.artPulso,
      subtitle: 'Salta a otro set',
      group: djGroup,
    ),
    // v1.0.13: la cola viva navegable (tocar una canción salta a ella).
    if (upNext > 0)
      folderCard(
        AutoIds.upNext,
        'A continuación',
        AutoIds.artDj,
        subtitle: '$upNext canciones en la cola',
        group: djGroup,
      ),
    for (final s in stations) _stationCard(s, djGroup),
    for (final m in AutoIds.moods) _mood(m.$1, djGroup),
    // v1.0.13: modos rápidos de actividad.
    for (final a in AutoIds.activities)
      card(
        '${AutoIds.activityPrefix}${a.$1}',
        a.$2,
        a.$3,
        subtitle: 'Modo DJ',
        group: djActivityGroup,
      ),
  ];

  static const djActivityGroup = 'Modos de actividad';

  /// Canciones de una carpeta o playlist.
  static List<MediaItem> folder(String folder, List<TrackDto> tracks) => [
    for (final t in tracks)
      track(
        folder,
        t,
        group: folderTitles[folder],
        downloaded: folder == AutoIds.downloads,
        fallbackArt: folderArt(folder),
      ),
  ];
}
