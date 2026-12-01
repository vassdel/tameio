import 'dart:convert';

/// A run of text on a PDF page, as returned by pdf.js (web/pdf_extract.mjs).
/// Coordinates are PDF points; origin top-left; [y] is the baseline.
class PdfTextItem {
  const PdfTextItem(this.text, this.x, this.y, this.width, this.height);

  factory PdfTextItem.fromJson(Map<String, dynamic> j) => PdfTextItem(
        (j['s'] as String).trim(),
        (j['x'] as num).toDouble(),
        (j['y'] as num).toDouble(),
        (j['w'] as num).toDouble(),
        (j['h'] as num).toDouble(),
      );

  final String text;
  final double x;
  final double y;
  final double width;
  final double height;

  double get right => x + width;

  @override
  String toString() => '"$text"@(${x.toStringAsFixed(1)},${y.toStringAsFixed(1)})';
}

class PdfPageText {
  const PdfPageText(this.number, this.items);

  factory PdfPageText.fromJson(Map<String, dynamic> j) => PdfPageText(
        (j['n'] as num).toInt(),
        [
          for (final it in (j['items'] as List))
            PdfTextItem.fromJson(it as Map<String, dynamic>),
        ].where((i) => i.text.isNotEmpty).toList(),
      );

  final int number;
  final List<PdfTextItem> items;
}

class PdfDocumentText {
  const PdfDocumentText(this.pages);

  factory PdfDocumentText.fromJsonString(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    return PdfDocumentText([
      for (final p in (m['pages'] as List)) PdfPageText.fromJson(p as Map<String, dynamic>),
    ]);
  }

  final List<PdfPageText> pages;
}
