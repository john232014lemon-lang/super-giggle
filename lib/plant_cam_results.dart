import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'captured_image.dart';
import 'plant_id_service.dart';
import 'plant_result.dart';

export 'plant_result.dart';

class PlantCam extends StatefulWidget {
  const PlantCam({
    super.key,
    this.capturedImagePath,
    this.imageBytes,
  });

  final String? capturedImagePath;
  final Uint8List? imageBytes;

  @override
  State<PlantCam> createState() => _PlantCamState();
}

class _PlantCamState extends State<PlantCam> {
  static const _acceptGreen = Color(0xFF669966);
  static const _declineRed = Color(0xFFB75C4C);
  static const _dividerGrey = Color(0xFFE0E0E0);
  static const _mutedGrey = Color(0xFF757575);
  static const _iconGrey = Color(0xFFBDBDBD);

  final PlantIdService _plantId = PlantIdService();

  int _selectedIndex = 0;
  List<PlantResult> _results = const [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _identifyPlant();
  }

  @override
  void dispose() {
    _plantId.dispose();
    super.dispose();
  }

  Future<void> _identifyPlant() async {
    final bytes = widget.imageBytes;
    if (bytes == null || bytes.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'No photo available to identify.';
        _results = const [];
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final results = await _plantId.identify(bytes);
      if (!mounted) return;
      setState(() {
        _results = results;
        _selectedIndex = 0;
        _isLoading = false;
      });
    } on PlantIdException catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error.message;
        _results = const [];
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Could not reach Plant.id. Check your network and try again.';
        _results = const [];
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              const SizedBox(height: 16),
              _buildActionButtons(),
              const SizedBox(height: 20),
              _buildFeaturedImage(),
              const SizedBox(height: 8),
              _buildResultsSection(),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResultsSection() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Column(
          children: [
            CircularProgressIndicator(color: _acceptGreen),
            SizedBox(height: 16),
            Text(
              'Identifying plant…',
              style: TextStyle(color: _mutedGrey, fontSize: 14),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          children: [
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _mutedGrey, fontSize: 14),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: _identifyPlant,
              style: TextButton.styleFrom(foregroundColor: _acceptGreen),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return Column(
      children: List.generate(_results.length, (index) {
        return Column(
          children: [
            _buildResultRow(index),
            if (index < _results.length - 1)
              const Divider(
                height: 1,
                thickness: 1,
                color: _dividerGrey,
                indent: 16,
                endIndent: 16,
              ),
          ],
        );
      }),
    );
  }

  Widget _buildActionButtons() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 48),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: _acceptGreen,
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w400,
              ),
            ),
            child: const Text('Accept'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: _declineRed,
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w400,
              ),
            ),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
  }

  Widget _buildFeaturedImage() {
    final bytes = widget.imageBytes;
    final path = widget.capturedImagePath;

    Widget image;
    if (bytes != null && bytes.isNotEmpty) {
      image = Image.memory(bytes, fit: BoxFit.cover);
    } else if (path != null) {
      image = buildCapturedImage(path);
    } else {
      image = Image.asset(
        'assets/images/captured_leaf.png',
        fit: BoxFit.cover,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AspectRatio(
        aspectRatio: 1,
        child: image,
      ),
    );
  }

  Widget _buildResultRow(int index) {
    final result = _results[index];
    final isSelected = _selectedIndex == index;

    return InkWell(
      onTap: () => setState(() => _selectedIndex = index),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            _SelectionIndicator(
              isSelected: isSelected,
              selectedColor: _acceptGreen,
              unselectedColor: _iconGrey,
            ),
            const SizedBox(width: 12),
            const _SproutThumbnail(),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${result.commonName} (${result.scientificName})',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Colors.black,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${result.confidence.toStringAsFixed(2)}%',
                    style: const TextStyle(
                      fontSize: 14,
                      color: _mutedGrey,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              color: _iconGrey,
              size: 24,
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionIndicator extends StatelessWidget {
  const _SelectionIndicator({
    required this.isSelected,
    required this.selectedColor,
    required this.unselectedColor,
  });

  final bool isSelected;
  final Color selectedColor;
  final Color unselectedColor;

  @override
  Widget build(BuildContext context) {
    if (isSelected) {
      return Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selectedColor,
        ),
        child: const Icon(
          Icons.check,
          color: Colors.white,
          size: 16,
        ),
      );
    }

    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: unselectedColor, width: 1.5),
      ),
    );
  }
}

class _SproutThumbnail extends StatelessWidget {
  const _SproutThumbnail();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      height: 40,
      child: CustomPaint(
        painter: _SproutPainter(),
      ),
    );
  }
}

class _SproutPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final soilPaint = Paint()..color = const Color(0xFF8D6E63);
    final stemPaint = Paint()
      ..color = const Color(0xFF558B2F)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    final leafPaint = Paint()..color = const Color(0xFF7CB342);

    final soilPath = Path()
      ..moveTo(size.width * 0.15, size.height * 0.85)
      ..quadraticBezierTo(
        size.width * 0.5,
        size.height * 0.55,
        size.width * 0.85,
        size.height * 0.85,
      )
      ..lineTo(size.width * 0.85, size.height)
      ..lineTo(size.width * 0.15, size.height)
      ..close();
    canvas.drawPath(soilPath, soilPaint);

    final stemBase = Offset(size.width * 0.5, size.height * 0.78);
    final stemTop = Offset(size.width * 0.5, size.height * 0.42);
    canvas.drawLine(stemBase, stemTop, stemPaint);

    final leftLeaf = Path()
      ..moveTo(stemTop.dx, stemTop.dy)
      ..quadraticBezierTo(
        size.width * 0.2,
        size.height * 0.35,
        size.width * 0.28,
        size.height * 0.48,
      )
      ..quadraticBezierTo(
        size.width * 0.38,
        size.height * 0.42,
        stemTop.dx,
        stemTop.dy + 4,
      );
    canvas.drawPath(leftLeaf, leafPaint);

    final rightLeaf = Path()
      ..moveTo(stemTop.dx, stemTop.dy)
      ..quadraticBezierTo(
        size.width * 0.8,
        size.height * 0.35,
        size.width * 0.72,
        size.height * 0.48,
      )
      ..quadraticBezierTo(
        size.width * 0.62,
        size.height * 0.42,
        stemTop.dx,
        stemTop.dy + 4,
      );
    canvas.drawPath(rightLeaf, leafPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
