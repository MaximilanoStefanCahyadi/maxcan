import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../data/doc_repository.dart';
import 'pipeline.dart';

enum ExportKind { pdf, jpg, png, longJpg, longPng }

class Exporter {
  static String _safe(String t) =>
      t.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');

  /// Builds the export files in a temp folder and returns their paths.
  static Future<List<String>> build(ScanDoc doc, ExportKind kind) async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory(
      '${tmp.path}/export_${DateTime.now().microsecondsSinceEpoch}',
    );
    await dir.create(recursive: true);
    final base = _safe(doc.title);
    final pagePaths = [for (final page in doc.pages) page.renderedPath];

    switch (kind) {
      case ExportKind.pdf:
        final f = File('${dir.path}/$base.pdf');
        await f.writeAsBytes(await _pdf(pagePaths));
        return [f.path];
      case ExportKind.jpg:
        final out = <String>[];
        for (var i = 0; i < doc.pages.length; i++) {
          final destination = '${dir.path}/${base}_${i + 1}.jpg';
          if (pagePaths[i].toLowerCase().endsWith('.jpg') ||
              pagePaths[i].toLowerCase().endsWith('.jpeg')) {
            out.add((await File(pagePaths[i]).copy(destination)).path);
          } else {
            await File(destination).writeAsBytes(
              imageAsJpg(await File(pagePaths[i]).readAsBytes()),
            );
            out.add(destination);
          }
        }
        return out;
      case ExportKind.png:
        final out = <String>[];
        for (var i = 0; i < doc.pages.length; i++) {
          final destination = '${dir.path}/${base}_${i + 1}.png';
          if (pagePaths[i].toLowerCase().endsWith('.png')) {
            out.add((await File(pagePaths[i]).copy(destination)).path);
          } else {
            await File(destination).writeAsBytes(await pageToPng(pagePaths[i]));
            out.add(destination);
          }
        }
        return out;
      case ExportKind.longJpg:
      case ExportKind.longPng:
        final png = kind == ExportKind.longPng;
        final f = File('${dir.path}/${base}_long.${png ? 'png' : 'jpg'}');
        await f.writeAsBytes(await longImage(pagePaths, png));
        return [f.path];
    }
  }

  /// One PDF page per scan, page width A4 (595 pt), height follows the image's aspect
  /// ratio, so nothing is cropped or letterboxed.
  static Future<Uint8List> _pdf(List<String> pages) async {
    final doc = pw.Document();
    for (final p in pages) {
      final bytes = await File(p).readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        throw FormatException('Could not decode an image for PDF export: $p');
      }
      final ratio = decoded.height / decoded.width;
      final image = pw.MemoryImage(bytes);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(595.28, 595.28 * ratio),
          margin: pw.EdgeInsets.zero,
          build: (_) =>
              pw.SizedBox.expand(child: pw.Image(image, fit: pw.BoxFit.fill)),
        ),
      );
    }
    return doc.save();
  }

  static Future<void> share(List<String> paths) => SharePlus.instance.share(
        ShareParams(files: [for (final p in paths) XFile(p)]),
      );

  static Uint8List imageAsJpg(Uint8List bytes) {
    final image = img.decodeImage(bytes);
    if (image == null) throw const FormatException('Could not decode image.');
    final background = img.Image(
      width: image.width,
      height: image.height,
      numChannels: 3,
    );
    img.fill(background, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(background, image);
    return Uint8List.fromList(img.encodeJpg(background, quality: 90));
  }
}
