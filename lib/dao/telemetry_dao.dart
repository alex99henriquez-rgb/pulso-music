import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../controller/download_controller.dart';
import '../controller/player_controller.dart';
import '../controller/profile_controller.dart';

/// Anonymous, lightweight telemetry client for Apolo Music.
/// Sends periodic usage & playback duration heartbeats to Software Escobedo's
/// API-Validador (`telemetria_apolo.php`), which resolves approximate location
/// from the public connection IP. Never blocks playback or fails visibly offline.
class TelemetryDao {
  static const String endpointUrl =
      'https://softwarescobedo.com.mx/api_validacion/telemetria_apolo.php';
  static const String _apiKey = 'APOLO_MUSIC_2026_TEL_#5E2B9D4A7C1F';
  static const String _appVersion = '0.0.2';

  final http.Client _http;
  final PlayerController _player;
  final ProfileController _profiles;
  final DownloadController _downloads;

  String? _clientId;
  String? _lastTrackedVideoId;
  bool _inForeground = true;
  int _pendingPlaybackSec = 0;
  int _pendingAppSec = 0;
  Timer? _tickTimer;
  Timer? _flushTimer;
  bool _started = false;

  TelemetryDao(
    this._player,
    this._profiles,
    this._downloads, {
    http.Client? client,
  }) : _http = client ?? http.Client();

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _clientId = await _loadOrCreateClientId();

    _player.addListener(_onPlayerChanged);

    // 1-second local accumulator for playback time & foreground app time
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_inForeground) {
        _pendingAppSec++;
      }
      if (_player.isPlaying) {
        _pendingPlaybackSec++;
      }
    });

    // Periodic heartbeat every 60 seconds
    _flushTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(flush(accion: 'heartbeat'));
    });

    // Initial launch ping
    unawaited(flush(accion: 'app_open'));
  }

  void setAppForeground(bool foreground) {
    final wasForeground = _inForeground;
    _inForeground = foreground;
    if (wasForeground && !foreground) {
      unawaited(flush(accion: 'app_background'));
    } else if (!wasForeground && foreground) {
      unawaited(flush(accion: 'heartbeat'));
    }
  }

  void _onPlayerChanged() {
    final track = _player.currentTrack;
    if (track != null && track.id != _lastTrackedVideoId) {
      _lastTrackedVideoId = track.id;
      unawaited(
        flush(
          accion: 'track_play',
          trackTitle: track.title,
          trackArtist: track.artistLine,
          offline: _player.currentStream?.isLocal ?? false,
        ),
      );
    }
  }

  Future<void> flush({
    required String accion,
    String? trackTitle,
    String? trackArtist,
    bool? offline,
  }) async {
    final cid = _clientId;
    if (cid == null || cid.isEmpty) return;

    final playDelta = _pendingPlaybackSec;
    final appDelta = _pendingAppSec;
    _pendingPlaybackSec = 0;
    _pendingAppSec = 0;

    final currentTrack = _player.currentTrack;
    final payload = <String, dynamic>{
      'accion': accion,
      'client_id': cid,
      'plataforma': Platform.operatingSystem,
      'os_version': Platform.operatingSystemVersion,
      'dispositivo': _deviceLabel(),
      'app_version': _appVersion,
      'perfil_activo': _profiles.activeProfile.name,
      'perfiles_count': _profiles.profiles.length,
      'total_descargas': _downloads.downloads.length,
      'segundos_reproduccion': playDelta,
      'segundos_app': appDelta,
      'cancion_titulo': trackTitle ?? currentTrack?.title,
      'cancion_artista': trackArtist ?? currentTrack?.artistLine,
      'modo_offline': offline ?? (_player.currentStream?.isLocal ?? false),
      'fecha_cliente': DateTime.now().toIso8601String(),
    };

    try {
      final resp = await _http
          .post(
            Uri.parse(endpointUrl),
            headers: const {
              'Content-Type': 'application/json',
              'X-Apolo-Key': _apiKey,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        // Re-accumulate time on transient failure so stats stay accurate
        _pendingPlaybackSec += playDelta;
        _pendingAppSec += appDelta;
      }
    } catch (_) {
      _pendingPlaybackSec += playDelta;
      _pendingAppSec += appDelta;
    }
  }

  static String _deviceLabel() {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty && host != 'localhost') {
        return '${Platform.operatingSystem} ($host)';
      }
    } catch (_) {}
    return Platform.operatingSystem;
  }

  Future<String> _loadOrCreateClientId() async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final f = File('${appDir.path}/apolo_client_id.txt');
      if (await f.exists()) {
        final existing = (await f.readAsString()).trim();
        if (existing.length >= 8) return existing;
      }
      final generated = _generateUuidV4();
      await f.writeAsString(generated, flush: true);
      return generated;
    } catch (_) {
      return _generateUuidV4();
    }
  }

  static String _generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  void dispose() {
    _player.removeListener(_onPlayerChanged);
    _tickTimer?.cancel();
    _flushTimer?.cancel();
  }
}

