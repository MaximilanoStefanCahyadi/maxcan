import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'package:doc_scanner/scanner/pipeline.dart';
import 'package:doc_scanner/screens/editor_screen.dart';

void main() {
  testWidgets('crop adjustment shows the magnifier while dragging a corner', (
    tester,
  ) async {
    final directory = await tester.runAsync(
      () => Directory.systemTemp.createTemp('crop-loupe-test-'),
    );
    if (directory == null) throw StateError('Could not create test directory.');
    final path = '${directory.path}${Platform.pathSeparator}source.jpg';
    await tester.runAsync(
      () => File(path)
          .writeAsBytes(img.encodeJpg(img.Image(width: 320, height: 240))),
    );

    addTearDown(() => tester.runAsync(() async {
          if (await directory.exists()) await directory.delete(recursive: true);
        }));

    await tester.pumpWidget(
      MaterialApp(
        home: EditorScreen(
          captured: Captured(
            path,
            320,
            240,
            [0.1, 0.1, 0.9, 0.1, 0.9, 0.9, 0.1, 0.9],
            true,
          ),
          outPath: '${directory.path}${Platform.pathSeparator}output.jpg',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final imageRect = tester.getRect(find.byType(Image).first);
    final gesture = await tester.startGesture(
      Offset(imageRect.left + imageRect.width * 0.1,
          imageRect.top + imageRect.height * 0.1),
    );
    await gesture.moveBy(const Offset(12, 12));
    await tester.pump();
    expect(find.byKey(const Key('crop-loupe')), findsOneWidget);
    final loupeImageSize =
        tester.getSize(find.byKey(const Key('crop-loupe-image')));
    expect(loupeImageSize.width, greaterThan(116));
    expect(loupeImageSize.height, greaterThan(116));

    await gesture.up();
    await tester.pump();
    expect(find.byKey(const Key('crop-loupe')), findsNothing);
  });
}
