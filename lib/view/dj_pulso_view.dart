import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../controller/dj_controller.dart';
import '../dao/dj_modes.dart';
import '../dao/dj_sets.dart';
import '../dao/dj_voice.dart';
import 'pulso/dj_orb.dart';
import 'pulso/pulso_widgets.dart';
import 'widgets/artwork_image.dart';

/// DJ Pulso (v1.0.7): orbe vivo con ambiente, sets temáticos de 4–5
/// canciones con su motivo, botón «Cambiar vibra», 3 modos de voz, chips de
/// ánimo y vista previa del set. Mantiene el mezclador (crossfade 0–12 s).
class DjPulsoView extends StatelessWidget {
  const DjPulsoView({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
    rootNavigator: true,
  ).push(CupertinoPageRoute(builder: (_) => const DjPulsoView()));

  @override
  Widget build(BuildContext context) {
    final s = PulsoServices.I;
    return CupertinoPageScaffold(
      backgroundColor: PulsoBrand.base,
      navigationBar: const CupertinoNavigationBar(
        middle: Text('DJ Pulso'),
        backgroundColor: Color(0x990E0E16),
        border: null,
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([s.dj, s.player]),
        builder: (context, _) {
          final dj = s.dj;
          final colors = dj.palette.colors;
          return Stack(
            children: [
              // Ambiente: el fondo se tiñe con la paleta de la vibra.
              Positioned.fill(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 900),
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.55),
                      radius: 1.15,
                      colors: [
                        colors[1].withValues(alpha: 0.34),
                        colors[0].withValues(alpha: 0.10),
                        PulsoBrand.base,
                      ],
                      stops: const [0, 0.5, 1],
                    ),
                  ),
                ),
              ),
              SafeArea(
                bottom: false,
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 170),
                  children: [
                    _OrbHero(dj: dj),
                    // v1.0.13 · «No encaja aquí» (no es «No me gusta»).
                    if (dj.active && s.player.currentTrack != null)
                      _NoFitButton(dj: dj),
                    // v1.0.13 · Modos de actividad y momento del día.
                    const PulsoSectionTitle(
                      'Modo del DJ',
                      subtitle: 'Automático según la hora, o elige una actividad',
                    ),
                    _ActivityModes(dj: dj),
                    // v1.0.13 · Variedad del DJ.
                    _VarietyControl(dj: dj),
                    _VoiceModes(dj: dj),
                    const PulsoSectionTitle(
                      'Pídele algo al DJ',
                      subtitle: 'Cambia al instante a un set de esa petición',
                    ),
                    _MoodChips(dj: dj),
                    if (dj.active) ...[
                      PulsoSectionTitle(
                        'Este set',
                        subtitle: 'Toca una canción para saltar a ella',
                        trailing: CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(32, 32),
                          onPressed: () async {
                            await PulsoServices.I.player.appendSimilar();
                            if (context.mounted) {
                              showPulsoToast(context, 'Agregamos canciones similares a la cola');
                            }
                          },
                          child: const Text('Más similares', style: TextStyle(fontSize: 13)),
                        ),
                      ),
                      _SetPreview(dj: dj),
                      const _UpNext(title: 'Cola viva'),
                    ] else
                      const _UpNext(),
                    const PulsoSectionTitle(
                      'Elige tu vibra',
                      subtitle: 'Arranca un set con ese ambiente',
                    ),
                    _VibeGrid(dj: dj),
                    const PulsoSectionTitle(
                      'Mezclador',
                      subtitle: 'Cómo pasa de una canción a otra',
                    ),
                    _Mixer(dj: dj),
                  ],
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 26 + MediaQuery.of(context).padding.bottom,
                child: _ChangeVibeButton(dj: dj),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _OrbHero extends StatelessWidget {
  final DjController dj;
  const _OrbHero({required this.dj});

  @override
  Widget build(BuildContext context) {
    final player = PulsoServices.I.player;
    final set = dj.currentSet;
    final current = player.currentTrack;
    final width = MediaQuery.of(context).size.width;
    final orb = (width * 0.72).clamp(200.0, 320.0);
    final phrase = dj.building
        ? 'Preparando tu primer set…'
        : dj.error ??
              dj.announcement ??
              (set == null
                  ? 'Tu DJ personal arma sets de 4 a 5 canciones con lo que de verdad escuchas: tus más repetidas, joyas nuevas y éxitos olvidados.'
                  : null);
    return Column(
      children: [
        const SizedBox(height: 4),
        Stack(
          alignment: Alignment.center,
          children: [
            DjOrb(
              colors: dj.palette.colors,
              playing: player.isPlaying && (set != null || dj.changing),
              speaking: dj.speaking || dj.changing && dj.voiceMode.speaks,
              size: orb,
            ),
            if (dj.building || dj.changing)
              const CupertinoActivityIndicator(
                color: CupertinoColors.white,
                radius: 14,
              ),
          ],
        ),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: Text(
            set == null ? 'DJ Pulso' : set.title,
            key: ValueKey(set?.key ?? 'dj'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: CupertinoColors.white,
              fontSize: 24,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.6,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          dj.progressLabel ??
              (dj.offline
                  ? 'Sin conexión · solo tus descargas'
                  : 'Empieza una sesión'),
          style: TextStyle(
            color: dj.palette.colors[2],
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (phrase != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: PulsoGlassCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              radius: 22,
              child: Row(
                children: [
                  PulsoEqualizerBars(playing: dj.speaking, height: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 380),
                      child: Text(
                        phrase,
                        key: ValueKey(phrase),
                        style: const TextStyle(
                          color: Color(0xF2FFFFFF),
                          fontSize: 15,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (dj.notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              dj.notice!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 12.5),
            ),
          ),
        if (current != null && set != null) _NowPlaying(dj: dj),
      ],
    );
  }
}

class _NowPlaying extends StatelessWidget {
  final DjController dj;
  const _NowPlaying({required this.dj});

  @override
  Widget build(BuildContext context) {
    final player = PulsoServices.I.player;
    final t = player.currentTrack!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: PulsoGlassCard(
        padding: const EdgeInsets.all(10),
        radius: 20,
        child: Row(
          children: [
            ArtworkImage(
              thumbs: t.thumbs,
              size: 52,
              borderRadius: 10,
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
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    t.artistLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(38, 38),
              onPressed: player.skipPrevious,
              child: const Icon(
                CupertinoIcons.backward_fill,
                color: CupertinoColors.white,
                size: 22,
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(42, 42),
              onPressed: player.togglePlayPause,
              child: Icon(
                player.isPlaying
                    ? CupertinoIcons.pause_fill
                    : CupertinoIcons.play_fill,
                color: CupertinoColors.white,
                size: 28,
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(38, 38),
              onPressed: player.skipNext,
              child: const Icon(
                CupertinoIcons.forward_fill,
                color: CupertinoColors.white,
                size: 22,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Selector de 3 modos (persistido): Con voz · Solo texto · Silencioso.
class _VoiceModes extends StatelessWidget {
  final DjController dj;
  const _VoiceModes({required this.dj});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Voz del DJ',
            style: TextStyle(
              color: Color(0xB3FFFFFF),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<DjVoiceMode>(
              groupValue: dj.voiceMode,
              backgroundColor: const Color(0x26FFFFFF),
              thumbColor: const Color(0x66FFFFFF),
              children: {
                for (final m in DjVoiceMode.values)
                  m: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      m.label,
                      style: const TextStyle(
                        color: CupertinoColors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              },
              onValueChanged: (m) {
                if (m != null) dj.setVoiceMode(m);
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(switch (dj.voiceMode) {
            DjVoiceMode.voice =>
              'Habla entre sets y baja la música mientras lo hace.',
            DjVoiceMode.textOnly =>
              'Muestra lo que diría en pantalla, sin voz.',
            DjVoiceMode.silent => 'Solo mezcla los sets: sin voz ni frases.',
          }, style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12)),
        ],
      ),
    );
  }
}

class _MoodChips extends StatelessWidget {
  final DjController dj;
  const _MoodChips({required this.dj});

  @override
  Widget build(BuildContext context) {
    final cur = dj.currentSet?.key;
    final busy = dj.changing || dj.building;
    final items = <(String, DjRequest, IconData)>[
      for (final st in dj.userStyles)
        (
          st.short,
          DjRequest(DjKind.style, styleId: st.id),
          CupertinoIcons.music_note_2,
        ),
      (
        'Más prendido',
        const DjRequest(DjKind.energy),
        CupertinoIcons.flame_fill,
      ),
      (
        'Solo descubrimientos',
        const DjRequest(DjKind.fresh),
        CupertinoIcons.compass_fill,
      ),
      (
        'Relajado',
        const DjRequest(DjKind.relax),
        CupertinoIcons.moon_stars_fill,
      ),
      (
        'Éxitos olvidados',
        const DjRequest(DjKind.forgotten),
        CupertinoIcons.clock_fill,
      ),
      (
        'Sin repetir',
        const DjRequest(DjKind.noRepeat),
        CupertinoIcons.arrow_2_circlepath,
      ),
    ];
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (label, req, icon) = items[i];
          final selected = cur == req.key;
          return GestureDetector(
            onTap: busy
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    dj.request(req);
                  },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                gradient: selected
                    ? LinearGradient(
                        colors: [dj.palette.colors[0], dj.palette.colors[1]],
                      )
                    : null,
                color: selected ? null : const Color(0x1AFFFFFF),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                  color: selected
                      ? const Color(0x80FFFFFF)
                      : PulsoBrand.cardBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 15,
                    color: busy
                        ? const Color(0x66FFFFFF)
                        : CupertinoColors.white,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    label,
                    style: TextStyle(
                      color: busy
                          ? const Color(0x80FFFFFF)
                          : CupertinoColors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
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

Color _reasonColor(DjReason r) => switch (r) {
  DjReason.favorite => const Color(0xFFFF5C7A),
  DjReason.fresh => const Color(0xFF2DD4BF),
  DjReason.forgotten => const Color(0xFFE9C46A),
  DjReason.sameVibe => const Color(0xFFA78BFA),
};

class _SetPreview extends StatelessWidget {
  final DjController dj;
  const _SetPreview({required this.dj});

  @override
  Widget build(BuildContext context) {
    final items = dj.preview;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: PulsoGlassCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        radius: 22,
        child: Column(
          children: [
            for (final it in items)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: it.queueIndex < 0 || it.isCurrent
                    ? null
                    : () => dj.jumpToPreview(it),
                child: Opacity(
                  opacity: it.played ? 0.5 : 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            ArtworkImage(
                              thumbs: it.track.thumbs,
                              size: 48,
                              borderRadius: 9,
                              cdnPx: 226,
                            ),
                            if (it.isCurrent)
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: const Color(0x66000000),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: const Center(
                                  child: PulsoEqualizerBars(
                                    playing: true,
                                    height: 18,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                it.track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: CupertinoColors.white,
                                  fontSize: 15,
                                  fontWeight: it.isCurrent
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                ),
                              ),
                              Text(
                                it.track.artistLine,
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _reasonColor(it.reason)
                                .withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _reasonColor(it.reason)
                                  .withValues(alpha: 0.7),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            it.reason.label,
                            style: TextStyle(
                              color: _reasonColor(it.reason),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Botón protagonista flotante «Cambiar vibra» (1 toque).
class _ChangeVibeButton extends StatelessWidget {
  final DjController dj;
  const _ChangeVibeButton({required this.dj});

  @override
  Widget build(BuildContext context) {
    final busy = dj.changing || dj.building;
    final c = dj.palette.colors;
    final active = dj.active;
    return GestureDetector(
      onTap: busy
          ? null
          : () {
              HapticFeedback.mediumImpact();
              if (active) {
                dj.changeVibra();
              } else {
                dj.start();
              }
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 600),
        height: 58,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: LinearGradient(colors: [c[0], c[1], c[2]]),
          boxShadow: [
            BoxShadow(
              color: c[0].withValues(alpha: 0.55),
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
          ],
          border: Border.all(color: const Color(0x66FFFFFF), width: 0.9),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            busy
                ? const CupertinoActivityIndicator(
                    color: CupertinoColors.white,
                    radius: 10,
                  )
                : Icon(
                    active ? CupertinoIcons.shuffle : CupertinoIcons.play_fill,
                    color: CupertinoColors.white,
                    size: 21,
                  ),
            const SizedBox(width: 10),
            Text(
              busy ? 'Un momento…' : (active ? 'Cambiar vibra' : 'Empezar DJ'),
              style: const TextStyle(
                color: CupertinoColors.white,
                fontSize: 17,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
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
                          v.colors.first.withValues(
                            alpha: dj.vibe == v ? 0.95 : 0.55,
                          ),
                          v.colors.last.withValues(
                            alpha: dj.vibe == v ? 0.95 : 0.35,
                          ),
                        ],
                      ),
                      border: Border.all(
                        color: dj.vibe == v
                            ? CupertinoColors.white
                            : PulsoBrand.cardBorder,
                        width: dj.vibe == v ? 1.6 : 0.8,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(v.icon, color: CupertinoColors.white, size: 24),
                        const Spacer(),
                        Text(
                          v.label,
                          style: const TextStyle(
                            color: CupertinoColors.white,
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          v.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xD9FFFFFF),
                            fontSize: 12,
                          ),
                        ),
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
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
                          Text(
                            p.label,
                            style: const TextStyle(
                              color: CupertinoColors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Text(
                  'Transición',
                  style: TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  secs == 0 ? 'Sin mezcla' : '$secs s',
                  style: const TextStyle(
                    color: PulsoBrand.coral,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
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
              dj.preset?.description ??
                  'Mezcla personalizada de $secs segundos',
              style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _UpNext extends StatelessWidget {
  final String title;
  const _UpNext({this.title = 'Lo que viene'});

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
        PulsoSectionTitle(title),
        // v1.0.13: etiqueta discreta cuando la cola viva se reacomodó.
        if (player.queueAdjustedNote != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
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
        for (var i = 0; i < next.length; i++)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            // v1.0.13: salta a ella sin reemplazar la cola (la viva sigue).
            onTap: () => player.jumpToIndex(start + i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Row(
                children: [
                  ArtworkImage(
                    thumbs: next[i].thumbs,
                    size: 44,
                    borderRadius: 8,
                    cdnPx: 226,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          next[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: CupertinoColors.white,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          next[i].artistLine,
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
                ],
              ),
            ),
          ),
      ],
    );
  }
}


/// v1.0.13 · «No encaja aquí»: saca la canción de esta sesión / estilo sin
/// bajar tu gusto global ni marcar «No me gusta».
class _NoFitButton extends StatelessWidget {
  final DjController dj;
  const _NoFitButton({required this.dj});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
    child: GestureDetector(
      onTap: () async {
        HapticFeedback.selectionClick();
        await dj.noFit();
        if (context.mounted) {
          showPulsoToast(context, 'No encaja aquí: fuera de esta sesión (tu gusto no cambia)');
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: const Color(0x1AFFFFFF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: const Row(
          children: [
            Icon(CupertinoIcons.arrow_turn_up_right, color: CupertinoColors.white, size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No encaja aquí',
                    style: TextStyle(
                      color: CupertinoColors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    'Salta y la saca de este set o estilo, sin «No me gusta»',
                    style: TextStyle(color: Color(0x99FFFFFF), fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// v1.0.13 · Automático por hora + 4 modos de actividad.
class _ActivityModes extends StatelessWidget {
  final DjController dj;
  const _ActivityModes({required this.dj});

  @override
  Widget build(BuildContext context) {
    final current = dj.activity;
    final hour = DateTime.now().hour;
    Widget card({
      required String title,
      required String sub,
      required List<Color> colors,
      required bool on,
      required VoidCallback onTap,
      required IconData icon,
    }) => GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 132,
        margin: const EdgeInsets.only(right: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              colors[0].withValues(alpha: on ? 0.95 : 0.45),
              colors[1].withValues(alpha: on ? 0.85 : 0.30),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: on ? CupertinoColors.white : const Color(0x22FFFFFF),
            width: on ? 1.6 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: CupertinoColors.white, size: 22),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                color: CupertinoColors.white,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
            Text(
              sub,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
    IconData iconOf(DjActivity a) => switch (a) {
      DjActivity.manejo => CupertinoIcons.car_detailed,
      DjActivity.enfoque => CupertinoIcons.scope,
      DjActivity.entreno => CupertinoIcons.flame_fill,
      DjActivity.chill => CupertinoIcons.moon_stars_fill,
    };
    return SizedBox(
      height: 118,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          card(
            title: 'Automático',
            sub: '${DjDayPart.forHour(hour).label} · ${DjEnergyProfile.forHour(hour).label}',
            colors: const [Color(0xFF6366F1), Color(0xFF8B5CF6)],
            on: current == null,
            icon: CupertinoIcons.clock_fill,
            onTap: dj.clearActivity,
          ),
          for (final a in DjActivity.values)
            card(
              title: a.label,
              sub: a.subtitle,
              colors: a.palette.colors,
              on: current == a,
              icon: iconOf(a),
              onTap: () {
                HapticFeedback.selectionClick();
                dj.startActivity(a);
              },
            ),
        ],
      ),
    );
  }
}

/// v1.0.13 · Variedad del DJ (persistente).
class _VarietyControl extends StatelessWidget {
  final DjController dj;
  const _VarietyControl({required this.dj});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Variedad del DJ',
          style: TextStyle(
            color: Color(0xB3FFFFFF),
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<DjVariety>(
            groupValue: dj.variety,
            backgroundColor: const Color(0x26FFFFFF),
            thumbColor: const Color(0x66FFFFFF),
            children: {
              for (final v in DjVariety.values)
                v: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                  child: Text(
                    switch (v) {
                      DjVariety.familiar => 'Lo que ya escucho',
                      DjVariety.balanced => 'Equilibrado',
                      DjVariety.discover => 'Descubrir',
                    },
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            },
            onValueChanged: (v) {
              if (v != null) dj.setVariety(v);
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${dj.variety.label}: ${dj.variety.hint}.',
          style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12),
        ),
      ],
    ),
  );
}
