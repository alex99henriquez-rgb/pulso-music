import 'package:flutter/cupertino.dart';

import '../app/apple_music_theme.dart';
import '../controller/download_controller.dart';
import '../controller/player_controller.dart';
import '../controller/playlist_controller.dart';
import 'widgets/artwork_image.dart';
import 'widgets/track_tile.dart';

/// Detail page for a local profile-scoped custom playlist.
class LocalPlaylistView extends StatelessWidget {
  final String playlistId;
  final PlaylistController playlists;
  final PlayerController player;
  final DownloadController downloads;

  const LocalPlaylistView({
    super.key,
    required this.playlistId,
    required this.playlists,
    required this.player,
    required this.downloads,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([playlists, player, downloads]),
      builder: (context, _) {
        final pl = playlists.byId(playlistId);
        if (pl == null) {
          return const CupertinoPageScaffold(
            navigationBar: CupertinoNavigationBar(middle: Text('Playlist')),
            child: Center(
              child: Text(
                'Esta playlist ya no existe.',
                style: TextStyle(color: AppleMusicTheme.labelSecondaryDark),
              ),
            ),
          );
        }

        final coverThumbs =
            pl.tracks.isNotEmpty ? pl.tracks.first.thumbs : const [];

        return CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            middle: Text(pl.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _showPlaylistOptions(context, pl.name),
              child: const Icon(CupertinoIcons.ellipsis_circle, size: 22),
            ),
          ),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 102, 24, 18),
                  child: Column(
                    children: [
                      Container(
                        width: 210,
                        height: 210,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: AppleMusicTheme.surfaceDark,
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x66000000),
                              blurRadius: 24,
                              offset: Offset(0, 12),
                            ),
                          ],
                        ),
                        child: coverThumbs.isNotEmpty
                            ? ArtworkImage(
                                thumbs: pl.tracks.first.thumbs,
                                size: 210,
                                borderRadius: 14,
                                cdnPx: 800,
                              )
                            : const Center(
                                child: Icon(
                                  CupertinoIcons.music_note_list,
                                  size: 64,
                                  color: AppleMusicTheme.accent,
                                ),
                              ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        pl.name,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: CupertinoColors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${pl.tracks.length} ${pl.tracks.length == 1 ? 'canción' : 'canciones'}',
                        style: const TextStyle(
                          color: AppleMusicTheme.labelSecondaryDark,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: CupertinoButton(
                              color: AppleMusicTheme.surfaceDark,
                              borderRadius: BorderRadius.circular(12),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              onPressed: pl.tracks.isEmpty
                                  ? null
                                  : () => player.playQueue(pl.tracks),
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
                              onPressed: pl.tracks.isEmpty
                                  ? null
                                  : () => player.playQueue(
                                        pl.tracks,
                                        shuffled: true,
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
              if (pl.tracks.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'Mantén presionada cualquier canción o toca "•••" para agregarla a esta playlist.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppleMusicTheme.labelSecondaryDark,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                )
              else ...[
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final t = pl.tracks[i];
                      return Dismissible(
                        key: ValueKey('${pl.id}_${t.id}'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          color: CupertinoColors.systemRed,
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          child: const Icon(
                            CupertinoIcons.trash,
                            color: CupertinoColors.white,
                          ),
                        ),
                        onDismissed: (_) => playlists.removeTrack(pl.id, t.id),
                        child: TrackTile(
                          track: t,
                          playerController: player,
                          downloadController: downloads,
                          onTap: () => player.playQueue(
                            pl.tracks,
                            startIndex: i,
                          ),
                        ),
                      );
                    },
                    childCount: pl.tracks.length,
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 140)),
              ],
            ],
          ),
        );
      },
    );
  }

  void _showPlaylistOptions(BuildContext context, String currentName) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(currentName),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _showRenameDialog(context, currentName);
            },
            child: const Text('Renombrar playlist'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(ctx);
              await playlists.deletePlaylist(playlistId);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Eliminar playlist'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar'),
        ),
      ),
    );
  }

  void _showRenameDialog(BuildContext context, String currentName) {
    final ctrl = TextEditingController(text: currentName);
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Renombrar playlist'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            style: const TextStyle(color: CupertinoColors.white),
            decoration: BoxDecoration(
              color: const Color(0xFF2C2C2E),
              borderRadius: BorderRadius.circular(8),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final n = ctrl.text.trim();
              if (n.isEmpty) return;
              Navigator.pop(ctx);
              await playlists.renamePlaylist(playlistId, n);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }
}

