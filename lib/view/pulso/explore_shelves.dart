import 'package:flutter/cupertino.dart';

import '../../controller/download_controller.dart';
import '../../controller/home_controller.dart';
import '../../controller/player_controller.dart';
import '../../controller/profile_controller.dart';
import '../../dao/ytm_dao.dart';
import '../../dto/track_dto.dart';
import '../artist_view.dart';
import '../collection_view.dart';
import '../widgets/home_widgets.dart';

/// v1.0.5: los estantes genéricos de catálogo y tendencias (YouTube Music)
/// viven ahora en **Explorar**, para que Inicio sea 100 % personal y rápido.
class ExploreShelves extends StatefulWidget {
  final HomeController home;
  final ProfileController profiles;
  final YtmDao ytmDao;
  final PlayerController player;
  final DownloadController downloads;
  const ExploreShelves({
    super.key,
    required this.home,
    required this.profiles,
    required this.ytmDao,
    required this.player,
    required this.downloads,
  });

  @override
  State<ExploreShelves> createState() => _ExploreShelvesState();
}

class _ExploreShelvesState extends State<ExploreShelves> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.home.page.shelves.isEmpty && !widget.home.loading) {
        _load();
      }
    });
  }

  Future<void> _load({String? chipParams}) => widget.home.load(
        chipParams: chipParams,
        profileName: widget.profiles.activeProfile.name,
        profileDownloads: widget.downloads.downloads,
        profilePlaylists: const [],
      );

  void _openCard(CardDto card) {
    final t = card.target;
    switch (t.kind) {
      case TargetKind.song:
        if (t.song != null) widget.player.playTrack(t.song!);
      case TargetKind.album:
      case TargetKind.playlist:
        if (t.id == null) return;
        Navigator.of(context).push(CupertinoPageRoute<void>(
          builder: (_) => CollectionView(
            browseId: t.id!,
            isAlbum: t.kind == TargetKind.album,
            initialTitle: card.title,
            ytmDao: widget.ytmDao,
            player: widget.player,
            downloads: widget.downloads,
          ),
        ));
      case TargetKind.artist:
        if (t.id == null) return;
        Navigator.of(context).push(CupertinoPageRoute<void>(
          builder: (_) => ArtistView(
            browseId: t.id!,
            initialName: card.title,
            ytmDao: widget.ytmDao,
            player: widget.player,
            downloads: widget.downloads,
          ),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.home,
      builder: (context, _) {
        final page = widget.home.page;
        final shelves = page.shelves.where((s) {
          if (s.kind == ShelfKind.songs) return s.tracks.isNotEmpty;
          return s.cards.isNotEmpty;
        }).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 18, 16, 4),
              child: Text('Explorar',
                  style: TextStyle(
                      color: CupertinoColors.white, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Tendencias y catálogo de YouTube Music',
                  style: TextStyle(color: Color(0x99FFFFFF), fontSize: 13)),
            ),
            if (page.chips.isNotEmpty)
              MoodTabs(
                chips: page.chips,
                onTap: (chip) => _load(chipParams: chip.selected ? null : chip.params),
              ),
            if (widget.home.loading && shelves.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CupertinoActivityIndicator(radius: 13)),
              )
            else if (shelves.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: CupertinoButton(
                    onPressed: _load,
                    child: const Text('Cargar tendencias'),
                  ),
                ),
              )
            else
              for (final shelf in shelves) ...[
                HomeSectionHeader(strapline: shelf.strapline, title: shelf.title),
                if (shelf.kind == ShelfKind.songs)
                  EditorialTrackList(
                    tracks: shelf.tracks,
                    player: widget.player,
                    downloads: widget.downloads,
                    limit: 5,
                  )
                else
                  HomeCardShelf(cards: shelf.cards, onTap: _openCard),
              ],
            if (page.continuation != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: widget.home.loadingMore
                      ? const CupertinoActivityIndicator()
                      : CupertinoButton(
                          onPressed: widget.home.loadMore,
                          child: const Text('Descubrir más'),
                        ),
                ),
              ),
            const SizedBox(height: 140),
          ],
        );
      },
    );
  }
}
