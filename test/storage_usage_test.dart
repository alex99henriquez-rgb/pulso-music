import 'dart:io';

import 'package:apple_ytm/dao/storage_usage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('suma los bytes REALES de los archivos descargados (no un campo guardado en 0)', () async {
    final dir = await Directory.systemTemp.createTemp('pulso_usage');
    addTearDown(() => dir.delete(recursive: true));
    final paths = <String>[];
    for (var i = 0; i < 60; i++) {
      final f = File('${dir.path}/s$i.m4a')
        ..writeAsBytesSync(List.filled(1000 + i, 1));
      paths.add(f.path);
    }
    paths.add('${dir.path}/no_existe.m4a'); // archivo borrado: cuenta 0
    final expected = [for (var i = 0; i < 60; i++) 1000 + i]
        .reduce((a, b) => a + b);
    expect(await StorageUsage.measure(paths), expected);
    expect(await StorageUsage.measure(const []), 0);
  });

  test('formato: < 1024 MB en MB; ≥ 1024 MB en GB con 2 decimales', () {
    const mb = 1024 * 1024;
    expect(StorageUsage.formatUsed(0), '0 MB');
    expect(StorageUsage.formatUsed(512 * mb), '512 MB');
    expect(StorageUsage.formatUsed(1023 * mb), '1023 MB');
    expect(StorageUsage.formatUsed(1024 * mb), '1.00 GB');
    expect(StorageUsage.formatUsed((2.5 * 1024 * mb).round()), '2.50 GB');
    expect(StorageUsage.formatLimit(16384), '16 GB');
    expect(StorageUsage.formatLimit(4096), '4 GB');
    expect(
      StorageUsage.label(584 * 6 * mb, 16384),
      '3504 MB / 16 GB'.replaceFirst('3504 MB', '3.42 GB'),
    );
    expect(StorageUsage.label(300 * mb, 16384), '300 MB / 16 GB');
  });

  test('el límite usa bytes reales', () {
    const mb = 1024 * 1024;
    expect(StorageUsage.fraction(2048 * mb, 4096), 0.5);
    expect(StorageUsage.fraction(5000 * mb, 4096), 1.0);
    expect(StorageUsage.fraction(0, 4096), 0.0);
  });
}
