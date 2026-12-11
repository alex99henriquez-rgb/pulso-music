import 'package:apple_ytm/dao/home_blocks.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto t(int i, {String? artist, String? title, int dur = 180}) => TrackDto(
      id: 'id$i',
      title: title ?? 'Canción $i',
      artists: [MediaLinkDto(name: artist ?? 'Artista ${i % 12}')],
      durationSeconds: dur,
    );

List<TrackDto> range(int a, int b, {String? Function(int)? title}) =>
    [for (var i = a; i < b; i++) t(i, title: title?.call(i))];

HomeBlocks run({
  int seed = 1,
  HomeFilter filter = HomeFilter.all,
  double Function(TrackDto)? affinity,
  bool Function(TrackDto)? disliked,
  bool Function(TrackDto)? downloaded,
}) =>
    HomeBlocksBuilder.build(
      recentHistory: range(0, 40),
      liked: range(30, 90),
      discoveries: range(80, 140),
      forgottenPool: range(120, 180),
      affinity: affinity ?? (_) => 0,
      isDisliked: disliked ?? (_) => false,
      isDownloaded: downloaded ?? (_) => false,
      seed: seed,
      filter: filter,
    );

void main() {
  test('Tamaños: 6 para volver a escuchar, 5 selecciones, olvidados en carrusel', () {
    final b = run();
    expect(b.listenAgain.length, 6);
    expect(b.quickPicks.length, 5);
    expect(b.forgotten.length, 10);
  });

  test('Cero solapamiento entre bloques (por id y por título + artista)', () {
    for (var s = 0; s < 30; s++) {
      final b = run(seed: s);
      final all = [...b.listenAgain, ...b.quickPicks, ...b.forgotten];
      expect(all.map((e) => e.id).toSet().length, all.length, reason: 'ids repetidos con semilla $s');
      final keys = all.map((e) => '${e.title}|${e.artistLine}'.toLowerCase());
      expect(keys.toSet().length, all.length);
    }
  });

  test('Mismo título + artista con otro id tampoco se repite entre bloques', () {
    final b = HomeBlocksBuilder.build(
      recentHistory: [t(1, title: 'La flaca', artist: 'Jarabe')],
      liked: const [],
      discoveries: [t(2, title: 'La  Flaca', artist: 'jarabe'), t(3)],
      forgottenPool: [t(4, title: 'LA FLACA', artist: 'Jarabe')],
      affinity: (_) => 0,
      isDisliked: (_) => false,
      isDownloaded: (_) => false,
      seed: 3,
    );
    final all = [...b.listenAgain, ...b.quickPicks, ...b.forgotten];
    expect(all.where((e) => e.title.toLowerCase().replaceAll(' ', '') == 'laflaca').length, 1);
  });

  test('Rotación: misma semilla = mismo Inicio; otras semillas rotan el subconjunto', () {
    final a = run(seed: 7);
    final a2 = run(seed: 7);
    expect(a.listenAgain.map((e) => e.id), a2.listenAgain.map((e) => e.id));
    final seen = <String>{};
    var different = 0;
    String sig(HomeBlocks b) => b.listenAgain.map((e) => e.id).join(',');
    final first = sig(a);
    for (var s = 100; s < 120; s++) {
      final b = run(seed: s);
      seen.addAll(b.listenAgain.map((e) => e.id));
      if (sig(b) != first) different++;
    }
    expect(different, greaterThan(15), reason: 'casi todas las semillas dan otra selección');
    expect(seen.length, greaterThan(20), reason: 'sale variedad del pool, no siempre las mismas 6');
    // Selecciones rápidas también rotan.
    final qs = {for (var s = 0; s < 20; s++) run(seed: s).quickPicks.map((e) => e.id).join(',')};
    expect(qs.length, greaterThan(10));
  });

  test('La semilla cambia con sesión, franja horaria y refresco', () {
    final now = DateTime(2026, 12, 11, 9);
    final base = HomeBlocksBuilder.seedFor(sessionSeed: 5, refreshCount: 0, now: now);
    expect(HomeBlocksBuilder.seedFor(sessionSeed: 6, refreshCount: 0, now: now), isNot(base));
    expect(HomeBlocksBuilder.seedFor(sessionSeed: 5, refreshCount: 1, now: now), isNot(base));
    expect(HomeBlocksBuilder.seedFor(sessionSeed: 5, refreshCount: 0, now: DateTime(2026, 12, 11, 20)), isNot(base));
    expect(HomeBlocksBuilder.seedFor(sessionSeed: 5, refreshCount: 0, now: now), base);
  });

  test('«No me gusta» nunca aparece', () {
    final bad = {for (var i = 0; i < 180; i += 3) 'id$i'};
    for (var s = 0; s < 20; s++) {
      final b = run(seed: s, disliked: (x) => bad.contains(x.id));
      expect([...b.listenAgain, ...b.quickPicks, ...b.forgotten].any((e) => bad.contains(e.id)), isFalse);
    }
  });

  test('Saltos tempranos (afinidad baja) casi no salen; las que gustan salen más', () {
    final skipped = {for (var i = 0; i < 40; i += 2) 'id$i'}; // la mitad del historial
    var skippedPicks = 0, total = 0;
    for (var s = 0; s < 60; s++) {
      final b = run(seed: s, affinity: (x) => skipped.contains(x.id) ? -6 : 4);
      for (final e in b.listenAgain) {
        total++;
        if (skipped.contains(e.id)) skippedPicks++;
      }
    }
    expect(skippedPicks / total, lessThan(0.25));
  });

  test('Máximo 2 canciones por artista en Volver a escuchar', () {
    final b = HomeBlocksBuilder.build(
      recentHistory: [for (var i = 0; i < 30; i++) t(i, artist: i < 20 ? 'Mismo' : 'Otro $i')],
      liked: const [],
      discoveries: const [],
      forgottenPool: const [],
      affinity: (_) => 0,
      isDisliked: (_) => false,
      isDownloaded: (_) => false,
      seed: 4,
    );
    expect(b.listenAgain.where((e) => e.artistLine == 'Mismo').length, lessThanOrEqualTo(2));
    expect(b.listenAgain.length, 6);
  });

  test('Filtro Sin conexión: solo canciones descargadas', () {
    final dl = {for (var i = 0; i < 180; i += 2) 'id$i'};
    final b = run(seed: 2, filter: HomeFilter.offline, downloaded: (x) => dl.contains(x.id));
    final all = [...b.listenAgain, ...b.quickPicks, ...b.forgotten];
    expect(all, isNotEmpty);
    expect(all.every((e) => dl.contains(e.id)), isTrue);
  });

  test('Filtro Energía prioriza pistas enérgicas', () {
    expect(HomeEnergy.score(t(1, title: 'Fiesta Remix Perreo')), greaterThan(HomeEnergy.score(t(2, title: 'Piano acústico lento'))));
    final hot = {for (var i = 0; i < 180; i += 3) 'id$i'};
    TrackDto h(int i) => hot.contains('id$i') ? t(i, title: 'Fiesta remix $i') : t(i, title: 'Balada lenta piano $i');
    var hotAll = 0, hotEnergy = 0, n = 0;
    for (var s = 0; s < 40; s++) {
      HomeBlocks go(HomeFilter f) => HomeBlocksBuilder.build(
            recentHistory: [for (var i = 0; i < 60; i++) h(i)],
            liked: const [],
            discoveries: [for (var i = 60; i < 120; i++) h(i)],
            forgottenPool: const [],
            affinity: (_) => 0,
            isDisliked: (_) => false,
            isDownloaded: (_) => false,
            seed: s,
            filter: f,
          );
      hotAll += go(HomeFilter.all).listenAgain.where((e) => hot.contains(e.id)).length;
      hotEnergy += go(HomeFilter.energy).listenAgain.where((e) => hot.contains(e.id)).length;
      n += 6;
    }
    expect(hotEnergy, greaterThan(hotAll));
    expect(hotEnergy / n, greaterThan(0.5));
  });

  test('Sin datos: no truena y devuelve listas vacías', () {
    final b = HomeBlocksBuilder.build(
      recentHistory: const [],
      liked: const [],
      discoveries: const [],
      forgottenPool: const [],
      affinity: (_) => 0,
      isDisliked: (_) => false,
      isDownloaded: (_) => false,
      seed: 1,
    );
    expect(b.listenAgain, isEmpty);
    expect(b.quickPicks, isEmpty);
    expect(b.forgotten, isEmpty);
  });
}
