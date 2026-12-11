import 'package:apple_ytm/dao/forgotten_hits.dart';
import 'package:apple_ytm/dto/track_dto.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDto t(String id) => TrackDto(id: id, title: 'Canción $id');

void main() {
  test('Éxitos olvidados: favoritos antiguos y escuchas pasadas, sin recientes ni No me gusta', () {
    final now = DateTime(2026, 12, 11);
    final ytm = [for (var i = 0; i < 60; i++) t('h$i')]; // h0 = más reciente
    final liked = [t('reciente'), t('favViejo'), t('nope')];
    final hits = ForgottenHits.compute(
      liked: liked,
      ytmHistory: [t('reciente'), ...ytm],
      pulsoHistory: [
        (t('viejoPulso'), 5, now.subtract(const Duration(days: 60))),
        (t('unaVez'), 1, now.subtract(const Duration(days: 60))),
        (t('hace3dias'), 9, now.subtract(const Duration(days: 3))),
      ],
      recentPulsoIds: {'favViejo'}..remove('favViejo'),
      isDisliked: (id) => id == 'nope',
      now: now,
    );
    final ids = hits.map((e) => e.id).toSet();
    expect(ids.contains('favViejo'), isTrue);
    expect(ids.contains('viejoPulso'), isTrue);
    expect(ids.contains('h59'), isTrue, reason: 'lo más antiguo del historial');
    expect(ids.contains('reciente'), isFalse, reason: 'está en lo reciente de YTM');
    expect(ids.contains('h0'), isFalse);
    expect(ids.contains('h29'), isFalse);
    expect(ids.contains('nope'), isFalse, reason: 'No me gusta');
    expect(ids.contains('hace3dias'), isFalse, reason: 'escuchada hace menos de 14 días');
    expect(ids.contains('unaVez'), isFalse, reason: 'escuchada una sola vez');
    expect(ids.length, hits.length);
  });

  test('Éxitos olvidados: excluye lo reproducido en Pulso en los últimos 14 días', () {
    final hits = ForgottenHits.compute(
      liked: [t('a'), t('b')],
      ytmHistory: const [],
      pulsoHistory: const [],
      recentPulsoIds: {'a'},
      isDisliked: (_) => false,
    );
    expect(hits.map((e) => e.id), ['b']);
  });
}
