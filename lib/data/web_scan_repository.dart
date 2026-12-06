import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'doc_models.dart';

const _scanBucket = 'scan-pages';
const _signedUrlLifetimeSeconds = 3600;

class WebScanPage {
  const WebScanPage({
    required this.id,
    required this.index,
    required this.rawStoragePath,
    required this.renderedStoragePath,
    required this.signedUrl,
  });

  final String id;
  final int index;
  final String rawStoragePath;
  final String renderedStoragePath;
  final String signedUrl;
}

class WebScanDocument {
  WebScanDocument({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required List<WebScanPage> pages,
  }) : pages = List.unmodifiable(pages);

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<WebScanPage> pages;
}

class WebScanRepository {
  WebScanRepository([SupabaseClient? client])
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  String get _userId {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw StateError('Sign in before using web scans.');
    return userId;
  }

  Future<List<WebScanDocument>> loadDocuments() async {
    final rows = await _client
        .from('scan_documents')
        .select('id,title,created_at,updated_at')
        .eq('user_id', _userId)
        .order('updated_at', ascending: false);
    final documents = <WebScanDocument>[];
    for (final row in rows) {
      documents.add(await _documentFromRow(row));
    }
    return documents;
  }

  Future<WebScanDocument?> loadDocument(String id) async {
    final row = await _client
        .from('scan_documents')
        .select('id,title,created_at,updated_at')
        .eq('id', id)
        .eq('user_id', _userId)
        .maybeSingle();
    if (row == null) return null;
    return _documentFromRow(row);
  }

  Future<WebScanDocument> _documentFromRow(Map<String, dynamic> row) async {
    final id = row['id'] as String;
    final pageRows = await _client
        .from('scan_pages')
        .select(
          'id,page_index,raw_storage_path,rendered_storage_path',
        )
        .eq('document_id', id)
        .eq('user_id', _userId)
        .order('page_index');
    final pages = <WebScanPage>[];
    for (final page in pageRows) {
      final path = page['rendered_storage_path'] as String;
      final signedUrl = await _client.storage
          .from(_scanBucket)
          .createSignedUrl(path, _signedUrlLifetimeSeconds);
      pages.add(
        WebScanPage(
          id: page['id'] as String,
          index: (page['page_index'] as num).toInt(),
          rawStoragePath: page['raw_storage_path'] as String,
          renderedStoragePath: path,
          signedUrl: signedUrl,
        ),
      );
    }
    return WebScanDocument(
      id: id,
      title: row['title'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      pages: pages,
    );
  }

  Future<String> createDocument(String title) async {
    final id = newStableId();
    await _client.from('scan_documents').insert({
      'id': id,
      'user_id': _userId,
      'title': title,
    });
    return id;
  }

  Future<void> renameDocument(String id, String title) async {
    final name = title.trim();
    if (name.isEmpty) throw ArgumentError.value(title, 'title');
    await _client
        .from('scan_documents')
        .update({
          'title': name,
          'updated_at': DateTime.now().toUtc().toIso8601String()
        })
        .eq('id', id)
        .eq('user_id', _userId);
  }

  Future<void> addPage(String documentId, Uint8List jpegBytes) async {
    final userId = _userId;
    final lastPage = await _client
        .from('scan_pages')
        .select('page_index')
        .eq('document_id', documentId)
        .eq('user_id', userId)
        .order('page_index', ascending: false)
        .limit(1)
        .maybeSingle();
    final pageIndex =
        lastPage == null ? 0 : (lastPage['page_index'] as num).toInt() + 1;
    final pageId = newStableId();
    final storagePath = '$userId/$documentId/$pageId/raw.jpg';
    await _client.storage.from(_scanBucket).uploadBinary(
          storagePath,
          jpegBytes,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: false,
          ),
        );
    try {
      await _client.from('scan_pages').insert({
        'id': pageId,
        'document_id': documentId,
        'user_id': userId,
        'page_index': pageIndex,
        'raw_storage_path': storagePath,
        'rendered_storage_path': storagePath,
      });
    } catch (error, stackTrace) {
      await _client.storage.from(_scanBucket).remove([storagePath]);
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<Uint8List> downloadRawPage(WebScanPage page) =>
      _client.storage.from(_scanBucket).download(page.rawStoragePath);

  Future<Uint8List> downloadRenderedPage(WebScanPage page) =>
      _client.storage.from(_scanBucket).download(page.renderedStoragePath);

  Future<void> saveEditedPage(
    String documentId,
    WebScanPage page,
    Uint8List jpegBytes,
  ) async {
    final userId = _userId;
    final replacementPath =
        '$userId/$documentId/${page.id}/${newStableId()}.jpg';
    await _client.storage.from(_scanBucket).uploadBinary(
          replacementPath,
          jpegBytes,
          fileOptions: const FileOptions(
            contentType: 'image/jpeg',
            upsert: false,
          ),
        );
    try {
      await _client
          .from('scan_pages')
          .update({'rendered_storage_path': replacementPath})
          .eq('id', page.id)
          .eq('user_id', userId);
    } catch (error, stackTrace) {
      await _client.storage.from(_scanBucket).remove([replacementPath]);
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (page.renderedStoragePath != page.rawStoragePath) {
      await _client.storage
          .from(_scanBucket)
          .remove([page.renderedStoragePath]);
    }
  }

  Future<void> deletePage(WebScanPage page) async {
    await _client
        .from('scan_pages')
        .delete()
        .eq('id', page.id)
        .eq('user_id', _userId);
    await _client.storage.from(_scanBucket).remove({
          page.rawStoragePath,
          page.renderedStoragePath,
        }.toList());
  }

  Future<void> deleteDocument(String id) async {
    final userId = _userId;
    final pageRows = await _client
        .from('scan_pages')
        .select('raw_storage_path,rendered_storage_path')
        .eq('document_id', id)
        .eq('user_id', userId);
    final paths = <String>{};
    for (final page in pageRows) {
      paths
        ..add(page['raw_storage_path'] as String)
        ..add(page['rendered_storage_path'] as String);
    }
    await _client
        .from('scan_documents')
        .delete()
        .eq('id', id)
        .eq('user_id', userId);
    if (paths.isNotEmpty) {
      await _client.storage.from(_scanBucket).remove(paths.toList());
    }
  }
}
