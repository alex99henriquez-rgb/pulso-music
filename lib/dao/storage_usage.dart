import 'dart:io';

/// v1.0.6: espacio REAL que ocupan las descargas (bytes de los archivos en
/// disco) y su texto «123 MB / 16 GB» en «Sin conexión».
///
/// Antes el total solo se medía justo antes de bajar una canción de la cola
/// inteligente, así que en la pantalla se quedaba en `0 MB`.
class StorageUsage {
  StorageUsage._();

  /// Suma los tamaños de [paths] (los que no existen valen 0), sin bloquear
  /// la UI: lee en tandas y cede el turno entre ellas.
  static Future<int> measure(
    Iterable<String> paths, {
    Future<int> Function(String path)? lengthOf,
    int batch = 24,
  }) async {
    final len = lengthOf ?? (String p) => File(p).length();
    final list = paths.toList();
    var total = 0;
    for (var i = 0; i < list.length; i += batch) {
      final part = list.skip(i).take(batch);
      final sizes = await Future.wait([
        for (final p in part) len(p).then((v) => v, onError: (_) => 0),
      ]);
      for (final s in sizes) {
        total += s;
      }
      await Future<void>.delayed(Duration.zero);
    }
    return total;
  }

  static const int _mb = 1024 * 1024;
  static const int _gb = 1024 * _mb;

  /// `< 1024 MB` → «XXX MB»; `≥ 1024 MB` → «X.XX GB».
  static String formatUsed(int bytes) {
    if (bytes < 0) bytes = 0;
    if (bytes < _gb) return '${bytes ~/ _mb} MB';
    return '${(bytes / _gb).toStringAsFixed(2)} GB';
  }

  /// Límite en GB sin decimales cuando es entero («16 GB»); «512 MB» si es menor a 1 GB.
  static String formatLimit(int maxMb) {
    if (maxMb < 1024) return '$maxMb MB';
    final gb = maxMb / 1024;
    return gb == gb.roundToDouble()
        ? '${gb.round()} GB'
        : '${gb.toStringAsFixed(1)} GB';
  }

  static String label(int usedBytes, int maxMb) =>
      '${formatUsed(usedBytes)} / ${formatLimit(maxMb)}';

  /// 0..1 para barras de progreso y para el límite (en bytes reales).
  static double fraction(int usedBytes, int maxMb) =>
      maxMb <= 0 ? 1 : (usedBytes / (maxMb * _mb)).clamp(0.0, 1.0);
}
