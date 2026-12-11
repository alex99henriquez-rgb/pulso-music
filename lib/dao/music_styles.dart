import '../dto/track_dto.dart';
import 'track_dedupe.dart';

/// v1.0.6: estilos musicales reales del usuario (para «Por estilo y vibra»,
/// para que la cola «Siguiente» no se salga de la vibra y para armar
/// estaciones coherentes).
class MusicStyle {
  final String id;

  /// Nombre completo («Rap conciencia / Hip-Hop»).
  final String label;

  /// Texto corto para la tarjeta.
  final String short;

  /// Búsqueda de respaldo en YouTube Music.
  final String query;

  /// Artistas conocidos del estilo (normalizados con [TrackDedupe.normalize]).
  final List<String> artists;

  /// Palabras clave en título / artista (palabra completa).
  final List<String> keywords;

  const MusicStyle({
    required this.id,
    required this.label,
    required this.short,
    required this.query,
    this.artists = const [],
    this.keywords = const [],
  });
}

class MusicStyles {
  MusicStyles._();

  static const rap = MusicStyle(
    id: 'rap',
    label: 'Rap conciencia / Hip-Hop',
    short: 'Rap conciencia',
    query: 'rap consciente letras profundas',
    artists: [
      'green a',
      'solitario',
      'c kan',
      'mc davo',
      'cartel de santa',
      'santa fe klan',
      'gera mx',
      'aleman',
      'dharius',
      'lefty sm',
      'remik gonzalez',
      'neto pena',
      'yoss bones',
      'millonario',
      'residente',
      'canserbero',
      'kendrick lamar',
      'j cole',
      'eminem',
      'nas',
      'jay z',
      'nikone',
      'akapellah',
      'ghetto',
      'sael',
      'zaque',
      'tupac',
      '2pac',
      'notorious b i g',
      'biggie',
      'lil wayne',
    ],
    keywords: ['rap', 'hip hop', 'hiphop', 'freestyle', 'cypher', 'boom bap'],
  );

  static const regional = MusicStyle(
    id: 'regional',
    label: 'Regional / Banda / Corridos',
    short: 'Regional / Banda',
    query: 'banda corridos regional mexicano exitos',
    artists: [
      'peso pluma',
      'natanael cano',
      'junior h',
      'fuerza regida',
      'grupo frontera',
      'eslabon armado',
      'xavi',
      'gabito ballesteros',
      'ivan cornejo',
      'carin leon',
      'luis r conriquez',
      'chino pacas',
      'tito double p',
      'banda ms',
      'calibre 50',
      'los tigres del norte',
      'julion alvarez',
      'christian nodal',
      'la arrolladora banda el limon',
      'grupo firme',
      'banda el recodo',
      'los tucanes de tijuana',
      'gerardo ortiz',
      'el fantasma',
      'el trono de mexico',
      'intocable',
      'los dos carnales',
      'alacranes musical',
      'ariel camacho',
      'ramon ayala',
      'conjunto primavera',
      'la adictiva',
      'el potro de sinaloa',
    ],
    keywords: [
      'banda',
      'corrido',
      'corridos',
      'norteno',
      'norteño',
      'regional mexicano',
      'sierreno',
      'mariachi',
      'ranchera',
    ],
  );

  static const urbano = MusicStyle(
    id: 'urbano',
    label: 'Reggaetón / Urbano',
    short: 'Reggaetón / Urbano',
    query: 'reggaeton urbano exitos',
    artists: [
      'bad bunny',
      'feid',
      'karol g',
      'j balvin',
      'daddy yankee',
      'rauw alejandro',
      'ozuna',
      'myke towers',
      'anuel aa',
      'young miko',
      'bryant myers',
      'arcangel',
      'maluma',
      'nicky jam',
      'don omar',
      'wisin',
      'yandel',
      'wisin y yandel',
      'tego calderon',
      'farruko',
      'jhay cortez',
      'eladio carrion',
      'quevedo',
      'mora',
      'sech',
    ],
    keywords: ['reggaeton', 'perreo', 'dembow', 'urbano', 'trap latino'],
  );

  static const romantico = MusicStyle(
    id: 'romantico',
    label: 'Románticas / Baladas',
    short: 'Románticas',
    query: 'baladas romanticas en español',
    artists: [
      'ricardo arjona',
      'luis miguel',
      'jose jose',
      'camila',
      'sin bandera',
      'reik',
      'cristian castro',
      'sebastian yatra',
      'ricardo montaner',
      'alejandro sanz',
      'marco antonio solis',
      'juan gabriel',
      'pablo alboran',
      'manuel carrasco',
      'piso 21',
      'morat',
      'fonseca',
      'carlos rivera',
      'mon laferte',
    ],
    keywords: ['balada', 'baladas', 'romantica', 'romantic', 'love song'],
  );

  static const rock = MusicStyle(
    id: 'rock',
    label: 'Rock / Alternativo',
    short: 'Rock / Alternativo',
    query: 'rock alternativo en español e ingles',
    artists: [
      'mana',
      'caifanes',
      'cafe tacvba',
      'soda stereo',
      'enanitos verdes',
      'heroes del silencio',
      'coldplay',
      'imagine dragons',
      'linkin park',
      'red hot chili peppers',
      'nirvana',
      'foo fighters',
      'green day',
      'queen',
      'ac dc',
      'metallica',
      'guns n roses',
      'the strokes',
      'arctic monkeys',
      'molotov',
      'zoe',
      'jaguares',
      'panic at the disco',
      'my chemical romance',
      'blink 182',
      'maroon 5',
    ],
    keywords: ['rock', 'metal', 'punk', 'alternativo', 'alternative', 'grunge'],
  );

  static const electronica = MusicStyle(
    id: 'electronica',
    label: 'Electrónica / Energía',
    short: 'Electrónica',
    query: 'electronica edm exitos para bailar',
    artists: [
      'david guetta',
      'calvin harris',
      'martin garrix',
      'avicii',
      'tiesto',
      'marshmello',
      'the chainsmokers',
      'skrillex',
      'alan walker',
      'kygo',
      'deadmau5',
      'zedd',
      'swedish house mafia',
      'dj snake',
      'diplo',
    ],
    keywords: [
      'edm',
      'electro',
      'electronica',
      'house',
      'techno',
      'trance',
      'dubstep',
      'dance',
    ],
  );

  static const chill = MusicStyle(
    id: 'chill',
    label: 'Chill / Acústico',
    short: 'Chill / Acústico',
    query: 'chill acustico relajante',
    artists: [
      'cigarettes after sex',
      'boy pablo',
      'khruangbin',
      'mac demarco',
      'rels b',
      'beach house',
      'novo amor',
    ],
    keywords: [
      'acustico',
      'acoustic',
      'lofi',
      'lo fi',
      'chill',
      'piano',
      'unplugged',
      'instrumental',
      'relax',
      'relajante',
    ],
  );

  static const List<MusicStyle> all = [
    rap,
    regional,
    urbano,
    romantico,
    rock,
    electronica,
    chill,
  ];

  static MusicStyle? byId(String id) {
    for (final s in all) {
      if (s.id == id) return s;
    }
    return null;
  }

  static String _n(String s) => TrackDedupe.normalize(s);

  /// Estilo de un artista por la lista de conocidos, o null.
  static MusicStyle? ofArtist(
    String name, {
    Map<String, String> learned = const {},
  }) {
    final n = _n(name);
    if (n.isEmpty) return null;
    final l = learned[n];
    if (l != null) return byId(l);
    for (final s in all) {
      if (s.artists.contains(n)) return s;
    }
    return null;
  }

  /// Estilo de una canción: primero por sus artistas (conocidos o aprendidos
  /// por co-escucha), luego por palabras clave en título/artista/álbum.
  static MusicStyle? ofTrack(
    TrackDto t, {
    Map<String, String> learned = const {},
  }) {
    for (final a in t.artists) {
      final s = ofArtist(a.name, learned: learned);
      if (s != null) return s;
    }
    final text = ' ${_n('${t.title} ${t.artistLine} ${t.album?.name ?? ''}')} ';
    for (final s in all) {
      for (final k in s.keywords) {
        if (text.contains(' ${_n(k)} ')) return s;
      }
    }
    return null;
  }
}

/// Una canción del historial/Me gusta con su peso (reproducciones).
class StyleSample {
  final TrackDto track;
  final double weight;
  const StyleSample(this.track, this.weight);
}

/// Un estilo real del usuario con las canciones semilla que lo definen.
class StyleCluster {
  final MusicStyle style;
  final double weight;
  final List<String> artists;
  final List<TrackDto> seeds;
  const StyleCluster({
    required this.style,
    required this.weight,
    required this.artists,
    required this.seeds,
  });
}

class StyleClustering {
  final List<StyleCluster> clusters;

  /// artista (normalizado) → id de estilo aprendido por co-escucha.
  final Map<String, String> learned;
  const StyleClustering(this.clusters, this.learned);
}

class StyleClusters {
  StyleClusters._();

  /// Agrupa lo que escucha el usuario en estilos reales.
  ///
  /// [samples] va en el orden en que se escuchó (lo más reciente primero):
  /// los artistas sin estilo conocido (nicho: Green A, Solitario, Coy
  /// Sifuentes…) toman el estilo de los artistas que suenan junto a ellos.
  /// [extraArtistStyles] permite sumar artistas elegidos en el onboarding
  /// (nombre normalizado → id de estilo).
  static StyleClustering build(
    List<StyleSample> samples, {
    int maxStyles = 5,
    int minTracks = 3,
    Map<String, String> extraArtistStyles = const {},
  }) {
    String primary(TrackDto t) =>
        t.artists.isEmpty ? '' : TrackDedupe.normalize(t.artists.first.name);

    // 1) Estilo conocido de cada artista.
    final artistStyle = <String, String>{...extraArtistStyles};
    for (final s in samples) {
      final a = primary(s.track);
      if (a.isEmpty || artistStyle.containsKey(a)) continue;
      final st = MusicStyles.ofTrack(s.track, learned: artistStyle);
      if (st != null) artistStyle[a] = st.id;
    }

    // 2) Co-escucha: un artista sin estilo toma el de sus vecinos en la secuencia.
    final learned = <String, String>{};
    final votes = <String, Map<String, double>>{};
    for (var i = 0; i < samples.length; i++) {
      final a = primary(samples[i].track);
      if (a.isEmpty || artistStyle.containsKey(a)) continue;
      for (var d = -2; d <= 2; d++) {
        if (d == 0) continue;
        final j = i + d;
        if (j < 0 || j >= samples.length) continue;
        final b = primary(samples[j].track);
        final st = artistStyle[b];
        if (b.isEmpty || b == a || st == null) continue;
        final m = votes.putIfAbsent(a, () => {});
        m[st] = (m[st] ?? 0) + (d.abs() == 1 ? 1.0 : 0.6);
      }
    }
    votes.forEach((artist, m) {
      final total = m.values.fold<double>(0, (x, y) => x + y);
      final best = m.entries.reduce((x, y) => x.value >= y.value ? x : y);
      if (total >= 2 && best.value / total >= 0.6) learned[artist] = best.key;
    });
    final allArtistStyle = {...artistStyle, ...learned};

    // 3) Agrupar por estilo.
    final byStyle = <String, List<StyleSample>>{};
    for (final s in samples) {
      final a = primary(s.track);
      final id =
          allArtistStyle[a] ??
          MusicStyles.ofTrack(s.track, learned: allArtistStyle)?.id;
      if (id == null) continue;
      byStyle.putIfAbsent(id, () => []).add(s);
    }
    final clusters = <StyleCluster>[];
    byStyle.forEach((id, list) {
      final style = MusicStyles.byId(id);
      if (style == null) return;
      final byTrack = <String, StyleSample>{};
      for (final s in list) {
        final key = TrackDedupe.titleArtistKey(s.track);
        final old = byTrack[key];
        byTrack[key] = old == null
            ? s
            : StyleSample(old.track, old.weight + s.weight);
      }
      if (byTrack.length < minTracks) return;
      final tracks = byTrack.values.toList()
        ..sort((a, b) => b.weight.compareTo(a.weight));
      final artistW = <String, double>{};
      final artistName = <String, String>{};
      for (final s in tracks) {
        if (s.track.artists.isEmpty) continue;
        final n = s.track.artists.first.name;
        artistW[n] = (artistW[n] ?? 0) + s.weight;
        artistName[n] = n;
      }
      final artists = artistW.keys.toList()
        ..sort((a, b) => artistW[b]!.compareTo(artistW[a]!));
      clusters.add(
        StyleCluster(
          style: style,
          weight: tracks.fold<double>(0, (x, y) => x + y.weight),
          artists: artists.take(6).toList(),
          seeds: [for (final s in tracks) s.track],
        ),
      );
    });
    clusters.sort((a, b) => b.weight.compareTo(a.weight));
    return StyleClustering(clusters.take(maxStyles).toList(), learned);
  }
}
