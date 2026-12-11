import 'package:apple_ytm/dao/spotify_login_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Spotify usa el mismo agente que YouTube Music, aceptado por Google', () {
    expect(SpotifyLoginPolicy.googleLoginSafe(SpotifyLoginPolicy.userAgent), isTrue);
    expect(SpotifyLoginPolicy.userAgent.contains('Windows'), isFalse);
    // El agente de escritorio de v1.0.2 no es seguro para Google.
    expect(
      SpotifyLoginPolicy.googleLoginSafe(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      ),
      isFalse,
    );
    // El WebView de Android marcado «wv» tampoco.
    expect(
      SpotifyLoginPolicy.googleLoginSafe(
        'Mozilla/5.0 (Linux; Android 14; Pixel 8; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/131.0.0.0 Mobile Safari/537.36',
      ),
      isFalse,
    );
  });

  test('Detecta Google y Spotify en el flujo «Continuar con Google»', () {
    expect(SpotifyLoginPolicy.isGoogleHost('https://accounts.google.com/v3/signin/identifier'), isTrue);
    expect(SpotifyLoginPolicy.isSpotifyHost('https://accounts.spotify.com/es/login'), isTrue);
    expect(SpotifyLoginPolicy.isSpotifyHost('https://open.spotify.com/'), isTrue);
    expect(SpotifyLoginPolicy.isSpotifyHost('https://spotify.com.evil.test/'), isFalse);
  });

  test('La navegación http/https sigue en el WebView; esquemas externos no', () {
    expect(SpotifyLoginPolicy.allowNavigation('https://accounts.google.com/o/oauth2/auth'), isTrue);
    expect(SpotifyLoginPolicy.allowNavigation('https://accounts.spotify.com/login/google/callback'), isTrue);
    expect(SpotifyLoginPolicy.allowNavigation('intent://x#Intent;end'), isFalse);
    expect(SpotifyLoginPolicy.allowNavigation('spotify:track:1'), isFalse);
  });

  test('Une cookies de varios sitios de Spotify y encuentra sp_dc', () {
    final merged = SpotifyLoginPolicy.mergeCookies([
      'sp_t=abc; sp_landing=x',
      'sp_dc=SESSION123; sp_t=abc',
      null,
    ]);
    expect(SpotifyLoginPolicy.spDcFrom(merged), 'SESSION123');
    expect(merged!.split('sp_t=').length, 2);
    expect(SpotifyLoginPolicy.mergeCookies([null, '']), isNull);
  });

  test('Conecta con sp_dc al volver de Google, sin esperar al reproductor', () {
    // Recién vuelto de Google con sp_dc nueva: conectar ya.
    expect(
      SpotifyLoginPolicy.shouldConnect(dc: 'NEW', initialDc: null, hasBearer: false, polls: 1, returnedFromGoogle: true),
      isTrue,
    );
    // Sin sesión todavía.
    expect(
      SpotifyLoginPolicy.shouldConnect(dc: null, initialDc: null, hasBearer: false, polls: 9, returnedFromGoogle: true),
      isFalse,
    );
    // Cookie vieja que estaba antes de abrir el login: nunca capturarla.
    expect(
      SpotifyLoginPolicy.shouldConnect(dc: 'OLD', initialDc: 'OLD', hasBearer: true, polls: 9, returnedFromGoogle: true),
      isFalse,
    );
    // Login con correo: espera un par de vueltas por el token, luego basta sp_dc.
    expect(
      SpotifyLoginPolicy.shouldConnect(dc: 'NEW', initialDc: null, hasBearer: false, polls: 1, returnedFromGoogle: false),
      isFalse,
    );
    expect(
      SpotifyLoginPolicy.shouldConnect(dc: 'NEW', initialDc: null, hasBearer: false, polls: 3, returnedFromGoogle: false),
      isTrue,
    );
    expect(
      SpotifyLoginPolicy.shouldConnect(dc: 'NEW', initialDc: null, hasBearer: true, polls: 0, returnedFromGoogle: false),
      isTrue,
    );
  });
}
