import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// v1.0.11 · Memoria del DJ entre sesiones (antes cada «Empezar DJ» olvidaba
/// todo y abría siempre con la misma canción y la misma lista).
///
/// * [openers]: canciones con las que abrió (las más recientes al final).
/// * [played]: canciones que puso el DJ y cuándo (para penalizar repetirlas).
/// * [startKeys]: con qué tipo de set arrancó cada sesión.
class DjHistory {
  static const int maxOpeners = 20;
  static const int maxPlayed = 400;
  static const int maxStarts = 8;

  /// Últimas aperturas que no se vuelven a usar para abrir.
  static const int avoidOpeners = 12;

  final List<String> openers;
  final Map<String, int> played;
  final List<String> startKeys;

  DjHistory({
    List<String>? openers,
    Map<String, int>? played,
    List<String>? startKeys,
  }) : openers = openers ?? [],
       played = played ?? {},
       startKeys = startKeys ?? [];

  bool isRecentOpener(String id) =>
      openers.reversed.take(avoidOpeners).contains(id);

  /// Cuánto se castiga una canción que el DJ puso hace poco.
  double penalty(String id, DateTime now) {
    final at = played[id];
    if (at == null) return 0;
    final age = now.difference(DateTime.fromMillisecondsSinceEpoch(at));
    if (age < const Duration(hours: 24)) return 5;
    if (age < const Duration(days: 3)) return 3;
    if (age < const Duration(days: 7)) return 1.5;
    return 0;
  }

  void recordOpener(String id) {
    if (id.isEmpty) return;
    openers.remove(id);
    openers.add(id);
    if (openers.length > maxOpeners) {
      openers.removeRange(0, openers.length - maxOpeners);
    }
  }

  void recordPlayed(String id, DateTime now) {
    if (id.isEmpty) return;
    played.remove(id);
    played[id] = now.millisecondsSinceEpoch;
    if (played.length > maxPlayed) {
      final keys = played.keys.take(played.length - maxPlayed).toList();
      for (final k in keys) {
        played.remove(k);
      }
    }
  }

  void recordStart(String key) {
    startKeys.add(key);
    if (startKeys.length > maxStarts) {
      startKeys.removeRange(0, startKeys.length - maxStarts);
    }
  }

  String? get lastStart => startKeys.isEmpty ? null : startKeys.last;

  Map<String, dynamic> toJson() => {
    'openers': openers,
    'played': played,
    'starts': startKeys,
  };

  static DjHistory decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return DjHistory();
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return DjHistory();
      final o = m['openers'];
      final p = m['played'];
      final st = m['starts'];
      return DjHistory(
        openers: [
          if (o is List)
            for (final x in o)
              if (x is String) x,
        ],
        played: {
          if (p is Map)
            for (final e in p.entries)
              if (e.key is String && e.value is num)
                e.key as String: (e.value as num).toInt(),
        },
        startKeys: [
          if (st is List)
            for (final x in st)
              if (x is String) x,
        ],
      );
    } catch (_) {
      return DjHistory();
    }
  }

  String encode() => jsonEncode(toJson());
}

class DjHistoryStore {
  DjHistoryStore._();

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/pulso_dj_history.json');
  }

  static Future<DjHistory> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return DjHistory();
      return DjHistory.decode(await f.readAsString());
    } catch (_) {
      return DjHistory();
    }
  }

  static Future<void> save(DjHistory h) async {
    try {
      final f = await _file();
      await f.writeAsString(h.encode(), flush: true);
    } catch (_) {}
  }
}
