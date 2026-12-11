import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tameio/src/export/alpha_xml_writer.dart';
import 'package:tameio/src/export/exporter.dart';
import 'package:tameio/src/export/xml_util.dart';
import 'package:tameio/src/model/report.dart';
import 'package:tameio/src/model/settings.dart';
import 'package:tameio/src/util/format.dart' show centsToDecimalString;

import 'report_parser_test.dart' show parseFixture;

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
  // The banks' templates are git-ignored (see assets/templates/README.md);
  // tests that need a missing template are skipped, the others still run.
  final templates = <TargetBank, Uint8List>{
    for (final e in Exporter.templateAssets.entries)
      if (File(e.value).existsSync()) e.key: File(e.value).readAsBytesSync(),
  };
  final noTemplate = templates.containsKey(TargetBank.nbg) ? false : 'NBG template not present';
  final noAlphaTemplate =
      templates.containsKey(TargetBank.alpha) ? false : 'Alpha template not present';

  group('export', () {
    late Map<TargetBank, BankSection> sections;
    late ExportSettings settings;
    final date = DateTime(2026, 12, 3);

    setUp(() {
      sections = {for (final b in TargetBank.values) b: parseFixture(b).sectionFor(b)!};
      settings = ExportSettings(
        debtorName: 'ΕΠΕΝΔΥΤΙΚΗ ΑΕΠΕΥ',
        debtorStreet: 'ΣΤΑΔΙΟΥ',
        debtorNumber: '10',
        debtorCity: 'ΑΘΗΝΑ',
        debtorIbans: {
          TargetBank.nbg: 'GR16 0110 1250 0000 0001 2300 695',
          TargetBank.eurobank: '',
          TargetBank.alpha: 'GR1701401230012300200000011',
        },
      );
    });

    void dump(ExportFile f) {
      final dir = Platform.environment['TAMEIO_DUMP'];
      if (dir != null) File('$dir/${f.fileName}').writeAsBytesSync(f.bytes);
    }

    test('NBG: fills official template, keeps its structure', () {
      expect(settings.problemsFor(TargetBank.nbg), isEmpty);
      final f = Exporter(templates: templates).export(
        section: sections[TargetBank.nbg]!,
        settings: settings,
        executionDate: date,
      );
      dump(f);
      // ΕΤΕ is always an .xlsx workbook, even with XLTX chosen (the default).
      expect(settings.fileFormat, ExportFormat.xltx);
      expect(f.fileName, 'SEPA_ETHNIKI_20261203.xlsx');
      expect(f.mimeType, ExportFormat.xlsx.mimeType);
      expect(f.count, 5);
      expect(f.totalCents, 2837283);

      final zip = ZipDecoder().decodeBytes(f.bytes);
      final original = ZipDecoder().decodeBytes(templates[TargetBank.nbg]!);
      expect(zip.files.map((e) => e.name).toSet(), original.files.map((e) => e.name).toSet());
      final ct = utf8.decode(zip.findFile('[Content_Types].xml')!.content);
      expect(ct, contains('spreadsheetml.sheet.main+xml'));
      expect(ct, isNot(contains('template.main')));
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
      expect(c['B9'], '2026-12-03');
      expect(c['C9'], 'SLEV');
      expect(c['D9'], 'GR1601101250000000012300695');
      expect(c['F9'], '20261203-300101-001');
      expect(c['G9'], '20261203-300101-001');
      expect(c['H9'], '25547.70');
      expect(c['I9'], 'EUR');
      expect(c['J9'], 'ΑΝΑΓΝΩΣΤΟΥ ΝΙΚΟΛΑΟΣ'); // name as in the report
      expect(c['K9'], 'GR - GREECE');
      expect(c['P9'], 'IBAN');
      expect(c['Q9'], 'GR4501101000001234567890123');
      expect(c['S9'], 'KATATHESI PELATI 300101');
      expect(c['J12'], 'ΚΕΜ-ΔΡΟΣΟΣ ΕΥΑΓΓΕΛΟΣ');
      expect(c['H12'], '175.73');
      expect(c['J13'], 'ΚΕΜ-ΣΑΡΡΗΣ ΕΛΕΝΗ ΜΑΡΙΑ');
      expect(c['Q13'], 'GR0301101280001234568280247');
      expect(c.containsKey('A14'), isFalse);

      // F (sender reference) must be unique per file (NBG rule).
      final refs = [for (var r = 9; r <= 13; r++) c['F$r']];
      expect(refs.toSet(), hasLength(5));
    }, skip: noTemplate);

    test('a ticked line with 0,00 blocks the export until it has an amount or is unticked', () {
      final eurobank = sections[TargetBank.eurobank]!;
      final zero = PaymentRecord(
        id: 99,
        page: 1,
        bankHeading: eurobank.heading,
        paymentDate: date,
        branch: '1',
        clientCode: '900900',
        nameGreek: 'ΓΚΙΚΑΣ ΧΡΥΣΟΥΛΑ',
        iban: eurobank.records.first.iban,
        reportAmountCents: 0,
        rawLine: '',
      );
      eurobank.records.add(zero);
      Object export() => Exporter(templates: templates).export(
            section: eurobank,
            settings: settings,
            executionDate: date,
          );
      expect(
        export,
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('χωρίς ποσό'))),
      );
      zero.amountOverrideCents = 12345;
      expect((export() as ExportFile).count, 4);
      zero.amountOverrideCents = null;
      zero.includeOverride = false;
      expect((export() as ExportFile).count, 3);
    });

    test('Eurobank: plain ISO 20022-mapped sheet, unticked lines skipped', () {
      final eurobank = sections[TargetBank.eurobank]!;
      eurobank.records.last.includeOverride = false;
      final f = Exporter(templates: templates).export(
        section: eurobank,
        settings: settings,
        executionDate: date,
      );
      dump(f);
      expect(f.fileName, 'SEPA_EUROBANK_20261203.xltx');
      expect(f.count, 2);
      expect(f.totalCents, 21000000);
      final ct = utf8.decode(ZipDecoder().decodeBytes(f.bytes).findFile('[Content_Types].xml')!.content);
      expect(ct, contains('spreadsheetml.template.main+xml'));
      final c = readSheet(f.bytes, 'xl/worksheets/sheet1.xml');
      expect(c['B1'], 'Επωνυμία Δικαιούχου (Cdtr/Nm)');
      expect(c['B2'], 'ΚΕΜ-ΡΗΓΑΣ ΠΑΝΑΓΙΩΤΗΣ');
      expect(c['C2'], 'GR3202602000000009876543210');
      expect(c['D2'], '20000.0');
      expect(c['B3'], 'ΟΙΚΟΝΟΜΟΥ ΑΙΚΑΤΕΡΙΝΗ');
      expect(c['D3'], '190000.0');
      expect(c.keys.where((k) => k.startsWith('A')).length, 3); // header + 2
      expect(c.values, isNot(contains('ΞΕΝΑΚΗΣ ΣΟΦΙΑ'))); // unticked
    });

    test('Alpha: fills sheet C1 of the Alpha workbook, clears all sample rows', () {
      expect(settings.problemsFor(TargetBank.alpha), isEmpty);
      final alpha = sections[TargetBank.alpha]!;
      alpha.records.firstWhere((r) => r.nameGreek == 'ΛΙΑΚΟΣ ΑΛΕΞΑΝΔΡΟΣ').includeOverride = false;
      final f = Exporter(templates: templates).export(
        section: alpha,
        settings: settings,
        executionDate: date,
      );
      dump(f);
      expect(f.fileName, 'SEPA_ALPHA_20261203.xltx');
      expect(f.count, 3);

      final zip = ZipDecoder().decodeBytes(f.bytes);
      final original = ZipDecoder().decodeBytes(templates[TargetBank.alpha]!);
      expect(zip.files.map((e) => e.name).toSet(), original.files.map((e) => e.name).toSet());
      final wb = utf8.decode(zip.findFile('xl/workbook.xml')!.content);
      expect(wb, contains('activeTab="0"')); // opens on C1
      expect(wb, contains('fullCalcOnLoad="1"'));

      // C1 = xl/worksheets/sheet1.xml; headers untouched, data from row 5.
      final c = readSheet(f.bytes, 'xl/worksheets/sheet1.xml');
      expect(c['H4'], 'Λογαριασμός Πίστωσης');
      expect(c['A5'], '1');
      expect(c['B5'], 'GR1701401230012300200000011');
      expect(c['C5'], 'EUR');
      expect(c['D5'], 'ΕΠΕΝΔΥΤΙΚΗ ΑΕΠΕΥ');
      expect(c['E5'], 'FALSE');
      expect(c['F5'], '20261203-755421-001'); // our reference, ≤20
      expect(c['G5'], '46359'); // 03/12/2026 as an Excel date
      expect(c['H5'], 'GR1601402000000009876543210');
      expect(c['I5'], '500.00');
      expect(c['J5'], 'EUR');
      expect(c.containsKey('K5'), isFalse); // Alpha's own reference: bank fills it
      expect(c['L5'], 'KATATHESI PELATI'); // ≤20, cut at a word
      expect(c['M5'], 'KATATHESI PELATI 755421');
      expect(c['N5'], 'SHA');
      expect(c['P5'], 'NORM');
      expect(c['Q5'], 'ΒΛΑΧΟΣ ΘΕΟΔΩΡΟΣ');
      expect(c['A7'], '3');
      expect(c.values, isNot(contains('ΛΙΑΚΟΣ ΑΛΕΞΑΝΔΡΟΣ'))); // unticked
      final sheet1 = utf8.decode(zip.findFile('xl/worksheets/sheet1.xml')!.content);
      expect(sheet1, contains(r'<f>IF(H5="","",ROWS($A$5:A5))</f><v>1</v>')); // formula kept

      int row(String ref) => int.parse(RegExp(r'\d+').firstMatch(ref)!.group(0)!);
      // Nothing left from the template's sample payments, on any sheet.
      expect(c.keys.where((k) => row(k) >= 8), isEmpty);
      for (final n in [2, 3, 4, 5]) {
        final other = readSheet(f.bytes, 'xl/worksheets/sheet$n.xml');
        expect(other.keys.where((k) => row(k) >= 5), isEmpty, reason: 'sheet$n');
        expect(other.keys.where((k) => row(k) == 4), isNotEmpty, reason: 'sheet$n headers');
      }
    }, skip: noAlphaTemplate);

    test('Alpha without its template: clear error', () {
      expect(
        () => Exporter(templates: const {}).export(
          section: sections[TargetBank.alpha]!,
          settings: settings,
          executionDate: date,
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('alpha_payments_template'))),
      );
    });

    group('Alpha SEPA XML (pain.001.001.03)', () {
      final createdAt = DateTime(2026, 12, 3, 11, 17, 6, 345);

      ExportFile xml() => Exporter().export(
            section: sections[TargetBank.alpha]!,
            settings: settings,
            executionDate: date,
            alphaXml: true,
            createdAt: createdAt,
          );

      // The reason must fit in 20 characters (the default text does not).
      setUp(() => settings.remittanceTemplate = 'ΠΕΙΡΑΙΩΣ ΑΕΠΕΥ{XAA}');

      String tag(String xml, String name) => RegExp('<$name>(.*?)</$name>', dotAll: true).firstMatch(xml)!.group(1)!;

      test('follows the bank specification, needs no template', () {
        final alpha = sections[TargetBank.alpha]!;
        alpha.records.firstWhere((r) => r.nameGreek == 'ΛΙΑΚΟΣ ΑΛΕΞΑΝΔΡΟΣ').includeOverride = false;
        alpha.records.first.beneficiaryName = 'ΒΛΑΧΟΣ-ΘΕΟΔΩΡΟΣ & "ΥΙΟΙ" <ΟΕ>';
        final f = xml();
        dump(f);
        expect(f.fileName, 'SEPA_ALPHA_20261203.xml');
        expect(f.mimeType, 'application/xml');
        expect(f.count, 3);

        final x = utf8.decode(f.bytes);
        expect(x, startsWith('<?xml version="1.0" encoding="UTF-8"?>\n'
            '<Document xmlns="urn:iso:std:iso:20022:tech:xsd:pain.001.001.03">\n<CstmrCdtTrfInitn>'));
        // AWB + YYYYMMDDhhmmsssss + last 15 digits of the debit IBAN.
        expect(tag(x, 'MsgId'), 'AWB20261203111706345012300200000011');
        expect(tag(x, 'MsgId'), hasLength(35));
        expect(tag(x, 'CreDtTm'), '2026-12-03T11:17:06.345');
        expect(tag(x, 'NbOfTxs'), '3');
        expect(tag(x, 'CtrlSum'), centsToDecimalString(f.totalCents));
        expect(tag(x, 'InitgPty'), '<Id><OrgId><Othr><Id>AWB</Id><Issr>Alpha</Issr></Othr></OrgId></Id>');
        expect('<PmtInf>'.allMatches(x), hasLength(1));
        expect(tag(x, 'PmtInfId'), 'AWBGR1701401230012300200000011');
        expect(tag(x, 'PmtMtd'), 'TRF');
        expect(tag(x, 'ReqdExctnDt'), '2026-12-03');
        expect(
          tag(x, 'Dbtr'),
          '<Nm>NOTPROVIDED</Nm><Id><OrgId><Othr><Id>NOTPROVIDED</Id>'
          '<Issr>PLIROMES 03 12 2026</Issr></Othr></OrgId></Id>',
        );
        expect(tag(x, 'DbtrAcct'), '<Id><IBAN>GR1701401230012300200000011</IBAN></Id>');
        expect(tag(x, 'DbtrAgt'), '<FinInstnId><BIC>CRBAGRAAXXX</BIC></FinInstnId>');

        expect('<CdtTrfTxInf>'.allMatches(x), hasLength(3));
        final first = tag(x, 'CdtTrfTxInf');
        expect(tag(first, 'EndToEndId'), '20261203755421001');
        expect(first, contains('<InstdAmt Ccy="EUR">500.00</InstdAmt>'));
        expect(tag(first, 'Nm'), 'ΒΛΑΧΟΣ ΘΕΟΔΩΡΟΣ ΥΙΟΙ ΟΕ'); // only the allowed characters
        expect(tag(first, 'CdtrAcct'), '<Id><IBAN>GR1601402000000009876543210</IBAN></Id>');
        expect(tag(first, 'Purp'), '<Cd>GDSV</Cd>');
        // Only the credit reason (1–20); the message (21–140) stays empty.
        expect(tag(first, 'Ustrd'), 'ΠΕΙΡΑΙΩΣ ΑΕΠΕΥ755421');
        expect(x, isNot(contains('ΛΙΑΚΟΣ'))); // unticked
        expect(x, isNot(contains('&')));
        // Web Banking refuses any symbol in a text, «/» included.
        for (final t in ['Issr', 'EndToEndId', 'Nm', 'Ustrd']) {
          for (final m in RegExp('<$t>(.*?)</$t>').allMatches(x)) {
            expect(m.group(1), matches(RegExp(r'^[A-Za-z0-9 \u0370-\u03FF]+$')), reason: t);
          }
        }
      });

      test('texts keep only the characters the bank accepts', () {
        expect(alphaXmlText('ΆΡΗΣ `Ο` ΜΈΓΑΣ-ά & <b> "x" @ 1+1 (α/β), κ.λπ. O\'NEIL'),
            'ΑΡΗΣ Ο ΜΈΓΑΣ ά b x 1 1 α β κ λπ O NEIL');
        expect(alphaXmlText('é ñ – € _ ; : ? ! * # % = [ ] { } \\ | ~ ^'), '');
      });

      test('purpose: SUPP is kept, anything else is GDSV', () {
        settings.purposeCode = 'SUPP';
        expect(utf8.decode(xml().bytes), contains('<Purp><Cd>SUPP</Cd></Purp>'));
        settings.purposeCode = 'DIVD';
        expect(utf8.decode(xml().bytes), contains('<Purp><Cd>GDSV</Cd></Purp>'));
      });

      test('a reason over 20 characters stops the export instead of being cut', () {
        settings.remittanceTemplate = 'ΠΕΙΡΑΙΩΣ ΑΕΠΕΥ {XAA}'; // 21 with a 6-digit code
        expect(
          xml,
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', contains('«ΠΕΙΡΑΙΩΣ ΑΕΠΕΥ 755421» έχει 21'))),
        );
        settings.remittanceTemplate = 'ΚΑΤΑΘΕΣΗ {XAA}';
        expect(utf8.decode(xml().bytes), contains('<Ustrd>ΚΑΤΑΘΕΣΗ 755421</Ustrd>'));
      });

      test('the date field is the creation date, moved off a weekend', () {
        final f = Exporter().export(
          section: sections[TargetBank.alpha]!,
          settings: settings,
          executionDate: DateTime(2026, 12, 10),
          alphaXml: true,
          createdAt: DateTime(2026, 12, 5, 9), // Saturday
        );
        expect(f.fileName, 'SEPA_ALPHA_20261210.xml');
        expect(utf8.decode(f.bytes), contains('<ReqdExctnDt>2026-12-07</ReqdExctnDt>'));
      });

      test('a beneficiary at another bank blocks the XML, not the Excel', () {
        final alpha = sections[TargetBank.alpha]!;
        final other = PaymentRecord(
          id: 98,
          page: 1,
          bankHeading: alpha.heading,
          paymentDate: date,
          branch: '1',
          clientCode: '900901',
          nameGreek: 'ΓΚΙΚΑΣ ΧΡΥΣΟΥΛΑ',
          iban: sections[TargetBank.eurobank]!.records.first.iban,
          reportAmountCents: 1000,
          rawLine: '',
        );
        alpha.records.add(other);
        expect(AlphaXmlWriter.problemsFor(alpha).single, contains('ΓΚΙΚΑΣ ΧΡΥΣΟΥΛΑ'));
        expect(xml, throwsA(isA<StateError>().having((e) => e.message, 'message', contains('μόνο λογαριασμούς'))));
        other.includeOverride = false;
        expect(AlphaXmlWriter.problemsFor(alpha), isEmpty);
        expect(xml().count, 4);
      });

      test('more than 999 payments are refused; XML is for Alpha only', () {
        final alpha = sections[TargetBank.alpha]!;
        final r = alpha.records.first;
        for (var i = 0; i < 1000; i++) {
          alpha.records.add(PaymentRecord(
            id: 1000 + i,
            page: 1,
            bankHeading: alpha.heading,
            paymentDate: date,
            branch: '1',
            clientCode: '${800000 + i}',
            nameGreek: r.nameGreek,
            iban: r.iban,
            reportAmountCents: 100 + i,
            rawLine: '',
          ));
        }
        expect(AlphaXmlWriter.problemsFor(alpha).single, contains('999'));
        expect(
          () => Exporter().export(
            section: sections[TargetBank.eurobank]!,
            settings: settings,
            executionDate: date,
            alphaXml: true,
          ),
          throwsArgumentError,
        );
      });
    });

    test('XLSX option: same content, workbook instead of template', () {
      settings.fileFormat = ExportFormat.xlsx;
      final exporter = Exporter(templates: templates);

      final g = exporter.export(section: sections[TargetBank.eurobank]!, settings: settings, executionDate: date);
      expect(g.fileName, 'SEPA_EUROBANK_20261203.xlsx');
      expect(g.mimeType, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      final gct = utf8.decode(ZipDecoder().decodeBytes(g.bytes).findFile('[Content_Types].xml')!.content);
      expect(gct, contains('spreadsheetml.sheet.main+xml'));
      expect(gct, isNot(contains('template.main')));
      expect(readSheet(g.bytes, 'xl/worksheets/sheet1.xml')['B2'], 'ΚΕΜ-ΡΗΓΑΣ ΠΑΝΑΓΙΩΤΗΣ');

      if (templates.containsKey(TargetBank.nbg)) {
        final n = exporter.export(
          section: sections[TargetBank.nbg]!,
          settings: settings,
          executionDate: date,
        );
        expect(n.fileName, 'SEPA_ETHNIKI_20261203.xlsx');
        final nct = utf8.decode(ZipDecoder().decodeBytes(n.bytes).findFile('[Content_Types].xml')!.content);
        expect(nct, contains('spreadsheetml.sheet.main+xml'));
        expect(nct, isNot(contains('template.main')));
        expect(readSheet(n.bytes, 'xl/worksheets/sheet1.xml')['J9'], 'ΑΝΑΓΝΩΣΤΟΥ ΝΙΚΟΛΑΟΣ');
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
