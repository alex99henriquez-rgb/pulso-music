import 'package:apple_ytm/dao/dj_sets.dart';
import 'package:apple_ytm/view/pulso/dj_orb.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('el orbe anima, cambia de paleta y de estado sin errores', (
    tester,
  ) async {
    Widget orb(
      DjPalette p, {
      bool playing = false,
      bool speaking = false,
      bool animate = true,
    }) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: DjOrb(
          colors: p.colors,
          playing: playing,
          speaking: speaking,
          size: 240,
          animate: animate,
        ),
      ),
    );

    await tester.pumpWidget(orb(DjPalette.indigo));
    await tester.pump(const Duration(milliseconds: 500));
    // Suena música: respira. Luego el DJ habla: pulsa más. Cambia la paleta.
    await tester.pumpWidget(orb(DjPalette.indigo, playing: true));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpWidget(
      orb(DjPalette.energia, playing: true, speaking: true),
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(orb(DjPalette.noche, playing: true));
    await tester.pump(const Duration(seconds: 1));
    // Pausado fuera de pantalla: sin animación.
    await tester.pumpWidget(orb(DjPalette.esmeralda, animate: false));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.byType(DjOrb), findsOneWidget);
  });
}
