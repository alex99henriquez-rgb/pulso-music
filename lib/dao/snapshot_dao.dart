import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../dto/playlist_dto.dart';
import '../dto/taste_dto.dart';
import 'playback_settings_dao.dart';
import 'taste_dao.dart';
import 'taste_signals_dao.dart';

/// Pulso: "foto" portátil de la biblioteca del perfil activo (playlists,
/// Me gusta / No me gusta, historial, estadísticas, gustos y ajustes). La usa
/// el respaldo .json y la cuenta en la nube. NUNCA incluye audio ni las
/// cookies / tokens de Google o Spotify (esas sesiones viven en otros
/// archivos privados que no se leen aquí).
class SnapshotDao {
  SnapshotDao._();

  static const int format = 1;

  static Future<Map<String, dynamic>> build() async {
    final s = PulsoServices.I;
    final profile = s.profiles.activeProfile;
    final settings = await PlaybackSettingsDao.load();
    Map<String, dynamic>? eq;
    Map<String, dynamic>? taste;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/apolo_equalizer.json');
      if (await f.exists()) eq = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      taste = (await TasteDao.load(profile.id))?.toJson();
    } catch (_) {}
    return {
      'app': PulsoBrand.appName,
      'format': format,
      'created': DateTime.now().toIso8601String(),
      'profile': {'id': profile.id, 'name': profile.name},
      'playlists': s.playlists.playlists.map((p) => p.toJson()).toList(),
      'history': s.history.entries.map((e) => e.toJson()).toList(),
      'stats': s.stats.toJson(),
      'taste_signals': TasteSignals.I.toJson(),
      'taste': ?taste,
      'settings': {
        'playback': settings.toJson(),
        'equalizer': ?eq,
      },
    };
  }

  static bool isSnapshot(Object? j) =>
      j is Map && j['app'] == PulsoBrand.appName && j['playlists'] is List;

  /// Une dos listas de canciones (json) sin repetir: primero [a], luego lo
  /// nuevo de [b].
  static List<dynamic> unionTracks(List<dynamic> a, List<dynamic> b) {
    final seen = <String>{};
    final out = <dynamic>[];
    for (final t in [...a, ...b]) {
      final id = t is Map ? (t['id'] ?? t['videoId'])?.toString() : null;
      if (id == null || seen.add(id)) out.add(t);
    }
    return out;
  }

  /// Restaura [j]. Con [replace] = false (fusión inteligente) las playlists
  /// con el mismo id juntan sus canciones sin duplicados y el historial se
  /// combina; con [replace] = true la versión de la nube gana en playlists,
  /// gustos y ajustes. Nunca se borran playlists ni archivos locales.
  /// Devuelve (playlists, canciones del historial).
  static Future<(int, int)> restore(Map<String, dynamic> j, {bool replace = false}) async {
    final s = PulsoServices.I;
    final local = {for (final p in s.playlists.playlists) p.id: p};
    final pls = <LocalPlaylistDto>[];
    for (final m in (j['playlists'] as List? ?? const []).whereType<Map>()) {
      try {
        final incoming = Map<String, dynamic>.from(m);
        final mine = local[incoming['id']];
        if (!replace && mine != null) {
          final mj = mine.toJson();
          incoming['tracks'] = unionTracks(mj['tracks'] as List, incoming['tracks'] as List? ?? const []);
          incoming['name'] = mj['name'];
        }
        pls.add(LocalPlaylistDto.fromJson(incoming));
      } catch (_) {}
    }
    final nPl = await s.playlists.mergeImported(pls);
    final nHist = await s.history.restoreEntries(j['history'] as List? ?? const []);
    if (j['stats'] is Map) await s.stats.restoreFrom(Map<String, dynamic>.from(j['stats'] as Map));
    if (j['taste_signals'] is Map) {
      await TasteSignals.I.restoreFrom(Map<String, dynamic>.from(j['taste_signals'] as Map));
    }
    if (j['taste'] is Map && (replace || await TasteDao.load(s.profiles.activeProfileId) == null)) {
      await TasteDao.save(
        s.profiles.activeProfileId,
        TasteProfileDto.fromJson(Map<String, dynamic>.from(j['taste'] as Map)),
      );
    }
    final settings = j['settings'];
    if (settings is Map && replace) {
      if (settings['playback'] is Map) {
        await PlaybackSettingsDao.save(
          PlaybackSettings.fromJson(Map<String, dynamic>.from(settings['playback'] as Map)),
        );
        await s.player.reloadSettings();
      }
      if (settings['equalizer'] is Map) {
        final dir = await getApplicationDocumentsDirectory();
        await File('${dir.path}/apolo_equalizer.json').writeAsString(jsonEncode(settings['equalizer']));
      }
    }
    return (nPl, nHist);
  }
}
