import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'xml_util.dart';

enum CellKind { text, amount, integer }

class XlsxColumn {
  const XlsxColumn(this.header, this.width, [this.kind = CellKind.text]);
  final String header;
  final double width;
  final CellKind kind;
}

/// Minimal, dependency-free single-sheet Excel writer (OOXML / ECMA-376).
/// [workbookContentType] makes it an .xlsx workbook or an .xltx template.
/// Strings go to the shared-string table (the most widely supported form);
/// amounts are numeric cells formatted #,##0.00.
Uint8List buildSimpleXlsx({
  required String sheetName,
  required List<XlsxColumn> columns,
  required List<List<Object?>> rows,
  required String workbookContentType,
}) {
  final strings = <String>[];
  final index = <String, int>{};
  int sst(String s) => index.putIfAbsent(s, () {
        strings.add(s);
        return strings.length - 1;
      });

  // Style ids (see styles.xml below): 0 default, 1 header, 2 amount, 3 text.
  String cell(int col, int row, Object? v, CellKind kind) {
    final ref = '${columnName(col)}$row';
    if (v == null || (v is String && v.isEmpty)) return '';
    if (kind == CellKind.amount && v is num) {
      return '<c r="$ref" s="2"><v>$v</v></c>';
    }
    if (kind == CellKind.integer && v is int) {
      return '<c r="$ref"><v>$v</v></c>';
    }
    return '<c r="$ref" s="3" t="s"><v>${sst(v.toString())}</v></c>';
  }

  final sheet = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
    ..write('<sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews>')
    ..write('<sheetFormatPr defaultRowHeight="15"/>')
    ..write('<cols>');
  for (var c = 0; c < columns.length; c++) {
    sheet.write('<col min="${c + 1}" max="${c + 1}" width="${columns[c].width}" customWidth="1"/>');
  }
  sheet
    ..write('</cols><sheetData>')
    ..write('<row r="1">');
  for (var c = 0; c < columns.length; c++) {
    sheet.write('<c r="${columnName(c)}1" s="1" t="s"><v>${sst(columns[c].header)}</v></c>');
  }
  sheet.write('</row>');
  var r = 2;
  for (final row in rows) {
    sheet.write('<row r="$r">');
    for (var c = 0; c < columns.length && c < row.length; c++) {
      sheet.write(cell(c, r, row[c], columns[c].kind));
    }
    sheet.write('</row>');
    r++;
  }
  final lastCol = columnName(columns.length - 1);
  sheet
    ..write('</sheetData>')
    ..write('<autoFilter ref="A1:$lastCol${rows.length + 1}"/>')
    ..write('<pageMargins left="0.5" right="0.5" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>')
    ..write('<pageSetup paperSize="9" orientation="landscape"/>')
    ..write('</worksheet>');

  final sstXml = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'count="${strings.length}" uniqueCount="${strings.length}">');
  for (final s in strings) {
    sstXml.write('<si><t xml:space="preserve">${xmlEscape(s)}</t></si>');
  }
  sstXml.write('</sst>');

  final safeSheetName = xmlEscape(sheetName.replaceAll(RegExp(r'[\[\]\*\?/\\:]'), ' '));
  final files = <String, String>{
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$workbookContentType"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>'
        '</Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="$safeSheetName" sheetId="1" r:id="rId1"/></sheets>'
        '<definedNames><definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">'
        "'$safeSheetName'!\$A\$1:\$$lastCol\$${rows.length + 1}</definedName></definedNames>"
        '</workbook>',
    'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>'
        '</Relationships>',
    'xl/styles.xml': _styles,
    'xl/worksheets/sheet1.xml': sheet.toString(),
    'xl/sharedStrings.xml': sstXml.toString(),
  };

  final archive = Archive();
  for (final e in files.entries) {
    archive.addFile(ArchiveFile.bytes(e.key, utf8.encode(e.value)));
  }
  return ZipEncoder().encodeBytes(archive);
}

const _styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<fonts count="2">'
    '<font><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
    '</fonts>'
    '<fills count="3">'
    '<fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFDDE5F0"/><bgColor indexed="64"/></patternFill></fill>'
    '</fills>'
    '<borders count="2">'
    '<border><left/><right/><top/><bottom/><diagonal/></border>'
    '<border><left/><right/><top/><bottom style="thin"><color auto="1"/></bottom><diagonal/></border>'
    '</borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="4">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="49" fontId="1" fillId="2" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>'
    '<xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';
