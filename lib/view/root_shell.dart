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
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Stack(
      children: [
        CupertinoTabScaffold(
          tabBar: CupertinoTabBar(
            activeColor: AppleMusicTheme.accent,
            inactiveColor: AppleMusicTheme.labelSecondaryDark,
            backgroundColor: const Color(0xE0141416),
            border: const Border(
              top: BorderSide(color: Color(0x22FFFFFF), width: 0.5),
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
              onOpenNowPlaying: () => NowPlayingSheet.show(
                context,
                player: widget.playerController,
                lyrics: widget.lyricsController,
                downloads: widget.downloadController,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

