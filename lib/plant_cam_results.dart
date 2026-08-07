import 'package:flutter/material.dart';

import 'captured_image.dart';

class PlantCam extends StatefulWidget {
  const PlantCam({super.key, this.capturedImagePath});

  final String? capturedImagePath;

  @override
  State<PlantCam> createState() => _PlantCamState();
}

class _PlantCamState extends State<PlantCam> {
  static const _acceptGreen = Color(0xFF669966);
  static const _declineRed = Color(0xFFB75C4C);
  static const _dividerGrey = Color(0xFFE0E0E0);
  static const _mutedGrey = Color(0xFF757575);
  static const _iconGrey = Color(0xFFBDBDBD);

  int _selectedIndex = 0;

  final List<PlantResult> _results = const [
    PlantResult(
      commonName: 'Strawberry',
      scientificName: 'Fragaria ananassa',
      confidence: 65.94,
    ),
    PlantResult(
      commonName: 'Strawberry',
      scientificName: 'Fragaria ananassa',
      confidence: 27.42,
    ),
    PlantResult(
      commonName: 'Strawberry',
      scientificName: 'Fragaria ananassa',
      confidence: 6.64,
    ),
  ];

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
              ...List.generate(_results.length, (index) {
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
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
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
    final path = widget.capturedImagePath;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AspectRatio(
        aspectRatio: 1,
        child: path != null
            ? buildCapturedImage(path)
            : Image.asset(
                'assets/images/captured_leaf.png',
                fit: BoxFit.cover,
              ),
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

class PlantResult {
  const PlantResult({
    required this.commonName,
    required this.scientificName,
    required this.confidence,
  });

  final String commonName;
  final String scientificName;
  final double confidence;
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
