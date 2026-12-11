import 'package:apple_ytm/dao/home_blocks.dart';
import 'package:apple_ytm/view/pulso/glass_home_sections.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Chips de Inicio: filtran en vivo y el chip activo vuelve a «Todo»', (tester) async {
    HomeFilter filter = HomeFilter.all;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (context, setState) => Center(
            child: GlassHomeChips(filter: filter, onFilter: (f) => setState(() => filter = f)),
          ),
        ),
      ),
    );
    for (final label in ['Todo', 'Sin conexión', 'DJ Pulso', 'Energía', 'Mixes']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Sin conexión'));
    await tester.pump();
    expect(filter, HomeFilter.offline);
    await tester.tap(find.text('Sin conexión')); // chip activo → vuelve a todo
    await tester.pump();
    expect(filter, HomeFilter.all);
    await tester.tap(find.text('Energía'));
    await tester.pump();
    expect(filter, HomeFilter.energy);
    await tester.tap(find.text('Todo'));
    await tester.pump();
    expect(filter, HomeFilter.all);
    // «Éxitos olvidados» queda al final del carrusel de chips.
    await tester.drag(find.byType(ListView), const Offset(-400, 0));
    await tester.pump();
    await tester.tap(find.text('Éxitos olvidados'));
    await tester.pump();
    expect(filter, HomeFilter.forgotten);
  });
}
