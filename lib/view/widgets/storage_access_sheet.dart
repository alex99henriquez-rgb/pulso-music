import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/apple_music_theme.dart';
import '../../dao/storage_access_dao.dart';

/// Explains why Apolo needs "All files access" and asks for it. With it,
/// downloaded songs go to `Música/Apolo` and the local DB / profile backup to
/// `Documentos/PulsoBackup`, so they survive uninstalling the app.
class StorageAccessSheet {
  static const String _snoozeName = 'apolo_storage_prompt_snooze.txt';

  /// v1.0.11: «Ahora no» se respeta una semana (antes 3 días).
  static const Duration _snooze = Duration(days: 7);

  static bool _asking = false;

  /// Muestra la hoja solo si el permiso falta DE VERDAD, la app está visible
  /// en el teléfono y no se eligió «Ahora no» hace poco. Nunca bloquea el
  /// reproductor ni Android Auto (el arranque de datos ya no la espera).
  ///
  /// v1.0.11: con Android Auto la app arranca sin pantalla; antes la hoja se
  /// abría «invisible» (el canal nativo no existía y el permiso parecía
  /// faltar) y aparecía al abrir la app aunque ya se hubiera concedido.
  static Future<void> maybeAsk(BuildContext context) async {
    if (_asking) return;
    _asking = true;
    try {
      if (!Platform.isAndroid) return;
      final has = await StorageAccessDao.hasAccessOrNull();
      if (has != false) return; // concedido o desconocido: no preguntar
      await _waitForeground();
      if (!context.mounted) return;
      // Se vuelve a leer justo antes de mostrar (pudo concederse en Ajustes).
      final again = await StorageAccessDao.hasAccessOrNull();
      final show = StoragePromptPolicy.shouldShow(
        isAndroid: Platform.isAndroid,
        hasAccess: again,
        foreground: _isForeground,
        snoozed: await _isSnoozed(),
      );
      if (!show || !context.mounted) return;
      StorageAccessDao.markResolved();
      await showCupertinoModalPopup<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _StorageAccessSheetBody(),
      );
    } catch (_) {
    } finally {
      _asking = false;
      StorageAccessDao.markResolved();
    }
  }

  static bool get _isForeground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// Espera a que la app esté de verdad en pantalla (no en el motor de
  /// Android Auto sin pantalla).
  static Future<void> _waitForeground() async {
    if (_isForeground) return;
    final done = Completer<void>();
    final listener = AppLifecycleListener(
      onResume: () {
        if (!done.isCompleted) done.complete();
      },
    );
    try {
      await done.future;
    } finally {
      listener.dispose();
    }
  }

  static Future<File> _snoozeFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/${_snoozeName}');
  }

  static Future<bool> _isSnoozed() async {
    try {
      final f = await _snoozeFile();
      if (!await f.exists()) return false;
      final at = DateTime.tryParse((await f.readAsString()).trim());
      return at != null && DateTime.now().difference(at) < _snooze;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _snoozeNow() async {
    try {
      final f = await _snoozeFile();
      await f.writeAsString(DateTime.now().toIso8601String(), flush: true);
    } catch (_) {}
  }
}

class _StorageAccessSheetBody extends StatefulWidget {
  const _StorageAccessSheetBody();

  @override
  State<_StorageAccessSheetBody> createState() =>
      _StorageAccessSheetBodyState();
}

class _StorageAccessSheetBodyState extends State<_StorageAccessSheetBody> {
  bool _requesting = false;
  bool _denied = false;
  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    // v1.0.11: si el permiso se concede (o ya estaba) al volver de Ajustes,
    // la hoja se cierra sola.
    _life = AppLifecycleListener(onResume: _closeIfGranted);
  }

  @override
  void dispose() {
    _life?.dispose();
    super.dispose();
  }

  Future<void> _closeIfGranted() async {
    if (await StorageAccessDao.hasAccessOrNull() == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _allow() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    final granted = await StorageAccessDao.requestAccess();
    if (!mounted) return;
    if (granted) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _requesting = false;
        _denied = true;
      });
    }
  }

  Future<void> _later() async {
    await StorageAccessSheet._snoozeNow();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return PopScope(
      canPop: false,
      child: Container(
        decoration: const BoxDecoration(
          color: AppleMusicTheme.surfaceDark,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(
            top: BorderSide(color: Color(0x28FFFFFF), width: 0.8),
          ),
        ),
        padding: EdgeInsets.fromLTRB(24, 16, 24, bottomPad + 22),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: const Color(0x44FFFFFF),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(height: 22),
              const Icon(
                CupertinoIcons.folder_fill,
                color: AppleMusicTheme.accent,
                size: 46,
              ),
              const SizedBox(height: 14),
              const Text(
                'Guarda tu música para siempre',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: CupertinoColors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Pulso necesita el permiso "Acceso a todos los archivos" para '
                'guardar tus canciones en Música/PulsoMusic y un respaldo de tu '
                'perfil, foto, listas y configuración en Documentos/PulsoBackup.\n\n'
                'Así, aunque desinstales la app o instales una versión nueva, '
                'tu información se recupera automáticamente.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xCCFFFFFF),
                  fontSize: 14.5,
                  height: 1.35,
                ),
              ),
              if (_denied) ...[
                const SizedBox(height: 14),
                const Text(
                  'No se concedió el permiso. Activa "Permitir acceso para '
                  'administrar todos los archivos" para Pulso y vuelve.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppleMusicTheme.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  color: AppleMusicTheme.accent,
                  borderRadius: BorderRadius.circular(14),
                  onPressed: _requesting ? null : _allow,
                  child: _requesting
                      ? const CupertinoActivityIndicator(
                          color: CupertinoColors.white,
                        )
                      : Text(
                          _denied ? 'Intentar de nuevo' : 'Permitir',
                          style: const TextStyle(
                            color: CupertinoColors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 6),
              CupertinoButton(
                onPressed: _requesting ? null : _later,
                child: const Text(
                  'Ahora no',
                  style: TextStyle(color: Color(0x99FFFFFF), fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
