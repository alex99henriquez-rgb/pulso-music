import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';

import '../../app/apple_music_theme.dart';
import '../../app/pulso_brand.dart';

/// Encabezado de sección estilo Pulso (título + subtítulo opcional).
class PulsoSectionTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const PulsoSectionTitle(this.title, {super.key, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: const TextStyle(color: AppleMusicTheme.labelSecondaryDark, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// Botón con el degradado de Pulso.
class PulsoGradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final EdgeInsets padding;
  const PulsoGradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: GestureDetector(
        onTap: enabled ? onPressed : null,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            gradient: PulsoBrand.gradient,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: PulsoBrand.coral.withValues(alpha: 0.25),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy)
                const CupertinoActivityIndicator(color: CupertinoColors.white)
              else if (icon != null)
                Icon(icon, color: CupertinoColors.white, size: 18),
              if (busy || icon != null) const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: CupertinoColors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botón secundario (vidrio oscuro con borde).
class PulsoGhostButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color color;
  const PulsoGhostButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.color = CupertinoColors.white,
  });

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onPressed == null ? 0.5 : 1,
        child: GestureDetector(
          onTap: onPressed,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0x14FFFFFF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PulsoBrand.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: color, size: 17),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 14.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Tarjeta de vidrio sutil (glassmorphism) usada en las pantallas Pulso.
class PulsoGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Gradient? gradient;
  const PulsoGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: gradient == null ? PulsoBrand.glass : null,
              gradient: gradient,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: PulsoBrand.cardBorder, width: 0.8),
            ),
            child: child,
          ),
        ),
      );
}

/// Barras de ecualizador animadas (se mueven mientras [playing]).
class PulsoEqualizerBars extends StatefulWidget {
  final bool playing;
  final double height;
  final int bars;
  final Color color;
  const PulsoEqualizerBars({
    super.key,
    required this.playing,
    this.height = 28,
    this.bars = 5,
    this.color = CupertinoColors.white,
  });

  @override
  State<PulsoEqualizerBars> createState() => _PulsoEqualizerBarsState();
}

class _PulsoEqualizerBarsState extends State<PulsoEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant PulsoEqualizerBars old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_c.isAnimating) _c.repeat();
    if (!widget.playing && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < widget.bars; i++)
              Container(
                width: widget.height / 6,
                margin: EdgeInsets.symmetric(horizontal: widget.height / 24),
                height: widget.height *
                    (widget.playing
                        ? 0.25 + 0.75 * (0.5 + 0.5 * _wave(_c.value * 6.283 + i * 1.3))
                        : 0.25),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      );

  static double _wave(double x) {
    // seno aproximado sin dart:math para mantener el widget liviano
    final t = (x % 6.283) / 6.283;
    return t < 0.5 ? (4 * t - 1) : (3 - 4 * t);
  }
}

/// Muestra un aviso corto (toast) sobre la pantalla actual.
void showPulsoToast(BuildContext context, String text, {IconData icon = CupertinoIcons.checkmark_alt_circle_fill}) {
  // v1.0.4: usar el overlay raíz. En pantallas empujadas (p. ej. Cuentas →
  // Spotify) el overlay local podía quedar tapado o sin repintar y el aviso
  // parecía quedarse pegado.
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late OverlayEntry entry;
  Timer? timer;
  void close() {
    timer?.cancel();
    if (entry.mounted) entry.remove();
  }
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      left: 24,
      right: 24,
      bottom: MediaQuery.paddingOf(ctx).bottom + 150,
      // Tocar el aviso lo descarta.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: close,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          builder: (ctx, v, child) => Opacity(
            opacity: v,
            child: Transform.translate(offset: Offset(0, 12 * (1 - v)), child: child),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xEE1E1B2B),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PulsoBrand.cardBorder),
            ),
            child: Row(
              children: [
                Icon(icon, color: PulsoBrand.coral, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 14,
                      decoration: TextDecoration.none,
                      fontWeight: FontWeight.w500,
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
  overlay.insert(entry);
  timer = Timer(const Duration(milliseconds: 3500), close);
}

/// Aviso con botón de acción (p. ej. «Deshacer»), visible 4 s.
void showPulsoUndoToast(BuildContext context, String text, VoidCallback onUndo,
    {String action = 'Deshacer',
    IconData icon = CupertinoIcons.hand_thumbsdown_fill,
    Duration duration = const Duration(seconds: 4)}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      left: 16,
      right: 16,
      bottom: MediaQuery.paddingOf(ctx).bottom + 150,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        decoration: BoxDecoration(
          color: const Color(0xF21E1B2B),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PulsoBrand.cardBorder),
        ),
        child: Row(
          children: [
            Icon(icon, color: PulsoBrand.coral, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: const TextStyle(
                      color: CupertinoColors.white,
                      fontSize: 14,
                      decoration: TextDecoration.none,
                      fontWeight: FontWeight.w500)),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              onPressed: () {
                if (entry.mounted) entry.remove();
                onUndo();
              },
              child: Text(action,
                  style: const TextStyle(color: PulsoBrand.coral, fontWeight: FontWeight.w700, fontSize: 15)),
            ),
          ],
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Future<void>.delayed(duration, () {
    if (entry.mounted) entry.remove();
  });
}

/// Formatea minutos como "12 h 30 min" / "45 min".
String pulsoMinutes(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}
