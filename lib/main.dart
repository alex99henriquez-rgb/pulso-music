import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'app/apple_music_theme.dart';
import 'controller/download_controller.dart';
import 'controller/home_controller.dart';
import 'controller/lyrics_controller.dart';
import 'controller/player_controller.dart';
import 'controller/playlist_controller.dart';
import 'controller/profile_controller.dart';
import 'controller/search_controller.dart';
import 'dao/apolo_audio_handler.dart';
import 'dao/art_dao.dart';
import 'dao/audio_proxy_dao.dart';
import 'dao/download_dao.dart';
import 'dao/innertube_dao.dart';
import 'dao/lyrics_dao.dart';
import 'dao/playlist_dao.dart';
import 'dao/profile_dao.dart';
import 'dao/stream_dao.dart';
import 'dao/telemetry_dao.dart';
import 'dao/ytm_dao.dart';
import 'view/root_shell.dart';

late final ApoloAudioHandler _globalAudioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);

  _globalAudioHandler = await AudioService.init(
    builder: () => ApoloAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'mx.com.softwarescobedo.apolo.channel.audio',
      androidNotificationChannelName: 'Apolo',
      androidNotificationChannelDescription: 'Controles de reproducción de Apolo',
      androidNotificationIcon: 'drawable/ic_stat_apolo',
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: true,
      notificationColor: AppleMusicTheme.accent,
    ),
  );

  runApp(AppleYtmApp(audioHandler: _globalAudioHandler));
}

class AppleYtmApp extends StatefulWidget {
  final ApoloAudioHandler? audioHandler;

  const AppleYtmApp({super.key, this.audioHandler});

  @override
  State<AppleYtmApp> createState() => _AppleYtmAppState();
}

class _AppleYtmAppState extends State<AppleYtmApp> with WidgetsBindingObserver {
  // DAOs
  late final ApoloAudioHandler _audioHandler;
  late final InnerTubeDao _innerTubeDao;
  late final YtmDao _ytmDao;
  late final StreamDao _streamDao;
  late final AudioProxyDao _audioProxyDao;
  late final LyricsDao _lyricsDao;
  late final ArtDao _artDao;
  late final DownloadDao _downloadDao;
  late final PlaylistDao _playlistDao;
  late final ProfileDao _profileDao;
  late final TelemetryDao _telemetryDao;

  // Controllers (MVC)
  late final HomeController _homeController;
  late final MusicSearchController _searchController;
  late final PlayerController _playerController;
  late final LyricsController _lyricsController;
  late final DownloadController _downloadController;
  late final PlaylistController _playlistController;
  late final ProfileController _profileController;

  Brightness _platformBrightness =
      WidgetsBinding.instance.platformDispatcher.platformBrightness;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncSystemOverlay(_platformBrightness);
    _audioHandler = widget.audioHandler ?? ApoloAudioHandler();
    _innerTubeDao = InnerTubeDao();
    _ytmDao = YtmDao(_innerTubeDao);
    _streamDao = StreamDao(_innerTubeDao);
    _audioProxyDao = AudioProxyDao(_streamDao);
    _lyricsDao = LyricsDao(_ytmDao);
    _artDao = ArtDao();
    _downloadDao = DownloadDao(_streamDao, _lyricsDao);
    _playlistDao = PlaylistDao();
    _profileDao = ProfileDao();

    _homeController = HomeController(_ytmDao);
    _searchController = MusicSearchController(_ytmDao);
    _playerController = PlayerController(
      _audioHandler,
      _streamDao,
      _audioProxyDao,
      _ytmDao,
      _downloadDao,
      _artDao,
    );
    _lyricsController = LyricsController(_lyricsDao, _downloadDao);
    _downloadController = DownloadController(_downloadDao);
    _playlistController = PlaylistController(_playlistDao);
    _profileController = ProfileController(
      _profileDao,
      _downloadController,
      _playerController,
      _playlistController,
    );
    _telemetryDao = TelemetryDao(
      _playerController,
      _profileController,
      _downloadController,
    );

    _profileController.init().then((_) {
      _telemetryDao.start();
      _homeController.refreshRecommendations(
        profileName: _profileController.activeProfile.name,
        profileDownloads: _downloadController.downloads,
        profilePlaylists: _playlistController.playlists,
      );
    });
  }

  @override
  void didChangePlatformBrightness() {
    final next = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (next != _platformBrightness) {
      setState(() => _platformBrightness = next);
      _syncSystemOverlay(next);
    }
  }

  void _syncSystemOverlay(Brightness brightness) {
    SystemChrome.setSystemUIOverlayStyle(
      brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _telemetryDao.setAppForeground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _telemetryDao.dispose();
    _homeController.dispose();
    _searchController.dispose();
    _playerController.dispose();
    _lyricsController.dispose();
    _downloadController.dispose();
    _playlistController.dispose();
    _profileController.dispose();
    // Do not dispose _audioProxyDao while background playback may still be streaming.
    if (!_audioHandler.player.playing) {
      _audioProxyDao.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = _platformBrightness == Brightness.dark;
    return PlaylistScope(
      controller: _playlistController,
      child: CupertinoApp(
        title: 'Apolo',
        debugShowCheckedModeBanner: false,
        theme: isDark ? AppleMusicTheme.darkTheme : AppleMusicTheme.lightTheme,
        home: RootShell(
          ytmDao: _ytmDao,
          homeController: _homeController,
          searchController: _searchController,
          playerController: _playerController,
          lyricsController: _lyricsController,
          downloadController: _downloadController,
          profileController: _profileController,
        ),
      ),
    );
  }
}
