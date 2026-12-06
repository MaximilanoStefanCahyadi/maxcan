import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'package:doc_scanner/polaroid/aspect_crop_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory directory;
  late Directory appTemporaryDirectory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('aspect-crop-test-');
    appTemporaryDirectory = Directory(
      '${directory.path}${Platform.pathSeparator}app-temp',
    )..createSync();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      pathProviderChannel,
      (_) async => appTemporaryDirectory.path,
    );
  });

  void registerCleanup(WidgetTester tester) {
    addTearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, null);
      await tester.runAsync(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
    });
  }

  testWidgets('portrait crop stays finite after a fast drag', (tester) async {
    registerCleanup(tester);
    final sourcePath = '${directory.path}${Platform.pathSeparator}source.jpg';
    File(sourcePath).writeAsBytesSync(
      img.encodeJpg(img.Image(width: 1080, height: 1920)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AspectCropScreen(
          sourcePath: sourcePath,
          aspectRatio: 0.74194,
        ),
      ),
    );
    final viewerFinder = find.byType(InteractiveViewer);
    for (var attempt = 0;
        attempt < 30 && viewerFinder.evaluate().isEmpty;
        attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    expect(viewerFinder, findsOneWidget);
    final center = tester.getCenter(viewerFinder);
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(
      const Offset(20, 12),
      timeStamp: const Duration(milliseconds: 10),
    );
    await tester.pump(const Duration(milliseconds: 10));
    await gesture.moveBy(
      const Offset(80, 48),
      timeStamp: const Duration(milliseconds: 20),
    );
    await tester.pump(const Duration(milliseconds: 10));
    await gesture.up(timeStamp: const Duration(milliseconds: 25));
    await tester.pumpAndSettle();

    final viewer = tester.widget<InteractiveViewer>(viewerFinder);
    final transform = viewer.transformationController!.value;
    expect(transform.storage.every((v) => v.isFinite), isTrue);

    final viewport = tester.getRect(viewerFinder);
    final imageSize = tester.getSize(find.byType(Image).first);
    final frameWidth =
        math.min(viewport.width - 32, (viewport.height - 32) * 0.74194);
    final frame = Rect.fromCenter(
      center: viewport.center,
      width: frameWidth,
      height: frameWidth / 0.74194,
    );
    final imageRect = MatrixUtils.transformRect(
      transform,
      Offset.zero & imageSize,
    ).shift(viewport.topLeft);
    expect(imageRect.left, lessThanOrEqualTo(frame.left + 0.01));
    expect(imageRect.top, lessThanOrEqualTo(frame.top + 0.01));
    expect(imageRect.right, greaterThanOrEqualTo(frame.right - 0.01));
    expect(imageRect.bottom, greaterThanOrEqualTo(frame.bottom - 0.01));
    expect(tester.takeException(), isNull);
  });
}
