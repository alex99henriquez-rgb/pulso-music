import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Shared-storage ("All files access") permission so downloaded music and the
/// local DB / configuration backup live in public folders that survive app
/// uninstalls and reinstalls.
///
/// App startup ([waitUntilResolved]) is gated until the UI has asked the user
/// once ([markResolved]); this way the backup restore always runs *after*
/// access was granted and can read the files a previous install left behind.
class StorageAccessDao {
  static const MethodChannel _channel = MethodChannel('apolo/storage');
  static final Completer<void> _resolved = Completer<void>();

  static Future<bool> hasAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('hasAccess') ?? false;
    } catch (_) {
      return false;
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

  static void markResolved() {
    if (!_resolved.isCompleted) _resolved.complete();
  }

  /// Completes once the UI asked for access (granted or not). RootShell always
  /// resolves it (in a `finally`) as its very first post-frame step.
  static Future<void> waitUntilResolved() => _resolved.future;
}
