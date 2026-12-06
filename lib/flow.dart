import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'data/doc_repository.dart';
import 'data/doc_repository_provider.dart';
import 'scanner/pipeline.dart';
import 'screens/document_screen.dart';
import 'screens/editor_screen.dart';

/// Shared capture/import flow: source image -> crop -> enhance -> saved page.
class ScanFlow {
  static Future<T> busy<T>(BuildContext context, Future<T> task) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator()),
      ),
    );
    try {
      return await task;
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  static void toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Returns true if a page was added to [doc].
  static Future<bool> editAndAdd(
    BuildContext context,
    ScanDoc doc,
    String srcPath,
  ) async {
    final tmp = await getTemporaryDirectory();
    if (!context.mounted) return false;
    final raw = '${tmp.path}/raw_${DateTime.now().microsecondsSinceEpoch}.jpg';
    Captured cap;
    try {
      cap = await busy(context, processCapture(srcPath, raw));
    } catch (e) {
      final failedCapture = File(raw);
      if (await failedCapture.exists()) await failedCapture.delete();
      if (context.mounted) toast(context, 'Could not open that image: $e');
      return false;
    }
    final source = File(cap.path);
    if (!context.mounted) {
      if (await source.exists()) await source.delete();
      return false;
    }
    final repository = DocRepositoryProvider.instance;
    ({String rawPath, String renderedPath})? paths;
    var added = false;
    try {
      final pagePaths = await repository.newPagePaths(doc.id);
      paths = pagePaths;
      await source.copy(pagePaths.rawPath);
      if (!context.mounted) return false;
      final result = await Navigator.of(context).push<PageEditResult>(
        MaterialPageRoute(
          builder: (_) => EditorScreen(
            captured: cap,
            outPath: pagePaths.renderedPath,
          ),
        ),
      );
      if (result == null) return false;
      await repository.addPage(
        doc,
        DocPage(
          id: newStableId(),
          rawPath: pagePaths.rawPath,
          quad: result.quad,
          filter: result.filter,
          turns: result.turns,
          adjust: result.adjust,
          renderedPath: result.renderedPath,
        ),
      );
      added = true;
      return true;
    } finally {
      if (await source.exists()) await source.delete();
      if (!added && paths != null) {
        for (final path in [paths.rawPath, paths.renderedPath]) {
          final file = File(path);
          if (await file.exists()) await file.delete();
        }
      }
    }
  }

  /// Pick one or more images from the gallery and run each through the editor.
  /// With [doc] == null a new document is created and opened at the end.
  static Future<void> importImages(BuildContext context, {ScanDoc? doc}) async {
    final picks = await ImagePicker().pickMultiImage();
    if (picks.isEmpty || !context.mounted) return;
    final target = doc ?? DocRepositoryProvider.instance.create();
    var added = 0;
    for (final x in picks) {
      if (!context.mounted) return;
      if (await editAndAdd(context, target, x.path)) added++;
    }
    if (added > 0 && doc == null && context.mounted) {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => DocumentScreen(doc: target)));
    }
  }
}
