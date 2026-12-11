import 'package:apple_ytm/controller/volume_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Silencio tras pulsar DJ', () {
    test('una carga vieja (crossfade anterior) no puede bajar el volumen de la nueva', () {
      expect(VolumeGuard.mayMute(gen: 4, currentGen: 5), isFalse);
      expect(VolumeGuard.mayMute(gen: 5, currentGen: 5), isTrue);
    });

    test('si quedó muda y sonando sin crossfade, se restaura', () {
      expect(VolumeGuard.shouldUnmuteOrphan(loading: false, tailActive: false, playing: true, volume: 0), isTrue);
      // Crossfade real: el principal está mudo a propósito mientras suena la cola.
      expect(VolumeGuard.shouldUnmuteOrphan(loading: false, tailActive: true, playing: true, volume: 0), isFalse);
      expect(VolumeGuard.shouldUnmuteOrphan(loading: true, tailActive: false, playing: true, volume: 0), isFalse);
      expect(VolumeGuard.shouldUnmuteOrphan(loading: false, tailActive: false, playing: true, volume: 1), isFalse);
    });

    test('revisión posterior respeta pausa del usuario y crossfade', () {
      expect(
        VolumeGuard.shouldRestoreLater(
            sameGeneration: true, loading: false, userPaused: false, tailActive: false, crossfading: false, volume: 0.2),
        isTrue,
      );
      expect(
        VolumeGuard.shouldRestoreLater(
            sameGeneration: true, loading: false, userPaused: true, tailActive: false, crossfading: false, volume: 0.2),
        isFalse,
      );
      expect(
        VolumeGuard.shouldRestoreLater(
            sameGeneration: false, loading: false, userPaused: false, tailActive: false, crossfading: false, volume: 0.2),
        isFalse,
      );
    });
  });
}
