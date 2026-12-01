import 'dart:typed_data';

import '../model/report.dart';
import '../model/settings.dart';
import '../util/format.dart';
import '../util/text.dart';
import 'ooxml_template.dart';
import 'payment_instructions.dart';

/// Fills NBG's official «PaymentsTemplateForPainCreation.xltx» (the input of
/// NBG's PainConv → ISO 20022 pain.001.001.09 converter) and returns it as
/// an .xlsx workbook or an .xltx template (ExportSettings.fileFormat).
/// Text is written in its own language (Greek stays Greek); PainConv
/// transliterates on its own if needed.
///
/// The template is edited in place, so its data validations, dropdowns,
/// hidden «Params» sheet, styles and protection are preserved exactly.
/// Layout (per NBG user guide §3.2–3.3):
///   C1..C6  debtor name, client code, country, street, number, city
///   row 9+  A type, B date, C charges, D debtor IBAN, E purpose, F reference,
///           G end-to-end id, H amount, I currency, J creditor name,
///           K creditor country, P account type, Q creditor IBAN,
///           S remittance info
class NbgTemplateWriter {
  NbgTemplateWriter(this.templateBytes);

  final Uint8List templateBytes;

  static const firstPaymentRow = 9;
  static const sheetName = 'Payments';

  Uint8List build({
    required ExportSettings settings,
    required List<PaymentInstruction> payments,
  }) {
    final t = OoxmlTemplate(templateBytes, label: 'ΕΤΕ');
    final sheet = t.sheetPath(sheetName);

    final cells = <int, Map<String, CellValue>>{};
    void text(int row, String col, String v) => (cells[row] ??= {})[col] = CellValue.text(v);
    String country(String iso) => t.strings.firstStartingWith('${iso.toUpperCase()} - ') ?? iso;

    // Header (debtor).
    text(1, 'C', cleanText(settings.debtorName, maxLength: 70));
    text(2, 'C', settings.nbgClientCode.trim().toUpperCase());
    text(3, 'C', country(settings.debtorCountry.substring(0, 2)));
    text(4, 'C', cleanText(settings.debtorStreet, maxLength: 70));
    text(5, 'C', cleanText(settings.debtorNumber, maxLength: 70));
    text(6, 'C', cleanText(settings.debtorCity, maxLength: 70));

    final debtorIban = settings.debtorIbanFor(TargetBank.nbg);
    for (var i = 0; i < payments.length; i++) {
      final p = payments[i];
      final r = firstPaymentRow + i;
      text(r, 'A', settings.paymentType);
      text(r, 'B', formatIsoDate(p.executionDate));
      text(r, 'C', settings.chargeBearer);
      text(r, 'D', debtorIban);
      if (settings.purposeCode.isNotEmpty) text(r, 'E', settings.purposeCode);
      text(r, 'F', p.instructionId);
      text(r, 'G', p.endToEndId);
      cells[r]!['H'] = CellValue.number(centsToDecimalString(p.amountCents));
      text(r, 'I', p.currency);
      text(r, 'J', p.creditorName);
      text(r, 'K', country(p.countryCode));
      text(r, 'P', 'IBAN');
      text(r, 'Q', p.creditorIban);
      if (p.remittanceInfo.isNotEmpty) text(r, 'S', p.remittanceInfo);
    }

    t.setCells(sheet, cells, styleRow: firstPaymentRow);
    t.setFileFormat(settings.fileFormat);
    return t.encode();
  }
}
