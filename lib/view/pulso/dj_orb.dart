import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

/// v1.0.7 · Orbe vivo del DJ (estilo DJ de Spotify): un anillo de luz que
/// respira suave cuando suena música, pulsa más marcado cuando el DJ habla
/// y cambia de paleta con la vibra del set.
///
/// Dibujado con un solo `CustomPainter` que se repinta por animación (sin
/// reconstruir widgets) y con la paleta/amplitud interpoladas, para no
/// bloquear el hilo de la UI.
class DjOrb extends StatefulWidget {
  final List<Color> colors;
  final bool playing;
  final bool speaking;
  final double size;

  /// Detiene la animación (p. ej. la tarjeta de Inicio fuera de pantalla).
  final bool animate;

  const DjOrb({
    super.key,
    required this.colors,
    this.playing = false,
    this.speaking = false,
    this.size = 260,
    this.animate = true,
  });

  @override
  State<DjOrb> createState() => _DjOrbState();
}

class _DjOrbState extends State<DjOrb> with TickerProviderStateMixin {
  late final AnimationController _loop;
  late final AnimationController _palette;
  late final AnimationController _amp;
  late List<Color> _from;
  late List<Color> _to;
  double _ampFrom = 0.12;
  double _ampTo = 0.12;

  static double targetAmp(bool playing, bool speaking) =>
      speaking ? 1.0 : (playing ? 0.42 : 0.12);

  @override
  void initState() {
    super.initState();
    _from = _to = _norm(widget.colors);
    _loop = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    _palette = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      value: 1,
    );
    _amp = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
      value: 1,
    );
    _ampFrom = _ampTo = targetAmp(widget.playing, widget.speaking);
    if (widget.animate) _loop.repeat();
  }

  static List<Color> _norm(List<Color> c) {
    if (c.length >= 3) return c.take(3).toList();
    if (c.isEmpty)
      return const [Color(0xFFFF4D6D), Color(0xFF7C3AED), Color(0xFFE879C8)];
    return [for (var i = 0; i < 3; i++) c[i % c.length]];
  }

  List<Color> _currentColors() {
    final t = Curves.easeInOut.transform(_palette.value);
    return [for (var i = 0; i < 3; i++) Color.lerp(_from[i], _to[i], t)!];
  }

  double _currentAmp() =>
      _ampFrom + (_ampTo - _ampFrom) * Curves.easeOut.transform(_amp.value);

  @override
  void didUpdateWidget(DjOrb old) {
    super.didUpdateWidget(old);
    final next = _norm(widget.colors);
    if (!_same(next, _to)) {
      _from = _currentColors();
      _to = next;
      _palette.forward(from: 0);
    }
    final target = targetAmp(widget.playing, widget.speaking);
    if (target != _ampTo) {
      _ampFrom = _currentAmp();
      _ampTo = target;
      _amp.forward(from: 0);
    }
    if (widget.animate && !_loop.isAnimating) _loop.repeat();
    if (!widget.animate && _loop.isAnimating) _loop.stop();
  }

  static bool _same(List<Color> a, List<Color> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _loop.dispose();
    _palette.dispose();
    _amp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: DjOrbPainter(
            time: _loop,
            colors: _currentColors,
            amplitude: _currentAmp,
            repaint: Listenable.merge([_loop, _palette, _amp]),
          ),
        ),
      ),
    );
  }
}

class DjOrbPainter extends CustomPainter {
  final Animation<double> time;
  final List<Color> Function() colors;
  final double Function() amplitude;

  DjOrbPainter({
    required this.time,
    required this.colors,
    required this.amplitude,
    required Listenable repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors();
    final amp = amplitude();
    final t = time.value; // 0..1 cada 8 s
    final center = size.center(Offset.zero);
    final base = size.shortestSide / 2;

    // Respiración suave (≈4 s) y pulso del DJ al hablar (≈1 s).
    final breath = math.sin(t * 2 * math.pi * 2);
    final pulse = math.sin(t * 2 * math.pi * 8);
    final speakMix = ((amp - 0.42) / 0.58).clamp(0.0, 1.0);
    final scale =
        0.60 + 0.025 * breath * (0.4 + amp) + 0.045 * pulse * speakMix;
    final r = base * scale * 1.18;

    // Halo de ambiente.
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          c[0].withValues(alpha: 0.42 + 0.25 * amp),
          c[1].withValues(alpha: 0.16 + 0.12 * amp),
          c[1].withValues(alpha: 0),
        ],
        stops: const [0, 0.55, 1],
      ).createShader(Rect.fromCircle(center: center, radius: base));
    canvas.drawCircle(center, base, glow);

    // Anillos de luz ondulados.
    const points = 72;
    for (var k = 0; k < 3; k++) {
      final dir = k.isEven ? 1.0 : -1.0;
      final ringR = r * (1.0 + 0.11 * (k + 1));
      final wobble = base * (0.012 + 0.04 * amp) * (1 + 0.25 * k);
      final path = Path();
      for (var i = 0; i <= points; i++) {
        final a = i / points * 2 * math.pi;
        final w =
            math.sin(a * (3 + k) + t * 2 * math.pi * dir * (1 + k)) * wobble +
            math.sin(a * 2 - t * 2 * math.pi * 3 * dir) * wobble * 0.5;
        final rr = ringR + w;
        final p = center + Offset(math.cos(a) * rr, math.sin(a) * rr);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      final color = c[k];
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 + 2.2 * (2 - k) / 2
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5)
          ..shader =
              SweepGradient(
                transform: GradientRotation(t * 2 * math.pi * dir),
                colors: [
                  color.withValues(alpha: 0.05),
                  color.withValues(alpha: 0.55 + 0.35 * amp),
                  c[(k + 1) % 3].withValues(alpha: 0.35),
                  color.withValues(alpha: 0.05),
                ],
              ).createShader(
                Rect.fromCircle(center: center, radius: ringR + wobble),
              ),
      );
    }

    // Núcleo (esfera de luz).
    final coreR = r * (0.98 + 0.015 * breath);
    canvas.drawCircle(
      center,
      coreR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.4),
          radius: 1.05,
          colors: [
            Color.lerp(
              const Color(0xFFFFFFFF),
              c[2],
              0.35,
            )!.withValues(alpha: 0.95),
            c[2],
            c[0],
            c[1].withValues(alpha: 0.92),
          ],
          stops: const [0, 0.3, 0.68, 1],
        ).createShader(Rect.fromCircle(center: center, radius: coreR)),
    );
    // Brillo interior que se mueve despacio.
    final shine =
        center +
        Offset(
          math.cos(t * 2 * math.pi) * coreR * 0.18,
          math.sin(t * 2 * math.pi) * coreR * 0.18 - coreR * 0.25,
        );
    canvas.drawCircle(
      shine,
      coreR * 0.42,
      Paint()
        ..shader = RadialGradient(
          colors: [const Color(0x66FFFFFF), const Color(0x00FFFFFF)],
        ).createShader(Rect.fromCircle(center: shine, radius: coreR * 0.42)),
    );
  }

  @override
  bool shouldRepaint(covariant DjOrbPainter old) => true;
}
