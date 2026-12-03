import '../util/iban.dart';
import '../util/text.dart';

/// Banks for which a payment file is produced. A report of any other bank
/// (e.g. SNAPPI, ΠΕΙΡΑΙΩΣ) is refused.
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
    final h = foldLookalikes(heading);
    bool has(String keyword) => h.contains(foldLookalikes(keyword));
    if (has('EUROBANK') || has('ΓΙΟΥΡΟΜΠΑΝΚ')) return TargetBank.eurobank;
    // The Alpha report prints the bank as «ΤΡΑΠΕΖΑ ΠΙΣΤΕΩΣ <κωδικός>», without
    // «ΑΛΦΑ» (its old name, «Άλφα Τράπεζα Πίστεως»).
    if (has('ΑΛΦΑ') || has('ALPHA') || has('ΤΡΑΠΕΖΑ ΠΙΣΤΕΩΣ')) return TargetBank.alpha;
    if (has('ΕΘΝΙΚΗ') || has('NATIONAL BANK')) return TargetBank.nbg;
    return null;
  }
}

/// One line of the report. Parsed fields are final; the fields the user may
/// adjust in the UI (amount, beneficiary name, inclusion) are mutable.
class PaymentRecord {
  PaymentRecord({
    required this.id,
    required this.page,
    required this.bankHeading,
    required this.paymentDate,
    required this.branch,
    required this.clientCode,
    required this.nameGreek,
    required this.iban,
    required this.reportAmountCents,
    required this.rawLine,
  }) : beneficiaryName = cleanText(nameGreek, maxLength: 70);

  final int id;
  final int page;
  final String bankHeading;

  /// Date of the group the line belongs to.
  final DateTime? paymentDate;

  /// Column «ΥΠΟΚ.».
  final String branch;

  /// Client code (column «ΧΑΑ»).
  final String clientCode;
  final String nameGreek;
  final String iban;

  /// Column «ΠΛΗΡΩΜΗ(EURO)».
  final int reportAmountCents;
  final String rawLine;

  /// Beneficiary name as it will be written: the report's name, in its own
  /// language (≤70 chars). Editable.
  String beneficiaryName;

  /// Amount typed by the user instead of the report's.
  int? amountOverrideCents;

  /// User's explicit include/exclude choice; null = included when possible.
  bool? includeOverride;

  /// Extra notes from the parser (e.g. bank mismatch, possible duplicate).
  final List<String> notes = [];

  bool get ibanValid => isValidIban(iban);
  int get amountCents => amountOverrideCents ?? reportAmountCents;
  bool get hasAmount => amountCents > 0;

  /// Hard blocks: these can never be exported.
  String? get blockReason {
    if (!ibanValid) return 'Μη έγκυρο IBAN';
    if (beneficiaryName.trim().isEmpty) return 'Κενή επωνυμία';
    return null;
  }

  /// The user may tick/untick the line. A 0,00 amount does not block ticking;
  /// it blocks the export until an amount is typed or the line is unticked.
  bool get canInclude => blockReason == null;

  bool get included => canInclude && (includeOverride ?? true);

  /// Ticked for export but still 0,00: the user must type an amount or untick.
  bool get needsAmount => included && !hasAmount;
}

/// All lines of one bank in the report, plus the report's own totals.
class BankSection {
  BankSection(this.heading) : bank = TargetBank.fromHeading(heading);

  final String heading;
  final TargetBank? bank;
  final List<PaymentRecord> records = [];

  /// «ΣΥΝΟΛΟ:» printed on the report for this bank.
  int? reportedTotalCents;

  int get parsedTotalCents => records.fold(0, (a, r) => a + r.reportAmountCents);

  /// True when what we parsed adds up to the report's own total.
  bool? get reconciles => reportedTotalCents == null ? null : reportedTotalCents == parsedTotalCents;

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
