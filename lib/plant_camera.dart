import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:permission_handler/permission_handler.dart';

import 'plant_cam_results.dart';

class PlantCamera extends StatefulWidget {
  const PlantCamera({super.key});

  @override
  State<PlantCamera> createState() => _PlantCameraState();
}

class _PlantCameraState extends State<PlantCamera> {
  static const _primaryGreen = Color(0xFF669966);
  static const _darkGreen = Color(0xFF4A7A4A);
  static const _scanDuration = Duration(seconds: 2);

  CameraController? _controller;
  bool _isInitializing = true;
  String? _errorMessage;
  bool _isCapturing = false;
  int? _activeScanIndex;

  static const _scanTargets = [
    _ScanTargetData(
      alignment: Alignment(-0.55, -0.15),
      label: 'Plant scan zone, upper left',
    ),
    _ScanTargetData(
      alignment: Alignment(0.0, 0.05),
      label: 'Plant scan zone, center',
    ),
    _ScanTargetData(
      alignment: Alignment(0.55, -0.25),
      label: 'Plant scan zone, upper right',
    ),
  ];

  @override
  void initState() {
    super.initState();
    // Web camera init is more reliable after the first frame is painted.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _initCamera();
      }
    });
  }

  Future<void> _initCamera() async {
    await _controller?.dispose();
    _controller = null;

    if (mounted) {
      setState(() {
        _isInitializing = true;
        _errorMessage = null;
      });
    }

    try {
      final hasPermission = await _ensureCameraPermission();
      if (!hasPermission) {
        if (!mounted) return;
        setState(() {
          _isInitializing = false;
          _errorMessage =
              'Camera permission is required to identify plants.';
        });
        return;
      }

      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isInitializing = false;
          _errorMessage = 'No camera found on this device.';
        });
        return;
      }

      final controller = await _openFirstWorkingCamera(cameras);
      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _isInitializing = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = _cameraErrorMessage(e);
      });
    }
  }

  /// Tries cameras in a web-friendly order until one initializes.
  Future<CameraController> _openFirstWorkingCamera(
    List<CameraDescription> cameras,
  ) async {
    final ordered = _preferredCameraOrder(cameras);
    Object? lastError;

    for (final camera in ordered) {
      // ImageFormatGroup is not supported by camera_web; omit it on web.
      final controller = kIsWeb
          ? CameraController(
              camera,
              ResolutionPreset.medium,
              enableAudio: false,
            )
          : CameraController(
              camera,
              ResolutionPreset.high,
              enableAudio: false,
              imageFormatGroup: ImageFormatGroup.jpeg,
            );

      try {
        await controller.initialize();
        return controller;
      } catch (error) {
        lastError = error;
        await controller.dispose();
      }
    }

    Error.throwWithStackTrace(
      lastError ??
          CameraException(
            'cameraNotAvailable',
            'No camera could be opened.',
          ),
      StackTrace.current,
    );
  }

  List<CameraDescription> _preferredCameraOrder(
    List<CameraDescription> cameras,
  ) {
    if (!kIsWeb) {
      final back = cameras.where(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );
      final others = cameras.where(
        (camera) => camera.lensDirection != CameraLensDirection.back,
      );
      return [...back, ...others];
    }

    // Laptops / Chrome usually expose the webcam as the front camera.
    final front = cameras.where(
      (camera) => camera.lensDirection == CameraLensDirection.front,
    );
    final others = cameras.where(
      (camera) => camera.lensDirection != CameraLensDirection.front,
    );
    return [...front, ...others];
  }

  Future<bool> _ensureCameraPermission() async {
    // Web uses the browser permission prompt during camera initialization.
    if (kIsWeb) {
      return true;
    }

    try {
      final status = await Permission.camera.status;
      if (status.isGranted || status.isLimited) {
        return true;
      }

      final result = await Permission.camera.request();
      return result.isGranted || result.isLimited;
    } catch (_) {
      // If permission_handler is unavailable, try initializing the camera anyway.
      return true;
    }
  }

  String _cameraErrorMessage(Object error) {
    if (error is CameraException) {
      final code = error.code.toLowerCase();
      if (code.contains('permission') || code.contains('accessdenied')) {
        return 'Camera permission was blocked.\n'
            'Allow camera access for this site in Chrome, then tap Try again.';
      }
      if (code.contains('notreadable') || code.contains('inuse')) {
        return 'The camera is busy or unavailable.\n'
            'Close other apps/tabs using the camera (including Edge), '
            'then tap Try again.';
      }
    }

    if (kIsWeb) {
      return 'Could not open the camera.\n'
          'Allow camera access in Chrome, close other apps using it, '
          'then tap Try again.';
    }

    return 'Unable to start the camera.\n'
        'Check that camera access is allowed, then tap Try again.';
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _capturePhoto() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _isCapturing) {
      return;
    }

    setState(() => _isCapturing = true);

    try {
      final photo = await controller.takePicture();
      final imageBytes = await photo.readAsBytes();
      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlantCam(
            capturedImagePath: photo.path,
            imageBytes: imageBytes,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not capture photo. Please try again.'),
            backgroundColor: _darkGreen,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCapturing = false;
          _activeScanIndex = null;
        });
      }
    }
  }

  void _onScanComplete(int index) {
    if (_isCapturing) return;
    SemanticsService.announce(
      'Scan complete. Identifying plant.',
      TextDirection.ltr,
    );
    _capturePhoto();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: _isInitializing
          ? const _LoadingView()
          : _errorMessage != null
              ? _ErrorView(
                  message: _errorMessage!,
                  onRetry: _initCamera,
                )
              : _buildCameraView(),
    );
  }

  Widget _buildCameraView() {
    final controller = _controller!;

    return Stack(
      fit: StackFit.expand,
      children: [
        CameraPreview(controller),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _darkGreen.withValues(alpha: 0.55),
                Colors.transparent,
                Colors.transparent,
                _darkGreen.withValues(alpha: 0.65),
              ],
              stops: const [0, 0.2, 0.75, 1],
            ),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              _buildHintBanner(),
              const Spacer(),
              _buildControls(),
            ],
          ),
        ),
        ...List.generate(_scanTargets.length, (index) {
          return _PlantScanTarget(
            key: ValueKey(index),
            data: _scanTargets[index],
            isActive: _activeScanIndex == index,
            scanDuration: _scanDuration,
            onScanStart: () => setState(() => _activeScanIndex = index),
            onScanCancel: () {
              if (_activeScanIndex == index) {
                setState(() => _activeScanIndex = null);
              }
            },
            onScanComplete: () => _onScanComplete(index),
          );
        }),
        if (_isCapturing)
          Container(
            color: Colors.white.withValues(alpha: 0.35),
            child: const Center(
              child: CircularProgressIndicator(
                color: _primaryGreen,
                strokeWidth: 3,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildHintBanner() {
    return Semantics(
      label: 'Hold over a plant for two seconds to scan and identify it',
      child: Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: _primaryGreen.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white, width: 1.5),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.eco, color: Colors.white, size: 20),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'Hover over a plant for a few seconds to scan',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Semantics(
        button: true,
        label: 'Take photo to identify plant',
        child: GestureDetector(
          onTap: _capturePhoto,
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: _primaryGreen, width: 4),
              boxShadow: [
                BoxShadow(
                  color: _darkGreen.withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.camera_alt,
              color: _primaryGreen,
              size: 32,
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanTargetData {
  const _ScanTargetData({
    required this.alignment,
    required this.label,
  });

  final Alignment alignment;
  final String label;
}

class _PlantScanTarget extends StatefulWidget {
  const _PlantScanTarget({
    super.key,
    required this.data,
    required this.isActive,
    required this.scanDuration,
    required this.onScanStart,
    required this.onScanCancel,
    required this.onScanComplete,
  });

  final _ScanTargetData data;
  final bool isActive;
  final Duration scanDuration;
  final VoidCallback onScanStart;
  final VoidCallback onScanCancel;
  final VoidCallback onScanComplete;

  @override
  State<_PlantScanTarget> createState() => _PlantScanTargetState();
}

class _PlantScanTargetState extends State<_PlantScanTarget>
    with SingleTickerProviderStateMixin {
  static const _primaryGreen = Color(0xFF669966);

  Timer? _scanTimer;
  late AnimationController _progressController;
  bool _isHovering = false;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _progressController.dispose();
    super.dispose();
  }

  void _startScan() {
    if (_isHovering) return;
    _isHovering = true;
    widget.onScanStart();

    _progressController
      ..duration = widget.scanDuration
      ..forward(from: 0);

    _scanTimer?.cancel();
    _scanTimer = Timer(widget.scanDuration, () {
      if (_isHovering && mounted) {
        widget.onScanComplete();
      }
    });
  }

  void _cancelScan() {
    if (!_isHovering) return;
    _isHovering = false;
    _scanTimer?.cancel();
    _progressController.stop();
    _progressController.reset();
    widget.onScanCancel();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: widget.data.alignment,
      child: MouseRegion(
        onEnter: (_) => _startScan(),
        onExit: (_) => _cancelScan(),
        child: GestureDetector(
          onLongPressStart: (_) => _startScan(),
          onLongPressEnd: (_) => _cancelScan(),
          onLongPressCancel: _cancelScan,
          child: Semantics(
            label: widget.data.label,
            hint: 'Hold for a few seconds to scan this plant',
            button: true,
            child: SizedBox(
              width: 88,
              height: 88,
              child: AnimatedBuilder(
                animation: _progressController,
                builder: (context, child) {
                  final progress = _progressController.value;
                  final isScanning = progress > 0 && progress < 1;

                  return CustomPaint(
                    painter: _ScanRingPainter(
                      progress: progress,
                      isActive: widget.isActive,
                      isScanning: isScanning,
                    ),
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(
                            alpha: widget.isActive ? 0.95 : 0.75,
                          ),
                          border: Border.all(
                            color: _primaryGreen,
                            width: widget.isActive ? 2.5 : 1.5,
                          ),
                        ),
                        child: Icon(
                          Icons.local_florist,
                          color: _primaryGreen.withValues(
                            alpha: widget.isActive ? 1 : 0.7,
                          ),
                          size: 20,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanRingPainter extends CustomPainter {
  _ScanRingPainter({
    required this.progress,
    required this.isActive,
    required this.isScanning,
  });

  final double progress;
  final bool isActive;
  final bool isScanning;

  static const _primaryGreen = Color(0xFF669966);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;

    final basePaint = Paint()
      ..color = Colors.white.withValues(alpha: isActive ? 0.9 : 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    canvas.drawCircle(center, radius, basePaint);

    if (progress > 0) {
      final progressPaint = Paint()
        ..color = _primaryGreen
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -3.14159 / 2,
        2 * 3.14159 * progress,
        false,
        progressPaint,
      );
    }

    if (isScanning) {
      final pulsePaint = Paint()
        ..color = _primaryGreen.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;

      canvas.drawCircle(center, radius + 6, pulsePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ScanRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isActive != isActive ||
        oldDelegate.isScanning != isScanning;
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: Color(0xFF669966)),
          SizedBox(height: 16),
          Text(
            'Starting camera…',
            style: TextStyle(
              color: Color(0xFF669966),
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.no_photography_outlined,
              size: 56,
              color: Color(0xFF669966),
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF4A7A4A),
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF669966),
                foregroundColor: Colors.white,
              ),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
