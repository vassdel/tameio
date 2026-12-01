import 'dart:convert';

import '../util/iban.dart';
import 'report.dart';

/// Company (debtor) details and export defaults. Persisted in the browser's
/// localStorage; nothing is sent anywhere.
class ExportSettings {
  ExportSettings({
    this.debtorName = '',
    this.nbgClientCode = 'SFU',
    this.debtorCountry = 'GR - GREECE',
    this.debtorStreet = '',
    this.debtorNumber = '',
    this.debtorCity = '',
    Map<TargetBank, String>? debtorIbans,
    this.paymentType = 'ECR',
    this.chargeBearer = 'SLEV',
    this.purposeCode = '',
    this.remittanceTemplate = 'KATATHESI PELATI {XAA}',
  }) : debtorIbans = debtorIbans ?? {};

  /// NBG C1 — «Ονομασία Εντολέα» (Latin, ≤70).
  String debtorName;

  /// NBG C2 — «Κωδικός Πελάτη»: 4-digit code or «SFU».
  String nbgClientCode;

  /// NBG C3 — value from the template's country list, e.g. «GR - GREECE».
  String debtorCountry;
  String debtorStreet;
  String debtorNumber;
  String debtorCity;

  /// Company account to debit at each bank.
  final Map<TargetBank, String> debtorIbans;

  /// NBG column A: ECR (SEPA credit transfer) | INST (instant) | ...
  String paymentType;

  /// Charge bearer: SLEV (SEPA standard) | SHAR | DEBT.
  String chargeBearer;

  /// ISO purpose code (4 letters) or empty.
  String purposeCode;

  /// Remittance info; placeholders {XAA}, {NAME}, {DATE}.
  String remittanceTemplate;

  static const paymentTypes = {
    'ECR': 'ECR — Μεταφορά πίστωσης SEPA',
    'INST': 'INST — Άμεση πληρωμή (Instant)',
  };
  static const chargeBearers = {
    'SLEV': 'SLEV — Κανόνες SEPA (προτείνεται)',
    'SHAR': 'SHAR — Επιμερισμός εξόδων',
    'DEBT': 'DEBT — Όλα τα έξοδα στον εντολέα',
  };
  static const purposeCodes = {
    '': '— (κενό)',
    'SUPP': 'SUPP — Πληρωμή προμηθευτή',
    'DIVD': 'DIVD — Μέρισμα',
    'REFU': 'REFU — Επιστροφή χρημάτων',
    'OTHR': 'OTHR — Άλλο',
  };

  String debtorIbanFor(TargetBank b) => normalizeIban(debtorIbans[b] ?? '');

  /// Problems that would make the bank reject the file (Greek messages).
  List<String> problemsFor(TargetBank bank) {
    final p = <String>[];
    final iban = debtorIbanFor(bank);
    if (iban.isEmpty) {
      p.add('Δεν έχει οριστεί IBAN χρέωσης εταιρείας για ${bank.label}.');
    } else if (!isValidIban(iban)) {
      p.add('Το IBAN χρέωσης για ${bank.label} δεν είναι έγκυρο.');
    } else if (greekBankCode(iban) != bank.ibanBankCode) {
      p.add('Το IBAN χρέωσης για ${bank.label} δεν ανήκει στην ${bank.label} '
          '(αναμένεται κωδικός ${bank.ibanBankCode}).');
    }
    if (bank == TargetBank.nbg) {
      if (debtorName.trim().isEmpty) p.add('Λείπει η επωνυμία εντολέα.');
      if (!RegExp(r'^(\d{4}|SFU)$').hasMatch(nbgClientCode.trim())) {
        p.add('Ο κωδικός πελάτη ΕΤΕ πρέπει να είναι 4 ψηφία ή «SFU».');
      }
      if (debtorStreet.trim().isEmpty || debtorNumber.trim().isEmpty || debtorCity.trim().isEmpty) {
        p.add('Λείπει η διεύθυνση εντολέα (οδός, αριθμός, πόλη).');
      }
    }
    return p;
  }

  Map<String, dynamic> toJson() => {
        'debtorName': debtorName,
        'nbgClientCode': nbgClientCode,
        'debtorCountry': debtorCountry,
        'debtorStreet': debtorStreet,
        'debtorNumber': debtorNumber,
        'debtorCity': debtorCity,
        'debtorIbans': {for (final e in debtorIbans.entries) e.key.name: e.value},
        'paymentType': paymentType,
        'chargeBearer': chargeBearer,
        'purposeCode': purposeCode,
        'remittanceTemplate': remittanceTemplate,
      };

  factory ExportSettings.fromJson(Map<String, dynamic> j) {
    final d = ExportSettings();
    String s(String k, String fallback) => (j[k] as String?) ?? fallback;
    final ibans = <TargetBank, String>{};
    final raw = j['debtorIbans'];
    if (raw is Map) {
      for (final b in TargetBank.values) {
        final v = raw[b.name];
        if (v is String) ibans[b] = v;
      }
    }
    return ExportSettings(
      debtorName: s('debtorName', d.debtorName),
      nbgClientCode: s('nbgClientCode', d.nbgClientCode),
      debtorCountry: s('debtorCountry', d.debtorCountry),
      debtorStreet: s('debtorStreet', d.debtorStreet),
      debtorNumber: s('debtorNumber', d.debtorNumber),
      debtorCity: s('debtorCity', d.debtorCity),
      debtorIbans: ibans,
      paymentType: s('paymentType', d.paymentType),
      chargeBearer: s('chargeBearer', d.chargeBearer),
      purposeCode: s('purposeCode', d.purposeCode),
      remittanceTemplate: s('remittanceTemplate', d.remittanceTemplate),
    );
  }

  String encode() => jsonEncode(toJson());

  static ExportSettings decode(String? s) {
    if (s == null || s.isEmpty) return ExportSettings();
    try {
      return ExportSettings.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return ExportSettings();
    }
  }
}
