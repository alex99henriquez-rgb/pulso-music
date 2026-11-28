import 'package:flutter/cupertino.dart';

import '../app/apple_music_theme.dart';
import '../controller/download_controller.dart';
import '../controller/home_controller.dart';
import '../controller/lyrics_controller.dart';
import '../controller/player_controller.dart';
import '../controller/profile_controller.dart';
import '../controller/search_controller.dart';
import '../dao/update_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/track_dto.dart';
import 'artist_view.dart';
import 'collection_view.dart';
import 'home_view.dart';
import 'library_view.dart';
import 'now_playing_sheet.dart';
import 'search_view.dart';
import 'widgets/mini_player.dart';
import 'widgets/whatsapp_invite_dialog.dart';

/// Root Apple Music shell: CupertinoTabScaffold (Inicio, Biblioteca, Buscar)
/// with floating frosted-glass MiniPlayer docked right above the tab bar.
class RootShell extends StatefulWidget {
  final YtmDao ytmDao;
  final HomeController homeController;
  final MusicSearchController searchController;
  final PlayerController playerController;
  final LyricsController lyricsController;
  final DownloadController downloadController;
  final ProfileController profileController;

  const RootShell({
    super.key,
    required this.ytmDao,
    required this.homeController,
    required this.searchController,
    required this.playerController,
    required this.lyricsController,
    required this.downloadController,
    required this.profileController,
  });

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  final CupertinoTabController _tabController = CupertinoTabController();
  final List<GlobalKey<NavigatorState>> _tabNavKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  NavigatorState? get _activeTabNavigator =>
      _tabNavKeys[_tabController.index.clamp(0, _tabNavKeys.length - 1)]
          .currentState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await WhatsAppCommunity.maybeShowFirstLaunchInvite(context);
      final update = await UpdateDao.checkForUpdate();
      if (update != null && mounted) {
        await UpdateDao.showUpdateDialog(context, update);
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Stack(
      children: [
        CupertinoTabScaffold(
          controller: _tabController,
          tabBar: CupertinoTabBar(
            activeColor: AppleMusicTheme.accent,
            inactiveColor: AppleMusicTheme.labelSecondary(context),
            backgroundColor: AppleMusicTheme.tabBarBg(context),
            border: Border(
              top: BorderSide(
                color: AppleMusicTheme.separator(context),
                width: 0.5,
              ),
            ),
            items: const [
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.house_fill),
                label: 'Inicio',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.music_albums_fill),
                label: 'Biblioteca',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.search),
                label: 'Buscar',
              ),
            ],
          ),
          tabBuilder: (context, index) {
            return CupertinoTabView(
              navigatorKey: _tabNavKeys[index],
              builder: (context) => switch (index) {
                0 => HomeView(
                    controller: widget.homeController,
                    ytmDao: widget.ytmDao,
                    player: widget.playerController,
                    downloads: widget.downloadController,
                    profiles: widget.profileController,
                  ),
                1 => LibraryView(
                    downloads: widget.downloadController,
                    player: widget.playerController,
                    profiles: widget.profileController,
                  ),
                _ => SearchView(
                    controller: widget.searchController,
                    ytmDao: widget.ytmDao,
                    player: widget.playerController,
                    downloads: widget.downloadController,
                  ),
              },
            );
          },
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 50 + bottomInset,
          child: ListenableBuilder(
            listenable: widget.playerController,
            builder: (context, _) => MiniPlayer(
              player: widget.playerController,
              onOpenNowPlaying: () {
                FocusManager.instance.primaryFocus?.unfocus();
                NowPlayingSheet.show(
                  context,
                  player: widget.playerController,
                  lyrics: widget.lyricsController,
                  downloads: widget.downloadController,
                  onOpenActiveCollection: () {
                    final activeCol = widget.playerController.activeCollection;
                    if (activeCol == null || !mounted) return;
                    (_activeTabNavigator ?? Navigator.of(context)).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => CollectionView(
                          browseId: activeCol.browseId,
                          isAlbum: activeCol.isAlbum,
                          initialTitle: activeCol.title,
                          ytmDao: widget.ytmDao,
                          player: widget.playerController,
                          downloads: widget.downloadController,
                        ),
                      ),
                    );
                  },
                  onOpenArtist: (artist) =>
                      _openArtistFromPlayer(context, artist),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openArtistFromPlayer(
    BuildContext context,
    MediaLinkDto artist,
  ) async {
    String? browseId = artist.id;
    if (browseId == null || browseId.isEmpty) {
      // Fallback: resolve artist browseId via unfiltered YTM search
      try {
        final unfiltered = await widget.ytmDao.searchUnfiltered(artist.name);
        for (final c in unfiltered.cards) {
          if (c.target.kind == TargetKind.artist && c.target.id != null) {
            browseId = c.target.id;
            break;
          }
        }
        if (browseId == null) {
          final artists = await widget.ytmDao.searchCards(
            artist.name,
            filter: SearchFilter.artists,
          );
          if (artists.isNotEmpty) {
            browseId = artists.first.target.id;
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;

    if (browseId != null && browseId.isNotEmpty) {
      final resolvedId = browseId;
      (_activeTabNavigator ?? Navigator.of(context)).push(
        CupertinoPageRoute<void>(
          builder: (_) => ArtistView(
            browseId: resolvedId,
            initialName: artist.name,
            ytmDao: widget.ytmDao,
            player: widget.playerController,
            downloads: widget.downloadController,
          ),
        ),
      );
    } else {
      // If channel has no dedicated Artist page, switch to Search tab for that artist
      _tabController.index = 2;
      widget.searchController.submitSearch(artist.name);
    }
  }
}

