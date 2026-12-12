import '../../controller/discovery_controller.dart';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../app/pulso_brand.dart';
import '../../app/pulso_nav.dart';
import '../../app/pulso_services.dart';
import '../../controller/dj_controller.dart';
import '../../controller/download_controller.dart';
import '../../controller/player_controller.dart';
import '../../dao/home_blocks.dart';
import '../../dto/track_dto.dart';
import '../../dao/track_dedupe.dart';
import '../dj_pulso_view.dart';
import '../widgets/artwork_image.dart';
import 'dj_orb.dart';
import 'pulso_widgets.dart';
import '../widgets/track_context_menu.dart';

/// v1.0.2 · diseño #6 «YT Music + Vidrio adaptativo»: piezas nuevas de Inicio.
/// No reemplazan nada: se agregan encima de las secciones que ya existían.

class GlassChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  const GlassChip({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.active = false,
  });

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
          color: active
              ? PulsoBrand.accent.withValues(alpha: 0.28)
              : PulsoBrand.glassFill,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? PulsoBrand.accent.withValues(alpha: 0.6)
                : PulsoBrand.glassBorderSoft,
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: active ? PulsoBrand.accent : const Color(0xE6FFFFFF),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: active ? PulsoBrand.accent : const Color(0xF2FFFFFF),
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fila de chips filtrables de Inicio: Todo · Sin conexión · DJ Pulso ·
/// Energía · Mixes · Éxitos olvidados. Tocar un chip filtra Inicio en vivo;
/// tocar el chip activo (o «Todo») vuelve a la vista completa.
class GlassHomeChips extends StatelessWidget {
  final HomeFilter filter;
  final ValueChanged<HomeFilter> onFilter;
  const GlassHomeChips({
    super.key,
    required this.filter,
    required this.onFilter,
  });

  @override
  Widget build(BuildContext context) {
    Widget chip(HomeFilter f, String label, IconData icon) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GlassChip(
        label: label,
        icon: icon,
        active: filter == f,
        onTap: () => onFilter(filter == f ? HomeFilter.all : f),
      ),
    );
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          chip(HomeFilter.all, 'Todo', CupertinoIcons.square_grid_2x2_fill),
          chip(
            HomeFilter.offline,
            'Sin conexión',
            CupertinoIcons.arrow_down_circle,
          ),
          chip(HomeFilter.dj, 'DJ Pulso', CupertinoIcons.waveform),
          chip(HomeFilter.energy, 'Energía', CupertinoIcons.bolt_fill),
          chip(HomeFilter.mixes, 'Mixes', CupertinoIcons.sparkles),
          chip(
            HomeFilter.forgotten,
            'Éxitos olvidados',
            CupertinoIcons.clock_fill,
          ),
        ],
      ),
    );
  }
}

/// Tarjeta destacada translúcida «Empezar DJ» con botón play directo.
class GlassDjCard extends StatelessWidget {
  /// Si se indica, la tarjeta arranca esa vibra (p. ej. Energía).
  final DjVibe? vibe;
  const GlassDjCard({super.key, this.vibe});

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
                // v1.0.7: mini orbe vivo con la paleta de la vibra actual.
                SizedBox(
                  width: 50,
                  height: 50,
                  child: Center(
                    child: DjOrb(
                      colors: dj.palette.colors,
                      playing: PulsoServices.I.player.isPlaying && dj.active,
                      speaking: dj.speaking,
                      size: 54,
                      animate: dj.active || dj.building || dj.changing,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Empezar DJ',
                        style: TextStyle(
                          color: CupertinoColors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        vibe != null
                            ? 'Vibra: ${vibe!.label}'
                            : dj.vibe == null
                            ? 'Tu mezcla: favoritas, olvidadas y descubrimientos'
                            : 'Vibra: ${dj.vibe!.label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xB3FFFFFF),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    if (vibe != null) {
                      dj.startVibe(vibe!);
                    } else {
                      dj.start();
                    }
                    DjPulsoView.open(context);
                  },
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: CupertinoColors.white,
                    ),
                    child: dj.building
                        ? const CupertinoActivityIndicator()
                        : const Icon(
                            CupertinoIcons.play_fill,
                            color: Color(0xFF0B0B0E),
                            size: 24,
                          ),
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

  /// Para usarlo directamente dentro de una lista de slivers.
  Widget get asSliver => SliverToBoxAdapter(child: this);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: CupertinoColors.white,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
        ),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(
              action!,
              style: const TextStyle(
                color: PulsoBrand.accent,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    ),
  );
}

/// «Volver a escuchar»: grilla de portadas cuadradas redondeadas.
class ListenAgainGrid extends StatelessWidget {
  final List<TrackDto> tracks;
  final PlayerController player;
  const ListenAgainGrid({
    super.key,
    required this.tracks,
    required this.player,
  });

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
                    child: ArtworkImage(
                      thumbs: t.thumbs,
                      size: box.maxWidth,
                      borderRadius: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    t.artistLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0x99FFFFFF),
                      fontSize: 11.5,
                    ),
                  ),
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
  final int limit;
  const QuickPicksList({
    super.key,
    required this.tracks,
    required this.player,
    required this.downloads,
    this.limit = 5,
  });

  @override
  Widget build(BuildContext context) {
    final shown = TrackDedupe.unique(tracks).take(limit).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (final t in shown)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => player.playTrack(t, contextQueue: shown),
              onLongPress: () => showTrackContextMenu(
                context,
                track: t,
                playerController: player,
                downloadController: downloads,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ArtworkImage(
                        thumbs: t.thumbs,
                        size: 46,
                        borderRadius: 8,
                      ),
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
                              color: player.currentTrack?.id == t.id
                                  ? PulsoBrand.accent
                                  : CupertinoColors.white,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              if (downloads.isDownloaded(t.id)) ...[
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: PulsoBrand.downloaded,
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ],
                              Expanded(
                                child: Text(
                                  downloads.isDownloaded(t.id)
                                      ? 'Descargado · ${t.artistLine}'
                                      : t.artistLine,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0x99FFFFFF),
                                    fontSize: 12.5,
                                  ),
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
                      onPressed: () => showTrackContextMenu(
                        context,
                        track: t,
                        playerController: player,
                        downloadController: downloads,
                      ),
                      child: const Icon(
                        CupertinoIcons.ellipsis_vertical,
                        size: 18,
                        color: Color(0xB3FFFFFF),
                      ),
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
    child: const Icon(
      CupertinoIcons.search,
      color: CupertinoColors.white,
      size: 22,
    ),
  );
}

/// Inicio registra aquí cómo obtener los «Éxitos olvidados».
class ForgottenSource {
  ForgottenSource._();
  static List<TrackDto> Function()? hits;
}

/// Carrusel horizontal compacto de canciones («Éxitos olvidados»).
class GlassTrackCarousel extends StatelessWidget {
  final List<TrackDto> tracks;
  final PlayerController player;
  const GlassTrackCarousel({
    super.key,
    required this.tracks,
    required this.player,
  });

  @override
  Widget build(BuildContext context) {
    final shown = TrackDedupe.unique(tracks);
    const size = 112.0;
    return SizedBox(
      height: size + 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: shown.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final t = shown[i];
          return GestureDetector(
            onTap: () => player.playTrack(t, contextQueue: shown),
            child: SizedBox(
              width: size,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ArtworkImage(
                      thumbs: t.thumbs,
                      size: size,
                      borderRadius: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    t.artistLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0x99FFFFFF),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Mensaje cuando un filtro no tiene nada que mostrar.
class GlassEmptyNote extends StatelessWidget {
  final String text;
  const GlassEmptyNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: Color(0x99FFFFFF),
        fontSize: 14,
        height: 1.35,
      ),
    ),
  );
}

/// v1.0.6 «Por estilo y vibra»: tarjetas compactas con los estilos reales del
/// usuario + estados de ánimo. Tocar una inicia una estación coherente de ese
/// estilo (tus canciones + similares nuevas), sin mezclar otros géneros.
class GlassStyleRow extends StatelessWidget {
  final DiscoveryController discovery;
  const GlassStyleRow({super.key, required this.discovery});

  static IconData iconFor(String id) => switch (id) {
    'rap' => CupertinoIcons.mic_fill,
    'regional' => CupertinoIcons.music_house_fill,
    'urbano' => CupertinoIcons.flame_fill,
    'romantico' => CupertinoIcons.heart_fill,
    'rock' => CupertinoIcons.guitars,
    'electronica' => CupertinoIcons.bolt_fill,
    'chill' => CupertinoIcons.moon_stars_fill,
    'relax' => CupertinoIcons.moon_zzz_fill,
    'energy' => CupertinoIcons.bolt_horizontal_fill,
    _ => CupertinoIcons.music_note_2,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: discovery,
      builder: (context, _) {
        final clusters = discovery.styles.clusters.take(4).toList();
        final busy = discovery.buildingStation;
        Widget pill(String id, String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GlassChip(
            label: busy == id ? '$label…' : label,
            icon: busy == id ? CupertinoIcons.hourglass : iconFor(id),
            active: busy == id,
            onTap: () {
              if (busy != null) return;
              onTap();
            },
          ),
        );
        return SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final c in clusters)
                pill(c.style.id, c.style.short, () async {
                  await discovery.startStyle(c);
                  final m = discovery.message;
                  if (m != null && context.mounted) {
                    showPulsoToast(
                      context,
                      m,
                      icon: CupertinoIcons.info_circle_fill,
                    );
                    discovery.clearMessage();
                  }
                }),
              for (final m in Mood.values)
                pill(m.name, m.label, () async {
                  await discovery.startMood(m);
                  final msg = discovery.message;
                  if (msg != null && context.mounted) {
                    showPulsoToast(
                      context,
                      msg,
                      icon: CupertinoIcons.info_circle_fill,
                    );
                    discovery.clearMessage();
                  }
                }),
            ],
          ),
        );
      },
    );
  }
}
