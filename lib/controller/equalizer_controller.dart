import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../dao/backup_dao.dart';

/// An equalizer curve defined at [EqualizerController.referenceHz].
class EqPreset {
  final String id;
  final String name;
  final List<double> gainsDb;
  const EqPreset(this.id, this.name, this.gainsDb);
}

/// v1.0.14 · Nivel de la normalización de volumen.
enum NormalizeLevel {
  suave('Suave', 2, 1),
  equilibrado('Equilibrado', 4, 2),
  carro('Carro', 6, 3);

  final String label;

  /// Nivel objetivo (escala loudnessDb de YouTube; 0 = referencia).
  final double targetDb;

  /// Ganancia cuando la canción no trae su sonoridad (descargas viejas).
  final double fallbackDb;
  const NormalizeLevel(this.label, this.targetDb, this.fallbackDb);

  static NormalizeLevel parse(String? id) =>
      NormalizeLevel.values.where((l) => l.name == id).firstOrNull ?? NormalizeLevel.equilibrado;
}

/// v1.0.14 · Normalización por pista: con la sonoridad que reporta YouTube
/// ([loudnessDb]: positivo = más fuerte que la referencia) calcula la
/// ganancia del LoudnessEnhancer de Android para que todas las canciones
/// suenen parejas (sube las bajas; baja un poco las muy fuertes). El
/// limitador del efecto evita saturar.
class LoudnessPolicy {
  LoudnessPolicy._();
  static const double minGainDb = -4;
  static const double maxGainDb = 8;

  static double gainFor(double? loudnessDb, NormalizeLevel level, {bool enabled = true}) {
    if (!enabled) return 0;
    if (loudnessDb == null || loudnessDb.isNaN) return level.fallbackDb;
    final g = level.targetDb - loudnessDb;
    return g.clamp(minGainDb, maxGainDb).toDouble();
  }
}

/// Equalizer on top of Android's system effect. The UI always shows five
/// bands ([referenceHz]); each device band (count and frequencies vary by
/// phone) gets the curve interpolated at its centre frequency.
class EqualizerController extends ChangeNotifier {
  final AndroidEqualizer _eq;

  /// v1.0.14 · Efecto de sonoridad (normalización); null = sin normalizar.
  final AndroidLoudnessEnhancer? _loud;

  EqualizerController(this._eq, [this._loud]);

  static const List<double> referenceHz = [60, 230, 910, 3600, 14000];
  static const List<String> referenceLabels = ['60', '230', '910', '3.6k', '14k'];
  static const double _limitDb = 12;

  /// v1.0.14 · Presets de la Entrega 2 (+ «Personalizado»).
  static const List<EqPreset> presets = [
    EqPreset('plano', 'Plana', [0, 0, 0, 0, 0]),
    EqPreset('carro', 'Carro', [4, 2, -1, 2, 3]),
    EqPreset('graves', 'Bajo potente', [7, 4, 0, -1, 1]),
    EqPreset('urbano', 'Urbano / Reggaetón', [5, 3, -1, 1, 2]),
    EqPreset('pop', 'Pop', [-1, 2, 3, 1, -1]),
    EqPreset('rock', 'Rock', [4, 2, -1, 2, 4]),
    EqPreset('acustico', 'Vocal / Acústico', [-1, 1, 3, 3, 2]),
  ];

  /// Ids de versiones anteriores → preset actual.
  static const Map<String, String> legacyIds = {
    'voz': 'acustico',
    'electronica': 'urbano',
    'agudos': 'pop',
    'noche': 'plano',
  };
  static const String customId = 'personalizado';

  bool _enabled = false;
  String _presetId = 'plano';
  List<double> _custom = List.filled(5, 0);
  AndroidEqualizerParameters? _params;
  bool _loaded = false;
  bool _normalize = true;
  NormalizeLevel _level = NormalizeLevel.equilibrado;
  double? _trackLoudness;
  bool _loudEnabledApplied = false;

  bool get normalize => _normalize;
  NormalizeLevel get normalizeLevel => _level;

  /// Ganancia de normalización para la canción actual (dB).
  double get normalizeGainDb => LoudnessPolicy.gainFor(_trackLoudness, _level, enabled: _normalize);

  /// Estado serializable (archivo, respaldo y nube).
  Map<String, dynamic> toJson() => {
        'enabled': _enabled,
        'preset': _presetId,
        'custom': _custom,
        'normalize': _normalize,
        'normalize_level': _level.name,
      };

  /// Aplica un estado guardado (archivo o nube).
  void applyJson(Map<String, dynamic> data) {
    _enabled = data['enabled'] == true;
    final raw = (data['preset'] as String?) ?? 'plano';
    final id = legacyIds[raw] ?? raw;
    _presetId = (id == customId || presets.any((p) => p.id == id)) ? id : 'plano';
    final c = (data['custom'] as List?)?.map((e) => (e as num).toDouble()).toList();
    if (c != null && c.length == 5) _custom = c;
    if (data['normalize'] is bool) _normalize = data['normalize'] as bool;
    _level = NormalizeLevel.parse(data['normalize_level'] as String?);
    notifyListeners();
  }

  Future<void> setNormalize(bool value) async {
    _normalize = value;
    notifyListeners();
    _applyLoudness();
    _save();
  }

  void setNormalizeLevel(NormalizeLevel level) {
    _level = level;
    notifyListeners();
    _applyLoudness();
    _save();
  }

  /// La llama el reproductor al resolver cada canción.
  void setTrackLoudness(double? loudnessDb) {
    _trackLoudness = loudnessDb;
    _applyLoudness();
  }

  void _applyLoudness() {
    final loud = _loud;
    if (!supported || loud == null) return;
    final gain = normalizeGainDb;
    final on = _normalize && gain != 0;
    if (on != _loudEnabledApplied) {
      _loudEnabledApplied = on;
      unawaited(loud.setEnabled(on).catchError((_) {}));
    }
    if (on) unawaited(loud.setTargetGain(gain).catchError((_) {}));
  }

  bool get supported => Platform.isAndroid;
  bool get enabled => _enabled;
  String get presetId => _presetId;

  /// Device limits in dB (defaults until the player reports them).
  double get minDb => math.max(_params?.minDecibels ?? -_limitDb, -_limitDb);
  double get maxDb => math.min(_params?.maxDecibels ?? _limitDb, _limitDb);

  /// Curve currently selected (preset or custom), one value per reference band.
  List<double> get gains {
    if (_presetId == customId) return List.unmodifiable(_custom);
    return presets.firstWhere((p) => p.id == _presetId, orElse: () => presets.first).gainsDb;
  }

  String get presetName => _presetId == customId
      ? 'Personalizado'
      : presets.firstWhere((p) => p.id == _presetId, orElse: () => presets.first).name;

  Future<void> init() async {
    await _load();
    if (!supported) return;
    unawaited(_safeEnable(_enabled));
    _applyLoudness();
    // Band info arrives once the player is active (first song loaded).
    unawaited(_eq.parameters.then((p) {
      _params = p;
      notifyListeners();
      _apply();
    }).catchError((_) {}));
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    notifyListeners();
    if (supported) await _safeEnable(value);
    _apply();
    _save();
  }

  /// Recarga el archivo (tras restaurar desde la nube o un respaldo).
  Future<void> reload() async {
    _loaded = false;
    await _load();
    _apply();
    _applyLoudness();
  }

  void selectPreset(String id) {
    if (id == _presetId) return;
    if (id == customId) {
      _presetId = customId;
    } else {
      final preset = presets.where((p) => p.id == id).firstOrNull;
      if (preset == null) return;
      _presetId = id;
      _custom = List.of(preset.gainsDb); // start custom edits from here
    }
    if (!_enabled) {
      _enabled = true;
      if (supported) unawaited(_safeEnable(true));
    }
    notifyListeners();
    _apply();
    _save();
  }

  /// Moves one reference band; switches to the custom curve.
  void setBand(int index, double db) {
    if (index < 0 || index >= _custom.length) return;
    if (_presetId != customId) {
      _custom = List.of(gains);
      _presetId = customId;
    }
    _custom[index] = db.clamp(minDb, maxDb);
    if (!_enabled) {
      _enabled = true;
      if (supported) unawaited(_safeEnable(true));
    }
    notifyListeners();
    _apply();
  }

  /// Persist after a slider drag ends (avoids writing on every frame).
  void commitBands() => _save();

  /// Gain of the curve at [hz], interpolated on a log-frequency scale.
  double curveAt(double hz, [List<double>? curve]) {
    final g = curve ?? gains;
    final x = math.log(hz.clamp(20.0, 20000.0));
    final xs = referenceHz.map(math.log).toList();
    if (x <= xs.first) return g.first;
    if (x >= xs.last) return g.last;
    for (var i = 0; i < xs.length - 1; i++) {
      if (x <= xs[i + 1]) {
        final t = (x - xs[i]) / (xs[i + 1] - xs[i]);
        return g[i] + (g[i + 1] - g[i]) * t;
      }
    }
    return 0;
  }

  /// Some phones' AudioEffect throws "set/get parameter error" (busy or
  /// unsupported session): never let that crash the app.
  Future<void> _safeEnable(bool value) async {
    try {
      await _eq.setEnabled(value);
    } catch (_) {}
  }

  void _apply() {
    final p = _params;
    if (!supported || p == null) return;
    for (final band in p.bands) {
      // just_audio reports centre frequencies in Hz.
      final db = _enabled ? curveAt(band.centerFrequency).clamp(p.minDecibels, p.maxDecibels) : 0.0;
      unawaited(band.setGain(db.toDouble()).catchError((_) {}));
    }
  }

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/apolo_equalizer.json');
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final data = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      applyJson(data);
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode(toJson()));
      BackupDao.scheduleBackup(reason: 'equalizer');
    } catch (_) {}
  }
}
