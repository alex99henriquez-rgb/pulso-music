/// v1.0.11 · Contexto de escucha actual: una sesión del DJ o una estación
/// de un estilo («Rap conciencia») o de un ánimo («Para relajarse», «Con
/// energía»). Sirve para leer los saltos según el contexto.
class ListenContext {
  /// Clave del contexto (`style:rap`, `energy`, `mood:relax`…).
  final String key;

  /// Estilo concreto (`rap`), si el contexto es de un estilo.
  final String? styleId;

  const ListenContext(this.key, {this.styleId});

  @override
  String toString() => 'ListenContext($key)';
}

class ListeningContext {
  ListeningContext._();

  static ListenContext? _current;
  static Set<String> _trackIds = const {};

  static ListenContext? get current => _current;

  /// Activa [ctx] para estas canciones (las del set o la estación).
  static void set(ListenContext ctx, Iterable<String> trackIds) {
    if (_current?.key != ctx.key) _trackIds = <String>{};
    _current = ctx;
    _trackIds = {..._trackIds, ...trackIds};
  }

  static void clear() {
    _current = null;
    _trackIds = const {};
  }

  /// El contexto vale solo para canciones que entraron por él.
  static ListenContext? forTrack(String trackId) =>
      _current != null && _trackIds.contains(trackId) ? _current : null;
}

/// Canciones saltadas dentro de un contexto: no vuelven a ese contexto
/// mientras la app siga abierta (el gusto global casi no se toca).
class ContextSkips {
  ContextSkips._();
  static final ContextSkips I = ContextSkips._();

  final Map<String, Set<String>> _byContext = {};

  void add(String contextKey, String trackId) =>
      _byContext.putIfAbsent(contextKey, () => <String>{}).add(trackId);

  bool contains(String contextKey, String trackId) =>
      _byContext[contextKey]?.contains(trackId) ?? false;

  void clear() => _byContext.clear();
}
