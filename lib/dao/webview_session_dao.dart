import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// v1.0.2: deja limpio el navegador interno antes de abrir un inicio de
/// sesión (Conectar, Agregar otra cuenta, Renovar/Reconectar), para que
/// siempre aparezca la pantalla de login y se pueda elegir la cuenta.
/// Las cuentas guardadas viven en el almacenamiento privado de Pulso y no
/// se tocan.
class WebViewSessionDao {
  WebViewSessionDao._();

  static const MethodChannel _cookies = MethodChannel('pulso/cookies');

  static Future<void> clearAll() async {
    // v1.0.4: nunca quedarse esperando la limpieza; si tarda, se sigue y la
    // página de login igual ignora cualquier cookie vieja.
    try {
      await _clearAll().timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  static Future<void> _clearAll() async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {}
    try {
      // Sin lista de URLs → removeAllCookies en Android.
      await _cookies.invokeMethod<bool>('clear');
      await _cookies.invokeMethod<bool>('flush');
    } catch (_) {}
  }

  /// Limpia caché y almacenamiento local de un WebView ya creado.
  static Future<void> clearController(WebViewController web) async {
    try {
      await web.clearCache();
    } catch (_) {}
    try {
      await web.clearLocalStorage();
    } catch (_) {}
  }
}
