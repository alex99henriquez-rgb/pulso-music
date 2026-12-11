import 'package:flutter/cupertino.dart';

import '../../app/pulso_brand.dart';
import '../../app/pulso_services.dart';
import '../../controller/cloud_sync_controller.dart';
import '../cloud_account_view.dart';
import '../offline_view.dart';
import '../../dto/spotify_import_dto.dart';
import '../artist_picker_view.dart';
import '../dj_pulso_view.dart';
import '../spotify_import_view.dart';
import '../tu_pulso_view.dart';
import '../youtube_import_view.dart';
import '../ytm_account_view.dart';

/// Accesos rápidos de Pulso en Inicio: DJ Pulso, Importar playlist,
/// Tu Pulso, YouTube Music y Tus artistas.
class PulsoQuickActions extends StatelessWidget {
  const PulsoQuickActions({super.key});

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    return ListenableBuilder(
      listenable: Listenable.merge([s.dj, s.account, s.spotify, s.downloads, CloudSyncController.I]),
      builder: (context, _) {
        final items = <_QuickItem>[
          _QuickItem(
            'DJ Pulso',
            s.dj.vibe == null ? 'Mezcla infinita' : 'Vibra: ${s.dj.vibe!.label}',
            CupertinoIcons.waveform_circle_fill,
            const [PulsoBrand.coral, PulsoBrand.fuchsia],
            () => DjPulsoView.open(context),
          ),
          _QuickItem(
            'Sin conexión',
            '${s.downloads.downloads.length} listas · Descarga inteligente',
            CupertinoIcons.arrow_down_circle_fill,
            const [Color(0xFF34D399), Color(0xFF0EA5E9)],
            () => OfflineView.open(context),
          ),
          _QuickItem(
            'Importar playlist',
            'Spotify, YouTube o texto',
            CupertinoIcons.tray_arrow_down_fill,
            const [PulsoBrand.fuchsia, PulsoBrand.violet],
            () => showPulsoImportSheet(context),
          ),
          _QuickItem(
            'Tu Pulso',
            'Minutos, tops y racha',
            CupertinoIcons.chart_bar_alt_fill,
            const [PulsoBrand.violet, Color(0xFF4F46E5)],
            () => TuPulsoView.open(context),
          ),
          _QuickItem(
            'YouTube Music',
            s.account.connected ? 'Conectado' : 'Conecta tu cuenta',
            CupertinoIcons.music_note_2,
            const [Color(0xFFFF4D4D), PulsoBrand.coral],
            () => YtmAccountView.open(context),
          ),
          _QuickItem(
            'Spotify',
            s.spotify.connected ? 'Conectado' : 'Conecta tu cuenta',
            CupertinoIcons.music_albums_fill,
            const [Color(0xFF1DB954), Color(0xFF0F766E)],
            () => YtmAccountView.open(context, tab: 1),
          ),
          _QuickItem(
            'Nube',
            CloudSyncController.I.signedIn ? 'Respaldo activo' : 'Opcional',
            CupertinoIcons.cloud_fill,
            const [Color(0xFF60A5FA), PulsoBrand.violet],
            () => CloudAccountView.open(context),
          ),
          _QuickItem(
            'Tus artistas',
            'Afina tus recomendaciones',
            CupertinoIcons.person_2_fill,
            const [Color(0xFF0EA5E9), PulsoBrand.violet],
            () => ArtistPickerView.open(context, ytmDao: s.ytm, profiles: s.profiles),
          ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Botón grande y visible «Empezar DJ».
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: GestureDetector(
                onTap: () {
                  s.dj.start();
                  DjPulsoView.open(context);
                },
                child: Container(
                  height: 64,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [PulsoBrand.coral, PulsoBrand.fuchsia, PulsoBrand.violet]),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      s.dj.building
                          ? const CupertinoActivityIndicator(color: CupertinoColors.white)
                          : const Icon(CupertinoIcons.play_circle_fill, color: CupertinoColors.white, size: 30),
                      const SizedBox(width: 10),
                      const Text('Empezar DJ',
                          style: TextStyle(color: CupertinoColors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => _QuickTile(item: items[i]),
          ),
        ),
          ],
        );
      },
    );
  }
}

class _QuickItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;
  const _QuickItem(this.title, this.subtitle, this.icon, this.colors, this.onTap);
}

class _QuickTile extends StatelessWidget {
  final _QuickItem item;
  const _QuickTile({required this.item});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: item.onTap,
        child: Container(
          width: 156,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: item.colors,
            ),
            boxShadow: [
              BoxShadow(
                color: item.colors.first.withValues(alpha: 0.25),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(item.icon, color: CupertinoColors.white, size: 24),
              const Spacer(),
              Text(item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: CupertinoColors.white, fontSize: 15, fontWeight: FontWeight.w800)),
              Text(item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 11.5)),
            ],
          ),
        ),
      );
}

/// Hoja "Importar playlist": Spotify (playlist o álbum), Apple Music,
/// YouTube / YouTube Music y lista de texto.
Future<void> showPulsoImportSheet(BuildContext context) {
  final s = PulsoServices.I;
  void push(Widget page) =>
      Navigator.of(context, rootNavigator: true).push(CupertinoPageRoute<void>(builder: (_) => page));
  Widget spotify(ImportSource src) => SpotifyImportView(
        ytmDao: s.ytm,
        playlists: s.playlists,
        player: s.player,
        downloads: s.downloads,
        source: src,
      );
  return showCupertinoModalPopup<void>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: const Text('Importar playlist'),
      message: const Text('Activa «Descargar automáticamente» para tenerla sin conexión.'),
      actions: [
        CupertinoActionSheetAction(
          onPressed: () {
            Navigator.pop(ctx);
            push(spotify(ImportSource.spotify));
          },
          child: const Text('Spotify (playlist o álbum)'),
        ),
        CupertinoActionSheetAction(
          onPressed: () {
            Navigator.pop(ctx);
            push(YoutubeImportView(
              ytmDao: s.ytm,
              playlists: s.playlists,
              player: s.player,
              downloads: s.downloads,
            ));
          },
          child: const Text('YouTube / YouTube Music'),
        ),
        CupertinoActionSheetAction(
          onPressed: () {
            Navigator.pop(ctx);
            push(spotify(ImportSource.appleMusic));
          },
          child: const Text('Apple Music'),
        ),
        CupertinoActionSheetAction(
          onPressed: () {
            Navigator.pop(ctx);
            push(spotify(ImportSource.text));
          },
          child: const Text('Lista de texto (Artista - Canción)'),
        ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Cancelar'),
      ),
    ),
  );
}
