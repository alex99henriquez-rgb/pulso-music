import 'dart:io';

import 'package:flutter/services.dart';

/// Pedidos de voz que llegan por el intent `MEDIA_PLAY_FROM_SEARCH`
/// (Asistente de Google, Android Auto, otras apps), vía `MainActivity`.
class VoiceSearchDao {
  VoiceSearchDao._();

  static const MethodChannel _channel = MethodChannel('com.nexodigital.pulsomusic/voice_search');

  /// Un pedido llegó con la app ya abierta (warm start).
  static set onVoiceQuery(void Function(String query, Map<String, dynamic> extras)? handler) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onVoiceQuery' && handler != null) {
        final (q, e) = parseArgs(call.arguments);
        handler(q, e);
        return true;
      }
      return false;
    });
  }

  /// Pedido que abrió la app en frío (se entrega una sola vez).
  static Future<(String, Map<String, dynamic>)?> consumePending() async {
    if (!Platform.isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<Object>('consumePendingVoiceQuery');
      if (r == null) return null;
      return parseArgs(r);
    } catch (_) {
      return null;
    }
  }

  /// `{query, title, artist, album, focus}` → (query, extras).
  static (String, Map<String, dynamic>) parseArgs(Object? args) {
    final m = <String, dynamic>{};
    if (args is Map) {
      for (final e in args.entries) {
        m['${e.key}'] = e.value;
      }
    } else if (args is String) {
      m['query'] = args;
    }
    final q = (m['query'] ?? '').toString();
    return (q, {
      if (m['title'] != null) 'android.intent.extra.title': m['title'],
      if (m['artist'] != null) 'android.intent.extra.artist': m['artist'],
      if (m['album'] != null) 'android.intent.extra.album': m['album'],
      if (m['focus'] != null) 'android.intent.extra.focus': m['focus'],
    });
  }
}
