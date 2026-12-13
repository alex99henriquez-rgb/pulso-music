import 'dart:async';

/// v1.0.11 · Órdenes de Android Auto / Asistente (reproducir carpeta, DJ,
/// estilo, búsqueda por voz).
///
/// * Esperan a que la app termine de cargar sus datos, pero con tope: nunca
///   se quedan colgadas (antes esperaban a la hoja del permiso del teléfono).
/// * Solo la ÚLTIMA orden se ejecuta: si en el carro se tocaron varias cosas
///   mientras cargaba, ya no se disparan todas juntas al final (eso hacía
///   que una carga reemplazara a otra y la música quedara detenida).
class AutoCommandGate {
  int _token = 0;

  int get pendingToken => _token;

  Future<void> run(
    Future<void> ready,
    Future<void> Function() action, {
    Duration maxWait = const Duration(seconds: 6),
  }) async {
    final my = ++_token;
    try {
      await ready.timeout(maxWait);
    } catch (_) {}
    if (my != _token) return;
    await action();
  }
}
