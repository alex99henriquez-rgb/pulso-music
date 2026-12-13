import 'package:flutter/cupertino.dart';

import '../app/pulso_brand.dart';
import 'widgets/tu_pulso_card.dart';
import '../app/pulso_services.dart';
import '../dao/taste_signals_dao.dart';
import '../dto/track_dto.dart';
import 'artist_picker_view.dart';
import 'pulso/pulso_widgets.dart';
import 'widgets/artwork_image.dart';
import 'ytm_account_view.dart';

/// "Tu Pulso": minutos escuchados, racha, top canciones/artistas y el
/// resumen de señales de escucha (completas / parciales / saltadas) con la
/// gestión de Me gusta, No me gusta y artistas bloqueados.
class TuPulsoView extends StatelessWidget {
  const TuPulsoView({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context, rootNavigator: true).push(
        CupertinoPageRoute(builder: (_) => const TuPulsoView()),
      );

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    return CupertinoPageScaffold(
      backgroundColor: PulsoBrand.base,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Tu Pulso'),
        backgroundColor: const Color(0xD90E0E16),
        // v1.0.14: tarjeta mensual para compartir.
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => TuPulsoCardSheet.show(
            context,
            dataFor: PulsoServices.I.stats.cardFor,
            userName: PulsoServices.I.profiles.activeProfile.name,
          ),
          child: const Icon(CupertinoIcons.square_arrow_up, size: 22),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([s.stats, TasteSignals.I, s.account, s.spotify]),
          builder: (context, _) {
            final st = s.stats;
            final week = st.lastWeek();
            final maxDay = week.fold<int>(1, (m, d) => d.minutes > m ? d.minutes : m);
            final topTracks = st.topTracks(limit: 10);
            final topArtists = st.topArtists(limit: 8);
            final sig = TasteSignals.I;
            final totalSignals = sig.completes + sig.partials + sig.skips;
            return ListView(
              padding: const EdgeInsets.only(bottom: 140),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: PulsoGlassCard(
                    gradient: PulsoBrand.softGradient(),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Has escuchado',
                            style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 14)),
                        const SizedBox(height: 4),
                        PulsoGradientText(
                          pulsoMinutes(st.totalMinutes),
                          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: -1),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          st.since == null
                              ? 'Empieza a escuchar y aquí verás tu actividad.'
                              : 'desde ${_date(st.since!)} · ${st.daysWithMusic} días con música',
                          style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 13),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            _Stat('Últimos 7 días', pulsoMinutes(st.secondsInLast(7) ~/ 60)),
                            _Stat('Últimos 30 días', pulsoMinutes(st.secondsInLast(30) ~/ 60)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _Stat('Racha actual', '${st.currentStreak} ${st.currentStreak == 1 ? 'día' : 'días'} 🔥'),
                            _Stat('Mejor racha', '${st.bestStreak} ${st.bestStreak == 1 ? 'día' : 'días'}'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const PulsoSectionTitle('Esta semana'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: PulsoGlassCard(
                    child: SizedBox(
                      height: 130,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final d in week)
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text('${d.minutes}',
                                      style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 11)),
                                  const SizedBox(height: 4),
                                  Container(
                                    width: 18,
                                    height: 4 + 80 * d.minutes / maxDay,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        begin: Alignment.bottomCenter,
                                        end: Alignment.topCenter,
                                        colors: [PulsoBrand.violet, PulsoBrand.coral],
                                      ),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(d.label,
                                      style: const TextStyle(
                                          color: CupertinoColors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (topTracks.isNotEmpty) ...[
                  PulsoSectionTitle(
                    'Tus canciones top',
                    trailing: CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(30, 30),
                      onPressed: () => s.player.playQueue([for (final t in topTracks) t.track]),
                      child: const Icon(CupertinoIcons.play_circle_fill, color: PulsoBrand.coral, size: 30),
                    ),
                  ),
                  for (var i = 0; i < topTracks.length; i++)
                    _TrackRow(
                      rank: i + 1,
                      track: topTracks[i].track,
                      detail: '${topTracks[i].plays} reproducciones · ${pulsoMinutes(topTracks[i].seconds ~/ 60)}',
                      onTap: () => s.player.playQueue([for (final t in topTracks) t.track], startIndex: i),
                    ),
                ],
                if (topArtists.isNotEmpty) ...[
                  const PulsoSectionTitle('Tus artistas top'),
                  for (var i = 0; i < topArtists.length; i++)
                    _SimpleRow(
                      leading: '${i + 1}',
                      title: topArtists[i].name,
                      detail: '${pulsoMinutes(topArtists[i].seconds ~/ 60)} · ${topArtists[i].plays} canciones',
                    ),
                ],
                const PulsoSectionTitle('Cómo aprende Pulso',
                    subtitle: 'Completa ≥75% suma; 25–74% es neutral; saltar antes del 25% o de 30 s resta'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: PulsoGlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _Stat('Completas', '${sig.completes}', color: const Color(0xFF34D399)),
                            _Stat('Parciales', '${sig.partials}', color: const Color(0xFFFBBF24)),
                            _Stat('Saltadas', '${sig.skips}', color: PulsoBrand.coral),
                          ],
                        ),
                        if (totalSignals > 0) ...[
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              height: 10,
                              child: Row(
                                children: [
                                  if (sig.completes > 0)
                                    Expanded(flex: sig.completes, child: Container(color: const Color(0xFF34D399))),
                                  if (sig.partials > 0)
                                    Expanded(flex: sig.partials, child: Container(color: const Color(0xFFFBBF24))),
                                  if (sig.skips > 0)
                                    Expanded(flex: sig.skips, child: Container(color: PulsoBrand.coral)),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        _chips('Más afinidad', sig.topArtistAffinity(limit: 6), const Color(0xFF34D399)),
                        const SizedBox(height: 10),
                        _chips('Menos afinidad', sig.topArtistAffinity(limit: 6, negative: true), PulsoBrand.coral),
                      ],
                    ),
                  ),
                ),
                const PulsoSectionTitle('Ajusta tus gustos'),
                _ActionRow(
                  icon: CupertinoIcons.person_2_fill,
                  title: 'Tus artistas',
                  detail: 'Elige o cambia los artistas que te gustan',
                  onTap: () => ArtistPickerView.open(context, ytmDao: s.ytm, profiles: s.profiles),
                ),
                _ActionRow(
                  icon: CupertinoIcons.hand_thumbsup_fill,
                  title: 'Me gusta',
                  detail: '${sig.likedTracks.length} canciones',
                  onTap: () => _openList(context, liked: true),
                ),
                _ActionRow(
                  icon: CupertinoIcons.hand_thumbsdown_fill,
                  title: 'No me gusta',
                  detail: '${sig.dislikedTracks.length} canciones que no te recomendaremos',
                  onTap: () => _openList(context, liked: false),
                ),
                _ActionRow(
                  icon: CupertinoIcons.nosign,
                  title: 'Artistas bloqueados',
                  detail: sig.blockedArtists.isEmpty ? 'Ninguno' : sig.blockedArtists.join(', '),
                  onTap: () => _openBlocked(context),
                ),
                _ActionRow(
                  icon: CupertinoIcons.music_note_2,
                  title: s.account.connected ? 'YouTube Music conectado' : 'Conectar YouTube Music',
                  detail: s.account.connected
                      ? '${s.account.historyAnalyzed} canciones del historial analizadas'
                      : 'Usa tu historial y tus Me gusta para recomendarte mejor',
                  onTap: () => YtmAccountView.open(context),
                ),
                _ActionRow(
                  icon: CupertinoIcons.music_albums_fill,
                  title: s.spotify.connected ? 'Spotify conectado' : 'Conectar Spotify',
                  detail: s.spotify.connected
                      ? '${s.spotify.analyzed} canciones y ${s.spotify.topArtists.length} artistas analizados'
                      : 'Suma tus recientes, Me gusta y artistas top de Spotify',
                  onTap: () => YtmAccountView.open(context, tab: 1),
                ),
                const SizedBox(height: 20),
                Center(
                  child: CupertinoButton(
                    onPressed: () => _confirmReset(context),
                    child: const Text('Reiniciar estadísticas',
                        style: TextStyle(color: Color(0x99FFFFFF), fontSize: 14)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static String _date(DateTime d) {
    const m = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  Widget _chips(String title, List<(String, double)> items, Color color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5)),
          const SizedBox(height: 6),
          items.isEmpty
              ? const Text('Aún aprendiendo…', style: TextStyle(color: Color(0x66FFFFFF), fontSize: 13))
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final a in items)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: color.withValues(alpha: 0.4)),
                        ),
                        child: Text(a.$1, style: const TextStyle(color: CupertinoColors.white, fontSize: 13)),
                      ),
                  ],
                ),
        ],
      );

  void _openList(BuildContext context, {required bool liked}) {
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => _SignalListView(liked: liked)));
  }

  void _openBlocked(BuildContext context) {
    final blocked = TasteSignals.I.blockedArtists;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Artistas bloqueados'),
        message: Text(blocked.isEmpty
            ? 'Puedes bloquear un artista desde el menú de cualquier canción (No recomendar artista).'
            : 'Toca un artista para volver a recomendarlo.'),
        actions: [
          for (final a in blocked)
            CupertinoActionSheetAction(
              onPressed: () {
                PulsoServices.I.taste.blockArtist(a, false);
                Navigator.pop(ctx);
              },
              child: Text('Desbloquear $a'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cerrar'),
        ),
      ),
    );
  }

  void _confirmReset(BuildContext context) {
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('¿Reiniciar Tu Pulso?'),
        content: const Text('Se borran los minutos, rachas y tops de este perfil. Tus gustos y playlists no cambian.'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              PulsoServices.I.stats.reset();
              Navigator.pop(ctx);
            },
            child: const Text('Reiniciar'),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _Stat(this.label, this.value, {this.color = CupertinoColors.white});

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: TextStyle(color: color, fontSize: 19, fontWeight: FontWeight.w800)),
            Text(label, style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12)),
          ],
        ),
      );
}

class _TrackRow extends StatelessWidget {
  final int? rank;
  final TrackDto track;
  final String? detail;
  final VoidCallback onTap;
  final Widget? trailing;
  const _TrackRow({this.rank, required this.track, this.detail, required this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              if (rank != null)
                SizedBox(
                  width: 28,
                  child: Text('$rank',
                      style: const TextStyle(color: PulsoBrand.coral, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ArtworkImage(thumbs: track.thumbs, size: 46, borderRadius: 8, cdnPx: 226),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: CupertinoColors.white, fontSize: 15, fontWeight: FontWeight.w500)),
                    Text(detail ?? track.artistLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5)),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      );
}

class _SimpleRow extends StatelessWidget {
  final String leading;
  final String title;
  final String detail;
  const _SimpleRow({required this.leading, required this.title, required this.detail});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(leading,
                  style: const TextStyle(color: PulsoBrand.coral, fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: PulsoBrand.gradient),
              alignment: Alignment.center,
              child: Text(title.isEmpty ? '?' : title.characters.first.toUpperCase(),
                  style: const TextStyle(color: CupertinoColors.white, fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: CupertinoColors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(detail, style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5)),
                ],
              ),
            ),
          ],
        ),
      );
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;
  const _ActionRow({required this.icon, required this.title, required this.detail, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: PulsoGlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            radius: 16,
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(gradient: PulsoBrand.gradient, borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, color: CupertinoColors.white, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(color: CupertinoColors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                      Text(detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12.5)),
                    ],
                  ),
                ),
                const Icon(CupertinoIcons.chevron_right, color: Color(0x66FFFFFF), size: 16),
              ],
            ),
          ),
        ),
      );
}

class _SignalListView extends StatelessWidget {
  final bool liked;
  const _SignalListView({required this.liked});

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    return CupertinoPageScaffold(
      backgroundColor: PulsoBrand.base,
      navigationBar: CupertinoNavigationBar(
        middle: Text(liked ? 'Me gusta' : 'No me gusta'),
        backgroundColor: const Color(0xD90E0E16),
      ),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: TasteSignals.I,
          builder: (context, _) {
            final list = liked ? TasteSignals.I.likedTracks : TasteSignals.I.dislikedTracks;
            if (list.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    liked
                        ? 'Toca el pulgar arriba en el reproductor para guardar canciones aquí.'
                        : 'Las canciones que marques con pulgar abajo no volverán a aparecer en Inicio, Mixes, Radio ni DJ Pulso.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 15),
                  ),
                ),
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.only(top: 8, bottom: 140),
              itemCount: list.length,
              itemBuilder: (context, i) => _TrackRow(
                track: list[i],
                onTap: liked ? () => s.player.playQueue(list, startIndex: i) : () {},
                trailing: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(36, 36),
                  onPressed: () => liked
                      ? TasteSignals.I.setLiked(list[i], false)
                      : TasteSignals.I.setDisliked(list[i], false),
                  child: const Icon(CupertinoIcons.xmark_circle_fill, color: Color(0x66FFFFFF), size: 22),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
