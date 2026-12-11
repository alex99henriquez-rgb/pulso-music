import 'package:flutter/foundation.dart';

/// Puente para que Inicio cambie de pestaña (p. ej. el buscador del
/// encabezado abre «Explorar»). RootShell lo escucha.
class PulsoNav {
  PulsoNav._();
  static final ValueNotifier<int> requestedTab = ValueNotifier<int>(-1);
  static int searchTab = 1;

  static void openSearch() {
    requestedTab.value = -1;
    requestedTab.value = searchTab;
  }
}
