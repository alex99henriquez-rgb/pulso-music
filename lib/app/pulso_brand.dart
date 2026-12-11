import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';

/// Identidad visual y datos públicos de Pulso Music.
class PulsoBrand {
  PulsoBrand._();

  static const String appName = 'Pulso Music';
  static const String githubOwner = 'alex99henriquez-rgb';
  static const String githubRepo = 'pulso-music';
  static const String repoUrl = 'https://github.com/$githubOwner/$githubRepo';
  static const String releasesUrl = '$repoUrl/releases';
  static const String latestReleaseApi =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  /// Proyecto base (GPL-3.0) del que deriva Pulso Music.
  static const String baseProjectName = 'Apolo Music';
  static const String baseProjectAuthor = 'Software Escobedo';
  static const String baseProjectUrl = 'https://github.com/RicardoSync/Apolo-Music';

  // Paleta Pulso
  /// v1.0.2 · diseño #6: carbón profundo con vidrio adaptativo.
  static const Color base = Color(0xFF0B0B0E);
  static const Color deep = Color(0xFF0E0E12);
  static const Color accent = Color(0xFFA78BFA);
  static const Color softFuchsia = Color(0xFFE879C8);
  static const Color downloaded = Color(0xFF86EFAC);
  static const Color glassFill = Color(0x14FFFFFF);
  static const Color glassBorderSoft = Color(0x26FFFFFF);
  static const Color coral = Color(0xFFFF2D55);
  static const Color fuchsia = Color(0xFFE11D8F);
  static const Color violet = Color(0xFF7C3AED);
  static const Color card = Color(0xFF15151D);
  static const Color cardBorder = Color(0x1FFFFFFF);
  static const Color glass = Color(0x99151520);

  /// Degradado de marca (coral → fucsia → violeta).
  static const LinearGradient gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [coral, fuchsia, violet],
  );

  static LinearGradient softGradient([double opacity = 0.22]) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          coral.withValues(alpha: opacity),
          violet.withValues(alpha: opacity),
        ],
      );

  /// Tarjeta oscura con borde suave (estilo Pulso).
  static BoxDecoration cardDecoration({double radius = 18, Color? tint}) =>
      BoxDecoration(
        color: tint ?? glassFill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: cardBorder, width: 0.8),
      );
}

/// Texto pintado con el degradado de Pulso.
class PulsoGradientText extends StatelessWidget {
  final String text;
  final TextStyle style;
  const PulsoGradientText(this.text, {super.key, required this.style});

  @override
  Widget build(BuildContext context) => ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => PulsoBrand.gradient.createShader(r),
        child: Text(text, style: style),
      );
}

/// Logotipo de Pulso Music dibujado en código (onda de pulso con degradado).
class PulsoLogo extends StatelessWidget {
  final double size;
  final bool withBackground;
  const PulsoLogo({super.key, this.size = 96, this.withBackground = true});

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: _PulsePainter(),
    );
    if (!withBackground) return mark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: PulsoBrand.deep,
        borderRadius: BorderRadius.circular(size * 0.23),
        border: Border.all(color: PulsoBrand.cardBorder, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: PulsoBrand.violet.withValues(alpha: 0.35),
            blurRadius: size * 0.35,
            spreadRadius: -size * 0.08,
          ),
        ],
      ),
      child: mark,
    );
  }
}

class _PulsePainter extends CustomPainter {
  static const List<Offset> _pts = [
    Offset(22, 56), Offset(37, 56), Offset(43.5, 43), Offset(51, 72),
    Offset(58.5, 30), Offset(65.5, 66), Offset(71, 50), Offset(75, 56), Offset(86, 56),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 108;
    final path = Path()..moveTo(_pts.first.dx * k, _pts.first.dy * k);
    for (final p in _pts.skip(1)) {
      path.lineTo(p.dx * k, p.dy * k);
    }
    final shader = PulsoBrand.gradient.createShader(Offset.zero & size);
    final glow = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7 * k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * k);
    final line = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6 * k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, glow);
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Vidrio adaptativo (#6): superficie translúcida con desenfoque y borde fino.
class PulsoGlass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Color? tint;
  final double blur;
  const PulsoGlass({
    super.key,
    required this.child,
    this.radius = 18,
    this.padding,
    this.tint,
    this.blur = 18,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: tint ?? PulsoBrand.glassFill,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: PulsoBrand.glassBorderSoft, width: 0.8),
          ),
          child: child,
        ),
      ),
    );
  }
}
