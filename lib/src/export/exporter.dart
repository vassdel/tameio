import 'dart:typed_data';

import '../model/report.dart';
import '../model/settings.dart';
import '../util/format.dart';
import 'nbg_template_writer.dart';
import 'payment_instructions.dart';
import 'simple_xlsx.dart';

class ExportFile {
  const ExportFile({
    required this.fileName,
    required this.bytes,
    required this.count,
    required this.totalCents,
  });

  final String fileName;
  final Uint8List bytes;
  final int count;
  final int totalCents;
}

/// Produces one Excel template (.xltx) per target bank:
///  • ΕΘΝΙΚΗ  → NBG's official PainConv template (pain.001.001.09 input).
///  • Eurobank / Alpha → a plain sheet whose columns map 1:1 to the
///    ISO 20022 pain.001 credit-transfer elements.
class Exporter {
  Exporter({required this.nbgTemplate});

  final Uint8List nbgTemplate;

  static const mimeType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.template';

  static const genericColumns = [
    XlsxColumn('Α/Α', 6, CellKind.integer),
    XlsxColumn('Επωνυμία Δικαιούχου (Cdtr/Nm)', 38),
    XlsxColumn('IBAN Δικαιούχου (CdtrAcct/IBAN)', 32),
    XlsxColumn('Ποσό (InstdAmt)', 15, CellKind.amount),
    XlsxColumn('Νόμισμα (Ccy)', 10),
    XlsxColumn('Ημ/νία Εκτέλεσης (ReqdExctnDt)', 16),
    XlsxColumn('IBAN Εντολέα (DbtrAcct/IBAN)', 32),
    XlsxColumn('Κωδ. Αναφοράς (EndToEndId)', 24),
    XlsxColumn('Αιτιολογία (RmtInf/Ustrd)', 40),
    XlsxColumn('Έξοδα (ChrgBr)', 10),
    XlsxColumn('Κωδ. Πελάτη ΧΑΑ', 14),
  ];

  ExportFile export({
    required BankSection section,
    required ExportSettings settings,
    required DateTime executionDate,
  }) {
    final bank = section.bank;
    if (bank == null) throw ArgumentError('Η τράπεζα «${section.heading}» δεν εξάγεται.');
    final missing = section.missingAmount;
    if (missing.isNotEmpty) {
      throw StateError('${missing.length} επιλεγμένες γραμμές χωρίς ποσό: '
          '${missing.map((r) => r.nameGreek).join(', ')}.');
    }
    final payments = buildInstructions(section, settings, executionDate);
    if (payments.isEmpty) throw StateError('Δεν υπάρχουν εγγραφές προς εξαγωγή για ${bank.label}.');

    final bytes = bank == TargetBank.nbg
        ? NbgTemplateWriter(nbgTemplate).build(settings: settings, payments: payments)
        : _generic(bank, settings, payments);

    return ExportFile(
      fileName: 'SEPA_${bank.fileTag}_${formatCompactDate(executionDate)}.xltx',
      bytes: bytes,
      count: payments.length,
      totalCents: payments.fold(0, (a, p) => a + p.amountCents),
    );
  }

  Uint8List _generic(TargetBank bank, ExportSettings settings, List<PaymentInstruction> payments) {
    final debtor = settings.debtorIbanFor(bank);
    return buildSimpleXlsx(
      sheetName: 'Payments',
      columns: genericColumns,
      rows: [
        for (final p in payments)
          [
            p.sequence,
            p.creditorName,
            p.creditorIban,
            p.amountCents / 100,
            p.currency,
            formatIsoDate(p.executionDate),
            debtor,
            p.endToEndId,
            p.remittanceInfo,
            settings.chargeBearer,
            p.clientCode,
          ],
      ],
    );
  }
}
