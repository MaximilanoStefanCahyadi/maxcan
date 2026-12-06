import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:doc_scanner/main.dart';
import 'package:doc_scanner/theme.dart';

void main() {
  testWidgets('home actions are readable without redundant controls', (
    tester,
  ) async {
    await tester.pumpWidget(const ScannerApp());

    expect(find.byIcon(Icons.workspace_premium_rounded), findsNothing);
    expect(find.byIcon(Icons.search_rounded), findsNothing);
    expect(find.text('Search'), findsNothing);
    expect(find.text('Tools'), findsNothing);
    expect(find.text('Doc Scanner'), findsOneWidget);
    expect(find.text('Scan and manage your documents'), findsOneWidget);
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Me'), findsOneWidget);
    expect(find.text('Polaroid'), findsOneWidget);
    final label = tester.widget<Text>(find.text('Extract text'));
    expect(label.style?.color, AppColors.dim);
    expect(
      Theme.of(tester.element(find.text('Recent')))
          .textTheme
          .bodyMedium
          ?.fontFamily,
      'DMSans',
    );
  });
}
