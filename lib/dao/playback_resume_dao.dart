import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../dto/track_dto.dart';

/// v1.0.16 · Última sesión de reproducción guardada en disco: cola, canción
/// actual, segundo exacto, aleatorio / repetir, ∞ y modo radio (DJ).
///
/// La cola vivía solo en memoria: cuando Android cerraba la app (al
/// deslizarla fuera de recientes o tras un rato sin usarla), al volver a
/// abrirla el reproductor estaba vacío y había que elegir una canción.
class PlaybackResumeSnapshot {
  final String profileId;
  final List<TrackDto> queue;
  final int index;
  final int positionMs;
  final bool shuffle;
  final String repeat;
  final bool autoplayRadio;
  final bool radioMode;
  final List<String> pinned;
  final DateTime savedAt;

  const PlaybackResumeSnapshot({
    required this.profileId,
    required this.queue,
    required this.index,
    required this.positionMs,
    required this.shuffle,
    required this.repeat,
    required this.autoplayRadio,
    required this.radioMode,
    required this.pinned,
    required this.savedAt,
  });

  Map<String, dynamic> toJson() => {
    'v': 1,
    'profile': profileId,
    'index': index,
    'positionMs': positionMs,
    'shuffle': shuffle,
    'repeat': repeat,
    'autoplay': autoplayRadio,
    'radio': radioMode,
    'pinned': pinned,
    'savedAt': savedAt.toIso8601String(),
    'queue': [for (final t in queue) t.toJson()],
  };

  /// Null si el contenido no sirve (vacío, dañado).
  static PlaybackResumeSnapshot? fromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final list = raw['queue'];
      if (list is! List) return null;
      final queue = <TrackDto>[];
      for (final e in list) {
        if (e is! Map) continue;
        final t = TrackDto.fromJson(Map<String, dynamic>.from(e));
        if (t.id.isNotEmpty) queue.add(t);
      }
      if (queue.isEmpty) return null;
      var index = (raw['index'] as num?)?.toInt() ?? 0;
      if (index < 0 || index >= queue.length) index = 0;
      final pos = (raw['positionMs'] as num?)?.toInt() ?? 0;
      return PlaybackResumeSnapshot(
        profileId: (raw['profile'] as String?) ?? 'default',
        queue: queue,
        index: index,
        positionMs: pos < 0 ? 0 : pos,
        shuffle: raw['shuffle'] == true,
        repeat: (raw['repeat'] as String?) ?? 'off',
        autoplayRadio: raw['autoplay'] != false,
        radioMode: raw['radio'] == true,
        pinned: [
          for (final p in (raw['pinned'] as List? ?? const []))
            if (p is String) p,
        ],
        savedAt:
            DateTime.tryParse((raw['savedAt'] as String?) ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
    } catch (_) {
      return null;
    }
  }

  static String encode(PlaybackResumeSnapshot s) => jsonEncode(s.toJson());

  static PlaybackResumeSnapshot? decode(String text) {
    try {
      return fromJson(jsonDecode(text));
    } catch (_) {
      return null;
    }
  }
}

class PlaybackResumeDao {
  static const String fileName = 'pulso_resume.json';

  /// Solo para pruebas.
  static Directory? overrideDir;

  static Future<File> _file() async {
    final dir = overrideDir ?? await getApplicationDocumentsDirectory();
    return File('${dir.path}/$fileName');
  }

  /// Perfil activo guardado en `ytm_profiles/profiles.json` (sin cargarlo).
  static Future<String> activeProfileId() async {
    try {
      final dir = overrideDir ?? await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/ytm_profiles/profiles.json');
      if (!await f.exists()) return 'default';
      final raw = jsonDecode(await f.readAsString());
      if (raw is Map && raw['activeProfileId'] is String) {
        return raw['activeProfileId'] as String;
      }
    } catch (_) {}
    return 'default';
  }

  static Future<PlaybackResumeSnapshot?> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      return PlaybackResumeSnapshot.decode(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  static Future<void> _chain = Future.value();

  /// Escribe en orden (una escritura a la vez) y de forma atómica
  /// (archivo temporal + renombrar), para no dejar un archivo a medias si
  /// Android mata el proceso justo al guardar.
  static Future<void> save(PlaybackResumeSnapshot s) {
    final text = PlaybackResumeSnapshot.encode(s);
    final next = _chain.then((_) async {
      try {
        final f = await _file();
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(text, flush: true);
        await tmp.rename(f.path);
      } catch (_) {}
    });
    _chain = next;
    return next;
  }

  static Future<void> clear() {
    final next = _chain.then((_) async {
      try {
        final f = await _file();
        if (await f.exists()) await f.delete();
      } catch (_) {}
    });
    _chain = next;
    return next;
  }
}
