import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app/pulso_brand.dart';
import '../app/pulso_services.dart';
import '../dao/playback_settings_dao.dart';
import '../dao/taste_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dto/playlist_dto.dart';
import '../dto/taste_dto.dart';
import 'pulso/pulso_widgets.dart';

/// Exportar / importar un respaldo portátil en un solo archivo .json
/// (playlists, favoritos, historial, ajustes, estadísticas y gustos del perfil
/// activo). Complementa el respaldo automático por carpeta de BackupDao.
class BackupJsonView extends StatefulWidget {
  const BackupJsonView({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        CupertinoPageRoute(builder: (_) => const BackupJsonView()),
      );

  @override
  State<BackupJsonView> createState() => _BackupJsonViewState();
}

class _BackupJsonViewState extends State<BackupJsonView> {
  bool _busy = false;
  String? _status;

  static const int format = 1;

  Future<Map<String, dynamic>> _build() async {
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

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final data = await _build();
      final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert(data)));
      final d = DateTime.now();
      final name = 'pulso-respaldo-${d.year}${_2(d.month)}${_2(d.day)}-${_2(d.hour)}${_2(d.minute)}.json';
      final uri = await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        mimeType: 'application/json',
        dialogTitle: 'Guardar respaldo de Pulso Music',
      );
      if (!mounted) return;
      setState(() => _status = uri == null
          ? 'Exportación cancelada.'
          : 'Respaldo guardado: $name (${(bytes.length / 1024).toStringAsFixed(0)} KB).');
    } catch (e) {
      if (mounted) setState(() => _status = 'No se pudo exportar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final data = await _build();
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/pulso-respaldo.json');
      await f.writeAsString(jsonEncode(data), flush: true);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(f.path, mimeType: 'application/json')],
        text: 'Respaldo de Pulso Music',
      ));
    } catch (e) {
      if (mounted) setState(() => _status = 'No se pudo compartir: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final files = await FilePicker.pickFiles(dialogTitle: 'Elige un respaldo .json de Pulso Music');
    if (files.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final raw = await files.first.xFile.readAsString();
      final j = jsonDecode(raw);
      if (j is! Map<String, dynamic> || j['app'] != PulsoBrand.appName || j['playlists'] is! List) {
        throw const FormatException('El archivo no es un respaldo de Pulso Music.');
      }
      final s = PulsoServices.I;
      final pls = <LocalPlaylistDto>[];
      for (final m in (j['playlists'] as List).whereType<Map>()) {
        try {
          pls.add(LocalPlaylistDto.fromJson(Map<String, dynamic>.from(m)));
        } catch (_) {}
      }
      final nPl = await s.playlists.mergeImported(pls);
      final nHist = await s.history.restoreEntries(j['history'] as List? ?? const []);
      if (j['stats'] is Map) await s.stats.restoreFrom(Map<String, dynamic>.from(j['stats'] as Map));
      if (j['taste_signals'] is Map) {
        await TasteSignals.I.restoreFrom(Map<String, dynamic>.from(j['taste_signals'] as Map));
      }
      final dir = await getApplicationDocumentsDirectory();
      if (j['taste'] is Map) {
        await TasteDao.save(
          s.profiles.activeProfileId,
          TasteProfileDto.fromJson(Map<String, dynamic>.from(j['taste'] as Map)),
        );
      }
      final settings = j['settings'];
      if (settings is Map) {
        if (settings['playback'] is Map) {
          await PlaybackSettingsDao.save(
            PlaybackSettings.fromJson(Map<String, dynamic>.from(settings['playback'] as Map)),
          );
          await s.player.reloadSettings();
        }
        if (settings['equalizer'] is Map) {
          await File('${dir.path}/apolo_equalizer.json').writeAsString(jsonEncode(settings['equalizer']));
        }
      }
      if (!mounted) return;
      setState(() => _status =
          'Listo: $nPl playlists y $nHist canciones del historial restauradas. '
          'El ecualizador se aplica al reiniciar la app.');
      showPulsoToast(context, 'Respaldo restaurado');
    } catch (e) {
      if (mounted) setState(() => _status = e is FormatException ? e.message : 'No se pudo importar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _2(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: PulsoBrand.base,
      navigationBar: const CupertinoNavigationBar(
        middle: Text('Respaldo .json'),
        backgroundColor: Color(0xD90E0E16),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            PulsoGlassCard(
              gradient: PulsoBrand.softGradient(),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(CupertinoIcons.doc_text_fill, color: CupertinoColors.white, size: 30),
                  SizedBox(height: 10),
                  Text(
                    'Tu música en un solo archivo',
                    style: TextStyle(color: CupertinoColors.white, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Incluye playlists, Favoritos, historial, estadísticas de Tu Pulso, '
                    'Me gusta / No me gusta, artistas elegidos y ajustes de reproducción del perfil activo. '
                    'No incluye los audios descargados ni tu sesión de YouTube Music.',
                    style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 14, height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            PulsoGradientButton(
              label: 'Exportar respaldo (.json)',
              icon: CupertinoIcons.arrow_down_doc_fill,
              busy: _busy,
              onPressed: _export,
            ),
            const SizedBox(height: 12),
            PulsoGhostButton(
              label: 'Compartir respaldo',
              icon: CupertinoIcons.share,
              onPressed: _busy ? null : _share,
            ),
            const SizedBox(height: 12),
            PulsoGhostButton(
              label: 'Importar respaldo (.json)',
              icon: CupertinoIcons.arrow_up_doc,
              onPressed: _busy ? null : _import,
            ),
            if (_status != null) ...[
              const SizedBox(height: 20),
              Text(_status!, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 14, height: 1.35)),
            ],
          ],
        ),
      ),
    );
  }
}
