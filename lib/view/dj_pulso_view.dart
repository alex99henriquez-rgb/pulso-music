import 'package:flutter/cupertino.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../controller/dj_controller.dart';
import 'pulso/pulso_widgets.dart';
import 'widgets/artwork_image.dart';

/// DJ Pulso: sesiones infinitas por "vibra" con mezclador (crossfade 0–12 s
/// y presets Suave / Club / Radio / Sin mezcla).
class DjPulsoView extends StatelessWidget {
  const DjPulsoView({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context, rootNavigator: true).push(
        CupertinoPageRoute(builder: (_) => const DjPulsoView()),
      );

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    return CupertinoPageScaffold(
      backgroundColor: PulsoBrand.base,
      navigationBar: const CupertinoNavigationBar(
        middle: Text('DJ Pulso'),
        backgroundColor: Color(0xD90E0E16),
      ),
      child: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([s.dj, s.player]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.only(bottom: 140),
            children: [
              _Hero(dj: s.dj),
              const PulsoSectionTitle('Elige tu vibra', subtitle: 'Una sesión infinita armada con tus gustos'),
              _VibeGrid(dj: s.dj),
              const PulsoSectionTitle('Mezclador', subtitle: 'Cómo pasa de una canción a otra'),
              _Mixer(dj: s.dj),
              const _UpNext(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  final DjController dj;
  const _Hero({required this.dj});

  @override
  Widget build(BuildContext context) {
    final player = PulsoServices.I.player;
    final vibe = dj.vibe;
    final current = player.currentTrack;
    final colors = vibe?.colors ?? const [PulsoBrand.coral, PulsoBrand.violet];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [colors.first, colors.last, PulsoBrand.deep],
            stops: const [0, 0.55, 1],
          ),
          boxShadow: [
            BoxShadow(color: colors.first.withValues(alpha: 0.35), blurRadius: 30, offset: const Offset(0, 12)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                PulsoEqualizerBars(playing: player.isPlaying && vibe != null, height: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    vibe == null ? 'DJ Pulso' : 'Vibra: ${vibe.label}',
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.6,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              dj.building
                  ? 'Preparando la mezcla…'
                  : dj.error ??
                      (dj.notice != null ? '${dj.notice}\n${dj.announcement ?? ''}' : null) ??
                      dj.announcement ??
                      'Tu DJ personal: elige una vibra y la música no para. '
                          'Aprende de lo que escuchas completo, lo que saltas y tus Me gusta.',
              style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 15, height: 1.35),
            ),
            if (vibe != null && current != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0x33000000),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    ArtworkImage(thumbs: current.thumbs, size: 52, borderRadius: 10, cdnPx: 226),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(current.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: CupertinoColors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                          Text(current.artistLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13)),
                        ],
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(40, 40),
                      onPressed: player.togglePlayPause,
                      child: Icon(
                        player.isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                        color: CupertinoColors.white,
                        size: 28,
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(40, 40),
                      onPressed: player.skipNext,
                      child: const Icon(CupertinoIcons.forward_fill, color: CupertinoColors.white, size: 26),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _HeroButton(
                    label: vibe == null ? 'Sorpréndeme' : 'Cambiar vibra',
                    icon: CupertinoIcons.shuffle,
                    busy: dj.building,
                    onTap: dj.building ? null : dj.changeVibe,
                  ),
                ),
                if (vibe != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: _HeroButton(
                      label: 'Más similares',
                      icon: CupertinoIcons.antenna_radiowaves_left_right,
                      onTap: () async {
                        await PulsoServices.I.player.appendSimilar();
                        if (context.mounted) showPulsoToast(context, 'Agregamos canciones similares a la cola');
                      },
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool busy;
  const _HeroButton({required this.label, required this.icon, this.onTap, this.busy = false});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0x2EFFFFFF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x40FFFFFF)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              busy
                  ? const CupertinoActivityIndicator(color: CupertinoColors.white, radius: 9)
                  : Icon(icon, color: CupertinoColors.white, size: 17),
              const SizedBox(width: 8),
              Text(label,
                  style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w700, fontSize: 14.5)),
            ],
          ),
        ),
      );
}

class _VibeGrid extends StatelessWidget {
  final DjController dj;
  const _VibeGrid({required this.dj});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = (c.maxWidth - 12) / 2;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final v in DjVibe.values)
                GestureDetector(
                  onTap: dj.building ? null : () => dj.startVibe(v),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    width: w,
                    height: 104,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          v.colors.first.withValues(alpha: dj.vibe == v ? 0.95 : 0.55),
                          v.colors.last.withValues(alpha: dj.vibe == v ? 0.95 : 0.35),
                        ],
                      ),
                      border: Border.all(
                        color: dj.vibe == v ? CupertinoColors.white : PulsoBrand.cardBorder,
                        width: dj.vibe == v ? 1.6 : 0.8,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(v.icon, color: CupertinoColors.white, size: 24),
                        const Spacer(),
                        Text(v.label,
                            style: const TextStyle(
                                color: CupertinoColors.white, fontSize: 16.5, fontWeight: FontWeight.w800)),
                        Text(v.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 12)),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Mixer extends StatelessWidget {
  final DjController dj;
  const _Mixer({required this.dj});

  @override
  Widget build(BuildContext context) {
    final secs = dj.crossfadeSeconds;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: PulsoGlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in DjMixPreset.values)
                  GestureDetector(
                    onTap: () => dj.setPreset(p),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        gradient: dj.preset == p ? PulsoBrand.gradient : null,
                        color: dj.preset == p ? null : const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: PulsoBrand.cardBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(p.icon, size: 15, color: CupertinoColors.white),
                          const SizedBox(width: 6),
                          Text(p.label,
                              style: const TextStyle(
                                  color: CupertinoColors.white, fontWeight: FontWeight.w600, fontSize: 14)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Text('Transición',
                    style: TextStyle(color: CupertinoColors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                const Spacer(),
                Text(secs == 0 ? 'Sin mezcla' : '$secs s',
                    style: const TextStyle(color: PulsoBrand.coral, fontSize: 15, fontWeight: FontWeight.w700)),
              ],
            ),
            CupertinoSlider(
              value: secs.toDouble().clamp(0, 12),
              min: 0,
              max: 12,
              divisions: 12,
              activeColor: PulsoBrand.fuchsia,
              onChanged: (v) => dj.setCrossfade(v.round()),
            ),
            Text(
              dj.preset?.description ?? 'Mezcla personalizada de $secs segundos',
              style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _UpNext extends StatelessWidget {
  const _UpNext();

  @override
  Widget build(BuildContext context) {
    final player = PulsoServices.I.player;
    final q = player.queue;
    final start = player.currentIndex + 1;
    if (start <= 0 || start >= q.length) return const SizedBox.shrink();
    final next = q.sublist(start, (start + 6).clamp(0, q.length));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PulsoSectionTitle('Lo que viene'),
        for (var i = 0; i < next.length; i++)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => player.playQueue(q, startIndex: start + i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Row(
                children: [
                  ArtworkImage(thumbs: next[i].thumbs, size: 44, borderRadius: 8, cdnPx: 226),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(next[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: CupertinoColors.white, fontSize: 15)),
                        Text(next[i].artistLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 13)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
