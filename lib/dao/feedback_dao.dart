import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import '../app/pulso_brand.dart';
import 'update_dao.dart';

enum FeedbackType {
  recomendacion('recomendacion', 'Recomendación'),
  error('error', 'Reporte de error');

  final String key;
  final String label;
  const FeedbackType(this.key, this.label);
}

/// Pulso Music: las recomendaciones y reportes de error se abren como un
/// "issue" en el repositorio público de GitHub (sin servidores propios ni
/// datos enviados en segundo plano).
class FeedbackDao {
  static Future<String> submit({
    required FeedbackType tipo,
    required String correo,
    required String comentario,
  }) async {
    final title = '[${tipo.label}] ${_firstLine(comentario.trim())}';
    final body = StringBuffer()
      ..writeln(comentario.trim())
      ..writeln()
      ..writeln('---')
      ..writeln('Versión: ${UpdateDao.currentVersion}')
      ..writeln('Plataforma: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}');
    if (correo.trim().isNotEmpty) body.writeln('Contacto: ${correo.trim()}');

    final uri = Uri.parse('${PulsoBrand.repoUrl}/issues/new').replace(
      queryParameters: {
        'title': title,
        'body': body.toString(),
        'labels': tipo == FeedbackType.error ? 'bug' : 'enhancement',
      },
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) {
      throw Exception('No se pudo abrir el navegador para enviar tu mensaje.');
    }
    return 'Abrimos GitHub con tu mensaje listo: solo toca "Submit" para enviarlo.';
  }

  static String _firstLine(String text) {
    final line = text.split('\n').first.trim();
    return line.length > 60 ? '${line.substring(0, 60)}…' : line;
  }
}
