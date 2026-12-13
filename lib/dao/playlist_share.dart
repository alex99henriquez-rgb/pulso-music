import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../dto/playlist_dto.dart';
import '../dto/track_dto.dart';

/// Playlist recibida de otra persona.
class SharedPlaylist {
  final String name;
  final List<TrackDto> tracks;
  final String code;
  const SharedPlaylist({
    required this.name,
    required this.tracks,
    required this.code,
  });
}

/// v1.0.14 · Compartir e importar playlists entre usuarios de Pulso.
///
/// El mensaje lleva un resumen bonito y un código «PULSO-PL1:…» (JSON
/// comprimido en base64url, sin datos personales: solo nombre de la lista y
/// canciones). Pegar el mensaje entero en «Importar playlist compartida»
/// recrea la lista.
class PlaylistShare {
  PlaylistShare._();

  static const String prefix = 'PULSO-PL1:';
  static const int maxTracks = 300;
  static final RegExp _codeRe = RegExp(r'PULSO-PL1:([A-Za-z0-9_\-]+)');

  static Map<String, dynamic> _compact(TrackDto t) {
    final thumbs = [...t.thumbs]..sort((a, b) => a.width.compareTo(b.width));
    final thumb =
        thumbs.where((x) => x.width >= 100).firstOrNull ?? thumbs.lastOrNull;
    return {
      'i': t.id,
      't': t.title,
      if (t.artists.isNotEmpty) 'a': [for (final a in t.artists) a.name],
      if (t.durationSeconds != null) 'd': t.durationSeconds,
      if (thumb != null && thumb.url.isNotEmpty) 'u': thumb.url,
    };
  }

  static TrackDto _expand(Map m) => TrackDto(
    id: (m['i'] ?? '').toString(),
    title: (m['t'] ?? '').toString(),
    artists: [
      for (final a in (m['a'] as List? ?? const []))
        if (a is String) MediaLinkDto(name: a),
    ],
    durationSeconds: (m['d'] as num?)?.toInt(),
    thumbs: m['u'] is String
        ? [ThumbDto(url: m['u'] as String, width: 120, height: 120)]
        : const [],
  );

  /// Código importable (las canciones locales del teléfono no viajan).
  static String encode(String name, List<TrackDto> tracks) {
    final shareable = tracks
        .where((t) => !t.isLocal && t.id.isNotEmpty)
        .take(maxTracks)
        .toList();
    final json = jsonEncode({
      'v': 1,
      'n': name,
      's': [for (final t in shareable) _compact(t)],
    });
    final gz = GZipCodec(level: 9).encode(utf8.encode(json));
    return prefix + base64Url.encode(gz).replaceAll('=', '');
  }

  /// Busca un código en cualquier texto (mensaje de WhatsApp, etc.).
  static SharedPlaylist? decode(String text) {
    final m = _codeRe.firstMatch(text);
    if (m == null) return null;
    try {
      var b = m.group(1)!;
      while (b.length % 4 != 0) {
        b += '=';
      }
      final raw = utf8.decode(GZipCodec().decode(base64Url.decode(b)));
      final j = jsonDecode(raw);
      if (j is! Map || j['v'] != 1) return null;
      final tracks = [
        for (final t in (j['s'] as List? ?? const []))
          if (t is Map && (t['i'] ?? '').toString().isNotEmpty) _expand(t),
      ];
      if (tracks.isEmpty) return null;
      final name = (j['n'] as String?)?.trim();
      return SharedPlaylist(
        name: (name == null || name.isEmpty) ? 'Playlist compartida' : name,
        tracks: tracks,
        code: m.group(0)!,
      );
    } catch (_) {
      return null;
    }
  }

  static String _duration(List<TrackDto> tracks) {
    final secs = tracks.fold<int>(0, (s, t) => s + (t.durationSeconds ?? 0));
    if (secs <= 0) return '';
    final h = secs ~/ 3600, m = (secs % 3600) ~/ 60;
    return h > 0 ? '${h} h ${m} min' : '${m} min';
  }

  /// Artistas más presentes en la lista.
  static List<String> topArtists(List<TrackDto> tracks, {int limit = 4}) {
    final c = <String, int>{};
    for (final t in tracks) {
      for (final a in t.artists.take(1)) {
        final n = a.name.trim();
        if (n.isNotEmpty) c[n] = (c[n] ?? 0) + 1;
      }
    }
    final l = c.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in l.take(limit)) e.key];
  }

  /// Resumen legible para el mensaje.
  static String summary(String name, List<TrackDto> tracks) {
    final n = tracks.length;
    final dur = _duration(tracks);
    final artists = topArtists(tracks);
    final b = StringBuffer()
      ..writeln('🎧 «${name}» · Pulso Music')
      ..writeln(
        '${n} ${n == 1 ? 'canción' : 'canciones'}${dur.isEmpty ? '' : ' · ${dur}'}',
      );
    if (artists.isNotEmpty) b.writeln('Con ${artists.join(', ')}');
    b.writeln();
    for (final (i, t) in tracks.take(8).indexed) {
      b.writeln(
        '${i + 1}. ${t.title}${t.artistLine.isEmpty ? '' : ' — ${t.artistLine}'}',
      );
    }
    if (n > 8) b.writeln('…y ${n - 8} más');
    return b.toString().trimRight();
  }

  /// Mensaje completo a compartir.
  static String shareText(String name, List<TrackDto> tracks) =>
      '${summary(name, tracks)}\n\n'
      'Para abrirla en Pulso Music: copia este mensaje y ve a Biblioteca › + › «Importar playlist compartida».\n'
      '${encode(name, tracks)}';

  /// Playlist local a partir de una compartida (id estable por contenido:
  /// importar dos veces lo mismo no duplica).
  static LocalPlaylistDto toPlaylist(SharedPlaylist s, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final h = sha1.convert(utf8.encode(s.code)).toString().substring(0, 12);
    return LocalPlaylistDto(
      id: 'shared-${h}',
      name: s.name,
      tracks: s.tracks,
      createdAt: at,
      updatedAt: at,
    );
  }
}
