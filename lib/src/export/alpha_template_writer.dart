import 'dart:typed_data';

import '../model/report.dart';
import '../model/settings.dart';
import '../util/format.dart';
import '../util/text.dart';
import 'ooxml_template.dart';
import 'payment_instructions.dart';

/// Fills Alpha Bank's bulk-payment workbook (sheets C1–C5) and returns it as
/// .xlsx or .xltx (ExportSettings.fileFormat).
///
/// Our payments are EUR credit transfers to IBANs, i.e. sheet
/// «C1 – ΕΝΔΟΤΡΑΠΕΖΙΚΕΣ & ΔΙΑΤΡΑΠΕΖΙΚΕΣ ΕΝΤΟΣ SEPA». The template ships with
/// sample payments on every sheet; they are all cleared so the bank never
/// receives them. Layout of C1 (headers on row 4, data from row 5):
///   A Α/Α (formula, kept)        B Λογαριασμός Χρέωσης   C Νόμισμα Χρέωσης
///   D Επωνυμία Εντολέα           E Τρόπος χρέωσης (TRUE/FALSE)
///   F Αιτιολογία Χρέωσης (≤20)   G Ημερομηνία Πληρωμής  H Λογαριασμός Πίστωσης
///   I Ποσό                       J Νόμισμα Εντολής
///   K Κωδ. Αναφοράς Alpha Bank   (filled by the bank – left empty)
///   L Αιτιολογία Πίστωσης (≤20)  M Πρόσθετη Πληροφορία (≤120)
///   N Έξοδα (SHA/OUR)            O Κωδ. Εργασίας (purpose)  P Προτεραιότητα
///   Q Ονοματεπώνυμο Δικαιούχου (≤70)
///   R–T Κατάσταση / Απόρριψη / Επιστροφή (filled by the bank – left empty)
class AlphaTemplateWriter {
  AlphaTemplateWriter(this.templateBytes);

  final Uint8List templateBytes;

  static const sheetName = 'C1';
  static const firstPaymentRow = 5;

  /// Purpose codes accepted by Alpha's «Κωδ. Εξυπηρετούμενης Εργασίας» list.
  static const purposeCodes = {
    'SALA', 'SUPP', 'PENS', 'SSBE', 'INSU', 'MDCS', 'GDSV', 'BENE', 'INTC', 'DIVD', 'ACCT', 'REFU', 'GOVT',
  };

  Uint8List build({
    required ExportSettings settings,
    required List<PaymentInstruction> payments,
  }) {
    final t = OoxmlTemplate(templateBytes, label: 'Alpha Bank');

    // Remove the sample payments from every sheet (C1–C5).
    for (final (_, path) in t.sheets) {
      t.clearRows(path, fromRow: firstPaymentRow);
    }

    final debtorIban = settings.debtorIbanFor(TargetBank.alpha);
    final debtorName = cleanText(settings.debtorName, maxLength: 70);
    final charges = settings.chargeBearer == 'DEBT' ? 'OUR' : 'SHA';
    final purpose = purposeCodes.contains(settings.purposeCode) ? settings.purposeCode : null;

    final cells = <int, Map<String, CellValue>>{};
    for (var i = 0; i < payments.length; i++) {
      final p = payments[i];
      final r = firstPaymentRow + i;
      cells[r] = {
        'A': CellValue.formulaResult('${i + 1}'),
        'B': CellValue.text(debtorIban),
        'C': CellValue.text(p.currency),
        'D': CellValue.text(debtorName),
        'E': const CellValue.text('FALSE'),
        'F': CellValue.text(cleanText(p.instructionId, maxLength: 20)),
        'G': CellValue.number('${excelDateSerial(p.executionDate)}'),
        'H': CellValue.text(p.creditorIban),
        'I': CellValue.number(centsToDecimalString(p.amountCents)),
        'J': CellValue.text(p.currency),
        // L is limited to 20 characters: cut at a word boundary so no partial
        // client code appears; the full text goes to M (≤120).
        'L': CellValue.text(_wordCut(p.remittanceInfo, 20)),
        'M': CellValue.text(cleanText(p.remittanceInfo, maxLength: 120)),
        'N': CellValue.text(charges),
        if (purpose != null) 'O': CellValue.text(purpose),
        'P': const CellValue.text('NORM'),
        'Q': CellValue.text(p.creditorName),
      };
    }

    final sheet = t.sheetPath(sheetName);
    t.setCells(sheet, cells, styleRow: firstPaymentRow);
    t.activateSheet(sheetName);
    t.recalculateOnOpen();
    t.setFileFormat(settings.fileFormat);
    return t.encode();
  }
}

/// [text] cut to at most [max] characters, preferably at a space.
String _wordCut(String text, int max) {
  final s = cleanText(text);
  if (s.runes.length <= max) return s;
  final hard = cleanText(s, maxLength: max);
  if (String.fromCharCodes(s.runes.skip(max).take(1)) == ' ') return hard; // ends on a word
  final space = hard.lastIndexOf(' ');
  return space > 0 ? hard.substring(0, space).trimRight() : hard;
}

/// Excel's serial day number (1900 date system) for a calendar date.
int excelDateSerial(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1899, 12, 30)).inDays;
