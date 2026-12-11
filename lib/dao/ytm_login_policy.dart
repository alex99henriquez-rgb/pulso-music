/// v1.0.4: cuándo el WebView de inicio de sesión de YouTube Music puede
/// capturar la sesión.
///
/// En v1.0.2/v1.0.3 la protección contra cookies viejas se anulaba sola: la
/// página de login ES `accounts.google.com/ServiceLogin`, así que al cargarla
/// se marcaba «pasó por Google» y cualquier cookie que hubiera sobrevivido a
/// la limpieza se capturaba al instante. El WebView se cerraba solo y la
/// cuenta vieja se volvía a conectar (o se renovaba) en vez de dejar entrar
/// otra cuenta.
class YtmLoginPolicy {
  YtmLoginPolicy._();

  /// Pide siempre elegir cuenta (`prompt=select_account`).
  static const String loginUrl =
      'https://accounts.google.com/ServiceLogin?service=youtube&passive=true&prompt=select_account&continue=https%3A%2F%2Fmusic.youtube.com%2F';

  static bool isGoogleHost(String? url) {
    final h = Uri.tryParse(url ?? '')?.host.toLowerCase() ?? '';
    return h == 'accounts.google.com' || h.endsWith('.accounts.google.com');
  }

  static bool isMusicHost(String? url) {
    final h = Uri.tryParse(url ?? '')?.host.toLowerCase() ?? '';
    return h == 'music.youtube.com';
  }

  /// true si se puede conectar con [cookie].
  ///
  /// - [initialCookie]: cookie con sesión que seguía ahí después de limpiar.
  /// - [sawCredentialPage]: después de abrir, se vio una página de Google que
  ///   NO es la primera carga (el usuario escribió, eligió cuenta o avanzó).
  /// - [returnedToMusic]: después de esa página de Google se llegó a
  ///   music.youtube.com.
  static bool shouldCapture({
    required String? cookie,
    required bool hasAuth,
    required String? initialCookie,
    required bool sawCredentialPage,
    required bool returnedToMusic,
  }) {
    if (cookie == null || !hasAuth) return false;
    if (initialCookie != null && cookie == initialCookie) {
      // La misma cookie vieja: solo vale si el usuario pasó de verdad por el
      // login de Google y volvió a YouTube Music.
      return sawCredentialPage && returnedToMusic;
    }
    // Cookie nueva (la limpieza funcionó): basta con que haya sesión.
    return true;
  }
}
