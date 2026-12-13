import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../app/pulso_services.dart';
import '../dao/network_dao.dart';
import '../dao/playlist_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dao/track_dedupe.dart';
import '../dto/track_dto.dart';

/// Por qué la mezcla diaria corre (o no) ahora.
enum CarMixGate { run, disabled, offline, metered, tooSoon, lowSpace }

/// v1.0.13 · Reglas puras de la «Mezcla diaria del carro en Wi-Fi»
/// (probadas en tests): modo conservador por defecto.
class CarMixPolicy {
  CarMixPolicy._();

  static const int maxTracks = 20;
  static const Duration interval = Duration(hours: 24);

  /// Espacio que siempre se deja libre en el teléfono.
  static const int reserveBytes = 800 * 1024 * 1024;

  /// Tamaño estimado de una canción descargada.
  static const int perTrackBytes = 8 * 1024 * 1024;

  static const int maxPerArtist = 2;

  /// ¿Toca armar / descargar la mezcla ahora? Solo con Wi-Fi sin medición
  /// (nunca datos móviles), máx. 1 vez cada 24 h y con espacio.
  static CarMixGate decide({
    required bool enabled,
    required NetworkStatus net,
    required DateTime now,
    DateTime? lastRun,
    int freeBytes = -1,
  }) {
    if (!enabled) return CarMixGate.disabled;
    if (!net.connected) return CarMixGate.offline;
    if (net.metered) return CarMixGate.metered;
    if (lastRun != null && now.difference(lastRun) < interval) {
      return CarMixGate.tooSoon;
    }
    if (freeBytes >= 0 && budget(freeBytes) <= 0) return CarMixGate.lowSpace;
    return CarMixGate.run;
  }

  /// Cuántas canciones caben respetando la reserva (-1 = no se sabe →
  /// tope normal).
  static int budget(int freeBytes, {int max = maxTracks}) {
    if (freeBytes < 0) return max;
    final usable = freeBytes - reserveBytes;
    if (usable <= 0) return 0;
    return math.min(max, usable ~/ perTrackBytes);
  }

  /// Arma la mezcla fresca: intercala favoritas e historial con
  /// descubrimientos del perfil, sin repetir lo de ayer, sin bloqueadas /
  /// «No me gusta», sin duplicados y con máx. 2 por artista.
  static List<TrackDto> pick({
    required List<TrackDto> familiar,
    required List<TrackDto> fresh,
    Set<String> yesterdayIds = const {},
    bool Function(TrackDto)? isExcluded,
    int limit = maxTracks,
    int seed = 1,
  }) {
    final rng = math.Random(seed);
    final a = [...familiar]..shuffle(rng);
    final b = [...fresh]..shuffle(rng);
    final out = <TrackDto>[];
    final ids = <String>{};
    final keys = <String>{};
    final perArtist = <String, int>{};
    bool ok(TrackDto t) {
      if (t.id.isEmpty || t.video || t.isLocal) return false;
      if (yesterdayIds.contains(t.id)) return false;
      if (isExcluded?.call(t) ?? false) return false;
      if (ids.contains(t.id)) return false;
      if (keys.contains(TrackDedupe.titleArtistKey(t))) return false;
      final art = t.artists.isEmpty
          ? ''
          : TrackDedupe.normalize(t.artists.first.name);
      if (art.isNotEmpty && (perArtist[art] ?? 0) >= maxPerArtist) {
        return false;
      }
      return true;
    }

    void add(TrackDto t) {
      out.add(t);
      ids.add(t.id);
      keys.add(TrackDedupe.titleArtistKey(t));
      final art = t.artists.isEmpty
          ? ''
          : TrackDedupe.normalize(t.artists.first.name);
      if (art.isNotEmpty) perArtist[art] = (perArtist[art] ?? 0) + 1;
    }

    var i = 0, j = 0;
    // 2 conocidas : 1 descubrimiento (el carro pide algo seguro).
    while (out.length < limit && (i < a.length || j < b.length)) {
      for (var k = 0; k < 2 && i < a.length && out.length < limit; k++) {
        final t = a[i++];
        if (ok(t)) add(t);
      }
      while (j < b.length && out.length < limit) {
        final t = b[j++];
        if (ok(t)) {
          add(t);
          break;
        }
      }
    }
    return out;
  }

  /// Canciones de mezclas viejas que se pueden borrar: solo las que la
  /// propia mezcla descargó ([owned]), que no están en la de hoy y que el
  /// usuario NO guardó (Me gusta, Favoritos, playlists o descarga manual).
  static Set<String> rotation({
    required Set<String> owned,
    required Set<String> todayIds,
    required bool Function(String id) keptByUser,
  }) => {
    for (final id in owned)
      if (!todayIds.contains(id) && !keptByUser(id)) id,
  };
}

/// v1.0.13 · Mezcla diaria del carro: con la app abierta y Wi-Fi, una vez
/// al día arma una mezcla fresca del perfil, baja lo que falte (hasta 20),
/// pre-cachea voces del DJ y rota lo viejo que el usuario no guardó.
/// Aparece en «Sin conexión» y en Android Auto («Mezcla diaria del carro»).
class CarDailyMixService extends ChangeNotifier {
  CarDailyMixService._();
  static final CarDailyMixService I = CarDailyMixService._();

  static const String title = 'Mezcla diaria del carro';

  bool _enabled = true;
  DateTime? _lastRun;
  List<TrackDto> _today = const [];
  Set<String> _yesterday = const {};
  final Set<String> _owned = {};
  bool _working = false;
  String? _status;
  Timer? _timer;
  bool _loaded = false;

  /// Prefetch de voces del DJ (lo conecta main con DjController).
  Future<int> Function(List<TrackDto> tracks)? prefetchVoice;

  bool get enabled => _enabled;
  bool get working => _working;
  String? get status => _status;
  DateTime? get lastRun => _lastRun;

  /// Canciones de hoy (todas) y las que ya están en el teléfono.
  List<TrackDto> get tracks => List.unmodifiable(_today);
  List<TrackDto> get readyTracks {
    if (!PulsoServices.ready) return const [];
    final dl = PulsoServices.I.downloads;
    return [
      for (final t in _today)
        if (dl.isDownloaded(t.id)) t,
    ];
  }

  static Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/pulso_car_mix.json',
  );

  Future<void> init() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        _enabled = j['enabled'] as bool? ?? true;
        final lr = j['last_run'] as String?;
        _lastRun = lr == null ? null : DateTime.tryParse(lr);
        _today = [
          for (final m in (j['today'] as List? ?? const []).whereType<Map>())
            if (_safe(m) case final t?) t,
        ];
        _yesterday = {
          ...(j['yesterday'] as List? ?? const []).whereType<String>(),
        };
        _owned.addAll((j['owned'] as List? ?? const []).whereType<String>());
      }
    } catch (_) {}
    notifyListeners();
    _timer = Timer.periodic(
      const Duration(minutes: 30),
      (_) => unawaited(maybeRun()),
    );
    // Deja arrancar la app (y Android Auto) antes de mirar la red.
    Timer(const Duration(seconds: 45), () => unawaited(maybeRun()));
  }

  static TrackDto? _safe(Map m) {
    try {
      return TrackDto.fromJson(Map<String, dynamic>.from(m));
    } catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(
        jsonEncode({
          'enabled': _enabled,
          'last_run': _lastRun?.toIso8601String(),
          'today': [for (final t in _today) t.toJson()],
          'yesterday': _yesterday.toList(),
          'owned': _owned.toList(),
        }),
      );
    } catch (_) {}
  }

  void setEnabled(bool v) {
    _enabled = v;
    _status = v ? 'Activada: se arma sola con Wi-Fi.' : 'Desactivada.';
    notifyListeners();
    unawaited(_save());
    if (v) unawaited(maybeRun());
  }

  bool _foreground() {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  bool _keptByUser(String id) {
    if (!PulsoServices.ready) return true;
    final s = PulsoServices.I;
    if (TasteSignals.I.isLiked(id)) return true;
    if (s.playlists.isFavorite(id)) return true;
    for (final p in s.playlists.playlists) {
      if (p.tracks.any((t) => t.id == id)) return true;
    }
    return false;
  }

  /// Corre si toca (Wi-Fi, 24 h, espacio, app abierta). [force] ignora
  /// solo las 24 h (botón «Actualizar ahora»); nunca ignora el Wi-Fi.
  Future<void> maybeRun({bool force = false}) async {
    if (_working || !PulsoServices.ready || !_foreground()) return;
    final net = await NetworkDao.status();
    final free = await NetworkDao.freeBytes();
    final gate = CarMixPolicy.decide(
      enabled: _enabled,
      net: net,
      now: DateTime.now(),
      lastRun: force ? null : _lastRun,
      freeBytes: free,
    );
    if (gate != CarMixGate.run) {
      if (gate == CarMixGate.metered && force) {
        _status = 'Esperando Wi-Fi (no usa datos móviles).';
        notifyListeners();
      } else if (gate == CarMixGate.lowSpace) {
        _status = 'Poco espacio libre: la mezcla espera.';
        notifyListeners();
      }
      return;
    }
    _working = true;
    _status = 'Armando tu mezcla del carro…';
    notifyListeners();
    try {
      final s = PulsoServices.I;
      final familiar = <TrackDto>[
        ...TasteSignals.I.likedTracks,
        for (final p in s.playlists.playlists)
          if (p.id == PlaylistDao.favoritesId) ...p.tracks,
        ...s.history.recentTracks(limit: 80),
      ];
      final fresh = <TrackDto>[...?s.discovery?.freshPool];
      final limit = CarMixPolicy.budget(free);
      final mix = CarMixPolicy.pick(
        familiar: familiar,
        fresh: fresh,
        yesterdayIds: {for (final t in _today) t.id, ..._yesterday},
        isExcluded: (t) =>
            TasteSignals.I.isDisliked(t.id) || TasteSignals.I.isBlocked(t),
        limit: limit,
        seed: DateTime.now().millisecondsSinceEpoch & 0x3fffffff,
      );
      if (mix.isEmpty) {
        _status = 'Escucha un poco más y la mezcla se arma sola.';
        return;
      }
      _yesterday = {for (final t in _today) t.id};
      _today = mix;
      notifyListeners();
      // Descarga lo que falte, una a la vez y solo mientras siga en Wi-Fi.
      final dl = s.downloads;
      var done = 0;
      for (final t in mix) {
        if (dl.isDownloaded(t.id)) {
          done++;
          continue;
        }
        final n = await NetworkDao.status();
        if (!n.connected || n.metered) break;
        await dl.downloadTrack(t);
        if (dl.isDownloaded(t.id)) {
          _owned.add(t.id);
          done++;
          _status = 'Descargando mezcla del carro ($done/${mix.length})…';
          notifyListeners();
        }
      }
      // Voces del DJ que falten (si hay red).
      try {
        await prefetchVoice?.call(mix);
      } catch (_) {}
      // Rota lo viejo que la mezcla bajó y el usuario no guardó.
      final todayIds = {for (final t in mix) t.id};
      final drop = CarMixPolicy.rotation(
        owned: _owned,
        todayIds: todayIds,
        keptByUser: _keptByUser,
      );
      for (final id in drop) {
        try {
          await dl.deleteDownload(id);
        } catch (_) {}
        _owned.remove(id);
      }
      // Lo que el usuario guardó deja de ser «de la mezcla» (no se borra).
      _owned.removeWhere(_keptByUser);
      _lastRun = DateTime.now();
      _status = 'Lista: $done de ${mix.length} canciones en el teléfono.';
    } catch (_) {
      _status = 'No se pudo armar la mezcla ahora; se reintenta luego.';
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
