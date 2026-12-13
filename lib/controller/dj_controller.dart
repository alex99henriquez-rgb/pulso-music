import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart';

import '../app/pulso_services.dart';
import '../dao/dj_history.dart';
import '../dao/dj_modes.dart';
import '../dao/no_fit.dart';
import '../dao/dj_scripts.dart';
import '../dao/dj_sets.dart';
import '../dao/dj_voice.dart';
import '../dao/forgotten_hits.dart';
import '../dao/home_blocks.dart';
import '../dao/listening_context.dart';
import '../dao/music_styles.dart';
import '../dao/network_dao.dart';
import '../dao/playlist_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/track_dto.dart';
import 'discovery_controller.dart';
import 'play_history_controller.dart';
import 'player_controller.dart';
import 'playlist_controller.dart';

/// Presets del mezclador: cuánto se funde una canción con la siguiente.
enum DjMixPreset {
  suave('Suave', 'Transiciones largas y relajadas', 9, CupertinoIcons.wind),
  club('Club', 'Mezcla rápida, sin silencios', 5, CupertinoIcons.waveform_path),
  radio(
    'Radio',
    'Cambio corto y limpio',
    2,
    CupertinoIcons.antenna_radiowaves_left_right,
  ),
  sinMezcla('Sin mezcla', 'Una canción tras otra', 0, CupertinoIcons.pause);

  final String label;
  final String description;
  final int seconds;
  final IconData icon;
  const DjMixPreset(this.label, this.description, this.seconds, this.icon);

  static DjMixPreset? forSeconds(int s) {
    for (final p in values) {
      if (p.seconds == s) return p;
    }
    return null;
  }
}

/// Ambientes de las sesiones DJ (estilo "DJ" de Spotify).
enum DjVibe {
  mezcla(
    'Tu mezcla',
    'Favoritas, olvidadas y descubrimientos',
    CupertinoIcons.play_circle_fill,
    [Color(0xFFFF4D6D), Color(0xFF7C3AED)],
    [],
  ),
  energia(
    'Energía',
    'Para moverte y entrenar',
    CupertinoIcons.bolt_fill,
    [Color(0xFFFF2D55), Color(0xFFFF8A00)],
    [
      'éxitos para entrenar',
      'reggaeton energía',
      'electro pop hits',
      'rock para correr',
      'música urbana bailable',
    ],
  ),
  chill(
    'Chill',
    'Relajado, para bajar revoluciones',
    CupertinoIcons.moon_stars_fill,
    [Color(0xFF00C2FF), Color(0xFF7C3AED)],
    [
      'chill vibes',
      'lofi relajante',
      'acústico tranquilo',
      'r&b suave',
      'indie chill',
    ],
  ),
  nostalgia(
    'Nostalgia',
    'Lo que escuchabas antes y clásicos',
    CupertinoIcons.time_solid,
    [Color(0xFFE9C46A), Color(0xFFE11D8F)],
    [
      'éxitos de los 2000',
      'clásicos de los 90',
      'baladas en español clásicas',
      'reggaeton old school',
      'rock en español clásico',
    ],
  ),
  descubrimiento(
    'Descubrimiento',
    'Música nueva cerca de tus gustos',
    CupertinoIcons.compass_fill,
    [Color(0xFF34C759), Color(0xFF00C2FF)],
    [
      'nuevos lanzamientos',
      'novedades latinas',
      'artistas emergentes',
      'nueva música pop',
    ],
  ),
  favoritas(
    'Tus favoritas',
    'Lo que más escuchas, sin parar',
    CupertinoIcons.heart_fill,
    [Color(0xFFFF2D55), Color(0xFF7C3AED)],
    [],
  ),
  fiesta(
    'Modo Fiesta',
    'Pura fiesta, de principio a fin',
    CupertinoIcons.sparkles,
    [Color(0xFFE11D8F), Color(0xFFFFC300)],
    [
      'fiesta latina',
      'perreo',
      'cumbia para bailar',
      'música para fiesta',
      'merengue y salsa bailable',
    ],
  );

  final String label;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final List<String> queries;
  const DjVibe(this.label, this.subtitle, this.icon, this.colors, this.queries);
}

/// Una canción del set actual para la vista previa.
class DjPreviewItem {
  final TrackDto track;
  final DjReason reason;
  final bool isCurrent;
  final bool played;
  final int queueIndex; // -1 si ya no está en la cola
  const DjPreviewItem({
    required this.track,
    required this.reason,
    required this.isCurrent,
    required this.played,
    required this.queueIndex,
  });
}

/// DJ Pulso (v1.0.7): arma y reproduce **sets temáticos de 4–5 canciones**
/// con un motivo real (tus más repetidas, joyas nuevas, olvidadas, tu lado
/// prendido, un estilo concreto…), los presenta con frases naturales (con
/// voz, solo texto o en silencio) y deja cambiar de vibra con un toque.
///
/// El motor de sets (`DjSetEngine`) es puro y está probado aparte; este
/// controlador solo junta los datos del usuario (`TasteSignals`, historial,
/// `DiscoveryController`, `ForgottenHits`, `MusicStyles`), reproduce y habla
/// con audio ducking seguro.
class DjController extends ChangeNotifier {
  final YtmDao _ytm;
  final PlayerController _player;
  final PlayHistoryController _history;
  final PlaylistController _playlists;
  final DjSpeaker _speaker;
  final Random _rng = Random();
  final DjPhraseMemory _memory = DjPhraseMemory();
  late final DjVoicePipeline _voice;

  DjController(
    this._ytm,
    this._player,
    this._history,
    this._playlists, {
    DjSpeaker? speaker,
  }) : _speaker = speaker ?? HybridDjSpeaker.standard() {
    // v1.0.10: voz humana (ElevenLabs) con caché local → Worker → clip
    // empaquetado; la música baja a 0.22 y siempre se restaura.
    _voice = DjVoicePipeline(
      speaker: _speaker,
      duck: () => _player.duckVolume(level: DjVoicePipeline.duckLevel),
      restore: _player.restoreFromDuck,
      mode: () => _voiceMode,
    );
    _player.addListener(_onPlayer);
    unawaited(
      DjPrefs.load().then((p) {
        _voiceMode = p.voiceMode;
        _variety = p.variety;
        notifyListeners();
      }),
    );
  }

  DjVibe? _vibe;
  bool _building = false;
  bool _changing = false;
  bool _speaking = false;
  String? _error;
  String? _announcement;
  String? _notice;
  bool _offline = false;
  int _gen = 0;
  DjVoiceMode _voiceMode = DjVoiceMode.voice;

  // Sesión por sets.
  final List<DjSet> _sets = [];
  final Set<String> _used = {};
  final List<String> _recentKeys = [];
  int _serial = 0;
  DjSet? _lastEntered;
  bool _firstIntroPending = false;
  bool _aheadBuilding = false;
  int _aheadFailedSerial = -1;
  bool _voiceWarned = false;
  DjPalette? _pendingPalette;

  DjPools? _poolsCache;
  DateTime? _poolsAt;
  bool _poolsOnline = true;
  final List<TrackDto> _extras = [];
  final Set<String> _extraQueries = {};

  final Set<String> _styleLoaded = {};

  // v1.0.11 · memoria entre sesiones (aperturas y canciones recientes).
  DjHistory _djHistory = DjHistory();
  bool _historyLoaded = false;
  Timer? _historySave;
  String? _lastPlayedId;

  Future<void> _ensureHistory() async {
    if (_historyLoaded) return;
    _djHistory = await DjHistoryStore.load();
    _historyLoaded = true;
  }

  void _saveHistorySoon() {
    _historySave?.cancel();
    _historySave = Timer(const Duration(seconds: 3), () {
      unawaited(DjHistoryStore.save(_djHistory));
    });
  }

  /// v1.0.11 · Con qué arranca «Empezar DJ»: pesa tus más repetidas, pero
  /// también tu estilo principal, olvidadas y nuevas, y nunca repite el
  /// arranque de la sesión anterior (si hay alternativas).
  DjRequest _pickStart(DjPools pools) {
    final options = <(DjRequest, double)>[
      (const DjRequest(DjKind.favorites), 1.0),
      if (pools.clusters.isNotEmpty)
        (DjRequest(DjKind.style, styleId: pools.clusters.first.style.id), 0.8),
      if (pools.forgotten.length >= 4)
        (const DjRequest(DjKind.forgotten), 0.55),
      if (pools.fresh.length >= 4) (const DjRequest(DjKind.fresh), 0.5),
    ];
    final last = _djHistory.lastStart;
    final pool = options.length > 1
        ? options.where((o) => o.$1.key != last).toList()
        : options;
    final keyed = [
      for (final o in pool)
        (o.$1, pow(_rng.nextDouble().clamp(1e-9, 1.0), 1 / o.$2).toDouble()),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return keyed.first.$1;
  }

  /// Contexto de escucha (para leer los saltos según estilo / ánimo).
  void _syncContext(DjSet set) {
    final key = switch (set.kind) {
      DjKind.style || DjKind.energy || DjKind.relax => set.key,
      _ => null,
    };
    if (key == null) {
      ListeningContext.clear();
      return;
    }
    ListeningContext.set(
      ListenContext(
        key,
        styleId: set.kind == DjKind.style ? set.styleId : null,
      ),
      [for (final t in set.tracks) t.track.id],
    );
  }

  // ------------------------------------ v1.0.13 · variedad y actividad

  DjVariety _variety = DjVariety.balanced;
  DjActivity? _activity;

  /// Nivel de variedad (persistente): familiar / equilibrado / descubrir.
  DjVariety get variety => _variety;

  /// Modo de actividad activo (Manejo, Enfoque, Entreno, Chill) o null =
  /// automático por hora del día.
  DjActivity? get activity => _activity;

  /// Perfil de energía que el DJ busca ahora (para mostrarlo).
  DjEnergyProfile get energyProfile =>
      _activity?.energy ??
      DjEnergyProfile.forHour(_hour, setIndex: _sets.length);

  DjTuning get _tuning => DjTuning(
    variety: _variety,
    energy: DjEnergyProfile.forHour(_hour, setIndex: _sets.length),
    activity: _activity,
  );

  void setVariety(DjVariety v) {
    if (v == _variety) return;
    _variety = v;
    notifyListeners();
    unawaited(DjPrefs.save(variety: v));
  }

  /// Inicia (o cambia a) un modo de actividad.
  Future<void> startActivity(DjActivity a) {
    _activity = a;
    if (active) return changeVibra(request: a.firstRequest);
    return _startSession(first: a.firstRequest);
  }

  /// Vuelve al modo automático por hora (sin reiniciar la sesión).
  void clearActivity() {
    if (_activity == null) return;
    _activity = null;
    notifyListeners();
  }

  /// v1.0.13 · «No encaja aquí»: la canción sale de esta sesión (y de este
  /// estilo / ánimo) sin tocar tu gusto global; salta y recalcula la cola.
  Future<void> noFit() async {
    final t = _player.currentTrack;
    if (t == null) return;
    _used.add(t.id);
    final cur = currentSet;
    await _player.noFitCurrent(fallbackContextKey: cur?.key ?? NoFit.sessionKey);
    _notice = 'Listo: «${t.title}» no vuelve en esta sesión (tu gusto no cambia).';
    notifyListeners();
  }

  /// v1.0.13 · Pre-caché de voces del DJ para la mezcla del carro: arma
  /// sets de prueba con esas canciones y guarda sus frases (sin sonar).
  Future<int> prefetchVoiceFor(List<TrackDto> tracks) async {
    if (!_voiceMode.speaks || tracks.length < 4) return 0;
    final pools = DjPools(favorites: tracks, fresh: tracks.reversed.toList());
    var ok = 0;
    for (final kind in const [DjKind.favorites, DjKind.energy, DjKind.relax]) {
      final set = DjSetEngine.build(
        DjRequest(kind),
        pools,
        filters: DjFilters(
          isBlocked: (_) => false,
          trackScore: (_) => 0,
          energy: HomeEnergy.score,
        ),
        seed: _rng.nextInt(1 << 30),
        minTracks: 2,
      );
      if (set == null) continue;
      for (final line in [
        DjScripts.intro(set, name: _userName, hour: _hour, first: true, rng: _rng),
        DjScripts.transition(set, hour: _hour, rng: _rng),
      ]) {
        try {
          if (await _speaker.prefetch(line)) ok++;
        } catch (_) {}
      }
    }
    return ok;
  }

  DjVibe? get vibe => _vibe;
  bool get building => _building;
  bool get changing => _changing;
  bool get speaking => _speaking;
  String? get error => _error;
  bool get offline => _offline;
  DjVoiceMode get voiceMode => _voiceMode;

  /// Aviso de poca variedad o de un set que no se pudo armar.
  String? get notice => _notice;

  /// Frase actual del DJ (solo si el modo la muestra).
  String? get announcement => _voiceMode.showsText ? _announcement : null;

  int get crossfadeSeconds => _player.settings.crossfadeSeconds;
  DjMixPreset? get preset => DjMixPreset.forSeconds(crossfadeSeconds);

  void setPreset(DjMixPreset p) {
    _player.setCrossfade(p.seconds);
    notifyListeners();
  }

  void setCrossfade(int seconds) {
    _player.setCrossfade(seconds);
    notifyListeners();
  }

  // ------------------------------------------------------------ Estado de UI

  /// Set que suena ahora (por la canción actual), o null si el DJ no está
  /// activo (el usuario puso otra cosa).
  DjSet? get currentSet {
    final id = _player.currentTrack?.id;
    if (id == null) return null;
    for (var i = _sets.length - 1; i >= 0; i--) {
      if (_sets[i].indexOf(id) >= 0) return _sets[i];
    }
    return null;
  }

  bool get active => currentSet != null;

  int get positionInSet {
    final s = currentSet;
    final id = _player.currentTrack?.id;
    if (s == null || id == null) return 0;
    return s.indexOf(id).clamp(0, s.length - 1);
  }

  String? get progressLabel {
    final s = currentSet;
    return s?.progressLabel(positionInSet);
  }

  DjPalette get palette =>
      currentSet?.palette ?? _pendingPalette ?? DjPalette.mezcla;

  /// Canciones del set actual con su etiqueta de motivo.
  List<DjPreviewItem> get preview {
    final s = currentSet;
    if (s == null) return const [];
    final cur = positionInSet;
    final queue = _player.queue;
    return [
      for (var i = 0; i < s.tracks.length; i++)
        DjPreviewItem(
          track: s.tracks[i].track,
          reason: s.tracks[i].reason,
          isCurrent: i == cur,
          played: i < cur,
          queueIndex: queue.indexWhere((t) => t.id == s.tracks[i].track.id),
        ),
    ];
  }

  /// Estilos reales del usuario para los chips (ids de `MusicStyles`).
  List<MusicStyle> get userStyles {
    final d = PulsoServices.ready ? PulsoServices.I.discovery : null;
    if (d == null) return const [];
    try {
      return [for (final c in d.styles.clusters) c.style];
    } catch (_) {
      return const [];
    }
  }

  Future<void> jumpToPreview(DjPreviewItem item) async {
    if (item.queueIndex < 0 || item.isCurrent) return;
    await _player.jumpToIndex(item.queueIndex);
  }

  // ---------------------------------------------------------------- Voz

  Future<void> setVoiceMode(DjVoiceMode mode) async {
    if (mode == _voiceMode) return;
    _voiceMode = mode;
    if (!mode.speaks) {
      _speechId++;
      unawaited(_speaker.stop());
    }
    notifyListeners();
    await DjPrefs.save(voiceMode: mode);
  }

  int _speechId = 0;
  Future<void> _speechChain = Future.value();

  /// Habla [text] con ducking (solo en modo «Con voz»). Devuelve true si el
  /// TTS habló. Las frases se encolan: una nueva corta a la anterior.
  Future<bool> say(
    String text, {
    DjVoiceCue? cue,
    Duration? cap,
    Duration? netTimeout,
    Duration maxWait = const Duration(seconds: 10),
  }) {
    if (!_voiceMode.speaks) return Future.value(false);
    final id = ++_speechId;
    unawaited(_speaker.stop());
    final c = Completer<bool>();
    _speechChain = _speechChain.then((_) async {
      try {
        c.complete(await _sayNow(id, text, cue, cap, netTimeout, maxWait));
      } catch (_) {
        if (!c.isCompleted) c.complete(false);
      }
    });
    return c.future;
  }

  Future<bool> _sayNow(
    int id,
    String text,
    DjVoiceCue? cue,
    Duration? cap,
    Duration? netTimeout,
    Duration maxWait,
  ) async {
    if (id != _speechId || !_voiceMode.speaks) return false;
    final spoke = await _voice.run(
      text,
      cue: cue,
      cap: cap,
      netTimeout: netTimeout,
      // Solo se habla con la canción sonando de verdad (nada cargando ni
      // fundiéndose): así el ducking es seguro.
      ready: () async {
        final deadline = DateTime.now().add(maxWait);
        while (!_player.canDuck) {
          if (DateTime.now().isAfter(deadline) || id != _speechId) {
            return false;
          }
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        return id == _speechId;
      },
      onStart: () {
        _speaking = true;
        notifyListeners();
      },
    );
    if (id == _speechId && _speaking) {
      _speaking = false;
      notifyListeners();
    }
    if (!spoke && id == _speechId && !_voiceWarned && _voiceMode.speaks) {
      _voiceWarned = true;
      _player.showNotice(
        'No pude reproducir la voz del DJ: te muestro lo que dice en pantalla.',
      );
    }
    return spoke;
  }

  // ------------------------------------------------------------ Arranque

  /// Cambia a otra vibra al azar (distinta de la actual): «Cambiar vibra».
  Future<void> changeVibe() => changeVibra();

  /// «Empezar DJ»: arranca con tus más repetidas y rota los sets.
  Future<void> start() {
    _activity = null;
    return _startSession();
  }

  Future<void> startVibe(DjVibe vibe) {
    _activity = null;
    return _startSession(
      first: switch (vibe) {
        DjVibe.mezcla => null,
        DjVibe.energia || DjVibe.fiesta => const DjRequest(DjKind.energy),
        DjVibe.chill => const DjRequest(DjKind.relax),
        DjVibe.nostalgia => const DjRequest(DjKind.forgotten),
        DjVibe.descubrimiento => const DjRequest(DjKind.fresh),
        DjVibe.favoritas => const DjRequest(DjKind.favorites),
      },
      vibe: vibe,
    );
  }

  /// Chips: pide un set concreto (cambia al instante si el DJ ya suena).
  Future<void> request(DjRequest r) {
    if (active) return changeVibra(request: r);
    return _startSession(first: r);
  }

  DjFilters get _filters {
    final now = DateTime.now();
    final h = _djHistory;
    return DjFilters(
      isBlocked: TasteSignals.I.isBlocked,
      trackScore: TasteSignals.I.trackAffinity,
      energy: HomeEnergy.score,
      recentPenalty: (id) => h.penalty(id, now),
      isRecentOpener: h.isRecentOpener,
      avoidInContext: ContextSkips.I.contains,
    );
  }

  int get _hour => DateTime.now().hour;

  String? get _userName {
    try {
      return DjScripts.cleanName(PulsoServices.I.profiles.activeProfile.name);
    } catch (_) {
      return null;
    }
  }

  DjVibe _vibeFor(DjSet s) => switch (s.kind) {
    DjKind.favorites => DjVibe.favoritas,
    DjKind.fresh || DjKind.noRepeat => DjVibe.descubrimiento,
    DjKind.forgotten => DjVibe.nostalgia,
    DjKind.energy => DjVibe.energia,
    DjKind.relax => DjVibe.chill,
    DjKind.style => DjVibe.mezcla,
  };

  Future<void> _startSession({DjRequest? first, DjVibe? vibe}) async {
    final gen = ++_gen;
    _notice = null;
    _vibe = vibe ?? DjVibe.mezcla;
    _building = true;
    _error = null;
    _announcement = null;
    _pendingPalette =
        _activity?.palette ??
        (first == null ? DjPalette.mezcla : DjPalette.forRequest(first));
    _speechId++;
    unawaited(_speaker.stop());
    _sets.clear();
    _used.clear();
    _recentKeys.clear();
    _lastEntered = null;
    _poolsCache = null;
    _styleLoaded.clear();
    notifyListeners();
    try {
      await _ensureHistory();
      final net = await NetworkDao.status();
      _offline = !net.connected;
      var pools = await _gatherPools(
        online: !_offline,
        party: vibe == DjVibe.fiesta,
        styleId: first?.kind == DjKind.style ? first?.styleId : null,
      );
      if (gen != _gen) return;
      final start = first ?? _pickStart(pools);
      if (first == null && start.kind == DjKind.style && !_offline) {
        pools = await _gatherPools(online: true, styleId: start.styleId);
        if (gen != _gen) return;
      }
      DjSet? set;
      for (final min in const [4, 3, 2, 1]) {
        set = DjSetEngine.nextSet(
          pools,
          filters: _filters,
          hour: _hour,
          seed: _rng.nextInt(1 << 30),
          serial: ++_serial,
          minTracks: min,
          tuning: _tuning,
          first: start,
        );
        if (set != null) break;
      }
      if (set == null) {
        _error = _offline
            ? 'Sin internet y sin canciones descargadas: descarga algunas (o activa Descarga inteligente) para usar el DJ sin conexión.'
            : 'No pude armar la sesión. Revisa tu conexión e intenta de nuevo.';
        return;
      }
      if (_offline) {
        _notice =
            'Sin conexión: el DJ mezcla solo lo que tienes en el teléfono.';
      }
      if (_player.settings.crossfadeSeconds == 0) {
        _player.setCrossfade(
          set.kind == DjKind.relax
              ? DjMixPreset.suave.seconds
              : DjMixPreset.club.seconds,
        );
      }
      _commit(set);
      _firstIntroPending = true;
      _djHistory.recordStart(set.key);
      _djHistory.recordOpener(set.plainTracks.first.id);
      _saveHistorySoon();
      _syncContext(set);
      await _player.playQueue(set.plainTracks);
      unawaited(DjPrefs.save(lastVibe: _vibeFor(set).name));
    } catch (_) {
      if (gen == _gen) {
        _error =
            'No pude armar la sesión. Revisa tu conexión e intenta de nuevo.';
      }
    } finally {
      if (gen == _gen) {
        _building = false;
        _pendingPalette = null;
        notifyListeners();
      }
    }
  }

  void _commit(DjSet set) {
    _sets.add(set);
    for (final t in set.tracks) {
      _used.add(t.track.id);
    }
    // La memoria de sets solo guarda los últimos para rotar.
    if (_sets.length > 24) _sets.removeRange(0, _sets.length - 24);
  }

  // ----------------------------------------------------------- Cambiar vibra

  /// «Cambiar vibra» (1 toque): baja el volumen suave, dice una frase corta,
  /// y salta de inmediato a otro set — nunca el que acabas de saltar. Con
  /// [request] va directo al set pedido (chips).
  Future<void> changeVibra({DjRequest? request}) async {
    if (_changing || _building) return;
    final gen = ++_gen;
    _changing = true;
    _error = null;
    _notice = null;
    notifyListeners();
    try {
      final net = await NetworkDao.status();
      _offline = !net.connected;
      await _ensureHistory();
      final pools = await _gatherPools(
        online: !_offline,
        styleId: request?.kind == DjKind.style ? request?.styleId : null,
      );
      final cur = currentSet;
      final curKey = cur?.key;
      final used = {..._used};
      DjSet? next;
      for (final min in const [4, 3, 2]) {
        if (request != null) {
          next = DjSetEngine.build(
            request,
            pools,
            filters: _filters,
            used: used,
            seed: _rng.nextInt(1 << 30),
            serial: ++_serial,
            minTracks: min,
            tuning: _tuning,
          );
        } else {
          next = DjSetEngine.nextSet(
            pools,
            filters: _filters,
            used: used,
            currentKey: curKey,
            recentKeys: _recentKeys,
            hour: _hour,
            seed: _rng.nextInt(1 << 30),
            serial: ++_serial,
            minTracks: min,
            tuning: _tuning,
          );
        }
        if (next != null) break;
      }
      if (next == null || gen != _gen) {
        if (next == null) {
          _notice = request == null
              ? 'No encontré más canciones nuevas para otro set ahora. Sigo con este.'
              : 'Aún no tengo suficientes canciones para eso. Sigo con este set.';
        }
        return;
      }
      _pendingPalette = next.palette;
      final line = DjScripts.transition(
        next,
        hour: _hour,
        memory: _memory,
        rng: _rng,
      );
      _announcement = line;
      notifyListeners();
      // Habla (con ducking) sobre la canción actual; en «Solo texto» y
      // «Silencioso» salta de inmediato.
      if (_voiceMode.speaks) {
        await say(
          line,
          cue: DjVoiceCue.transition(to: next.kind, styleId: next.styleId),
          cap: const Duration(milliseconds: 6500),
          netTimeout: const Duration(seconds: 2),
          maxWait: const Duration(seconds: 1),
        );
      }
      if (gen != _gen) return;
      _commit(next);
      _vibe = _vibeFor(next);
      _djHistory.recordOpener(next.plainTracks.first.id);
      _saveHistorySoon();
      _syncContext(next);
      await _player.playQueue(next.plainTracks);
      unawaited(DjPrefs.save(lastVibe: _vibe!.name));
    } catch (_) {
      if (gen == _gen) _notice = 'No pude cambiar de vibra. Intenta de nuevo.';
    } finally {
      if (gen == _gen) {
        _changing = false;
        _pendingPalette = null;
        notifyListeners();
      }
    }
  }

  // ------------------------------------------------ Seguimiento de la cola

  void _onPlayer() {
    if (_sets.isEmpty) return;
    final set = currentSet;
    if (set == null) {
      if (_lastEntered != null && !_building && !_changing) {
        _lastEntered = null; // el usuario puso otra cosa: el DJ se desactiva
        ListeningContext.clear();
        notifyListeners();
      }
      return;
    }
    final playingId = _player.currentTrack?.id;
    if (playingId != null && playingId != _lastPlayedId) {
      _lastPlayedId = playingId;
      _djHistory.recordPlayed(playingId, DateTime.now());
      _saveHistorySoon();
    }
    if (!identical(set, _lastEntered)) {
      _lastEntered = set;
      _enterSet(set);
    }
    unawaited(_ensureAhead(set));
  }

  void _enterSet(DjSet set) {
    _vibe = _vibeFor(set);
    _syncContext(set);
    if (_recentKeys.isEmpty || _recentKeys.last != set.key) {
      _recentKeys.add(set.key);
      if (_recentKeys.length > 12) _recentKeys.removeAt(0);
    }
    final first = _firstIntroPending;
    _firstIntroPending = false;
    // v1.0.10: si la frase ya se armó (y pre-cacheó) en segundo plano,
    // suena al instante desde el disco.
    final planned = first ? null : _plannedIntro.remove(set.serial);
    final text =
        planned ??
        DjScripts.intro(
          set,
          name: _userName,
          hour: _hour,
          first: first,
          memory: _memory,
          rng: _rng,
        );
    // Tras «Cambiar vibra» ya se habló la transición: el texto va en pantalla.
    final spoken = _changing;
    _announcement = text;
    notifyListeners();
    if (!spoken) {
      unawaited(
        say(
          text,
          cue: first
              ? DjVoiceCue.greeting(_hour)
              : DjVoiceCue.set(set.kind, styleId: set.styleId, hour: _hour),
        ),
      );
    }
  }

  /// Mantiene un set listo por delante: cuando suena el último armado, se
  /// arma el siguiente y se agrega a la cola.
  Future<void> _ensureAhead(DjSet set) async {
    if (_aheadBuilding ||
        !identical(_sets.last, set) ||
        _aheadFailedSerial == set.serial) {
      return;
    }
    _aheadBuilding = true;
    final gen = _gen;
    try {
      final net = await NetworkDao.status();
      final pools = await _gatherPools(online: net.connected);
      DjSet? next;
      for (final min in const [4, 3, 2]) {
        next = DjSetEngine.nextSet(
          pools,
          filters: _filters,
          used: {..._used},
          currentKey: set.key,
          recentKeys: _recentKeys,
          hour: _hour,
          seed: _rng.nextInt(1 << 30),
          serial: ++_serial,
          minTracks: min,
          tuning: _tuning,
        );
        if (next != null) break;
      }
      if (gen != _gen ||
          !identical(currentSet, set) ||
          !identical(_sets.last, set))
        return;
      if (next == null) {
        _aheadFailedSerial = set.serial;
        // Sin material nuevo: radio de la canción actual para no cortar.
        if (net.connected) await _player.appendSimilar();
        return;
      }
      _commit(next);
      for (final t in next.plainTracks) {
        _player.addToQueue(t);
      }
      _planIntro(next, online: net.connected);
    } catch (_) {
    } finally {
      _aheadBuilding = false;
    }
  }

  /// v1.0.10 · Pre-caché: arma ya la frase del próximo set y, si hay red,
  /// la deja guardada para que al entrar suene al instante (0 ms).
  final Map<int, String> _plannedIntro = {};

  void _planIntro(DjSet next, {required bool online}) {
    final text = DjScripts.intro(
      next,
      name: _userName,
      hour: _hour,
      memory: _memory,
      rng: _rng,
    );
    _plannedIntro[next.serial] = text;
    while (_plannedIntro.length > 6) {
      _plannedIntro.remove(_plannedIntro.keys.first);
    }
    if (online && _voiceMode.speaks) {
      unawaited(_speaker.prefetch(text).catchError((Object _) => false));
    }
  }

  // ----------------------------------------------------------------- Datos

  List<TrackDto> get _favoritesPlaylist {
    for (final p in _playlists.playlists) {
      if (p.id == PlaylistDao.favoritesId) return p.tracks;
    }
    return const [];
  }

  Future<DjPools> _gatherPools({
    required bool online,
    bool party = false,
    String? styleId,
  }) async {
    final cached = _poolsCache;
    final at = _poolsAt;
    final style = styleId == null ? null : MusicStyles.byId(styleId);
    final needStyle =
        online && style != null && !_styleLoaded.contains(style.id);
    if (cached != null &&
        at != null &&
        _poolsOnline == online &&
        DateTime.now().difference(at) < const Duration(seconds: 90) &&
        !party &&
        !needStyle) {
      return cached;
    }
    final signals = TasteSignals.I;
    final s = PulsoServices.ready ? PulsoServices.I : null;
    final disc = s?.discovery;

    List<TrackDto> favorites;
    var forgotten = <TrackDto>[];
    var fresh = <TrackDto>[];
    var clusters = <StyleCluster>[];
    var learned = const <String, String>{};
    final likedIds = <String>{};

    final liked = <TrackDto>[...signals.likedTracks, ..._favoritesPlaylist];
    for (final t in liked) {
      likedIds.add(t.id);
    }

    if (!online) {
      favorites = signals.rank(_offlineTracks());
    } else {
      // «Lo que más repetís»: reproducciones + Me gusta + afinidad aprendida.
      final score = <String, double>{};
      final byId = <String, TrackDto>{};
      void add(TrackDto t, double w) {
        if (t.id.isEmpty || t.isLocal) return;
        byId.putIfAbsent(t.id, () => t);
        score[t.id] = (score[t.id] ?? 0) + w;
      }

      for (final e in _history.topTracks(limit: 80, days: 120)) {
        add(e.track, e.plays.toDouble());
      }
      for (final t in liked) {
        add(t, 2);
      }
      final ids = score.keys.toList()
        ..sort((a, b) {
          final sa = score[a]! + signals.trackAffinity(a) * 0.8;
          final sb = score[b]! + signals.trackAffinity(b) * 0.8;
          return sb.compareTo(sa);
        });
      favorites = [for (final id in ids.take(60)) byId[id]!];

      // Éxitos olvidados.
      try {
        final cut = DateTime.now().subtract(const Duration(days: 14));
        final entries = _history.entries;
        forgotten = ForgottenHits.compute(
          liked: [...?s?.account.liked, ..._favoritesPlaylist],
          ytmHistory: s?.account.historyTracks ?? const [],
          pulsoHistory: [
            for (final e in entries) (e.track, e.plays, e.lastPlayed),
          ],
          recentPulsoIds: {
            for (final e in entries)
              if (e.lastPlayed.isAfter(cut)) e.track.id,
          },
          isDisliked: signals.isDisliked,
          limit: 40,
        );
      } catch (_) {}

      // Descubrimientos (pool guardado; se refresca si está vacío).
      if (disc != null) {
        try {
          if (disc.freshPool.isEmpty) {
            await disc.ensureFresh().timeout(const Duration(seconds: 12));
          }
          fresh = disc.freshPool;
        } catch (_) {
          fresh = disc.freshPool;
        }
      }
    }
    if (disc != null) {
      try {
        final st = disc.styles;
        clusters = st.clusters;
        learned = st.learned;
      } catch (_) {}
    }

    // Relleno por ánimo si hay pocos datos del usuario.
    if (online) {
      final total = favorites.length + forgotten.length + fresh.length;
      if (total < 45) {
        // v1.0.12: con pocos datos, relleno del estilo que MÁS escucha el
        // usuario (con sus artistas); solo sin ningún estilo, por ánimo.
        if (clusters.isNotEmpty) {
          final top = clusters.first;
          await _loadExtras(
            MusicStyles.sessionQueries(
              top.style,
              userArtists: top.artists,
              rng: _rng,
              take: 2,
            ),
          );
        } else {
          await _loadExtras([
            Mood.energy.queries.first,
            Mood.relax.queries.first,
          ]);
        }
      }
      if (party) await _loadExtras(['fiesta latina', 'perreo']);
      // v1.0.11: estilo pedido → búsquedas ancladas a referentes reales,
      // 3 al azar (variedad entre sesiones); el filtro estricto del motor
      // descarta lo que no sea del estilo.
      if (style != null && _styleLoaded.add(style.id)) {
        // v1.0.12: primero TUS artistas de ese estilo, luego el género.
        final own = clusters
            .where((c) => c.style.id == style.id)
            .expand((c) => c.artists)
            .toList();
        await _loadExtras(
          MusicStyles.sessionQueries(style, userArtists: own, rng: _rng),
        );
      }
    }

    final cut = DateTime.now().subtract(const Duration(days: 14));
    final pools = DjPools(
      favorites: favorites,
      forgotten: forgotten,
      fresh: fresh,
      extras: List.of(_extras),
      clusters: clusters,
      learnedStyles: learned,
      likedIds: likedIds,
      recentIds: {
        for (final e in _history.entries)
          if (e.lastPlayed.isAfter(cut)) e.track.id,
      },
    );
    _poolsCache = pools;
    _poolsAt = DateTime.now();
    _poolsOnline = online;
    return pools;
  }

  Future<void> _loadExtras(List<String> queries) async {
    for (final q in queries) {
      if (!_extraQueries.add(q)) continue;
      final r = await _search(q, take: 14);
      for (final t in r) {
        if (!_extras.any((e) => e.id == t.id)) _extras.add(t);
      }
    }
  }

  Future<List<TrackDto>> _search(String q, {int take = 10}) async {
    try {
      final r = await _ytm.searchTracks(q).timeout(const Duration(seconds: 12));
      return r.where((t) => t.id.isNotEmpty && !t.video).take(take).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Canciones descargadas o locales que existen en el disco.
  List<TrackDto> _offlineTracks() {
    final signals = TasteSignals.I;
    final seen = <String>{};
    final all = <TrackDto>[];
    try {
      for (final d in PulsoServices.I.downloads.downloads) {
        if (File(d.audioPath).existsSync() && seen.add(d.track.id))
          all.add(d.track);
      }
    } catch (_) {}
    for (final e in _history.entries) {
      final t = e.track;
      if (t.isLocal && File(t.id).existsSync() && seen.add(t.id)) all.add(t);
    }
    return [
      for (final t in all)
        if (!signals.isDisliked(t.id) && !signals.isBlocked(t)) t,
    ];
  }

  /// Reordena para no repetir artista seguido cuando hay alternativas, y
  /// quita canciones repetidas (misma sesión = cada canción una vez).
  static List<TrackDto> spaceArtists(List<TrackDto> input) {
    String artist(TrackDto t) =>
        t.artists.isEmpty ? '' : t.artists.first.name.trim().toLowerCase();
    final seen = <String>{};
    final pending = [
      for (final t in input)
        if (seen.add(t.id)) t,
    ];
    final out = <TrackDto>[];
    while (pending.isNotEmpty) {
      final prev = out.isEmpty ? null : artist(out.last);
      var idx = pending.indexWhere(
        (t) => prev == null || artist(t) != prev || artist(t).isEmpty,
      );
      if (idx < 0) idx = 0; // no hay alternativa: se permite
      out.add(pending.removeAt(idx));
    }
    return out;
  }

  /// Última vibra usada (para «Seguir con …» en la pantalla DJ).
  static Future<DjVibe?> lastVibe() async {
    final p = await DjPrefs.load();
    return DjVibe.values.where((v) => v.name == p.lastVibe).firstOrNull;
  }
}
