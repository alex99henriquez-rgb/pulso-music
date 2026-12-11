import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Pulso: preferencias de los importadores (Spotify, Apple Music, YouTube y
/// listas de texto). Hoy: "Descargar automáticamente para escuchar sin conexión".
class ImportPrefs {
  ImportPrefs._();

  static final ValueNotifier<bool> autoDownload = ValueNotifier(false);
  static bool _loaded = false;

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/pulso_import_prefs.json');
  }

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) autoDownload.value = j['autoDownload'] == true;
      }
    } catch (_) {}
  }

  static Future<void> setAutoDownload(bool v) async {
    autoDownload.value = v;
    try {
      await (await _file()).writeAsString(jsonEncode({'autoDownload': v}));
    } catch (_) {}
  }
}
