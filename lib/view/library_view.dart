import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../app/apple_music_theme.dart';
import '../controller/download_controller.dart';
import '../controller/player_controller.dart';
import '../controller/playlist_controller.dart';
import '../controller/profile_controller.dart';
import '../dao/link_song_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/download_dto.dart';
import '../dto/playlist_dto.dart';
import 'about_view.dart';
import 'link_song_sheet.dart';
import 'local_music_view.dart';
import 'local_playlist_view.dart';
import 'offline_album_view.dart';
import 'settings_view.dart';
import 'spotify_import_view.dart';
import 'widgets/artwork_image.dart';
import 'widgets/download_indicator.dart';
import 'widgets/profile_switcher_sheet.dart';
import 'widgets/track_context_menu.dart';
import 'widgets/track_tile.dart';

/// Apple Music-style "Biblioteca" tab focused on Offline Downloads (.m4a + covers + lyrics)
/// and custom playlists scoped strictly to the active user profile.
class LibraryView extends StatefulWidget {
  final DownloadController downloads;
  final PlayerController player;
  final ProfileController profiles;
  final YtmDao ytmDao;

  const LibraryView({
    super.key,
    required this.downloads,
    required this.player,
    required this.profiles,
    required this.ytmDao,
  });

  @override
  State<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<LibraryView> {
  bool _isGridView = false;

  @override
  Widget build(BuildContext context) {
    final downloads = widget.downloads;
    final player = widget.player;
    final profiles = widget.profiles;

    return CupertinoPageScaffold(
      child: ListenableBuilder(
        listenable: Listenable.merge([downloads, player, profiles]),
        builder: (context, _) {
          final entries = downloads.downloads;
          // Songs waiting in a playlist download are summarised by the job row.
          final tasks = downloads.activeTasks.values
              .where((t) => t.status != DownloadStatus.queued)
              .toList();
          final jobs = downloads.collectionJobs;
          final offlineTracks = entries.map((e) => e.track).toList();
          final activeProfile = profiles.activeProfile;

          // Songs that came with a downloaded playlist live in that playlist,
          // not as loose songs.
          final inDownloadedPlaylists = <String>{
            for (final pl in PlaylistScope.maybeOf(context)?.playlists ??
                const <LocalPlaylistDto>[])
              if (pl.isDownloadedCollection) ...pl.tracks.map((t) => t.id),
          };
          // Group downloaded tracks belonging to an album (>= 2 tracks) so
          // full albums don't clutter the library as loose individual tracks.
          final albumGroups = <String, List<DownloadEntryDto>>{};
          for (final e in entries) {
            if (inDownloadedPlaylists.contains(e.videoId)) continue;
            final alb = e.track.album?.name.trim() ?? '';
            if (alb.isNotEmpty) {
              albumGroups.putIfAbsent(alb, () => []).add(e);
            }
          }
          final groupedAlbums = albumGroups.entries
              .where((g) => g.value.length >= 2)
              .toList()
            ..sort((a, b) => b.value.length.compareTo(a.value.length));
          final groupedAlbumNames = groupedAlbums.map((g) => g.key).toSet();
          final looseEntries = entries.where((e) {
            if (inDownloadedPlaylists.contains(e.videoId)) return false;
            final alb = e.track.album?.name.trim() ?? '';
            return alb.isEmpty || !groupedAlbumNames.contains(alb);
          }).toList();
          final looseTracks = looseEntries.map((e) => e.track).toList();

          return CustomScrollView(
            slivers: [
              CupertinoSliverNavigationBar(
                largeTitle: Text('Biblioteca'),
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
                    SizedBox(width: 10),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      onPressed: () => SettingsView.open(
                        context,
                        profiles: profiles,
                        downloads: widget.downloads,
                        equalizer: widget.player.equalizer,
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
                        color: AppleMusicTheme.surface(context),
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
                                style: TextStyle(
                                  color: CupertinoColors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Perfil: ${activeProfile.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppleMusicTheme.labelPrimary(context),
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'Biblioteca aislada · Toca para cambiar de perfil',
                                  style: TextStyle(
                                    color: AppleMusicTheme.labelSecondary(context),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            CupertinoIcons.chevron_up_chevron_down,
                            color: AppleMusicTheme.labelSecondary(context),
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Música local + Canción de un TikTok
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppleMusicTheme.surface(context),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        _LibraryShortcut(
                          icon: CupertinoIcons.folder_fill,
                          title: 'Música local',
                          subtitle: 'Las canciones que ya tienes en tu teléfono',
                          onTap: () => Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) => LocalMusicView(
                                player: player,
                                downloads: downloads,
                              ),
                            ),
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.only(left: 58),
                          height: 0.5,
                          color: AppleMusicTheme.separator(context),
                        ),
                        _LibraryShortcut(
                          icon: CupertinoIcons.link,
                          title: 'Canción de un TikTok',
                          subtitle: 'Copia el link del video y toca aquí',
                          onTap: () => _openTikTokFromClipboard(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Local Custom Playlists for active profile
              Builder(
                builder: (context) {
                  final playlistCtrl = PlaylistScope.maybeOf(context);
                  if (playlistCtrl == null) {
                    return SliverToBoxAdapter(child: SizedBox.shrink());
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
                              Icon(
                                CupertinoIcons.music_note_list,
                                color: AppleMusicTheme.accent,
                                size: 21,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Playlists (${userPlaylists.length})',
                                style: TextStyle(
                                  color: AppleMusicTheme.labelPrimary(context),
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
                                color: AppleMusicTheme.surface(context),
                                borderRadius: BorderRadius.circular(14),
                                onPressed: () =>
                                    _showNewPlaylistOptions(context, playlistCtrl),
                                child: Row(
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
                              separatorBuilder: (_, _) => SizedBox(width: 12),
                              itemBuilder: (context, i) {
                                final pl = userPlaylists[i];
                                final thumbs = pl.coverThumbs;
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
                                            color: AppleMusicTheme.surface(context),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: thumbs.isNotEmpty
                                              ? ArtworkImage(
                                                  thumbs: thumbs,
                                                  size: 118,
                                                  borderRadius: 10,
                                                  cdnPx: 300,
                                                )
                                              : Center(
                                                  child: Icon(
                                                    CupertinoIcons.music_note_list,
                                                    color: AppleMusicTheme.accent,
                                                    size: 36,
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
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          pl.isDownloadedCollection
                                              ? '${pl.tracks.where((t) => downloads.isDownloaded(t.id)).length} de ${pl.tracks.length} descargadas'
                                              : pl.isSpotifyImport
                                                  ? 'De Spotify · ${pl.tracks.length}'
                                                  : '${pl.tracks.length} canciones',
                                          style: TextStyle(
                                            color: AppleMusicTheme.labelSecondary(context),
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
              if (tasks.isNotEmpty || jobs.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Descargando',
                          style: TextStyle(
                            color: AppleMusicTheme.labelPrimary(context),
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 8),
                        for (final j in jobs) _buildJobTile(j),
                        for (final t in tasks) _buildActiveTaskTile(t),
                      ],
                    ),
                  ),
                ),
              // Grouped Downloaded Albums (2+ tracks from same album)
              if (groupedAlbums.isNotEmpty)
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                        child: Row(
                          children: [
                            Icon(
                              CupertinoIcons.music_albums_fill,
                              color: AppleMusicTheme.accent,
                              size: 21,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Álbumes descargados (${groupedAlbums.length})',
                              style: TextStyle(
                                color: AppleMusicTheme.labelPrimary(context),
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 184,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: groupedAlbums.length,
                          separatorBuilder: (_, _) => SizedBox(width: 12),
                          itemBuilder: (context, i) {
                            final albName = groupedAlbums[i].key;
                            final items = groupedAlbums[i].value;
                            final first = items.first;
                            return GestureDetector(
                              onTap: () => Navigator.of(context).push(
                                CupertinoPageRoute<void>(
                                  builder: (_) => OfflineAlbumView(
                                    albumTitle: albName,
                                    entries: items,
                                    player: player,
                                    downloads: downloads,
                                  ),
                                ),
                              ),
                              child: SizedBox(
                                width: 132,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ArtworkImage(
                                      thumbs: first.track.thumbs,
                                      localCoverPath: first.coverPath,
                                      size: 132,
                                      borderRadius: 12,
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
                                      '${items.length} canciones',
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

              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Row(
                    children: [
                      Icon(
                        CupertinoIcons.arrow_down_circle_fill,
                        color: AppleMusicTheme.accent,
                        size: 22,
                      ),
                      SizedBox(width: 8),
                      Text(
                        groupedAlbums.isNotEmpty
                            ? 'Canciones sueltas (${looseEntries.length})'
                            : 'Descargas (${entries.length})',
                        style: TextStyle(
                          color: AppleMusicTheme.labelPrimary(context),
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (offlineTracks.isNotEmpty) ...[
                        if (looseEntries.isNotEmpty) ...[
                          CupertinoButton(
                            padding: const EdgeInsets.all(6),
                            minimumSize: Size.zero,
                            color: AppleMusicTheme.surface(context),
                            borderRadius: BorderRadius.circular(10),
                            onPressed: () =>
                                setState(() => _isGridView = !_isGridView),
                            child: Icon(
                              _isGridView
                                  ? CupertinoIcons.list_bullet
                                  : CupertinoIcons.square_grid_2x2,
                              size: 16,
                              color: AppleMusicTheme.labelPrimary(context),
                            ),
                          ),
                          SizedBox(width: 8),
                        ],
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                          color: AppleMusicTheme.surface(context),
                          borderRadius: BorderRadius.circular(14),
                          onPressed: () =>
                              player.playQueue(offlineTracks, shuffled: true),
                          child: Row(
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
                    ],
                  ),
                ),
              ),
              if (entries.isEmpty)
                SliverFillRemaining(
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
                            color: AppleMusicTheme.labelTertiary(context),
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Sin descargas todavía',
                            style: TextStyle(
                              color: AppleMusicTheme.labelPrimary(context),
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Toca "•••" en cualquier canción para guardarla en .m4a con su portada y letras para escuchar sin conexión.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppleMusicTheme.labelSecondary(context),
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (looseEntries.isEmpty)
                SliverToBoxAdapter(child: SizedBox(height: 140))
              else ...[
                if (_isGridView)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        childAspectRatio: 0.76,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, i) {
                          final entry = looseEntries[i];
                          final isCurrent =
                              player.currentTrack?.id == entry.track.id;
                          return GestureDetector(
                            onTap: () => player.playQueue(
                              looseTracks,
                              startIndex: i,
                            ),
                            onLongPress: () => showTrackContextMenu(
                              context,
                              track: entry.track,
                              playerController: player,
                              downloadController: downloads,
                              localCoverPath: entry.coverPath,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: LayoutBuilder(
                                    builder: (_, c) => Stack(
                                      children: [
                                        ArtworkImage(
                                          thumbs: entry.track.thumbs,
                                          localCoverPath: entry.coverPath,
                                          size: c.maxWidth,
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
                                    ),
                                  ),
                                ),
                                SizedBox(height: 6),
                                Text(
                                  entry.track.title,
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
                                  entry.track.artistLine,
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
                        childCount: looseEntries.length,
                      ),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, i) {
                        final entry = looseEntries[i];
                        return TrackTile(
                          track: entry.track,
                          localCoverPath: entry.coverPath,
                          playerController: player,
                          downloadController: downloads,
                          showDownloadedMark: false,
                          onTap: () => player.playQueue(
                            looseTracks,
                            startIndex: i,
                          ),
                        );
                      },
                      childCount: looseEntries.length,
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

  Future<void> _openTikTokFromClipboard(BuildContext context) async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!context.mounted) return;
    if (LinkSongDao.isTikTokLink(text)) {
      await LinkSongSheet.show(
        context,
        text: text,
        ytmDao: widget.ytmDao,
        player: widget.player,
        downloads: widget.downloads,
      );
      return;
    }
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Canción de un TikTok'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'En TikTok toca Compartir → Copiar enlace y vuelve a tocar aquí. '
            'También puedes elegir Compartir → Apolo, o pegar el link en Buscar.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  void _showNewPlaylistOptions(
    BuildContext context,
    PlaylistController playlistCtrl,
  ) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _showCreatePlaylistDialog(context, playlistCtrl);
            },
            child: const Text('Nueva playlist'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => SpotifyImportView(
                    ytmDao: widget.ytmDao,
                    playlists: playlistCtrl,
                    player: widget.player,
                    downloads: widget.downloads,
                  ),
                ),
              );
            },
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Importar playlist de Spotify'),
                SizedBox(width: 8),
                BetaBadge(),
              ],
            ),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar'),
        ),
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
        title: Text('Nueva playlist'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            placeholder: 'Ej. Gym, C-Kan, Viaje…',
            autofocus: true,
            style: TextStyle(color: AppleMusicTheme.labelPrimary(context)),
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
            child: Text('Cancelar'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () async {
              final name = ctrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(ctx);
              await playlistCtrl.createPlaylist(name);
            },
            child: Text('Crear'),
          ),
        ],
      ),
    );
  }

  Widget _buildJobTile(CollectionDownloadJob job) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppleMusicTheme.surface(context),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          DownloadProgressRing(progress: job.progress, size: 26, stopping: job.cancelled),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  job.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppleMusicTheme.labelPrimary(context),
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  job.cancelled
                      ? 'Deteniendo…'
                      : '${job.finished} de ${job.total} canciones${job.failed > 0 ? ' · ${job.failed} con error' : ''}',
                  style: TextStyle(color: AppleMusicTheme.labelSecondary(context), fontSize: 12.5),
                ),
              ],
            ),
          ),
          if (!job.cancelled)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(32, 32),
              onPressed: () => widget.downloads.cancelCollection(job.id),
              child: Icon(
                CupertinoIcons.stop_circle,
                color: AppleMusicTheme.labelSecondary(context),
                size: 22,
              ),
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
        color: AppleMusicTheme.surface(context),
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
                  style: TextStyle(
                    color: AppleMusicTheme.labelPrimary(context),
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 4),
                if (task.status == DownloadStatus.failed)
                  Text(
                    task.error ?? 'Error al descargar',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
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
                          Container(color: AppleMusicTheme.surfaceElevated(context)),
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
          SizedBox(width: 12),
          Text(
            task.status == DownloadStatus.failed ? 'Error' : '$pct%',
            style: TextStyle(
              color: AppleMusicTheme.labelSecondary(context),
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Row of the shortcuts card at the top of the Library.
class _LibraryShortcut extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _LibraryShortcut({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppleMusicTheme.accentSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 18, color: AppleMusicTheme.accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: AppleMusicTheme.labelPrimary(context),
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: AppleMusicTheme.labelSecondary(context),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right,
                size: 15, color: AppleMusicTheme.labelTertiary(context)),
          ],
        ),
      ),
    );
  }
}
