import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../dto/taste_dto.dart';
import 'taste_dao.dart';
import 'track_dedupe.dart';

/// Un género del onboarding rápido. [pickerGenres] son los ids de
/// [TasteDao.genres] que alimenta (y que MusicStyles.fromPickerGenre
/// convierte en estilo), así Home, «Mix global» y DJ Pulso lo usan igual
/// que el selector grande de artistas.
class QuickGenre {
  final String id;
  final String label;
  final String emoji;
  final List<String> pickerGenres;
  const QuickGenre(this.id, this.label, this.emoji, this.pickerGenres);
}

/// v1.0.13 · Onboarding rápido de gustos (15 s): 3–5 géneros y, si quiere,
/// algunos artistas. 100 % neutral: listas equilibradas de muchos géneros,
/// nada de los gustos de otra persona.
class TasteQuickStart {
  TasteQuickStart._();

  static const int minPicks = 3;
  static const int maxPicks = 5;
  static const int artistsPerGenre = 6;

  /// Géneros equilibrados (orden fijo; ninguno destacado).
  static const List<QuickGenre> genres = [
    QuickGenre('pop', 'Pop', '✨', ['pop_latino', 'pop']),
    QuickGenre('rock', 'Rock', '🎸', ['rock_es', 'rock']),
    QuickGenre('urbano', 'Urbano / Reggaetón', '🔥', ['urbano']),
    QuickGenre('regional', 'Regional mexicano', '🤠', ['regional', 'corridos']),
    QuickGenre('tropical', 'Tropical', '🌴', ['cumbia']),
    QuickGenre('rap', 'Rap / Hip-hop', '🎤', ['rap_mx', 'hiphop']),
    QuickGenre('electronica', 'Electrónica', '🎧', ['electronica']),
    QuickGenre('baladas', 'Baladas', '💗', ['baladas']),
    QuickGenre('indie', 'Indie', '🌙', ['indie']),
  ];

  static QuickGenre? byId(String id) {
    for (final g in genres) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// Artistas sugeridos para un género: intercala las listas de sus
  /// géneros del selector (p. ej. pop latino + pop en inglés), sin repetir.
  static List<String> suggestedArtists(
    String genreId, {
    int take = artistsPerGenre,
  }) {
    final g = byId(genreId);
    if (g == null) return const [];
    final lists = [
      for (final pg in g.pickerGenres)
        TasteDao.genreById(pg)?.artists ?? const <String>[],
    ];
    final out = <String>[];
    final seen = <String>{};
    for (var i = 0; out.length < take; i++) {
      var any = false;
      for (final l in lists) {
        if (i < l.length) {
          any = true;
          final n = TrackDedupe.normalize(l[i]);
          if (seen.add(n)) out.add(l[i]);
          if (out.length >= take) break;
        }
      }
      if (!any) break;
    }
    return out;
  }

  /// ¿Mostrar el onboarding rápido? Solo a quien todavía no tiene NADA:
  /// sin historial, sin gustos guardados, sin Me gusta y sin haberlo
  /// completado u omitido. Nunca sin pantalla (Android Auto / segundo plano).
  static bool shouldShow({
    required bool foreground,
    required bool doneOrSkipped,
    required bool hasTaste,
    required int historyCount,
    required int likedCount,
  }) {
    if (!foreground || doneOrSkipped) return false;
    if (hasTaste) return false;
    return historyCount == 0 && likedCount == 0;
  }

  /// La selección es válida: 3–5 géneros, o al menos 3 artistas (y nunca
  /// más de 5 géneros).
  static bool canSave(Set<String> genreIds, Set<String> artists) {
    final g = genreIds.length;
    if (g > maxPicks) return false;
    return g >= minPicks || artists.length >= minPicks;
  }

  /// Arma (o fusiona con [existing]) el perfil de gustos con lo elegido.
  /// Cada género aporta su peso aunque no elija artistas, y cada artista
  /// queda etiquetado con su género (para estilos y DJ).
  static TasteProfileDto buildProfile({
    required Set<String> genreIds,
    required Map<String, String> artistGenre,
    TasteProfileDto? existing,
    DateTime? now,
  }) {
    final byName = <String, TasteArtistDto>{
      for (final a in existing?.artists ?? const <TasteArtistDto>[])
        TrackDedupe.normalize(a.name): a,
    };
    final picked = <String>{};
    artistGenre.forEach((name, gid) {
      final g = byId(gid);
      final n = TrackDedupe.normalize(name);
      if (g == null || n.isEmpty) return;
      picked.add(n);
      final prev = byName[n];
      final genres = {...?prev?.genres, g.pickerGenres.first}.toList();
      byName[n] =
          prev?.copyWith(genres: genres) ??
          TasteArtistDto(
            id: '$quickIdPrefix$n',
            name: name.trim(),
            thumbs: const [],
            genres: genres,
          );
    });
    // Sin artistas elegidos: los 2 primeros sugeridos de cada género
    // siembran el perfil (para que Home y el DJ tengan por dónde empezar).
    if (picked.isEmpty) {
      for (final gid in genreIds) {
        final g = byId(gid);
        if (g == null) continue;
        for (final name in suggestedArtists(gid, take: 2)) {
          final n = TrackDedupe.normalize(name);
          byName.putIfAbsent(
            n,
            () => TasteArtistDto(
              id: '$quickIdPrefix$n',
              name: name,
              thumbs: const [],
              genres: [g.pickerGenres.first],
            ),
          );
        }
      }
    }
    final weights = <String, int>{};
    for (final a in byName.values) {
      for (final g in a.genres) {
        weights[g] = (weights[g] ?? 0) + 1;
      }
    }
    // El género elegido pesa por sí mismo (2) aunque no haya artistas.
    for (final gid in genreIds) {
      final g = byId(gid);
      if (g == null) continue;
      for (final pg in g.pickerGenres) {
        weights[pg] = (weights[pg] ?? 0) + 2;
      }
    }
    return TasteProfileDto(
      artists: byName.values.toList(),
      related: existing?.related ?? const [],
      extended: existing?.extended ?? const [],
      genres: weights,
      updatedAt: now ?? DateTime.now(),
    );
  }

  /// Id de artistas elegidos sin buscar en YouTube Music (no tienen
  /// browse id; el círculo los salta y se usan por nombre).
  static const String quickIdPrefix = 'quick:';

  static bool isQuickId(String id) => id.startsWith(quickIdPrefix);

  // ------------------------------------------------------- Persistencia

  static const String _flag = 'pulso_taste_quickstart.flag';

  static Future<bool> doneOrSkipped() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return await File('${dir.path}/$_flag').exists();
    } catch (_) {
      return true;
    }
  }

  static Future<void> markDone({bool skipped = false}) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/$_flag').writeAsString(
        '${skipped ? 'skipped' : 'done'} ${DateTime.now().toIso8601String()}',
        flush: true,
      );
    } catch (_) {}
  }

  /// Guarda lo elegido en el perfil activo (Home, Mix global y DJ lo leen
  /// de inmediato vía TasteDao.active / TasteDao.revision).
  static Future<TasteProfileDto> save(
    String profileId, {
    required Set<String> genreIds,
    required Map<String, String> artistGenre,
  }) async {
    final existing = await TasteDao.load(profileId);
    final taste = buildProfile(
      genreIds: genreIds,
      artistGenre: artistGenre,
      existing: existing,
    );
    await TasteDao.save(profileId, taste);
    await markDone();
    return taste;
  }
}
