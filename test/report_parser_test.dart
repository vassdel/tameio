import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tameio/src/model/report.dart';
import 'package:tameio/src/parser/pdf_items.dart';
import 'package:tameio/src/parser/report_parser.dart';

/// Payment lists (one per bank) in the shape of web/pdf_extract.mjs' output.
/// «nbg» is a real list of 03/12/2026 (one item per text run, positions from
/// the PDF itself) with names, IBANs, client codes and the account in the
/// heading replaced by fake values; amounts and totals are unchanged.
/// «eurobank» and «alpha» are the same layout with invented headings and
/// data: no real list of those banks was available when they were written.
String fixturePath(TargetBank bank) => 'test/fixtures/sample_payment_list_${bank.name}_items.json';

ParsedReport parseFixture(TargetBank bank) =>
    ReportParser().parse(PdfDocumentText.fromJsonString(File(fixturePath(bank)).readAsStringSync()));

void main() {
  group('ReportParser on payment list (ΧΑΑ · ΥΠΟΚ. · ΟΝΟΜΑΤΟΠΩΝΥΜΟ · ΛΟΓΑΡΙΑΣΜΟΣ · ΠΛΗΡΩΜΗ)', () {
    final listFixture = fixturePath(TargetBank.nbg);
    late PdfDocumentText doc;
    late ParsedReport report;

    setUpAll(() {
      doc = PdfDocumentText.fromJsonString(File(listFixture).readAsStringSync());
      report = ReportParser().parse(doc);
    });

    test('reads the group header: payment date and bank', () {
      expect(report.paymentDateFrom, DateTime(2026, 12, 3));
      expect(report.paymentDateTo, DateTime(2026, 12, 3));
      // The heading is printed with a Latin «E»: it must still map to ΕΤΕ.
      expect(report.sections.single.heading, 'EΘΝΙΚΗ 12345678 ΣΤΑΔΙΟΥ 38');
      expect(report.sections.single.bank, TargetBank.nbg);
      expect(report.skippedSections, isEmpty);
    });

    test('reads every line and reconciles with «ΣΥΝΟΛΟ»', () {
      final nbg = report.sectionFor(TargetBank.nbg)!;
      expect(nbg.records.map((r) => r.reportAmountCents), [2554770, 136440, 120000, 17573, 8500]);
      expect(nbg.reportedTotalCents, 2837283);
      expect(nbg.reconciles, isTrue);
      expect(report.warnings, isEmpty);

      final first = nbg.records.first;
      expect(first.clientCode, '300101');
      expect(first.branch, '120');
      expect(first.nameGreek, 'ΑΝΑΓΝΩΣΤΟΥ ΝΙΚΟΛΑΟΣ');
      expect(first.iban, 'GR4501101000001234567890123');
      expect(first.paymentDate, DateTime(2026, 12, 3));
      // One-digit branch, and an IBAN printed with a trailing space.
      expect(nbg.records.last.branch, '1');
      expect(nbg.records.last.nameGreek, 'ΚΕΜ-ΣΑΡΡΗΣ ΕΛΕΝΗ ΜΑΡΙΑ');
      expect(nbg.records.last.iban, 'GR0301101280001234568280247');
    });

    test('every line is a payment with a valid ΕΤΕ IBAN', () {
      final nbg = report.sectionFor(TargetBank.nbg)!;
      for (final r in nbg.records) {
        expect(r.ibanValid, isTrue, reason: r.rawLine);
        expect(r.included, isTrue);
        expect(r.notes, isEmpty, reason: r.rawLine);
      }
      expect(nbg.included, hasLength(5));
      expect(nbg.missingAmount, isEmpty);
      expect(nbg.includedTotalCents, 2837283);
    });

    // pdf.js may hand over a line as one item or as several: same result.
    test('does not depend on how a line is cut into items', () {
      PdfDocumentText regroup(List<PdfTextItem> Function(List<PdfTextItem> line) f) {
        final page = doc.pages.single;
        final lines = <List<PdfTextItem>>[];
        for (final i in [...page.items]..sort((a, b) => a.y.compareTo(b.y))) {
          if (lines.isNotEmpty && i.y - lines.last.first.y <= ReportParser.lineTolerance) {
            lines.last.add(i);
          } else {
            lines.add([i]);
          }
        }
        return PdfDocumentText([
          PdfPageText(1, [for (final l in lines) ...f(l..sort((a, b) => a.x.compareTo(b.x)))]),
        ]);
      }

      final merged = regroup((l) => [
            PdfTextItem(l.map((i) => i.text).join('   '), l.first.x, l.first.y, l.last.right - l.first.x, l.first.height),
          ]);
      final words = regroup((l) => [
            for (final i in l)
              for (final (n, w) in i.text.split(' ').indexed) PdfTextItem(w, i.x + n * 0.01, i.y, 1, i.height),
          ]);
      for (final variant in [merged, words]) {
        final r = ReportParser().parse(variant);
        expect(r.warnings, isEmpty);
        expect(r.sections.single.bank, TargetBank.nbg);
        expect(r.sections.single.reconciles, isTrue);
        expect(
          r.sections.single.records.map((x) => '${x.clientCode}|${x.branch}|${x.nameGreek}|${x.iban}|${x.reportAmountCents}'),
          report.sections.single.records
              .map((x) => '${x.clientCode}|${x.branch}|${x.nameGreek}|${x.iban}|${x.reportAmountCents}'),
        );
      }
    });

    test('a line that cannot be read is reported and breaks the reconciliation', () {
      final page = doc.pages.single;
      final broken = PdfDocumentText([
        PdfPageText(1, [
          for (final i in page.items)
            i.text == '175,73' ? PdfTextItem('175.73', i.x, i.y, i.width, i.height) : i,
        ]),
      ]);
      final r = ReportParser().parse(broken);
      expect(r.sections.single.records, hasLength(4));
      expect(r.sections.single.reconciles, isFalse);
      expect(r.warnings, hasLength(2));
      expect(r.warnings.first, contains('ΚΕΜ-ΔΡΟΣΟΣ ΕΥΑΓΓΕΛΟΣ'));
    });

    test('a line without a valid IBAN is kept but blocked', () {
      final page = doc.pages.single;
      final noIban = PdfDocumentText([
        PdfPageText(1, [
          for (final i in page.items)
            i.text == 'GR8301101070001234567987654' ? PdfTextItem('123-456', i.x, i.y, i.width, i.height) : i,
        ]),
      ]);
      final s = ReportParser().parse(noIban).sections.single;
      expect(s.records, hasLength(5));
      expect(s.reconciles, isTrue);
      expect(s.records[1].ibanValid, isFalse);
      expect(s.records[1].included, isFalse);
      expect(s.included, hasLength(4));
    });

    test('two groups of the same bank are flagged', () {
      final page = doc.pages.single;
      final two = PdfDocumentText([
        page,
        PdfPageText(2, [
          for (final i in page.items)
            PdfTextItem(i.text.replaceAll('12345678', '87654321'), i.x, i.y, i.width, i.height),
        ]),
      ]);
      final r = ReportParser().parse(two);
      expect(r.sections, hasLength(2));
      expect(r.sections.every((s) => s.reconciles == true), isTrue);
      expect(r.warnings.single, contains('Εξάγεται μόνο η πρώτη'));
    });

    test('one list per bank: each maps to its own bank and reconciles', () {
      for (final (bank, count, total) in [
        (TargetBank.eurobank, 3, 21026400),
        (TargetBank.alpha, 4, 1494467),
      ]) {
        final r = parseFixture(bank);
        expect(r.warnings, isEmpty, reason: bank.name);
        expect(r.sections.single.bank, bank);
        expect(r.sections.single.records, hasLength(count));
        expect(r.sections.single.reportedTotalCents, total);
        expect(r.sections.single.reconciles, isTrue);
        expect(r.sections.single.records.every((x) => x.ibanValid && x.notes.isEmpty), isTrue);
      }
    });

    test('an IBAN printed with spaces inside is read without them', () {
      final json = File(listFixture)
          .readAsStringSync()
          .replaceFirst('GR4501101000001234567890123', 'GR4501101 00000123 4567890123');
      expect(json, contains('GR4501101 00000123 4567890123'));
      final r = ReportParser().parse(PdfDocumentText.fromJsonString(json));
      final first = r.sections.single.records.first;
      expect(r.warnings, isEmpty);
      expect(first.nameGreek, 'ΑΝΑΓΝΩΣΤΟΥ ΝΙΚΟΛΑΟΣ');
      expect(first.iban, 'GR4501101000001234567890123');
      expect(first.ibanValid, isTrue);
      expect(first.notes, isEmpty);
      expect(r.sections.single.reconciles, isTrue);
    });

    test('a list of a bank that is not exported is a skipped section', () {
      final page = doc.pages.single;
      final r = ReportParser().parse(PdfDocumentText([
        PdfPageText(1, [
          for (final i in page.items)
            PdfTextItem(i.text.replaceAll('EΘΝΙΚΗ', 'ΠΕΙΡΑΙΩΣ'), i.x, i.y, i.width, i.height),
        ]),
      ]));
      expect(r.sections.single.bank, isNull);
      expect(r.skippedSections, hasLength(1));
      for (final bank in TargetBank.values) {
        expect(r.sectionFor(bank), isNull);
      }
    });

    test('the previous report «Αιτήσεις καταθέσεων σε πελάτες» is refused', () {
      PdfDocumentText old(List<String> words) => PdfDocumentText([
            PdfPageText(1, [for (final (n, w) in words.indexed) PdfTextItem(w, 20.0 + 60 * n, 40, 50, 8)]),
          ]);
      for (final doc in [
        old(['ΑΙΤΗΣΕΙΣ', 'ΚΑΤΑΘΕΣΕΩΝ', 'ΣΕ', 'ΠΕΛΑΤΕΣ']),
        old(['ΑΙΤΗΣΕΙΣ ΚΑΤΑΘΕΣΕΩΝ ΣΕ ΠΕΛΑΤΕΣ']),
        old(['Εγγραφή', 'Πληρωμή', 'Χρήστης', 'Επωνυμία', 'IBAN']),
      ]) {
        expect(
          () => ReportParser().parse(doc),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('δεν υποστηρίζεται πλέον'))),
        );
      }
    });
  });
}
