import 'package:apple_ytm/dao/track_dedupe.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto t(String id, String title, [String artist = 'Artista']) => TrackDto(
      id: id,
      title: title,
      artists: [MediaLinkDto(name: artist)],
    );

void main() {
  test('Inicio: quita repetidas por id y por título + artista normalizado', () {
    final list = [
      t('a1', 'Ojalá que te mueras', 'Banda X'),
      t('a1', 'Ojalá que te mueras', 'Banda X'), // mismo id
      t('b2', 'did i tell u that i miss u'),
      t('b3', 'Did I Tell U That I Miss U'), // otro id, mismo título/artista
      t('c4', 'La flaca', 'Jarabe de Palo'),
      t('c5', 'La  Flaca (Official Video)', 'jarabe de palo!'),
      t('d6', 'Ojala que te mueras', 'Banda X'), // sin tilde
      t('e7', 'La flaca', 'Otro artista'), // mismo título, otro artista: se queda
    ];
    final out = TrackDedupe.unique(list);
    expect(out.map((e) => e.id).toList(), ['a1', 'b2', 'c4', 'e7']);
  });
}
