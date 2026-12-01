import '../model/report.dart';
import '../model/settings.dart';
import '../util/format.dart';
import '../util/text.dart';

/// One credit transfer, already in its final (cleaned, length-checked) form.
/// Names and texts keep their original language.
/// Field names follow ISO 20022 pain.001 CdtTrfTxInf.
class PaymentInstruction {
  const PaymentInstruction({
    required this.sequence,
    required this.instructionId,
    required this.endToEndId,
    required this.creditorName,
    required this.creditorIban,
    required this.amountCents,
    required this.currency,
    required this.remittanceInfo,
    required this.clientCode,
    required this.executionDate,
  });

  final int sequence;

  /// PmtId/InstrId — unique per file, ≤35.
  final String instructionId;

  /// PmtId/EndToEndId — ≤35, travels to the beneficiary.
  final String endToEndId;

  /// Cdtr/Nm — ≤70.
  final String creditorName;

  /// CdtrAcct/Id/IBAN
  final String creditorIban;

  /// Amt/InstdAmt
  final int amountCents;
  final String currency;

  /// RmtInf/Ustrd — ≤140.
  final String remittanceInfo;

  /// Internal client code (ΧΑΑ), for traceability.
  final String clientCode;

  /// ReqdExctnDt
  final DateTime executionDate;

  String get countryCode => creditorIban.substring(0, 2);
}

/// Builds the instructions for the records currently marked as included.
List<PaymentInstruction> buildInstructions(
  BankSection section,
  ExportSettings settings,
  DateTime executionDate,
) {
  final date = formatCompactDate(executionDate);
  final out = <PaymentInstruction>[];
  var seq = 0;
  for (final r in section.included) {
    seq++;
    final code = r.clientCode.isEmpty ? 'R${r.id}' : r.clientCode;
    final ref = cleanText('$date-$code-${seq.toString().padLeft(3, '0')}', maxLength: 35);
    final remittance = cleanText(
      settings.remittanceTemplate
          .replaceAll('{XAA}', r.clientCode)
          .replaceAll('{NAME}', r.beneficiaryName)
          .replaceAll('{DATE}', formatGreekDate(executionDate)),
      maxLength: 140,
    );
    out.add(PaymentInstruction(
      sequence: seq,
      instructionId: ref,
      endToEndId: ref,
      creditorName: cleanText(r.beneficiaryName, maxLength: 70),
      creditorIban: r.iban,
      amountCents: r.amountCents,
      currency: 'EUR',
      remittanceInfo: remittance,
      clientCode: r.clientCode,
      executionDate: executionDate,
    ));
  }
  return out;
}
