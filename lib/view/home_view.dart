import 'pulso/pulso_quick_actions.dart';
import 'pulso/glass_home_sections.dart';
import '../app/pulso_brand.dart';
import 'dart:async';

import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';

import '../app/apple_music_theme.dart';
import '../controller/download_controller.dart';
import '../controller/home_controller.dart';
import '../controller/daily_mix_controller.dart';
import '../controller/play_history_controller.dart';
import '../controller/player_controller.dart';
import '../controller/playlist_controller.dart';
import '../controller/profile_controller.dart';
import '../dao/taste_dao.dart';
import '../dao/forgotten_hits.dart';
import '../dao/track_dedupe.dart';
import '../app/pulso_services.dart';
import '../dao/taste_signals_dao.dart';
import '../dao/playlist_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/download_dto.dart';
import '../dto/playlist_dto.dart';
import '../dto/track_dto.dart';
import 'about_view.dart';
import 'artist_view.dart';
import 'collection_view.dart';
import 'local_playlist_view.dart';
import 'offline_album_view.dart';
import 'profile_view.dart';
import 'settings_view.dart';
import 'daily_mix_view.dart';
import 'for_you_view.dart';
import '../controller/radar_controller.dart';
import 'widgets/artwork_image.dart';
import 'widgets/home_widgets.dart';
import 'widgets/profile_switcher_sheet.dart';
import 'widgets/track_context_menu.dart';

/// "Olimpo" Home: a personal greeting in editorial serif type, a swipeable
/// stage (what's playing on a spinning record, a mix made for you, big
/// picks), recently played records, a numbered editorial selection and the
/// rest of the catalogue below. Dark, calm and built around the artwork.
class HomeView extends StatefulWidget {
  final HomeController controller;
  final YtmDao ytmDao;
  final PlayerController player;
  final DownloadController downloads;
  final ProfileController profiles;
  final PlayHistoryController history;
  final DailyMixController mixes;
  final VoidCallback onOpenNowPlaying;

  const HomeView({
    super.key,
    required this.controller,
    required this.ytmDao,
    required this.player,
    required this.downloads,
    required this.profiles,
    required this.history,
    required this.mixes,
    required this.onOpenNowPlaying,
  });

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView>
    with SingleTickerProviderStateMixin {
  String? _lastProfileId;
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _offset = ValueNotifier(0);

  /// "Mix diario" built from this profile's listening history (shared with
  /// "Para ti", owned by the root shell).
  DailyMixController get _mixes => widget.mixes;

  RadarController? _paraTiRadar;

  /// One turn of the records every 5 s while music plays.
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

  static const _weekdays = [
    'LUNES',
    'MARTES',
    'MIÉRCOLES',
    'JUEVES',
    'VIERNES',
    'SÁBADO',
    'DOMINGO',
  ];
  static const _months = [
    'ENERO',
    'FEBRERO',
    'MARZO',
    'ABRIL',
    'MAYO',
    'JUNIO',
    'JULIO',
    'AGOSTO',
    'SEPTIEMBRE',
    'OCTUBRE',
    'NOVIEMBRE',
    'DICIEMBRE',
  ];

  @override
  void initState() {
    super.initState();
    ForgottenSource.hits = _forgottenHits;
    _lastProfileId = widget.profiles.activeProfileId;
    widget.profiles.addListener(_onProfileChanged);
    TasteDao.revision.addListener(_onTasteChanged);
    widget.player.addListener(_syncSpin);
    widget.history.addListener(_onHistory);
    _scroll.addListener(
      () => _offset.value = _scroll.hasClients ? _scroll.offset : 0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.controller.page.shelves.isEmpty &&
          !widget.controller.loading) {
        _loadHome();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncSpin();
  }

  @override
  void dispose() {
    _paraTiRadar?.dispose();
    widget.profiles.removeListener(_onProfileChanged);
    TasteDao.revision.removeListener(_onTasteChanged);
    widget.player.removeListener(_syncSpin);
    widget.history.removeListener(_onHistory);
    _spin.dispose();
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  /// The history loads after Home: build the mixes once it's there.
  void _onHistory() {
    if (widget.history.loaded &&
        _mixes.mixes.isEmpty &&
        !widget.controller.isOfflineMode) {
      unawaited(_mixes.ensureFresh());
    }
  }

  void _syncSpin() {
    if (!mounted) return;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldSpin = widget.player.isPlaying && !reduceMotion;
    if (shouldSpin && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!shouldSpin && _spin.isAnimating) {
      _spin.stop();
    }
  }

  /// Pulso: gustos nuevos (artistas guardados, YouTube Music o Spotify
  /// sincronizados): rehace al instante "Tu selección" y lo recomendado.
  void _onTasteChanged() {
    if (!mounted) return;
    final playlistCtrl = PlaylistScope.maybeOf(context);
    widget.controller.refreshRecommendations(
      profileName: widget.profiles.activeProfile.name,
      profileDownloads: widget.downloads.downloads,
      profilePlaylists: playlistCtrl?.playlists ?? const [],
    );
  }

  void _onProfileChanged() {
    final currentId = widget.profiles.activeProfileId;
    if (currentId != _lastProfileId && mounted) {
      _lastProfileId = currentId;
      final playlistCtrl = PlaylistScope.maybeOf(context);
      widget.controller.refreshRecommendations(
        profileName: widget.profiles.activeProfile.name,
        profileDownloads: widget.downloads.downloads,
        profilePlaylists: playlistCtrl?.playlists ?? const [],
      );
    }
  }

  Future<void> _loadHome({String? chipParams}) async {
    final playlistCtrl = PlaylistScope.maybeOf(context);
    await widget.controller.load(
      chipParams: chipParams,
      profileName: widget.profiles.activeProfile.name,
      profileDownloads: widget.downloads.downloads,
      profilePlaylists: playlistCtrl?.playlists ?? const [],
    );
    if (!widget.controller.isOfflineMode) unawaited(_mixes.ensureFresh());
  }

  String? _coverFor(String videoId) {
    for (final d in widget.downloads.downloads) {
      if (d.videoId == videoId) return d.coverPath;
    }
    return null;
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h >= 5 && h < 12) return 'Buenos días,';
    if (h >= 12 && h < 19) return 'Buenas tardes,';
    return 'Buenas noches,';
  }

  String _mixTitle() {
    final h = DateTime.now().hour;
    if (h >= 5 && h < 12) return 'Mezcla de la mañana';
    if (h >= 12 && h < 19) return 'Mezcla de la tarde';
    return 'Mezcla de la noche';
  }

  String _dateLine() {
    final now = DateTime.now();
    return '${_weekdays[now.weekday - 1]} ${now.day} DE ${_months[now.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final playlistCtrl = PlaylistScope.maybeOf(context);

    return CupertinoPageScaffold(
      backgroundColor: AppleMusicTheme.backgroundDark,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          widget.controller,
          widget.player,
          widget.downloads,
          widget.profiles,
          widget.history,
          _mixes,
          if (playlistCtrl != null) playlistCtrl,
        ]),
        builder: (context, _) {
          final page = widget.controller.page;
          final downloads = widget.downloads.downloads;
          final playlists =
              playlistCtrl?.playlists ?? const <LocalPlaylistDto>[];
          final showOfflineHome =
              widget.controller.isOfflineMode &&
              (downloads.isNotEmpty || playlists.isNotEmpty);
          final chipActive = widget.controller.activeChipParams != null;
          final rawName = widget.profiles.activeProfile.name.trim();
          // Perfil por defecto («Mi perfil»): se dice "para ti".
          final name = rawName == 'Mi perfil' || rawName == 'Principal' ? '' : rawName;

          // Songs for "Tu selección" and the mix: personalized first.
          final personal = widget.controller.personalizedShelves;
          ShelfDto? songsShelf;
          for (final s in [
            ...personal,
            ...page.shelves,
          ]) {
            if (s.kind == ShelfKind.songs && s.tracks.length >= 3) {
              songsShelf = s;
              break;
            }
          }
          final stage = _stageItems(
            page,
            // La "mezcla" del escenario solo usa canciones de tus gustos.
            songsShelf != null && personal.contains(songsShelf) ? songsShelf : null,
            chipActive,
            showOfflineHome,
          );
          final recent = TrackDedupe.unique(widget.history.recentTracks(limit: 48)).take(16).toList();
          final forgotten = TrackDedupe.unique(_forgottenHits());
          final favorites = widget.history
              .topTracks(limit: 6)
              .where((e) => e.plays >= 2)
              .toList();

          return Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _offset,
                  builder: (context, off, child) => Transform.translate(
                    offset: Offset(0, -off * 0.5),
                    child: child,
                  ),
                  child: HomeAmbientGlow(
                    palette: widget.player.currentTrack != null
                        ? widget.player.palette
                        : ArtPaletteDto.fallback,
                  ),
                ),
              ),
              CustomScrollView(
                controller: _scroll,
                slivers: [
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _HomeTopBar(
                      topPadding: MediaQuery.paddingOf(context).top,
                      offset: _offset,
                      actions: _topActions(context),
                    ),
                  ),
                  CupertinoSliverRefreshControl(
                    onRefresh: () => _loadHome(
                      chipParams: widget.controller.activeChipParams,
                    ),
                  ),
                  SliverToBoxAdapter(child: _greetingBlock(name)),
                  // v1.0.2 · diseño #6: chips de vidrio, tarjeta DJ,
                  // «Volver a escuchar» y «Selecciones rápidas».
                  SliverToBoxAdapter(
                    child: GlassHomeChips(
                      mixes: _mixes,
                      player: widget.player,
                      downloads: widget.downloads,
                    ),
                  ),
                  const SliverToBoxAdapter(child: GlassDjCard()),
                  if (recent.length >= 3) ...[
                    const SliverToBoxAdapter(child: GlassSectionTitle('Volver a escuchar')),
                    SliverToBoxAdapter(child: ListenAgainGrid(tracks: recent, player: widget.player)),
                  ],
                  if ((songsShelf?.tracks ?? recent).length >= 3) ...[
                    const SliverToBoxAdapter(child: GlassSectionTitle('Selecciones rápidas')),
                    SliverToBoxAdapter(
                      child: QuickPicksList(
                        tracks: TrackDedupe.unique(songsShelf?.tracks ?? recent),
                        player: widget.player,
                        downloads: widget.downloads,
                      ),
                    ),
                  ],
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: GlassChip(
                          label: 'Para ti · mixes y radar',
                          icon: CupertinoIcons.sparkles,
                          onTap: () => Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) => ForYouView(
                                ytmDao: widget.ytmDao,
                                player: widget.player,
                                downloads: widget.downloads,
                                profiles: widget.profiles,
                                mixes: _mixes,
                                radar: _paraTiRadar ??= RadarController(widget.ytmDao, widget.profiles),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (forgotten.length >= 3) ...[
                    SliverToBoxAdapter(
                      child: GlassSectionTitle(
                        'Éxitos olvidados',
                        action: 'Reproducir',
                        onAction: () => widget.player.playQueue(forgotten),
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text('De tus favoritos antiguos',
                            style: TextStyle(color: Color(0x99FFFFFF), fontSize: 13)),
                      ),
                    ),
                    SliverToBoxAdapter(child: ListenAgainGrid(tracks: forgotten, player: widget.player)),
                  ],
                  const SliverToBoxAdapter(child: PulsoQuickActions()),
                  if (stage.isNotEmpty)
                    SliverToBoxAdapter(
                      child: HomeStage(
                        items: stage,
                        player: widget.player,
                        spin: _spin,
                        onOpenCard: (c) => _openCard(context, c),
                        onOpenNowPlaying: widget.onOpenNowPlaying,
                      ),
                    ),
                  if (showOfflineHome)
                    ..._buildOfflineHomeSlivers(
                      context,
                      downloads: downloads,
                      playlists: playlists,
                      playlistCtrl: playlistCtrl,
                    )
                  else ...[
                    if (page.chips.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 26),
                          child: MoodTabs(
                            chips: page.chips,
                            onTap: (chip) => _loadHome(
                              chipParams: chip.selected ? null : chip.params,
                            ),
                          ),
                        ),
                      ),
                    if (!chipActive && recent.length >= 3) ...[
                      const SliverToBoxAdapter(
                        child: HomeSectionHeader(
                          strapline: 'Tu historia',
                          title: 'Escuchado recientemente',
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: VinylShelf(
                          tracks: recent,
                          player: widget.player,
                          downloads: widget.downloads,
                          spin: _spin,
                        ),
                      ),
                    ],
                    if (!chipActive && _mixes.mixes.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: HomeSectionHeader(
                          strapline: name.isEmpty ? 'Hecho para ti' : 'Hecho para $name',
                          title: 'Tus mixes del día',
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: DailyMixShelf(
                          mixes: _mixes,
                          // Genre mixes live in "Para ti".
                          include: (m) => !m.id.startsWith('genre_'),
                          player: widget.player,
                          downloads: widget.downloads,
                        ),
                      ),
                    ],
                    if (widget.controller.loading && page.shelves.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: CupertinoActivityIndicator(radius: 13),
                          ),
                        ),
                      )
                    else if (widget.controller.error != null &&
                        page.shelves.isEmpty)
                      SliverToBoxAdapter(child: _errorBlock())
                    else ...[
                      if (songsShelf != null) ...[
                        SliverToBoxAdapter(
                          child: HomeSectionHeader(
                            // Pulso: solo lo armado con TUS gustos se
                            // presenta como "para ti"; lo genérico de
                            // YouTube Music se muestra como tendencia.
                            strapline: personal
                                    .contains(songsShelf)
                                ? (songsShelf.strapline ??
                                    (name.isEmpty
                                        ? 'Para ti'
                                        : 'Seleccionado para $name'))
                                : 'Tendencias en YouTube Music',
                            title:
                                personal.contains(
                                  songsShelf,
                                )
                                ? 'Tu selección'
                                : songsShelf.title,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: EditorialTrackList(
                            tracks: songsShelf.tracks,
                            player: widget.player,
                            downloads: widget.downloads,
                          ),
                        ),
                      ],
                      if (!chipActive && favorites.length >= 4) ...[
                        const SliverToBoxAdapter(
                          child: HomeSectionHeader(
                            strapline: 'Este mes',
                            title: 'Lo que más escuchas',
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: EditorialTrackList(
                            tracks: favorites.map((e) => e.track).toList(),
                            player: widget.player,
                            downloads: widget.downloads,
                          ),
                        ),
                      ],
                      for (final shelf in [
                        ...personal,
                        ...page.shelves,
                      ])
                        if (!identical(shelf, songsShelf))
                          ..._shelfSlivers(shelf),
                      if (page.continuation != null)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            child: Center(
                              child: widget.controller.loadingMore
                                  ? const CupertinoActivityIndicator()
                                  : CupertinoButton(
                                      onPressed: widget.controller.loadMore,
                                      child: const Text('Descubrir más'),
                                    ),
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(child: _footer()),
                    ],
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 140)),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  List<StageItem> _stageItems(
    HomePageDto page,
    ShelfDto? songsShelf,
    bool chipActive,
    bool offline,
  ) {
    final items = <StageItem>[];
    final live = widget.player.currentTrack;
    final last = live ?? widget.history.recentTracks(limit: 1).firstOrNull;
    if (last != null) {
      items.add(
        NowPlayingStageItem(
          last,
          isLive: live != null,
          localCoverPath: _coverFor(last.id),
        ),
      );
    }
    if (offline) return items;

    final mixTracks = <TrackDto>[];
    final seen = <String>{};
    for (final t in [
      ...?songsShelf?.tracks,
      ...widget.history.recentTracks(limit: 12),
    ]) {
      if (seen.add(t.id)) mixTracks.add(t);
    }
    if (!chipActive && mixTracks.length >= 4) {
      items.add(
        MixStageItem(
          _mixTitle(),
          '${mixTracks.length} canciones según lo que escuchas',
          mixTracks,
        ),
      );
    }

    final usedCards = <String>{};
    for (final shelf in [
      ...widget.controller.personalizedShelves,
      ...page.shelves,
    ]) {
      if (shelf.kind != ShelfKind.cards) continue;
      for (final card in shelf.cards) {
        if (card.thumbs.isEmpty || card.target.kind == TargetKind.song)
          continue;
        if (!usedCards.add(card.target.id ?? card.title)) continue;
        items.add(CardStageItem(card, shelf.strapline ?? shelf.title));
        break; // one pick per shelf keeps the stage varied
      }
      if (items.length >= 5) break;
    }
    return items;
  }

  List<TrackDto> _forgottenHits() {
    if (!PulsoServices.ready) return const [];
    final s = PulsoServices.I;
    final fav = <TrackDto>[
      for (final p in s.playlists.playlists)
        if (p.id == PlaylistDao.favoritesId) ...p.tracks,
    ];
    final liked = <TrackDto>[...s.account.liked, ...fav];
    final now = DateTime.now();
    final cut = now.subtract(const Duration(days: 14));
    final entries = widget.history.entries;
    return ForgottenHits.compute(
      liked: liked,
      ytmHistory: s.account.historyTracks,
      pulsoHistory: [for (final e in entries) (e.track, e.plays, e.lastPlayed)],
      recentPulsoIds: {for (final e in entries) if (e.lastPlayed.isAfter(cut)) e.track.id},
      isDisliked: (id) => TasteSignals.I.isDisliked(id),
    );
  }

  List<Widget> _shelfSlivers(ShelfDto shelf) {
    if (shelf.kind == ShelfKind.songs && shelf.tracks.isEmpty) return const [];
    if (shelf.kind == ShelfKind.cards && shelf.cards.isEmpty) return const [];
    return [
      SliverToBoxAdapter(
        child: HomeSectionHeader(
          strapline: shelf.strapline,
          title: shelf.title,
        ),
      ),
      SliverToBoxAdapter(
        child: shelf.kind == ShelfKind.songs
            ? EditorialTrackList(
                tracks: shelf.tracks,
                player: widget.player,
                downloads: widget.downloads,
                limit: 5,
              )
            : HomeCardShelf(
                cards: shelf.cards,
                onTap: (c) => _openCard(context, c),
              ),
      ),
    ];
  }

  Widget _greetingBlock(String name) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _dateLine(),
            style: const TextStyle(
              color: AppleMusicTheme.labelSecondaryDark,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _greeting(),
            style: homeSerif(
              32,
              weight: FontWeight.w400,
              color: AppleMusicTheme.labelSecondaryDark,
            ),
          ),
          Text(
            name.isEmpty ? 'bienvenido.' : '$name.',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: homeSerif(
              42,
              weight: FontWeight.w600,
              style: FontStyle.italic,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _topActions(BuildContext context) => [
    ProfileAvatarButton(
      profiles: widget.profiles,
      onTap: () => ProfileView.open(
        context,
        profiles: widget.profiles,
        history: widget.history,
        downloads: widget.downloads,
        player: widget.player,
        ytmDao: widget.ytmDao,
      ),
    ),
    const SizedBox(width: 12),
    CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(32, 32),
      onPressed: () => SettingsView.open(
        context,
        profiles: widget.profiles,
        downloads: widget.downloads,
        equalizer: widget.player.equalizer,
        player: widget.player,
        ytmDao: widget.ytmDao,
        history: widget.history,
      ),
      child: const Icon(
        CupertinoIcons.gear_alt,
        color: AppleMusicTheme.labelPrimaryDark,
        size: 22,
      ),
    ),
    const SizedBox(width: 6),
    CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(32, 32),
      onPressed: () => AboutView.open(
        context,
        player: widget.player,
        history: widget.history,
        downloads: widget.downloads,
        userName: widget.profiles.activeProfile.name,
      ),
      child: const Icon(
        CupertinoIcons.info_circle,
        color: AppleMusicTheme.labelPrimaryDark,
        size: 22,
      ),
    ),
  ];

  Widget _errorBlock() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      child: Column(
        children: [
          const Icon(
            CupertinoIcons.wifi_slash,
            size: 36,
            color: AppleMusicTheme.labelSecondaryDark,
          ),
          const SizedBox(height: 12),
          Text(
            widget.controller.error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppleMusicTheme.labelSecondaryDark),
          ),
          const SizedBox(height: 14),
          CupertinoButton.filled(
            onPressed: () => _loadHome(),
            child: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }

  Widget _footer() {
    return Padding(
      padding: const EdgeInsets.only(top: 44, bottom: 8),
      child: Column(
        children: [
          Container(width: 28, height: 1, color: AppleMusicTheme.gold),
          const SizedBox(height: 14),
          Text(
            'Pulso Music',
            style: homeSerif(
              20,
              style: FontStyle.italic,
              color: AppleMusicTheme.labelSecondaryDark,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'La música, como debe sentirse.',
            style: TextStyle(
              color: AppleMusicTheme.labelTertiaryDark,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  /// Offline Home experience: shows the active profile's custom playlists,
  /// downloaded albums, and downloaded songs ready to play with zero internet.
  List<Widget> _buildOfflineHomeSlivers(
    BuildContext context, {
    required List<DownloadEntryDto> downloads,
    required List<LocalPlaylistDto> playlists,
    required PlaylistController? playlistCtrl,
  }) {
    final offlineTracks = downloads.map((d) => d.track).toList();

    // Group downloaded tracks by album
    final albumMap = <String, List<DownloadEntryDto>>{};
    for (final d in downloads) {
      final albName = d.track.album?.name.trim() ?? '';
      if (albName.isNotEmpty) {
        albumMap.putIfAbsent(albName, () => []).add(d);
      }
    }
    final downloadedAlbums = albumMap.entries.toList();

    return [
      // Offline status banner with quick reconnect button
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppleMusicTheme.surface(context),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x28FFFFFF), width: 0.7),
            ),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.wifi_slash,
                  color: AppleMusicTheme.accent,
                  size: 18,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Modo sin conexión',
                        style: TextStyle(
                          color: AppleMusicTheme.labelPrimary(context),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Mostrando música de ${widget.profiles.activeProfile.name}',
                        style: TextStyle(
                          color: AppleMusicTheme.labelSecondary(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  minimumSize: Size.zero,
                  color: AppleMusicTheme.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                  onPressed: () => _loadHome(),
                  child: Text(
                    'Reconectar',
                    style: TextStyle(
                      color: AppleMusicTheme.accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),

      // Custom Playlists in offline mode
      if (playlists.isNotEmpty && playlistCtrl != null)
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
                child: Text(
                  'Tus Playlists',
                  style: TextStyle(
                    color: AppleMusicTheme.labelPrimary(context),
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              SizedBox(
                height: 174,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: playlists.length,
                  separatorBuilder: (_, _) => SizedBox(width: 12),
                  itemBuilder: (context, i) {
                    final pl = playlists[i];
                    final firstTrack = pl.tracks.isNotEmpty
                        ? pl.tracks.first
                        : null;
                    final localCover = firstTrack != null
                        ? downloads
                              .where((d) => d.videoId == firstTrack.id)
                              .map((d) => d.coverPath)
                              .firstOrNull
                        : null;
                    return GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => LocalPlaylistView(
                            playlistId: pl.id,
                            playlists: playlistCtrl,
                            player: widget.player,
                            downloads: widget.downloads,
                            ytmDao: widget.ytmDao,
                          ),
                        ),
                      ),
                      child: SizedBox(
                        width: 128,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 128,
                              height: 128,
                              decoration: BoxDecoration(
                                color: AppleMusicTheme.surface(context),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: firstTrack != null
                                  ? ArtworkImage(
                                      thumbs: pl.coverThumbs,
                                      localCoverPath:
                                          pl.thumbs.isEmpty ? localCover : null,
                                      size: 128,
                                      borderRadius: 10,
                                    )
                                  : Center(
                                      child: Icon(
                                        CupertinoIcons.music_note_list,
                                        color: AppleMusicTheme.accent,
                                        size: 38,
                                      ),
                                    ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              pl.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppleMusicTheme.labelPrimary(context),
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${pl.tracks.length} canciones',
                              style: TextStyle(
                                color: AppleMusicTheme.labelSecondary(context),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),

      // Downloaded Albums grouped locally
      if (downloadedAlbums.isNotEmpty)
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
                child: Text(
                  'Álbumes descargados',
                  style: TextStyle(
                    color: AppleMusicTheme.labelPrimary(context),
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              SizedBox(
                height: 174,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: downloadedAlbums.length,
                  separatorBuilder: (_, _) => SizedBox(width: 12),
                  itemBuilder: (context, i) {
                    final albName = downloadedAlbums[i].key;
                    final items = downloadedAlbums[i].value;
                    final first = items.first;
                    return GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => OfflineAlbumView(
                            albumTitle: albName,
                            entries: items,
                            player: widget.player,
                            downloads: widget.downloads,
                          ),
                        ),
                      ),
                      child: SizedBox(
                        width: 128,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ArtworkImage(
                              thumbs: first.track.thumbs,
                              localCoverPath: first.coverPath,
                              size: 128,
                              borderRadius: 10,
                            ),
                            SizedBox(height: 6),
                            Text(
                              albName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppleMusicTheme.labelPrimary(context),
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${items.length} ${items.length == 1 ? 'canción' : 'canciones'}',
                              style: TextStyle(
                                color: AppleMusicTheme.labelSecondary(context),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),

      // Downloaded Songs in square grid mode (offline Home)
      if (downloads.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
            child: Row(
              children: [
                Text(
                  'Canciones descargadas (${downloads.length})',
                  style: TextStyle(
                    color: AppleMusicTheme.labelPrimary(context),
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
                const Spacer(),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  minimumSize: Size.zero,
                  color: AppleMusicTheme.surface(context),
                  borderRadius: BorderRadius.circular(14),
                  onPressed: () =>
                      widget.player.playQueue(offlineTracks, shuffled: true),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.shuffle,
                        size: 13,
                        color: AppleMusicTheme.accent,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Aleatorio',
                        style: TextStyle(
                          color: AppleMusicTheme.accent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 0.76,
            ),
            delegate: SliverChildBuilderDelegate((context, i) {
              final d = downloads[i];
              final isCurrent = widget.player.currentTrack?.id == d.track.id;
              return GestureDetector(
                onTap: () =>
                    widget.player.playQueue(offlineTracks, startIndex: i),
                onLongPress: () => showTrackContextMenu(
                  context,
                  track: d.track,
                  playerController: widget.player,
                  downloadController: widget.downloads,
                  localCoverPath: d.coverPath,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (_, constraints) {
                          final side = constraints.maxWidth;
                          return Stack(
                            children: [
                              ArtworkImage(
                                thumbs: d.track.thumbs,
                                localCoverPath: d.coverPath,
                                size: side,
                                borderRadius: 12,
                              ),
                              if (isCurrent)
                                Positioned(
                                  right: 8,
                                  bottom: 8,
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: AppleMusicTheme.accent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      CupertinoIcons.waveform,
                                      color: CupertinoColors.white,
                                      size: 14,
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      d.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isCurrent
                            ? AppleMusicTheme.accent
                            : AppleMusicTheme.labelPrimary(context),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      d.track.artistLine.isNotEmpty
                          ? d.track.artistLine
                          : 'Offline',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppleMusicTheme.labelSecondary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              );
            }, childCount: downloads.length),
          ),
        ),
      ],
      SliverToBoxAdapter(child: SizedBox(height: 140)),
    ];
  }

  void _openCard(BuildContext context, CardDto card) {
    final t = card.target;
    switch (t.kind) {
      case TargetKind.song:
        if (t.song != null) widget.player.playTrack(t.song!);
      case TargetKind.album:
      case TargetKind.playlist:
        Navigator.of(context).push(
          CupertinoPageRoute<void>(
            builder: (_) => CollectionView(
              browseId: t.id!,
              isAlbum: t.kind == TargetKind.album,
              initialTitle: card.title,
              ytmDao: widget.ytmDao,
              player: widget.player,
              downloads: widget.downloads,
            ),
          ),
        );
      case TargetKind.artist:
        Navigator.of(context).push(
          CupertinoPageRoute<void>(
            builder: (_) => ArtistView(
              browseId: t.id!,
              initialName: card.title,
              ytmDao: widget.ytmDao,
              player: widget.player,
              downloads: widget.downloads,
            ),
          ),
        );
    }
  }
}

/// Pinned top bar: transparent over the greeting, frosted glass with a small
/// "Inicio" title once you scroll (Liquid-Glass-style navigation layer).
class _HomeTopBar extends SliverPersistentHeaderDelegate {
  final double topPadding;
  final ValueNotifier<double> offset;
  final List<Widget> actions;

  _HomeTopBar({
    required this.topPadding,
    required this.offset,
    required this.actions,
  });

  @override
  double get minExtent => topPadding + 50;
  @override
  double get maxExtent => topPadding + 50;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ValueListenableBuilder<double>(
      valueListenable: offset,
      builder: (context, off, _) {
        final t = ((off - 70) / 50).clamp(0.0, 1.0);
        final bar = Padding(
          padding: EdgeInsets.only(top: topPadding, left: 20, right: 12),
          child: Row(
            children: [
              const PulsoLogo(size: 28),
              const SizedBox(width: 8),
              const Text(
                'Pulso Music',
                style: TextStyle(
                  color: AppleMusicTheme.labelPrimaryDark,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              Opacity(
                opacity: 0,
                child: const Text(
                  'Inicio',
                  style: TextStyle(
                    color: AppleMusicTheme.labelPrimaryDark,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const Spacer(),
              const HeaderSearchButton(),
              const SizedBox(width: 8),
              ...actions,
            ],
          ),
        );
        // The header must fill its whole extent or the sliver geometry is
        // invalid and the entire Home list fails to lay out.
        if (t == 0) return SizedBox.expand(child: bar);
        return SizedBox.expand(
          child: ClipRect(
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 24 * t, sigmaY: 24 * t),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.fromRGBO(12, 12, 14, 0.72 * t),
                  border: Border(
                    bottom: BorderSide(
                      color: AppleMusicTheme.separatorDark.withValues(
                        alpha: 0.2 * t,
                      ),
                      width: 0.5,
                    ),
                  ),
                ),
                child: bar,
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  bool shouldRebuild(covariant _HomeTopBar old) =>
      old.topPadding != topPadding || old.actions != actions;
}
