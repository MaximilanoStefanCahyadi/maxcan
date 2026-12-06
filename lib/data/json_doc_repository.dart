import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../format.dart';
import 'doc_repository.dart';

class JsonDocRepository extends ChangeNotifier implements DocRepository {
  JsonDocRepository() : _providedRoot = null;

  @visibleForTesting
  JsonDocRepository.forTesting(Directory root) : _providedRoot = root;

  final List<ScanDoc> _docs = [];
  final Directory? _providedRoot;
  late Directory _root;

  @override
  List<ScanDoc> get docs => List.unmodifiable(_docs);

  @override
  Future<void> load() async {
    final providedRoot = _providedRoot;
    if (providedRoot != null) {
      _root = providedRoot;
    } else {
      final base = await getApplicationDocumentsDirectory();
      _root = Directory(_join(base.path, 'scans'));
    }
    await _root.create(recursive: true);
    final file = File(_join(_root.path, 'index.json'));
    final loaded = <ScanDoc>[];
    var needsMigration = false;
    if (await file.exists()) {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) {
        throw const FormatException('Document index must be a JSON list.');
      }
      for (final entry in decoded) {
        if (entry is! Map) {
          throw const FormatException(
            'Document index contains an invalid entry.',
          );
        }
        final data = Map<String, dynamic>.from(entry);
        final pages = data['pages'];
        needsMigration |= !data.containsKey('updated') ||
            !data.containsKey('kind') ||
            (pages is List && pages.any((page) => page is String));
        loaded.add(_readDoc(data));
      }
    }
    _docs
      ..clear()
      ..addAll(loaded);
    if (needsMigration) await _save();
    notifyListeners();
  }

  ScanDoc _readDoc(Map<String, dynamic> data) {
    final id = data['id'];
    final title = data['title'];
    final created = data['created'];
    final rawPages = data['pages'] ?? const [];
    if (id is! String ||
        title is! String ||
        created is! int ||
        rawPages is! List) {
      throw const FormatException('Document index entry has invalid fields.');
    }
    final createdAt = DateTime.fromMillisecondsSinceEpoch(created);
    final updated = data['updated'];
    final rawKind = data['kind'];
    final kind = DocKind.values.where((value) => value.name == rawKind);
    final rawPolaroidSettings = data['polaroidSettings'];
    if (rawPolaroidSettings != null && rawPolaroidSettings is! Map) {
      throw const FormatException('Polaroid settings must be an object.');
    }
    final pages = <DocPage>[];
    for (var i = 0; i < rawPages.length; i++) {
      final page = _readPage(rawPages[i], '$id-legacy-$i');
      if (page != null) pages.add(page);
    }
    return ScanDoc(
      id: id,
      title: title,
      createdAt: createdAt,
      updatedAt: updated is int
          ? DateTime.fromMillisecondsSinceEpoch(updated)
          : createdAt,
      kind: kind.isEmpty ? DocKind.scan : kind.first,
      polaroidSettings: rawPolaroidSettings == null
          ? null
          : PolaroidSettings.fromJson(
              Map<String, dynamic>.from(rawPolaroidSettings),
            ),
      pages: pages,
    );
  }

  DocPage? _readPage(Object? value, String legacyId) {
    if (value is String) {
      final path = _resolvePath(value);
      if (!File(path).existsSync()) return null;
      return DocPage(id: legacyId, renderedPath: path);
    }
    if (value is! Map) {
      throw const FormatException('Document page has an invalid entry.');
    }
    final data = Map<String, dynamic>.from(value);
    final id = data['id'];
    final rendered = data['renderedPath'];
    if (rendered is! String) {
      throw const FormatException('Document page is missing renderedPath.');
    }
    final renderedPath = _resolvePath(rendered);
    if (!File(renderedPath).existsSync()) return null;
    final rawValue = data['rawPath'];
    final rawPath =
        rawValue is String && File(_resolvePath(rawValue)).existsSync()
            ? _resolvePath(rawValue)
            : null;
    final rawQuad = data['quad'];
    final quad = rawQuad == null
        ? null
        : (rawQuad as List).map((value) => (value as num).toDouble()).toList();
    if (quad != null && quad.length != 8) {
      throw const FormatException('Page crop quad must contain eight values.');
    }
    final rawAdjust = data['adjust'];
    final adjust = rawAdjust is Map
        ? PageAdjustments(
            brightness: _number(rawAdjust['brightness'], 0),
            contrast: _number(rawAdjust['contrast'], 1),
            sharpness: _number(rawAdjust['sharpness'], 0),
          )
        : const PageAdjustments();
    final rawAnnotations = data['annotations'] ?? const [];
    if (rawAnnotations is! List) {
      throw const FormatException('Page annotations must be a list.');
    }
    return DocPage(
      id: id is String ? id : legacyId,
      rawPath: rawPath,
      quad: quad,
      filter: data['filter'] as String?,
      turns: data['turns'] as int? ?? 0,
      adjust: adjust,
      annotations: [
        for (final rawAnnotation in rawAnnotations)
          _readAnnotation(rawAnnotation),
      ],
      renderedPath: renderedPath,
    );
  }

  PageAnnotation _readAnnotation(Object? value) {
    if (value is! Map) {
      throw const FormatException('Page annotation has an invalid entry.');
    }
    final data = Map<String, dynamic>.from(value);
    final type = data['type'];
    final points = data['points'] ?? const [];
    if (type is! String || points is! List) {
      throw const FormatException('Page annotation has invalid fields.');
    }
    return PageAnnotation(
      type: type,
      points: points.map((point) => (point as num).toDouble()).toList(),
      text: data['text'] as String?,
      color: data['color'] as int? ?? 0xFF000000,
      strokeWidth: _number(data['strokeWidth'], 2),
    );
  }

  double _number(Object? value, double fallback) =>
      value is num ? value.toDouble() : fallback;

  String _resolvePath(String path) =>
      File(path).isAbsolute ? path : _join(_root.path, path);

  String _storedPath(String path) {
    final prefix = '${_root.path}${Platform.pathSeparator}';
    if (path.startsWith(prefix)) return path.substring(prefix.length);
    if (Platform.isWindows &&
        path.toLowerCase().startsWith(prefix.toLowerCase())) {
      return path.substring(prefix.length);
    }
    return path;
  }

  Future<void> _save() async {
    final data = [
      for (final doc in _docs)
        {
          'id': doc.id,
          'title': doc.title,
          'created': doc.createdAt.millisecondsSinceEpoch,
          'updated': doc.updatedAt.millisecondsSinceEpoch,
          'kind': doc.kind.name,
          if (doc.polaroidSettings != null)
            'polaroidSettings': doc.polaroidSettings!.toJson(),
          'pages': [
            for (final page in doc.pages)
              {
                'id': page.id,
                'rawPath':
                    page.rawPath == null ? null : _storedPath(page.rawPath!),
                'quad': page.quad,
                'filter': page.filter,
                'turns': page.turns,
                'adjust': {
                  'brightness': page.adjust.brightness,
                  'contrast': page.adjust.contrast,
                  'sharpness': page.adjust.sharpness,
                },
                'annotations': [
                  for (final annotation in page.annotations)
                    {
                      'type': annotation.type,
                      'points': annotation.points,
                      'text': annotation.text,
                      'color': annotation.color,
                      'strokeWidth': annotation.strokeWidth,
                    },
                ],
                'renderedPath': _storedPath(page.renderedPath),
              },
          ],
        },
    ];
    await File(_join(_root.path, 'index.json')).writeAsString(jsonEncode(data));
  }

  @override
  ScanDoc create({DocKind kind = DocKind.scan}) {
    final now = DateTime.now();
    return ScanDoc(
      id: newStableId(),
      title: 'Scan ${fmtDate(now).replaceAll(':', '.')}',
      createdAt: now,
      updatedAt: now,
      kind: kind,
    );
  }

  @override
  Future<({String rawPath, String renderedPath})> newPagePaths(
    String docId, {
    String renderedExtension = 'jpg',
  }) async {
    if (renderedExtension != 'jpg' && renderedExtension != 'png') {
      throw ArgumentError.value(renderedExtension, 'renderedExtension');
    }
    final directory = Directory(_join(_root.path, docId));
    await directory.create(recursive: true);
    final id = newStableId();
    return (
      rawPath: _join(directory.path, 'p_${id}_raw.jpg'),
      renderedPath: _join(
        directory.path,
        'p_${id}_rendered.$renderedExtension',
      ),
    );
  }

  @override
  Future<void> addPage(ScanDoc doc, DocPage page) async {
    doc.pages.add(page);
    if (!_docs.contains(doc)) _docs.insert(0, doc);
    doc.updatedAt = DateTime.now();
    await _save();
    notifyListeners();
  }

  @override
  Future<void> updatePage(ScanDoc doc, int index, DocPage page) async {
    if (index < 0 || index >= doc.pages.length) {
      throw RangeError.index(index, doc.pages, 'index');
    }
    final previous = doc.pages[index];
    final previousUpdatedAt = doc.updatedAt;
    doc.pages[index] = page;
    doc.updatedAt = DateTime.now();
    try {
      await _save();
    } catch (_) {
      doc.pages[index] = previous;
      doc.updatedAt = previousUpdatedAt;
      rethrow;
    }
    notifyListeners();
  }

  @override
  Future<void> reorderPages(ScanDoc doc, int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= doc.pages.length) {
      throw RangeError.index(oldIndex, doc.pages, 'oldIndex');
    }
    if (newIndex < 0 || newIndex >= doc.pages.length) {
      throw RangeError.index(newIndex, doc.pages, 'newIndex');
    }
    if (oldIndex == newIndex) return;
    final previousUpdatedAt = doc.updatedAt;
    final page = doc.pages.removeAt(oldIndex);
    doc.pages.insert(newIndex, page);
    doc.updatedAt = DateTime.now();
    try {
      await _save();
    } catch (_) {
      doc.pages
        ..removeAt(newIndex)
        ..insert(oldIndex, page);
      doc.updatedAt = previousUpdatedAt;
      rethrow;
    }
    notifyListeners();
  }

  @override
  Future<void> removePage(ScanDoc doc, int index) async {
    final page = doc.pages.removeAt(index);
    for (final path in {page.rawPath, page.renderedPath}) {
      if (path != null && await File(path).exists()) {
        await File(path).delete();
      }
    }
    if (doc.pages.isEmpty) {
      await delete(doc);
      return;
    }
    doc.updatedAt = DateTime.now();
    await _save();
    notifyListeners();
  }

  @override
  Future<void> rename(ScanDoc doc, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty || trimmed == doc.title) return;
    doc.title = trimmed;
    doc.updatedAt = DateTime.now();
    await _save();
    notifyListeners();
  }

  @override
  Future<void> delete(ScanDoc doc) async {
    _docs.remove(doc);
    final directory = Directory(_join(_root.path, doc.id));
    if (await directory.exists()) await directory.delete(recursive: true);
    await _save();
    notifyListeners();
  }
}

String _join(String parent, String child) =>
    '$parent${Platform.pathSeparator}$child';
