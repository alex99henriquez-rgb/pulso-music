import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:path_provider/path_provider.dart';

import '../app/pulso_services.dart';
import '../dao/network_dao.dart';
import '../dao/playlist_dao.dart';
import '../dao/taste_dao.dart';
import '../dao/taste_signals_dao.dart';
import '../dao/ytm_dao.dart';
import '../dto/track_dto.dart';
import 'play_history_controller.dart';
import 'player_controller.dart';
import 'playlist_controller.dart';

/// Presets del mezclador: cuánto se funde una canción con la siguiente.
enum DjMixPreset {
  suave('Suave', 'Transiciones largas y relajadas', 9, CupertinoIcons.wind),
  club('Club', 'Mezcla rápida, sin silencios', 5, CupertinoIcons.waveform_path),
  radio('Radio', 'Cambio corto y limpio', 2, CupertinoIcons.antenna_radiowaves_left_right),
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
    ['éxitos para entrenar', 'reggaeton energía', 'electro pop hits', 'rock para correr', 'música urbana bailable'],
  ),
  chill(
    'Chill',
    'Relajado, para bajar revoluciones',
    CupertinoIcons.moon_stars_fill,
    [Color(0xFF00C2FF), Color(0xFF7C3AED)],
    ['chill vibes', 'lofi relajante', 'acústico tranquilo', 'r&b suave', 'indie chill'],
  ),
  nostalgia(
    'Nostalgia',
    'Lo que escuchabas antes y clásicos',
    CupertinoIcons.time_solid,
    [Color(0xFFE9C46A), Color(0xFFE11D8F)],
    ['éxitos de los 2000', 'clásicos de los 90', 'baladas en español clásicas', 'reggaeton old school', 'rock en español clásico'],
  ),
  descubrimiento(
    'Descubrimiento',
    'Música nueva cerca de tus gustos',
    CupertinoIcons.compass_fill,
    [Color(0xFF34C759), Color(0xFF00C2FF)],
    ['nuevos lanzamientos', 'novedades latinas', 'artistas emergentes', 'nueva música pop'],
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
    ['fiesta latina', 'perreo', 'cumbia para bailar', 'música para fiesta', 'merengue y salsa bailable'],
  );

  final String label;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final List<String> queries;
  const DjVibe(this.label, this.subtitle, this.icon, this.colors, this.queries);
}

/// DJ Pulso: arma y reproduce sesiones continuas por "vibra" mezclando tu
/// historial, tus favoritos, tus playlists y recomendaciones de YouTube
/// Music, y controla el mezclador (crossfade) del reproductor.
class DjController extends ChangeNotifier {
  final YtmDao _ytm;
  final PlayerController _player;
  final PlayHistoryController _history;
  final PlaylistController _playlists;
  final Random _rng = Random();

  DjController(this._ytm, this._player, this._history, this._playlists);

  DjVibe? _vibe;
  bool _building = false;
  String? _error;
  String? _announcement;
  int _gen = 0;

  DjVibe? get vibe => _vibe;
  bool get building => _building;
  String? get error => _error;

  /// Frase del DJ para la sesión actual.
  String? get announcement => _announcement;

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

  /// Cambia a otra vibra al azar (distinta de la actual).
  Future<void> changeVibe() {
    final options = DjVibe.values.where((v) => v != _vibe).toList();
    return startVibe(options[_rng.nextInt(options.length)]);
  }

  /// «Empezar DJ»: la mezcla personal (favoritas + hace rato no escuchadas
  /// + descubrimientos).
  Future<void> start() => startVibe(DjVibe.mezcla);

  /// La sesión actual va sin internet (solo canciones en el teléfono).
  bool _offline = false;
  bool get offline => _offline;

  /// Aviso de poca variedad sin conexión.
  String? _notice;
  String? get notice => _notice;

  Future<void> startVibe(DjVibe vibe) async {
    final gen = ++_gen;
    _notice = null;
    _vibe = vibe;
    _building = true;
    _error = null;
    _announcement = null;
    notifyListeners();
    try {
      final net = await NetworkDao.status();
      _offline = !net.connected;
      final tracks = _offline ? _offlineSession(vibe) : spaceArtists(await _buildSession(vibe));
      if (gen != _gen) return;
      if (tracks.isEmpty) {
        _error = _offline
            ? 'Sin internet y sin canciones descargadas: descarga algunas (o activa Descarga inteligente) para usar el DJ sin conexión.'
            : 'No pude armar la sesión. Revisa tu conexión e intenta de nuevo.';
        return;
      }
      if (_offline && tracks.length < 12) {
        _notice = 'Sin conexión solo hay ${tracks.length} canciones en el teléfono: la sesión será corta.';
      }
      // Una mezcla suave por defecto si el mezclador estaba apagado.
      if (_player.settings.crossfadeSeconds == 0 && vibe != DjVibe.chill) {
        _player.setCrossfade(DjMixPreset.club.seconds);
      } else if (_player.settings.crossfadeSeconds == 0) {
        _player.setCrossfade(DjMixPreset.suave.seconds);
      }
      _announcement = _phrase(vibe, tracks);
      if (_offline) {
        // Sin internet: nada de radio infinita (no hay de dónde cargar).
        await _player.playQueue(tracks);
      } else {
        await _player.playEndlessSession(tracks, title: 'DJ Pulso · ${vibe.label}');
      }
      unawaited(_saveLastVibe(vibe));
    } catch (_) {
      if (gen == _gen) {
        _error = 'No pude armar la sesión. Revisa tu conexión e intenta de nuevo.';
      }
    } finally {
      if (gen == _gen) {
        _building = false;
        notifyListeners();
      }
    }
  }

  // --------------------------------------------------------------- Sesiones

  List<TrackDto> get _favorites {
    for (final p in _playlists.playlists) {
      if (p.id == PlaylistDao.favoritesId) return p.tracks;
    }
    return const [];
  }

  List<TrackDto> get _personal {
    final seen = <String>{};
    return TasteSignals.I.rank(TasteSignals.I.filter([
      for (final t in [
        ..._favorites,
        ..._history.topTracks(limit: 40, days: 90).map((e) => e.track),
        ..._history.recentTracks(limit: 40),
      ])
        if (!t.isLocal && seen.add(t.id)) t,
    ]));
  }

  Future<List<TrackDto>> _search(String q, {int take = 10}) async {
    try {
      final r = await _ytm.searchTracks(q).timeout(const Duration(seconds: 12));
      return r.where((t) => t.id.isNotEmpty).take(take).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<TrackDto>> _radio(TrackDto seed, {int limit = 20}) async {
    try {
      return await _ytm.fetchRadio(seed.id, limit: limit).timeout(const Duration(seconds: 12));
    } catch (_) {
      return const [];
    }
  }

  /// Artistas favoritos: historial + afinidad (señales de escucha) + los
  /// elegidos en el onboarding. Sin artistas bloqueados ni con afinidad
  /// negativa.
  List<String> _topArtists(int n) {
    final count = <String, double>{};
    for (final (name, score) in TasteSignals.I.topArtistAffinity(limit: 10)) {
      count[name] = (count[name] ?? 0) + score;
    }
    final picked = TasteDao.active.value?.artists ?? const [];
    for (final a in picked) {
      count[a.name] = (count[a.name] ?? 0) + 3;
    }
    for (final e in _history.topTracks(limit: 60, days: 120)) {
      for (final a in e.track.artists) {
        if (a.name.trim().isEmpty) continue;
        count[a.name] = (count[a.name] ?? 0) + e.plays;
      }
    }
    final signals = TasteSignals.I;
    final list = count.entries
        .where((e) => !signals.isArtistBlocked(e.key) && signals.artistAffinity(e.key) > -2)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    // Un poco de variedad: mezcla el top para no repetir siempre los mismos.
    final top = list.take(n * 2).map((e) => e.key).toList()..shuffle(_rng);
    return top.take(n).toList();
  }

  Future<List<TrackDto>> _buildSession(DjVibe vibe) async {
    final personal = _personal;
    final pools = <List<TrackDto>>[];

    switch (vibe) {
      case DjVibe.mezcla:
        // 1) favoritas, 2) hace rato no escuchadas, 3) descubrimientos.
        final fav = personal.take(25).toList()..shuffle(_rng);
        pools.add(fav);
        final cutoff = DateTime.now().subtract(const Duration(days: 14));
        final forgotten = _history.entries
            .where((e) => e.lastPlayed.isBefore(cutoff) && !e.track.isLocal && e.plays >= 1)
            .map((e) => e.track)
            .toList()
          ..shuffle(_rng);
        pools.add(TasteSignals.I.filter(forgotten).take(15).toList());
        final known = {...personal.map((t) => t.id), ..._history.entries.map((e) => e.track.id)};
        final fresh = <TrackDto>[];
        for (final seed in fav.take(3)) {
          fresh.addAll((await _radio(seed, limit: 20)).where((t) => !known.contains(t.id)));
        }
        fresh.shuffle(_rng);
        pools.add(fresh);
        if (fav.length < 5) {
          for (final a in _topArtists(3)) {
            pools.add(await _search(a, take: 6));
          }
        }
      case DjVibe.favoritas:
        // Las 30 con más afinidad, en orden variado.
        final mine = personal.take(30).toList()..shuffle(_rng);
        pools.add(mine);
        if (mine.isNotEmpty) pools.add(await _radio(mine.first, limit: 15));
        if (mine.length < 8) pools.add(await _search('éxitos del momento'));
      case DjVibe.nostalgia:
        final cutoff = DateTime.now().subtract(const Duration(days: 10));
        final old = _history.entries
            .where((e) => e.lastPlayed.isBefore(cutoff) && !e.track.isLocal)
            .map((e) => e.track)
            .toList()
          ..shuffle(_rng);
        pools.add(old.take(15).toList());
        final qs = [...vibe.queries]..shuffle(_rng);
        pools.add(await _search(qs[0]));
        pools.add(await _search(qs[1]));
      case DjVibe.descubrimiento:
        final known = personal.map((t) => t.id).toSet();
        final seeds = [...personal]..shuffle(_rng);
        final fresh = <TrackDto>[];
        for (final s in seeds.take(3)) {
          fresh.addAll((await _radio(s, limit: 20)).where((t) => !known.contains(t.id)));
        }
        pools.add(fresh);
        for (final a in _topArtists(2)) {
          pools.add((await _search('$a similares')).where((t) => !known.contains(t.id)).toList());
        }
        final qs = [...vibe.queries]..shuffle(_rng);
        pools.add(await _search(qs.first));
      case DjVibe.energia:
      case DjVibe.chill:
      case DjVibe.fiesta:
        final qs = [...vibe.queries]..shuffle(_rng);
        pools.add(await _search(qs[0], take: 12));
        pools.add(await _search(qs[1], take: 12));
        // Un toque personal: tus artistas en clave de la vibra.
        final artists = _topArtists(2);
        for (final a in artists) {
          final word = switch (vibe) {
            DjVibe.chill => 'acústico',
            DjVibe.fiesta => 'fiesta',
            _ => 'éxitos',
          };
          pools.add(await _search('$a $word', take: 6));
        }
        final mine = [...personal]..shuffle(_rng);
        pools.add(mine.take(6).toList());
    }

    // Intercala las fuentes para que la sesión se sienta mezclada.
    final seen = <String>{};
    final out = <TrackDto>[];
    var added = true;
    for (var round = 0; added && out.length < 45; round++) {
      added = false;
      for (final pool in pools) {
        if (round < pool.length) {
          final t = pool[round];
          if (!t.isLocal && !t.video && !TasteSignals.I.isBlocked(t) &&
              TasteSignals.I.trackAffinity(t.id) > -4.5 && seen.add(t.id)) {
            out.add(t);
          }
          added = true;
        }
      }
    }
    return out;
  }

  String _phrase(DjVibe vibe, List<TrackDto> tracks) {
    final first = tracks.first;
    final artists = tracks
        .expand((t) => t.artists.map((a) => a.name))
        .where((n) => n.trim().isNotEmpty)
        .toSet()
        .take(3)
        .toList();
    final who = artists.isEmpty ? '' : ' con ${artists.join(', ')}';
    return switch (vibe) {
      DjVibe.mezcla => 'Tu mezcla: favoritas, algunas que hace rato no escuchas y descubrimientos$who. Arrancamos con "${first.title}".',
      DjVibe.energia => '¡Subimos la energía! Arrancamos con "${first.title}"$who y no paramos.',
      DjVibe.chill => 'Bajamos las luces. Empieza "${first.title}" y seguimos tranquilos$who.',
      DjVibe.nostalgia => 'Viaje al pasado: "${first.title}" abre una sesión de recuerdos$who.',
      DjVibe.descubrimiento => 'Te traigo música nueva cerca de tus gustos$who. Primero: "${first.title}".',
      DjVibe.favoritas => 'Puras favoritas tuyas, mezcladas sin pausa. Empezamos con "${first.title}".',
      DjVibe.fiesta => '¡Modo Fiesta activado! "${first.title}" abre la pista$who.',
    };
  }

  /// Sesión SIN internet: solo canciones descargadas o locales que existen
  /// en el disco, sin "No me gusta", mezcladas y sin repetir.
  List<TrackDto> _offlineSession(DjVibe vibe) {
    final signals = TasteSignals.I;
    final seen = <String>{};
    final all = <TrackDto>[];
    try {
      for (final d in PulsoServices.I.downloads.downloads) {
        if (File(d.audioPath).existsSync() && seen.add(d.track.id)) all.add(d.track);
      }
    } catch (_) {}
    for (final e in _history.entries) {
      final t = e.track;
      if (t.isLocal && File(t.id).existsSync() && seen.add(t.id)) all.add(t);
    }
    final ok = all.where((t) => !signals.isDisliked(t.id) && !signals.isBlocked(t)).toList();
    // Favoritas primero en "Tus favoritas", el resto bien mezclado.
    final ranked = vibe == DjVibe.favoritas ? signals.rank(ok) : (ok..shuffle(_rng));
    return spaceArtists(ranked);
  }

  /// Reordena para no repetir artista seguido cuando hay alternativas, y
  /// quita canciones repetidas (misma sesión = cada canción una vez).
  static List<TrackDto> spaceArtists(List<TrackDto> input) {
    String artist(TrackDto t) => t.artists.isEmpty ? '' : t.artists.first.name.trim().toLowerCase();
    final seen = <String>{};
    final pending = [for (final t in input) if (seen.add(t.id)) t];
    final out = <TrackDto>[];
    while (pending.isNotEmpty) {
      final prev = out.isEmpty ? null : artist(out.last);
      var idx = pending.indexWhere((t) => prev == null || artist(t) != prev || artist(t).isEmpty);
      if (idx < 0) idx = 0; // no hay alternativa: se permite
      out.add(pending.removeAt(idx));
    }
    return out;
  }

  // ------------------------------------------------------------ Persistencia

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/pulso_dj.json');
  }

  Future<void> _saveLastVibe(DjVibe vibe) async {
    try {
      await (await _file()).writeAsString(jsonEncode({'last_vibe': vibe.name}));
    } catch (_) {}
  }

  /// Última vibra usada (para "Seguir con …" en la pantalla DJ).
  static Future<DjVibe?> lastVibe() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final name = (jsonDecode(await f.readAsString()) as Map)['last_vibe'];
      return DjVibe.values.where((v) => v.name == name).firstOrNull;
    } catch (_) {
      return null;
    }
  }
}
