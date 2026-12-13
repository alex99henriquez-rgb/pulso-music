import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app/app_version.dart';
import '../app/apple_music_theme.dart';
import '../app/pulso_brand.dart';
import 'backup_dao.dart';
import 'network_dao.dart';
import 'progress_notification_dao.dart';

/// v1.0.12 · Estados de la cápsula de actualización (arriba de la app).
enum UpdateDownloadPhase {
  /// Hay versión nueva pero no se descargó sola (descarga automática
  /// apagada o datos móviles con «Solo Wi-Fi»): toca para actualizar.
  available,
  downloading,

  /// APK descargado y verificado: toca para abrir el instalador.
  ready,
  installing,
  failed,
}

/// State of an update, shown as a pill at the top of the app
/// (see UpdateProgressPill) and in the notification shade.
class UpdateDownloadState {
  final AppUpdateInfo info;
  final UpdateDownloadPhase phase;
  final double progress;
  final File? apk;

  const UpdateDownloadState(
    this.info,
    this.phase, [
    this.progress = 0,
    this.apk,
  ]);
}

class AppUpdateInfo {
  final String version;
  final int versionCode;
  final String releaseNotes;
  final String downloadUrl;

  /// SHA-256 publicado (digest del asset o archivo .sha256); vacío si la
  /// release no trae ninguno (entonces se verifica tamaño y cabecera ZIP).
  final String sha256;
  final int sizeBytes;
  final bool mandatory;

  const AppUpdateInfo({
    required this.version,
    required this.versionCode,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.sha256,
    required this.sizeBytes,
    required this.mandatory,
  });
}

/// v1.0.12 · Lógica pura del actualizador (probada en test/).
class UpdateLogic {
  UpdateLogic._();

  /// [mayor, menor, parche] de «v1.0.12», «1.0.12+23» o «1.0.12-beta».
  static List<int> parseSemver(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    final parts = s.split('-').first.split('+').first.split('.');
    return List<int>.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i].trim()) ?? 0) : 0,
    );
  }

  /// Comparación numérica real (1.0.10 > 1.0.9; nunca alfabética).
  static int compareSemver(String a, String b) {
    final x = parseSemver(a);
    final y = parseSemver(b);
    for (var i = 0; i < 3; i++) {
      if (x[i] != y[i]) return x[i].compareTo(y[i]);
    }
    return 0;
  }

  /// ¿La release es más nueva que lo instalado? Manda el versionCode cuando
  /// ambos lo tienen; si no, la versión semántica.
  static bool isNewer({
    required String remoteVersion,
    required int remoteCode,
    required String installedVersion,
    required int installedCode,
  }) {
    if (remoteCode > 0 && installedCode > 0) {
      return remoteCode > installedCode;
    }
    return compareSemver(remoteVersion, installedVersion) > 0;
  }

  static String _name(Map a) => (a['name'] as String? ?? '').trim();
  static String _url(Map a) =>
      (a['browser_download_url'] as String? ?? '').trim();

  /// El APK correcto de la release: termina en «.apk» (no «.apk.sha256»),
  /// tiene URL; se prefiere el que se llama «Pulso-Music…».
  static Map? pickApkAsset(List assets) {
    final apks = [
      for (final a in assets.whereType<Map>())
        if (_name(a).toLowerCase().endsWith('.apk') && _url(a).isNotEmpty) a,
    ];
    if (apks.isEmpty) return null;
    return apks.firstWhere(
      (a) => _name(a).toLowerCase().contains('pulso'),
      orElse: () => apks.first,
    );
  }

  /// URL del .sha256 que corresponde a [apkName] (o el único publicado).
  static String? shaAssetUrl(List assets, String apkName) {
    final shas = [
      for (final a in assets.whereType<Map>())
        if (_name(a).toLowerCase().endsWith('.sha256') && _url(a).isNotEmpty) a,
    ];
    if (shas.isEmpty) return null;
    final exact = shas.where(
      (a) => _name(a).toLowerCase() == '${apkName.toLowerCase()}.sha256',
    );
    return _url(exact.isNotEmpty ? exact.first : shas.first);
  }

  /// SHA-256 del campo «digest» que GitHub agrega a cada asset.
  static String digestOf(Map apk) {
    final d = (apk['digest'] as String? ?? '').trim().toLowerCase();
    return d.startsWith('sha256:') && d.length == 71 ? d.substring(7) : '';
  }

  /// Primer token de un archivo «.sha256» («<hash>  archivo.apk»).
  static String parseShaFile(String body) {
    final t = body.trim().split(RegExp(r'\s+')).first.toLowerCase();
    return RegExp(r'^[0-9a-f]{64}$').hasMatch(t) ? t : '';
  }

  static int versionCodeFromNotes(String notes) =>
      int.tryParse(
        RegExp(r'versionCode:?\s*\**\s*(\d+)').firstMatch(notes)?.group(1) ??
            '',
      ) ??
      0;

  /// Lee la release de GitHub: null si no aplica (borrador, sin APK, no es
  /// más nueva). Devuelve la info sin SHA si hay que bajar el .sha256.
  static ({AppUpdateInfo info, String? shaUrl})? parseRelease(
    Map<String, dynamic> data, {
    required String installedVersion,
    required int installedCode,
  }) {
    if (data['draft'] == true || data['prerelease'] == true) return null;
    final tag = (data['tag_name'] as String? ?? '').trim();
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    final assets = (data['assets'] as List? ?? const []);
    final apk = pickApkAsset(assets);
    if (version.isEmpty || apk == null) return null;
    final notes = (data['body'] as String? ?? '').trim();
    final code = versionCodeFromNotes(notes);
    if (!isNewer(
      remoteVersion: version,
      remoteCode: code,
      installedVersion: installedVersion,
      installedCode: installedCode,
    )) {
      return null;
    }
    final sha = digestOf(apk);
    return (
      info: AppUpdateInfo(
        version: version,
        versionCode: code,
        releaseNotes: notes
            .replaceAll(RegExp(r'versionCode:?\s*\**\s*\d+\**'), '')
            .trim(),
        downloadUrl: _url(apk),
        sha256: sha,
        sizeBytes: (apk['size'] as num?)?.toInt() ?? 0,
        mandatory: notes.contains('[obligatoria]'),
      ),
      shaUrl: sha.isEmpty ? shaAssetUrl(assets, _name(apk)) : null,
    );
  }

  static final RegExp _fileVersion = RegExp(r'(\d+\.\d+\.\d+)\.apk(\.part)?$');

  /// Descargas que sobran: APKs de versiones ya instaladas (o más viejas),
  /// de otra versión distinta a [keepVersion], o sin versión reconocible.
  static List<File> staleDownloads(
    List<File> files, {
    required String installedVersion,
    String? keepVersion,
  }) {
    final out = <File>[];
    for (final f in files) {
      final name = f.uri.pathSegments.isEmpty
          ? f.path
          : f.uri.pathSegments.last;
      if (!name.contains('.apk')) continue;
      final m = _fileVersion.firstMatch(name);
      if (m == null) {
        out.add(f);
        continue;
      }
      final v = m.group(1)!;
      if (compareSemver(v, installedVersion) <= 0) {
        out.add(f);
      } else if (keepVersion != null && compareSemver(v, keepVersion) != 0) {
        out.add(f);
      }
    }
    return out;
  }

  /// ¿Se descarga sola ahora? (preferencias + tipo de red).
  static bool shouldAutoDownload({
    required bool autoDownload,
    required bool wifiOnly,
    required bool connected,
    required bool metered,
    bool mandatory = false,
  }) {
    if (!connected) return false;
    if (mandatory) return true;
    if (!autoDownload) return false;
    return !(wifiOnly && metered);
  }
}

/// v1.0.12 · Preferencias del actualizador (por defecto: descargar sola,
/// solo con Wi-Fi).
class UpdatePrefs {
  final bool autoDownload;
  final bool wifiOnly;
  const UpdatePrefs({this.autoDownload = true, this.wifiOnly = true});

  static const String _fileName = 'pulso_update_prefs.json';
  static UpdatePrefs current = const UpdatePrefs();

  static Future<File> _file() async =>
      File('${(await getApplicationDocumentsDirectory()).path}/$_fileName');

  static Future<UpdatePrefs> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) {
          current = UpdatePrefs(
            autoDownload: j['autoDownload'] != false,
            wifiOnly: j['wifiOnly'] != false,
          );
        }
      }
    } catch (_) {}
    return current;
  }

  static Future<void> save(UpdatePrefs p) async {
    current = p;
    try {
      await (await _file()).writeAsString(
        jsonEncode({'autoDownload': p.autoDownload, 'wifiOnly': p.wifiOnly}),
        flush: true,
      );
    } catch (_) {}
  }
}

/// Self-update from GitHub Releases (alex99henriquez-rgb/pulso-music).
///
/// v1.0.12:
///  1. La versión instalada se lee SIEMPRE de Android (PackageInfo) por el
///     canal «apolo/updater», que ahora existe también en el motor sin
///     pantalla de Android Auto. Si por algo no responde, se usa la versión
///     con la que se compiló la app ([kPulsoVersion]) — nunca «1.0.0».
///  2. Al abrir la app (y cada 6 h) se revisa la última release; si es más
///     nueva se descarga sola (Wi-Fi por defecto) a la caché interna de la
///     app y se verifica (SHA-256 / tamaño).
///  3. Lista: la cápsula dice «Toca para instalar» y abre el instalador del
///     sistema (PackageInstaller). Si Pulso ya es quien instaló la versión
///     actual y tiene «Instalar apps desconocidas», Android 12+ puede
///     instalar sin preguntar al pasar la app a segundo plano.
///  4. Al arrancar la versión nueva se borran los APK viejos de la caché.
class UpdateDao {
  static const String latestEndpoint = PulsoBrand.latestReleaseApi;
  static const MethodChannel _channel = MethodChannel('apolo/updater');
  static const String _permissionAskedName =
      'apolo_update_permission_asked.flag';

  static String _currentVersion = kPulsoVersion;
  static int _currentVersionCode = kPulsoVersionCode;
  static bool _versionLoaded = false;

  static String get currentVersion => _currentVersion;
  static int get currentVersionCode => _currentVersionCode;

  /// Para pruebas.
  @visibleForTesting
  static void debugSetInstalled(String version, int code) {
    _currentVersion = version;
    _currentVersionCode = code;
    _versionLoaded = true;
  }

  /// "Manufacturer Model" on Android (null elsewhere or before loading).
  static String? deviceModel;

  /// v1.0.12: solo se da por cargada cuando Android respondió (antes un
  /// fallo — p. ej. el motor de Android Auto sin el canal — dejaba «1.0.0»
  /// fijo hasta cerrar la app).
  static Future<void> loadInstalledVersion() async {
    if (_versionLoaded || !Platform.isAndroid) return;
    try {
      final info = await _channel
          .invokeMapMethod<String, dynamic>('versionInfo')
          .timeout(const Duration(seconds: 3));
      if (info == null) return;
      final name = (info['versionName'] as String?)?.trim();
      final code = (info['versionCode'] as num?)?.toInt() ?? 0;
      if (name != null && name.isNotEmpty) _currentVersion = name;
      if (code > 0) _currentVersionCode = code;
      deviceModel = (info['model'] as String?)?.trim();
      _versionLoaded = true;
    } catch (_) {}
  }

  /// Lee la última versión publicada en GitHub Releases.
  static Future<AppUpdateInfo?> checkForUpdate({
    http.Client? client,
    bool? isAndroid,
  }) async {
    if (!(isAndroid ?? Platform.isAndroid)) return null;
    if (isAndroid == null) await loadInstalledVersion();
    final httpClient = client ?? http.Client();
    try {
      final resp = await httpClient
          .get(
            Uri.parse(latestEndpoint),
            headers: {
              'User-Agent': 'Pulso-Music/$_currentVersion',
              'Accept': 'application/vnd.github+json',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final parsed = UpdateLogic.parseRelease(
        data,
        installedVersion: _currentVersion,
        installedCode: _currentVersionCode,
      );
      if (parsed == null) return null;
      var info = parsed.info;
      final shaUrl = parsed.shaUrl;
      if (info.sha256.isEmpty && shaUrl != null) {
        try {
          final r = await httpClient
              .get(Uri.parse(shaUrl))
              .timeout(const Duration(seconds: 12));
          if (r.statusCode == 200) {
            final sha = UpdateLogic.parseShaFile(r.body);
            if (sha.isNotEmpty) {
              info = AppUpdateInfo(
                version: info.version,
                versionCode: info.versionCode,
                releaseNotes: info.releaseNotes,
                downloadUrl: info.downloadUrl,
                sha256: sha,
                sizeBytes: info.sizeBytes,
                mandatory: info.mandatory,
              );
            }
          }
        } catch (_) {}
      }
      return info;
    } catch (_) {
      return null;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  // ------------------------------------------------------------ descargas

  /// Caché interna de la app: no necesita ningún permiso de almacenamiento.
  static Future<Directory> _updatesDir() async {
    final dir = Directory(
      '${(await getTemporaryDirectory()).path}/pulso_updates',
    );
    await dir.create(recursive: true);
    return dir;
  }

  /// Borra APKs que ya no sirven (versiones instaladas o viejas). También
  /// limpia la carpeta que usaban las versiones anteriores.
  static Future<int> cleanupDownloads({String? keepVersion}) async {
    var removed = 0;
    final dirs = <Directory>[];
    try {
      dirs.add(await _updatesDir());
    } catch (_) {}
    try {
      dirs.add(
        Directory('${(await getApplicationSupportDirectory()).path}/updates'),
      );
    } catch (_) {}
    for (final d in dirs) {
      removed += await cleanupDir(
        d,
        installedVersion: _currentVersion,
        keepVersion: keepVersion,
      );
    }
    return removed;
  }

  @visibleForTesting
  static Future<int> cleanupDir(
    Directory dir, {
    required String installedVersion,
    String? keepVersion,
  }) async {
    if (!await dir.exists()) return 0;
    final files = [
      await for (final f in dir.list())
        if (f is File) f,
    ];
    var n = 0;
    for (final f in UpdateLogic.staleDownloads(
      files,
      installedVersion: installedVersion,
      keepVersion: keepVersion,
    )) {
      try {
        await f.delete();
        n++;
      } catch (_) {}
    }
    return n;
  }

  static Future<File?>? _inFlight;
  static String? _inFlightVersion;
  static final List<void Function(double)> _progressListeners = [];

  /// Downloads (or reuses an already verified download of) the update APK.
  static Future<File?> downloadUpdate(
    AppUpdateInfo info, {
    void Function(double progress)? onProgress,
  }) {
    if (onProgress != null) _progressListeners.add(onProgress);
    final running = _inFlight;
    if (running != null && _inFlightVersion == info.version) return running;
    _inFlightVersion = info.version;
    return _inFlight =
        _downloadUpdate(info, (p) {
          for (final l in List.of(_progressListeners)) {
            l(p);
          }
        }).whenComplete(() {
          _inFlight = null;
          _inFlightVersion = null;
          _progressListeners.clear();
        });
  }

  /// ¿El archivo descargado es el APK publicado? SHA-256 si existe; si no,
  /// tamaño exacto y cabecera ZIP («PK»).
  @visibleForTesting
  static Future<bool> verifyApk(File f, AppUpdateInfo info) async {
    try {
      if (!await f.exists()) return false;
      final len = await f.length();
      if (len < 1024) return false;
      if (info.sizeBytes > 0 && len != info.sizeBytes) return false;
      if (info.sha256.length == 64) return await _sha256Of(f) == info.sha256;
      final raf = await f.open();
      try {
        final head = await raf.read(2);
        return head.length == 2 && head[0] == 0x50 && head[1] == 0x4B;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  static Future<File?> _downloadUpdate(
    AppUpdateInfo info,
    void Function(double progress) onProgress,
  ) async {
    final dir = await _updatesDir();
    final apk = File('${dir.path}/pulso-music-${info.version}.apk');
    await cleanupDownloads(keepVersion: info.version);

    if (await verifyApk(apk, info)) return apk;

    final part = File('${apk.path}.part');
    final client = http.Client();
    try {
      final resp = await client
          .send(http.Request('GET', Uri.parse(info.downloadUrl)))
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return null;
      final total = resp.contentLength ?? info.sizeBytes;
      var received = 0;
      final sink = part.openWrite();
      try {
        await for (final chunk in resp.stream.timeout(
          const Duration(seconds: 60),
        )) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress(received / total);
        }
      } finally {
        await sink.close();
      }
      if (!await verifyApk(part, info)) {
        try {
          await part.delete();
        } catch (_) {}
        return null; // corrupted or tampered download
      }
      if (await apk.exists()) await apk.delete();
      return await part.rename(apk.path);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  // ----------------------------------------------------------- instalación

  /// Backs up user data and hands the APK to the system installer.
  static Future<bool> install(File apk) async {
    try {
      await BackupDao.backupAll(reason: 'pre_update');
      return await _channel.invokeMethod<bool>('install', {'path': apk.path}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// ¿Pulso tiene «Instalar apps desconocidas»?
  static Future<bool> canInstallSilently() async {
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Explica y abre «Instalar apps desconocidas» si falta; espera a que el
  /// usuario vuelva (hasta 2 min). true si ya se puede instalar.
  static Future<bool> ensureInstallPermission(BuildContext context) async {
    if (!Platform.isAndroid || await canInstallSilently()) return true;
    if (!context.mounted) return false;
    final go = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Permitir actualizaciones'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Pulso se actualiza desde la propia app. Android pide que actives '
            '«Permitir de esta fuente» para Pulso una sola vez. Luego vuelve '
            'y toca «Instalar» en el aviso del sistema.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Ahora no'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Activar',
              style: TextStyle(color: AppleMusicTheme.accent),
            ),
          ),
        ],
      ),
    );
    if (go != true) return false;
    try {
      await _channel.invokeMethod<void>('openInstallSettings');
    } catch (_) {}
    for (var i = 0; i < 120; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (await canInstallSilently()) return true;
    }
    return false;
  }

  /// One-time sheet asking to allow "Install unknown apps" for Pulso.
  static Future<void> maybeAskInstallPermission(BuildContext context) async {
    if (!Platform.isAndroid || await canInstallSilently()) return;
    final flag = File(
      '${(await getApplicationDocumentsDirectory()).path}/$_permissionAskedName',
    );
    if (await flag.exists()) return;
    await flag.writeAsString(DateTime.now().toIso8601String(), flush: true);
    if (!context.mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Actualizaciones automáticas'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Pulso descarga sola cada versión nueva. Para poder instalarla '
            'desde la app, activa "Permitir de esta fuente" en la siguiente '
            'pantalla (solo una vez).',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Ahora no'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              _channel.invokeMethod<void>('openInstallSettings');
            },
            child: const Text(
              'Activar',
              style: TextStyle(color: AppleMusicTheme.accent),
            ),
          ),
        ],
      ),
    );
  }

  /// Estado de la actualización (null cuando no hay nada). Drives the pill.
  static final ValueNotifier<UpdateDownloadState?> download = ValueNotifier(
    null,
  );

  /// Hay una versión nueva que aún no se descargó (toca para actualizar).
  static void announceAvailable(AppUpdateInfo info) {
    final cur = download.value;
    if (cur != null && cur.phase != UpdateDownloadPhase.failed) return;
    download.value = UpdateDownloadState(info, UpdateDownloadPhase.available);
  }

  /// APK listo y verificado: la cápsula ofrece «Toca para instalar».
  static void announceReady(AppUpdateInfo info, File apk) {
    final cur = download.value;
    if (cur != null && cur.phase == UpdateDownloadPhase.installing) return;
    download.value = UpdateDownloadState(
      info,
      UpdateDownloadPhase.ready,
      1,
      apk,
    );
  }

  /// Descarga [info] (cápsula + notificación; la app sigue usable) y la
  /// deja lista para instalar. Con [installWhenReady] abre el instalador.
  static Future<File?> startManualDownload(
    AppUpdateInfo info, {
    bool installWhenReady = true,
  }) async {
    final current = download.value;
    if (current != null &&
        (current.phase == UpdateDownloadPhase.downloading ||
            current.phase == UpdateDownloadPhase.installing)) {
      return null;
    }
    download.value = UpdateDownloadState(info, UpdateDownloadPhase.downloading);
    var lastPct = -1;
    final apk = await downloadUpdate(
      info,
      onProgress: (p) {
        final pct = (p * 100).floor();
        if (pct == lastPct) return; // one update per percent is enough
        lastPct = pct;
        download.value = UpdateDownloadState(
          info,
          UpdateDownloadPhase.downloading,
          p,
        );
        unawaited(
          ProgressNotificationDao.updateProgress(
            title: 'Descargando Pulso v${info.version}',
            text: '$pct %',
            progress: p,
          ),
        );
      },
    );
    await ProgressNotificationDao.updateDone();
    if (apk == null) {
      download.value = UpdateDownloadState(info, UpdateDownloadPhase.failed);
      return null;
    }
    announceReady(info, apk);
    if (installWhenReady) await installReady(info, apk);
    return apk;
  }

  /// Abre el instalador del sistema con el APK ya verificado.
  static Future<bool> installReady(
    AppUpdateInfo info,
    File apk, {
    BuildContext? context,
  }) async {
    if (context != null && context.mounted) {
      final ok = await ensureInstallPermission(context);
      if (!ok) {
        announceReady(info, apk);
        return false;
      }
    }
    download.value = UpdateDownloadState(
      info,
      UpdateDownloadPhase.installing,
      1,
      apk,
    );
    final ok = await install(apk);
    if (!ok) {
      download.value = UpdateDownloadState(info, UpdateDownloadPhase.failed);
      return false;
    }
    // Normalmente la app se reinicia en la versión nueva. Si el usuario
    // canceló el aviso del sistema, vuelve a quedar «lista para instalar».
    unawaited(
      Future<void>.delayed(const Duration(seconds: 60), () {
        if (download.value?.phase == UpdateDownloadPhase.installing) {
          announceReady(info, apk);
        }
      }),
    );
    return true;
  }

  static void dismissDownload() {
    final p = download.value?.phase;
    if (p == UpdateDownloadPhase.failed ||
        p == UpdateDownloadPhase.available ||
        p == UpdateDownloadPhase.ready) {
      download.value = null;
    }
  }

  /// Manual check from About: asks, then downloads in the background.
  static Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info,
  ) async {
    if (!context.mounted) return;
    final go = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('Nueva versión v${info.version}'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Tienes la v$currentVersion.\n\n${info.releaseNotes.isNotEmpty ? info.releaseNotes : 'Hay una actualización con mejoras y correcciones.'}',
            maxLines: 18,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Más tarde'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Actualizar ahora',
              style: TextStyle(color: AppleMusicTheme.accent),
            ),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    if (!await ensureInstallPermission(context)) {
      unawaited(startManualDownload(info, installWhenReady: false));
      return;
    }
    unawaited(startManualDownload(info));
  }

  static Future<String> _sha256Of(File f) async =>
      (await sha256.bind(f.openRead()).first).toString();
}

/// Revisión automática → descarga silenciosa → «Toca para instalar».
/// Solo corre con la app en pantalla (la crea RootShell tras el primer
/// cuadro): nunca bloquea el arranque ni Android Auto.
class AutoUpdater with WidgetsBindingObserver {
  final bool Function() isPlaying;
  final Listenable playerChanges;

  Timer? _timer;
  File? _readyApk;
  AppUpdateInfo? _readyInfo;
  bool _busy = false;
  bool _installing = false;
  bool _inBackground = false;

  AutoUpdater({required this.isPlaying, required this.playerChanges});

  void start() {
    WidgetsBinding.instance.addObserver(this);
    playerChanges.addListener(_maybeInstall);
    unawaited(() async {
      await UpdateDao.loadInstalledVersion();
      await UpdateDao.cleanupDownloads();
      await UpdatePrefs.load();
      // Unos segundos después de abrir: no compite con el arranque.
      await Future<void>.delayed(const Duration(seconds: 8));
      await _checkAndDownload();
    }());
    _timer = Timer.periodic(
      const Duration(hours: 6),
      (_) => _checkAndDownload(),
    );
  }

  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    playerChanges.removeListener(_maybeInstall);
  }

  Future<void> _checkAndDownload() async {
    if (_busy || _readyApk != null) return;
    _busy = true;
    try {
      final info = await UpdateDao.checkForUpdate();
      if (info == null) return;
      final net = await NetworkDao.status();
      final prefs = UpdatePrefs.current;
      if (!UpdateLogic.shouldAutoDownload(
        autoDownload: prefs.autoDownload,
        wifiOnly: prefs.wifiOnly,
        connected: net.connected,
        metered: net.metered,
        mandatory: info.mandatory,
      )) {
        UpdateDao.announceAvailable(info);
        return;
      }
      final apk = await UpdateDao.downloadUpdate(info);
      if (apk == null) {
        UpdateDao.announceAvailable(info);
        return;
      }
      _readyApk = apk;
      _readyInfo = info;
      UpdateDao.announceReady(info, apk);
      _maybeInstall();
    } finally {
      _busy = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inBackground =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (state == AppLifecycleState.resumed) unawaited(_checkAndDownload());
    _maybeInstall();
  }

  /// Instalación sin molestar: con la app en segundo plano, sin música y
  /// con el permiso ya dado (Android 12+ puede instalar sin preguntar). Si
  /// no, queda la cápsula «Toca para instalar».
  void _maybeInstall() {
    final apk = _readyApk;
    final info = _readyInfo;
    if (apk == null || info == null || _installing) return;
    final idle = _inBackground && !isPlaying();
    if (!idle && !info.mandatory) return;
    _installing = true;
    unawaited(() async {
      if (!await UpdateDao.canInstallSilently()) {
        _installing = false;
        return;
      }
      final ok = await UpdateDao.install(apk);
      if (!ok) _installing = false; // retry on the next idle moment
    }());
  }
}
