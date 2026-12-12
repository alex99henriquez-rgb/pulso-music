import 'dart:math' as math;

import 'dj_sets.dart';

/// v1.0.7 · Guiones del DJ en español natural y cercano.
///
/// Cada frase sale de varias plantillas por tipo de set, se adapta a la hora
/// del día, al nombre del usuario y a sus artistas reales, y la memoria
/// [DjPhraseMemory] evita repetir las últimas frases.
class DjPhraseMemory {
  final int keep;
  final List<String> _recent = [];
  DjPhraseMemory({this.keep = 8});

  bool seen(String phrase) => _recent.contains(phrase);

  void remember(String phrase) {
    _recent
      ..remove(phrase)
      ..add(phrase);
    while (_recent.length > keep) {
      _recent.removeAt(0);
    }
  }

  List<String> get recent => List.unmodifiable(_recent);
  void clear() => _recent.clear();
}

class DjScripts {
  DjScripts._();

  static const _genericNames = {
    'perfil',
    'principal',
    'default',
    'usuario',
    'user',
    'yo',
    'invitado',
  };

  /// Primer nombre limpio, o null si es genérico («Perfil principal»).
  static String? cleanName(String? raw) {
    if (raw == null) return null;
    final first = raw.trim().split(RegExp(r'\s+')).first;
    if (first.isEmpty || first.length > 14) return null;
    if (_genericNames.contains(first.toLowerCase())) return null;
    return first[0].toUpperCase() + first.substring(1);
  }

  static String greeting(int hour) {
    if (hour >= 5 && hour < 12) return 'Buenos días';
    if (hour >= 12 && hour < 19) return 'Buenas tardes';
    return 'Buenas noches';
  }

  /// Franja del día para adaptar el tono.
  static String daypart(int hour) {
    if (hour >= 5 && hour < 12) return 'mañana';
    if (hour >= 12 && hour < 19) return 'tarde';
    if (hour >= 19) return 'noche';
    return 'madrugada';
  }

  static String _who(List<String> artists) {
    if (artists.isEmpty) return 'tus canciones';
    if (artists.length == 1) return artists.first;
    return '${artists[0]} y ${artists[1]}';
  }

  // ----------------------------------------------------------- Plantillas

  static const Map<DjKind, List<String>> _intro = {
    DjKind.favorites: [
      'Arrancamos con lo que más repetís de {who}.',
      'Primero lo tuyo: {n} canciones de {who} que no te cansás de poner.',
      'Empezamos en casa, con {who}, que son de tus más repetidas.',
      'Un set con lo que más escuchás: {who}. Dale play a lo seguro.',
      'Tus favoritas mandan en este bloque: {who} y compañía.',
      'Vamos con los clásicos de tu semana: {who}.',
    ],
    DjKind.fresh: [
      'Ahora van {n} joyas nuevas en la línea de {style}.',
      'Te traigo {n} descubrimientos que todavía no habías escuchado, cerca de {who}.',
      'Música nueva para vos: {n} temas parecidos a lo que ponés, tipo {who}.',
      'Salimos a explorar: {n} canciones frescas en la onda de {style}.',
      'Mirá lo que encontré: {n} joyas nuevas que encajan con tu gusto.',
      'Un bloque de estrenos para tus oídos, en la línea de {style}.',
    ],
    DjKind.forgotten: [
      'Un respiro con éxitos que tenías olvidados.',
      'Hacía tiempo que no sonaban: {n} canciones que te encantaban, como las de {who}.',
      'Viaje al pasado: {n} temas tuyos que se quedaron guardados.',
      'Desempolvamos {n} éxitos olvidados, con {who} abriendo.',
      '¿Te acordás de estas? Un bloque de canciones que dejaste de escuchar.',
      'Toca revivir lo que ya fue tuyo: {who} y más.',
    ],
    DjKind.energy: [
      'Subimos el ritmo con tu lado más prendido.',
      'Ahora sí, a prender esto: {n} canciones con toda la energía.',
      'Pisamos el acelerador con {who}. Que no pare la fiesta.',
      'Bloque prendido: {n} temas para moverse, arrancando con {who}.',
      'Se acabó la calma: vamos con lo más movido de tu música.',
      'Energía arriba, {n} canciones para no quedarse quieto.',
    ],
    DjKind.relax: [
      'Bajamos revoluciones con {n} canciones para relajarse.',
      'Un respiro: algo tranquilo con {who}.',
      'Momento chill. {n} temas para soltar la tensión.',
      'Aflojamos el ritmo un rato, con {who} en la voz.',
      'Un set suave para esta {daypart}, sin prisa.',
      'Respirá hondo: {n} canciones calmadas en camino.',
    ],
    DjKind.style: [
      'Sesión de {style}: {who} abre el set.',
      'Entramos de lleno en {style}, sin mezclar otros géneros.',
      'Set de {style}: tus semillas más {n} canciones parecidas.',
      'Hoy toca {style}. Empezamos con {who}.',
      'Pura {style} durante {n} canciones, tal como te gusta.',
      'Un bloque de {style} armado con lo que de verdad escuchás.',
    ],
    DjKind.noRepeat: [
      'Nada repetido: {n} canciones que no han sonado en esta sesión.',
      'Set sin repetir, solo temas frescos para tu {daypart}.',
      'Cero repeticiones: {n} canciones distintas, con {who}.',
      'Para que no se sienta repetido, aquí van {n} temas que no escuchaste hoy.',
      'Cambio total: canciones que no sonaron en un buen rato.',
    ],
  };

  static const Map<DjKind, List<String>> _transition = {
    DjKind.favorites: [
      'Cambiando de vibra… volvemos a lo que más escuchás.',
      'Listo, regresamos a tus favoritas.',
      'Va, nos vamos con tus más repetidas.',
      'Un cambio rápido y vuelven tus temas de siempre.',
    ],
    DjKind.fresh: [
      'Listo, pasamos a descubrimientos nuevos.',
      'Cambiando de vibra… vamos con música que no habías escuchado.',
      'Va, salimos a buscar joyas nuevas.',
      'Un giro: ahora puro descubrimiento.',
    ],
    DjKind.forgotten: [
      'Cambiando de vibra… un respiro con éxitos olvidados.',
      'Listo, abrimos el baúl de los recuerdos.',
      'Va, vamos con canciones que tenías olvidadas.',
      'Un cambio de aire: ahora, éxitos de antes.',
    ],
    DjKind.energy: [
      'Cambiando de vibra… vamos con algo más prendido.',
      'Listo, subimos el ritmo.',
      'Va, ahora con más energía.',
      'Ahí vamos: lo más movido de tu música.',
    ],
    DjKind.relax: [
      'Cambiando de vibra… algo más tranquilo.',
      'Listo, bajamos un poco las revoluciones.',
      'Va, un respiro con algo suave.',
      'Cambio de aire: a relajarse un rato.',
    ],
    DjKind.style: [
      'Cambiando de vibra… vamos con {style}.',
      'Listo, pasamos a {style}.',
      'Va, ahora toca {style}.',
      'Un giro hacia {style}, sin mezclar géneros.',
    ],
    DjKind.noRepeat: [
      'Listo, ahora nada repetido.',
      'Cambiando de vibra… solo canciones nuevas para esta sesión.',
      'Va, sin repetir ni una.',
      'Un cambio total: temas que no han sonado.',
    ],
  };

  static const List<String> _openers = [
    '{greet}{comma}',
    '{greet}{comma} aquí tu DJ.',
    '{greet}{comma} arrancamos.',
    'Hola{comma} empezamos.',
  ];

  static String _fill(
    String template,
    DjSet set, {
    String? name,
    int hour = 12,
  }) {
    final style =
        set.styleLabel ??
        (set.artists.isNotEmpty ? set.artists.first : 'tu música');
    return template
        .replaceAll('{who}', _who(set.artists))
        .replaceAll('{style}', style)
        .replaceAll('{n}', '${set.length}')
        .replaceAll('{daypart}', daypart(hour))
        .replaceAll('{greet}', greeting(hour))
        .replaceAll('{comma}', name == null ? '' : ', $name');
  }

  static String _pick(
    List<String> options,
    DjSet set,
    DjPhraseMemory? memory,
    math.Random rng, {
    String? name,
    int hour = 12,
    String prefix = '',
  }) {
    final rendered = [
      for (final o in options)
        '$prefix${_fill(o, set, name: name, hour: hour)}',
    ];
    final fresh = [
      for (final r in rendered)
        if (memory == null || !memory.seen(r)) r,
    ];
    String out;
    if (fresh.isNotEmpty) {
      out = fresh[rng.nextInt(fresh.length)];
    } else {
      // Todas se usaron hace poco: la que lleva más tiempo sin salir.
      final recent = memory!.recent;
      out = rendered.reduce(
        (a, b) => recent.indexOf(a) <= recent.indexOf(b) ? a : b,
      );
    }
    memory?.remember(out);
    return out;
  }

  /// Frase de presentación del set. Con [first] suma un saludo de la hora.
  static String intro(
    DjSet set, {
    String? name,
    int hour = 12,
    bool first = false,
    DjPhraseMemory? memory,
    math.Random? rng,
  }) {
    final r = rng ?? math.Random();
    final body = _pick(
      _intro[set.kind]!,
      set,
      memory,
      r,
      name: name,
      hour: hour,
    );
    if (!first) return body;
    final opener = _fill(
      _openers[r.nextInt(_openers.length)],
      set,
      name: name,
      hour: hour,
    );
    final text = '$opener $body'.replaceAll('  ', ' ');
    // La memoria guarda la versión completa también.
    memory?.remember(text);
    return text;
  }

  /// Frase corta al pulsar «Cambiar vibra» o pedir otro ánimo.
  static String transition(
    DjSet to, {
    int hour = 12,
    DjPhraseMemory? memory,
    math.Random? rng,
  }) {
    return _pick(
      _transition[to.kind]!,
      to,
      memory,
      rng ?? math.Random(),
      hour: hour,
    );
  }

  /// Cuántas plantillas hay por tipo (para pruebas de variedad).
  static int introVariants(DjKind k) => _intro[k]!.length;
  static int transitionVariants(DjKind k) => _transition[k]!.length;
}
