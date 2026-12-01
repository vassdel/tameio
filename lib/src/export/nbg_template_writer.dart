import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../model/settings.dart';
import '../model/report.dart';
import '../util/format.dart';
import '../util/text.dart';
import 'payment_instructions.dart';
import 'xml_util.dart';

/// Fills NBG's official «PaymentsTemplateForPainCreation.xltx» (the input of
/// NBG's PainConv → ISO 20022 pain.001.001.09 converter) and returns it as
/// an .xlsx workbook or an .xltx template (ExportSettings.fileFormat). Text is written in its own language
/// (Greek stays Greek); PainConv transliterates on its own if needed.
///
/// The template is edited in place, so its data validations, dropdowns,
/// hidden «Params» sheet, styles and protection are preserved exactly.
/// Layout (per NBG user guide §3.2–3.3):
///   C1..C6  debtor name, client code, country, street, number, city
///   row 9+  A type, B date, C charges, D debtor IBAN, E purpose, F reference,
///           G end-to-end id, H amount, I currency, J creditor name,
///           K creditor country, P account type, Q creditor IBAN,
///           S remittance info
class NbgTemplateWriter {
  NbgTemplateWriter(this.templateBytes);

  final Uint8List templateBytes;

  static const firstPaymentRow = 9;
  static const sheetName = 'Payments';

  Uint8List build({
    required ExportSettings settings,
    required List<PaymentInstruction> payments,
  }) {
    final archive = ZipDecoder().decodeBytes(templateBytes);
    String read(String name) {
      final f = archive.findFile(name);
      if (f == null) throw StateError('Το πρότυπο ΕΤΕ δεν περιέχει $name');
      return utf8.decode(f.content);
    }

    final sheetPath = _sheetPath(read('xl/workbook.xml'), read('xl/_rels/workbook.xml.rels'));
    final sst = _SharedStrings(read('xl/sharedStrings.xml'));

    final cells = <int, Map<String, _Cell>>{};
    void put(int row, String col, _Cell c) => (cells[row] ??= {})[col] = c;
    _Cell text(String v) => _Cell.text(sst.indexOf(v));

    // Header (debtor).
    put(1, 'C', text(cleanText(settings.debtorName, maxLength: 70)));
    put(2, 'C', text(settings.nbgClientCode.trim().toUpperCase()));
    put(3, 'C', text(sst.countryEntry(settings.debtorCountry.substring(0, 2)) ?? settings.debtorCountry));
    put(4, 'C', text(cleanText(settings.debtorStreet, maxLength: 70)));
    put(5, 'C', text(cleanText(settings.debtorNumber, maxLength: 70)));
    put(6, 'C', text(cleanText(settings.debtorCity, maxLength: 70)));

    final debtorIban = settings.debtorIbanFor(TargetBank.nbg);
    for (var i = 0; i < payments.length; i++) {
      final p = payments[i];
      final r = firstPaymentRow + i;
      put(r, 'A', text(settings.paymentType));
      put(r, 'B', text(formatIsoDate(p.executionDate)));
      put(r, 'C', text(settings.chargeBearer));
      put(r, 'D', text(debtorIban));
      if (settings.purposeCode.isNotEmpty) put(r, 'E', text(settings.purposeCode));
      put(r, 'F', text(p.instructionId));
      put(r, 'G', text(p.endToEndId));
      put(r, 'H', _Cell.number(centsToDecimalString(p.amountCents)));
      put(r, 'I', text(p.currency));
      put(r, 'J', text(p.creditorName));
      put(r, 'K', text(sst.countryEntry(p.countryCode) ?? p.countryCode));
      put(r, 'P', text('IBAN'));
      put(r, 'Q', text(p.creditorIban));
      if (p.remittanceInfo.isNotEmpty) put(r, 'S', text(p.remittanceInfo));
    }

    // Workbook vs template differ only in the workbook part's content type.
    final contentTypes = read('[Content_Types].xml').replaceAll(
      RegExp(r'application/vnd\.openxmlformats-officedocument\.spreadsheetml\.(sheet|template)\.main\+xml'),
      settings.fileFormat.workbookContentType,
    );
    final replaced = <String, String>{
      sheetPath: _applyCells(read(sheetPath), cells),
      'xl/sharedStrings.xml': sst.toXml(),
      '[Content_Types].xml': contentTypes,
    };

    final out = Archive();
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final r = replaced[f.name];
      out.addFile(ArchiveFile.bytes(f.name, r != null ? utf8.encode(r) : f.content));
    }
    return ZipEncoder().encodeBytes(out);
  }

  /// Resolves the part name of the «Payments» sheet via workbook relationships.
  static String _sheetPath(String workbookXml, String relsXml) {
    final sheet = RegExp('<sheet [^>]*name="$sheetName"[^>]*r:id="([^"]+)"').firstMatch(workbookXml);
    if (sheet == null) throw StateError('Το πρότυπο ΕΤΕ δεν έχει φύλλο «$sheetName».');
    final rid = sheet.group(1)!;
    for (final m in RegExp(r'<Relationship [^>]*>').allMatches(relsXml)) {
      final tag = m.group(0)!;
      if (tag.contains('Id="$rid"')) {
        final target = RegExp(r'Target="([^"]+)"').firstMatch(tag)!.group(1)!;
        return target.startsWith('/') ? target.substring(1) : 'xl/$target';
      }
    }
    throw StateError('Δεν βρέθηκε το φύλλο «$sheetName» στο πρότυπο.');
  }

  static final _rowRe = RegExp(r'<row r="(\d+)"([^>]*?)(?:/>|>(.*?)</row>)', dotAll: true);
  static final _cellRe = RegExp(r'<c r="([A-Z]+)(\d+)"([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true);
  static final _styleRe = RegExp(r'\ss="(\d+)"');

  /// Writes [cells] (row → column → value) into the sheet XML, keeping each
  /// existing cell's style and inserting missing cells/rows in order.
  static String _applyCells(String xml, Map<int, Map<String, _Cell>> cells) {
    final start = xml.indexOf('<sheetData>');
    final end = xml.indexOf('</sheetData>');
    if (start < 0 || end < 0) throw StateError('Μη αναμενόμενη μορφή φύλλου στο πρότυπο ΕΤΕ.');
    final body = xml.substring(start + '<sheetData>'.length, end);

    final rows = <int, String>{};
    final rowAttrs = <int, String>{};
    final rowBodies = <int, String>{};
    for (final m in _rowRe.allMatches(body)) {
      final n = int.parse(m.group(1)!);
      rows[n] = m.group(0)!;
      rowAttrs[n] = m.group(2)!;
      rowBodies[n] = m.group(3) ?? '';
    }

    for (final entry in cells.entries) {
      final n = entry.key;
      final existing = <int, String>{}; // column index → cell xml
      final styles = <int, String?>{};
      for (final c in _cellRe.allMatches(rowBodies[n] ?? '')) {
        final col = _colIndex(c.group(1)!);
        existing[col] = c.group(0)!;
        styles[col] = _styleRe.firstMatch(c.group(3)!)?.group(1);
      }
      // Fallback style for brand-new cells: same column in the first payment row.
      for (final e in entry.value.entries) {
        final col = _colIndex(e.key);
        var style = styles[col];
        if (style == null && n >= firstPaymentRow) {
          final ref = _cellRe
              .allMatches(rowBodies[firstPaymentRow] ?? '')
              .where((c) => c.group(1) == e.key)
              .firstOrNull;
          style = ref == null ? null : _styleRe.firstMatch(ref.group(3)!)?.group(1);
        }
        existing[col] = e.value.toXml('${e.key}$n', style);
      }
      final ordered = existing.keys.toList()..sort();
      final attrs = rowAttrs[n] ?? '';
      rows[n] = '<row r="$n"$attrs>${ordered.map((k) => existing[k]).join()}</row>';
    }

    final ordered = rows.keys.toList()..sort();
    final newBody = ordered.map((k) => rows[k]).join();
    return '${xml.substring(0, start)}<sheetData>$newBody${xml.substring(end)}';
  }

  static int _colIndex(String letters) {
    var n = 0;
    for (final c in letters.codeUnits) {
      n = n * 26 + (c - 64);
    }
    return n - 1;
  }
}

class _Cell {
  _Cell.text(int sstIndex)
      : _value = '$sstIndex',
        _isText = true;
  const _Cell.number(String value)
      : _value = value,
        _isText = false;

  final String _value;
  final bool _isText;

  String toXml(String ref, String? style) {
    final s = style == null ? '' : ' s="$style"';
    return _isText ? '<c r="$ref"$s t="s"><v>$_value</v></c>' : '<c r="$ref"$s><v>$_value</v></c>';
  }
}

/// Read/append access to xl/sharedStrings.xml.
class _SharedStrings {
  _SharedStrings(this._xml) {
    final siRe = RegExp(r'<si>(.*?)</si>', dotAll: true);
    final tRe = RegExp(r'<t(?:\s[^>]*)?>(.*?)</t>', dotAll: true);
    for (final m in siRe.allMatches(_xml)) {
      final text = tRe.allMatches(m.group(1)!).map((t) => xmlUnescape(t.group(1)!)).join();
      _index.putIfAbsent(text, () => _existing);
      _all.add(text);
      _existing++;
    }
    _count = int.tryParse(RegExp(r'\scount="(\d+)"').firstMatch(_xml)?.group(1) ?? '') ?? _existing;
  }

  final String _xml;
  final Map<String, int> _index = {};
  final List<String> _all = [];
  final List<String> _added = [];
  int _existing = 0;
  int _count = 0;

  int indexOf(String s) {
    _count++;
    return _index.putIfAbsent(s, () {
      _added.add(s);
      _all.add(s);
      return _existing + _added.length - 1;
    });
  }

  /// Entry of the template's country list for an ISO code, e.g. «GR - GREECE».
  String? countryEntry(String isoCode) {
    final prefix = '${isoCode.toUpperCase()} - ';
    for (final s in _all) {
      if (s.startsWith(prefix)) return s;
    }
    return null;
  }

  String toXml() {
    final unique = _existing + _added.length;
    var xml = _xml
        .replaceFirst(RegExp(r'\scount="\d+"'), ' count="$_count"')
        .replaceFirst(RegExp(r'\suniqueCount="\d+"'), ' uniqueCount="$unique"');
    final add = _added.map((s) => '<si><t xml:space="preserve">${xmlEscape(s)}</t></si>').join();
    final close = xml.lastIndexOf('</sst>');
    xml = xml.substring(0, close) + add + xml.substring(close);
    return xml;
  }
}
