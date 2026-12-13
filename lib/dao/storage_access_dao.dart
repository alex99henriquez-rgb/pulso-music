import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// v1.0.11 · Reglas puras del permiso «Acceso a todos los archivos»
/// (testeables sin Android).
class StoragePromptPolicy {
  StoragePromptPolicy._();

  /// ¿Se muestra la hoja «Guarda tu música para siempre»?
  ///
  /// * [hasAccess] == true  → nunca (ya está concedido).
  /// * [hasAccess] == null  → estado desconocido (canal nativo no disponible,
  ///   p. ej. motor de Android Auto sin pantalla): nunca se pregunta a ciegas.
  /// * Solo con la app visible en el teléfono ([foreground]) y sin «Ahora no»
  ///   reciente ([snoozed]).
  static bool shouldShow({
    required bool isAndroid,
    required bool? hasAccess,
    required bool foreground,
    required bool snoozed,
  }) =>
      isAndroid && hasAccess == false && foreground && !snoozed;

  /// Cuánto puede esperar el arranque de datos a que el usuario responda la
  /// hoja. Cero en todos los casos salvo una reinstalación con respaldo por
  /// restaurar y la app abierta en pantalla: el reproductor y Android Auto
  /// nunca quedan esperando al permiso.
  static Duration startupWait({
    required bool? hasAccess,
    required bool restorePending,
    required bool foreground,
  }) {
    if (hasAccess == true || !restorePending || !foreground) {
      return Duration.zero;
    }
    return const Duration(seconds: 45);
  }
}

/// Shared-storage ("All files access") permission so downloaded music and the
/// local DB / configuration backup live in public folders that survive app
/// uninstalls and reinstalls.
class StorageAccessDao {
  static const MethodChannel _channel = MethodChannel('apolo/storage');
  static Completer<void> _resolved = Completer<void>();

  /// true / false según Android; false también si no se puede saber
  /// (compatibilidad con los llamados existentes).
  static Future<bool> hasAccess() async => (await hasAccessOrNull()) ?? false;

  /// v1.0.11: null cuando el canal nativo no responde (antes eso se tomaba
  /// como «no concedido» y se volvía a pedir el permiso aunque ya estaba).
  static Future<bool?> hasAccessOrNull() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel
          .invokeMethod<bool>('hasAccess')
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      return null;
    }
  }

  /// Opens the system permission screen and completes when the user returns.
  static Future<bool> requestAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('requestAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Keeps the gallery out of [dir] (covers, backup copies of avatars):
  /// writes a `.nomedia` file and, the first time, asks Android to re-index
  /// the folder so images it already showed disappear from the gallery.
  static Future<void> hideFromGallery(Directory dir) async {
    if (!Platform.isAndroid) return;
    try {
      final flag = File('${dir.path}/.nomedia');
      if (await flag.exists()) return;
      await dir.create(recursive: true);
      await flag.writeAsString('', flush: true);
      final paths = <String>[dir.path];
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is File && !e.path.endsWith('.nomedia')) paths.add(e.path);
      }
      await _channel.invokeMethod('rescan', {'paths': paths});
    } catch (_) {}
  }

  static void markResolved() {
    if (!_resolved.isCompleted) _resolved.complete();
  }

  static bool get isResolved => _resolved.isCompleted;

  /// Solo pruebas.
  static void resetForTest() => _resolved = Completer<void>();

  /// Compatibilidad: completa cuando la UI ya preguntó (o decidió no hacerlo).
  static Future<void> waitUntilResolved() => _resolved.future;

  /// v1.0.11 · Puerta del arranque de datos. Antes esperaba SIEMPRE a que la
  /// pantalla respondiera la hoja del permiso: con Android Auto (sin
  /// pantalla) eso no pasaba nunca y nada sonaba hasta abrir la app en el
  /// teléfono. Ahora solo espera (con tope) en una reinstalación con
  /// respaldo pendiente y la app visible.
  static Future<void> startupGate({
    required Future<bool> Function() restorePending,
    required bool Function() foreground,
    Future<bool?> Function()? access,
  }) async {
    try {
      final has = await (access ?? hasAccessOrNull)();
      if (has == true) return;
      final pending = await restorePending();
      final wait = StoragePromptPolicy.startupWait(
        hasAccess: has,
        restorePending: pending,
        foreground: foreground(),
      );
      if (wait == Duration.zero) return;
      await _resolved.future.timeout(wait, onTimeout: () {});
    } catch (_) {}
  }
}
