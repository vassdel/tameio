import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tameio/src/export/exporter.dart';
import 'package:tameio/src/export/xml_util.dart';
import 'package:tameio/src/model/report.dart';
import 'package:tameio/src/model/settings.dart';
import 'package:tameio/src/parser/pdf_items.dart';
import 'package:tameio/src/parser/report_parser.dart';

import 'report_parser_test.dart' show fixturePath;

/// Tiny xlsx reader for assertions: sheet path → {"A1": "value"}.
Map<String, String> readSheet(Uint8List bytes, String sheetPath) {
  final a = ZipDecoder().decodeBytes(bytes);
  final sstXml = utf8.decode(a.findFile('xl/sharedStrings.xml')!.content);
  final sst = [
    for (final m in RegExp(r'<si>(.*?)</si>', dotAll: true).allMatches(sstXml))
      RegExp(r'<t(?:\s[^>]*)?>(.*?)</t>', dotAll: true)
          .allMatches(m.group(1)!)
          .map((t) => xmlUnescape(t.group(1)!))
          .join(),
  ];
  final sheet = utf8.decode(a.findFile(sheetPath)!.content);
  final out = <String, String>{};
  for (final m in RegExp(r'<c r="([A-Z]+\d+)"([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true).allMatches(sheet)) {
    final v = RegExp(r'<v>(.*?)</v>').firstMatch(m.group(3) ?? '')?.group(1);
    if (v == null) continue;
    out[m.group(1)!] = m.group(2)!.contains('t="s"') ? sst[int.parse(v)] : v;
  }
  return out;
}

void main() {
  // NBG's template is git-ignored (see assets/templates/README.md); without it
  // the NBG test is skipped and the other banks still run.
  final templateFile = File('assets/templates/nbg_payments_template.xltx');
  final template = templateFile.existsSync() ? templateFile.readAsBytesSync() : Uint8List(0);
  final noTemplate = templateFile.existsSync() ? false : 'NBG template not present';

  group('export', () {
    late ParsedReport report;
    late ExportSettings settings;
    final date = DateTime(2026, 12, 1);

    setUp(() {
      report = ReportParser().parse(PdfDocumentText.fromJsonString(File(fixturePath).readAsStringSync()));
      settings = ExportSettings(
        debtorName: 'ΕΠΕΝΔΥΤΙΚΗ ΑΕΠΕΥ',
        debtorStreet: 'ΣΤΑΔΙΟΥ',
        debtorNumber: '10',
        debtorCity: 'ΑΘΗΝΑ',
        debtorIbans: {
          TargetBank.nbg: 'GR16 0110 1250 0000 0001 2300 695',
          TargetBank.eurobank: '',
          TargetBank.alpha: '',
        },
      );
    });

    void dump(ExportFile f) {
      final dir = Platform.environment['TAMEIO_DUMP'];
      if (dir != null) File('$dir/${f.fileName}').writeAsBytesSync(f.bytes);
    }

    test('NBG: fills official template, keeps its structure', () {
      expect(settings.problemsFor(TargetBank.nbg), isEmpty);
      final f = Exporter(nbgTemplate: template).export(
        section: report.sectionFor(TargetBank.nbg)!,
        settings: settings,
        executionDate: date,
      );
      dump(f);
      expect(f.fileName, 'SEPA_ETHNIKI_20261201.xltx');
      expect(f.count, 7);
      expect(f.totalCents, 4179070);

      final zip = ZipDecoder().decodeBytes(f.bytes);
      final original = ZipDecoder().decodeBytes(template);
      expect(zip.files.map((e) => e.name).toSet(), original.files.map((e) => e.name).toSet());
      final ct = utf8.decode(zip.findFile('[Content_Types].xml')!.content);
      // Still an Excel template (.xltx), byte-identical content types.
      expect(ct, contains('spreadsheetml.template.main+xml'));
      expect(zip.findFile('[Content_Types].xml')!.content,
          original.findFile('[Content_Types].xml')!.content);
      // Params sheet / validations untouched.
      expect(zip.findFile('xl/worksheets/sheet2.xml')!.content,
          original.findFile('xl/worksheets/sheet2.xml')!.content);
      final sheetXml = utf8.decode(zip.findFile('xl/worksheets/sheet1.xml')!.content);
      expect(sheetXml, contains('<dataValidations count="19">'));
      expect(sheetXml, contains('<sheetProtection'));

      final c = readSheet(f.bytes, 'xl/worksheets/sheet1.xml');
      expect(c['A1'], 'Ονομασία Εντολέα'); // labels intact
      expect(c['C1'], 'ΕΠΕΝΔΥΤΙΚΗ ΑΕΠΕΥ'); // as typed, not transliterated
      expect(c['C2'], 'SFU');
      expect(c['C3'], 'GR - GREECE');
      expect(c['C4'], 'ΣΤΑΔΙΟΥ');
      expect(c['C5'], '10');
      expect(c['C6'], 'ΑΘΗΝΑ');
      expect(c['J7'], 'Επωνυμία Δικαιούχου');

      expect(c['A9'], 'ECR');
      expect(c['B9'], '2026-12-01');
      expect(c['C9'], 'SLEV');
      expect(c['D9'], 'GR1601101250000000012300695');
      expect(c['F9'], '20261201-791722-001');
      expect(c['G9'], '20261201-791722-001');
      expect(c['H9'], '2898.95');
      expect(c['I9'], 'EUR');
      expect(c['J9'], 'ΔΑΣΚΑΛΑΚΗΣ ΜΑΡΙΑ'); // name as in the report
      expect(c['K9'], 'GR - GREECE');
      expect(c['P9'], 'IBAN');
      expect(c['Q9'], 'GR9201179165991423603894448');
      expect(c['S9'], 'KATATHESI PELATI 791722');
      expect(c['J12'], 'ΚΕΜ-ΔΗΜΗΤΡΙΟΥ ΕΛΕΝΗ');
      expect(c['H12'], '29679.00');
      expect(c['J15'], 'ΑΓΓΕΛΟΠΟΥΛΟΣ ΑΙΚΑΤΕΡΙΝΗ');
      expect(c.containsKey('A16'), isFalse);

      // F (sender reference) must be unique per file (NBG rule).
      final refs = [for (var r = 9; r <= 15; r++) c['F$r']];
      expect(refs.toSet(), hasLength(7));
    }, skip: noTemplate);

    test('Eurobank: refused while «ΟΛΑ» lines are ticked with 0,00', () {
      expect(
        () => Exporter(nbgTemplate: template).export(
          section: report.sectionFor(TargetBank.eurobank)!,
          settings: settings,
          executionDate: date,
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('χωρίς ποσό'))),
      );
    });

    test('Eurobank: plain ISO 20022-mapped sheet, ΑΚ. and unticked «ΟΛΑ» skipped', () {
      final eurobank = report.sectionFor(TargetBank.eurobank)!;
      for (final r in eurobank.missingAmount) {
        r.includeOverride = false; // user unticks the 0,00 «ΟΛΑ» lines
      }
      final f = Exporter(nbgTemplate: template).export(
        section: eurobank,
        settings: settings,
        executionDate: date,
      );
      dump(f);
      expect(f.fileName, 'SEPA_EUROBANK_20261201.xltx');
      final ct = utf8.decode(ZipDecoder().decodeBytes(f.bytes).findFile('[Content_Types].xml')!.content);
      expect(ct, contains('spreadsheetml.template.main+xml'));
      final c = readSheet(f.bytes, 'xl/worksheets/sheet1.xml');
      expect(c['B1'], 'Επωνυμία Δικαιούχου (Cdtr/Nm)');
      expect(c['B2'], 'ΚΕΜ-ΡΗΓΑΣ ΠΑΝΑΓΙΩΤΗΣ');
      expect(c['C2'], 'GR7702623233211325072914289');
      expect(c['D2'], '20000.0');
      expect(c['B3'], 'ΟΙΚΟΝΟΜΟΥ ΑΙΚΑΤΕΡΙΝΗ');
      expect(c['D3'], '190000.0');
      expect(c.keys.where((k) => k.startsWith('A')).length, 8); // header + 7
      expect(c.values, isNot(contains('ΤΣΑΚΙΡΗΣ ΑΙΚΑΤΕΡΙΝΗ'))); // ΑΚ.
      expect(c.values, isNot(contains('ΧΡΙΣΤΟΔΟΥΛΟΥ ΑΘΑΝΑΣΙΟΣ'))); // «ΟΛΑ» unticked
      expect(c.values, isNot(contains('ΓΚΙΚΑΣ ΧΡΥΣΟΥΛΑ'))); // «ΟΛΑ» unticked
    });

    test('Alpha: one «ΟΛΑ» paid with a typed amount, the other unticked', () {
      final alpha = report.sectionFor(TargetBank.alpha)!;
      alpha.records.firstWhere((r) => r.nameGreek == 'ΒΛΑΧΟΣ ΘΕΟΔΩΡΟΣ').amountOverrideCents = 50000;
      alpha.records.firstWhere((r) => r.nameGreek == 'ΛΙΑΚΟΣ ΑΛΕΞΑΝΔΡΟΣ').includeOverride = false;
      final f = Exporter(nbgTemplate: template).export(
        section: alpha,
        settings: settings,
        executionDate: date,
      );
      dump(f);
      expect(f.count, 5);
      final c = readSheet(f.bytes, 'xl/worksheets/sheet1.xml');
      expect(c.values, contains('ΒΛΑΧΟΣ ΘΕΟΔΩΡΟΣ'));
      expect(c.values, isNot(contains('ΚΕΜ-ΠΑΥΛΙΔΗΣ ΘΕΟΔΩΡΟΣ'))); // ΑΚ.
      expect(c.values, isNot(contains('ΛΙΑΚΟΣ ΑΛΕΞΑΝΔΡΟΣ'))); // unticked
      expect(c.values, contains('500.0'));
    });

    test('XLSX option: same content, workbook instead of template', () {
      settings.fileFormat = ExportFormat.xlsx;
      final exporter = Exporter(nbgTemplate: template);

      final eurobank = report.sectionFor(TargetBank.eurobank)!;
      for (final r in eurobank.missingAmount) {
        r.includeOverride = false;
      }
      final g = exporter.export(section: eurobank, settings: settings, executionDate: date);
      expect(g.fileName, 'SEPA_EUROBANK_20261201.xlsx');
      expect(g.mimeType, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      final gct = utf8.decode(ZipDecoder().decodeBytes(g.bytes).findFile('[Content_Types].xml')!.content);
      expect(gct, contains('spreadsheetml.sheet.main+xml'));
      expect(gct, isNot(contains('template.main')));
      expect(readSheet(g.bytes, 'xl/worksheets/sheet1.xml')['B2'], 'ΚΕΜ-ΡΗΓΑΣ ΠΑΝΑΓΙΩΤΗΣ');

      if (templateFile.existsSync()) {
        final n = exporter.export(
          section: report.sectionFor(TargetBank.nbg)!,
          settings: settings,
          executionDate: date,
        );
        expect(n.fileName, 'SEPA_ETHNIKI_20261201.xlsx');
        final nct = utf8.decode(ZipDecoder().decodeBytes(n.bytes).findFile('[Content_Types].xml')!.content);
        expect(nct, contains('spreadsheetml.sheet.main+xml'));
        expect(nct, isNot(contains('template.main')));
        expect(readSheet(n.bytes, 'xl/worksheets/sheet1.xml')['J9'], 'ΔΑΣΚΑΛΑΚΗΣ ΜΑΡΙΑ');
      }
    });

    test('file format choice is remembered', () {
      expect(ExportSettings().fileFormat, ExportFormat.xltx);
      settings.fileFormat = ExportFormat.xlsx;
      expect(ExportSettings.decode(settings.encode()).fileFormat, ExportFormat.xlsx);
      expect(ExportSettings.decode('{"debtorName":"x"}').fileFormat, ExportFormat.xltx);
    });

    test('settings validation flags a non-NBG debtor IBAN', () {
      settings.debtorIbans[TargetBank.nbg] = 'GR7702623233211325072914289';
      expect(settings.problemsFor(TargetBank.nbg).join(), contains('011'));
    });
  });
}
