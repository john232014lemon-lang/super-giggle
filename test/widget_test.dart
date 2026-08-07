import 'package:flutter_test/flutter_test.dart';

import 'package:plant/main.dart';

void main() {
  testWidgets('PlantCamApp loads PlantCamera', (WidgetTester tester) async {
    await tester.pumpWidget(const PlantCamApp());

    expect(find.text('Starting camera…'), findsOneWidget);
  });
}
