import 'dart:math';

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

  /// v1.0.11 · Búsquedas ancladas a referentes reales del estilo (se eligen
  /// al azar para que cada sesión arranque distinta).
  final List<String> queries;

  /// v1.0.11 · Señales de que una canción NO es de este estilo (pop
  /// romántico, reggaetón, baladas, versiones acústicas…). Pesan sobre lo
  /// aprendido por escucha cercana; un referente curado solo las pierde
  /// ante [hardNegatives].
  final List<String> negativeKeywords;

  /// Covers / karaoke: fuera aunque el artista sea del estilo.
  final List<String> hardNegatives;

  /// Estilo estricto (rap conciencia): lo aprendido por escucha cercana
  /// necesita más evidencia y el set siempre abre con un referente real.
  final bool strict;

  const MusicStyle({
    required this.id,
    required this.label,
    required this.short,
    required this.query,
    this.artists = const [],
    this.keywords = const [],
    this.queries = const [],
    this.negativeKeywords = const [],
    this.hardNegatives = const ['karaoke', 'cover'],
    this.strict = false,
  });

  /// Búsquedas de respaldo (ancladas si las hay).
  List<String> get allQueries => queries.isEmpty ? [query] : queries;
}

/// v1.0.11 · Lo que el usuario enseñó saltando canciones dentro de un estilo:
/// «esta canción me gusta, pero NO para Rap conciencia». Se guarda con las
/// señales de gusto del perfil (pulso_taste_signals.json).
class StyleVetoes {
  StyleVetoes();
  static StyleVetoes I = StyleVetoes();

  /// Saltos (en ese estilo) que bastan para soltar la asociación aprendida
  /// de un artista con el estilo.
  static const int artistThreshold = 2;

  final Map<String, Set<String>> _tracks = {};
  final Map<String, Map<String, int>> _artistSkips = {};

  bool isTrackVetoed(String styleId, String trackId) =>
      _tracks[styleId]?.contains(trackId) ?? false;

  bool isArtistVetoed(String styleId, String artistNorm) =>
      (_artistSkips[styleId]?[artistNorm] ?? 0) >= artistThreshold;

  int artistSkips(String styleId, String artistNorm) =>
      _artistSkips[styleId]?[artistNorm] ?? 0;

  /// Saltó [t] dentro de una sesión de [styleId]. Si la canción estaba en
  /// el estilo solo por aprendizaje (no por un referente curado ni por
  /// palabra clave), sale del estilo y su artista pierde fuerza; con
  /// [artistThreshold] saltos la asociación aprendida se descarta.
  void onContextSkip(String styleId, TrackDto t) {
    final style = MusicStyles.byId(styleId);
    if (style == null || t.id.isEmpty) return;
    if (MusicStyles.isCore(t, style)) return; // referente real: solo la sesión
    _tracks.putIfAbsent(styleId, () => <String>{}).add(t.id);
    for (final a in t.artists.take(2)) {
      final n = TrackDedupe.normalize(a.name);
      if (n.isEmpty || style.artists.contains(n)) continue;
      final m = _artistSkips.putIfAbsent(styleId, () => <String, int>{});
      m[n] = (m[n] ?? 0) + 1;
    }
  }

  void clear() {
    _tracks.clear();
    _artistSkips.clear();
  }

  Map<String, dynamic> toJson() => {
    'tracks': {for (final e in _tracks.entries) e.key: e.value.toList()},
    'artists': _artistSkips,
  };

  void load(Object? j) {
    clear();
    if (j is! Map) return;
    final t = j['tracks'];
    if (t is Map) {
      t.forEach((k, v) {
        if (k is String && v is List) {
          _tracks[k] = {
            for (final x in v)
              if (x is String) x,
          };
        }
      });
    }
    final a = j['artists'];
    if (a is Map) {
      a.forEach((k, v) {
        if (k is String && v is Map) {
          _artistSkips[k] = {
            for (final e in v.entries)
              if (e.key is String && e.value is num)
                e.key as String: (e.value as num).toInt(),
          };
        }
      });
    }
  }
}

class MusicStyles {
  MusicStyles._();

  static const rap = MusicStyle(
    id: 'rap',
    label: 'Rap conciencia / Hip-Hop',
    short: 'Rap conciencia',
    query: 'rap consciente letras profundas',
    strict: true,
    // v1.0.12: respaldo variado y representativo del GÉNERO (no de los
    // gustos de una persona). Los artistas propios del usuario van primero
    // (ver [MusicStyles.sessionQueries]).
    queries: [
      'rap consciente en español',
      'hip hop conciencia social',
      'rap latinoamericano letras profundas',
      'boom bap español',
      'rap reflexivo',
      'Canserbero',
      'Nach rap',
      'Kase.O',
      'Residente rap',
      'Ana Tijoux',
      'Akapellah',
      'Vico C',
      'Tiro de Gracia',
      'Kendrick Lamar',
      'J. Cole',
      'Nas hip hop',
    ],
    negativeKeywords: [
      'balada',
      'baladas',
      'romantica',
      'romanticas',
      'bachata',
      'cumbia',
      'reggaeton',
      'perreo',
      'dembow',
      'mariachi',
      'banda',
      'corrido',
      'corridos',
      'acustico',
      'acustica',
      'version acustica',
      'unplugged',
      'pop',
      'lofi',
      'lo fi',
    ],
    artists: [
      'green a',
      'solitario',
      'coy sifuentes',
      'nach',
      'sharif',
      'rafael lechowski',
      'rapsusklei',
      'kase o',
      'toteking',
      'tote king',
      'foyone',
      'ambkor',
      'porta',
      'zpu',
      'xhelazz',
      'el chojin',
      'violadores del verso',
      'ana tijoux',
      'tiro de gracia',
      'vico c',
      'lasso mc',
      'cevlade',
      'mcklopedia',
      'nekro',
      'santaflow',
      'arianna puello',
      'apache',
      'lil supa',
      'rxnde akozta',
      'jayder',
      'bta',
      'hard gz',
      'ayax y prok',
      'natos y waor',
      'doble v',
      'mc rene',
      'tiano bless',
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
    queries: [
      'corridos tumbados',
      'banda sinaloense exitos',
      'norteño exitos',
      'regional mexicano nuevo',
      'sierreño',
      'Peso Pluma',
      'Grupo Frontera',
      'Carin Leon',
      'Calibre 50',
      'Los Tigres del Norte',
      'Banda MS',
      'Junior H',
    ],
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
    queries: [
      'reggaeton nuevo',
      'reggaeton clasico',
      'trap latino',
      'perreo',
      'dembow',
      'Bad Bunny',
      'Karol G',
      'Feid',
      'Daddy Yankee',
      'Rauw Alejandro',
      'Myke Towers',
      'Ozuna',
    ],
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
    queries: [
      'baladas romanticas en español',
      'pop latino romantico',
      'baladas pop',
      'canciones de amor',
      'Luis Miguel',
      'Ricardo Arjona',
      'Camilo',
      'Morat',
      'Sin Bandera',
      'Reik',
      'Alejandro Sanz',
    ],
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
      // v1.0.11: pop / R&B romántico que la escucha cercana metía en rap.
      'daaz',
      'camilo',
      'kenia os',
      'danna paola',
      'danna',
      'mau y ricky',
      'tini',
      'jesse joy',
      'jesse y joy',
      'ha ash',
      'natalia lafourcade',
      'enrique iglesias',
      'prince royce',
      'romeo santos',
      'alejandro fernandez',
      'yuridia',
      'rio roma',
      'matisse',
      'kany garcia',
      'joss favela',
      'lasso',
      'manuel turizo',
      'cnco',
      'luis fonsi',
      'tommy torres',
      'jessie reyez',
      'humbe',
      'dano',
      'santiago cruz',
    ],
    keywords: ['balada', 'baladas', 'romantica', 'romantic', 'love song'],
  );

  static const rock = MusicStyle(
    id: 'rock',
    label: 'Rock / Alternativo',
    short: 'Rock / Alternativo',
    query: 'rock alternativo en español e ingles',
    queries: [
      'rock en español',
      'rock alternativo',
      'rock clasico',
      'indie rock',
      'pop punk',
      'Soda Stereo',
      'Caifanes',
      'Coldplay',
      'Linkin Park',
      'Arctic Monkeys',
      'Heroes del Silencio',
      'Foo Fighters',
    ],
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
    queries: [
      'electronica para bailar',
      'house music',
      'edm festival',
      'deep house',
      'techno',
      'David Guetta',
      'Calvin Harris',
      'Avicii',
      'Martin Garrix',
      'Kygo',
    ],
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
    queries: [
      'chill acustico relajante',
      'lofi chill',
      'indie acustico',
      'canciones tranquilas',
      'Cigarettes After Sex',
      'Khruangbin',
      'Rels B',
      'Novo Amor',
      'Boy Pablo',
    ],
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

  /// v1.0.12: salsa, bachata, merengue y cumbia (antes no existía y esos
  /// usuarios no tenían estación propia).
  static const tropical = MusicStyle(
    id: 'tropical',
    label: 'Salsa / Bachata / Cumbia',
    short: 'Tropical',
    query: 'salsa bachata merengue cumbia exitos',
    queries: [
      'salsa clasica',
      'salsa romantica',
      'bachata exitos',
      'merengue clasico',
      'cumbia para bailar',
      'cumbia sonidera',
      'Marc Anthony',
      'Grupo Niche',
      'Hector Lavoe',
      'Aventura bachata',
      'Juan Luis Guerra',
      'Los Angeles Azules',
    ],
    artists: [
      'marc anthony',
      'grupo niche',
      'hector lavoe',
      'willie colon',
      'ruben blades',
      'celia cruz',
      'oscar d leon',
      'gilberto santa rosa',
      'victor manuelle',
      'frankie ruiz',
      'el gran combo de puerto rico',
      'la sonora ponceña',
      'jerry rivera',
      'eddie santiago',
      'tito rojas',
      'aventura',
      'juan luis guerra',
      'elvis crespo',
      'olga tañon',
      'wilfrido vargas',
      'los hermanos rosario',
      'johnny ventura',
      'sergio vargas',
      'toño rosario',
      'monchy y alexandra',
      'frank reyes',
      'anthony santos',
      'zacarias ferreira',
      'raulin rodriguez',
      'los angeles azules',
      'grupo 5',
      'agua marina',
      'la sonora dinamita',
      'celso piña',
      'los askis',
      'kumbia kings',
      'a b quintanilla',
      'rodolfo aicardi',
      'los mirlos',
      'tropical florida',
      'hermanos flores',
      'orquesta la solucion',
    ],
    keywords: [
      'salsa',
      'bachata',
      'merengue',
      'cumbia',
      'tropical',
      'son cubano',
      'vallenato',
      'sonidera',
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
    tropical,
  ];

  static MusicStyle? byId(String id) {
    for (final s in all) {
      if (s.id == id) return s;
    }
    return null;
  }

  static String _n(String s) => TrackDedupe.normalize(s);

  /// v1.0.12 · Géneros del selector de artistas (onboarding) → estilo. Todos
  /// los géneros cuentan (antes solo rap, urbano y regional, y un usuario de
  /// rock, pop o cumbia no sembraba nada).
  static String? fromPickerGenre(String genreId) => switch (genreId) {
    'rap_mx' || 'hiphop' => rap.id,
    'urbano' => urbano.id,
    'corridos' || 'regional' => regional.id,
    'pop_latino' || 'baladas' || 'pop' => romantico.id,
    'rock_es' || 'rock' || 'indie' => rock.id,
    'cumbia' || 'salsa' || 'bachata' || 'tropical' => tropical.id,
    'electronica' => electronica.id,
    _ => null,
  };

  /// v1.0.12 · Búsquedas de respaldo para una sesión de [style]: primero
  /// los artistas DEL USUARIO en ese estilo ([userArtists], de su historial
  /// y Me gusta), luego búsquedas variadas del género. Nunca artistas fijos
  /// de otra persona.
  static List<String> sessionQueries(
    MusicStyle style, {
    List<String> userArtists = const [],
    Random? rng,
    int take = 3,
  }) {
    final r = rng ?? Random();
    final own = <String>[];
    final seen = <String>{};
    for (final a in userArtists) {
      final n = _n(a);
      if (n.isEmpty || !seen.add(n)) continue;
      own.add(a.trim());
    }
    final ownPick = (own.take(6).toList()..shuffle(r));
    final out = <String>[];
    // Deja al menos un hueco para descubrir algo del género.
    final ownSlots = take <= 1 ? take : take - 1;
    for (final a in ownPick.take(ownSlots)) {
      out.add(a);
    }
    final generic = [...style.allQueries]..shuffle(r);
    for (final q in generic) {
      if (out.length >= take) break;
      if (seen.contains(_n(q))) continue;
      out.add(q);
    }
    return out;
  }

  /// Estilo curado de un artista (listas de referentes), o null.
  static MusicStyle? curatedOf(String name) {
    final n = _n(name);
    if (n.isEmpty) return null;
    for (final s in all) {
      if (s.artists.contains(n)) return s;
    }
    return null;
  }

  /// Estilo de un artista. v1.0.11: las listas curadas mandan sobre lo
  /// aprendido por escucha cercana (antes era al revés, y un artista pop
  /// entraba a «Rap conciencia» solo por sonar junto a raperos); y lo
  /// aprendido se descarta si el usuario lo fue saltando en ese estilo.
  static MusicStyle? ofArtist(
    String name, {
    Map<String, String> learned = const {},
  }) {
    final n = _n(name);
    if (n.isEmpty) return null;
    final curated = curatedOf(n);
    if (curated != null) return curated;
    final l = learned[n];
    if (l != null && !StyleVetoes.I.isArtistVetoed(l, n)) return byId(l);
    return null;
  }

  static bool _hasAny(String spacedText, List<String> words) {
    for (final w in words) {
      if (spacedText.contains(' ${_n(w)} ')) return true;
    }
    return false;
  }

  /// ¿Es un referente real del estilo (artista curado o palabra clave en el
  /// título)? El set de un estilo estricto abre siempre con uno de estos.
  static bool isCore(TrackDto t, MusicStyle style) {
    for (final a in t.artists) {
      if (style.artists.contains(_n(a.name))) return true;
    }
    final title = ' ${_n(t.title)} ';
    if (_hasAny(title, style.hardNegatives)) return false;
    return _hasAny(title, style.keywords);
  }

  /// Estilo de una canción: primero por sus artistas (curados, luego
  /// aprendidos por co-escucha), luego por palabras clave en
  /// título/artista/álbum; con filtros de géneros que no corresponden.
  static MusicStyle? ofTrack(
    TrackDto t, {
    Map<String, String> learned = const {},
  }) {
    MusicStyle? found;
    var curated = false;
    for (final a in t.artists) {
      final c = curatedOf(a.name);
      if (c != null) {
        found = c;
        curated = true;
        break;
      }
    }
    if (found == null) {
      for (final a in t.artists) {
        final s = ofArtist(a.name, learned: learned);
        if (s != null) {
          found = s;
          break;
        }
      }
    }
    final text = ' ${_n('${t.title} ${t.artistLine} ${t.album?.name ?? ''}')} ';
    if (found == null) {
      for (final s in all) {
        if (_hasAny(text, s.keywords)) {
          found = s;
          curated = true;
          break;
        }
      }
    }
    if (found == null) return null;
    final title = ' ${_n(t.title)} ';
    if (_hasAny(title, found.hardNegatives)) return null;
    if (!curated && _hasAny(text, found.negativeKeywords)) return null;
    if (StyleVetoes.I.isTrackVetoed(found.id, t.id)) return null;
    return found;
  }

  /// ¿La canción entra en [style]? (para sets y estaciones de un estilo).
  static bool matches(
    TrackDto t,
    MusicStyle style, {
    Map<String, String> learned = const {},
  }) => ofTrack(t, learned: learned)?.id == style.id;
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
  /// los artistas sin estilo conocido (nicho, de cualquier género) toman el
  /// estilo de los artistas que suenan junto a ellos (escucha cercana).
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
    // v1.0.11: el aprendizaje se mantiene, pero inteligente: un estilo
    // estricto (rap conciencia) pide más evidencia, lo que el usuario fue
    // saltando en ese estilo no se vuelve a aprender, y un artista cuyas
    // canciones llevan señales de otro género (balada, reggaetón, acústico…)
    // tampoco.
    final negByArtist = <String, String>{};
    for (final sm in samples) {
      final a = primary(sm.track);
      if (a.isNotEmpty) {
        negByArtist[a] =
            '${negByArtist[a] ?? ''} ${TrackDedupe.normalize('${sm.track.title} ${sm.track.album?.name ?? ''}')}';
      }
    }
    votes.forEach((artist, m) {
      final total = m.values.fold<double>(0, (x, y) => x + y);
      final best = m.entries.reduce((x, y) => x.value >= y.value ? x : y);
      final style = MusicStyles.byId(best.key);
      if (style == null) return;
      final minTotal = style.strict ? 3.0 : 2.0;
      final minRatio = style.strict ? 0.7 : 0.6;
      if (total < minTotal || best.value / total < minRatio) return;
      if (StyleVetoes.I.isArtistVetoed(style.id, artist)) return;
      final text = ' ${negByArtist[artist] ?? ''} ';
      if (MusicStyles._hasAny(text, style.negativeKeywords)) return;
      learned[artist] = best.key;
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
      if (StyleVetoes.I.isTrackVetoed(id, s.track.id)) continue;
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
