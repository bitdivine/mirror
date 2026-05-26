import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mirror/ai/appearance_analysis.dart';
import 'package:mirror/app.dart';
import 'package:mirror/camera/camera_service.dart';
import 'package:mirror/diagnostics.dart';
import 'package:mirror/platform/fullscreen_service.dart';
import 'package:mirror/settings/settings_store.dart';
import 'package:mirror/ui/mirrored_camera_preview.dart';

void main() {
  const frontCamera = MirrorCameraOption(id: 'front', label: 'Front camera');
  const backCamera = MirrorCameraOption(id: 'back', label: 'Back camera');

  testWidgets('renders mirrored preview when camera is ready', (tester) async {
    final cameraService = FakeCameraService(
      MirrorCameraState.ready(
        FakeMirrorCameraController(),
        selectedCameraId: 'front',
        cameras: [frontCamera],
      ),
    );

    await tester.pumpWidget(
      MirrorApp(
        cameraService: cameraService,
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pump();

    expect(find.text('camera-preview'), findsOneWidget);
    expect(cameraService.startCalls, 1);
  });

  testWidgets('starts remembered camera when one is stored', (tester) async {
    final cameraService = FakeCameraService(
      MirrorCameraState.ready(
        FakeMirrorCameraController(),
        selectedCameraId: 'front',
        cameras: [frontCamera, backCamera],
      ),
    );

    await tester.pumpWidget(
      MirrorApp(
        cameraService: cameraService,
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: FakeSettingsStore(cameraId: 'back'),
      ),
    );
    await tester.pump();

    expect(cameraService.selectedCameraIds.first, 'back');
  });

  testWidgets('remembers camera after successful startup', (tester) async {
    final settingsStore = FakeSettingsStore();

    await tester.pumpWidget(
      MirrorApp(
        cameraService: FakeCameraService(
          MirrorCameraState.ready(
            FakeMirrorCameraController(),
            selectedCameraId: 'front',
            cameras: [frontCamera],
          ),
        ),
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: settingsStore,
      ),
    );
    await tester.pump();

    expect(settingsStore.savedCameraIds, ['front']);
  });

  testWidgets('shows permission denied message', (tester) async {
    await tester.pumpWidget(
      MirrorApp(
        cameraService: FakeCameraService(
          const MirrorCameraState.permissionDenied(),
        ),
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pump();

    expect(
      find.text('Camera access is required to use the mirror.'),
      findsOneWidget,
    );
  });

  testWidgets('shows no camera message', (tester) async {
    await tester.pumpWidget(
      MirrorApp(
        cameraService: FakeCameraService(
          const MirrorCameraState.cameraUnavailable(),
        ),
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pump();

    expect(
      find.text('No camera is available on this device.'),
      findsOneWidget,
    );
  });

  testWidgets('shows retry action after camera failure', (tester) async {
    final cameraService = FakeCameraService(
      MirrorCameraState.failed(Exception('boom')),
    );

    await tester.pumpWidget(
      MirrorApp(
        cameraService: cameraService,
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pump();

    expect(find.text('Camera failed to start.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();

    expect(cameraService.startCalls, 2);
  });

  testWidgets('hides camera selector until video is tapped', (tester) async {
    final cameraService = FakeCameraService(
      MirrorCameraState.ready(
        FakeMirrorCameraController(),
        selectedCameraId: 'front',
        cameras: [frontCamera, backCamera],
      ),
    );

    await tester.pumpWidget(
      MirrorApp(
        cameraService: cameraService,
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('camera-selector')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('mirror-video-surface')));
    await tester.pump();

    expect(find.byKey(const ValueKey('camera-selector')), findsOneWidget);
    expect(find.text('Front camera'), findsOneWidget);
  });

  testWidgets('tapping video toggles camera selector visibility',
      (tester) async {
    final cameraService = FakeCameraService(
      MirrorCameraState.ready(
        FakeMirrorCameraController(),
        selectedCameraId: 'front',
        cameras: [frontCamera, backCamera],
      ),
    );

    await tester.pumpWidget(
      MirrorApp(
        cameraService: cameraService,
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('mirror-video-surface')));
    await tester.pump();
    expect(find.byKey(const ValueKey('camera-selector')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mirror-video-surface')));
    await tester.pump();
    expect(find.byKey(const ValueKey('camera-selector')), findsNothing);
  });

  testWidgets('changing selected camera restarts selected camera',
      (tester) async {
    final cameraService = FakeCameraService(
      MirrorCameraState.ready(
        FakeMirrorCameraController(),
        selectedCameraId: 'front',
        cameras: [frontCamera, backCamera],
      ),
      useRequestedCamera: true,
    );
    final settingsStore = FakeSettingsStore();

    await tester.pumpWidget(
      MirrorApp(
        cameraService: cameraService,
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: FakeFullscreenService(),
        settingsStore: settingsStore,
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('mirror-video-surface')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('camera-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back camera').last);
    await tester.pump();

    expect(cameraService.startCalls, 2);
    expect(cameraService.selectedCameraIds.last, 'back');
    expect(settingsStore.savedCameraIds.last, 'back');
  });

  testWidgets('analyzes a captured still and shows appearance detail',
      (tester) async {
    final controller = FakeMirrorCameraController(stillPath: 'still.jpg');
    final appearanceAnalysisService = FakeAppearanceAnalysisService();
    final settingsStore = FakeSettingsStore();

    await tester.pumpWidget(
      MirrorApp(
        cameraService: FakeCameraService(
          MirrorCameraState.ready(
            controller,
            selectedCameraId: 'front',
            cameras: const [frontCamera],
          ),
        ),
        diagnostics: const Diagnostics(appVersion: 'test'),
        appearanceAnalysisService: appearanceAnalysisService,
        fullscreenService: FakeFullscreenService(),
        settingsStore: settingsStore,
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('mirror-video-surface')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('analyze-appearance-button')));
    await tester.pump();
    await tester.pump();

    expect(controller.takeStillCalls, 1);
    expect(settingsStore.capturedScreenshots.single.path, 'still.jpg');
    expect(
      appearanceAnalysisService.imageFiles.single.path,
      '/tmp/mirror-test/appearance/20260504100809/screenshot.jpg',
    );
    expect(
      (tester.widget(find.byKey(const ValueKey('appearance-analysis-result')))
              as SelectableText)
          .data,
      contains('Likely occupation signals: Likely CEO'),
    );
    expect(
      (tester.widget(find.byKey(const ValueKey('appearance-analysis-result')))
              as SelectableText)
          .data,
      contains('CTO interview recommendations:'),
    );
    expect(settingsStore.savedAppearanceAnalyses.single, contains('CEO'));
    expect(
      settingsStore.savedAppearanceAnalyses.single,
      contains('CTO interview'),
    );
    expect(
      settingsStore.savedCaptureDirectories.single.path,
      '/tmp/mirror-test/appearance/20260504100809',
    );
    expect(find.byKey(const ValueKey('appearance-analysis-result')), findsOne);
    expect(
      find.byKey(const ValueKey('copy-appearance-analysis-button')),
      findsOne,
    );
    expect(
      find.byKey(const ValueKey('appearance-analysis-saved-path')),
      findsOne,
    );
    expect(find.textContaining('CEO'), findsWidgets);
    expect(find.textContaining('senior'), findsWidgets);
  });

  testWidgets('exits fullscreen when Esc is pressed on desktop',
      (tester) async {
    final fullscreenService = FakeFullscreenService();

    await tester.pumpWidget(
      MirrorApp(
        cameraService: FakeCameraService(
          MirrorCameraState.ready(
            FakeMirrorCameraController(),
            selectedCameraId: 'front',
            cameras: const [frontCamera],
          ),
        ),
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: fullscreenService,
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(fullscreenService.exitFullscreenCalls, 1);
  });

  testWidgets('shows fullscreen toggle in overlay at bottom right',
      (tester) async {
    final fullscreenService = FakeFullscreenService();

    await tester.pumpWidget(
      MirrorApp(
        cameraService: FakeCameraService(
          MirrorCameraState.ready(
            FakeMirrorCameraController(),
            selectedCameraId: 'front',
            cameras: const [frontCamera],
          ),
        ),
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: fullscreenService,
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('fullscreen-toggle-button')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('mirror-video-surface')));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('fullscreen-toggle-button')), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
  });

  testWidgets(
      'tapping fullscreen toggle exits fullscreen without hiding overlay',
      (tester) async {
    final fullscreenService = FakeFullscreenService();

    await tester.pumpWidget(
      MirrorApp(
        cameraService: FakeCameraService(
          MirrorCameraState.ready(
            FakeMirrorCameraController(),
            selectedCameraId: 'front',
            cameras: const [frontCamera],
          ),
        ),
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: fullscreenService,
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mirror-video-surface')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('fullscreen-toggle-button')));
    await tester.pumpAndSettle();

    expect(fullscreenService.exitFullscreenCalls, 1);
    expect(
        find.byKey(const ValueKey('fullscreen-toggle-button')), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    expect(find.byKey(const ValueKey('analyze-appearance-button')),
        findsOneWidget);
  });

  testWidgets('updates fullscreen toggle icon after Esc exits fullscreen',
      (tester) async {
    final fullscreenService = FakeFullscreenService();

    await tester.pumpWidget(
      MirrorApp(
        cameraService: FakeCameraService(
          MirrorCameraState.ready(
            FakeMirrorCameraController(),
            selectedCameraId: 'front',
            cameras: const [frontCamera],
          ),
        ),
        diagnostics: const Diagnostics(appVersion: 'test'),
        fullscreenService: fullscreenService,
        settingsStore: FakeSettingsStore(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mirror-video-surface')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(fullscreenService.exitFullscreenCalls, 1);
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
  });

  testWidgets('mirrored preview applies horizontal transform', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MirroredCameraPreview(
          controller: FakeMirrorCameraController(),
        ),
      ),
    );

    final transform = tester.widget<Transform>(find.byType(Transform));
    expect(transform.transform.storage[0], -1);
  });

  testWidgets('mirrored platform preview is not flipped again', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MirroredCameraPreview(
          controller: FakeMirrorCameraController(isPreviewMirrored: true),
        ),
      ),
    );

    expect(find.byType(Transform), findsNothing);
    expect(find.text('camera-preview'), findsOneWidget);
  });
}

class FakeFullscreenService implements FullscreenService {
  FakeFullscreenService({this.fullscreen = true})
      : _controller = StreamController<bool>.broadcast() {
    _controller.add(fullscreen);
  }

  bool fullscreen;
  int enterFullscreenCalls = 0;
  int exitFullscreenCalls = 0;
  final StreamController<bool> _controller;

  @override
  Stream<bool> get fullscreenChanges => _controller.stream;

  void _setFullscreen(bool value) {
    fullscreen = value;
    _controller.add(value);
  }

  @override
  Future<void> enterFullscreen() async {
    enterFullscreenCalls += 1;
    _setFullscreen(true);
  }

  @override
  Future<void> exitFullscreen() async {
    exitFullscreenCalls += 1;
    _setFullscreen(false);
  }

  @override
  Future<bool> isFullscreen() async => fullscreen;
}

class FakeCameraService implements CameraService {
  FakeCameraService(this.state, {this.useRequestedCamera = false});

  final MirrorCameraState state;
  final bool useRequestedCamera;
  int startCalls = 0;
  int stopCalls = 0;
  final List<String?> selectedCameraIds = [];

  @override
  Future<MirrorCameraState> start({String? cameraId}) async {
    startCalls += 1;
    selectedCameraIds.add(cameraId);
    if (useRequestedCamera &&
        state.status == MirrorCameraStatus.ready &&
        cameraId != null &&
        state.controller != null) {
      return MirrorCameraState.ready(
        state.controller!,
        selectedCameraId: cameraId,
        cameras: state.cameras,
      );
    }
    return state;
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }
}

class FakeSettingsStore implements SettingsStore {
  FakeSettingsStore({this.cameraId});

  String? cameraId;
  final List<String> savedCameraIds = [];
  final List<String> savedAppearanceAnalyses = [];
  final List<File> capturedScreenshots = [];
  final List<Directory> savedCaptureDirectories = [];

  @override
  Future<String?> loadLastCameraId() async => cameraId;

  @override
  Future<void> saveLastCameraId(String cameraId) async {
    this.cameraId = cameraId;
    savedCameraIds.add(cameraId);
  }

  @override
  Future<AppearanceCapture> createAppearanceCapture(File screenshotFile) async {
    capturedScreenshots.add(screenshotFile);
    return AppearanceCapture(
      directory: Directory('/tmp/mirror-test/appearance/20260504100809'),
      screenshotFile: File(
        '/tmp/mirror-test/appearance/20260504100809/screenshot.jpg',
      ),
      analysisFile: File(
        '/tmp/mirror-test/appearance/20260504100809/analysis.txt',
      ),
    );
  }

  @override
  Future<File> saveAppearanceAnalysisText(
    AppearanceCapture capture,
    String analysisText,
  ) async {
    savedCaptureDirectories.add(capture.directory);
    savedAppearanceAnalyses.add(analysisText);
    return capture.analysisFile;
  }
}

class FakeMirrorCameraController implements MirrorCameraController {
  FakeMirrorCameraController({
    this.ready = true,
    this.isPreviewMirrored = false,
    this.stillPath = 'test-still.jpg',
  });

  final bool ready;
  final String stillPath;
  int takeStillCalls = 0;

  @override
  bool get isReady => ready;

  @override
  final bool isPreviewMirrored;

  @override
  double get aspectRatio => 1;

  @override
  Widget buildPreview() => const Text('camera-preview');

  @override
  Future<MirrorCameraStill> takeStill() async {
    takeStillCalls += 1;
    return MirrorCameraStill(path: stillPath);
  }

  @override
  Future<void> dispose() async {}
}

class FakeAppearanceAnalysisService implements AppearanceAnalysisService {
  final List<File> imageFiles = [];

  @override
  Future<AppearanceAnalysis> analyzeStill(File imageFile) async {
    imageFiles.add(imageFile);
    return const AppearanceAnalysis(
      overallDescription: 'Polished, tidy, and executive in presentation.',
      visibleAppearance: 'The person appears composed and deliberate.',
      groomingAndTidiness: 'The presentation looks tidy.',
      clothingAndAccessories: 'The outfit reads as formal.',
      styleAndPresentation: 'The style suggests a CEO or senior manager.',
      demeanorAndVibe: 'The still gives a calm, confident impression.',
      likelyOccupationSignals: 'Likely CEO, founder, or senior operator.',
      likelySenioritySignals: 'Signals appear senior rather than junior.',
      ctoInterviewRecommendations:
          'For a CTO interview, keep the executive polish and add a structured '
          'layer that signals technical leadership.',
      impressionLabels: ['tidy', 'executive', 'senior'],
      uncertaintyNotes: 'This is an appearance-based impression only.',
    );
  }
}
