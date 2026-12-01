import '../util/iban.dart';
import '../util/text.dart';

/// Banks for which a payment file is produced. Every other bank section
/// in the report (e.g. SNAPPI, ΠΕΙΡΑΙΩΣ) is listed but skipped.
enum TargetBank {
  eurobank(
    label: 'Eurobank',
    fullName: 'EFG EUROBANK ERGASIAS AE',
    ibanBankCode: '026',
    fileTag: 'EUROBANK',
  ),
  alpha(
    label: 'Alpha Bank',
    fullName: 'ΑΛΦΑ ΤΡΑΠΕΖΑ ΠΙΣΤΕΩΣ',
    ibanBankCode: '014',
    fileTag: 'ALPHA',
  ),
  nbg(
    label: 'Εθνική Τράπεζα',
    fullName: 'ΕΘΝΙΚΗ ΤΡΑΠΕΖΑ',
    ibanBankCode: '011',
    fileTag: 'ETHNIKI',
  );

  const TargetBank({
    required this.label,
    required this.fullName,
    required this.ibanBankCode,
    required this.fileTag,
  });

  final String label;
  final String fullName;

  /// Greek interbank code found in positions 5–7 of the bank's IBANs.
  final String ibanBankCode;

  /// Latin tag used in exported file names.
  final String fileTag;

  /// Maps a section heading of the report to a target bank (or null = skip).
  static TargetBank? fromHeading(String heading) {
    final h = _fold(heading);
    if (h.contains('EUROBANK') || h.contains('ΓΙΟΥΡΟΜΠΑΝΚ')) return TargetBank.eurobank;
    if (h.contains('ΑΛΦΑ') || h.contains('ALPHA')) return TargetBank.alpha;
    if (h.contains('ΕΘΝΙΚΗ') || h.contains('NATIONAL BANK')) return TargetBank.nbg;
    return null;
  }

  static String _fold(String s) {
    const accents = {'Ά': 'Α', 'Έ': 'Ε', 'Ή': 'Η', 'Ί': 'Ι', 'Ό': 'Ο', 'Ύ': 'Υ', 'Ώ': 'Ω'};
    final up = s.toUpperCase();
    final b = StringBuffer();
    for (final r in up.runes) {
      final c = String.fromCharCode(r);
      b.write(accents[c] ?? c);
    }
    return b.toString();
  }
}

/// Value of the "Αίτηση / Ενεργό" column.
enum RequestStatus {
  /// "EN." — active request, to be paid.
  active,

  /// "AK." — cancelled request, must be skipped.
  cancelled,

  /// Missing or unrecognised; needs a human decision.
  unknown;

  static RequestStatus parse(String? raw) {
    if (raw == null) return RequestStatus.unknown;
    // Normalise Greek look-alike letters (Ε/Ν/Α/Κ) to Latin.
    const lookalike = {'Ε': 'E', 'Ν': 'N', 'Α': 'A', 'Κ': 'K'};
    final b = StringBuffer();
    for (final r in raw.toUpperCase().runes) {
      final c = String.fromCharCode(r);
      b.write(lookalike[c] ?? c);
    }
    final s = b.toString().replaceAll(RegExp(r'[^A-Z]'), '');
    if (s == 'EN') return RequestStatus.active;
    if (s == 'AK') return RequestStatus.cancelled;
    return RequestStatus.unknown;
  }

  String get label => switch (this) {
        RequestStatus.active => 'ΕΝ.',
        RequestStatus.cancelled => 'ΑΚ.',
        RequestStatus.unknown => '—',
      };
}

/// One line of the report. Parsed fields are final; the fields the user may
/// adjust in the UI (amount for «ΟΛΑ» requests, Latin name, inclusion) are
/// mutable.
class PaymentRecord {
  PaymentRecord({
    required this.id,
    required this.page,
    required this.bankHeading,
    required this.registrationDate,
    required this.paymentDate,
    required this.user,
    required this.branch,
    required this.clientCode,
    required this.nameGreek,
    required this.iban,
    required this.requestType,
    required this.reportAmountCents,
    required this.balanceCents,
    required this.status,
    required this.rawLine,
  }) : beneficiaryName = cleanText(nameGreek, maxLength: 70);

  final int id;
  final int page;
  final String bankHeading;
  final DateTime? registrationDate;
  final DateTime? paymentDate;
  final String user;
  final String branch;

  /// Client code (column «ΧΑΑ»).
  final String clientCode;
  final String nameGreek;
  final String iban;

  /// «ΠΟΣΟ» (fixed amount) or «ΟΛΑ» (whole available balance).
  final String requestType;
  final int reportAmountCents;
  final int balanceCents;
  final RequestStatus status;
  final String rawLine;

  /// Beneficiary name as it will be written: the report's name, in its own
  /// language (≤70 chars). Editable.
  String beneficiaryName;

  /// Amount typed by the user (needed for «ΟΛΑ» requests, which print 0,00).
  int? amountOverrideCents;

  /// User's explicit include/exclude choice; null = use the default rule.
  bool? includeOverride;

  /// Extra notes from the parser (e.g. IBAN reconstructed, bank mismatch).
  final List<String> notes = [];

  bool get isWholeBalance => requestType.toUpperCase().contains('ΟΛΑ');
  bool get ibanValid => isValidIban(iban);
  int get amountCents => amountOverrideCents ?? reportAmountCents;
  bool get hasAmount => amountCents > 0;

  /// Hard blocks: these can never be exported.
  String? get blockReason {
    if (status == RequestStatus.cancelled) return 'Ακυρωμένη αίτηση (ΑΚ.)';
    if (!ibanValid) return 'Μη έγκυρο IBAN';
    if (beneficiaryName.trim().isEmpty) return 'Κενή επωνυμία';
    return null;
  }

  /// The user may tick/untick the line. A 0,00 amount («ΟΛΑ») does not block
  /// ticking; it blocks the export until an amount is typed or it is unticked.
  bool get canInclude => blockReason == null;

  /// Active requests start ticked, including «ΟΛΑ» lines with no amount yet.
  bool get defaultIncluded => canInclude && status == RequestStatus.active;

  bool get included => canInclude && (includeOverride ?? defaultIncluded);

  /// Ticked for export but still 0,00: the user must type an amount or untick.
  bool get needsAmount => included && !hasAmount;
}

/// All lines of one bank in the report, plus the report's own totals.
class BankSection {
  BankSection(this.heading) : bank = TargetBank.fromHeading(heading);

  final String heading;
  final TargetBank? bank;
  final List<PaymentRecord> records = [];

  /// «ΣΥΝΟΛΟ ΤΡΑΠΕΖΑΣ» printed on the report (all lines, incl. ΑΚ.).
  int? reportedTotalCents;

  /// «ΑΡΙΘΜΟΣ ΠΕΛΑΤΩΝ» printed on the report.
  int? reportedCount;

  int get parsedTotalCents => records.fold(0, (a, r) => a + r.reportAmountCents);

  /// True when what we parsed adds up to the report's own footer.
  bool? get reconciles {
    if (reportedTotalCents == null && reportedCount == null) return null;
    final totalOk = reportedTotalCents == null || reportedTotalCents == parsedTotalCents;
    final countOk = reportedCount == null || reportedCount == records.length;
    return totalOk && countOk;
  }

  List<PaymentRecord> get included => records.where((r) => r.included).toList();

  /// Ticked lines that still have no amount; they block the export.
  List<PaymentRecord> get missingAmount => records.where((r) => r.needsAmount).toList();
  int get includedTotalCents => included.fold(0, (a, r) => a + r.amountCents);
}

class ParsedReport {
  ParsedReport({
    required this.sections,
    required this.paymentDateFrom,
    required this.paymentDateTo,
    required this.warnings,
    required this.pageCount,
  });

  final List<BankSection> sections;
  final DateTime? paymentDateFrom;
  final DateTime? paymentDateTo;
  final List<String> warnings;
  final int pageCount;

  int get recordCount => sections.fold(0, (a, s) => a + s.records.length);

  BankSection? sectionFor(TargetBank bank) {
    for (final s in sections) {
      if (s.bank == bank) return s;
    }
    return null;
  }

  List<BankSection> get skippedSections => sections.where((s) => s.bank == null).toList();
}

/// Short bank name for an IBAN's Greek bank code (for mismatch warnings).
String describeIbanBank(String iban) {
  final code = greekBankCode(iban);
  if (code == null) return iban.length >= 2 ? iban.substring(0, 2) : '?';
  return greekBankCodes[code] ?? 'κωδ. $code';
}
