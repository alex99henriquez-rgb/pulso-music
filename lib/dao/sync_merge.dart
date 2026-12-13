import 'dart:convert';

import 'package:crypto/crypto.dart';

/// v1.0.14 · Sello de una sección sincronizable: cuándo cambió por última
/// vez en este teléfono (se detecta por huella del contenido, sin tocar cada
/// pantalla que la modifica).
class SyncStamp {
  final String hash;
  final DateTime at;
  const SyncStamp(this.hash, this.at);

  Map<String, dynamic> toJson() => {
    'hash': hash,
    'at': at.toUtc().toIso8601String(),
  };

  static SyncStamp? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse(j['at'] as String? ?? '');
    final h = j['hash'] as String?;
    if (at == null || h == null) return null;
    return SyncStamp(h, at);
  }
}

/// Sellos por sección (uno por perfil).
class SyncStamps {
  final Map<String, SyncStamp> _m = {};

  SyncStamps();

  /// Huella estable (claves ordenadas) del contenido.
  static String hashOf(Object? data) =>
      sha1.convert(utf8.encode(jsonEncode(_canonical(data)))).toString();

  static Object? _canonical(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => k.toString()).toList()..sort();
      return {for (final k in keys) k: _canonical(v[k])};
    }
    if (v is List) return v.map(_canonical).toList();
    return v;
  }

  SyncStamp? operator [](String section) => _m[section];

  /// Si el contenido cambió desde el último sello, lo sella con [now].
  /// Devuelve el sello vigente.
  SyncStamp touch(String section, Object? data, {DateTime? now}) {
    final h = hashOf(data);
    final cur = _m[section];
    if (cur != null && cur.hash == h) return cur;
    final s = SyncStamp(h, (now ?? DateTime.now()).toUtc());
    _m[section] = s;
    return s;
  }

  /// Registra que [data] llegó de la nube con fecha [at].
  void adopt(String section, Object? data, DateTime at) =>
      _m[section] = SyncStamp(hashOf(data), at.toUtc());

  Map<String, dynamic> toJson() => {
    for (final e in _m.entries) e.key: e.value.toJson(),
  };

  static SyncStamps fromJson(Object? j) {
    final s = SyncStamps();
    if (j is Map) {
      j.forEach((k, v) {
        final st = SyncStamp.fromJson(v);
        if (k is String && st != null) s._m[k] = st;
      });
    }
    return s;
  }
}

/// Resultado de fusionar una sección.
enum SyncWinner { local, remote, merged }

/// v1.0.14 · Fusión por fecha sin perder datos.
class SyncMerge {
  SyncMerge._();

  /// Secciones que se fusionan en profundidad (datos del usuario). El resto
  /// (ajustes) se toma entero de la versión más nueva.
  static const Set<String> dataSections = {'taste_signals', 'taste'};

  /// Sobre de sección: {'at': iso, 'data': ...}.
  static Map<String, dynamic> envelope(Object? data, DateTime at) => {
    'at': at.toUtc().toIso8601String(),
    'data': data,
  };

  static DateTime? atOf(Object? env) =>
      env is Map ? DateTime.tryParse(env['at'] as String? ?? '') : null;

  /// Une [newer] con [older]: mapas por clave (recursivo), listas sin
  /// repetir (primero lo de [newer]) y en valores simples gana [newer].
  static Object? deepMerge(Object? newer, Object? older) {
    if (newer == null) return older;
    if (older == null) return newer;
    if (newer is Map && older is Map) {
      final out = <String, dynamic>{};
      for (final e in older.entries) {
        out[e.key.toString()] = e.value;
      }
      for (final e in newer.entries) {
        final k = e.key.toString();
        out[k] = out.containsKey(k) ? deepMerge(e.value, out[k]) : e.value;
      }
      return out;
    }
    if (newer is List && older is List) {
      final seen = <String>{};
      final out = <dynamic>[];
      for (final v in [...newer, ...older]) {
        final key = v is Map && v['id'] != null
            ? 'id:${v['id']}'
            : jsonEncode(v);
        if (seen.add(key)) out.add(v);
      }
      return out;
    }
    return newer;
  }

  /// Me gusta / No me gusta: tras unir, lo que la versión nueva marcó en un
  /// lado se quita del otro (la decisión más reciente manda).
  static Map<String, dynamic> fixLikeConflicts(
    Map<String, dynamic> merged,
    Map<String, dynamic> newer,
  ) {
    Map<String, dynamic> m(Object? v) =>
        v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    final liked = m(merged['liked']), disliked = m(merged['disliked']);
    final nLiked = m(newer['liked']).keys.toSet(),
        nDisliked = m(newer['disliked']).keys.toSet();
    for (final id in nLiked) {
      disliked.remove(id);
    }
    for (final id in nDisliked) {
      liked.remove(id);
    }
    // Conflicto sin decisión nueva: queda como Me gusta (no se pierde).
    for (final id in liked.keys) {
      disliked.remove(id);
    }
    return {...merged, 'liked': liked, 'disliked': disliked};
  }

  /// Fusiona una sección. Empate o sin fecha remota → gana lo local.
  static (Object?, SyncWinner) section(
    String name,
    Map<String, dynamic>? local,
    Map<String, dynamic>? remote,
  ) {
    final lAt = atOf(local), rAt = atOf(remote);
    final lData = local?['data'], rData = remote?['data'];
    if (rData == null || rAt == null) return (lData, SyncWinner.local);
    if (lData == null || lAt == null) return (rData, SyncWinner.remote);
    final remoteNewer = rAt.isAfter(lAt);
    if (!dataSections.contains(name)) {
      return remoteNewer
          ? (rData, SyncWinner.remote)
          : (lData, SyncWinner.local);
    }
    final newer = remoteNewer ? rData : lData;
    final older = remoteNewer ? lData : rData;
    var merged = deepMerge(newer, older);
    if (name == 'taste_signals' && merged is Map && newer is Map) {
      merged = fixLikeConflicts(
        Map<String, dynamic>.from(merged),
        Map<String, dynamic>.from(newer),
      );
    }
    return (merged, SyncWinner.merged);
  }

  /// Playlists por id: canciones unidas sin repetir; nombre y portada de la
  /// versión con updatedAt más reciente. Nada se borra.
  static List<Map<String, dynamic>> playlists(
    List<dynamic> local,
    List<dynamic> remote,
  ) {
    final out = <String, Map<String, dynamic>>{};
    final order = <String>[];
    void add(Map<String, dynamic> p) {
      final id = p['id']?.toString() ?? '';
      if (id.isEmpty) return;
      final cur = out[id];
      if (cur == null) {
        out[id] = p;
        order.add(id);
        return;
      }
      final cAt =
          DateTime.tryParse(cur['updatedAt'] as String? ?? '') ??
          DateTime(2000);
      final pAt =
          DateTime.tryParse(p['updatedAt'] as String? ?? '') ?? DateTime(2000);
      final newer = pAt.isAfter(cAt) ? p : cur;
      final older = identical(newer, p) ? cur : p;
      out[id] = {
        ...older,
        ...newer,
        'tracks': deepMerge(
          newer['tracks'] ?? const [],
          older['tracks'] ?? const [],
        ),
      };
    }

    for (final p in [...local, ...remote]) {
      if (p is Map) add(Map<String, dynamic>.from(p));
    }
    return [for (final id in order) out[id]!];
  }
}
