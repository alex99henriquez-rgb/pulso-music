import 'package:flutter/cupertino.dart';

import '../app/apple_music_theme.dart';
import '../controller/download_controller.dart';
import '../controller/player_controller.dart';
import '../controller/playlist_controller.dart';
import '../controller/profile_controller.dart';
import '../dto/download_dto.dart';
import 'about_view.dart';
import 'local_playlist_view.dart';
import 'widgets/artwork_image.dart';
import 'widgets/profile_switcher_sheet.dart';
import 'widgets/track_tile.dart';

/// Apple Music-style "Biblioteca" tab focused on Offline Downloads (.m4a + covers + lyrics)
/// scoped strictly to the active user profile.
class LibraryView extends StatelessWidget {
  final DownloadController downloads;
  final PlayerController player;
  final ProfileController profiles;

  const LibraryView({
    super.key,
    required this.downloads,
    required this.player,
    required this.profiles,
  });

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      child: ListenableBuilder(
        listenable: Listenable.merge([downloads, player, profiles]),
        builder: (context, _) {
          final entries = downloads.downloads;
          final tasks = downloads.activeTasks.values.toList();
          final offlineTracks = entries.map((e) => e.track).toList();
          final activeProfile = profiles.activeProfile;

          return CustomScrollView(
            slivers: [
              CupertinoSliverNavigationBar(
                largeTitle: const Text('Biblioteca'),
                border: null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProfileAvatarButton(
                      profiles: profiles,
                      onTap: () => ProfileSwitcherSheet.show(
                        context,
                        profiles: profiles,
                      ),
                    ),
                    const SizedBox(width: 10),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      onPressed: () => AboutView.open(context),
                      child: const Icon(
                        CupertinoIcons.info_circle,
                        color: AppleMusicTheme.accent,
                        size: 24,
                      ),
                    ),
                  ],
                ),
              ),
              // Active profile selector banner
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: GestureDetector(
                    onTap: () => ProfileSwitcherSheet.show(
                      context,
                      profiles: profiles,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppleMusicTheme.surfaceDark,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0x22FFFFFF),
                          width: 0.7,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: activeProfile.color,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                activeProfile.initials,
                                style: const TextStyle(
                                  color: CupertinoColors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Perfil: ${activeProfile.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: CupertinoColors.white,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const Text(
                                  'Biblioteca aislada · Toca para cambiar de perfil',
                                  style: TextStyle(
                                    color: AppleMusicTheme.labelSecondaryDark,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            CupertinoIcons.chevron_up_chevron_down,
                            color: AppleMusicTheme.labelSecondaryDark,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Local Custom Playlists for active profile
              Builder(
                builder: (context) {
                  final playlistCtrl = PlaylistScope.maybeOf(context);
                  if (playlistCtrl == null) {
                    return const SliverToBoxAdapter(child: SizedBox.shrink());
                  }
                  final userPlaylists = playlistCtrl.playlists;
                  return SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                          child: Row(
                            children: [
                              const Icon(
                                CupertinoIcons.music_note_list,
                                color: AppleMusicTheme.accent,
                                size: 21,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Playlists (${userPlaylists.length})',
                                style: const TextStyle(
                                  color: CupertinoColors.white,
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              CupertinoButton(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                minimumSize: Size.zero,
                                color: AppleMusicTheme.surfaceDark,
                                borderRadius: BorderRadius.circular(14),
                                onPressed: () =>
                                    _showCreatePlaylistDialog(context, playlistCtrl),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(CupertinoIcons.plus,
                                        size: 14, color: AppleMusicTheme.accent),
                                    SizedBox(width: 4),
                                    Text(
                                      'Nueva',
                                      style: TextStyle(
                                        color: AppleMusicTheme.accent,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (userPlaylists.isNotEmpty)
                          SizedBox(
                            height: 162,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: userPlaylists.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 12),
                              itemBuilder: (context, i) {
                                final pl = userPlaylists[i];
                                final thumbs = pl.tracks.isNotEmpty
                                    ? pl.tracks.first.thumbs
                                    : const [];
                                return GestureDetector(
                                  onTap: () => Navigator.of(context).push(
                                    CupertinoPageRoute<void>(
                                      builder: (_) => LocalPlaylistView(
                                        playlistId: pl.id,
                                        playlists: playlistCtrl,
                                        player: player,
                                        downloads: downloads,
                                      ),
                                    ),
                                  ),
                                  child: SizedBox(
                                    width: 118,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          width: 118,
                                          height: 118,
                                          decoration: BoxDecoration(
                                            color: AppleMusicTheme.surfaceDark,
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: thumbs.isNotEmpty
                                              ? ArtworkImage(
                                                  thumbs: pl.tracks.first.thumbs,
                                                  size: 118,
                                                  borderRadius: 10,
                                                  cdnPx: 300,
                                                )
                                              : const Center(
                                                  child: Icon(
                                                    CupertinoIcons.music_note_list,
                                                    color: AppleMusicTheme.accent,
                                                    size: 36,
                                                  ),
                                                ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          pl.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: CupertinoColors.white,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '${pl.tracks.length} canciones',
                                          style: const TextStyle(
                                            color: AppleMusicTheme.labelSecondaryDark,
                                            fontSize: 11.5,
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
                },
              ),
              if (tasks.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Descargando',
                          style: TextStyle(
                            color: CupertinoColors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final t in tasks) _buildActiveTaskTile(t),
                      ],
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Row(
                    children: [
                      const Icon(
                        CupertinoIcons.arrow_down_circle_fill,
                        color: AppleMusicTheme.accent,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Descargas (${entries.length})',
                        style: const TextStyle(
                          color: CupertinoColors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (offlineTracks.isNotEmpty)
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          color: AppleMusicTheme.surfaceDark,
                          borderRadius: BorderRadius.circular(14),
                          onPressed: () =>
                              player.playQueue(offlineTracks, shuffled: true),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.shuffle,
                                  size: 14, color: AppleMusicTheme.accent),
                              SizedBox(width: 5),
                              Text(
                                'Aleatorio',
                                style: TextStyle(
                                  color: AppleMusicTheme.accent,
                                  fontSize: 13,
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
              if (entries.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.cloud_download,
                            size: 48,
                            color: AppleMusicTheme.labelTertiaryDark,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Sin descargas todavía',
                            style: TextStyle(
                              color: CupertinoColors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Toca "•••" en cualquier canción para guardarla en .m4a con su portada y letras para escuchar sin conexión.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppleMusicTheme.labelSecondaryDark,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final entry = entries[i];
                      return TrackTile(
                        track: entry.track,
                        localCoverPath: entry.coverPath,
                        playerController: player,
                        downloadController: downloads,
                        onTap: () => player.playQueue(
                          offlineTracks,
                          startIndex: i,
                        ),
                      );
                    },
                    childCount: entries.length,
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 140)),
              ],
            ],
          );
        },
      ),
    );
  }

  void _showCreatePlaylistDialog(
    BuildContext context,
    PlaylistController playlistCtrl,
  ) {
    final ctrl = TextEditingController();
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Nueva playlist'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            placeholder: 'Ej. Gym, C-Kan, Viaje…',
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
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(ctx);
              await playlistCtrl.createPlaylist(name);
            },
            child: const Text('Crear'),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTaskTile(DownloadTaskDto task) {
    final pct = (task.progress * 100).round();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppleMusicTheme.surfaceDark,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                if (task.status == DownloadStatus.failed)
                  Text(
                    task.error ?? 'Error al descargar',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CupertinoColors.systemRed,
                      fontSize: 12,
                    ),
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 4,
                      child: Stack(
                        children: [
                          Container(color: AppleMusicTheme.surfaceElevatedDark),
                          FractionallySizedBox(
                            widthFactor: task.progress.clamp(0.0, 1.0),
                            child: Container(color: AppleMusicTheme.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            task.status == DownloadStatus.failed ? 'Error' : '$pct%',
            style: const TextStyle(
              color: AppleMusicTheme.labelSecondaryDark,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

