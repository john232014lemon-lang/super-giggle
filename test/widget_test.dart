import 'package:flutter_test/flutter_test.dart';

import 'package:plant/main.dart';

void main() {
  testWidgets('PlantCamApp loads PlantCamera', (WidgetTester tester) async {
    await tester.pumpWidget(const PlantCamApp());
    await tester.pump();

    // Web waits for a user tap; non-web shows the loading state first.
    final loading = find.text('Starting camera…');
    final start = find.text('Open camera');
    expect(
      loading.evaluate().isNotEmpty || start.evaluate().isNotEmpty,
      isTrue,
    );
  });
}
