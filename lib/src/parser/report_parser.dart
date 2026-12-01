import '../model/report.dart';
import '../util/format.dart';
import '../util/iban.dart';
import 'pdf_items.dart';

/// Deterministic, layout-aware parser for the «ΑΙΤΗΣΕΙΣ ΚΑΤΑΘΕΣΕΩΝ ΣΕ
/// ΠΕΛΑΤΕΣ» report. No ML involved: it relies on the report's fixed layout.
///
/// Per page:
///  1. The column header line contains «Επωνυμία»; the text line right above
///     it is the bank heading (e.g. «EFG EUROBANK ERGASIAS AE»).
///  2. Each record starts with a date in the «Εγγραφή» column. All items on
///     (about) the same baseline form the record line, read left → right.
///  3. IBANs wrap: the last characters sit on the next line(s), inside the
///     IBAN's horizontal span. They are appended until the IBAN reaches the
///     official length for its country, then the mod-97 check is applied.
///  4. «ΣΥΝΟΛΟ ΤΡΑΠΕΖΑΣ» / «ΑΡΙΘΜΟΣ ΠΕΛΑΤΩΝ» footers are captured so the
///     result can be reconciled against the report's own totals.
class ReportParser {
  /// Items within this vertical distance belong to the same line. The user
  /// name is printed ~1.6pt above the baseline; the IBAN continuation ~10pt
  /// below, so 3pt separates them safely.
  static const double lineTolerance = 3.0;

  static final _date = RegExp(r'^\d{2}/\d{2}/\d{2}(\d{2})?$');
  static final _ibanStart = RegExp(r'([A-Z]{2}\d{2}[A-Z0-9]{6,})');
  static final _ibanTail = RegExp(r'^[A-Z0-9]{1,30}$');

  // 30/11/26 01/12/26 <user Br ΧΑΑ name> GR.. ΠΟΣΟ 20.000,00 59.379,87 EN.
  static final _row = RegExp(
    r'^(\d{2}/\d{2}/\d{2,4})\s+(\d{2}/\d{2}/\d{2,4})\s+(.*?)\s*'
    r'\b([A-Z]{2}\d{2}[A-Z0-9]{6,})\s+(\S+)\s+'
    r'(-?[\d.]+,\d{2})\s+(-?[\d.]+,\d{2})(?:\s+(\S+))?\s*$',
  );

  // <user> <Br> <ΧΑΑ> <name>; name normally starts with a non-digit.
  static final _middleStrict = RegExp(r'^(?:(.*?)\s+)?(\d+)\s+(\d+)\s+([^\d\s].*)$');
  static final _middleLoose = RegExp(r'^(?:(.*?)\s+)?(\d+)\s+(\d+)\s+(\S.*)$');

  ParsedReport parse(PdfDocumentText doc) {
    final sections = <String, BankSection>{};
    final warnings = <String>[];
    DateTime? dateFrom;
    DateTime? dateTo;
    var nextId = 1;
    BankSection? current;

    for (final page in doc.pages) {
      final items = [...page.items]..sort((a, b) {
          final dy = a.y.compareTo(b.y);
          return dy != 0 ? dy : a.x.compareTo(b.x);
        });
      if (items.isEmpty) continue;

      dateFrom ??= _labelledDate(items, 'ΑΠΟ:');
      dateTo ??= _labelledDate(items, 'ΕΩΣ:');

      // 1. Header + bank heading.
      final header = _firstWhere(items, (i) => i.text == 'Επωνυμία');
      double headerY;
      if (header != null) {
        headerY = header.y;
        final heading = _lineAbove(items, header.y);
        if (heading != null && heading.isNotEmpty) {
          final key = _normalizeHeading(heading);
          current = sections.putIfAbsent(key, () => BankSection(heading));
        }
      } else {
        headerY = double.negativeInfinity;
      }

      // 2. Record anchors: dates in the «Εγγραφή» column.
      final colRegistration = _firstWhere(items, (i) => i.text == 'Εγγραφή');
      final anchorMaxX = colRegistration != null ? colRegistration.x + 15 : 60.0;
      final anchors = items
          .where((i) => _date.hasMatch(i.text) && i.x <= anchorMaxX && i.y > headerY + lineTolerance)
          .toList();

      if (anchors.isNotEmpty && current == null) {
        warnings.add('Σελίδα ${page.number}: βρέθηκαν εγγραφές χωρίς τίτλο τράπεζας — αγνοήθηκαν.');
      }

      for (var k = 0; k < anchors.length && current != null; k++) {
        final a = anchors[k];
        final nextY = k + 1 < anchors.length ? anchors[k + 1].y : double.infinity;
        final record = _parseRecord(
          id: nextId,
          page: page.number,
          section: current,
          anchor: a,
          nextAnchorY: nextY,
          items: items,
          warnings: warnings,
        );
        if (record != null) {
          current.records.add(record);
          nextId++;
        }
      }

      // 4. Footer totals.
      if (current != null) {
        final totalLabel = _firstWhere(items, (i) => i.text == 'ΣΥΝΟΛΟ');
        if (totalLabel != null) {
          final v = _valueRightOf(items, totalLabel, isGreekAmount);
          if (v != null) current.reportedTotalCents = parseGreekAmountCents(v.text);
        }
        final countLabel = _firstWhere(items, (i) => i.text == 'ΑΡΙΘΜΟΣ' || i.text.startsWith('ΑΡΙΘΜΟΣ ΠΕΛ'));
        if (countLabel != null) {
          final v = _valueRightOf(items, countLabel, (s) => RegExp(r'^\d+$').hasMatch(s));
          if (v != null) current.reportedCount = int.parse(v.text);
        }
      }
    }

    final list = sections.values.toList();
    for (final s in list) {
      _crossCheck(s, warnings);
    }

    return ParsedReport(
      sections: list,
      paymentDateFrom: dateFrom,
      paymentDateTo: dateTo,
      warnings: warnings,
      pageCount: doc.pages.length,
    );
  }

  PaymentRecord? _parseRecord({
    required int id,
    required int page,
    required BankSection section,
    required PdfTextItem anchor,
    required double nextAnchorY,
    required List<PdfTextItem> items,
    required List<String> warnings,
  }) {
    final lineItems = items.where((i) => (i.y - anchor.y).abs() <= lineTolerance).toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    final line = lineItems.map((i) => i.text).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();

    final m = _row.firstMatch(line);
    if (m == null) {
      warnings.add('Σελίδα $page (${section.heading}): δεν αναγνωρίστηκε η γραμμή «$line».');
      return null;
    }

    // Middle part: user, branch, client code, name.
    final middle = m.group(3)!.trim();
    final mm = _middleStrict.firstMatch(middle) ?? _middleLoose.firstMatch(middle);
    final user = mm?.group(1)?.trim() ?? '';
    final branch = mm?.group(2) ?? '';
    final clientCode = mm?.group(3) ?? '';
    final name = (mm?.group(4) ?? middle).trim();

    // IBAN + wrapped continuation.
    var iban = m.group(4)!;
    final ibanItem = _firstWhere(lineItems, (i) => _ibanStart.hasMatch(i.text));
    final expected = expectedIbanLength(iban);
    if (ibanItem != null && (expected == null || iban.length < expected)) {
      final limitY = nextAnchorY.isFinite ? nextAnchorY - lineTolerance : anchor.y + 30;
      final tails = items
          .where((i) =>
              i.y > anchor.y + lineTolerance &&
              i.y < limitY &&
              i.x >= ibanItem.x - 2 &&
              i.x <= ibanItem.right + 2 &&
              _ibanTail.hasMatch(i.text))
          .toList();
      for (final t in tails) {
        if (expected != null && iban.length >= expected) break;
        iban += t.text;
      }
    }

    return PaymentRecord(
      id: id,
      page: page,
      bankHeading: section.heading,
      registrationDate: parseGreekDate(m.group(1)!),
      paymentDate: parseGreekDate(m.group(2)!),
      user: user,
      branch: branch,
      clientCode: clientCode,
      nameGreek: name,
      iban: normalizeIban(iban),
      requestType: m.group(5)!,
      reportAmountCents: parseGreekAmountCents(m.group(6)!) ?? 0,
      balanceCents: parseGreekAmountCents(m.group(7)!) ?? 0,
      status: RequestStatus.parse(m.group(8)),
      rawLine: line,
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
      if (r.status == RequestStatus.unknown) {
        r.notes.add('Δεν βρέθηκε ένδειξη «Αίτηση / Ενεργό».');
      }
      final key = '${r.iban}|${r.reportAmountCents}';
      final prev = seen[key];
      if (prev != null && r.status != RequestStatus.cancelled && prev.status != RequestStatus.cancelled) {
        r.notes.add('Πιθανή διπλή εγγραφή (ίδιο IBAN και ποσό με γραμμή #${prev.id}).');
      }
      seen[key] = r;
    }
    if (s.reconciles == false) {
      warnings.add(
        '${s.heading}: τα στοιχεία που διαβάστηκαν (${s.records.length} εγγραφές, '
        '${formatCents(s.parsedTotalCents)} €) δεν συμφωνούν με τα σύνολα της αναφοράς '
        '(${s.reportedCount ?? '?'} εγγραφές, '
        '${s.reportedTotalCents == null ? '?' : formatCents(s.reportedTotalCents!)} €).',
      );
    }
  }

  // ---- helpers -------------------------------------------------------------

  static PdfTextItem? _firstWhere(List<PdfTextItem> items, bool Function(PdfTextItem) test) {
    for (final i in items) {
      if (test(i)) return i;
    }
    return null;
  }

  /// Joined text of the nearest line above [y] (within 30pt).
  static String? _lineAbove(List<PdfTextItem> items, double y) {
    final above = items.where((i) => i.y < y - lineTolerance && i.y > y - 30).toList();
    if (above.isEmpty) return null;
    final maxY = above.map((i) => i.y).reduce((a, b) => a > b ? a : b);
    final line = above.where((i) => (i.y - maxY).abs() <= lineTolerance).toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    return line.map((i) => i.text).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// First item on the same line, to the right of [label], whose text passes [test].
  static PdfTextItem? _valueRightOf(
    List<PdfTextItem> items,
    PdfTextItem label,
    bool Function(String) test,
  ) {
    final candidates = items
        .where((i) => (i.y - label.y).abs() <= 2 && i.x > label.x && test(i.text))
        .toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    return candidates.isEmpty ? null : candidates.first;
  }

  static DateTime? _labelledDate(List<PdfTextItem> items, String labelSuffix) {
    final label = _firstWhere(items, (i) => i.text.endsWith(labelSuffix));
    if (label == null) return null;
    final v = _valueRightOf(items, label, (s) => _date.hasMatch(s));
    return v == null ? null : parseGreekDate(v.text);
  }

  static String _normalizeHeading(String h) =>
      h.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}
