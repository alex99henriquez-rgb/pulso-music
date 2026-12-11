import 'dart:async';
import 'dart:io';

/// v1.0.5: qué hacer cuando una canción online falla al abrirse.
///
/// Antes, el único reintento (a) se saltaba SIEMPRE el cliente que acababa de
/// fallar —casi siempre VISIONOS, el único que entrega audio completo— y (b)
/// no se hacía si el error era un `TimeoutException`/`ClientException`
/// (tratados como «sin conexión»). Una canción nueva de Buscar que fallaba una
/// vez por un cortón de red o un tropiezo de ExoPlayer ya no tenía salida.
class RetryPlan {
  final bool forceHls;
  final Set<String> skipClients;
  final bool skipOffline;

  /// v1.0.6: último recurso, otra subida de la misma canción.
  final bool substitute;
  const RetryPlan({
    required this.forceHls,
    this.skipClients = const {},
    this.skipOffline = false,
    this.substitute = false,
  });
}

class PlaybackRetryPolicy {
  PlaybackRetryPolicy._();

  static bool isNetworkError(Object e) {
    final msg = e.toString();
    return e is SocketException ||
        e is TimeoutException ||
        msg.contains('SocketException') ||
        msg.contains('Failed host lookup') ||
        msg.contains('ClientException') ||
        msg.contains('HandshakeException') ||
        msg.contains('Connection refused') ||
        msg.contains('Network is unreachable');
  }

  /// true si el error indica que googlevideo rechazó la URL de ese cliente.
  static bool isForbidden(Object e) {
    final m = e.toString();
    return m.contains('HTTP 403') ||
        m.contains('HTTP 404') ||
        m.contains('HTTP 410') ||
        m.contains('rechazado');
  }

  /// Plan del reintento, o null si no hay nada más que intentar.
  static RetryPlan? plan({
    required Object error,
    required bool ageGate,
    required bool altRetried,
    required bool attemptedLocal,
    required bool attemptedHls,
    required bool forceHls,
    String? client,
    Set<String> skipClients = const {},
    bool substituteTried = false,
  }) {
    if (ageGate) return null;
    if (altRetried) {
      // v1.0.6: directo → HLS → (cliente alterno) y, como último recurso, otra
      // subida de la misma canción, ANTES de mostrar el aviso de error.
      if (substituteTried || attemptedLocal || isNetworkError(error))
        return null;
      return RetryPlan(
        forceHls: false,
        skipClients: skipClients,
        substitute: true,
      );
    }
    if (attemptedLocal) {
      // Una descarga dañada vuelve a streaming.
      return RetryPlan(
        forceHls: forceHls,
        skipClients: skipClients,
        skipOffline: true,
      );
    }
    if (isNetworkError(error)) {
      // Cortón de red: un reintento igual, sin saltar nada.
      return RetryPlan(forceHls: false, skipClients: skipClients);
    }
    if (attemptedHls) {
      // HLS falló: audio directo, sin excluir ningún cliente.
      return RetryPlan(forceHls: false, skipClients: skipClients);
    }
    // El directo falló: HLS primero. El cliente solo se excluye si googlevideo
    // lo rechazó (403…); si fue un tropiezo del reproductor se conserva.
    return RetryPlan(
      forceHls: true,
      skipClients: {
        ...skipClients,
        if (client != null && isForbidden(error)) client,
      },
    );
  }

  /// Texto corto para el aviso de error (qué cliente y qué falló).
  static String describe(Object e, {String? client, bool? hls}) {
    var m = e.toString().replaceFirst(
      RegExp(r'^(Exception|Error|PlatformException)[:(]\s*'),
      '',
    );
    m = m.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (m.length > 70) m = '${m.substring(0, 70)}…';
    final src = hls == null ? '' : (hls ? 'HLS' : 'directo');
    final parts = [
      if (client != null) client,
      if (src.isNotEmpty) src,
      if (m.isNotEmpty) m,
    ];
    return parts.join(' · ');
  }
}
