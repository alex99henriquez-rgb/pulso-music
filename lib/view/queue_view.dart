import 'package:flutter/cupertino.dart';

import '../app/apple_music_theme.dart';
import '../controller/player_controller.dart';
import 'widgets/artwork_image.dart';

/// Apple Music "A continuación" queue & Autoplay view inside Now Playing.
class QueueView extends StatelessWidget {
  final PlayerController player;

  const QueueView({super.key, required this.player});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final q = player.queue;
        final cur = player.currentIndex;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Row(
                children: [
                  const Text(
                    'A continuación',
                    style: TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  _PillIcon(
                    icon: CupertinoIcons.shuffle,
                    active: player.shuffle,
                    onTap: player.toggleShuffle,
                  ),
                  const SizedBox(width: 8),
                  _PillIcon(
                    icon: player.repeat.repeatsSong
                        ? CupertinoIcons.repeat_1
                        : CupertinoIcons.repeat,
                    active: player.repeat != PlaybackRepeatMode.off,
                    onTap: player.cycleRepeat,
                  ),
                  const SizedBox(width: 8),
                  _PillIcon(
                    icon: CupertinoIcons.infinite,
                    active: player.autoplayRadio,
                    onTap: player.toggleAutoplayRadio,
                  ),
                ],
              ),
            ),
            // v1.0.13: aviso discreto cuando la cola viva se reacomodó.
            if (player.queueAdjustedNote != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    const Icon(
                      CupertinoIcons.sparkles,
                      size: 14,
                      color: Color(0xB3FFFFFF),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        player.queueAdjustedNote!,
                        style: const TextStyle(
                          color: Color(0xB3FFFFFF),
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (q.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    _TextPill(
                      icon: CupertinoIcons.antenna_radiowaves_left_right,
                      label: 'Similares',
                      onTap: player.appendSimilar,
                    ),
                    const SizedBox(width: 8),
                    if (cur >= 0 && cur < q.length - 1)
                      _TextPill(
                        icon: CupertinoIcons.clear,
                        label: 'Limpiar siguientes',
                        onTap: player.clearUpNext,
                      ),
                    const Spacer(),
                    const Text(
                      'Arrastra ≡ para ordenar',
                      style: TextStyle(color: Color(0x66FFFFFF), fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: q.isEmpty
                  ? const Center(
                      child: Text(
                        'La cola está vacía',
                        style: TextStyle(color: Color(0x99FFFFFF)),
                      ),
                    )
                  : ReorderableList(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: q.length,
                      onReorder: player.moveQueueItem,
                      proxyDecorator: (child, _, _) => Container(
                        decoration: BoxDecoration(
                          color: const Color(0xEE24242F),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18)],
                        ),
                        child: child,
                      ),
                      itemBuilder: (context, i) {
                        final t = q[i];
                        final isCurrent = i == cur;
                        final row = GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => player.jumpToIndex(i),
                          child: Container(
                            color: isCurrent
                                ? const Color(0x22FFFFFF)
                                : CupertinoColors.transparent,
                            padding: const EdgeInsets.only(
                              left: 20,
                              right: 6,
                              top: 8,
                              bottom: 8,
                            ),
                            child: Row(
                              children: [
                                ArtworkImage(
                                  thumbs: t.thumbs,
                                  size: 46,
                                  borderRadius: 6,
                                  cdnPx: 226,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: isCurrent
                                              ? AppleMusicTheme.accent
                                              : CupertinoColors.white,
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        t.artistLine,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0x99FFFFFF),
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // v1.0.13: fijada por ti (la cola viva no la mueve).
                                if (!isCurrent && player.isPinned(t.id))
                                  const Padding(
                                    padding: EdgeInsets.only(right: 4),
                                    child: Icon(
                                      CupertinoIcons.pin_fill,
                                      color: Color(0x99FFFFFF),
                                      size: 14,
                                    ),
                                  ),
                                if (isCurrent)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 8),
                                    child: Icon(
                                      CupertinoIcons.waveform,
                                      color: AppleMusicTheme.accent,
                                      size: 18,
                                    ),
                                  ),
                                ReorderableDragStartListener(
                                  index: i,
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    child: Icon(
                                      CupertinoIcons.line_horizontal_3,
                                      color: Color(0x99FFFFFF),
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                        final key = ValueKey('q_${i}_${t.id}');
                        if (isCurrent) return KeyedSubtree(key: key, child: row);
                        return Dismissible(
                          key: key,
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 24),
                            color: const Color(0xFFFF2D55),
                            child: const Icon(CupertinoIcons.trash, color: CupertinoColors.white),
                          ),
                          onDismissed: (_) => player.removeFromQueue(i),
                          child: row,
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _PillIcon extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _PillIcon({
    required this.icon,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 30,
        decoration: BoxDecoration(
          color: active ? CupertinoColors.white : const Color(0x22FFFFFF),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          size: 17,
          color: active ? CupertinoColors.black : CupertinoColors.white,
        ),
      ),
    );
  }
}

class _TextPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _TextPill({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0x22FFFFFF),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: CupertinoColors.white),
              const SizedBox(width: 5),
              Text(label, style: const TextStyle(color: CupertinoColors.white, fontSize: 12.5)),
            ],
          ),
        ),
      );
}
