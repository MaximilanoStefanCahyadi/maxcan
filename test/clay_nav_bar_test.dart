import 'package:doc_scanner/clay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('clay bottom navigation stays compact and leaves body space', (
    tester,
  ) async {
    const bodyKey = Key('body');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: const SizedBox.expand(key: bodyKey),
          bottomNavigationBar: ClayNavBar(
            index: 0,
            onTap: (_) {},
            items: const [
              ClayNavItem(Icons.home_outlined, Icons.home, 'Home'),
              ClayNavItem(Icons.folder_outlined, Icons.folder, 'Files'),
              ClayNavItem(Icons.person_outline, Icons.person, 'Me'),
            ],
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(ClayNavBar)).height, 62);
    expect(
      tester.getSize(find.byKey(bodyKey)).height,
      greaterThan(0),
    );
    expect(tester.takeException(), isNull);
  });
}
