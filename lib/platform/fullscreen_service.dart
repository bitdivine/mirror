import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../diagnostics.dart';

/// Cross-platform contract for putting the Mirror app into fullscreen at
/// startup and toggling presentation after launch.
///
/// The Flutter UI layer MUST NOT call platform fullscreen APIs directly; it
/// MUST go through this service (DD-SRS-F-FBD.6).
abstract class FullscreenService {
  /// Emits the current fullscreen state whenever it changes.
  Stream<bool> get fullscreenChanges;

  /// Puts the current native surface into fullscreen for the current
  /// platform.
  ///
  /// MUST NOT throw on unsupported platforms (DD-SRS-F-FBD.4). Failures are
  /// logged via [Diagnostics] and the future completes normally.
  Future<void> enterFullscreen();

  /// Leaves fullscreen for the current platform (DD-SRS-F-FBD-ESC.1).
  ///
  /// MUST NOT throw on unsupported platforms (DD-SRS-F-FBD-ESC.4).
  Future<void> exitFullscreen();

  /// Reports whether the app is currently in fullscreen presentation
  /// (DD-SRS-F-FBD-FTI.1).
  Future<bool> isFullscreen();

  /// Returns the fullscreen service appropriate for the current platform.
  factory FullscreenService.forCurrentPlatform({
    required Diagnostics diagnostics,
  }) {
    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      return WindowFullscreenService(diagnostics: diagnostics);
    }
    if (Platform.isAndroid || Platform.isIOS) {
      return ImmersiveFullscreenService(diagnostics: diagnostics);
    }
    return UnsupportedFullscreenService(diagnostics: diagnostics);
  }
}

/// Desktop implementation of [FullscreenService].
///
/// Uses the `window_manager` plugin to put the main app window into
/// fullscreen on Linux, macOS, and Windows (DD-SRS-F-FBD.7).
class WindowFullscreenService with WindowListener implements FullscreenService {
  WindowFullscreenService({
    required this.diagnostics,
    WindowManager? windowManagerOverride,
  }) : _windowManager = windowManagerOverride ?? windowManager {
    _windowManager.addListener(this);
  }

  final Diagnostics diagnostics;
  final WindowManager _windowManager;
  bool _fullscreen = false;
  final StreamController<bool> _fullscreenController =
      StreamController<bool>.broadcast();

  @override
  Stream<bool> get fullscreenChanges => _fullscreenController.stream;

  void _setFullscreen(bool value) {
    if (_fullscreen == value) {
      return;
    }
    _fullscreen = value;
    _fullscreenController.add(value);
  }

  @override
  Future<void> enterFullscreen() async {
    try {
      await _windowManager.ensureInitialized();
      await _windowManager.setFullScreen(true);
      _setFullscreen(true);
      diagnostics.logFullscreenApplied();
    } catch (error, stackTrace) {
      diagnostics.logFullscreenFailed(error, stackTrace);
    }
  }

  @override
  Future<void> exitFullscreen() async {
    try {
      await _windowManager.ensureInitialized();
      await _windowManager.setFullScreen(false);
      _setFullscreen(false);
    } catch (error, stackTrace) {
      diagnostics.logFullscreenFailed(error, stackTrace);
    }
  }

  @override
  Future<bool> isFullscreen() async => _fullscreen;

  @override
  void onWindowEnterFullScreen() {
    _setFullscreen(true);
  }

  @override
  void onWindowLeaveFullScreen() {
    _setFullscreen(false);
  }
}

/// Mobile implementation of [FullscreenService].
///
/// Uses Flutter's built-in `SystemChrome.setEnabledSystemUIMode` to enter
/// immersive presentation on Android and iPhone (DD-SRS-F-FBD.11).
class ImmersiveFullscreenService implements FullscreenService {
  ImmersiveFullscreenService({
    required this.diagnostics,
    Future<void> Function(SystemUiMode mode)? setEnabledSystemUIMode,
  }) : _setEnabledSystemUIMode =
            setEnabledSystemUIMode ?? SystemChrome.setEnabledSystemUIMode;

  final Diagnostics diagnostics;
  final Future<void> Function(SystemUiMode mode) _setEnabledSystemUIMode;
  bool _immersive = false;
  final StreamController<bool> _fullscreenController =
      StreamController<bool>.broadcast();

  @override
  Stream<bool> get fullscreenChanges => _fullscreenController.stream;

  void _setImmersive(bool value) {
    if (_immersive == value) {
      return;
    }
    _immersive = value;
    _fullscreenController.add(value);
  }

  @override
  Future<void> enterFullscreen() async {
    try {
      await _setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      _setImmersive(true);
      diagnostics.logFullscreenApplied();
    } catch (error, stackTrace) {
      diagnostics.logFullscreenFailed(error, stackTrace);
    }
  }

  @override
  Future<void> exitFullscreen() async {
    try {
      await _setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      _setImmersive(false);
    } catch (error, stackTrace) {
      diagnostics.logFullscreenFailed(error, stackTrace);
    }
  }

  @override
  Future<bool> isFullscreen() async => _immersive;
}

/// Fallback implementation for platforms where programmatic fullscreen is
/// not supported. Logs and returns without doing anything else
/// (DD-SRS-F-FBD.4).
class UnsupportedFullscreenService implements FullscreenService {
  const UnsupportedFullscreenService({required this.diagnostics});

  final Diagnostics diagnostics;

  @override
  Stream<bool> get fullscreenChanges => const Stream<bool>.empty();

  @override
  Future<void> enterFullscreen() async {
    diagnostics.logFullscreenUnsupported();
  }

  @override
  Future<void> exitFullscreen() async {}

  @override
  Future<bool> isFullscreen() async => false;
}
