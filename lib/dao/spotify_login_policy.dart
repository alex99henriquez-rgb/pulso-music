/// v1.0.3: reglas del inicio de sesión de Spotify en el navegador interno.
///
/// La cuenta de Alex entra a Spotify solo con «Continuar con Google». En
/// v1.0.2 el WebView de Spotify usaba un agente de Chrome de escritorio
/// (Windows) y `accounts.google.com` lo rechazaba con «No puedes acceder —
/// Es posible que no sean seguros este navegador o la app». YouTube Music,
/// donde el login con Google sí funciona, usa Chrome para Android sin la
/// marca «wv». Aquí se usa ese mismo agente, y como la sincronización ya
/// obtiene el token con `sp_dc` + `/api/token` (TOTP), no hace falta que
/// cargue el reproductor web de escritorio.
class SpotifyLoginPolicy {
  SpotifyLoginPolicy._();

  /// Mismo agente que el login de YouTube Music.
  static const String userAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  /// Página de inicio de sesión de Spotify (ofrece «Continuar con Google»).
  static const String loginUrl = 'https://accounts.spotify.com/es/login';

  /// Sitios donde puede quedar `sp_dc` al volver del login con Google.
  static const List<String> cookieUrls = [
    'https://open.spotify.com',
    'https://accounts.spotify.com',
    'https://www.spotify.com',
  ];

  /// true si el agente sirve para el login con Google dentro de un WebView.
  static bool googleLoginSafe(String ua) =>
      ua.contains('Android') &&
      ua.contains('Mobile') &&
      !ua.contains(' wv') &&
      !ua.contains('; wv)') &&
      !ua.contains('Windows') &&
      !ua.contains('Macintosh');

  static bool isGoogleHost(String? url) {
    final h = Uri.tryParse(url ?? '')?.host.toLowerCase() ?? '';
    return h == 'accounts.google.com' || h.endsWith('.google.com') || h == 'google.com';
  }

  static bool isSpotifyHost(String? url) {
    final h = Uri.tryParse(url ?? '')?.host.toLowerCase() ?? '';
    return h == 'spotify.com' || h.endsWith('.spotify.com');
  }

  /// Esquemas que sacan al usuario del WebView (intent://, apps externas).
  /// Se bloquean; todo http/https sigue dentro para no perder el flujo OAuth.
  static bool allowNavigation(String url) {
    final s = Uri.tryParse(url)?.scheme.toLowerCase() ?? '';
    return s == 'http' || s == 'https' || s == 'about' || s == 'data' || s == 'blob';
  }

  /// Valor de `sp_dc` dentro de una cadena de cookies, o null.
  static String? spDcFrom(String? cookies) {
    if (cookies == null) return null;
    for (final part in cookies.split(';')) {
      final p = part.trim();
      if (p.startsWith('sp_dc=')) {
        final v = p.substring(6).trim();
        if (v.isNotEmpty) return v;
      }
    }
    return null;
  }

  /// Une las cookies leídas de varios sitios de Spotify en una sola cadena,
  /// sin repetir nombres (gana la primera aparición con valor).
  static String? mergeCookies(Iterable<String?> lists) {
    final seen = <String, String>{};
    for (final l in lists) {
      if (l == null) continue;
      for (final part in l.split(';')) {
        final p = part.trim();
        final i = p.indexOf('=');
        if (i <= 0) continue;
        final name = p.substring(0, i).trim();
        final value = p.substring(i + 1).trim();
        if (value.isEmpty) continue;
        seen.putIfAbsent(name, () => value);
      }
    }
    if (seen.isEmpty) return null;
    return seen.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// Decide si ya se puede conectar la cuenta.
  ///
  /// - [dc]: `sp_dc` actual (null si no hay sesión).
  /// - [initialDc]: `sp_dc` que ya existía antes de abrir el login (vieja).
  /// - [hasBearer]: se leyó un token del reproductor web.
  /// - [polls]: vueltas del sondeo (cada 2 s).
  /// - [returnedFromGoogle]: se pasó por Google y ya se volvió a Spotify.
  static bool shouldConnect({
    required String? dc,
    required String? initialDc,
    required bool hasBearer,
    required int polls,
    required bool returnedFromGoogle,
  }) {
    if (dc == null || dc.isEmpty) return false;
    if (initialDc != null && dc == initialDc) return false;
    if (hasBearer) return true;
    // Tras volver de Google basta sp_dc: el token sale de sp_dc + TOTP.
    if (returnedFromGoogle) return true;
    // Si no, se esperan un par de vueltas por si aparece el token.
    return polls >= 3;
  }
}
