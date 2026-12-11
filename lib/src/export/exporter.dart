import 'dart:typed_data';

import '../model/report.dart';
import '../model/settings.dart';
import '../util/format.dart';
import 'alpha_template_writer.dart';
import 'alpha_xml_writer.dart';
import 'nbg_template_writer.dart';
import 'payment_instructions.dart';
import 'simple_xlsx.dart';

class ExportFile {
  const ExportFile({
    required this.fileName,
    required this.bytes,
    required this.mimeType,
    required this.count,
    required this.totalCents,
  });

  final String fileName;
  final Uint8List bytes;
  final int count;
  final int totalCents;
  final String mimeType;
}

/// Produces one Excel file per target bank (.xlsx or .xltx, see
/// ExportSettings.formatFor; ΕΤΕ is always .xlsx):
///  • ΕΘΝΙΚΗ   → NBG's official PainConv template (pain.001.001.09 input).
///  • Alpha    → Alpha Bank's bulk-payment workbook, sheet C1 (SEPA); or,
///    with `alphaXml`, Alpha's SEPA XML file (pain.001.001.03) instead.
///  • Eurobank → a plain sheet whose columns map 1:1 to the
///    ISO 20022 pain.001 credit-transfer elements.
/// The banks' templates are not in git (see assets/templates/README.md).
class Exporter {
  Exporter({this.templates = const {}});

  /// Template file contents per bank, for the banks that use one.
  final Map<TargetBank, Uint8List> templates;

  /// Where each bank's template lives in the app's assets.
  static const templateAssets = {
    TargetBank.nbg: 'assets/templates/nbg_payments_template.xltx',
    TargetBank.alpha: 'assets/templates/alpha_payments_template.xlsx',
  };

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

    /// Alpha Bank only: the SEPA XML file instead of the Excel workbook.
    bool alphaXml = false,

    /// Creation time written into the XML file (default: now).
    DateTime? createdAt,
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

    if (alphaXml) {
      if (bank != TargetBank.alpha) throw ArgumentError('Το XML παράγεται μόνο για την Alpha Bank.');
      final problems = [...AlphaXmlWriter.problemsFor(section), ...AlphaXmlWriter.reasonProblems(payments)];
      if (problems.isNotEmpty) throw StateError(problems.join(' '));
      return ExportFile(
        fileName: 'SEPA_${bank.fileTag}_${formatCompactDate(executionDate)}.xml',
        bytes: const AlphaXmlWriter()
            .build(settings: settings, payments: payments, createdAt: createdAt ?? DateTime.now()),
        mimeType: AlphaXmlWriter.mimeType,
        count: payments.length,
        totalCents: payments.fold(0, (a, p) => a + p.amountCents),
      );
    }

    Uint8List template() {
      final t = templates[bank];
      if (t == null || t.isEmpty) {
        throw StateError('Λείπει το πρότυπο της ${bank.label} από την εφαρμογή '
            '(${templateAssets[bank]}). Δείτε το assets/templates/README.md.');
      }
      return t;
    }

    final bytes = switch (bank) {
      TargetBank.nbg => NbgTemplateWriter(template()).build(settings: settings, payments: payments),
      TargetBank.alpha => AlphaTemplateWriter(template()).build(settings: settings, payments: payments),
      TargetBank.eurobank => _generic(bank, settings, payments),
    };

    final format = settings.formatFor(bank);
    return ExportFile(
      fileName: 'SEPA_${bank.fileTag}_${formatCompactDate(executionDate)}${format.extension}',
      bytes: bytes,
      mimeType: format.mimeType,
      count: payments.length,
      totalCents: payments.fold(0, (a, p) => a + p.amountCents),
    );
  }

  Uint8List _generic(TargetBank bank, ExportSettings settings, List<PaymentInstruction> payments) {
    final debtor = settings.debtorIbanFor(bank);
    return buildSimpleXlsx(
      sheetName: 'Payments',
      columns: genericColumns,
      workbookContentType: settings.fileFormat.workbookContentType,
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
