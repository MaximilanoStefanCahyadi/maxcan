import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/web_scan_repository.dart';
import 'web_download.dart';

Future<void> downloadDocumentPdf(
  WebScanRepository repository,
  WebScanDocument document,
) async {
  final pdf = pw.Document();
  for (var index = 0; index < document.pages.length; index++) {
    final page = document.pages[index];
    final bytes = await repository.downloadRenderedPage(page);
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      throw FormatException('Could not decode page ${index + 1}.');
    }
    final image = pw.MemoryImage(bytes);
    pdf.addPage(
      pw.Page(
        pageFormat:
            PdfPageFormat(595.28, 595.28 * decoded.height / decoded.width),
        margin: pw.EdgeInsets.zero,
        build: (_) =>
            pw.SizedBox.expand(child: pw.Image(image, fit: pw.BoxFit.fill)),
      ),
    );
  }
  downloadBytes(
    await pdf.save(),
    '${_safeFileName(document.title)}.pdf',
    'application/pdf',
  );
}

Future<void> downloadDocumentJpgs(
  WebScanRepository repository,
  WebScanDocument document,
) async {
  final baseName = _safeFileName(document.title);
  for (var index = 0; index < document.pages.length; index++) {
    final page = document.pages[index];
    final bytes = await repository.downloadRenderedPage(page);
    downloadBytes(
      bytes,
      '$baseName-page-${index + 1}.jpg',
      'image/jpeg',
    );
  }
}

String _safeFileName(String title) {
  final safeName = title
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return safeName.isEmpty ? 'scan' : safeName;
}
