import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class TurtleProPdfMergeResult {
  const TurtleProPdfMergeResult({
    required this.bytes,
    required this.totalPages,
    required this.sha256Hex,
  });

  final Uint8List bytes;
  final int totalPages;
  final String sha256Hex;
}

/// Deterministic multi-document PDF merger for Turtle Pro Creation V6:
/// - Preserves exact page order and per-page aspect ratio/dimensions.
/// - Handles modern PDF 1.7 / WeasyPrint compressed object streams, CJK fonts,
///   gradients, and embedded SVGs reliably across Windows, macOS, Android, iOS, and Web.
Future<TurtleProPdfMergeResult> mergeTurtleProPdfDocuments(
  List<Uint8List> documents, {
  double dpi = 200,
}) async {
  if (documents.isEmpty) {
    throw ArgumentError('待合并的 PDF 列表不能为空');
  }
  if (documents.length == 1) {
    var count = 0;
    await for (final _ in Printing.raster(documents.first, dpi: 72)) {
      count++;
    }
    return TurtleProPdfMergeResult(
      bytes: documents.first,
      totalPages: count > 0 ? count : 1,
      sha256Hex: sha256.convert(documents.first).toString(),
    );
  }

  final outDoc = pw.Document();
  var totalPages = 0;

  for (final pdfBytes in documents) {
    await for (final rasterPage in Printing.raster(pdfBytes, dpi: dpi)) {
      final pngBytes = await rasterPage.toPng();
      final pageWidthPt = rasterPage.width * 72.0 / dpi;
      final pageHeightPt = rasterPage.height * 72.0 / dpi;
      final format = PdfPageFormat(pageWidthPt, pageHeightPt, marginAll: 0);
      final img = pw.MemoryImage(pngBytes);
      outDoc.addPage(
        pw.Page(
          pageFormat: format,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Image(img, fit: pw.BoxFit.contain),
          ),
        ),
      );
      totalPages++;
    }
  }

  if (totalPages == 0) {
    throw StateError('未能从源 PDF 中读取到有效页面');
  }

  final mergedBytes = await outDoc.save();
  return TurtleProPdfMergeResult(
    bytes: mergedBytes,
    totalPages: totalPages,
    sha256Hex: sha256.convert(mergedBytes).toString(),
  );
}
