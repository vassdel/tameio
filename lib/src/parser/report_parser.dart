import '../model/report.dart';
import '../util/format.dart';
import '../util/iban.dart';
import '../util/text.dart';
import 'pdf_items.dart';

/// Deterministic, layout-aware parser for the payment list (no title; columns
/// «ΧΑΑ · ΥΠΟΚ. · ΟΝΟΜΑΤΟΠΩΝΥΜΟ · ΛΟΓΑΡΙΑΣΜΟΣ · ΠΛΗΡΩΜΗ(EURO)»), one PDF per
/// bank. No ML involved: it relies on the report's fixed layout.
///
/// Items are grouped into text lines by baseline and each line is read as a
/// whole, so the result does not depend on how pdf.js cuts a line into items:
///  1. A line starting with a dd/mm/yyyy date opens a group: the date is the
///     payment date, and what follows the numeric codes is the bank heading
///     (e.g. «EΘΝΙΚΗ 47188878 ΣΤΑΔΙΟΥ 38»).
///  2. A record line is «ΧΑΑ ΥΠΟΚ. name IBAN amount». The IBAN is printed
///     whole; every line is a payment of the printed amount.
///  3. «ΣΥΝΟΛΟ:» closes the group and is reconciled against the lines read.
///
/// The previous report («ΑΙΤΗΣΕΙΣ ΚΑΤΑΘΕΣΕΩΝ ΣΕ ΠΕΛΑΤΕΣ», all banks in one
/// PDF) is recognised only to be refused with a clear message.
class ReportParser {
  /// Baselines of one row differ by up to ~2.3pt (the amount is set in a
  /// larger font); rows are ~14pt apart.
  static const double lineTolerance = 4.0;

  // 03/12/2026 38 1 1001 7 EΘΝΙΚΗ 47188878 ΣΤΑΔΙΟΥ 38
  static final _group = RegExp(r'^(\d{2}/\d{2}/\d{4})\s+(?:\d+\s+)*(\S.*)$');

  // 332002 118 <name> GR.. 25.547,70 (name and IBAN are split afterwards)
  static final _row = RegExp(r'^(\d+)\s+(?:(\d+)\s+)?(.*?)\s*(-?\d[\d.]*,\d{2})$');
  // The report sometimes prints an IBAN with spaces inside
  // («GR9401107 11000007 1174195546»); they are removed by normalizeIban.
  static final _nameIban = RegExp(r'^(.*?)\s*\b([A-Z]{2}\d{2}(?: ?[A-Z0-9]){6,30})$');
  static final _nameColumn = foldLookalikes('ΟΝΟΜΑΤΟΠΩΝΥΜΟ');
  static final _total = RegExp('^${foldLookalikes('ΣΥΝΟΛΟ')}\\s*:?\\s*(-?\\d[\\d.]*,\\d{2})\$');

  static const oldReportMessage =
      'Η αναφορά «Αιτήσεις καταθέσεων σε πελάτες» δεν υποστηρίζεται πλέον. '
      'Χρησιμοποιήστε την αναφορά πληρωμών ανά τράπεζα '
      '(στήλες ΧΑΑ, ΥΠΟΚ., ΟΝΟΜΑΤΟΠΩΝΥΜΟ, ΛΟΓΑΡΙΑΣΜΟΣ, ΠΛΗΡΩΜΗ).';

  /// Throws a [FormatException] for the previous report layout.
  ParsedReport parse(PdfDocumentText doc) {
    final isOldReport = doc.pages.any((p) => p.items.any((i) => i.text.contains('Επωνυμία') || i.text.contains('ΑΙΤΗΣΕΙΣ')));
    if (isOldReport) throw const FormatException(oldReportMessage);

    final sections = <String, BankSection>{};
    final warnings = <String>[];
    final dates = <DateTime>[];
    var nextId = 1;
    BankSection? current;
    DateTime? currentDate;

    for (final page in doc.pages) {
      // Between the column header and «ΣΥΝΟΛΟ:» every line must be a record.
      var inTable = false;
      for (final line in _textLines(page.items)) {
        final group = _group.firstMatch(line);
        if (group != null && RegExp(r'[^\d\s]').hasMatch(group.group(2)!)) {
          final heading = group.group(2)!.trim();
          current = sections.putIfAbsent(_normalizeHeading(heading), () => BankSection(heading));
          currentDate = parseGreekDate(group.group(1)!);
          if (currentDate != null) dates.add(currentDate);
          inTable = false;
          continue;
        }
        final folded = foldLookalikes(line);
        if (folded.contains(_nameColumn)) {
          inTable = true;
          continue;
        }
        final total = _total.firstMatch(folded);
        if (total != null) {
          final cents = parseGreekAmountCents(total.group(1)!);
          if (current != null && cents != null) {
            current.reportedTotalCents = (current.reportedTotalCents ?? 0) + cents;
          }
          inTable = false;
          continue;
        }
        final row = _row.firstMatch(line);
        final cents = row == null ? null : parseGreekAmountCents(row.group(4)!);
        if (row == null || cents == null) {
          if (inTable) {
            warnings.add('Σελίδα ${page.number}: δεν αναγνωρίστηκε η γραμμή «$line».');
          }
          continue;
        }
        if (current == null) {
          warnings.add('Σελίδα ${page.number}: γραμμή χωρίς τίτλο τράπεζας — αγνοήθηκε («$line»).');
          continue;
        }
        final middle = row.group(3)!.trim();
        final ni = _nameIban.firstMatch(middle);
        current.records.add(PaymentRecord(
          id: nextId++,
          page: page.number,
          bankHeading: current.heading,
          paymentDate: currentDate,
          branch: row.group(2) ?? '',
          clientCode: row.group(1)!,
          nameGreek: (ni?.group(1) ?? middle).trim(),
          iban: normalizeIban(ni?.group(2) ?? ''),
          reportAmountCents: cents,
          rawLine: line,
        ));
      }
    }

    final list = sections.values.toList();
    for (final s in list) {
      _crossCheck(s, warnings);
    }
    // One file is written per bank, from the first section of that bank.
    for (final bank in TargetBank.values) {
      final same = list.where((s) => s.bank == bank).toList();
      if (same.length > 1) {
        warnings.add(
          '${bank.label}: η αναφορά έχει ${same.length} ομάδες '
          '(${same.map((s) => s.heading).join(' · ')}). Εξάγεται μόνο η πρώτη.',
        );
      }
    }
    dates.sort();

    return ParsedReport(
      sections: list,
      paymentDateFrom: dates.isEmpty ? null : dates.first,
      paymentDateTo: dates.isEmpty ? null : dates.last,
      warnings: warnings,
      pageCount: doc.pages.length,
    );
  }

  void _crossCheck(BankSection s, List<String> warnings) {
    final bank = s.bank;
    final seen = <String, PaymentRecord>{};
    for (final r in s.records) {
      if (!r.ibanValid) {
        r.notes.add('Το IBAN δεν περνά τον έλεγχο ορθότητας (mod-97).');
      }
      if (bank != null && r.ibanValid) {
        final code = greekBankCode(r.iban);
        if (code != null && code != bank.ibanBankCode) {
          r.notes.add('Το IBAN ανήκει σε άλλη τράπεζα (${describeIbanBank(r.iban)}).');
        }
      }
      final key = '${r.iban}|${r.reportAmountCents}';
      final prev = seen[key];
      if (prev != null) {
        r.notes.add('Πιθανή διπλή εγγραφή (ίδιο IBAN και ποσό με γραμμή #${prev.id}).');
      }
      seen[key] = r;
    }
    if (s.reconciles == false) {
      warnings.add(
        '${s.heading}: οι γραμμές που διαβάστηκαν (${s.records.length}, '
        '${formatCents(s.parsedTotalCents)} €) δεν συμφωνούν με το «ΣΥΝΟΛΟ» της αναφοράς '
        '(${formatCents(s.reportedTotalCents!)} €).',
      );
    }
  }

  /// Text lines of a page, top to bottom; each is its items joined left → right.
  static List<String> _textLines(List<PdfTextItem> items) {
    final sorted = [...items]..sort((a, b) => a.y.compareTo(b.y));
    final lines = <List<PdfTextItem>>[];
    for (final i in sorted) {
      if (lines.isNotEmpty && i.y - lines.last.first.y <= lineTolerance) {
        lines.last.add(i);
      } else {
        lines.add([i]);
      }
    }
    return [
      for (final l in lines)
        (l..sort((a, b) => a.x.compareTo(b.x)))
            .map((i) => i.text)
            .join(' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim(),
    ];
  }

  static String _normalizeHeading(String h) =>
      h.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}
