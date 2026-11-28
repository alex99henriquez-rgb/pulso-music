import 'package:flutter/cupertino.dart';

import '../app/apple_music_theme.dart';
import '../controller/collection_controller.dart';
import '../controller/download_controller.dart';
import '../controller/player_controller.dart';
import '../dao/ytm_dao.dart';
import 'widgets/artwork_image.dart';
import 'widgets/track_tile.dart';

/// Apple Music-style Album / Playlist detail page.
class CollectionView extends StatefulWidget {
  final String browseId;
  final bool isAlbum;
  final String initialTitle;
  final YtmDao ytmDao;
  final PlayerController player;
  final DownloadController downloads;

  const CollectionView({
    super.key,
    required this.browseId,
    required this.isAlbum,
    required this.initialTitle,
    required this.ytmDao,
    required this.player,
    required this.downloads,
  });

  @override
  State<CollectionView> createState() => _CollectionViewState();
}

class _CollectionViewState extends State<CollectionView> {
  late final CollectionController _controller;

  @override
  void initState() {
    super.initState();
    _controller = CollectionController(widget.ytmDao)
      ..loadCollection(widget.browseId, isAlbum: widget.isAlbum);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: Text(
          widget.initialTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: ListenableBuilder(
          listenable: _controller,
          builder: (_, _) {
            final col = _controller.collection;
            if (col == null || col.tracks.isEmpty) return const SizedBox.shrink();
            return CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => widget.downloads.downloadMany(col.tracks),
              child: const Icon(CupertinoIcons.arrow_down_circle, size: 22),
            );
          },
        ),
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([_controller, widget.player, widget.downloads]),
        builder: (context, _) {
          if (_controller.loading) {
            return const Center(child: CupertinoActivityIndicator(radius: 14));
          }
          if (_controller.error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _controller.error!,
                      style: const TextStyle(color: AppleMusicTheme.labelSecondaryDark),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    CupertinoButton.filled(
                      onPressed: () => _controller.loadCollection(
                        widget.browseId,
                        isAlbum: widget.isAlbum,
                      ),
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            );
          }

          final col = _controller.collection;
          if (col == null) return const SizedBox.shrink();

          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 100, 24, 18),
                  child: Column(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 24,
                              offset: Offset(0, 12),
                            ),
                          ],
                        ),
                        child: ArtworkImage(
                          thumbs: col.thumbs,
                          size: 230,
                          borderRadius: 12,
                          cdnPx: 800,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        col.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: CupertinoColors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      if (col.artists.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          col.artists.map((a) => a.name).join(', '),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppleMusicTheme.accent,
                            fontSize: 17,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (col.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          col.subtitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppleMusicTheme.labelSecondaryDark,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      // Apple Music Play / Shuffle pill buttons
                      Row(
                        children: [
                          Expanded(
                            child: CupertinoButton(
                              color: AppleMusicTheme.surfaceDark,
                              borderRadius: BorderRadius.circular(12),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              onPressed: col.tracks.isEmpty
                                  ? null
                                  : () => widget.player.playQueue(
                                        col.tracks,
                                        collection: ActiveCollectionContext(
                                          browseId: widget.browseId,
                                          isAlbum: widget.isAlbum,
                                          title: col.title.isNotEmpty
                                              ? col.title
                                              : widget.initialTitle,
                                        ),
                                      ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(CupertinoIcons.play_fill,
                                      size: 18, color: AppleMusicTheme.accent),
                                  SizedBox(width: 8),
                                  Text(
                                    'Reproducir',
                                    style: TextStyle(
                                      color: AppleMusicTheme.accent,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: CupertinoButton(
                              color: AppleMusicTheme.surfaceDark,
                              borderRadius: BorderRadius.circular(12),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              onPressed: col.tracks.isEmpty
                                  ? null
                                  : () => widget.player.playQueue(
                                        col.tracks,
                                        shuffled: true,
                                        collection: ActiveCollectionContext(
                                          browseId: widget.browseId,
                                          isAlbum: widget.isAlbum,
                                          title: col.title.isNotEmpty
                                              ? col.title
                                              : widget.initialTitle,
                                        ),
                                      ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(CupertinoIcons.shuffle,
                                      size: 18, color: AppleMusicTheme.accent),
                                  SizedBox(width: 8),
                                  Text(
                                    'Aleatorio',
                                    style: TextStyle(
                                      color: AppleMusicTheme.accent,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final t = col.tracks[index];
                    return TrackTile(
                      track: t,
                      trackNumber: col.isAlbum ? index + 1 : null,
                      playerController: widget.player,
                      downloadController: widget.downloads,
                      onTap: () => widget.player.playQueue(
                        col.tracks,
                        startIndex: index,
                        collection: ActiveCollectionContext(
                          browseId: widget.browseId,
                          isAlbum: widget.isAlbum,
                          title: col.title.isNotEmpty
                              ? col.title
                              : widget.initialTitle,
                        ),
                      ),
                    );
                  },
                  childCount: col.tracks.length,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 140)),
            ],
          );
        },
      ),
    );
  }
}

