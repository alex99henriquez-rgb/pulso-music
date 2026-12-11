import 'dart:math' as math;

import '../dto/track_dto.dart';
import 'track_dedupe.dart';

/// Filtro activo de los chips de Inicio.
enum HomeFilter { all, offline, dj, energy, mixes, forgotten }

/// Las tres listas de canciones de Inicio, sin solapamiento entre sí.
class HomeBlocks {
  final List<TrackDto> listenAgain;
  final List<TrackDto> quickPicks;
  final List<TrackDto> forgotten;

  /// v1.0.6 «Descubrimientos para ti»: música nueva, nada del historial.
  final List<TrackDto> discover;
  const HomeBlocks({
    this.listenAgain = const [],
    this.quickPicks = const [],
    this.forgotten = const [],
    this.discover = const [],
  });

  Set<String> get allIds => {
    for (final t in [...listenAgain, ...quickPicks, ...forgotten, ...discover])
      t.id,
  };
}

/// Aproximación de «energía» de una canción a partir de lo que sabemos de
/// ella (título, artista, duración). No hay un análisis de audio: es una
/// señal suave para priorizar pistas bailables.
class HomeEnergy {
  HomeEnergy._();

  static const _hot = [
    'remix',
    'reggaeton',
    'perreo',
    'fiesta',
    'bailar',
    'baila',
    'party',
    'trap',
    'dembow',
    'electro',
    'edm',
    'dance',
    'club',
    'hype',
    'workout',
    'gym',
    'rave',
    'techno',
    'house',
    'bounce',
    'banger',
    'turn up',
    'sandungueo',
    'urbano',
    'rock',
    'punk',
    'metal',
  ];
  static const _calm = [
    'acústic',
    'acustic',
    'piano',
    'lofi',
    'lo-fi',
    'chill',
    'relax',
    'sleep',
    'dormir',
    'balada',
    'ballad',
    'instrumental',
    'slow',
    'lento',
    'unplugged',
    'lullaby',
    'calm',
  ];

  /// 0..1 (0.5 = neutro).
  static double score(TrackDto t) {
    final text = '${t.title} ${t.artistLine}'.toLowerCase();
    var s = 0.5;
    for (final k in _hot) {
      if (text.contains(k)) s += 0.18;
    }
    for (final k in _calm) {
      if (text.contains(k)) s -= 0.2;
    }
    final d = t.durationSeconds;
    if (d != null && d > 0) {
      if (d >= 120 && d <= 215) s += 0.06;
      if (d > 300) s -= 0.08;
    }
    return s.clamp(0.0, 1.0);
  }
}

/// v1.0.5: arma «Volver a escuchar», «Selecciones rápidas» y «Éxitos
/// olvidados» con lo que de verdad hace el usuario, y los ROTA: cada sesión,
/// franja horaria o pull-to-refresh sale un subconjunto distinto del mismo
/// pool, sin repetir nunca una canción entre bloques.
///
/// Señales: historial reciente, «Me gusta», afinidad por canción y por
/// artista (que ya baja con los saltos tempranos y sube con las escuchas
/// completas), «No me gusta» (excluidos), descargas (para el filtro Sin
/// conexión) y energía (para el filtro Energía).
class HomeBlocksBuilder {
  HomeBlocksBuilder._();

  /// Semilla de rotación: cambia con la sesión, la franja del día (6 h) y
  /// cada refresco manual.
  static int seedFor({
    required int sessionSeed,
    required int refreshCount,
    required DateTime now,
  }) {
    final slot = now.hour ~/ 6;
    final day = now.difference(DateTime(now.year, 1, 1)).inDays;
    return (sessionSeed * 31 +
            refreshCount * 7919 +
            slot * 104729 +
            day * 1299709) &
        0x3fffffff;
  }

  static HomeBlocks build({
    required List<TrackDto> recentHistory,
    required List<TrackDto> liked,
    required List<TrackDto> discoveries,
    required List<TrackDto> forgottenPool,
    List<TrackDto> discoverPool = const [],
    required double Function(TrackDto) affinity,
    required bool Function(TrackDto) isDisliked,
    required bool Function(TrackDto) isDownloaded,
    required int seed,
    HomeFilter filter = HomeFilter.all,
    int listenAgainCount = 6,
    int quickCount = 5,
    int forgottenCount = 10,
    int discoverCount = 8,
    int maxPerArtist = 2,
  }) {
    final rng = math.Random(seed);
    final offline = filter == HomeFilter.offline;
    final energy = filter == HomeFilter.energy;

    bool ok(TrackDto t) =>
        t.id.isNotEmpty &&
        !isDisliked(t) &&
        (!offline || t.isLocal || isDownloaded(t));

    final used = <String>{}; // ids
    final usedKeys = <String>{}; // título + artista

    bool free(TrackDto t) =>
        !used.contains(t.id) &&
        !usedKeys.contains(TrackDedupe.titleArtistKey(t));
    void take(TrackDto t) {
      used.add(t.id);
      usedKeys.add(TrackDedupe.titleArtistKey(t));
    }

    // ---- Volver a escuchar: reciente + Me gusta, ponderado.
    final likedIds = {for (final t in liked) t.id};
    final recentPool = TrackDedupe.unique(recentHistory).take(60).toList();
    final listenPool = <TrackDto>[];
    final listenWeight = <String, double>{};
    for (var i = 0; i < recentPool.length; i++) {
      final t = recentPool[i];
      if (!ok(t)) continue;
      listenPool.add(t);
      listenWeight[t.id] = _w(
        base: 1.4 / (1 + i / 10), // lo más reciente pesa más
        like: likedIds.contains(t.id),
        affinity: affinity(t),
        energy: energy ? HomeEnergy.score(t) : null,
      );
    }
    for (final t in liked.take(80)) {
      if (!ok(t) || listenWeight.containsKey(t.id)) continue;
      listenPool.add(t);
      listenWeight[t.id] = _w(
        base: 0.5,
        like: true,
        affinity: affinity(t),
        energy: energy ? HomeEnergy.score(t) : null,
      );
    }
    final listenAgain = _sample(
      TrackDedupe.unique(listenPool),
      (t) => listenWeight[t.id] ?? 0.3,
      listenAgainCount,
      rng,
      free,
      take,
      maxPerArtist,
    );

    // ---- Selecciones rápidas: descubrimientos relacionados + favoritas,
    // sin lo que ya salió arriba.
    final recentIds = {for (final t in recentPool) t.id};
    final quickPool = <TrackDto>[];
    final quickWeight = <String, double>{};
    for (final t in discoveries) {
      if (!ok(t) || !free(t) || quickWeight.containsKey(t.id)) continue;
      quickPool.add(t);
      // Lo que aún no escuchaste pesa un poco más: así se siente fresco.
      quickWeight[t.id] = _w(
        base: recentIds.contains(t.id) ? 0.7 : 1.2,
        like: likedIds.contains(t.id),
        affinity: affinity(t),
        energy: energy ? HomeEnergy.score(t) : null,
      );
    }
    for (final t in liked) {
      if (!ok(t) || !free(t) || quickWeight.containsKey(t.id)) continue;
      quickPool.add(t);
      quickWeight[t.id] = _w(
        base: 0.9,
        like: true,
        affinity: affinity(t),
        energy: energy ? HomeEnergy.score(t) : null,
      );
    }
    for (var i = 0; i < recentPool.length; i++) {
      final t = recentPool[i];
      if (!ok(t) || !free(t) || quickWeight.containsKey(t.id)) continue;
      quickPool.add(t);
      quickWeight[t.id] = _w(
        base: 0.5,
        like: false,
        affinity: affinity(t),
        energy: energy ? HomeEnergy.score(t) : null,
      );
    }
    final quickPicks = _sample(
      TrackDedupe.unique(quickPool),
      (t) => quickWeight[t.id] ?? 0.3,
      quickCount,
      rng,
      free,
      take,
      maxPerArtist,
    );

    // ---- Éxitos olvidados: del pool ya filtrado por ForgottenHits.
    final forgPool = <TrackDto>[];
    final forgWeight = <String, double>{};
    for (final t in forgottenPool) {
      if (!ok(t) || !free(t) || forgWeight.containsKey(t.id)) continue;
      forgPool.add(t);
      forgWeight[t.id] = _w(
        base: 1.0,
        like: likedIds.contains(t.id),
        affinity: affinity(t),
        energy: energy ? HomeEnergy.score(t) : null,
      );
    }
    final forgotten = _sample(
      TrackDedupe.unique(forgPool),
      (t) => forgWeight[t.id] ?? 0.3,
      filter == HomeFilter.forgotten ? forgottenCount * 2 : forgottenCount,
      rng,
      free,
      take,
      maxPerArtist + 1,
    );

    // ---- Descubrimientos para ti: música nueva (el pool ya excluye historial,
    // Me gusta, descargas y «No me gusta»), rotada con la misma semilla y con
    // tope por artista; nunca repite lo de los otros bloques.
    final discPool = <TrackDto>[];
    final discWeight = <String, double>{};
    for (final t in discoverPool) {
      if (!ok(t) || !free(t) || discWeight.containsKey(t.id)) continue;
      discPool.add(t);
      discWeight[t.id] = _w(
        base: 1.0,
        like: false,
        affinity: affinity(t),
        energy: energy ? HomeEnergy.score(t) : null,
      );
    }
    final discover = _sample(
      TrackDedupe.unique(discPool),
      (t) => discWeight[t.id] ?? 0.3,
      discoverCount,
      rng,
      free,
      take,
      maxPerArtist,
    );

    return HomeBlocks(
      listenAgain: listenAgain,
      quickPicks: quickPicks,
      forgotten: forgotten,
      discover: discover,
    );
  }

  /// Peso positivo de una canción a partir de sus señales.
  static double _w({
    required double base,
    required bool like,
    required double affinity,
    double? energy,
  }) {
    var w = base;
    if (like) w *= 1.5;
    // Afinidad: sube con escuchas completas/Me gusta; baja con saltos
    // tempranos. Se acota para que nada domine ni desaparezca del todo.
    w *= math.exp((affinity.clamp(-6.0, 10.0)) / 8);
    if (energy != null) w *= 0.4 + 1.6 * energy;
    return w.clamp(0.02, 50.0).toDouble();
  }

  /// Muestreo ponderado sin reemplazo (Efraimidis–Spirakis) con tope por artista.
  static List<TrackDto> _sample(
    List<TrackDto> pool,
    double Function(TrackDto) weight,
    int count,
    math.Random rng,
    bool Function(TrackDto) free,
    void Function(TrackDto) take,
    int maxPerArtist,
  ) {
    final keyed = <(double, TrackDto)>[
      for (final t in pool)
        if (free(t))
          (
            math
                .pow(rng.nextDouble().clamp(1e-9, 1.0), 1 / weight(t))
                .toDouble(),
            t,
          ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final out = <TrackDto>[];
    final perArtist = <String, int>{};
    final skipped = <TrackDto>[];
    for (final e in keyed) {
      if (out.length >= count) break;
      final t = e.$2;
      if (!free(t)) continue;
      final a = TrackDedupe.normalize(
        t.artists.isEmpty ? '' : t.artists.first.name,
      );
      if (a.isNotEmpty && (perArtist[a] ?? 0) >= maxPerArtist) {
        skipped.add(t);
        continue;
      }
      perArtist[a] = (perArtist[a] ?? 0) + 1;
      take(t);
      out.add(t);
    }
    // Si el tope por artista dejó huecos, se completan con lo que sobró.
    for (final t in skipped) {
      if (out.length >= count) break;
      if (!free(t)) continue;
      take(t);
      out.add(t);
    }
    return out;
  }
}
