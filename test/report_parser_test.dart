import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tameio/src/model/report.dart';
import 'package:tameio/src/parser/pdf_items.dart';
import 'package:tameio/src/parser/report_parser.dart';

/// pdf.js output (web/pdf_extract.mjs) of a real report of 01/12/2026, with
/// every client name, IBAN, client code and user name replaced by fake values
/// (IBANs are fake but valid). Layout, amounts, statuses and footers are
/// unchanged, so it exercises the parser exactly like the real report.
const fixturePath = 'test/fixtures/sample_report_items.json';

void main() {
  group('ReportParser on sample report', () {
    late ParsedReport report;

    setUpAll(() {
      report = ReportParser().parse(PdfDocumentText.fromJsonString(File(fixturePath).readAsStringSync()));
    });

    test('finds report dates', () {
      expect(report.paymentDateFrom, DateTime(2026, 12, 1));
      expect(report.paymentDateTo, DateTime(2026, 12, 1));
      expect(report.pageCount, 9);
    });

    test('splits into bank sections incl. multi-page Piraeus', () {
      expect(report.sections.map((s) => s.heading).toList(), [
        'EFG EUROBANK ERGASIAS AE',
        'SNAPPI BANK',
        'ΑΛΦΑ ΤΡΑΠΕΖΑ ΠΙΣΤΕΩΣ',
        'ΕΘΝΙΚΗ ΤΡΑΠΕΖΑ',
        'ΤΡΑΠΕΖΑ ΠΕΙΡΑΙΩΣ',
      ]);
      expect(report.sectionFor(TargetBank.eurobank)!.records, hasLength(10));
      expect(report.sectionFor(TargetBank.alpha)!.records, hasLength(7));
      expect(report.sectionFor(TargetBank.nbg)!.records, hasLength(7));
      expect(report.skippedSections.map((s) => s.records.length), [1, 24]);
    });

    test('every section reconciles with the report footers', () {
      for (final s in report.sections) {
        expect(s.reconciles, isTrue, reason: s.heading);
      }
      expect(report.sectionFor(TargetBank.eurobank)!.reportedTotalCents, 22380085);
      expect(report.sectionFor(TargetBank.alpha)!.reportedTotalCents, 26614300);
      expect(report.sectionFor(TargetBank.nbg)!.reportedTotalCents, 4179070);
      expect(report.warnings, isEmpty);
    });

    test('rebuilds wrapped IBANs and all pass mod-97', () {
      for (final s in report.sections) {
        for (final r in s.records) {
          expect(r.iban, hasLength(27), reason: r.rawLine);
          expect(r.ibanValid, isTrue, reason: '${r.iban} ${r.rawLine}');
        }
      }
      final first = report.sectionFor(TargetBank.eurobank)!.records.first;
      expect(first.iban, 'GR7702623233211325072914289');
      expect(first.nameGreek, 'ΚΕΜ-ΡΗΓΑΣ ΠΑΝΑΓΙΩΤΗΣ');
      expect(first.clientCode, '683714');
      expect(first.branch, '2049');
      expect(first.user, 'USER01');
      expect(first.reportAmountCents, 2000000);
      expect(first.status, RequestStatus.active);
    });

    test('cancelled (ΑΚ.) and «ΟΛΑ» requests are not exported by default', () {
      final eurobank = report.sectionFor(TargetBank.eurobank)!;
      final cancelled = eurobank.records.where((r) => r.status == RequestStatus.cancelled).toList();
      expect(cancelled.map((r) => r.nameGreek), ['ΤΣΑΚΙΡΗΣ ΑΙΚΑΤΕΡΙΝΗ']);
      expect(cancelled.single.included, isFalse);

      final alpha = report.sectionFor(TargetBank.alpha)!;
      expect(alpha.records.where((r) => r.status == RequestStatus.cancelled).single.nameGreek,
          'ΚΕΜ-ΠΑΥΛΙΔΗΣ ΘΕΟΔΩΡΟΣ');

      // Eurobank: 10 lines − 1 ΑΚ − 2 «ΟΛΑ» with 0,00 = 7 exported.
      expect(eurobank.included, hasLength(7));
      expect(eurobank.includedTotalCents, 22380085 - 26400);
      // Alpha: 7 − 1 ΑΚ − 2 «ΟΛΑ» = 4.
      expect(alpha.included, hasLength(4));
      expect(alpha.includedTotalCents, 26614300 - 200000);
      // ΕΘΝΙΚΗ: all 7 active.
      expect(report.sectionFor(TargetBank.nbg)!.included, hasLength(7));
      expect(report.sectionFor(TargetBank.nbg)!.includedTotalCents, 4179070);
    });

    test('«ΟΛΑ» request becomes exportable once an amount is entered', () {
      final r = report
          .sectionFor(TargetBank.eurobank)!
          .records
          .firstWhere((r) => r.nameGreek == 'ΧΡΙΣΤΟΔΟΥΛΟΥ ΑΘΑΝΑΣΙΟΣ');
      expect(r.isWholeBalance, isTrue);
      expect(r.included, isFalse);
      r.amountOverrideCents = 12345;
      expect(r.included, isTrue);
      r.amountOverrideCents = null;
    });

    test('long user names that overflow their column are still parsed', () {
      final snappi = report.skippedSections.first.records.single;
      expect(snappi.user, 'webuser00000010');
      expect(snappi.nameGreek, 'ΛΙΑΚΟΣ ΑΝΝΑ');
      expect(snappi.iban, 'GR3512800592312621344361298');
    });

    test('names split over several PDF text items are re-joined', () {
      final r = report.sectionFor(TargetBank.eurobank)!.records[5];
      expect(r.nameGreek, 'ΚΕΜ ΞΕΝΑΚΗΣ ΣΟΦΙΑ ΘΕΟΔΩΡΟ');
      expect(r.clientCode, '552867');
    });
  });
}
