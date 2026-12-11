import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../app/pulso_brand.dart';
import '../../app/pulso_nav.dart';
import '../../app/pulso_services.dart';
import '../../controller/daily_mix_controller.dart';
import '../../controller/dj_controller.dart';
import '../../controller/download_controller.dart';
import '../../controller/player_controller.dart';
import '../../dto/track_dto.dart';
import '../../dao/track_dedupe.dart';
import '../daily_mix_view.dart';
import '../dj_pulso_view.dart';
import '../offline_view.dart';
import '../widgets/artwork_image.dart';
import '../widgets/track_context_menu.dart';

/// v1.0.2 · diseño #6 «YT Music + Vidrio adaptativo»: piezas nuevas de Inicio.
/// No reemplazan nada: se agregan encima de las secciones que ya existían.

class GlassChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  const GlassChip({super.key, required this.label, required this.icon, required this.onTap, this.active = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? PulsoBrand.accent.withValues(alpha: 0.28) : PulsoBrand.glassFill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: active ? PulsoBrand.accent.withValues(alpha: 0.6) : PulsoBrand.glassBorderSoft, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? PulsoBrand.accent : const Color(0xE6FFFFFF)),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    color: active ? PulsoBrand.accent : const Color(0xF2FFFFFF),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// Fila de chips: Sin conexión · DJ Pulso · Energía · Mixes (+ los chips que
/// ya traía Inicio, si se pasan).
class GlassHomeChips extends StatelessWidget {
  final DailyMixController mixes;
  final PlayerController player;
  final DownloadController downloads;

  /// Chips de ambiente de YouTube Music que ya existían (se conservan).
  final List<Widget> extra;
  const GlassHomeChips({
    super.key,
    required this.mixes,
    required this.player,
    required this.downloads,
    this.extra = const [],
  });

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          GlassChip(label: 'Sin conexión', icon: CupertinoIcons.arrow_down_circle, onTap: () => OfflineView.open(context)),
          const SizedBox(width: 8),
          GlassChip(
            label: 'DJ Pulso',
            icon: CupertinoIcons.waveform,
            onTap: () {
              s.dj.start();
              DjPulsoView.open(context);
            },
          ),
          const SizedBox(width: 8),
          GlassChip(
            label: 'Energía',
            icon: CupertinoIcons.bolt_fill,
            onTap: () {
              s.dj.startVibe(DjVibe.energia);
              DjPulsoView.open(context);
            },
          ),
          const SizedBox(width: 8),
          GlassChip(
            label: 'Mixes',
            icon: CupertinoIcons.sparkles,
            onTap: () {
              final list = mixes.mixes;
              if (list.isEmpty) {
                s.dj.start();
                DjPulsoView.open(context);
                return;
              }
              DailyMixView.open(context, mixId: list.first.id, mixes: mixes, player: player, downloads: downloads);
            },
          ),
          GlassChip(
            label: 'Éxitos olvidados',
            icon: CupertinoIcons.clock_fill,
            onTap: () {
              final hits = TrackDedupe.unique(ForgottenSource.hits?.call() ?? const <TrackDto>[]);
              player.playQueue(hits);
            },
          ),
          const SizedBox(width: 8),
          for (final w in extra) ...[const SizedBox(width: 8), w],
        ],
      ),
    );
  }
}

/// Tarjeta destacada translúcida «Empezar DJ» con botón play directo.
class GlassDjCard extends StatelessWidget {
  const GlassDjCard({super.key});

  @override
  Widget build(BuildContext context) {
    final dj = PulsoServices.I.dj;
    return ListenableBuilder(
      listenable: dj,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: GestureDetector(
          onTap: () => DjPulsoView.open(context),
          child: PulsoGlass(
            radius: 20,
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            tint: const Color(0x1FA78BFA),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: const LinearGradient(colors: [PulsoBrand.accent, PulsoBrand.softFuchsia]),
                  ),
                  child: const Icon(CupertinoIcons.waveform, color: CupertinoColors.white, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Empezar DJ',
                          style: TextStyle(color: CupertinoColors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        dj.vibe == null ? 'Tu mezcla: favoritas, olvidadas y descubrimientos' : 'Vibra: ${dj.vibe!.label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    dj.start();
                    DjPulsoView.open(context);
                  },
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: CupertinoColors.white),
                    child: dj.building
                        ? const CupertinoActivityIndicator()
                        : const Icon(CupertinoIcons.play_fill, color: Color(0xFF0B0B0E), size: 24),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class GlassSectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const GlassSectionTitle(this.title, {super.key, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      color: CupertinoColors.white, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
            ),
            if (action != null)
              GestureDetector(
                onTap: onAction,
                child: Text(action!, style: const TextStyle(color: PulsoBrand.accent, fontSize: 13.5, fontWeight: FontWeight.w600)),
              ),
          ],
        ),
      );
}

/// «Volver a escuchar»: grilla de portadas cuadradas redondeadas.
class ListenAgainGrid extends StatelessWidget {
  final List<TrackDto> tracks;
  final PlayerController player;
  const ListenAgainGrid({super.key, required this.tracks, required this.player});

  @override
  Widget build(BuildContext context) {
    final shown = TrackDedupe.unique(tracks).take(6).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: shown.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 12,
          crossAxisSpacing: 10,
          childAspectRatio: 0.74,
        ),
        itemBuilder: (context, i) {
          final t = shown[i];
          return GestureDetector(
            onTap: () => player.playTrack(t, contextQueue: shown),
            child: LayoutBuilder(
              builder: (context, box) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ArtworkImage(thumbs: t.thumbs, size: box.maxWidth, borderRadius: 12),
                  ),
                  const SizedBox(height: 6),
                  Text(t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: CupertinoColors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  Text(t.artistLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 11.5)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// «Selecciones rápidas»: filas compactas con miniatura, título, artista,
/// punto verde «Descargado» y menú rápido.
class QuickPicksList extends StatelessWidget {
  final List<TrackDto> tracks;
  final PlayerController player;
  final DownloadController downloads;
  const QuickPicksList({super.key, required this.tracks, required this.player, required this.downloads});

  @override
  Widget build(BuildContext context) {
    final shown = TrackDedupe.unique(tracks).take(8).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (final t in shown)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => player.playTrack(t, contextQueue: shown),
              onLongPress: () => showTrackContextMenu(context,
                  track: t, playerController: player, downloadController: downloads),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ArtworkImage(thumbs: t.thumbs, size: 46, borderRadius: 8),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: player.currentTrack?.id == t.id ? PulsoBrand.accent : CupertinoColors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              if (downloads.isDownloaded(t.id)) ...[
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(shape: BoxShape.circle, color: PulsoBrand.downloaded),
                                ),
                                const SizedBox(width: 5),
                              ],
                              Expanded(
                                child: Text(
                                  downloads.isDownloaded(t.id) ? 'Descargado · ${t.artistLine}' : t.artistLine,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.all(6),
                      minimumSize: const Size(32, 32),
                      onPressed: () => showTrackContextMenu(context,
                          track: t, playerController: player, downloadController: downloads),
                      child: const Icon(CupertinoIcons.ellipsis_vertical, size: 18, color: Color(0xB3FFFFFF)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Botón de búsqueda rápida del encabezado.
class HeaderSearchButton extends StatelessWidget {
  const HeaderSearchButton({super.key});

  @override
  Widget build(BuildContext context) => CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(34, 34),
        onPressed: PulsoNav.openSearch,
        child: const Icon(CupertinoIcons.search, color: CupertinoColors.white, size: 22),
      );
}


/// Inicio registra aquí cómo obtener los «Éxitos olvidados».
class ForgottenSource {
  ForgottenSource._();
  static List<TrackDto> Function()? hits;
}
