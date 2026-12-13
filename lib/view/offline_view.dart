import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../controller/car_daily_mix.dart';
import '../controller/smart_download_controller.dart';
import '../dao/storage_usage.dart';
import '../dto/download_dto.dart';
import 'pulso/pulso_widgets.dart';
import 'widgets/artwork_image.dart';

/// «Sin conexión»: estado de las descargas, Descarga inteligente y lo que
/// se puede escuchar sin internet (portadas grandes).
class OfflineView extends StatefulWidget {
  const OfflineView({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(CupertinoPageRoute(builder: (_) => const OfflineView()));

  @override
  State<OfflineView> createState() => _OfflineViewState();
}

class _OfflineViewState extends State<OfflineView> {
  int _lastCount = -1;

  @override
  void initState() {
    super.initState();
    // v1.0.6: espacio real en disco al entrar y cada vez que cambian las
    // descargas (terminó una, se borró una).
    PulsoServices.I.downloads.addListener(_onDownloads);
    unawaited(SmartDownloadController.I.refreshUsed());
  }

  void _onDownloads() {
    final n = PulsoServices.I.downloads.downloads.length;
    if (n != _lastCount) {
      _lastCount = n;
      unawaited(SmartDownloadController.I.refreshUsed());
    }
  }

  @override
  void dispose() {
    PulsoServices.I.downloads.removeListener(_onDownloads);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    final smart = SmartDownloadController.I;
    return CupertinoPageScaffold(
      backgroundColor: PulsoBrand.base,
      navigationBar: const CupertinoNavigationBar(
        middle: Text('Sin conexión'),
        backgroundColor: Color(0xD90E0E16),
      ),
      child: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([s.downloads, smart, CarDailyMixService.I]),
          builder: (context, _) {
            final downloads = [...s.downloads.downloads]
              ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
            final active = s.downloads.activeTasks.values
                .where((t) => t.status == DownloadStatus.downloading)
                .length;
            final queued = s.downloads.activeTasks.values
                .where((t) => t.status == DownloadStatus.queued)
                .length;
            final failed = s.downloads.failedTasks.length;
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                    child: PulsoGlassCard(
                      gradient: PulsoBrand.softGradient(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${downloads.length} canciones listas sin internet',
                            style: const TextStyle(
                              color: CupertinoColors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Descargando: $active · En cola: $queued · Con error: $failed',
                            style: const TextStyle(
                              color: Color(0xCCFFFFFF),
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: PulsoGradientButton(
                                  label: 'Reproducir sin conexión',
                                  icon: CupertinoIcons.play_fill,
                                  onPressed: downloads.isEmpty
                                      ? null
                                      : () => s.player.playQueue(
                                          [for (final d in downloads) d.track]
                                            ..shuffle(),
                                        ),
                                ),
                              ),
                              if (failed > 0) ...[
                                const SizedBox(width: 10),
                                PulsoGhostButton(
                                  label: 'Reintentar fallidas',
                                  icon: CupertinoIcons.arrow_clockwise,
                                  color: PulsoBrand.coral,
                                  onPressed: s.downloads.retryFailed,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // v1.0.13 · Mezcla diaria del carro en Wi-Fi.
                const SliverToBoxAdapter(child: _CarMixPanel()),
                SliverToBoxAdapter(child: _SmartPanel(smart: smart)),
                if (smart.items.isNotEmpty) ...[
                  const SliverToBoxAdapter(
                    child: PulsoSectionTitle('Cola de Descarga inteligente'),
                  ),
                  SliverList.builder(
                    itemCount: smart.items.length,
                    itemBuilder: (context, i) {
                      final it = smart.items[smart.items.length - 1 - i];
                      final (label, color) = switch (it.state) {
                        SmartItemState.pending => (
                          'En cola',
                          const Color(0x99FFFFFF),
                        ),
                        SmartItemState.downloading => (
                          'Descargando…',
                          PulsoBrand.violet,
                        ),
                        SmartItemState.done => (
                          'Lista sin conexión',
                          const Color(0xFF34D399),
                        ),
                        SmartItemState.failed => (
                          'Error · toca para reintentar',
                          PulsoBrand.coral,
                        ),
                        SmartItemState.unavailable => (
                          'No disponible sin conexión',
                          const Color(0xFFFFB020),
                        ),
                      };
                      return GestureDetector(
                        onTap: it.state == SmartItemState.failed
                            ? smart.retry
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      it.track.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: CupertinoColors.white,
                                        fontSize: 15,
                                      ),
                                    ),
                                    Text(
                                      it.track.artists
                                          .map((a) => a.name)
                                          .join(', '),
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
                              const SizedBox(width: 8),
                              Text(
                                label,
                                style: TextStyle(color: color, fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
                const SliverToBoxAdapter(
                  child: PulsoSectionTitle('Descargadas'),
                ),
                if (downloads.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'Aún no hay descargas. Toca la flecha de cualquier canción o activa la Descarga inteligente.',
                        style: TextStyle(color: Color(0x99FFFFFF)),
                      ),
                    ),
                  )
                else
                  // Portadas grandes, en cuadrícula.
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 140),
                    sliver: SliverGrid.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 200,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 14,
                            childAspectRatio: 0.78,
                          ),
                      itemCount: downloads.length,
                      itemBuilder: (context, i) {
                        final d = downloads[i];
                        return GestureDetector(
                          onTap: () => s.player.playQueue([
                            for (final x in downloads) x.track,
                          ], startIndex: i),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AspectRatio(
                                aspectRatio: 1,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child:
                                      d.coverPath != null &&
                                          File(d.coverPath!).existsSync()
                                      ? Image.file(
                                          File(d.coverPath!),
                                          fit: BoxFit.cover,
                                        )
                                      : ArtworkImage(
                                          thumbs: d.track.thumbs,
                                          size: 400,
                                        ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                d.track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: CupertinoColors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                d.track.artists.map((a) => a.name).join(', '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0x99FFFFFF),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// v1.0.13 · «Mezcla diaria del carro en Wi-Fi»: interruptor, estado y
/// reproducir la mezcla de hoy (también aparece en Android Auto).
class _CarMixPanel extends StatelessWidget {
  const _CarMixPanel();

  @override
  Widget build(BuildContext context) {
    final mix = CarDailyMixService.I;
    final ready = mix.readyTracks;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: PulsoGlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mezcla diaria del carro en Wi-Fi',
                        style: TextStyle(
                          color: CupertinoColors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Hasta 20 canciones de tu perfil, 1 vez al día, solo con Wi-Fi y si hay espacio. Rota lo viejo que no guardaste.',
                        style: TextStyle(
                          color: Color(0x99FFFFFF),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                CupertinoSwitch(value: mix.enabled, onChanged: mix.setEnabled),
              ],
            ),
            if (mix.status != null) ...[
              const SizedBox(height: 6),
              Text(
                mix.status!,
                style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 13),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: PulsoGradientButton(
                    label: ready.isEmpty
                        ? 'Mezcla del carro: aún vacía'
                        : 'Reproducir mezcla (${ready.length})',
                    icon: CupertinoIcons.car_detailed,
                    onPressed: ready.isEmpty
                        ? null
                        : () => PulsoServices.I.player.playQueue(ready),
                  ),
                ),
                const SizedBox(width: 8),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  onPressed: !mix.enabled || mix.working
                      ? null
                      : () => mix.maybeRun(force: true),
                  child: const Icon(CupertinoIcons.refresh),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SmartPanel extends StatelessWidget {
  final SmartDownloadController smart;
  const _SmartPanel({required this.smart});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
    child: PulsoGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _switch(
            'Descarga inteligente',
            'Baja sola lo que escuchas completo (≥ 75 %) en 2 días distintos',
            smart.enabled,
            smart.setEnabled,
          ),
          _switch(
            'Solo por Wi-Fi',
            'No usa datos móviles',
            smart.wifiOnly,
            smart.setWifiOnly,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Límite de espacio',
                    style: TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 15.5,
                    ),
                  ),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  onPressed: () => _pickLimit(context),
                  child: Text(
                    StorageUsage.label(smart.usedBytes, smart.maxMb),
                    style: const TextStyle(color: PulsoBrand.coral),
                  ),
                ),
              ],
            ),
          ),
          if (smart.status != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                smart.status!,
                style: const TextStyle(
                  color: Color(0xCCFFFFFF),
                  fontSize: 13.5,
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: PulsoGhostButton(
                  label: smart.paused ? 'Reanudar' : 'Pausar',
                  icon: smart.paused
                      ? CupertinoIcons.play_fill
                      : CupertinoIcons.pause_fill,
                  onPressed: smart.paused ? smart.resume : smart.pause,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PulsoGhostButton(
                  label: 'Reintentar',
                  icon: CupertinoIcons.arrow_clockwise,
                  onPressed: () => smart.retry(includeUnavailable: true),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _switch(String title, String sub, bool v, ValueChanged<bool> f) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    sub,
                    style: const TextStyle(
                      color: Color(0x99FFFFFF),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            CupertinoSwitch(value: v, onChanged: f),
          ],
        ),
      );

  void _pickLimit(BuildContext context) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Límite de espacio para descargas'),
        message: const Text(
          'Al llegar al límite la cola se pausa. Nunca se borran archivos.',
        ),
        actions: [
          for (final mb in SmartDownloadController.limitOptionsMb)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                smart.setMaxMb(mb);
              },
              child: Text('${mb ~/ 1024} GB'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar'),
        ),
      ),
    );
  }
}
