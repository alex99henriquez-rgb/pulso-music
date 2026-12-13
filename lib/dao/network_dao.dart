import 'dart:io';

import 'package:flutter/services.dart';

/// Connection state from Android's ConnectivityManager (`apolo/network`).
class NetworkStatus {
  final bool connected;

  /// Mobile data (or a hotspot): the user may want lower streaming quality.
  final bool metered;

  const NetworkStatus({required this.connected, required this.metered});

  static const unknown = NetworkStatus(connected: true, metered: false);
}

class NetworkDao {
  static const MethodChannel _channel = MethodChannel('apolo/network');

  /// v1.0.13 · Bytes libres del almacenamiento de la app (-1 si no se sabe).
  static Future<int> freeBytes() async {
    if (!Platform.isAndroid) return -1;
    try {
      final v = await _channel
          .invokeMethod<int>('freeBytes')
          .timeout(const Duration(seconds: 2));
      return v ?? -1;
    } catch (_) {
      return -1;
    }
  }

  /// Never throws; when unknown it reports "online, Wi-Fi" (old behavior).
  static Future<NetworkStatus> status() async {
    if (!Platform.isAndroid) return NetworkStatus.unknown;
    try {
      final m = await _channel
          .invokeMapMethod<String, bool>('status')
          .timeout(const Duration(seconds: 2));
      if (m == null) return NetworkStatus.unknown;
      return NetworkStatus(
        connected: m['connected'] ?? true,
        metered: m['metered'] ?? false,
      );
    } catch (_) {
      return NetworkStatus.unknown;
    }
  }
}
