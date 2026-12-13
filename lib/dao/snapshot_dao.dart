import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../dto/playlist_dto.dart';
import '../dto/taste_dto.dart';
import 'dj_voice.dart';
import 'playback_settings_dao.dart';
import 'sync_merge.dart';
import 'taste_dao.dart';
import 'taste_signals_dao.dart';

/// Pulso: "foto" portátil de la biblioteca del perfil activo (playlists,
/// Me gusta / No me gusta, historial, estadísticas, gustos y ajustes). La usa
/// el respaldo .json y la cuenta en la nube. NUNCA incluye audio ni las
/// cookies / tokens de Google o Spotify (esas sesiones viven en otros
/// archivos privados que no se leen aquí).
class SnapshotDao {
  SnapshotDao._();

  /// v1.0.14: formato 2 agrega «sections» con fecha (fusión por fecha).
  static const int format = 2;

  /// Secciones con fecha que viajan en la nube / respaldo.
  static const List<String> sectionNames = ['taste_signals', 'taste', 'dj', 'audio'];

  static Future<File> _stampsFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/pulso_sync_stamps.json');

  static Future<SyncStamps> loadStamps(String profileId) async {
    try {
      final f = await _stampsFile();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) return SyncStamps.fromJson(j[profileId]);
      }
    } catch (_) {}
    return SyncStamps();
  }

  static Future<void> saveStamps(String profileId, SyncStamps stamps) async {
    try {
      final f = await _stampsFile();
      Map<String, dynamic> all = {};
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) all = Map<String, dynamic>.from(j);
      }
      all[profileId] = stamps.toJson();
      await f.writeAsString(jsonEncode(all), flush: true);
    } catch (_) {}
  }

  /// Datos actuales de cada sección (perfil activo).
  static Future<Map<String, Object?>> localSections() async {
    final s = PulsoServices.I;
    Object? dj;
    Object? taste;
    try {
      final f = await DjPrefs.file();
      if (await f.exists()) dj = jsonDecode(await f.readAsString());
    } catch (_) {}
    try {
      taste = (await TasteDao.load(s.profiles.activeProfileId))?.toJson();
    } catch (_) {}
    return {
      'taste_signals': TasteSignals.I.toJson(),
      'taste': taste,
      'dj': dj,
      'audio': s.player.equalizer.toJson(),
    };
  }

  static Future<void> _applySection(String name, Object? data) async {
    if (data is! Map) return;
    final s = PulsoServices.I;
    final m = Map<String, dynamic>.from(data);
    switch (name) {
      case 'taste_signals':
        await TasteSignals.I.restoreFrom(m);
      case 'taste':
        await TasteDao.save(s.profiles.activeProfileId, TasteProfileDto.fromJson(m));
      case 'dj':
        await (await DjPrefs.file()).writeAsString(jsonEncode(m), flush: true);
      case 'audio':
        final dir = await getApplicationDocumentsDirectory();
        await File('${dir.path}/apolo_equalizer.json').writeAsString(jsonEncode(m), flush: true);
        await s.player.equalizer.reload();
    }
  }

  /// Fusiona las secciones con fecha de [remote] con las locales.
  /// Devuelve cuántas secciones cambiaron en el teléfono.
  static Future<int> mergeSections(Map<String, dynamic> remote, {bool replace = false}) async {
    final s = PulsoServices.I;
    final pid = s.profiles.activeProfileId;
    final stamps = await loadStamps(pid);
    final local = await localSections();
    var changed = 0;
    for (final name in sectionNames) {
      final rEnv = remote[name] is Map ? Map<String, dynamic>.from(remote[name] as Map) : null;
      if (rEnv == null) continue;
      final lStamp = stamps.touch(name, local[name]);
      final lEnv = local[name] == null ? null : SyncMerge.envelope(local[name], lStamp.at);
      final (data, winner) = replace
          ? (rEnv['data'], SyncWinner.remote)
          : SyncMerge.section(name, lEnv, rEnv);
      if (winner == SyncWinner.local) continue;
      if (SyncStamps.hashOf(data) == lStamp.hash) continue;
      await _applySection(name, data);
      changed++;
      final at = winner == SyncWinner.remote
          ? (SyncMerge.atOf(rEnv) ?? DateTime.now())
          : DateTime.now();
      stamps.adopt(name, data, at);
    }
    await saveStamps(pid, stamps);
    return changed;
  }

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
    final stamps = await loadStamps(profile.id);
    final sections = <String, dynamic>{};
    try {
      final local = await localSections();
      for (final e in local.entries) {
        if (e.value == null) continue;
        sections[e.key] = SyncMerge.envelope(e.value, stamps.touch(e.key, e.value).at);
      }
      await saveStamps(profile.id, stamps);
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
      'sections': sections,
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
        var incoming = Map<String, dynamic>.from(m);
        final mine = local[incoming['id']];
        if (!replace && mine != null) {
          // v1.0.14: fusión por fecha (nombre del más reciente, canciones unidas).
          incoming = SyncMerge.playlists([mine.toJson()], [incoming]).first;
        }
        pls.add(LocalPlaylistDto.fromJson(incoming));
      } catch (_) {}
    }
    final nPl = await s.playlists.mergeImported(pls);
    final nHist = await s.history.restoreEntries(j['history'] as List? ?? const []);
    if (j['stats'] is Map) await s.stats.restoreFrom(Map<String, dynamic>.from(j['stats'] as Map));
    final sections = j['sections'];
    final hasSections = sections is Map && sections.isNotEmpty;
    if (hasSections) {
      // v1.0.14: gustos, Me gusta, «No encaja aquí», DJ y audio por fecha.
      await mergeSections(Map<String, dynamic>.from(sections), replace: replace);
    }
    if (!hasSections && j['taste_signals'] is Map) {
      await TasteSignals.I.restoreFrom(Map<String, dynamic>.from(j['taste_signals'] as Map));
    }
    if (!hasSections && j['taste'] is Map && (replace || await TasteDao.load(s.profiles.activeProfileId) == null)) {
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
