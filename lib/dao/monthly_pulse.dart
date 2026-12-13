import '../dto/track_dto.dart';
import 'music_styles.dart';

/// v1.0.14 · Escucha de un mes (para la tarjeta «Tu Pulso»).
class MonthBucket {
  int seconds = 0;
  int plays = 0;
  final List<int> hours = List.filled(24, 0); // segundos por hora del día
  final Map<String, Map<String, dynamic>> tracks = {}; // id -> {t, a, s, p, u}
  final Map<String, List<int>> artists = {}; // nombre -> [segundos, plays]

  Map<String, dynamic> toJson() => {
    's': seconds,
    'p': plays,
    'h': hours,
    't': tracks,
    'a': artists,
  };

  static MonthBucket fromJson(Object? j) {
    final b = MonthBucket();
    if (j is! Map) return b;
    b.seconds = (j['s'] as num?)?.toInt() ?? 0;
    b.plays = (j['p'] as num?)?.toInt() ?? 0;
    final h = j['h'];
    if (h is List && h.length == 24) {
      for (var i = 0; i < 24; i++) {
        b.hours[i] = (h[i] as num?)?.toInt() ?? 0;
      }
    }
    final t = j['t'];
    if (t is Map) {
      t.forEach((k, v) {
        if (k is String && v is Map) b.tracks[k] = Map<String, dynamic>.from(v);
      });
    }
    final a = j['a'];
    if (a is Map) {
      a.forEach((k, v) {
        if (k is String && v is List && v.length >= 2) {
          b.artists[k] = [(v[0] as num).toInt(), (v[1] as num).toInt()];
        }
      });
    }
    return b;
  }
}

/// Registro por mes ('yyyy-MM'); se guarda junto a las estadísticas del
/// perfil (cada perfil tiene el suyo).
class MonthlyPulseLog {
  static const int keepMonths = 14;
  static const int maxTracksPerMonth = 300;
  final Map<String, MonthBucket> months = {};

  static String keyOf(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

  /// Un segundo escuchado de [track] ([countPlay] = ya cuenta como reproducción).
  void tick(TrackDto track, DateTime now, {bool countPlay = false}) {
    final b = months.putIfAbsent(keyOf(now), MonthBucket.new);
    b.seconds++;
    b.hours[now.hour]++;
    if (countPlay) b.plays++;
    final e = b.tracks.putIfAbsent(track.id, () {
      final thumbs = [...track.thumbs]
        ..sort((x, y) => x.width.compareTo(y.width));
      return {
        't': track.title,
        'a': track.artists.isEmpty ? '' : track.artists.first.name,
        's': 0,
        'p': 0,
        if (thumbs.isNotEmpty) 'u': thumbs.last.url,
      };
    });
    e['s'] = ((e['s'] as num?)?.toInt() ?? 0) + 1;
    if (countPlay) e['p'] = ((e['p'] as num?)?.toInt() ?? 0) + 1;
    for (final a in track.artists.take(1)) {
      final n = a.name.trim();
      if (n.isEmpty) continue;
      final v = b.artists.putIfAbsent(n, () => [0, 0]);
      v[0]++;
      if (countPlay) v[1]++;
    }
  }

  void trim() {
    final keys = months.keys.toList()..sort();
    while (keys.length > keepMonths) {
      months.remove(keys.removeAt(0));
    }
    for (final b in months.values) {
      if (b.tracks.length <= maxTracksPerMonth) continue;
      final keep = b.tracks.entries.toList()
        ..sort(
          (x, y) => ((y.value['s'] as num?) ?? 0).compareTo(
            (x.value['s'] as num?) ?? 0,
          ),
        );
      b.tracks
        ..clear()
        ..addEntries(keep.take(maxTracksPerMonth));
    }
  }

  Map<String, dynamic> toJson() {
    trim();
    return {for (final e in months.entries) e.key: e.value.toJson()};
  }

  void load(Object? j) {
    months.clear();
    if (j is! Map) return;
    j.forEach((k, v) {
      if (k is String) months[k] = MonthBucket.fromJson(v);
    });
  }
}

/// Datos listos para dibujar la tarjeta.
class TuPulsoCardData {
  final DateTime month;
  final int minutes;
  final int songs;
  final int plays;
  final List<({String name, int minutes})> topArtists;
  final List<({String title, String artist, int plays, String? art})> topSongs;
  final String? dominantStyle;
  final int? peakHour;
  final String vibe;

  const TuPulsoCardData({
    required this.month,
    required this.minutes,
    required this.songs,
    required this.plays,
    required this.topArtists,
    required this.topSongs,
    required this.dominantStyle,
    required this.peakHour,
    required this.vibe,
  });

  bool get isEmpty => minutes == 0 && songs == 0;

  static const List<String> monthNames = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  String get monthLabel => '${monthNames[month.month - 1]} ${month.year}';

  /// Vibra según la hora pico.
  static String vibeFor(int? hour) {
    if (hour == null) return 'Por descubrir';
    if (hour < 5) return 'Noctámbulo';
    if (hour < 12) return 'Madrugador';
    if (hour < 18) return 'Ritmo de tarde';
    return 'Alma nocturna';
  }

  static String hourLabel(int h) {
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '${h12} ${h < 12 ? 'a. m.' : 'p. m.'}';
  }

  /// Construye la tarjeta del mes. [styleOf] devuelve el estilo de un
  /// artista (por defecto el catálogo curado de Pulso).
  static TuPulsoCardData build(
    MonthBucket? b,
    DateTime month, {
    String? Function(String artist)? styleOf,
  }) {
    final m = DateTime(month.year, month.month);
    if (b == null || b.seconds == 0) {
      return TuPulsoCardData(
        month: m,
        minutes: 0,
        songs: 0,
        plays: 0,
        topArtists: const [],
        topSongs: const [],
        dominantStyle: null,
        peakHour: null,
        vibe: vibeFor(null),
      );
    }
    final artists = b.artists.entries.toList()
      ..sort((x, y) => y.value[0].compareTo(x.value[0]));
    final songs = b.tracks.values.toList()
      ..sort((x, y) {
        final p = ((y['p'] as num?) ?? 0).compareTo((x['p'] as num?) ?? 0);
        return p != 0
            ? p
            : ((y['s'] as num?) ?? 0).compareTo((x['s'] as num?) ?? 0);
      });
    var peak = 0;
    for (var i = 1; i < 24; i++) {
      if (b.hours[i] > b.hours[peak]) peak = i;
    }
    final style = styleOf ?? (a) => MusicStyles.curatedOf(a)?.short;
    final styleSecs = <String, int>{};
    for (final e in artists) {
      final s = style(e.key);
      if (s != null) styleSecs[s] = (styleSecs[s] ?? 0) + e.value[0];
    }
    final dom = styleSecs.entries.isEmpty
        ? null
        : (styleSecs.entries.toList()
                ..sort((x, y) => y.value.compareTo(x.value)))
              .first
              .key;
    final peakHour = b.hours[peak] > 0 ? peak : null;
    return TuPulsoCardData(
      month: m,
      minutes: b.seconds ~/ 60,
      songs: b.tracks.length,
      plays: b.plays,
      topArtists: [
        for (final e in artists.take(5))
          (name: e.key, minutes: e.value[0] ~/ 60),
      ],
      topSongs: [
        for (final s in songs.take(5))
          (
            title: (s['t'] ?? '').toString(),
            artist: (s['a'] ?? '').toString(),
            plays: (s['p'] as num?)?.toInt() ?? 0,
            art: s['u'] as String?,
          ),
      ],
      dominantStyle: dom,
      peakHour: peakHour,
      vibe: vibeFor(peakHour),
    );
  }
}
