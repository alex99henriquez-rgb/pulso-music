import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app/pulso_services.dart';
import '../dao/snapshot_dao.dart';
import '../dao/taste_signals_dao.dart';

/// Pulso v1.0.1: cuenta en la nube OPCIONAL (Worker `pulso-music-sync` +
/// D1 `pulso_music_sync`). Sube/restaura la "foto" de la biblioteca
/// (playlists, Me gusta, historial, gustos, ajustes). Nunca sube audio ni
/// cookies de Google/Spotify. En el teléfono solo se guarda el token de
/// sesión (en el almacenamiento privado de la app), jamás la contraseña.
class CloudSyncController extends ChangeNotifier {
  CloudSyncController._();
  static final CloudSyncController I = CloudSyncController._();

  static const String baseUrl = 'https://pulso-music-sync.fmmseguimiento.workers.dev';
  final http.Client _http = http.Client();

  String? _token;
  String? _email;
  String? _name;
  DateTime? _lastUpload;
  DateTime? _lastDownload;
  DateTime? _remoteUpdated;
  int _remoteSize = 0;
  bool _auto = true;
  bool _busy = false;
  bool _restoring = false;
  String? _error;
  String? _status;
  Timer? _debounce;
  bool _listening = false;

  bool get signedIn => _token != null;
  String? get email => _email;
  String? get name => _name;
  DateTime? get lastUpload => _lastUpload;
  DateTime? get lastDownload => _lastDownload;
  DateTime? get remoteUpdated => _remoteUpdated;
  int get remoteSize => _remoteSize;
  bool get autoSync => _auto;
  bool get busy => _busy;
  String? get error => _error;
  String? get status => _status;

  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/pulso_cloud_session.json');

  Future<void> init() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _token = j['token'] as String?;
        _email = j['email'] as String?;
        _name = j['name'] as String?;
        _auto = j['auto'] as bool? ?? true;
        _lastUpload = DateTime.tryParse(j['up'] as String? ?? '');
        _lastDownload = DateTime.tryParse(j['down'] as String? ?? '');
      }
    } catch (_) {}
    _listen();
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final f = await _file();
      if (_token == null) {
        if (await f.exists()) await f.delete();
        return;
      }
      await f.writeAsString(jsonEncode({
        'token': _token,
        'email': _email,
        'name': _name,
        'auto': _auto,
        'up': _lastUpload?.toIso8601String(),
        'down': _lastDownload?.toIso8601String(),
      }), flush: true);
    } catch (_) {}
  }

  /// Sincronización automática: cambios en playlists, Me gusta/gustos o
  /// historial suben solos tras una pausa (debounce).
  void _listen() {
    if (_listening || !PulsoServices.ready) return;
    _listening = true;
    final s = PulsoServices.I;
    s.playlists.addListener(_changed);
    s.history.addListener(_changed);
    TasteSignals.I.addListener(_changed);
  }

  void _changed() {
    if (!signedIn || !_auto || _restoring) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 45), () => unawaited(upload(silent: true)));
  }

  void setAutoSync(bool v) {
    _auto = v;
    notifyListeners();
    unawaited(_persist());
  }

  // --------------------------------------------------------------- HTTP

  Future<Map<String, dynamic>> _req(String method, String path, {Object? body, bool auth = true}) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = {
      'Content-Type': 'application/json',
      if (auth && _token != null) 'Authorization': 'Bearer $_token',
    };
    final req = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) req.body = jsonEncode(body);
    final resp = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 30)));
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      j = {'ok': false, 'error': 'Respuesta inválida (${resp.statusCode})'};
    }
    if (resp.statusCode == 401 && auth) {
      // Sesión vencida: se olvida el token (la cuenta y los datos siguen en la nube).
      _token = null;
      await _persist();
    }
    if (resp.statusCode >= 400 || j['ok'] != true) {
      throw CloudSyncException(j['error'] as String? ?? 'Error ${resp.statusCode}');
    }
    return j;
  }

  Future<T?> _run<T>(Future<T> Function() f, {bool silent = false}) async {
    if (_busy) return null;
    _busy = true;
    if (!silent) _error = null;
    notifyListeners();
    try {
      return await f();
    } on CloudSyncException catch (e) {
      _error = e.message;
    } on SocketException {
      _error = 'Sin conexión a internet.';
    } on TimeoutException {
      _error = 'El servidor tardó demasiado. Intenta de nuevo.';
    } catch (e) {
      _error = 'No se pudo completar: $e';
    } finally {
      _busy = false;
      notifyListeners();
    }
    return null;
  }

  // -------------------------------------------------------------- Cuenta

  Future<bool> register(String email, String password, {String? name}) async =>
      await _run(() async {
        final j = await _req('POST', '/api/auth/register',
            body: {'email': email.trim(), 'password': password, 'name': ?name}, auth: false);
        await _afterLogin(j);
        _status = 'Cuenta creada. Subiendo tu biblioteca…';
        return true;
      }).then((ok) async {
        if (ok == true) await upload();
        return ok == true;
      });

  Future<bool> login(String email, String password) async =>
      await _run(() async {
        final j = await _req('POST', '/api/auth/login', body: {'email': email.trim(), 'password': password}, auth: false);
        await _afterLogin(j);
        _status = 'Sesión iniciada.';
        return true;
      }) ==
      true;

  Future<void> _afterLogin(Map<String, dynamic> j) async {
    _token = j['token'] as String?;
    final u = j['user'] as Map?;
    _email = u?['email'] as String?;
    _name = u?['name'] as String?;
    _listen();
    await _persist();
    try {
      await _info();
    } catch (_) {}
  }

  Future<void> _info() async {
    final j = await _req('GET', '/api/sync');
    _remoteUpdated = DateTime.tryParse(j['updated_at'] as String? ?? '');
    _remoteSize = (j['size'] as num?)?.toInt() ?? 0;
  }

  Future<void> refreshInfo() => _run(_info);

  Future<void> logout() async {
    await _run(() async {
      try {
        await _req('POST', '/api/auth/logout');
      } catch (_) {}
    });
    _token = null;
    _email = null;
    _name = null;
    _remoteUpdated = null;
    _remoteSize = 0;
    _status = 'Sesión cerrada en este teléfono. Tus datos siguen en la nube.';
    await _persist();
    notifyListeners();
  }

  // --------------------------------------------------------- Sincronizar

  /// Sube la biblioteca a la nube.
  Future<bool> upload({bool silent = false}) async =>
      await _run(() async {
        final snap = await SnapshotDao.build();
        final j = await _req('PUT', '/api/sync', body: {'snapshot': snap});
        _lastUpload = DateTime.now();
        _remoteUpdated = DateTime.tryParse(j['updated_at'] as String? ?? '') ?? _lastUpload;
        _remoteSize = (j['size'] as num?)?.toInt() ?? _remoteSize;
        if (!silent) _status = 'Biblioteca subida a la nube.';
        await _persist();
        return true;
      }, silent: silent) ==
      true;

  /// Trae la biblioteca de la nube. [replace] = la nube gana; si no,
  /// fusión inteligente (sin duplicados, sin borrar nada local).
  Future<bool> restore({bool replace = false}) async =>
      await _run(() async {
        final j = await _req('GET', '/api/sync');
        final snap = j['snapshot'];
        if (!SnapshotDao.isSnapshot(snap)) {
          _status = 'Todavía no hay nada guardado en la nube.';
          return false;
        }
        _restoring = true;
        try {
          final (pl, hist) = await SnapshotDao.restore(Map<String, dynamic>.from(snap as Map), replace: replace);
          _status = '${replace ? 'Reemplazado' : 'Fusionado'}: $pl playlists y $hist canciones del historial.';
        } finally {
          _restoring = false;
        }
        _lastDownload = DateTime.now();
        _remoteUpdated = DateTime.tryParse(j['updated_at'] as String? ?? '');
        await _persist();
        return true;
      }) ==
      true;

  /// «Sincronizar ahora»: fusiona lo de la nube y sube el resultado.
  Future<void> syncNow() async {
    final ok = await restore();
    if (ok || _error == null) await upload();
    if (_error == null) _status = 'Sincronizado: nube y teléfono al día.';
    notifyListeners();
  }

  /// Borra la cuenta y sus datos de la nube (pide la contraseña).
  Future<bool> deleteAccount(String password) async {
    final ok = await _run(() async {
          await _req('DELETE', '/api/account', body: {'password': password});
          return true;
        }) ==
        true;
    if (ok) {
      _token = null;
      _email = null;
      _status = 'Cuenta de la nube eliminada.';
      await _persist();
      notifyListeners();
    }
    return ok;
  }
}

class CloudSyncException implements Exception {
  final String message;
  const CloudSyncException(this.message);
  @override
  String toString() => message;
}
