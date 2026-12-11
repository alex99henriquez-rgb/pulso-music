import 'pulso/glass_home_sections.dart';
import '../controller/discovery_controller.dart';
import '../dao/home_blocks.dart';
import '../controller/dj_controller.dart';
import 'offline_view.dart';
import '../app/pulso_brand.dart';

import 'dart:async';
import 'dart:math' as math;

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
import '../dto/track_dto.dart';
import 'about_view.dart';
import 'profile_view.dart';
import 'settings_view.dart';
import 'daily_mix_view.dart';
import 'for_you_view.dart';
import '../controller/radar_controller.dart';
import 'widgets/home_widgets.dart';
import 'widgets/profile_switcher_sheet.dart';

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

  /// v1.0.6: descubrimientos y estaciones por estilo.
  DiscoveryController? get _discovery =>
      PulsoServices.ready ? PulsoServices.I.discovery : null;

  RadarController? _paraTiRadar;

  /// One turn of the records every 5 s while music plays.
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

  @override
  void initState() {
    super.initState();
    ForgottenSource.hits = () => _forgottenHits();
    _lastProfileId = widget.profiles.activeProfileId;
    widget.profiles.addListener(_onProfileChanged);
    TasteDao.revision.addListener(_onTasteChanged);
    widget.player.addListener(_syncSpin);
    widget.history.addListener(_onHistory);
    _scroll.addListener(
      () => _offset.value = _scroll.hasClients ? _scroll.offset : 0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_discovery?.ensureFresh(refresh: _refreshCount));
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
          if (_discovery != null) _discovery!,
          if (playlistCtrl != null) playlistCtrl,
        ]),
        builder: (context, _) {
          final page = widget.controller.page;

          // Songs for "Tu selección" and the mix: personalized first.
          final personal = widget.controller.personalizedShelves;
          ShelfDto? songsShelf;
          for (final s in [...personal, ...page.shelves]) {
            if (s.kind == ShelfKind.songs && s.tracks.length >= 3) {
              songsShelf = s;
              break;
            }
          }
          final blocks = _homeBlocks(personal, songsShelf);
          final f = _filter;
          final hasAnyBlock =
              blocks.listenAgain.isNotEmpty ||
              blocks.quickPicks.isNotEmpty ||
              blocks.forgotten.isNotEmpty ||
              blocks.discover.isNotEmpty;
          final showMixes =
              (f == HomeFilter.all || f == HomeFilter.mixes) &&
              _mixes.mixes.isNotEmpty;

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
                  // Pull-to-refresh: rota las canciones y vuelve a leer lo nuevo.
                  CupertinoSliverRefreshControl(
                    onRefresh: () async {
                      setState(() {
                        _refreshCount++;
                        _blocksKey = null;
                      });
                      unawaited(
                        _discovery?.ensureFresh(
                          force: true,
                          refresh: _refreshCount,
                        ),
                      );
                      await _loadHome(
                        chipParams: widget.controller.activeChipParams,
                      );
                    },
                  ),
                  // 1 · Chips filtrables.
                  SliverToBoxAdapter(
                    child: GlassHomeChips(
                      filter: f,
                      onFilter: (next) => setState(() {
                        _filter = next;
                        _blocksKey = null;
                      }),
                    ),
                  ),
                  // 2 · Tarjeta compacta «Empezar DJ».
                  if (f == HomeFilter.all ||
                      f == HomeFilter.dj ||
                      f == HomeFilter.energy)
                    SliverToBoxAdapter(
                      child: GlassDjCard(
                        vibe: f == HomeFilter.energy ? DjVibe.energia : null,
                      ),
                    ),
                  if (f == HomeFilter.offline)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: GlassChip(
                          label: 'Ver todas mis descargas',
                          icon: CupertinoIcons.arrow_down_circle_fill,
                          onTap: () => OfflineView.open(context),
                        ),
                      ),
                    ),
                  // v1.0.6 · Por estilo y vibra (estilos reales + estados de ánimo).
                  if (_discovery != null &&
                      (f == HomeFilter.all || f == HomeFilter.dj)) ...[
                    const GlassSectionTitle('Por estilo y vibra').asSliver,
                    SliverToBoxAdapter(
                      child: GlassStyleRow(discovery: _discovery!),
                    ),
                  ],
                  // 3 · Volver a escuchar (grilla 3×2).
                  if (blocks.listenAgain.length >= 3 &&
                      (f == HomeFilter.all ||
                          f == HomeFilter.offline ||
                          f == HomeFilter.energy)) ...[
                    GlassSectionTitle(
                      f == HomeFilter.offline
                          ? 'Volver a escuchar · sin conexión'
                          : 'Volver a escuchar',
                    ).asSliver,
                    SliverToBoxAdapter(
                      child: ListenAgainGrid(
                        tracks: blocks.listenAgain,
                        player: widget.player,
                      ),
                    ),
                  ],
                  // 4 · Selecciones rápidas (5 filas).
                  if (blocks.quickPicks.length >= 2 &&
                      f != HomeFilter.mixes &&
                      f != HomeFilter.forgotten) ...[
                    const GlassSectionTitle('Selecciones rápidas').asSliver,
                    SliverToBoxAdapter(
                      child: QuickPicksList(
                        tracks: blocks.quickPicks,
                        player: widget.player,
                        downloads: widget.downloads,
                      ),
                    ),
                  ],
                  // 5 · Éxitos olvidados (carrusel) y Tus Mixes (carrusel).
                  if (blocks.forgotten.length >= 3 &&
                      (f == HomeFilter.all ||
                          f == HomeFilter.offline ||
                          f == HomeFilter.energy ||
                          f == HomeFilter.forgotten)) ...[
                    GlassSectionTitle(
                      'Éxitos olvidados',
                      action: 'Reproducir',
                      onAction: () => widget.player.playQueue(blocks.forgotten),
                    ).asSliver,
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text(
                          'De tus favoritos antiguos',
                          style: TextStyle(
                            color: Color(0x99FFFFFF),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: GlassTrackCarousel(
                        tracks: blocks.forgotten,
                        player: widget.player,
                      ),
                    ),
                  ],
                  // v1.0.6 · Descubrimientos para ti: música nueva, sin nada de tu historial.
                  if (blocks.discover.length >= 3 &&
                      (f == HomeFilter.all ||
                          f == HomeFilter.energy ||
                          f == HomeFilter.dj)) ...[
                    GlassSectionTitle(
                      'Descubrimientos para ti',
                      action: 'Reproducir',
                      onAction: () => widget.player.playEndlessSession(
                        blocks.discover,
                        title: 'Descubrimientos para ti',
                      ),
                    ).asSliver,
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text(
                          'Música nueva cerca de lo que más escuchas',
                          style: TextStyle(
                            color: Color(0x99FFFFFF),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: GlassTrackCarousel(
                        tracks: blocks.discover,
                        player: widget.player,
                      ),
                    ),
                  ],
                  if (showMixes) ...[
                    GlassSectionTitle(
                      'Tus Mixes',
                      action: 'Para ti',
                      onAction: () => Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => ForYouView(
                            ytmDao: widget.ytmDao,
                            player: widget.player,
                            downloads: widget.downloads,
                            profiles: widget.profiles,
                            mixes: _mixes,
                            radar: _paraTiRadar ??= RadarController(
                              widget.ytmDao,
                              widget.profiles,
                            ),
                          ),
                        ),
                      ),
                    ).asSliver,
                    SliverToBoxAdapter(
                      child: DailyMixShelf(
                        mixes: _mixes,
                        // Los mixes por género viven en «Para ti».
                        include: (m) => !m.id.startsWith('genre_'),
                        player: widget.player,
                        downloads: widget.downloads,
                      ),
                    ),
                  ],
                  if (!hasAnyBlock && !showMixes)
                    SliverToBoxAdapter(
                      child: GlassEmptyNote(
                        f == HomeFilter.offline
                            ? 'Aún no tienes canciones descargadas que mostrar aquí. '
                                  'Descarga tus favoritas para escucharlas sin conexión.'
                            : widget.history.loaded
                            ? 'Escucha algunas canciones y tu Inicio se llenará con lo que más te gusta.'
                            : 'Preparando tu Inicio…',
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 140)),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- Bloques

  HomeFilter _filter = HomeFilter.all;
  int _refreshCount = 0;

  /// Semilla de la sesión: cada vez que se abre la app sale una selección distinta.
  static final int _sessionSeed = math.Random().nextInt(1 << 30);

  HomeBlocks? _blocks;
  String? _blocksKey;

  /// Arma (y recuerda) los tres bloques de canciones. Solo se vuelven a
  /// sortear al cambiar el filtro, perfil, refresco manual o cuando llegan
  /// datos nuevos (para que no «salten» mientras escuchas música).
  HomeBlocks _homeBlocks(List<ShelfDto> personal, ShelfDto? songsShelf) {
    final svc = PulsoServices.ready ? PulsoServices.I : null;
    final recentAll = widget.history.recentTracks(limit: 80);
    final fav = <TrackDto>[
      if (svc != null)
        for (final p in svc.playlists.playlists)
          if (p.id == PlaylistDao.favoritesId) ...p.tracks,
    ];
    final liked = TrackDedupe.unique([
      ...TasteSignals.I.likedTracks,
      ...fav,
      if (svc != null) ...svc.account.liked,
    ]);
    // Descubrimientos relacionados: lo armado con tus gustos + tus mixes.
    final discoveries = TrackDedupe.unique([
      if (songsShelf != null && personal.contains(songsShelf))
        ...songsShelf.tracks,
      for (final sh in personal)
        if (sh.kind == ShelfKind.songs) ...sh.tracks,
      for (final m in _mixes.mixes) ...m.tracks.take(12),
    ]);
    final forgotten = _forgottenHits(limit: 60);
    final discoverPool = _discovery?.freshPool ?? const <TrackDto>[];

    final key =
        '${widget.profiles.activeProfileId}|$_filter|$_refreshCount|'
        '${recentAll.isNotEmpty}|${liked.isNotEmpty}|${discoveries.isNotEmpty}|${forgotten.isNotEmpty}|${discoverPool.length}|${discoverPool.isEmpty ? '' : discoverPool.first.id}|'
        '${TasteSignals.I.completes ~/ 6}|${TasteSignals.I.skips ~/ 6}|${_mixes.mixes.length}|${widget.downloads.downloads.length ~/ 25}';
    if (_blocks != null && _blocksKey == key) return _blocks!;
    final seed = HomeBlocksBuilder.seedFor(
      sessionSeed: _sessionSeed,
      refreshCount: _refreshCount,
      now: DateTime.now(),
    );
    final signals = TasteSignals.I;
    _blocks = HomeBlocksBuilder.build(
      recentHistory: recentAll,
      liked: liked,
      discoveries: discoveries,
      forgottenPool: forgotten,
      discoverPool: discoverPool,
      affinity: signals.affinity,
      isDisliked: (t) => signals.isDisliked(t.id),
      isDownloaded: (t) => widget.downloads.isDownloaded(t.id),
      seed: seed,
      filter: _filter,
    );
    _blocksKey = key;
    return _blocks!;
  }

  List<TrackDto> _forgottenHits({int limit = 30}) {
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
      recentPulsoIds: {
        for (final e in entries)
          if (e.lastPlayed.isAfter(cut)) e.track.id,
      },
      isDisliked: (id) => TasteSignals.I.isDisliked(id),
      limit: limit,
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

  /// Offline Home experience: shows the active profile's custom playlists,
  /// downloaded albums, and downloaded songs ready to play with zero internet.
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
