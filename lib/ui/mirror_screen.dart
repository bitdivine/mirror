import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/appearance_analysis.dart';
import '../camera/camera_service.dart';
import '../diagnostics.dart';
import '../platform/fullscreen_service.dart';
import '../settings/settings_store.dart';
import 'mirrored_camera_preview.dart';

class MirrorScreen extends StatefulWidget {
  const MirrorScreen({
    required this.cameraService,
    required this.diagnostics,
    required this.appearanceAnalysisService,
    required this.fullscreenService,
    required this.settingsStore,
    super.key,
  });

  final CameraService cameraService;
  final Diagnostics diagnostics;
  final AppearanceAnalysisService appearanceAnalysisService;
  final FullscreenService fullscreenService;
  final SettingsStore settingsStore;

  @override
  State<MirrorScreen> createState() => _MirrorScreenState();
}

class _MirrorScreenState extends State<MirrorScreen>
    with WidgetsBindingObserver {
  MirrorCameraState _cameraState = const MirrorCameraState.starting();
  Future<void>? _cameraStart;
  bool _controlsVisible = false;
  bool _isFullscreen = true;
  bool _analysisInProgress = false;
  AppearanceAnalysis? _appearanceAnalysis;
  String? _analysisError;
  String? _analysisSavedPath;
  StreamSubscription<bool>? _fullscreenSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fullscreenSubscription =
        widget.fullscreenService.fullscreenChanges.listen((isFullscreen) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isFullscreen = isFullscreen;
      });
    });
    _refreshFullscreenState();
    _startCamera();
  }

  bool get _handlesEscKey =>
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;

  Future<void> _refreshFullscreenState() async {
    final isFullscreen = await widget.fullscreenService.isFullscreen();
    if (!mounted) {
      return;
    }
    setState(() {
      _isFullscreen = isFullscreen;
    });
  }

  Future<void> _exitFullscreen() async {
    await widget.fullscreenService.exitFullscreen();
    await _refreshFullscreenState();
  }

  Future<void> _toggleFullscreen() async {
    if (_isFullscreen) {
      await widget.fullscreenService.exitFullscreen();
    } else {
      await widget.fullscreenService.enterFullscreen();
    }
    await _refreshFullscreenState();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!_handlesEscKey || _cameraState.status != MirrorCameraStatus.ready) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _exitFullscreen();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _fullscreenSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.cameraService.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      widget.cameraService.stop();
      setState(() {
        _cameraState = const MirrorCameraState.starting();
        _controlsVisible = false;
      });
      return;
    }

    if (state == AppLifecycleState.resumed &&
        _cameraState.status != MirrorCameraStatus.ready) {
      _startCamera();
    }
  }

  Future<void> _startCamera({String? cameraId}) async {
    if (_cameraStart != null) {
      return _cameraStart;
    }
    final start = _startCameraOnce(cameraId: cameraId);
    _cameraStart = start;
    try {
      await start;
    } finally {
      if (_cameraStart == start) {
        _cameraStart = null;
      }
    }
  }

  Future<void> _startCameraOnce({String? cameraId}) async {
    widget.diagnostics.logCameraPhase('screen-start');
    setState(() {
      _cameraState = const MirrorCameraState.starting();
      _controlsVisible = false;
    });

    final preferredCameraId =
        cameraId ?? await widget.settingsStore.loadLastCameraId();
    if (!mounted) {
      return;
    }

    final nextState =
        await widget.cameraService.start(cameraId: preferredCameraId);
    if (!mounted) {
      return;
    }

    setState(() {
      _cameraState = nextState;
    });

    final selectedCameraId = nextState.selectedCameraId;
    if (nextState.status == MirrorCameraStatus.ready &&
        selectedCameraId != null) {
      await widget.settingsStore.saveLastCameraId(selectedCameraId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: _buildBody(context));
  }

  Widget _buildBody(BuildContext context) {
    switch (_cameraState.status) {
      case MirrorCameraStatus.starting:
        return const Center(child: CircularProgressIndicator());
      case MirrorCameraStatus.ready:
        final controller = _cameraState.controller;
        if (controller == null) {
          return _buildFailure();
        }
        return Focus(
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                key: const ValueKey('mirror-video-surface'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                child: MirroredCameraPreview(controller: controller),
              ),
              if (_controlsVisible && _cameraState.cameras.length > 1)
                _buildCameraSelector(_cameraState),
              if (_controlsVisible) _buildAnalysisControls(),
              if (_controlsVisible) _buildFullscreenToggle(),
            ],
          ),
        );
      case MirrorCameraStatus.permissionDenied:
        return const Center(
          child: Text('Camera access is required to use the mirror.'),
        );
      case MirrorCameraStatus.cameraUnavailable:
        return const Center(
          child: Text('No camera is available on this device.'),
        );
      case MirrorCameraStatus.failed:
        return _buildFailure();
    }
  }

  void _toggleControls() {
    setState(() {
      _controlsVisible = !_controlsVisible;
    });
  }

  Future<void> _analyzeAppearance() async {
    final controller = _cameraState.controller;
    if (controller == null || _analysisInProgress) {
      return;
    }

    setState(() {
      _analysisInProgress = true;
      _analysisError = null;
      _analysisSavedPath = null;
    });

    try {
      final still = await controller.takeStill();
      final capture =
          await widget.settingsStore.createAppearanceCapture(still.file);
      final analysis = await widget.appearanceAnalysisService.analyzeStill(
        capture.screenshotFile,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _appearanceAnalysis = analysis;
      });
      try {
        await widget.settingsStore.saveAppearanceAnalysisText(
          capture,
          analysis.toDisplayText(),
        );
        if (!mounted) {
          return;
        }
        setState(() {
          _analysisSavedPath = capture.directory.path;
        });
      } catch (error) {
        if (!mounted) {
          return;
        }
        setState(() {
          _analysisError = 'Analysis was shown but could not be saved: $error';
        });
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _analysisError = error.toString();
      });
    } finally {
      if (!mounted) {
        return;
      }
      setState(() {
        _analysisInProgress = false;
      });
    }
  }

  Widget _buildFailure() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Camera failed to start.'),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _startCamera,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraSelector(MirrorCameraState state) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: DropdownButton<String>(
                key: const ValueKey('camera-selector'),
                dropdownColor: Colors.black87,
                value: state.selectedCameraId,
                iconEnabledColor: Colors.white,
                style: const TextStyle(color: Colors.white),
                underline: const SizedBox.shrink(),
                items: [
                  for (final camera in state.cameras)
                    DropdownMenuItem(
                      value: camera.id,
                      child: Text(camera.label),
                    ),
                ],
                onChanged: (cameraId) {
                  if (cameraId == null || cameraId == state.selectedCameraId) {
                    return;
                  }
                  _startCamera(cameraId: cameraId);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnalysisControls() {
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ElevatedButton(
                      key: const ValueKey('analyze-appearance-button'),
                      onPressed:
                          _analysisInProgress ? null : _analyzeAppearance,
                      child: Text(
                        _analysisInProgress
                            ? 'Analyzing appearance...'
                            : 'Analyze appearance',
                      ),
                    ),
                    if (_analysisError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _analysisError!,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                    if (_appearanceAnalysis != null) ...[
                      const SizedBox(height: 12),
                      _buildAnalysisSummary(_appearanceAnalysis!),
                      const SizedBox(height: 12),
                      _buildCopyAnalysisButton(_appearanceAnalysis!),
                    ],
                    if (_analysisSavedPath != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Saved to $_analysisSavedPath',
                        key: const ValueKey('appearance-analysis-saved-path'),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnalysisSummary(AppearanceAnalysis analysis) {
    return DefaultTextStyle(
      style: const TextStyle(color: Colors.white),
      child: SelectableText(
        key: const ValueKey('appearance-analysis-result'),
        analysis.toDisplayText(),
      ),
    );
  }

  Widget _buildCopyAnalysisButton(AppearanceAnalysis analysis) {
    return OutlinedButton(
      key: const ValueKey('copy-appearance-analysis-button'),
      onPressed: () async {
        await Clipboard.setData(
          ClipboardData(text: analysis.toDisplayText()),
        );
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Analysis copied.')),
        );
      },
      child: const Text('Copy analysis'),
    );
  }

  Widget _buildFullscreenToggle() {
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Semantics(
            label: _isFullscreen ? 'Exit fullscreen' : 'Enter fullscreen',
            button: true,
            child: Material(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: const ValueKey('fullscreen-toggle-button'),
                onTap: _toggleFullscreen,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Icon(
                    _isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
