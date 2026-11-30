import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:image_picker/image_picker.dart';

import '../app/apple_music_theme.dart';
import '../controller/download_controller.dart';
import '../controller/equalizer_controller.dart';
import '../controller/profile_controller.dart';
import '../dao/backup_dao.dart';
import '../dao/update_dao.dart';
import 'about_view.dart';
import 'widgets/equalizer_sheet.dart';

/// Apple Music-style Settings screen allowing the user to update their profile
/// name & avatar, import songs saved from previous app versions, and manage
/// local database backups.
class SettingsView extends StatefulWidget {
  final ProfileController profiles;
  final DownloadController downloads;
  final EqualizerController? equalizer;

  const SettingsView({
    super.key,
    required this.profiles,
    required this.downloads,
    this.equalizer,
  });

  static Future<void> open(
    BuildContext context, {
    required ProfileController profiles,
    required DownloadController downloads,
    EqualizerController? equalizer,
  }) {
    return Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => SettingsView(
          profiles: profiles,
          downloads: downloads,
          equalizer: equalizer,
        ),
      ),
    );
  }

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  final TextEditingController _nameCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  Uint8List? _pendingAvatarBytes;
  bool _savingProfile = false;
  bool _importing = false;
  bool _backingUp = false;
  String? _profileMsg;
  String? _importMsg;
  String? _recoverMsg;
  BackupStatusInfo? _backupInfo;

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.profiles.activeProfile.name;
    _loadBackupStatus();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBackupStatus() async {
    final info = await BackupDao.getStatus();
    if (mounted) {
      setState(() => _backupInfo = info);
    }
  }

  Future<void> _pickAvatar() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 640,
        maxHeight: 640,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _pendingAvatarBytes = bytes;
        _profileMsg = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _profileMsg = 'No se pudo abrir la galería.');
    }
  }

  Future<void> _saveProfile() async {
    if (_savingProfile) return;
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      setState(() => _profileMsg = 'Ingresa un nombre (mínimo 2 caracteres).');
      return;
    }

    Uint8List? avatarBytes = _pendingAvatarBytes;
    if (avatarBytes == null) {
      final existingPath = widget.profiles.activeProfile.avatarPath;
      if (existingPath != null && await File(existingPath).exists()) {
        avatarBytes = await File(existingPath).readAsBytes();
      }
    }
    if (avatarBytes == null || avatarBytes.isEmpty) {
      setState(() => _profileMsg = 'Selecciona una foto de perfil.');
      return;
    }

    setState(() {
      _savingProfile = true;
      _profileMsg = null;
    });

    try {
      await widget.profiles.saveOnboardingProfile(
        name: name,
        avatarBytes: avatarBytes,
      );
      await BackupDao.backupAll(reason: 'settings_profile');
      if (!mounted) return;
      setState(() {
        _savingProfile = false;
        _pendingAvatarBytes = null;
        _profileMsg = 'Perfil actualizado correctamente.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingProfile = false;
        _profileMsg = 'Error al guardar el perfil.';
      });
    }
  }

  Future<void> _importSongs() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _importMsg = 'Buscando canciones en versiones anteriores...';
    });
    final count = await widget.downloads.importFromOtherVersions();
    await _loadBackupStatus();
    if (!mounted) return;
    setState(() {
      _importing = false;
      _importMsg = count > 0
          ? 'Se importaron $count canciones a tu biblioteca.'
          : 'No se encontraron canciones nuevas en otras rutas.';
    });
  }

  Future<void> _recoverSongs() async {
    setState(() => _recoverMsg = null);
    final recovered = await widget.downloads.recoverMissingDownloads();
    if (!mounted) return;
    final failed = widget.downloads.recoverFailed;
    setState(() {
      _recoverMsg = recovered == 0 && failed == 0
          ? 'No hay canciones perdidas: tu biblioteca está completa.'
          : 'Se recuperaron $recovered canciones.'
              '${failed > 0 ? ' $failed no se pudieron descargar; inténtalo más tarde.' : ''}';
    });
  }

  Future<void> _backupNow() async {
    if (_backingUp) return;
    setState(() => _backingUp = true);
    final info = await BackupDao.backupAll(reason: 'manual_settings');
    if (!mounted) return;
    setState(() {
      _backingUp = false;
      if (info != null) _backupInfo = info;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = AppleMusicTheme.bg(context);
    final surface = AppleMusicTheme.surface(context);
    final primary = AppleMusicTheme.labelPrimary(context);
    final secondary = AppleMusicTheme.labelSecondary(context);

    return CupertinoPageScaffold(
      backgroundColor: bg,
      navigationBar: const CupertinoNavigationBar(
        middle: Text('Ajustes'),
      ),
      child: ListenableBuilder(
        listenable: widget.profiles,
        builder: (context, _) {
          final active = widget.profiles.activeProfile;
          final existingAvatar = active.avatarPath != null &&
                  File(active.avatarPath!).existsSync()
              ? File(active.avatarPath!)
              : null;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 108, 16, 120),
            children: [
              Text(
                'PERFIL DE USUARIO',
                style: TextStyle(
                  color: secondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: _pickAvatar,
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          Container(
                            width: 88,
                            height: 88,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(active.colorValue),
                              image: _pendingAvatarBytes != null
                                  ? DecorationImage(
                                      image: MemoryImage(_pendingAvatarBytes!),
                                      fit: BoxFit.cover,
                                    )
                                  : (existingAvatar != null
                                      ? DecorationImage(
                                          image: FileImage(existingAvatar),
                                          fit: BoxFit.cover,
                                        )
                                      : null),
                            ),
                            alignment: Alignment.center,
                            child: (_pendingAvatarBytes == null &&
                                    existingAvatar == null)
                                ? Text(
                                    active.initials,
                                    style: const TextStyle(
                                      color: CupertinoColors.white,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  )
                                : null,
                          ),
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: const BoxDecoration(
                              color: AppleMusicTheme.accent,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              CupertinoIcons.camera_fill,
                              color: CupertinoColors.white,
                              size: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      onPressed: _pickAvatar,
                      child: const Text(
                        'Cambiar foto de perfil',
                        style: TextStyle(
                          color: AppleMusicTheme.accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    CupertinoTextField(
                      controller: _nameCtrl,
                      placeholder: 'Nombre de usuario',
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      style: TextStyle(color: primary, fontSize: 15),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    if (_profileMsg != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _profileMsg!,
                        style: TextStyle(
                          color: _profileMsg!.contains('correctamente')
                              ? const Color(0xFF30D158)
                              : AppleMusicTheme.accent,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        color: AppleMusicTheme.accent,
                        borderRadius: BorderRadius.circular(11),
                        onPressed: _savingProfile ? null : _saveProfile,
                        child: _savingProfile
                            ? const CupertinoActivityIndicator(
                                color: CupertinoColors.white,
                              )
                            : const Text(
                                'Guardar perfil',
                                style: TextStyle(
                                  color: CupertinoColors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'CANCIONES Y RESPALDO',
                style: TextStyle(
                  color: secondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      color: const Color(0x22FFFFFF),
                      borderRadius: BorderRadius.circular(11),
                      onPressed: _importing ? null : _importSongs,
                      child: _importing
                          ? const CupertinoActivityIndicator()
                          : Text(
                              'Importar canciones de otra versión',
                              style: TextStyle(
                                color: primary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                    if (_importMsg != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _importMsg!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: secondary, fontSize: 13),
                      ),
                    ],
                    const SizedBox(height: 10),
                    ListenableBuilder(
                      listenable: widget.downloads,
                      builder: (context, _) {
                        final d = widget.downloads;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CupertinoButton(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              color: const Color(0x22FFFFFF),
                              borderRadius: BorderRadius.circular(11),
                              onPressed: d.recovering ? null : _recoverSongs,
                              child: d.recovering
                                  ? Text(
                                      d.recoverTotal > 0
                                          ? 'Recuperando ${d.recoverDone} de ${d.recoverTotal}...'
                                          : 'Buscando canciones perdidas...',
                                      style: TextStyle(color: secondary, fontSize: 15),
                                    )
                                  : Text(
                                      'Recuperar canciones perdidas',
                                      style: TextStyle(
                                        color: primary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                            ),
                            if (_recoverMsg != null && !d.recovering) ...[
                              const SizedBox(height: 8),
                              Text(
                                _recoverMsg!,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: secondary, fontSize: 13),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      color: const Color(0x18FFFFFF),
                      borderRadius: BorderRadius.circular(11),
                      onPressed: _backingUp ? null : _backupNow,
                      child: _backingUp
                          ? const CupertinoActivityIndicator()
                          : const Text(
                              'Respaldar base de datos ahora',
                              style: TextStyle(
                                color: AppleMusicTheme.accent,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                    if (_backupInfo != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Ruta de música:\n${_backupInfo!.musicBasePath}\n\nRespaldo BD:\n${_backupInfo!.backupPath}',
                        style: TextStyle(
                          color: secondary,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.equalizer != null) ...[
                const SizedBox(height: 24),
                Container(
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListenableBuilder(
                    listenable: widget.equalizer!,
                    builder: (context, _) => CupertinoListTile(
                      leading: const Icon(
                        CupertinoIcons.slider_horizontal_3,
                        color: AppleMusicTheme.accent,
                      ),
                      title: Text('Ecualizador', style: TextStyle(color: primary)),
                      additionalInfo: Text(
                        widget.equalizer!.enabled
                            ? widget.equalizer!.presetName
                            : 'Desactivado',
                      ),
                      trailing: const CupertinoListTileChevron(),
                      onTap: () => EqualizerSheet.show(context, widget.equalizer!),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Container(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: CupertinoListTile(
                  leading: const Icon(
                    CupertinoIcons.info_circle,
                    color: AppleMusicTheme.accent,
                  ),
                  title: Text(
                    'Información y actualizaciones',
                    style: TextStyle(color: primary),
                  ),
                  trailing: const CupertinoListTileChevron(),
                  onTap: () => AboutView.open(context),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  'Apolo Music · Versión ${UpdateDao.currentVersion}',
                  style: TextStyle(
                    color: AppleMusicTheme.labelSecondary(context),
                    fontSize: 12.5,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          );
        },
      ),
    );
  }
}

