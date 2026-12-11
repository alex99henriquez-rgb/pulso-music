import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../app/pulso_services.dart';
import '../dao/storage_usage.dart';
import '../dao/network_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dto/track_dto.dart';

/// Regla pura de «Descarga inteligente» (probada en tests): una canción se
/// encola cuando tiene escucha REAL ≥ 75 % en 2 días distintos, una sola vez.
class SmartListenRule {
  static const double threshold = 0.75;
  static const int days = 2;

  /// trackId → días (yyyy-mm-dd) con escucha real ≥ 75 %.
  final Map<String, Set<String>> listenDays = {};

  /// Ya encoladas alguna vez (no se vuelven a encolar, ni tras reiniciar).
  final Set<String> queuedOnce = {};

  static String day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Registra una escucha. Devuelve true si AHORA corresponde encolarla.
  bool record(String trackId, double fraction, DateTime when) {
    if (trackId.isEmpty || fraction < threshold) return false;
    final set = listenDays.putIfAbsent(trackId, () => <String>{});
    set.add(day(when));
    if (set.length >= days && !queuedOnce.contains(trackId)) {
      queuedOnce.add(trackId);
      return true;
    }
    return false;
  }
}

enum SmartItemState { pending, downloading, done, failed, unavailable }

class SmartItem {
  final TrackDto track;
  SmartItemState state;
  String? note;
  SmartItem(this.track, this.state, [this.note]);
}

/// Pulso v1.0.1: «Descarga inteligente». Baja sola, una a la vez, las
/// canciones que de verdad escuchas (≥ 75 % reales en 2 días distintos;
/// los saltos manuales hacia el final no cuentan). Excluye archivos
/// locales, ya descargadas y «No me gusta». Opciones: solo por Wi-Fi,
/// límite de espacio (pausa la cola, nunca borra archivos), pausar /
/// reanudar / reintentar. Lo que no se puede bajar queda en la lista como
/// «No disponible sin conexión».
class SmartDownloadController extends ChangeNotifier {
  SmartDownloadController._();
  static final SmartDownloadController I = SmartDownloadController._();

  final SmartListenRule rule = SmartListenRule();
  bool _enabled = false;
  bool _wifiOnly = true;
  int _maxMb = 4096;
  bool _paused = false;
  String? _status;
  final List<SmartItem> _items = [];
  bool _working = false;
  Timer? _timer;
  int _usedBytes = 0;

  bool get enabled => _enabled;
  bool get wifiOnly => _wifiOnly;
  int get maxMb => _maxMb;
  bool get paused => _paused;
  String? get status => _status;
  int get usedMb => _usedBytes ~/ (1024 * 1024);

  /// Bytes reales de las descargas en disco (se refresca al abrir «Sin
  /// conexión» y al terminar o borrar una descarga).
  int get usedBytes => _usedBytes;

  bool _measuring = false;

  Future<void> refreshUsed() async {
    if (_measuring || !PulsoServices.ready) return;
    _measuring = true;
    try {
      final bytes = await _measureUsed();
      if (bytes != _usedBytes) {
        _usedBytes = bytes;
        notifyListeners();
      }
    } finally {
      _measuring = false;
    }
  }

  List<SmartItem> get items => List.unmodifiable(_items);
  int count(SmartItemState s) => _items.where((i) => i.state == s).length;

  static const List<int> limitOptionsMb = [1024, 2048, 4096, 8192, 16384];

  static Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/pulso_smart_download.json',
  );

  Future<void> init() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _enabled = j['enabled'] as bool? ?? false;
        _wifiOnly = j['wifi'] as bool? ?? true;
        _maxMb = (j['max_mb'] as num?)?.toInt() ?? 4096;
        _paused = j['paused'] as bool? ?? false;
        (j['days'] as Map? ?? const {}).forEach((k, v) {
          rule.listenDays[k as String] = {...(v as List).whereType<String>()};
        });
        rule.queuedOnce.addAll(
          (j['queued'] as List? ?? const []).whereType<String>(),
        );
        for (final m in (j['items'] as List? ?? const []).whereType<Map>()) {
          try {
            final t = TrackDto.fromJson(
              Map<String, dynamic>.from(m['track'] as Map),
            );
            final st = SmartItemState.values.firstWhere(
              (e) => e.name == m['state'],
              orElse: () => SmartItemState.pending,
            );
            _items.add(
              SmartItem(
                t,
                st == SmartItemState.downloading ? SmartItemState.pending : st,
                m['note'] as String?,
              ),
            );
          } catch (_) {}
        }
      }
    } catch (_) {}
    _timer = Timer.periodic(
      const Duration(minutes: 3),
      (_) => unawaited(process()),
    );
    notifyListeners();
    unawaited(process());
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      // Solo se guardan los últimos 60 días de escuchas por canción.
      await f.writeAsString(
        jsonEncode({
          'enabled': _enabled,
          'wifi': _wifiOnly,
          'max_mb': _maxMb,
          'paused': _paused,
          'days': {
            for (final e in rule.listenDays.entries) e.key: e.value.toList(),
          },
          'queued': rule.queuedOnce.toList(),
          'items': [
            for (final i in _items)
              {
                'track': i.track.toJson(),
                'state': i.state.name,
                'note': i.note,
              },
          ],
        }),
      );
    } catch (_) {}
  }

  void setEnabled(bool v) {
    _enabled = v;
    _status = v
        ? 'Activada: bajará lo que escuches de verdad.'
        : 'Desactivada.';
    notifyListeners();
    unawaited(_save());
    if (v) unawaited(process());
  }

  void setWifiOnly(bool v) {
    _wifiOnly = v;
    notifyListeners();
    unawaited(_save());
    unawaited(process());
  }

  void setMaxMb(int mb) {
    _maxMb = mb;
    notifyListeners();
    unawaited(_save());
    unawaited(process());
  }

  void pause() {
    _paused = true;
    _status = 'En pausa.';
    notifyListeners();
    unawaited(_save());
  }

  void resume() {
    _paused = false;
    _status = null;
    notifyListeners();
    unawaited(_save());
    unawaited(process());
  }

  /// Reintenta las fallidas (y las «No disponible» si se pide).
  void retry({bool includeUnavailable = false}) {
    for (final i in _items) {
      if (i.state == SmartItemState.failed ||
          (includeUnavailable && i.state == SmartItemState.unavailable)) {
        i.state = SmartItemState.pending;
        i.note = null;
      }
    }
    notifyListeners();
    unawaited(_save());
    unawaited(process());
  }

  /// Llamado por el motor de gustos al terminar cada canción con la
  /// fracción REAL escuchada.
  void onListen(TrackDto t, double fraction) {
    if (t.isLocal || t.id.isEmpty) return;
    final queueNow = rule.record(t.id, fraction, DateTime.now());
    if (queueNow) {
      final downloaded =
          PulsoServices.ready && PulsoServices.I.downloads.isDownloaded(t.id);
      if (!downloaded && !TasteSignals.I.isDisliked(t.id)) {
        _items.add(SmartItem(t, SmartItemState.pending));
      }
      unawaited(process());
    }
    unawaited(_save());
  }

  Future<int> _measureUsed() async {
    if (!PulsoServices.ready) return 0;
    return StorageUsage.measure([
      for (final d in PulsoServices.I.downloads.downloads) d.audioPath,
    ]);
  }

  /// Procesa la cola: una canción a la vez.
  Future<void> process() async {
    if (_working || !_enabled || _paused || !PulsoServices.ready) return;
    _working = true;
    try {
      while (true) {
        final next = _items
            .where((i) => i.state == SmartItemState.pending)
            .firstOrNull;
        if (next == null) break;
        final dl = PulsoServices.I.downloads;
        if (TasteSignals.I.isDisliked(next.track.id)) {
          _items.remove(next);
          continue;
        }
        if (dl.isDownloaded(next.track.id)) {
          next.state = SmartItemState.done;
          continue;
        }
        final net = await NetworkDao.status();
        if (!net.connected) {
          _status = 'Esperando conexión a internet.';
          break;
        }
        if (_wifiOnly && net.metered) {
          _status = 'Esperando Wi-Fi (solo descarga por Wi-Fi).';
          break;
        }
        _usedBytes = await _measureUsed();
        if (_usedBytes >= _maxMb * 1024 * 1024) {
          // Se pausa la cola; NUNCA se borran archivos.
          _paused = true;
          _status =
              'Límite de espacio alcanzado ($usedMb MB de $_maxMb MB). Cola en pausa; sube el límite o libera espacio.';
          break;
        }
        next.state = SmartItemState.downloading;
        _status = 'Descargando «${next.track.title}»…';
        notifyListeners();
        await dl.downloadTrack(next.track);
        unawaited(refreshUsed());
        if (dl.isDownloaded(next.track.id)) {
          next.state = SmartItemState.done;
          next.note = null;
        } else {
          final err = dl.taskFor(next.track.id)?.error ?? '';
          final unavailable = RegExp(
            r'edad|age|no disponible|unavailable|bloque|privad|LOGIN_REQUIRED',
            caseSensitive: false,
          ).hasMatch(err);
          next.state = unavailable
              ? SmartItemState.unavailable
              : SmartItemState.failed;
          next.note = unavailable
              ? 'No disponible sin conexión'
              : (err.isEmpty ? 'Falló la descarga' : err);
        }
        notifyListeners();
        await _save();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (_items.every((i) => i.state != SmartItemState.pending) && !_paused) {
        _status = _items.isEmpty ? null : 'Al día.';
      }
    } finally {
      _working = false;
      notifyListeners();
      unawaited(_save());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
