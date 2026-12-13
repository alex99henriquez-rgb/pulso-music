import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/pulso_brand.dart';
import '../../dao/monthly_pulse.dart';

/// v1.0.14 · Tarjeta mensual «Tu Pulso» (9:16, oscura y vibrante). Se dibuja
/// a 360×640 lógicos y se exporta a 1080×1920 px (pixelRatio 3).
class TuPulsoCard extends StatelessWidget {
  final TuPulsoCardData data;
  final String userName;
  const TuPulsoCard({super.key, required this.data, this.userName = ''});

  static const Size logicalSize = Size(360, 640);

  @override
  Widget build(BuildContext context) {
    const white = Color(0xFFFFFFFF);
    const dim = Color(0xB3FFFFFF);
    final hours = data.minutes ~/ 60;
    return SizedBox.fromSize(
      size: logicalSize,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0B0B12), Color(0xFF1A0B2E), Color(0xFF0B0B12)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -80,
              right: -60,
              child: _glow(PulsoBrand.fuchsia, 240),
            ),
            Positioned(
              bottom: -90,
              left: -70,
              child: _glow(PulsoBrand.violet, 260),
            ),
            Positioned(
              top: 250,
              left: 200,
              child: _glow(PulsoBrand.coral, 140),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
              child: DefaultTextStyle(
                style: const TextStyle(
                  color: white,
                  decoration: TextDecoration.none,
                  fontFamily: '.SF Pro Text',
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'TU PULSO',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 3,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          data.monthLabel.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 11,
                            color: dim,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (userName.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        userName,
                        style: const TextStyle(fontSize: 12, color: dim),
                      ),
                    ],
                    const SizedBox(height: 18),
                    ShaderMask(
                      shaderCallback: (r) => const LinearGradient(
                        colors: [
                          Color(0xFFFF7AC6),
                          Color(0xFFA78BFA),
                          Color(0xFF60A5FA),
                        ],
                      ).createShader(r),
                      child: Text(
                        '${data.minutes}',
                        key: const Key('tu_pulso_minutes'),
                        style: const TextStyle(
                          fontSize: 64,
                          fontWeight: FontWeight.w900,
                          height: 1,
                          letterSpacing: -2,
                        ),
                      ),
                    ),
                    Text(
                      hours > 0
                          ? 'minutos escuchados · ${hours} h'
                          : 'minutos escuchados',
                      style: const TextStyle(fontSize: 13, color: dim),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _stat('${data.songs}', 'canciones'),
                        const SizedBox(width: 10),
                        _stat('${data.plays}', 'reproducciones'),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _title('TOP ARTISTAS'),
                    for (final (i, a) in data.topArtists.take(3).indexed)
                      _row(i + 1, a.name, '${a.minutes} min'),
                    if (data.topArtists.isEmpty)
                      _row(0, 'Escucha música este mes', ''),
                    const SizedBox(height: 12),
                    _title('TOP CANCIONES'),
                    for (final (i, s) in data.topSongs.take(3).indexed)
                      _row(i + 1, s.title, s.artist),
                    if (data.topSongs.isEmpty)
                      _row(0, 'Aún no hay canciones', ''),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: _chip(
                            'ESTILO',
                            data.dominantStyle ?? 'Variado',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _chip(
                            'VIBRA',
                            data.peakHour == null
                                ? data.vibe
                                : '${data.vibe} · ${TuPulsoCardData.hourLabel(data.peakHour!)}',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Center(
                      child: Text(
                        'Pulso Music',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: dim,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _glow(Color c, double size) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [c.withValues(alpha: 0.55), c.withValues(alpha: 0)],
      ),
    ),
  );

  static Widget _stat(String v, String l) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            v,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          Text(
            l,
            style: const TextStyle(fontSize: 11, color: Color(0xB3FFFFFF)),
          ),
        ],
      ),
    ),
  );

  static Widget _title(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      t,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 2,
        color: Color(0xFFE879C8),
      ),
    ),
  );

  static Widget _row(int n, String a, String b) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 22,
          child: Text(
            n > 0 ? '${n}' : '',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: Color(0xFFA78BFA),
            ),
          ),
        ),
        Expanded(
          child: Text(
            a,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
        ),
        if (b.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              b,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, color: Color(0xB3FFFFFF)),
            ),
          ),
      ],
    ),
  );

  static Widget _chip(String k, String v) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0x40E11D8F), Color(0x407C3AED)],
      ),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          k,
          style: const TextStyle(
            fontSize: 10,
            letterSpacing: 1.5,
            color: Color(0xB3FFFFFF),
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          v,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

/// Hoja con la tarjeta: mes actual / anterior, vista previa y compartir.
class TuPulsoCardSheet extends StatefulWidget {
  final TuPulsoCardData Function(DateTime month) dataFor;
  final String userName;
  const TuPulsoCardSheet({
    super.key,
    required this.dataFor,
    this.userName = '',
  });

  static Future<void> show(
    BuildContext context, {
    required TuPulsoCardData Function(DateTime) dataFor,
    String userName = '',
  }) => Navigator.of(context, rootNavigator: true).push(
    CupertinoPageRoute(
      builder: (_) => TuPulsoCardSheet(dataFor: dataFor, userName: userName),
    ),
  );

  /// Mes anterior a [now].
  static DateTime previousMonth(DateTime now) =>
      DateTime(now.year, now.month - 1);

  @override
  State<TuPulsoCardSheet> createState() => _TuPulsoCardSheetState();
}

class _TuPulsoCardSheetState extends State<TuPulsoCardSheet> {
  final GlobalKey _key = GlobalKey();
  bool _previous = false;
  bool _sharing = false;

  DateTime get _month {
    final now = DateTime.now();
    return _previous
        ? TuPulsoCardSheet.previousMonth(now)
        : DateTime(now.year, now.month);
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('No se pudo generar la imagen');
      final dir = await getTemporaryDirectory();
      final f = File(
        '${dir.path}/tu_pulso_${MonthlyPulseLog.keyOf(_month)}.png',
      );
      await f.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: 'image/png')],
          text:
              'Mi Pulso de ${widget.dataFor(_month).monthLabel} 🎧 — Pulso Music',
        ),
      );
    } catch (_) {
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.dataFor(_month);
    return CupertinoPageScaffold(
      backgroundColor: PulsoBrand.base,
      navigationBar: const CupertinoNavigationBar(
        middle: Text('Tu Pulso del mes'),
        backgroundColor: Color(0xD90E0E16),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<bool>(
                  groupValue: _previous,
                  children: const {
                    false: Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text('Este mes'),
                    ),
                    true: Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text('Mes anterior'),
                    ),
                  },
                  onValueChanged: (v) => setState(() => _previous = v ?? false),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: FittedBox(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: RepaintBoundary(
                        key: _key,
                        child: TuPulsoCard(
                          data: data,
                          userName: widget.userName,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoButton.filled(
                  key: const Key('tu_pulso_share'),
                  onPressed: _sharing ? null : _share,
                  child: _sharing
                      ? const CupertinoActivityIndicator(
                          color: Color(0xFFFFFFFF),
                        )
                      : const Text('Compartir imagen'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
