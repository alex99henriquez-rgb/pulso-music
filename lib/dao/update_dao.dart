import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../app/apple_music_theme.dart';
import 'backup_dao.dart';

class AppUpdateInfo {
  final String version;
  final String releaseNotes;
  final String downloadUrl;
  final String releasePageUrl;

  const AppUpdateInfo({
    required this.version,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.releasePageUrl,
  });
}

/// Checks GitHub Releases (`RicardoSync/Apolo-Music`) for newer APK versions
/// and presents an Apple Music-style update sheet with 1-tap APK download.
class UpdateDao {
  static const String currentVersion = '0.0.3';
  static const String latestReleaseApi =
      'https://api.github.com/repos/RicardoSync/Apolo-Music/releases/latest';
  static const String releasesPageUrl =
      'https://github.com/RicardoSync/Apolo-Music/releases';

  static Future<AppUpdateInfo?> checkForUpdate({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    try {
      final resp = await httpClient.get(
        Uri.parse(latestReleaseApi),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Apolo-Music/$currentVersion',
        },
      ).timeout(const Duration(seconds: 8));

      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final rawTag = (data['tag_name'] as String? ?? '').trim();
      final latestVer = rawTag.startsWith('v') || rawTag.startsWith('V')
          ? rawTag.substring(1)
          : rawTag;

      if (latestVer.isEmpty || !_isNewer(latestVer, currentVersion)) {
        return null;
      }

      String? apkUrl;
      final assets = data['assets'] as List<dynamic>? ?? const [];
      for (final asset in assets) {
        if (asset is Map<String, dynamic>) {
          final name = (asset['name'] as String? ?? '').toLowerCase();
          final url = asset['browser_download_url'] as String?;
          if (name.endsWith('.apk') && url != null && url.isNotEmpty) {
            apkUrl = url;
            break;
          }
        }
      }

      final htmlUrl = (data['html_url'] as String?) ?? releasesPageUrl;
      final notes = (data['body'] as String? ?? '').trim();

      return AppUpdateInfo(
        version: latestVer,
        releaseNotes: notes,
        downloadUrl: apkUrl ?? htmlUrl,
        releasePageUrl: htmlUrl,
      );
    } catch (_) {
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static bool _isNewer(String candidate, String current) {
    final a = _parseSemver(candidate);
    final b = _parseSemver(current);
    for (var i = 0; i < 3; i++) {
      if (a[i] > b[i]) return true;
      if (a[i] < b[i]) return false;
    }
    return false;
  }

  static List<int> _parseSemver(String raw) {
    final clean = raw.split('-').first.split('+').first;
    final parts = clean.split('.');
    return List<int>.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    );
  }

  static Future<void> openDownload(String url) async {
    try {
      // Back up local DB, playlists, download indexes, and config before updating.
      await BackupDao.backupAll(reason: 'pre_update');
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  static Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info,
  ) async {
    if (!context.mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('Nueva versión disponible (v${info.version})'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            info.releaseNotes.isNotEmpty
                ? info.releaseNotes
                : 'Hay una nueva actualización de Apolo Music lista para descargar e instalar.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Más tarde'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              openDownload(info.downloadUrl);
            },
            child: const Text(
              'Descargar APK',
              style: TextStyle(color: AppleMusicTheme.accent),
            ),
          ),
        ],
      ),
    );
  }
}

