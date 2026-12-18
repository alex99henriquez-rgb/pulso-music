import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';

import 'controller/cloud_sync_controller.dart';
import 'controller/car_daily_mix.dart';
import 'controller/smart_download_controller.dart';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'app/apple_music_theme.dart';
import 'app/pulso_services.dart';
import 'controller/discovery_controller.dart';
import 'controller/dj_controller.dart';
import 'controller/listening_stats_controller.dart';
import 'controller/taste_signals_controller.dart';
import 'controller/spotify_account_controller.dart';
import 'controller/ytm_account_controller.dart';
import 'controller/community_notice_controller.dart';
import 'controller/download_controller.dart';
import 'controller/home_controller.dart';
import 'controller/local_music_controller.dart';
import 'controller/lyrics_controller.dart';
import 'controller/play_history_controller.dart';
import 'controller/player_controller.dart';
import 'controller/playlist_controller.dart';
import 'controller/profile_controller.dart';
import 'controller/search_controller.dart';
import 'dao/apolo_audio_handler.dart';
import 'dao/auto_search.dart';
import 'dto/track_dto.dart';
import 'dao/auto_command_gate.dart';
import 'dao/art_dao.dart';
import 'dao/audio_proxy_dao.dart';
import 'dao/backup_dao.dart';
import 'dao/easter_egg_dao.dart';
import 'dao/download_dao.dart';
import 'dao/error_report_dao.dart';
import 'dao/home_widget_dao.dart';
import 'dao/innertube_dao.dart';
import 'dao/lyrics_dao.dart';
import 'dao/playlist_dao.dart';
import 'dao/forgotten_hits.dart';
import 'dao/dj_modes.dart';
import 'dao/dj_sets.dart';
import 'dao/android_auto_tree.dart';
import 'dao/taste_signals_dao.dart';
import 'dao/profile_dao.dart';
import 'dao/storage_access_dao.dart';
import 'dao/stream_dao.dart';
import 'dao/telemetry_dao.dart';
import 'dao/update_dao.dart';
import 'dao/voice_search_dao.dart';
import 'dao/ytm_dao.dart';
import 'controller/voice_command_controller.dart';
import 'view/root_shell.dart';

late final ApoloAudioHandler _globalAudioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorReportDao.install();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);

  // just_audio has no native Linux backend: route it through media_kit (libmpv).
  if (Platform.isLinux) JustAudioMediaKit.ensureInitialized(linux: true);

  // audio_service only has Android/iOS/macOS/web backends; on desktop the
  // handler is used directly (no system notification).
  if (!(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
    _globalAudioHandler = ApoloAudioHandler();
    runApp(AppleYtmApp(audioHandler: _globalAudioHandler));
    return;
  }

  _globalAudioHandler = await AudioService.init(
    builder: () => ApoloAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.nexodigital.pulsomusic.channel.audio',
      androidNotificationChannelName: 'Pulso Music',
      androidNotificationChannelDescription:
          'Controles de reproducción de Pulso',
      androidNotificationIcon: 'drawable/ic_stat_pulso',
      // v1.0.9: estilo de contenido de Android Auto (tarjetas en cuadrícula).
      androidBrowsableRootExtras: {
        // v1.0.12: lupa y dictado en la pantalla de Android Auto.
        AutoTree.searchSupportedKey: true,
        AndroidContentStyle.supportedKey: true,
        AndroidContentStyle.browsableHintKey:
            AndroidContentStyle.gridItemHintValue,
        AndroidContentStyle.playableHintKey:
            AndroidContentStyle.gridItemHintValue,
      },
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: true,
      notificationColor: AppleMusicTheme.accent,
    ),
  );

  // Home-screen widget mirrors the audio handler (now playing + controls).
  HomeWidgetDao(_globalAudioHandler).start();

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
  late final VoiceCommandController _voiceController;
  late final DiscoveryController _discoveryController;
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
  late final PlayHistoryController _historyController;
  late final CommunityNoticeController _noticeController;
  late final ListeningStatsController _statsController;
  late final DjController _djController;
  late final TasteSignalsController _tasteController;
  late final YtmAccountController _accountController;
  late final SpotifyAccountController _spotifyController;
  late final Future<void> _initFuture;
  final AutoCommandGate _autoGate = AutoCommandGate();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _audioHandler = widget.audioHandler ?? ApoloAudioHandler();
    _innerTubeDao = InnerTubeDao();
    _ytmDao = YtmDao(_innerTubeDao);
    _streamDao = StreamDao(_innerTubeDao)
      ..substituteSearch = (q) => _ytmDao.searchTracks(q);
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
    _historyController = PlayHistoryController(
      _playerController,
      _profileController,
    );
    _telemetryDao = TelemetryDao(
      _playerController,
      _profileController,
      _downloadController,
    );

    _noticeController = CommunityNoticeController(_playerController);
    _statsController = ListeningStatsController(
      _playerController,
      _profileController,
    );
    _djController = DjController(
      _ytmDao,
      _playerController,
      _historyController,
      _playlistController,
    );
    _tasteController = TasteSignalsController(
      _playerController,
      _profileController,
      _playlistController,
      _downloadController,
    );
    _accountController = YtmAccountController(
      _innerTubeDao,
      _ytmDao,
      _historyController,
    );
    _spotifyController = SpotifyAccountController(
      _ytmDao,
      _playlistController,
      _downloadController,
    );
    _discoveryController = DiscoveryController(
      _ytmDao,
      _historyController,
      _downloadController,
      _profileController,
      _playerController,
      _playlistController,
    );
    PulsoServices.init(
      ytm: _ytmDao,
      player: _playerController,
      downloads: _downloadController,
      playlists: _playlistController,
      history: _historyController,
      profiles: _profileController,
      stats: _statsController,
      dj: _djController,
      taste: _tasteController,
      account: _accountController,
      spotify: _spotifyController,
      discovery: _discoveryController,
    );

    // "Buscar" without internet looks through the songs on the phone.
    _searchController.offlineLibrary = () async {
      final local = LocalMusicController.instance;
      await local.init();
      return [
        for (final d in _downloadController.downloads) d.track,
        ...local.tracks,
      ];
    };

    // Star in the notification / lock screen.
    _audioHandler.onToggleFavorite = _toggleFavoriteFromSystem;
    // v1.0.8 · botones de Android Auto / notificación: Me gusta, No me gusta
    // y Cambiar vibra.
    _audioHandler.onToggleLike = () async {
      final t = _playerController.currentTrack;
      if (t == null) return;
      await _tasteController.toggleLike(t);
      _syncFavoriteStar();
    };
    _audioHandler.onDislike = () async {
      final t = _playerController.currentTrack;
      if (t == null) return;
      if (_tasteController.isDisliked(t)) {
        // Ya estaba marcada: solo pasar a la siguiente.
        await _playerController.skipNext();
      } else {
        // Lógica existente: guarda «No me gusta», quita de favoritos y de lo
        // que viene, y salta a la siguiente si es la que suena.
        await _tasteController.toggleDislike(t);
      }
      _syncFavoriteStar();
    };
    _audioHandler.onDjSwitchVibe = () => _autoGate.run(_initFuture, () async {
      final dj = _djController;
      if (dj.changing || dj.building) return;
      if (dj.active) {
        await dj.changeVibra();
      } else {
        await dj.start();
      }
    }, maxWait: const Duration(seconds: 10));
    void syncAutoControls() {
      final t = _playerController.currentTrack;
      _audioHandler.setLiked(t != null && _tasteController.isLiked(t));
      _audioHandler.setDjActive(_djController.active);
    }

    _playerController.addListener(syncAutoControls);
    _tasteController.addListener(syncAutoControls);
    _djController.addListener(syncAutoControls);
    TasteSignals.I.addListener(syncAutoControls);
    _playlistController.addListener(syncAutoControls);
    syncAutoControls();
    _playerController.addListener(_syncFavoriteStar);
    // v1.0.16
    _audioHandler.onBeforeTaskRemoved = () =>
        _playerController.saveResumeState(force: true);
    _playlistController.addListener(_syncFavoriteStar);

    ErrorReportDao.userName = () => _profileController.activeProfile.name;
    _lyricsController.userName = () => _profileController.activeProfile.name;
    ErrorReportDao.currentSong = () {
      final t = _playerController.currentTrack;
      if (t == null) return null;
      return '${t.title} - ${t.artistLine} (${t.isLocal ? 'local' : t.id})';
    };

    _initFuture = _initAppData();
    _playerController.bindRestoreGate(() => _initFuture);

    // v1.0.5: «Hey Google, reproduce … en Pulso Music» (MEDIA_PLAY_FROM_SEARCH
    // y playFromSearch de la sesión de medios: Asistente, Android Auto).
    _voiceController = VoiceCommandController(
      localTracks: () => [
        for (final d in _downloadController.downloads) d.track,
        ...LocalMusicController.instance.tracks,
      ],
      searchOnline: (q) => _ytmDao.searchTracks(q),
      play: (t, queue) => _playerController.playTrack(
        t,
        contextQueue: queue.length > 1 ? queue : null,
      ),
      resume: () async {
        if (_playerController.currentTrack == null) return false;
        if (!_playerController.isPlaying) await _audioHandler.play();
        return true;
      },
      startDj: () => _djController.start(),
      notify: (m) => _playerController.showNotice(m),
    );
    Future<void> voice(String q, Map<String, dynamic>? e) => _autoGate.run(
      _initFuture,
      () => _voiceController.handle(q, e),
      maxWait: const Duration(seconds: 10),
    );

    // v1.0.9 · Android Auto: Inicio, Biblioteca, Sin conexión y DJ Pulso.
    _audioHandler.autoTracks = (folder) {
      switch (folder) {
        // v1.0.13: la cola viva y la mezcla diaria del carro.
        case AutoIds.upNext:
          return _playerController.upcoming
              .take(ApoloAudioHandler.autoLimit)
              .toList();
        case AutoIds.carMix:
          return CarDailyMixService.I.readyTracks;
        case AutoIds.recent:
          return _historyController.recentTracks(
            limit: ApoloAudioHandler.autoLimit,
          );
        case AutoIds.downloads:
          final list = [..._downloadController.downloads]
            ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
          return [for (final d in list) d.track];
        case AutoIds.liked:
          return [
            for (final p in _playlistController.playlists)
              if (p.id == PlaylistDao.favoritesId) ...p.tracks,
            ...TasteSignals.I.likedTracks,
          ];
        case AutoIds.replay:
          // «Volver a escuchar»: lo reciente y tus Me gusta, mezclados.
          final recent = _historyController.recentTracks(limit: 8);
          final liked = [
            for (final p in _playlistController.playlists)
              if (p.id == PlaylistDao.favoritesId) ...p.tracks,
            ...TasteSignals.I.likedTracks,
          ];
          final seen = <String>{};
          return [
            for (final t in [...recent, ...liked])
              if (!TasteSignals.I.isBlocked(t) && seen.add(t.id)) t,
          ].take(12).toList();
        case AutoIds.discoveries:
          return _discoveryController.freshPool.take(12).toList();
        case AutoIds.forgotten:
          final now = DateTime.now();
          final cut = now.subtract(const Duration(days: 14));
          final entries = _historyController.entries;
          return ForgottenHits.compute(
            liked: [
              ..._accountController.liked,
              for (final p in _playlistController.playlists)
                if (p.id == PlaylistDao.favoritesId) ...p.tracks,
            ],
            ytmHistory: _accountController.historyTracks,
            pulsoHistory: [
              for (final e in entries) (e.track, e.plays, e.lastPlayed),
            ],
            recentPulsoIds: {
              for (final e in entries)
                if (e.lastPlayed.isAfter(cut)) e.track.id,
            },
            isDisliked: TasteSignals.I.isDisliked,
            limit: 40,
          );
      }
      if (folder.startsWith('playlist:')) {
        final id = folder.substring('playlist:'.length);
        for (final p in _playlistController.playlists) {
          if (p.id == id) return p.tracks;
        }
      }
      return const [];
    };
    _audioHandler.autoStations = () {
      final out = <AutoStation>[];
      for (final c in _discoveryController.styles.clusters) {
        String? art;
        for (final t in c.seeds) {
          if (t.thumbs.isNotEmpty && t.thumbs.last.url.startsWith('http')) {
            art = t.thumbs.last.url;
            break;
          }
        }
        out.add(
          AutoStation(
            id: '${AutoIds.stylePrefix}${c.style.id}',
            title: c.style.short,
            subtitle: 'Estación',
            artUrl: art,
            artAsset: AutoIds.artStyle(c.style.id),
          ),
        );
      }
      return out;
    };
    _audioHandler.autoPlaylists = () => [
      for (final p in _playlistController.playlists)
        if (p.id != PlaylistDao.favoritesId && p.tracks.isNotEmpty)
          AutoPlaylist(
            id: p.id,
            name: p.name,
            count: p.tracks.length,
            coverUrl: p.thumbs.isNotEmpty
                ? p.thumbs.last.url
                : (p.tracks.first.thumbs.isNotEmpty
                      ? p.tracks.first.thumbs.last.url
                      : null),
          ),
    ];
    // v1.0.11: la carpeta ya trae sus canciones; suena casi al instante
    // aunque la app siga cargando (tope corto) y solo cuenta el último toque.
    _audioHandler.onAutoPlayQueue = (queue, index) => _autoGate.run(
      _initFuture,
      () => _playerController.playQueue(queue, startIndex: index),
      maxWait: const Duration(seconds: 4),
    );
    // v1.0.13 · Cola nativa del MediaSession siempre sincronizada (Android
    // Auto muestra las próximas canciones y se puede saltar a cualquiera).
    _playerController.addListener(
      () => _audioHandler.syncQueue(
        _playerController.queue,
        _playerController.currentIndex,
      ),
    );
    _audioHandler.onSkipToQueueItem = (offset) async {
      if (offset <= 0) return;
      await _playerController.jumpToIndex(
        _playerController.currentIndex + offset,
      );
    };
    _audioHandler.onAutoCommand = (cmd) => _autoGate.run(
      _initFuture,
      () => _runAutoCommand(cmd),
      maxWait: const Duration(seconds: 10),
    );
    _audioHandler.onPlayFromSearch = voice;
    // v1.0.12 · Lupa / micrófono de Android Auto: biblioteca primero
    // (suena sin internet), luego YouTube Music; funciona sin abrir la app.
    _audioHandler.autoSearch = (q) async {
      try {
        await _initFuture.timeout(const Duration(seconds: 4));
      } catch (_) {}
      final local = <TrackDto>[
        for (final d in _downloadController.downloads) d.track,
        ...LocalMusicController.instance.tracks,
        for (final p in _playlistController.playlists)
          if (p.id == PlaylistDao.favoritesId) ...p.tracks,
        ...TasteSignals.I.likedTracks,
        ..._historyController.recentTracks(limit: 200),
      ];
      return AutoSearch.resolve(
        q,
        local: local,
        online: (text) => _ytmDao.searchTracks(text),
        isExcluded: (t) =>
            TasteSignals.I.isDisliked(t.id) || TasteSignals.I.isBlocked(t),
      );
    };

    VoiceSearchDao.onVoiceQuery = (q, e) => unawaited(voice(q, e));
    unawaited(() async {
      try {
        await _initFuture;
      } catch (_) {}
      final pending = await VoiceSearchDao.consumePending();
      if (pending != null)
        unawaited(_voiceController.handle(pending.$1, pending.$2));
    }());
  }

  /// Órdenes del DJ desde el carro: dj:start, dj:switch, dj:mood:<ánimo> y
  /// style:<id>.
  Future<void> _runAutoCommand(String cmd) async {
    final dj = _djController;
    if (cmd == 'dj:start') return dj.start();
    if (cmd == 'dj:switch') {
      return dj.active ? dj.changeVibra() : dj.start();
    }
    if (cmd.startsWith('dj:mood:')) {
      final kind = switch (cmd.substring('dj:mood:'.length)) {
        'energy' => DjKind.energy,
        'fresh' => DjKind.fresh,
        'relax' => DjKind.relax,
        'forgotten' => DjKind.forgotten,
        _ => null,
      };
      if (kind != null) return dj.request(DjRequest(kind));
    }
    if (cmd.startsWith('dj:activity:')) {
      final a = DjActivity.parse(cmd.substring('dj:activity:'.length));
      if (a != null) return dj.startActivity(a);
    }
    if (cmd.startsWith('style:')) {
      return dj.request(
        DjRequest(DjKind.style, styleId: cmd.substring('style:'.length)),
      );
    }
  }

  Future<void> _initAppData() async {
    // Restore local DB & configuration from persistent backup if app storage was
    // reset during an update or reinstall. Wait until the user answered the
    // storage-access prompt so the public backup folder is readable.
    await UpdateDao.loadInstalledVersion();
    // v1.0.11: ya no se espera a la hoja del permiso (Android Auto arranca
    // sin pantalla y nunca la respondía); solo en una reinstalación con
    // respaldo pendiente y la app visible se espera, con tope.
    await StorageAccessDao.startupGate(
      restorePending: BackupDao.restorePending,
      foreground: () =>
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    await BackupDao.restoreIfNeeded();
    await _profileController.init();
    // v1.0.16: volver a la última canción y segundo (pausada, sin sonar).
    await _playerController.restoreLastSession();
    await _historyController.init();
    await _statsController.init();
    await _tasteController.init();
    unawaited(_accountController.init());
    unawaited(_spotifyController.init());
    unawaited(CloudSyncController.I.init());
    unawaited(SmartDownloadController.I.init());
    // v1.0.13 · Mezcla diaria del carro en Wi-Fi (app abierta, 1 vez al día).
    CarDailyMixService.I.prefetchVoice = _djController.prefetchVoiceFor;
    unawaited(CarDailyMixService.I.init());
    await EasterEggDao.load();
    _telemetryDao.start();
    unawaited(_noticeController.start());
    _homeController.refreshRecommendations(
      profileName: _profileController.activeProfile.name,
      profileDownloads: _downloadController.downloads,
      profilePlaylists: _playlistController.playlists,
    );
    BackupDao.scheduleBackup(reason: 'startup');
  }

  Future<void> _toggleFavoriteFromSystem() async {
    final track = _playerController.currentTrack;
    if (track == null) return;
    final nowFavorite = await _playlistController.toggleFavorite(track);
    _syncFavoriteStar();
    // Same as the star in the app: a favorite is also saved offline.
    if (nowFavorite &&
        !track.isLocal &&
        !_downloadController.isDownloaded(track.id)) {
      unawaited(_downloadController.downloadTrack(track));
    }
  }

  void _syncFavoriteStar() {
    final track = _playerController.currentTrack;
    _audioHandler.setFavorite(
      track != null && _playlistController.isFavorite(track.id),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _telemetryDao.setAppForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) _noticeController.onAppResumed();
    if (state == AppLifecycleState.paused) _statsController.flush();
    // v1.0.16: al salir de la app (o antes de que Android la cierre) se
    // guarda dónde quedó la reproducción.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_playerController.saveResumeState(force: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _telemetryDao.dispose();
    _noticeController.dispose();
    _playerController.removeListener(_syncFavoriteStar);
    _playlistController.removeListener(_syncFavoriteStar);
    _homeController.dispose();
    _searchController.dispose();
    _playerController.dispose();
    _lyricsController.dispose();
    _downloadController.dispose();
    _playlistController.dispose();
    _profileController.dispose();
    _historyController.dispose();
    _statsController.dispose();
    _djController.dispose();
    _tasteController.dispose();
    _accountController.dispose();
    _spotifyController.dispose();
    // Do not dispose _audioProxyDao while background playback may still be streaming.
    if (!_audioHandler.player.playing) {
      _audioProxyDao.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PlaylistScope(
      controller: _playlistController,
      child: CupertinoApp(
        title: 'Pulso Music',
        debugShowCheckedModeBanner: false,
        theme: AppleMusicTheme.darkTheme,
        home: RootShell(
          ytmDao: _ytmDao,
          homeController: _homeController,
          searchController: _searchController,
          playerController: _playerController,
          lyricsController: _lyricsController,
          downloadController: _downloadController,
          profileController: _profileController,
          historyController: _historyController,
          initFuture: _initFuture,
          onPromoPlay: _telemetryDao.trackPromoPlay,
        ),
      ),
    );
  }
}
