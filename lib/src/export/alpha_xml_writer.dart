import 'dart:convert';
import 'dart:typed_data';

import '../model/report.dart';
import '../model/settings.dart';
import '../util/format.dart';
import '../util/iban.dart';
import '../util/text.dart';
import 'payment_instructions.dart';

/// Writes Alpha Bank's «Αρχείο πληρωμών SEPA XML μέσω Alpha Web Banking»
/// (ISO 20022 pain.001.001.03, the bank's specification v1.4).
///
/// What the specification fixes, and this writer follows:
///  • Credits to Alpha Bank accounts only, in EUR; other banks are rejected.
///  • Exactly one PmtInf (one debit account) with at most 999 transfers.
///  • MsgId = «AWB» + YYYYMMDDhhmmsssss + last 15 digits of the debit IBAN;
///    PmtInfId = «AWB» + debit IBAN.
///  • ReqdExctnDt is NOT used by the bank: it carries the file's creation
///    date. A future-dated execution is chosen on the Web Banking screen.
///  • Dbtr/Nm is the literal NOTPROVIDED; the debit reason (≤20) travels in
///    Dbtr/Id/OrgId/Othr/Issr, one for the whole file.
///  • RmtInf/Ustrd: characters 1–20 are the credit reason («Αιτιολογία προς
///    δικαιούχο»), 21–140 the «Μήνυμα προς δικαιούχο». Only the reason is
///    written, so the message stays empty; a text over 20 characters stops
///    the export (see [reasonProblems]) instead of being cut.
///  • Purp/Cd is mandatory and names the file type: SALA, SUPP or GDSV.
///  • Texts contain only letters (Greek/Latin), digits and space (see
///    [alphaXmlText]). The specification also lists , . / ( ) + ' but Web
///    Banking refuses the file («μόνο γράμματα και αριθμούς») when a text
///    has a «/», so no symbol is written at all.
class AlphaXmlWriter {
  const AlphaXmlWriter();

  static const namespace = 'urn:iso:std:iso:20022:tech:xsd:pain.001.001.03';
  static const bic = 'CRBAGRAAXXX';
  static const maxPayments = 999;
  static const notProvided = 'NOTPROVIDED';
  static const mimeType = 'application/xml';

  /// Purpose (= file type) written for the configured purpose code.
  static String purposeFor(ExportSettings settings) =>
      const {'SALA', 'SUPP'}.contains(settings.purposeCode) ? settings.purposeCode : 'GDSV';

  /// Why the ticked lines of [section] cannot go into an XML file (Greek
  /// messages); empty when they can.
  static List<String> problemsFor(BankSection section) {
    final p = <String>[];
    final others = [
      for (final r in section.included)
        if (greekBankCode(r.iban) != TargetBank.alpha.ibanBankCode) r,
    ];
    if (others.isNotEmpty) {
      p.add('Το XML της Alpha δέχεται μόνο λογαριασμούς Alpha Bank· '
          '${others.length == 1 ? '1 δικαιούχος έχει' : '${others.length} δικαιούχοι έχουν'} '
          'IBAN άλλης τράπεζας (${others.map((r) => r.beneficiaryName).join(', ')}). '
          'Αποεπιλέξτε ${others.length == 1 ? 'τον' : 'τους'} ή χρησιμοποιήστε το Excel.');
    }
    final n = section.included.length;
    if (n > maxPayments) {
      p.add('Το XML της Alpha δέχεται έως $maxPayments πληρωμές ανά αρχείο (επιλεγμένες: $n).');
    }
    return p;
  }

  /// [createdAt] is the moment the file is produced (local time).
  Uint8List build({
    required ExportSettings settings,
    required List<PaymentInstruction> payments,
    required DateTime createdAt,
  }) {
    final debtorIban = settings.debtorIbanFor(TargetBank.alpha);
    final total = centsToDecimalString(payments.fold(0, (a, p) => a + p.amountCents));
    final purpose = purposeFor(settings);
    final executionDate = payments.isEmpty ? createdAt : payments.first.executionDate;
    // «PLIROMES 03 12 2026»: the «/» of the date becomes a space.
    final debitReason = alphaXmlText('PLIROMES ${formatGreekDate(executionDate)}', maxLength: 20);

    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<Document xmlns="$namespace">')
      ..writeln('<CstmrCdtTrfInitn>')
      ..writeln('<GrpHdr>')
      ..writeln('<MsgId>${messageId(createdAt, debtorIban)}</MsgId>')
      ..writeln('<CreDtTm>${_isoDateTime(createdAt)}</CreDtTm>')
      ..writeln('<NbOfTxs>${payments.length}</NbOfTxs>')
      ..writeln('<CtrlSum>$total</CtrlSum>')
      ..writeln('<InitgPty><Id><OrgId><Othr><Id>AWB</Id><Issr>Alpha</Issr></Othr></OrgId></Id></InitgPty>')
      ..writeln('</GrpHdr>')
      ..writeln('<PmtInf>')
      ..writeln('<PmtInfId>AWB$debtorIban</PmtInfId>')
      ..writeln('<PmtMtd>TRF</PmtMtd>')
      ..writeln('<BtchBookg>false</BtchBookg>')
      ..writeln('<NbOfTxs>${payments.length}</NbOfTxs>')
      ..writeln('<CtrlSum>$total</CtrlSum>')
      ..writeln('<PmtTpInf><SvcLvl><Cd>SEPA</Cd></SvcLvl></PmtTpInf>')
      ..writeln('<ReqdExctnDt>${formatIsoDate(_weekday(createdAt))}</ReqdExctnDt>')
      ..writeln('<Dbtr><Nm>$notProvided</Nm>'
          '<Id><OrgId><Othr><Id>$notProvided</Id><Issr>$debitReason</Issr></Othr></OrgId></Id></Dbtr>')
      ..writeln('<DbtrAcct><Id><IBAN>$debtorIban</IBAN></Id></DbtrAcct>')
      ..writeln('<DbtrAgt><FinInstnId><BIC>$bic</BIC></FinInstnId></DbtrAgt>')
      ..writeln('<ChrgBr>SLEV</ChrgBr>');

    for (final p in payments) {
      final reference = alphaXmlText(p.endToEndId.replaceAll('-', ''), maxLength: 35);
      final name = alphaXmlText(p.creditorName, maxLength: 70);
      final remittance = reasonText(p.remittanceInfo);
      b
        ..writeln('<CdtTrfTxInf>')
        ..writeln('<PmtId><EndToEndId>${reference.isEmpty ? notProvided : reference}</EndToEndId></PmtId>')
        ..writeln('<Amt><InstdAmt Ccy="EUR">${centsToDecimalString(p.amountCents)}</InstdAmt></Amt>')
        ..writeln('<CdtrAgt><FinInstnId><BIC>$bic</BIC></FinInstnId></CdtrAgt>')
        ..writeln('<Cdtr><Nm>${name.isEmpty ? notProvided : name}</Nm>'
            '<Id><OrgId><Othr><Id>$notProvided</Id></Othr></OrgId></Id></Cdtr>')
        ..writeln('<CdtrAcct><Id><IBAN>${p.creditorIban}</IBAN></Id></CdtrAcct>')
        ..writeln('<Purp><Cd>$purpose</Cd></Purp>');
      if (remittance.isNotEmpty) b.writeln('<RmtInf><Ustrd>$remittance</Ustrd></RmtInf>');
      b.writeln('</CdtTrfTxInf>');
    }

    b
      ..writeln('</PmtInf>')
      ..writeln('</CstmrCdtTrfInitn>')
      ..writeln('</Document>');
    return Uint8List.fromList(utf8.encode(b.toString()));
  }

  /// «AWB» + YYYYMMDDhhmmsssss + the last 15 digits of the debit IBAN (35).
  static String messageId(DateTime t, String debtorIban) {
    final stamp = '${formatCompactDate(t)}${two(t.hour)}${two(t.minute)}${two(t.second)}'
        '${t.millisecond.toString().padLeft(3, '0')}';
    final tail = debtorIban.length > 15 ? debtorIban.substring(debtorIban.length - 15) : debtorIban;
    return 'AWB$stamp$tail';
  }

  static const maxReason = 20;

  /// «Αιτιολογία προς δικαιούχο»: the payment's remittance text, limited to
  /// the characters the bank accepts. Nothing follows it in Ustrd, so the
  /// «Μήνυμα προς δικαιούχο» (characters 21–140) is empty.
  static String reasonText(String text) => alphaXmlText(text);

  /// Why [payments] cannot be written (Greek messages): a reason longer
  /// than [maxReason] would spill into the message, or lose the end of the
  /// client code if cut.
  static List<String> reasonProblems(List<PaymentInstruction> payments) {
    final long = [
      for (final p in payments)
        if (reasonText(p.remittanceInfo).runes.length > maxReason) reasonText(p.remittanceInfo),
    ];
    if (long.isEmpty) return const [];
    return [
      'Η «Αιτιολογία προς δικαιούχο» του XML χωρά έως $maxReason χαρακτήρες· '
          '«${long.first}» έχει ${long.first.runes.length}'
          '${long.length > 1 ? ' (και άλλες ${long.length - 1})' : ''}. '
          'Συντομεύστε την «Αιτιολογία πληρωμής» στις Ρυθμίσεις.',
    ];
  }
}

String _isoDateTime(DateTime t) => '${formatIsoDate(t)}T${two(t.hour)}:${two(t.minute)}:${two(t.second)}'
    '.${t.millisecond.toString().padLeft(3, '0')}';

/// [d], moved to Monday when it falls on a weekend (the field must be a
/// banking day).
DateTime _weekday(DateTime d) => switch (d.weekday) {
      DateTime.saturday => d.add(const Duration(days: 2)),
      DateTime.sunday => d.add(const Duration(days: 1)),
      _ => d,
    };

const _greekLetters = 'αάβγδεέζηήθιίϊΐκλμνξοόπρσςτυύϋΰφχψωώ'
    'ΑΆΒΓΔΕΈΖΗΉΘΙΊΪΚΛΜΝΞΟΌΠΡΣΤΥΎΫΦΧΨΩΏ';
final _allowed = RegExp('[A-Za-z0-9 $_greekLetters]');

/// [input] restricted to what Alpha Web Banking accepts in the XML file:
/// the letters and digits of Παράρτημα 2 («National Character Set») and
/// space. Any other character, the symbols the specification allows
/// included, becomes a space, e.g. «ΚΕΜ-ΔΡΟΣΟΣ» → «ΚΕΜ ΔΡΟΣΟΣ», «Α.Ε.» →
/// «Α Ε». «Ά» is listed both as allowed and as not allowed (Παράρτημα 2,
/// §3) and is written as «Α».
String alphaXmlText(String input, {int? maxLength}) {
  final b = StringBuffer();
  for (final r in input.runes) {
    final c = String.fromCharCode(r);
    b.write(c == 'Ά' ? 'Α' : (_allowed.hasMatch(c) ? c : ' '));
  }
  return cleanText(b.toString(), maxLength: maxLength);
}
