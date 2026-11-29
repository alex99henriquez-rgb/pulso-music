import 'package:flutter/cupertino.dart';

import '../app/apple_music_theme.dart';
import '../controller/download_controller.dart';
import '../controller/home_controller.dart';
import '../controller/player_controller.dart';
import '../controller/playlist_controller.dart';
import '../controller/profile_controller.dart';
import '../dao/ytm_dao.dart';
import '../dto/download_dto.dart';
import '../dto/playlist_dto.dart';
import '../dto/track_dto.dart';
import 'about_view.dart';
import 'artist_view.dart';
import 'collection_view.dart';
import 'local_playlist_view.dart';
import 'offline_album_view.dart';
import 'settings_view.dart';
import 'widgets/artwork_image.dart';
import 'widgets/profile_switcher_sheet.dart';
import 'widgets/track_context_menu.dart';
import 'widgets/track_tile.dart';

/// Apple Music-style "Inicio" tab with large Cupertino title, mood chips,
/// Quick Picks song shelves, and horizontal album/playlist carousels.
class HomeView extends StatefulWidget {
  final HomeController controller;
  final YtmDao ytmDao;
  final PlayerController player;
  final DownloadController downloads;
  final ProfileController profiles;

  const HomeView({
    super.key,
    required this.controller,
    required this.ytmDao,
    required this.player,
    required this.downloads,
    required this.profiles,
  });

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  String? _lastProfileId;

  @override
  void initState() {
    super.initState();
    _lastProfileId = widget.profiles.activeProfileId;
    widget.profiles.addListener(_onProfileChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.controller.page.shelves.isEmpty &&
          !widget.controller.loading) {
        _loadHome();
      }
    });
  }

  @override
  void dispose() {
    widget.profiles.removeListener(_onProfileChanged);
    super.dispose();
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

  Future<void> _loadHome({String? chipParams}) {
    final playlistCtrl = PlaylistScope.maybeOf(context);
    return widget.controller.load(
      chipParams: chipParams,
      profileName: widget.profiles.activeProfile.name,
      profileDownloads: widget.downloads.downloads,
      profilePlaylists: playlistCtrl?.playlists ?? const [],
    );
  }

  @override
  Widget build(BuildContext context) {
    final playlistCtrl = PlaylistScope.maybeOf(context);

    return CupertinoPageScaffold(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          widget.controller,
          widget.player,
          widget.downloads,
          widget.profiles,
          if (playlistCtrl != null) playlistCtrl,
        ]),
        builder: (context, _) {
          final page = widget.controller.page;
          final downloads = widget.downloads.downloads;
          final playlists = playlistCtrl?.playlists ?? const <LocalPlaylistDto>[];
          final showOfflineHome = widget.controller.isOfflineMode &&
              (downloads.isNotEmpty || playlists.isNotEmpty);

          return CustomScrollView(
            slivers: [
              CupertinoSliverNavigationBar(
                largeTitle: Text('Inicio'),
                border: null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProfileAvatarButton(
                      profiles: widget.profiles,
                      onTap: () => ProfileSwitcherSheet.show(
                        context,
                        profiles: widget.profiles,
                      ),
                    ),
                    SizedBox(width: 10),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      onPressed: () => SettingsView.open(
                        context,
                        profiles: widget.profiles,
                        downloads: widget.downloads,
                      ),
                      child: Icon(
                        CupertinoIcons.gear_alt,
                        color: AppleMusicTheme.accent,
                        size: 23,
                      ),
                    ),
                    SizedBox(width: 10),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      onPressed: () => AboutView.open(context),
                      child: Icon(
                        CupertinoIcons.info_circle,
                        color: AppleMusicTheme.accent,
                        size: 24,
                      ),
                    ),
                  ],
                ),
              ),
              CupertinoSliverRefreshControl(
                onRefresh: () => _loadHome(
                  chipParams: widget.controller.activeChipParams,
                ),
              ),
              if (!showOfflineHome && page.chips.isNotEmpty)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      itemCount: page.chips.length,
                      separatorBuilder: (_, _) => SizedBox(width: 8),
                      itemBuilder: (context, i) {
                        final chip = page.chips[i];
                        return GestureDetector(
                          onTap: () => _loadHome(
                            chipParams: chip.selected ? null : chip.params,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(
                              color: chip.selected
                                  ? AppleMusicTheme.accent
                                  : AppleMusicTheme.surface(context),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Text(
                              chip.title,
                              style: TextStyle(
                                color: CupertinoColors.white,
                                fontSize: 13.5,
                                fontWeight: chip.selected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              if (widget.controller.loading &&
                  page.shelves.isEmpty &&
                  !showOfflineHome)
                SliverFillRemaining(
                  child: Center(child: CupertinoActivityIndicator(radius: 14)),
                )
              else if (showOfflineHome)
                ..._buildOfflineHomeSlivers(
                  context,
                  downloads: downloads,
                  playlists: playlists,
                  playlistCtrl: playlistCtrl,
                )
              else if (widget.controller.error != null && page.shelves.isEmpty)
                SliverFillRemaining(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.wifi_slash,
                            size: 40,
                            color: AppleMusicTheme.labelSecondary(context),
                          ),
                          SizedBox(height: 12),
                          Text(
                            widget.controller.error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppleMusicTheme.labelSecondary(context),
                            ),
                          ),
                          SizedBox(height: 14),
                          CupertinoButton.filled(
                            onPressed: () => _loadHome(),
                            child: Text('Reintentar'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                // Personalized recommendations for active profile first!
                for (final shelf in widget.controller.personalizedShelves)
                  _buildShelf(context, shelf),
                for (final shelf in page.shelves) _buildShelf(context, shelf),
                if (page.continuation != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: widget.controller.loadingMore
                            ? const CupertinoActivityIndicator()
                            : CupertinoButton(
                                onPressed: widget.controller.loadMore,
                                child: Text('Cargar más'),
                              ),
                      ),
                    ),
                  ),
                SliverToBoxAdapter(child: SizedBox(height: 140)),
              ],
            ],
          );
        },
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
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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
                    final firstTrack = pl.tracks.isNotEmpty ? pl.tracks.first : null;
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
                                      thumbs: firstTrack.thumbs,
                                      localCoverPath: localCover,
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
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  minimumSize: Size.zero,
                  color: AppleMusicTheme.surface(context),
                  borderRadius: BorderRadius.circular(14),
                  onPressed: () =>
                      widget.player.playQueue(offlineTracks, shuffled: true),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.shuffle,
                          size: 13, color: AppleMusicTheme.accent),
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
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final d = downloads[i];
                final isCurrent = widget.player.currentTrack?.id == d.track.id;
                return GestureDetector(
                  onTap: () => widget.player.playQueue(
                    offlineTracks,
                    startIndex: i,
                  ),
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
              },
              childCount: downloads.length,
            ),
          ),
        ),
      ],
      SliverToBoxAdapter(child: SizedBox(height: 140)),
    ];
  }

  Widget _buildShelf(BuildContext context, ShelfDto shelf) {
    if (shelf.kind == ShelfKind.songs) {
      final shown = shelf.tracks.take(8).toList();
      return SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _shelfHeader(shelf),
            for (final t in shown)
              TrackTile(
                track: t,
                playerController: widget.player,
                downloadController: widget.downloads,
                onTap: () => widget.player.playTrack(t, contextQueue: shelf.tracks),
              ),
          ],
        ),
      );
    }

    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _shelfHeader(shelf),
          SizedBox(
            height: 214,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: shelf.cards.length,
              separatorBuilder: (_, _) => SizedBox(width: 12),
              itemBuilder: (context, i) {
                final card = shelf.cards[i];
                return GestureDetector(
                  onTap: () => _openCard(context, card),
                  child: SizedBox(
                    width: 156,
                    child: Column(
                      crossAxisAlignment: card.round
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: [
                        ArtworkImage(
                          thumbs: card.thumbs,
                          size: 156,
                          borderRadius: 10,
                          round: card.round,
                        ),
                        SizedBox(height: 7),
                        Text(
                          card.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppleMusicTheme.labelPrimary(context),
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (card.subtitle.isNotEmpty)
                          Text(
                            card.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppleMusicTheme.labelSecondary(context),
                              fontSize: 13,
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
    );
  }

  Widget _shelfHeader(ShelfDto shelf) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (shelf.strapline != null && shelf.strapline!.isNotEmpty)
            Text(
              shelf.strapline!.toUpperCase(),
              style: TextStyle(
                color: AppleMusicTheme.labelSecondary(context),
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
              ),
            ),
          Text(
            shelf.title,
            style: TextStyle(
              color: AppleMusicTheme.labelPrimary(context),
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
        ],
      ),
    );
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

