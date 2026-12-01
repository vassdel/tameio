import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../model/settings.dart';
import 'xml_util.dart';

/// A value to write into a template cell.
class CellValue {
  const CellValue._(this._kind, this._value);

  /// Text (goes to the shared-string table).
  const CellValue.text(String value) : this._(_Kind.text, value);

  /// Number, in invariant format ("1234.50").
  const CellValue.number(String value) : this._(_Kind.number, value);

  /// Keeps the cell's existing formula and stores [value] as its computed
  /// result, so readers that do not recalculate still see the right number.
  /// Without a formula in the template this is a plain number.
  const CellValue.formulaResult(String value) : this._(_Kind.formulaResult, value);

  final _Kind _kind;
  final String _value;
}

enum _Kind { text, number, formulaResult }

/// Edits an existing Excel workbook/template (OOXML package) in place:
/// fills cells while keeping each cell's style, clears sample rows, switches
/// between .xlsx/.xltx and selects the sheet that opens first. Everything
/// else in the package (validations, dropdowns, hidden sheets, protection,
/// formulas, custom XML) is copied byte for byte.
class OoxmlTemplate {
  OoxmlTemplate(Uint8List bytes, {required this.label}) : _archive = ZipDecoder().decodeBytes(bytes) {
    strings = SharedStrings(read('xl/sharedStrings.xml'));
  }

  /// Human name of the template, used in error messages (e.g. «ΕΤΕ»).
  final String label;
  final Archive _archive;
  final Map<String, String> _changed = {};
  late final SharedStrings strings;

  String read(String name) {
    final changed = _changed[name];
    if (changed != null) return changed;
    final f = _archive.findFile(name);
    if (f == null) throw StateError('Το πρότυπο $label δεν περιέχει $name.');
    return utf8.decode(f.content);
  }

  void _write(String name, String xml) => _changed[name] = xml;

  /// Sheet names in workbook order with their part paths.
  List<(String, String)> get sheets {
    final rels = read('xl/_rels/workbook.xml.rels');
    final out = <(String, String)>[];
    for (final m in RegExp(r'<sheet [^>]*>').allMatches(read('xl/workbook.xml'))) {
      final tag = m.group(0)!;
      final name = xmlUnescape(RegExp(r'name="([^"]*)"').firstMatch(tag)!.group(1)!);
      final rid = RegExp(r'r:id="([^"]+)"').firstMatch(tag)!.group(1)!;
      final rel = RegExp('<Relationship [^>]*\\bId="$rid"[^>]*>').firstMatch(rels)?.group(0);
      if (rel == null) continue;
      final target = RegExp(r'Target="([^"]+)"').firstMatch(rel)!.group(1)!;
      out.add((name, target.startsWith('/') ? target.substring(1) : 'xl/$target'));
    }
    return out;
  }

  String sheetPath(String name) {
    for (final (n, path) in sheets) {
      if (n == name) return path;
    }
    throw StateError('Το πρότυπο $label δεν έχει φύλλο «$name».');
  }

  static final _rowRe = RegExp(r'<row r="(\d+)"([^>]*?)(?:/>|>(.*?)</row>)', dotAll: true);
  static final _cellRe = RegExp(r'<c r="([A-Z]+)(\d+)"([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true);
  static final _styleRe = RegExp(r'\ss="(\d+)"');
  static final _formulaRe = RegExp(r'<f(?:\s[^>]*)?/>|<f(?:\s[^>]*)?>.*?</f>', dotAll: true);

  /// Writes [cells] (row → column letter → value) into the sheet, keeping
  /// each cell's style. Cells/rows missing from the template are created in
  /// order; new cells copy the style of the same column in [styleRow].
  void setCells(String path, Map<int, Map<String, CellValue>> cells, {int? styleRow}) {
    _editRows(path, (rows) {
      for (final entry in cells.entries) {
        final n = entry.key;
        final row = rows[n] ?? _Row(n, '', '');
        final existing = row.cells();
        final fallback = styleRow == null ? const <int, _CellXml>{} : (rows[styleRow]?.cells() ?? {});
        for (final e in entry.value.entries) {
          final col = colIndex(e.key);
          final old = existing[col];
          final style = old?.style ?? fallback[col]?.style;
          existing[col] = _CellXml('${e.key}$n', style, _render('${e.key}$n', style, e.value, old?.formula));
        }
        rows[n] = row.withCells(existing);
      }
    });
  }

  /// Empties every row from [fromRow] down (sample data in templates).
  /// Styles are kept; formulas are kept with an empty cached result.
  void clearRows(String path, {required int fromRow}) {
    _editRows(path, (rows) {
      for (final n in rows.keys.where((n) => n >= fromRow).toList()) {
        final row = rows[n]!;
        final cleared = {
          for (final e in row.cells().entries)
            e.key: _CellXml(
              e.value.ref,
              e.value.style,
              e.value.formula != null
                  ? '<c r="${e.value.ref}"${_s(e.value.style)} t="str">${e.value.formula}<v/></c>'
                  : '<c r="${e.value.ref}"${_s(e.value.style)}/>',
            ),
        };
        rows[n] = row.withCells(cleared);
      }
    });
  }

  /// .xlsx workbook or .xltx template: only the workbook content type differs.
  void setFileFormat(ExportFormat format) {
    _write(
      '[Content_Types].xml',
      read('[Content_Types].xml').replaceAll(
        RegExp(r'application/vnd\.openxmlformats-officedocument\.spreadsheetml\.(sheet|template)\.main\+xml'),
        format.workbookContentType,
      ),
    );
  }

  /// Makes [sheetName] the sheet that is shown when the file is opened.
  void activateSheet(String sheetName) {
    final all = sheets;
    final index = all.indexWhere((s) => s.$1 == sheetName);
    if (index < 0) throw StateError('Το πρότυπο $label δεν έχει φύλλο «$sheetName».');
    var wb = read('xl/workbook.xml');
    wb = wb.contains('activeTab="')
        ? wb.replaceFirst(RegExp(r'activeTab="\d+"'), 'activeTab="$index"')
        : wb.replaceFirst('<workbookView ', '<workbookView activeTab="$index" ');
    _write('xl/workbook.xml', wb);
    for (final (name, path) in all) {
      var xml = read(path).replaceAll(' tabSelected="1"', '');
      if (name == sheetName) xml = xml.replaceFirst('<sheetView ', '<sheetView tabSelected="1" ');
      if (xml != read(path)) _write(path, xml);
    }
  }

  /// Asks Excel to recalculate all formulas when the file is opened.
  void recalculateOnOpen() {
    final wb = read('xl/workbook.xml');
    if (wb.contains('fullCalcOnLoad=')) return;
    _write(
      'xl/workbook.xml',
      wb.contains('<calcPr')
          ? wb.replaceFirst('<calcPr', '<calcPr fullCalcOnLoad="1"')
          : wb.replaceFirst('</workbook>', '<calcPr fullCalcOnLoad="1"/></workbook>'),
    );
  }

  /// The edited package.
  Uint8List encode() {
    _write('xl/sharedStrings.xml', strings.toXml());
    final out = Archive();
    for (final f in _archive.files) {
      if (!f.isFile) continue;
      final changed = _changed[f.name];
      out.addFile(ArchiveFile.bytes(f.name, changed != null ? utf8.encode(changed) : f.content));
    }
    return ZipEncoder().encodeBytes(out);
  }

  // ---- internals ------------------------------------------------------------

  void _editRows(String path, void Function(Map<int, _Row> rows) edit) {
    final xml = read(path);
    final start = xml.indexOf('<sheetData');
    final open = xml.indexOf('>', start) + 1;
    final end = xml.indexOf('</sheetData>');
    final selfClosing = start >= 0 && xml.substring(start, open).endsWith('/>');
    if (start < 0 || (!selfClosing && end < 0)) {
      throw StateError('Μη αναμενόμενη μορφή φύλλου στο πρότυπο $label.');
    }
    final body = selfClosing ? '' : xml.substring(open, end);
    final rows = <int, _Row>{
      for (final m in _rowRe.allMatches(body))
        int.parse(m.group(1)!): _Row(int.parse(m.group(1)!), m.group(2)!, m.group(3) ?? ''),
    };
    edit(rows);
    final keys = rows.keys.toList()..sort();
    final newBody = keys.map((k) => rows[k]!.xml).join();
    final tail = selfClosing ? xml.substring(open) : xml.substring(end + '</sheetData>'.length);
    _write(path, '${xml.substring(0, start)}<sheetData>$newBody</sheetData>$tail');
  }

  String _render(String ref, String? style, CellValue v, String? formula) {
    final s = _s(style);
    switch (v._kind) {
      case _Kind.text:
        return '<c r="$ref"$s t="s"><v>${strings.indexOf(v._value)}</v></c>';
      case _Kind.number:
        return '<c r="$ref"$s><v>${v._value}</v></c>';
      case _Kind.formulaResult:
        return formula == null
            ? '<c r="$ref"$s><v>${v._value}</v></c>'
            : '<c r="$ref"$s>$formula<v>${v._value}</v></c>';
    }
  }

  static String _s(String? style) => style == null ? '' : ' s="$style"';

  static int colIndex(String letters) {
    var n = 0;
    for (final c in letters.codeUnits) {
      n = n * 26 + (c - 64);
    }
    return n - 1;
  }
}

class _Row {
  _Row(this.number, this.attrs, this.body) : xml = '<row r="$number"$attrs>$body</row>';

  final int number;
  final String attrs;
  final String body;
  final String xml;

  Map<int, _CellXml> cells() => {
        for (final c in OoxmlTemplate._cellRe.allMatches(body))
          OoxmlTemplate.colIndex(c.group(1)!): _CellXml(
            '${c.group(1)}${c.group(2)}',
            OoxmlTemplate._styleRe.firstMatch(c.group(3)!)?.group(1),
            c.group(0)!,
            formula: OoxmlTemplate._formulaRe.firstMatch(c.group(4) ?? '')?.group(0),
          ),
      };

  _Row withCells(Map<int, _CellXml> cells) {
    final keys = cells.keys.toList()..sort();
    return _Row(number, attrs, keys.map((k) => cells[k]!.xml).join());
  }
}

class _CellXml {
  const _CellXml(this.ref, this.style, this.xml, {this.formula});
  final String ref;
  final String? style;
  final String xml;
  final String? formula;
}

/// Read/append access to xl/sharedStrings.xml.
class SharedStrings {
  SharedStrings(this._xml) {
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

  /// First existing string that starts with [prefix] (e.g. «GR - »).
  String? firstStartingWith(String prefix) {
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
