import 'package:flutter/foundation.dart';
import 'doc_models.dart';

export 'doc_models.dart';

abstract interface class DocRepository implements Listenable {
  List<ScanDoc> get docs;
  Future<void> load();
  ScanDoc create({DocKind kind = DocKind.scan});
  Future<({String rawPath, String renderedPath})> newPagePaths(
    String docId, {
    String renderedExtension = 'jpg',
  });
  Future<void> addPage(ScanDoc doc, DocPage page);
  Future<void> updatePage(ScanDoc doc, int index, DocPage page);
  Future<void> reorderPages(ScanDoc doc, int oldIndex, int newIndex);
  Future<void> removePage(ScanDoc doc, int index);
  Future<void> rename(ScanDoc doc, String title);
  Future<void> delete(ScanDoc doc);
}
