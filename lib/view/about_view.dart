import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/apple_music_theme.dart';
import '../app/pulso_brand.dart';
import '../controller/download_controller.dart';
import '../controller/play_history_controller.dart';
import '../controller/player_controller.dart';
import '../dao/backup_dao.dart';
import '../dao/update_dao.dart';
import 'backup_json_view.dart';
import 'feedback_view.dart';
import 'olympus_view.dart';

/// "Información" de Pulso Music: versión, actualizaciones (GitHub Releases),
/// respaldo, sugerencias y créditos/licencia GPL-3.0 del proyecto base.
class AboutView extends StatefulWidget {
  /// Para el easter egg oculto (7 toques en el logo).
  final PlayerController? player;
  final PlayHistoryController? history;
  final DownloadController? downloads;
  final String userName;

  const AboutView({
    super.key,
    this.player,
    this.history,
    this.downloads,
    this.userName = '',
  });

  static Future<void> open(
    BuildContext context, {
    PlayerController? player,
    PlayHistoryController? history,
    DownloadController? downloads,
    String userName = '',
  }) {
    return Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => AboutView(
          player: player,
          history: history,
          downloads: downloads,
          userName: userName,
        ),
      ),
    );
  }

  @override
  State<AboutView> createState() => _AboutViewState();
}

class _AboutViewState extends State<AboutView> {
  bool _checkingUpdate = false;
  bool _backingUp = false;
  String? _updateStatus;
  String? _backupStatus;
  UpdatePrefs _updatePrefs = UpdatePrefs.current;

  int _logoTaps = 0;
  DateTime _lastLogoTap = DateTime(2000);
  String? _logoHint;
  static const int _tapsToWake = 7;

  void _onLogoTap() {
    final now = DateTime.now();
    if (now.difference(_lastLogoTap) > const Duration(seconds: 2)) _logoTaps = 0;
    _lastLogoTap = now;
    _logoTaps++;
    HapticFeedback.selectionClick();
    final left = _tapsToWake - _logoTaps;
    if (left <= 0) {
      _logoTaps = 0;
      setState(() => _logoHint = null);
      HapticFeedback.heavyImpact();
      OlympusView.open(
        context,
        player: widget.player,
        history: widget.history,
        downloads: widget.downloads,
        userName: widget.userName,
      );
      return;
    }
    setState(() {
      _logoHint = _logoTaps < 4
          ? null
          : left == 1
              ? 'Un toque más…'
              : 'Estás a $left toques de algo legendario';
    });
  }

  Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _backupNow() async {
    if (_backingUp) return;
    setState(() {
      _backingUp = true;
      _backupStatus = 'Respaldando...';
    });
    final info = await BackupDao.backupAll(reason: 'manual');
    if (!mounted) return;
    setState(() {
      _backingUp = false;
      _backupStatus = info != null
          ? 'Copia guardada en:\n${info.backupPath}\nMúsica: ${info.musicBasePath}'
          : 'No se pudo completar el respaldo';
    });
  }

  @override
  void initState() {
    super.initState();
    UpdatePrefs.load().then((p) {
      if (mounted) setState(() => _updatePrefs = p);
    });
    UpdateDao.loadInstalledVersion().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _saveUpdatePrefs(UpdatePrefs p) async {
    setState(() => _updatePrefs = p);
    await UpdatePrefs.save(p);
  }

  Future<void> _checkUpdates() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateStatus = null;
    });
    final info = await UpdateDao.checkForUpdate();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    if (info != null) {
      await UpdateDao.showUpdateDialog(context, info);
    } else if (Platform.isAndroid) {
      setState(() => _updateStatus = 'Tienes la última versión (v${UpdateDao.currentVersion} · código ${UpdateDao.currentVersionCode})');
    } else {
      setState(() => _updateStatus = 'Versión ${UpdateDao.currentVersion}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = AppleMusicTheme.bg(context);
    final secondary = AppleMusicTheme.labelSecondary(context);
    final tertiary = AppleMusicTheme.labelTertiary(context);

    Widget header(String t) => Text(
          t,
          style: TextStyle(color: secondary, fontSize: 13, fontWeight: FontWeight.w600),
        );

    Widget tile({
      required IconData icon,
      required String title,
      String? subtitle,
      VoidCallback? onTap,
      Widget? trailing,
      Color color = AppleMusicTheme.accent,
    }) =>
        CupertinoListTile(
          leading: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle, maxLines: 3),
          trailing: trailing ?? (onTap == null ? null : const CupertinoListTileChevron()),
          onTap: onTap,
        );

    return CupertinoPageScaffold(
      backgroundColor: bg,
      navigationBar: const CupertinoNavigationBar(middle: Text('Información')),
      child: ListView(
        padding: const EdgeInsets.only(top: 108, bottom: 140),
        children: [
          Center(
            child: GestureDetector(
              onTap: _onLogoTap,
              child: AnimatedScale(
                scale: 1 + (_logoTaps.clamp(0, 6)) * 0.025,
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutBack,
                child: const PulsoLogo(size: 104),
              ),
            ),
          ),
          if (_logoHint != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _logoHint!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppleMusicTheme.gold, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(height: 18),
          const Center(
            child: PulsoGradientText(
              'Pulso Music',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.6),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tu música con pulso propio: DJ, mezclas, descargas y letras.',
            textAlign: TextAlign.center,
            style: TextStyle(color: secondary, fontSize: 13.5),
          ),
          const SizedBox(height: 12),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                gradient: PulsoBrand.softGradient(0.25),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: PulsoBrand.cardBorder, width: 0.8),
              ),
              child: Text(
                'Versión ${UpdateDao.currentVersion}',
                style: const TextStyle(color: CupertinoColors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 24),
          CupertinoListSection.insetGrouped(
            backgroundColor: bg,
            header: header('ACTUALIZACIONES Y SUGERENCIAS'),
            children: [
              tile(
                icon: CupertinoIcons.arrow_down_circle_fill,
                title: 'Buscar actualizaciones',
                subtitle: _updateStatus ?? 'Las versiones nuevas se publican en GitHub',
                onTap: _checkingUpdate ? null : _checkUpdates,
                trailing: _checkingUpdate ? const CupertinoActivityIndicator() : null,
              ),
              tile(
                icon: CupertinoIcons.cloud_download_fill,
                title: 'Descargar actualizaciones solas',
                subtitle: 'Pulso descarga la versión nueva y solo te pide tocar «Instalar»',
                trailing: CupertinoSwitch(
                  value: _updatePrefs.autoDownload,
                  activeTrackColor: AppleMusicTheme.accent,
                  onChanged: (v) => _saveUpdatePrefs(
                    UpdatePrefs(autoDownload: v, wifiOnly: _updatePrefs.wifiOnly),
                  ),
                ),
                color: const Color(0xFF34C759),
              ),
              if (_updatePrefs.autoDownload)
                tile(
                  icon: CupertinoIcons.wifi,
                  title: 'Solo con Wi-Fi',
                  subtitle: 'Con datos móviles solo te avisa',
                  trailing: CupertinoSwitch(
                    value: _updatePrefs.wifiOnly,
                    activeTrackColor: AppleMusicTheme.accent,
                    onChanged: (v) => _saveUpdatePrefs(
                      UpdatePrefs(autoDownload: _updatePrefs.autoDownload, wifiOnly: v),
                    ),
                  ),
                  color: const Color(0xFF00C2FF),
                ),
              tile(
                icon: CupertinoIcons.sparkles,
                title: 'Novedades de cada versión',
                onTap: () => _open(PulsoBrand.releasesUrl),
                color: PulsoBrand.violet,
              ),
              tile(
                icon: CupertinoIcons.chat_bubble_2_fill,
                title: 'Enviar sugerencia o reportar error',
                onTap: () => FeedbackView.open(context),
                color: PulsoBrand.fuchsia,
              ),
            ],
          ),
          CupertinoListSection.insetGrouped(
            backgroundColor: bg,
            header: header('TUS DATOS'),
            children: [
              tile(
                icon: CupertinoIcons.tray_arrow_down_fill,
                title: 'Respaldar ahora',
                subtitle: _backupStatus ?? 'Copia automática de perfiles, listas y ajustes',
                onTap: _backingUp ? null : _backupNow,
                trailing: _backingUp ? const CupertinoActivityIndicator() : null,
                color: const Color(0xFF34C759),
              ),
              tile(
                icon: CupertinoIcons.doc_text_fill,
                title: 'Exportar / importar respaldo (.json)',
                subtitle: 'Playlists, favoritos, historial, Tu Pulso y ajustes',
                onTap: () => BackupJsonView.open(context),
                color: const Color(0xFF00C2FF),
              ),
              tile(
                icon: CupertinoIcons.lock_shield_fill,
                title: 'Privacidad',
                subtitle: 'Pulso Music no envía telemetría ni reportes a servidores. '
                    'Tus datos se quedan en tu teléfono.',
                color: const Color(0xFF8E8E93),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Pulso Music · Nexo Digital\nLa música se reproduce desde YouTube Music. '
            'Pulso Music no está afiliado a YouTube, Google ni Spotify.',
            textAlign: TextAlign.center,
            style: TextStyle(color: tertiary, fontSize: 11.5, height: 1.4),
          ),
          // v1.0.14: créditos y licencia GPL-3.0 en un enlace discreto.
          Center(
            child: CupertinoButton(
              key: const Key('about_licenses_link'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              minimumSize: const Size(0, 28),
              onPressed: () => PulsoLicensesSheet.show(context),
              child: Text(
                'Licencias',
                style: TextStyle(
                  color: tertiary,
                  fontSize: 11.5,
                  decoration: TextDecoration.underline,
                  decorationColor: tertiary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}


/// v1.0.14 · Créditos y licencia (GPL-3.0) en una hoja: misma información
/// que antes ocupaba un bloque grande en «Información».
class PulsoLicensesSheet extends StatelessWidget {
  const PulsoLicensesSheet({super.key});

  static const String ytmRsRepoUrl = 'https://github.com/grapedjuice/ytm-rs';
  static const String gplUrl = 'https://www.gnu.org/licenses/gpl-3.0.html';

  static Future<void> show(BuildContext context) => showCupertinoModalPopup<void>(
        context: context,
        builder: (_) => const PulsoLicensesSheet(),
      );

  static Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, String, String)>[
      (
        CupertinoIcons.chevron_left_slash_chevron_right,
        'Código fuente de Pulso Music',
        PulsoBrand.repoUrl.replaceFirst('https://', ''),
        PulsoBrand.repoUrl,
      ),
      (
        CupertinoIcons.heart_fill,
        'Basado en ${PulsoBrand.baseProjectName}',
        'Proyecto de ${PulsoBrand.baseProjectAuthor} (GPL-3.0). '
            'Pulso Music es una versión modificada y rediseñada.',
        PulsoBrand.baseProjectUrl,
      ),
      (
        CupertinoIcons.cube_box_fill,
        'ytm-rs',
        'Backend de referencia de YouTube Music (grapedjuice y comunidad, GPL-3.0)',
        ytmRsRepoUrl,
      ),
      (
        CupertinoIcons.doc_plaintext,
        'Licencia GNU GPL v3.0',
        'Eres libre de usar, estudiar, compartir y modificar este software.',
        gplUrl,
      ),
    ];
    return CupertinoActionSheet(
      title: const Text('Créditos y licencia'),
      message: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final it in items)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 8),
              onPressed: () => _open(it.$4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(it.$1, size: 20, color: AppleMusicTheme.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(it.$2,
                            style: TextStyle(
                                color: AppleMusicTheme.labelPrimary(context),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(it.$3,
                            style: TextStyle(
                                color: AppleMusicTheme.labelSecondary(context), fontSize: 12.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cerrar'),
      ),
    );
  }
}
