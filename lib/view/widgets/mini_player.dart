import 'dart:ui';

import 'package:flutter/cupertino.dart';

import '../../app/apple_music_theme.dart';
import '../../controller/player_controller.dart';
import 'artwork_image.dart';

/// Floating frosted-glass Apple Music MiniPlayer bar docked above the CupertinoTabBar.
class MiniPlayer extends StatelessWidget {
  final PlayerController player;
  final VoidCallback onOpenNowPlaying;

  const MiniPlayer({
    super.key,
    required this.player,
    required this.onOpenNowPlaying,
  });

  @override
  Widget build(BuildContext context) {
    final track = player.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final progress = player.duration.inMilliseconds > 0
        ? (player.position.inMilliseconds / player.duration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: GestureDetector(
        onTap: onOpenNowPlaying,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              height: 58,
              decoration: BoxDecoration(
                color: AppleMusicTheme.miniPlayerBg(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppleMusicTheme.separator(context),
                  width: 0.5,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          Hero(
                            tag: 'now_playing_artwork_${track.id}',
                            child: ArtworkImage(
                              thumbs: track.thumbs,
                              size: 40,
                              borderRadius: 6,
                              cdnPx: 226,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppleMusicTheme.labelPrimary(context),
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (track.artistLine.isNotEmpty)
                                  Text(
                                    track.artistLine,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppleMusicTheme.labelSecondary(context),
                                      fontSize: 12.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (player.loadingTrack || player.isBuffering)
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12),
                              child: CupertinoActivityIndicator(radius: 9),
                            )
                          else
                            CupertinoButton(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(36, 36),
                              onPressed: player.togglePlayPause,
                              child: Icon(
                                player.isPlaying
                                    ? CupertinoIcons.pause_fill
                                    : CupertinoIcons.play_fill,
                                color: AppleMusicTheme.labelPrimary(context),
                                size: 22,
                              ),
                            ),
                          CupertinoButton(
                            padding: const EdgeInsets.only(left: 2, right: 4),
                            minimumSize: const Size(36, 36),
                            onPressed: player.skipNext,
                            child: Icon(
                              CupertinoIcons.forward_fill,
                              color: AppleMusicTheme.labelPrimary(context),
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 2,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: progress,
                        child: Container(color: AppleMusicTheme.accent),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

