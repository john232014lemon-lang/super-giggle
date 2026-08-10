import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:image_picker/image_picker.dart';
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
  /// On web, camera must start from a button tap (browser user-gesture rule).
  bool _awaitingUserStart = kIsWeb;
  String? _errorMessage;
  bool _isCapturing = false;
  bool _cameraOpInProgress = false;
  int? _activeScanIndex;
  /// Web: reuse after first enumerate so "Try again" does not re-open every
  /// device (that re-locks Windows webcams right after the Allow dialog).
  List<CameraDescription>? _webCameras;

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (kIsWeb) {
        // Do not call getUserMedia until the user taps — otherwise many
        // browsers block the permission prompt for first-time visitors.
        setState(() {
          _isInitializing = false;
          _awaitingUserStart = true;
        });
      } else {
        _initCamera();
      }
    });
  }

  Future<void> _initCamera() async {
    // Prevent stacked taps on Try again / Open camera from fighting over the device.
    if (_cameraOpInProgress) return;
    _cameraOpInProgress = true;

    if (mounted) {
      setState(() {
        _isInitializing = true;
        _awaitingUserStart = false;
        _errorMessage = null;
      });
    }

    try {
      await _safeDisposeController(_controller);
      _controller = null;

      final hasPermission = await _ensureCameraPermission();
      if (!hasPermission) {
        if (!mounted) return;
        setState(() {
          _isInitializing = false;
          _errorMessage =
              'Camera permission is required to identify plants.\n'
              'Enable camera access in your device settings, then try again.';
        });
        return;
      }

      final cameras = await _resolveCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isInitializing = false;
          _errorMessage =
              'No camera found on this device.\n'
              'You can still identify a plant by uploading a photo.';
        });
        return;
      }

      final controller = await _openFirstWorkingCamera(cameras);
      if (!mounted) {
        await _safeDisposeController(controller);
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
    } finally {
      _cameraOpInProgress = false;
    }
  }

  Future<void> _safeDisposeController(CameraController? controller) async {
    if (controller == null) return;
    try {
      await controller.dispose().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Web dispose can hang after a failed getUserMedia; don't block retries.
    }
  }

  /// Lists cameras once on web; retries reuse the cached list.
  Future<List<CameraDescription>> _resolveCameras({
    bool forceRefresh = false,
  }) async {
    if (kIsWeb && _webCameras != null && !forceRefresh) {
      // Give the driver time to release after a failed open / Try again.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      return _webCameras!;
    }

    final cameras = await availableCameras();
    if (kIsWeb) {
      _webCameras = cameras;
      // availableCameras() opens (and stops) a stream for permission, then
      // again per device for facingMode. Windows often keeps the webcam locked
      // briefly — opening the real preview too soon → NotReadableError.
      await Future<void>.delayed(const Duration(milliseconds: 2000));
    }
    return cameras;
  }

  /// Opens a camera. On web: one device + retries with delay (avoids busy lock).
  Future<CameraController> _openFirstWorkingCamera(
    List<CameraDescription> cameras,
  ) async {
    if (kIsWeb) {
      return _openWebCamera(_preferredCameraOrder(cameras).first);
    }

    final ordered = _preferredCameraOrder(cameras);
    Object? lastError;

    for (final camera in ordered) {
      for (final preset in const [
        ResolutionPreset.high,
        ResolutionPreset.medium,
      ]) {
        final controller = CameraController(
          camera,
          preset,
          enableAudio: false,
          imageFormatGroup: ImageFormatGroup.jpeg,
        );

        try {
          await controller.initialize();
          return controller;
        } catch (error) {
          lastError = error;
          await _safeDisposeController(controller);
        }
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

  /// Web-only: never thrash multiple devices — that leaves the webcam locked.
  Future<CameraController> _openWebCamera(CameraDescription camera) async {
    Object? lastError;
    // low → medium: cheaper first acquire after the permission-stream release.
    const presets = [ResolutionPreset.low, ResolutionPreset.medium];

    for (var attempt = 0; attempt < 6; attempt++) {
      if (attempt > 0) {
        // Back off harder for Windows exclusive webcam locks.
        await Future<void>.delayed(Duration(milliseconds: 900 * attempt));
      }

      final controller = CameraController(
        camera,
        presets[attempt < presets.length ? attempt : presets.length - 1],
        enableAudio: false,
      );

      try {
        await controller.initialize();
        return controller;
      } catch (error) {
        lastError = error;
        await _safeDisposeController(controller);

        if (error is CameraException) {
          final code = error.code.toLowerCase();
          // Don't keep hammering if the user blocked permission.
          if (code.contains('permission') || code.contains('accessdenied')) {
            Error.throwWithStackTrace(error, StackTrace.current);
          }
        }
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

    // Laptops / browsers usually expose the webcam as the front camera.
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
      var status = await Permission.camera.status;
      if (status.isGranted || status.isLimited) {
        return true;
      }

      status = await Permission.camera.request();
      if (status.isGranted || status.isLimited) {
        return true;
      }

      if (status.isPermanentlyDenied) {
        await openAppSettings();
      }
      return false;
    } catch (_) {
      // If permission_handler is unavailable, try initializing the camera anyway.
      return true;
    }
  }

  String _cameraErrorMessage(Object error) {
    if (error is CameraException) {
      final code = error.code.toLowerCase();
      if (code.contains('permission') || code.contains('accessdenied')) {
        return kIsWeb
            ? 'Camera permission was blocked.\n'
                'Click the lock/camera icon in the address bar, allow camera, '
                'then tap Open camera.\n'
                'Or upload a photo instead.'
            : 'Camera permission was blocked.\n'
                'Enable camera access in Settings, then try again.';
      }
      if (code.contains('notreadable') || code.contains('inuse')) {
        return 'The browser showed a camera preview in the permission dialog, '
            'then released it — on some Windows PCs the webcam stays locked '
            'for a few seconds.\n'
            'Close Zoom/Teams/other camera apps if open, wait a moment, '
            'then tap Try again.\n'
            'Or upload a photo instead.';
      }
      if (code.contains('notfound') || code.contains('notavailable')) {
        return 'No usable camera was found.\n'
            'Upload a photo to identify a plant instead.';
      }
    }

    if (kIsWeb) {
      return 'Could not open the camera.\n'
          'Allow camera access, use localhost/HTTPS, and close other apps '
          'using the camera — or upload a photo instead.';
    }

    return 'Unable to start the camera.\n'
        'Check that camera access is allowed, or upload a photo instead.';
  }

  Future<void> _pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 2048,
        maxHeight: 2048,
      );
      if (file == null || !mounted) return;

      final imageBytes = await file.readAsBytes();
      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlantCam(
            capturedImagePath: file.path,
            imageBytes: imageBytes,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open that photo. Please try another.'),
          backgroundColor: _darkGreen,
        ),
      );
    }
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
          : _awaitingUserStart
              ? _CameraStartView(
                  onOpenCamera: _initCamera,
                  onUploadPhoto: _pickPhoto,
                )
              : _errorMessage != null
                  ? _ErrorView(
                      message: _errorMessage!,
                      onRetry: _initCamera,
                      onUploadPhoto: _pickPhoto,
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
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Semantics(
            button: true,
            label: 'Upload photo to identify plant',
            child: IconButton.filledTonal(
              onPressed: _pickPhoto,
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.92),
                foregroundColor: _primaryGreen,
                fixedSize: const Size(52, 52),
              ),
              icon: const Icon(Icons.photo_library_outlined),
            ),
          ),
          const SizedBox(width: 28),
          Semantics(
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
          const SizedBox(width: 80),
        ],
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
          SizedBox(height: 8),
          Text(
            'If you just clicked Allow, this can take a moment.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF4A7A4A),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraStartView extends StatelessWidget {
  const _CameraStartView({
    required this.onOpenCamera,
    required this.onUploadPhoto,
  });

  final VoidCallback onOpenCamera;
  final VoidCallback onUploadPhoto;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.photo_camera_outlined,
              size: 56,
              color: Color(0xFF669966),
            ),
            const SizedBox(height: 16),
            const Text(
              'Plant Cam needs camera access to identify plants.\n'
              'Tap below to allow your browser to use the camera.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF4A7A4A),
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: onOpenCamera,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF669966),
                foregroundColor: Colors.white,
              ),
              child: const Text('Open camera'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: onUploadPhoto,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF4A7A4A),
              ),
              child: const Text('Upload a photo instead'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
    required this.onUploadPhoto,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onUploadPhoto;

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
            const SizedBox(height: 12),
            TextButton(
              onPressed: onUploadPhoto,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF4A7A4A),
              ),
              child: const Text('Upload a photo instead'),
            ),
          ],
        ),
      ),
    );
  }
}
