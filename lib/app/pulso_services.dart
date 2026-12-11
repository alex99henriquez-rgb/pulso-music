import '../controller/discovery_controller.dart';
import '../controller/dj_controller.dart';
import '../controller/download_controller.dart';
import '../controller/listening_stats_controller.dart';
import '../controller/play_history_controller.dart';
import '../controller/player_controller.dart';
import '../controller/playlist_controller.dart';
import '../controller/profile_controller.dart';
import '../controller/taste_signals_controller.dart';
import '../controller/spotify_account_controller.dart';
import '../controller/ytm_account_controller.dart';
import '../dao/ytm_dao.dart';

/// Acceso único a los controladores de la app para las pantallas nuevas de
/// Pulso Music (DJ Pulso, Tu Pulso, Importador, Respaldo) sin tener que pasar
/// cada dependencia por todo el árbol de widgets. Se llena en `main.dart`.
class PulsoServices {
  PulsoServices._(
    this.ytm,
    this.player,
    this.downloads,
    this.playlists,
    this.history,
    this.profiles,
    this.stats,
    this.dj,
    this.taste,
    this.account,
    this.spotify,
    this.discovery,
  );

  final YtmDao ytm;
  final PlayerController player;
  final DownloadController downloads;
  final PlaylistController playlists;
  final PlayHistoryController history;
  final ProfileController profiles;
  final ListeningStatsController stats;
  final DjController dj;
  final TasteSignalsController taste;
  final YtmAccountController account;
  final SpotifyAccountController spotify;

  /// v1.0.6: descubrimientos y estaciones por estilo (null en tests).
  final DiscoveryController? discovery;

  static PulsoServices? _instance;
  static PulsoServices get I {
    final i = _instance;
    if (i == null) throw StateError('PulsoServices no inicializado');
    return i;
  }

  static bool get ready => _instance != null;

  static void init({
    required YtmDao ytm,
    required PlayerController player,
    required DownloadController downloads,
    required PlaylistController playlists,
    required PlayHistoryController history,
    required ProfileController profiles,
    required ListeningStatsController stats,
    required DjController dj,
    required TasteSignalsController taste,
    required YtmAccountController account,
    required SpotifyAccountController spotify,
    DiscoveryController? discovery,
  }) {
    _instance = PulsoServices._(
      ytm,
      player,
      downloads,
      playlists,
      history,
      profiles,
      stats,
      dj,
      taste,
      account,
      spotify,
      discovery,
    );
  }
}
