import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mirror/diagnostics.dart';
import 'package:mirror/main.dart' show runMirror;
import 'package:mirror/platform/fullscreen_service.dart';

void main() {
  const diagnostics = Diagnostics(appVersion: 'test');

  group('runMirror', () {
    test('applies fullscreen and then runs the app', () async {
      final service = _RecordingFullscreenService();
      var startAppCalls = 0;

      await runMirror(
        fullscreenService: service,
        diagnostics: diagnostics,
        startApp: () {
          expect(
            service.enterFullscreenCalls,
            1,
            reason:
                'Fullscreen MUST be applied before runApp (DD-SRS-F-FBD.15).',
          );
          startAppCalls += 1;
        },
      );

      expect(service.enterFullscreenCalls, 1);
      expect(startAppCalls, 1);
    });

    test('still runs the app when the fullscreen service throws', () async {
      final service = _ThrowingFullscreenService();
      var startAppCalls = 0;

      await runMirror(
        fullscreenService: service,
        diagnostics: diagnostics,
        startApp: () {
          startAppCalls += 1;
        },
      );

      expect(
        startAppCalls,
        1,
        reason: 'A fullscreen failure MUST NOT prevent the app from starting '
            '(DD-SRS-F-FBD.16).',
      );
    });
  });

  group('UnsupportedFullscreenService', () {
    test('completes without throwing and logs', () async {
      final service =
          const UnsupportedFullscreenService(diagnostics: diagnostics);

      await expectLater(service.enterFullscreen(), completes);
    });
  });

  group('ImmersiveFullscreenService', () {
    test('requests immersiveSticky system UI mode on success', () async {
      final modes = <Object>[];
      final service = ImmersiveFullscreenService(
        diagnostics: diagnostics,
        setEnabledSystemUIMode: (mode) async {
          modes.add(mode);
        },
      );

      await service.enterFullscreen();

      expect(modes, hasLength(1));
      expect(modes.single.toString(), contains('immersiveSticky'));
    });

    test(
      'swallows errors so startup is not blocked (DD-SRS-F-FBD.4)',
      () async {
        final service = ImmersiveFullscreenService(
          diagnostics: diagnostics,
          setEnabledSystemUIMode: (mode) async {
            throw StateError('boom');
          },
        );

        await expectLater(service.enterFullscreen(), completes);
      },
    );

    test('exitFullscreen requests edgeToEdge and clears immersive state',
        () async {
      final modes = <Object>[];
      final service = ImmersiveFullscreenService(
        diagnostics: diagnostics,
        setEnabledSystemUIMode: (mode) async {
          modes.add(mode);
        },
      );

      await service.enterFullscreen();
      await service.exitFullscreen();

      expect(modes, hasLength(2));
      expect(modes.first.toString(), contains('immersiveSticky'));
      expect(modes.last.toString(), contains('edgeToEdge'));
      expect(await service.isFullscreen(), isFalse);
    });

    test('exitFullscreen emits false on fullscreenChanges', () async {
      final service = ImmersiveFullscreenService(
        diagnostics: diagnostics,
        setEnabledSystemUIMode: (mode) async {},
      );
      final expectation = expectLater(
        service.fullscreenChanges,
        emitsInOrder([true, false]),
      );

      await service.enterFullscreen();
      await service.exitFullscreen();
      await expectation;
    });

    test('isFullscreen reflects immersive mode after enterFullscreen',
        () async {
      final service = ImmersiveFullscreenService(
        diagnostics: diagnostics,
        setEnabledSystemUIMode: (mode) async {},
      );

      expect(await service.isFullscreen(), isFalse);
      await service.enterFullscreen();
      expect(await service.isFullscreen(), isTrue);
    });
  });

  group('UnsupportedFullscreenService exit and query', () {
    test('exitFullscreen completes without throwing', () async {
      const service = UnsupportedFullscreenService(diagnostics: diagnostics);

      await expectLater(service.exitFullscreen(), completes);
      expect(await service.isFullscreen(), isFalse);
    });
  });
}

class _RecordingFullscreenService implements FullscreenService {
  int enterFullscreenCalls = 0;

  @override
  Stream<bool> get fullscreenChanges => const Stream<bool>.empty();

  @override
  Future<void> enterFullscreen() async {
    enterFullscreenCalls += 1;
  }

  @override
  Future<void> exitFullscreen() async {}

  @override
  Future<bool> isFullscreen() async => true;
}

class _ThrowingFullscreenService implements FullscreenService {
  @override
  Stream<bool> get fullscreenChanges => const Stream<bool>.empty();

  @override
  Future<void> enterFullscreen() async {
    throw StateError('fullscreen unavailable');
  }

  @override
  Future<void> exitFullscreen() async {}

  @override
  Future<bool> isFullscreen() async => false;
}
