// Smoke test that simply pumps the root widget without crashing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neon_flap1_game/app.dart';

void main() {
  testWidgets('App root widget builds without throwing', (WidgetTester tester) async {
    await tester.pumpWidget(const NeonFlapApp());
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
