// Basic smoke test for the example app.

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_live_coverage_example/main.dart';

void main() {
  testWidgets('example app builds', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    expect(find.byType(CoverageDemoPage), findsOneWidget);
  });
}
