import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:doc_scanner/data/doc_repository.dart';
import 'package:doc_scanner/data/doc_models.dart';
import 'package:doc_scanner/data/json_doc_repository.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('doc-repository-test-');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('migrates flattened pages and persists non-destructive page data',
      () async {
    final oldPage = File(
      '${root.path}${Platform.pathSeparator}legacy${Platform.pathSeparator}p1.jpg',
    );
    await oldPage.parent.create(recursive: true);
    await oldPage.writeAsBytes([1, 2, 3]);
    final index = File(
      '${root.path}${Platform.pathSeparator}index.json',
    );
    await index.writeAsString(
      jsonEncode([
        {
          'id': 'legacy-doc',
          'title': 'Old scan',
          'created': 1700000000000,
          'pages': ['legacy${Platform.pathSeparator}p1.jpg'],
        },
      ]),
    );

    final repository = JsonDocRepository.forTesting(root);
    await repository.load();
    final legacy = repository.docs.single;
    expect(legacy.id, 'legacy-doc');
    expect(legacy.pages.single.rawPath, isNull);
    expect(legacy.pages.single.renderedPath, oldPage.path);

    final doc = repository.create(kind: DocKind.polaroid);
    doc.polaroidSettings = const PolaroidSettings(
      frameId: 'classic600',
      filmId: 'polaroid600',
      intensity: 0.75,
      caption: 'Summer day',
      dateStamp: true,
      tiltDegrees: -2,
      background: 'white',
    );
    final paths = await repository.newPagePaths(doc.id);
    await File(paths.rawPath).writeAsBytes([4, 5, 6]);
    await File(paths.renderedPath).writeAsBytes([7, 8, 9]);
    await repository.addPage(
      doc,
      DocPage(
        id: newStableId(),
        rawPath: paths.rawPath,
        quad: [0, 0, 1, 0, 1, 1, 0, 1],
        filter: 'magic',
        turns: 1,
        adjust: const PageAdjustments(brightness: 0.1, contrast: 1.2),
        annotations: [
          PageAnnotation(type: 'stroke', points: [0.1, 0.2, 0.3, 0.4]),
        ],
        renderedPath: paths.renderedPath,
      ),
    );

    final reloaded = JsonDocRepository.forTesting(root);
    await reloaded.load();
    final savedDoc = reloaded.docs.singleWhere((item) => item.id == doc.id);
    final savedPage = savedDoc.pages.single;
    expect(doc.id,
        matches(RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$')));
    expect(savedDoc.kind, DocKind.polaroid);
    expect(savedDoc.polaroidSettings?.frameId, 'classic600');
    expect(savedDoc.polaroidSettings?.filmId, 'polaroid600');
    expect(savedDoc.polaroidSettings?.intensity, 0.75);
    expect(savedDoc.polaroidSettings?.caption, 'Summer day');
    expect(savedDoc.polaroidSettings?.dateStamp, isTrue);
    expect(savedDoc.polaroidSettings?.tiltDegrees, -2);
    expect(savedDoc.polaroidSettings?.background, 'white');
    expect(savedPage.rawPath, paths.rawPath);
    expect(savedPage.quad, [0, 0, 1, 0, 1, 1, 0, 1]);
    expect(savedPage.filter, 'magic');
    expect(savedPage.turns, 1);
    expect(
      savedDoc.updatedAt.millisecondsSinceEpoch,
      doc.updatedAt.millisecondsSinceEpoch,
    );
    expect(savedPage.adjust.brightness, 0.1);
    expect(savedPage.annotations.single.points, [0.1, 0.2, 0.3, 0.4]);

    final migratedIndex = jsonDecode(await index.readAsString()) as List;
    final migratedLegacy = migratedIndex.singleWhere(
      (item) => item['id'] == 'legacy-doc',
    );
    expect(migratedLegacy['pages'].single, isA<Map>());
    expect(migratedLegacy['pages'].single['rawPath'], isNull);
  });

  test('page edits and reordering persist without changing page identities',
      () async {
    final repository = JsonDocRepository.forTesting(root);
    await repository.load();
    final doc = repository.create();
    final firstPaths = await repository.newPagePaths(doc.id);
    final secondPaths = await repository.newPagePaths(doc.id);
    for (final paths in [firstPaths, secondPaths]) {
      await File(paths.rawPath).writeAsBytes([1, 2, 3]);
      await File(paths.renderedPath).writeAsBytes([4, 5, 6]);
    }

    final first = DocPage(
      id: 'first',
      rawPath: firstPaths.rawPath,
      renderedPath: firstPaths.renderedPath,
    );
    final second = DocPage(
      id: 'second',
      rawPath: secondPaths.rawPath,
      renderedPath: secondPaths.renderedPath,
    );
    await repository.addPage(doc, first);
    await repository.addPage(doc, second);

    final edited = DocPage(
      id: first.id,
      rawPath: first.rawPath,
      quad: [0.1, 0.1, 0.9, 0.1, 0.9, 0.9, 0.1, 0.9],
      filter: 'bright',
      adjust: const PageAdjustments(brightness: 0.2),
      renderedPath: first.renderedPath,
    );
    await repository.updatePage(doc, 0, edited);
    await repository.reorderPages(doc, 0, 1);

    final reloaded = JsonDocRepository.forTesting(root);
    await reloaded.load();
    final pages = reloaded.docs.single.pages;
    expect(pages.map((page) => page.id), ['second', 'first']);
    expect(pages.last.quad, edited.quad);
    expect(pages.last.filter, 'bright');
    expect(pages.last.adjust.brightness, 0.2);
  });
}
