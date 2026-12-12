import 'package:apple_ytm/dao/apolo_audio_handler.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> names(List<MediaControl> c) => [
  for (final m in c) m.customAction?.name ?? m.action.name,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Android Auto · playbackState.controls', () {
    test('mantiene Anterior / Play-Pausa / Siguiente y la estrella', () {
      final h = ApoloAudioHandler()..refreshControls();
      final c = h.playbackState.value.controls;
      expect(c[0], MediaControl.skipToPrevious);
      expect(c[2], MediaControl.skipToNext);
      expect(names(c), contains(ApoloAudioHandler.favoriteAction));
    });

    test('expone Me gusta (contorno), No me gusta y DJ cuando el DJ no está activo', () {
      final h = ApoloAudioHandler()..refreshControls();
      final c = h.playbackState.value.controls;
      final custom = c.where((m) => m.customAction != null).toList();
      expect(names(custom).skip(1), [
        ApoloAudioHandler.likeAction,
        ApoloAudioHandler.dislikeAction,
        ApoloAudioHandler.djSwitchVibeAction,
      ]);
      final like = custom.firstWhere(
        (m) => m.customAction!.name == ApoloAudioHandler.likeAction,
      );
      expect(like.androidIcon, 'drawable/ic_aa_thumb_up_outline');
      expect(like.label, 'Me gusta');
      final dislike = custom.firstWhere(
        (m) => m.customAction!.name == ApoloAudioHandler.dislikeAction,
      );
      expect(dislike.androidIcon, 'drawable/ic_aa_thumb_down');
      final vibe = custom.firstWhere(
        (m) => m.customAction!.name == ApoloAudioHandler.djSwitchVibeAction,
      );
      expect(vibe.androidIcon, 'drawable/ic_aa_dj_vibe');
    });

    test(
      'con Me gusta el ícono sale relleno y vuelve a contorno al quitarlo',
      () {
        final h = ApoloAudioHandler()..refreshControls();
        MediaControl like() => h.playbackState.value.controls.firstWhere(
          (m) => m.customAction?.name == ApoloAudioHandler.likeAction,
        );
        h.setLiked(true);
        expect(like().androidIcon, 'drawable/ic_aa_thumb_up_filled');
        expect(like().label, 'Quitar Me gusta');
        expect(h.liked, isTrue);
        h.setLiked(false);
        expect(like().androidIcon, 'drawable/ic_aa_thumb_up_outline');
      },
    );

    test('con el DJ activo «Cambiar vibra» va primero entre los botones nuevos', () {
      final h = ApoloAudioHandler()..refreshControls();
      h.setDjActive(true);
      final c = h.playbackState.value.controls;
      // Tras Anterior / Play / Siguiente y la estrella de siempre.
      expect(c[4].customAction?.name, ApoloAudioHandler.djSwitchVibeAction);
      expect(c[4].label, 'Cambiar vibra');
      expect(
        names(c),
        containsAll([
          ApoloAudioHandler.likeAction,
          ApoloAudioHandler.dislikeAction,
        ]),
      );
      expect(h.djActive, isTrue);
      h.setDjActive(false);
      expect(
        h.playbackState.value.controls[4].customAction?.name,
        ApoloAudioHandler.likeAction,
      );
      expect(h.playbackState.value.controls.last.label, 'DJ Pulso');
    });

    test('cada botón tiene nombre de acción único', () {
      for (final dj in [false, true]) {
        final list = ApoloAudioHandler.customControls(
          liked: false,
          djActive: dj,
        );
        expect(list.map((m) => m.customAction!.name).toSet().length, 3);
        expect(
          list.every((m) => m.androidIcon.startsWith('drawable/ic_aa_')),
          isTrue,
        );
      }
      expect(
        ApoloAudioHandler.likeAction,
        'com.nexodigital.pulsomusic.action.LIKE',
      );
      expect(
        ApoloAudioHandler.dislikeAction,
        'com.nexodigital.pulsomusic.action.DISLIKE',
      );
      expect(
        ApoloAudioHandler.djSwitchVibeAction,
        'com.nexodigital.pulsomusic.action.DJ_SWITCH_VIBE',
      );
    });
  });

  group('Android Auto · customAction', () {
    late ApoloAudioHandler h;
    late List<String> log;

    setUp(() {
      h = ApoloAudioHandler();
      log = [];
      h.onToggleFavorite = () async => log.add('favorite');
      h.onToggleLike = () async => log.add('like');
      h.onDislike = () async => log.add('dislike+skip');
      h.onDjSwitchVibe = () async => log.add('vibe');
    });

    test('Me gusta ejecuta el alternado de Me gusta', () async {
      await h.customAction(ApoloAudioHandler.likeAction);
      expect(log, ['like']);
    });

    test('No me gusta marca y salta a la siguiente', () async {
      await h.customAction(ApoloAudioHandler.dislikeAction);
      expect(log, ['dislike+skip']);
    });

    test('Cambiar vibra dispara la transición del DJ', () async {
      await h.customAction(ApoloAudioHandler.djSwitchVibeAction);
      expect(log, ['vibe']);
    });

    test(
      'la estrella de siempre sigue funcionando y una acción ajena no rompe',
      () async {
        await h.customAction(ApoloAudioHandler.favoriteAction);
        expect(log, ['favorite']);
        await expectLater(h.customAction('accion_desconocida'), completes);
        expect(log, ['favorite']);
      },
    );

    test('sin manejadores conectados no lanza', () async {
      final bare = ApoloAudioHandler();
      await bare.customAction(ApoloAudioHandler.likeAction);
      await bare.customAction(ApoloAudioHandler.dislikeAction);
      await bare.customAction(ApoloAudioHandler.djSwitchVibeAction);
    });
  });
}
