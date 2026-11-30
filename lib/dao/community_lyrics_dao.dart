import 'dart:convert';

import 'package:http/http.dart' as http;

import '../dto/lyrics_dto.dart';
import '../dto/track_dto.dart';
import 'telemetry_dao.dart';
import 'update_dao.dart';

/// Community lyrics on Software Escobedo's server (`apolo_letras.php`,
/// moderated in admin.php?seccion=letras_apolo).
class CommunityLyricsDao {
  static const String endpointUrl =
      'https://softwarescobedo.com.mx/api_validacion/apolo_letras.php';
  static const String _apiKey = 'APOLO_MUSIC_2026_TEL_#5E2B9D4A7C1F';

  final http.Client _http;
  CommunityLyricsDao({http.Client? client}) : _http = client ?? http.Client();

  Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async {
    final resp = await _http
        .post(
          Uri.parse(endpointUrl),
          headers: const {
            'Content-Type': 'application/json',
            'X-Apolo-Key': _apiKey,
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 10));
    final data = jsonDecode(resp.body);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Respuesta inválida');
    }
    if (resp.statusCode != 200 || data['status'] != 'ok') {
      throw CommunityLyricsException(
        (data['mensaje'] as String?) ?? 'No se pudo completar la solicitud.',
      );
    }
    return data;
  }

  /// Best approved lyrics for [track], or the user's own pending/rejected one.
  Future<CommunityLyricsDto?> find(TrackDto track) async {
    final data = await _post({
      'accion': 'buscar',
      'video_id': track.id,
      'titulo': track.title,
      'artista': track.artistLine,
      'duracion_s': track.durationSeconds ?? 0,
      'client_id': await TelemetryDao.loadOrCreateClientId(),
    });
    final letra = data['letra'];
    return letra is Map
        ? CommunityLyricsDto.fromJson(letra.cast<String, dynamic>())
        : null;
  }

  /// Uploads lyrics in LRC format; they stay pending until approved.
  Future<String> upload(TrackDto track, String lrc, {required String userName}) async {
    final data = await _post({
      'accion': 'subir',
      'video_id': track.id,
      'titulo': track.title,
      'artista': track.artistLine,
      'duracion_s': track.durationSeconds ?? 0,
      'lrc': lrc,
      'client_id': await TelemetryDao.loadOrCreateClientId(),
      'nombre_usuario': userName,
      'app_version': UpdateDao.currentVersion,
    });
    return (data['mensaje'] as String?) ??
        'Gracias. Tu letra quedó pendiente de revisión.';
  }

  /// Sends a vote (1, -1, or 0 to remove). Returns (up, down, myVote).
  Future<(int, int, int)> vote(int lyricsId, int vote) async {
    final data = await _post({
      'accion': 'votar',
      'letra_id': lyricsId,
      'voto': vote,
      'client_id': await TelemetryDao.loadOrCreateClientId(),
    });
    return (
      (data['votos_pos'] as num?)?.toInt() ?? 0,
      (data['votos_neg'] as num?)?.toInt() ?? 0,
      (data['mi_voto'] as num?)?.toInt() ?? vote,
    );
  }
}

class CommunityLyricsException implements Exception {
  final String message;
  const CommunityLyricsException(this.message);
  @override
  String toString() => message;
}
