import 'package:flutter/material.dart';

import '../export/alpha_xml_writer.dart';
import '../model/report.dart';
import '../model/settings.dart';
import '../util/format.dart';
import '../util/iban.dart';
import 'app.dart';
import 'record_dialog.dart';
import 'widgets.dart';

/// One target bank: reconciliation status, review table and export button.
class BankCard extends StatelessWidget {
  const BankCard({
    super.key,
    required this.bank,
    required this.section,
    required this.fileName,
    required this.settingsProblems,
    required this.fileFormat,
    required this.onChanged,
    required this.onExport,
    this.onExportXml,
    required this.onOpenSettings,
    required this.onPickFile,
    required this.onRemove,
  });

  final TargetBank bank;
  /// Null until a PDF of this bank is loaded.
  final BankSection? section;
  final String? fileName;
  final List<String> settingsProblems;
  final ExportFormat fileFormat;
  final VoidCallback onChanged;
  final VoidCallback onExport;

  /// Set for the bank that also offers a SEPA XML file (Alpha Bank).
  final VoidCallback? onExportXml;
  final VoidCallback onOpenSettings;
  final VoidCallback? onPickFile;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = section;

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _BankBadge(bank),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(bank.label, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        s == null ? bank.fullName : '$fileName · ${s.heading}',
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                if (s != null) ...[
                  _ReconcilePill(s),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Αφαίρεση του PDF',
                    onPressed: onRemove,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                  const SizedBox(width: 8),
                ],
                if (s != null && onExportXml != null) ...[
                  Tooltip(
                    message: _xmlBlockedReason ??
                        'Λήψη αρχείου SEPA XML για το Alpha Web Banking (μόνο προς λογαριασμούς Alpha Bank). '
                            'Η ημερομηνία εκτέλεσης ορίζεται στο Web Banking, όχι στο αρχείο.',
                    child: OutlinedButton.icon(
                      onPressed: _xmlBlockedReason == null ? onExportXml : null,
                      icon: const Icon(Icons.code_rounded, size: 18),
                      label: const Text('Εξαγωγή XML'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (s != null) Tooltip(
                  message: _exportBlockedReason ?? 'Λήψη αρχείου ${fileFormat.label} για ${bank.label}',
                  child: FilledButton.icon(
                    onPressed: _exportBlockedReason == null ? onExport : null,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text('Εξαγωγή ${fileFormat.label}'),
                  ),
                ),
              ],
            ),
          ),
          if (s == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Notice(
                tone: Tone.neutral,
                action: OutlinedButton.icon(
                  onPressed: onPickFile,
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: const Text('Επιλογή PDF'),
                ),
                children: [
                  Text('Δεν έχει φορτωθεί PDF για την ${bank.label}. '
                      'Σύρετε το εδώ ή επιλέξτε το· αν δεν υπάρχουν πληρωμές, αφήστε το κενό.'),
                ],
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Wrap(
                spacing: 36,
                runSpacing: 8,
                children: [
                  Stat(label: 'Γραμμές στην αναφορά', value: '${s.records.length}'),
                  Stat(label: 'Προς εξαγωγή', value: '${s.included.length}'),
                  Stat(
                    label: 'Σύνολο εξαγωγής',
                    value: '${formatCents(s.includedTotalCents)} €',
                    valueColor: AppColors.navy,
                  ),
                  if (s.missingAmount.isNotEmpty)
                    Stat(
                      label: 'Επιλεγμένες χωρίς ποσό',
                      value: '${s.missingAmount.length}',
                      valueColor: AppColors.warn,
                    ),
                ],
              ),
            ),
            if (s.missingAmount.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Notice(
                  tone: Tone.warn,
                  children: [
                    Text(
                      s.missingAmount.length == 1
                          ? '1 επιλεγμένη γραμμή έχει ποσό 0,00.'
                          : '${s.missingAmount.length} επιλεγμένες γραμμές έχουν ποσό 0,00.',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Text('Συμπληρώστε το ποσό με το κουμπί «Ποσό» ή αποεπιλέξτε τη γραμμή '
                        'για να μην περιληφθεί στο αρχείο.'),
                    Text(s.missingAmount.map((r) => r.nameGreek).join(' · ')),
                  ],
                ),
              ),
            if (settingsProblems.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Notice(
                  tone: Tone.warn,
                  action: TextButton(onPressed: onOpenSettings, child: const Text('Ρυθμίσεις')),
                  children: [for (final p in settingsProblems) Text(p)],
                ),
              ),
            const Divider(),
            _RecordsTable(section: s, onChanged: onChanged),
          ],
        ],
      ),
    );
  }

  String? get _exportBlockedReason {
    final s = section;
    if (s == null) return 'Δεν έχει φορτωθεί PDF';
    if (s.included.isEmpty) return 'Δεν έχει επιλεγεί καμία γραμμή';
    if (s.missingAmount.isNotEmpty) {
      return 'Συμπληρώστε ποσό ή αποεπιλέξτε ${s.missingAmount.length} γραμμές με 0,00';
    }
    if (settingsProblems.isNotEmpty) return settingsProblems.first;
    return null;
  }

  String? get _xmlBlockedReason {
    final blocked = _exportBlockedReason;
    if (blocked != null) return blocked;
    final problems = AlphaXmlWriter.problemsFor(section!);
    return problems.isEmpty ? null : problems.first;
  }
}

class _BankBadge extends StatelessWidget {
  const _BankBadge(this.bank);
  final TargetBank bank;

  @override
  Widget build(BuildContext context) {
    final color = switch (bank) {
      TargetBank.eurobank => const Color(0xFFB4123A),
      TargetBank.alpha => const Color(0xFF1F4E9C),
      TargetBank.nbg => const Color(0xFF00707A),
    };
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        bank.ibanBankCode,
        style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }
}

class _ReconcilePill extends StatelessWidget {
  const _ReconcilePill(this.section);
  final BankSection section;

  @override
  Widget build(BuildContext context) {
    final s = section;
    final total = s.reportedTotalCents == null ? '—' : '${formatCents(s.reportedTotalCents!)} €';
    final details = 'Αναφορά: ΣΥΝΟΛΟ $total\n'
        'Διαβάστηκαν: ${s.records.length} γραμμές, ${formatCents(s.parsedTotalCents)} €';
    return Tooltip(
      message: details,
      child: switch (s.reconciles) {
        true => const Pill('Συμφωνεί με το ΣΥΝΟΛΟ αναφοράς', tone: Tone.ok, icon: Icons.verified_outlined),
        false => const Pill('Διαφορά με το ΣΥΝΟΛΟ αναφοράς', tone: Tone.error, icon: Icons.error_outline),
        null => const Pill('Χωρίς ΣΥΝΟΛΟ αναφοράς', tone: Tone.warn, icon: Icons.help_outline),
      },
    );
  }
}

class _RecordsTable extends StatelessWidget {
  const _RecordsTable({required this.section, required this.onChanged});

  final BankSection section;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final selectable = section.records.where((r) => r.canInclude).toList();

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(
            showCheckboxColumn: true,
            onSelectAll: selectable.isEmpty
                ? null
                : (v) {
                    for (final r in selectable) {
                      r.includeOverride = v ?? false;
                    }
                    onChanged();
                  },
            columns: const [
              DataColumn(label: Text('Δικαιούχος')),
              DataColumn(label: Text('ΧΑΑ')),
              DataColumn(label: Text('ΥΠΟΚ.')),
              DataColumn(label: Text('IBAN')),
              DataColumn(label: Text('Ποσό (€)'), numeric: true),
              DataColumn(label: Text('Έλεγχος')),
              DataColumn(label: Text('')),
            ],
            rows: [
              for (final r in section.records) _row(context, t, r),
            ],
          ),
        ),
      ),
    );
  }

  DataRow _row(BuildContext context, TextTheme t, PaymentRecord r) {
    final dim = !r.included;
    final textColor = dim ? AppColors.muted : null;

    final problems = [if (r.blockReason != null) r.blockReason!, ...r.notes];

    Future<void> edit() async {
      if (await showRecordDialog(context, r)) onChanged();
    }

    return DataRow(
      selected: r.included,
      onSelectChanged: r.canInclude
          ? (v) {
              r.includeOverride = v ?? false;
              onChanged();
            }
          : null,
      cells: [
        DataCell(
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.nameGreek,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
                if (r.beneficiaryName != r.nameGreek)
                  Text(
                    'Στο αρχείο: ${r.beneficiaryName}',
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: AppColors.warn),
                  ),
              ],
            ),
          ),
        ),
        DataCell(Text(r.clientCode, style: TextStyle(color: textColor, fontFeatures: tabularFigures))),
        DataCell(Text(r.branch, style: TextStyle(color: textColor, fontFeatures: tabularFigures))),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(
                formatIban(r.iban),
                style: TextStyle(
                  color: textColor,
                  fontFeatures: tabularFigures,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: r.ibanValid ? 'Έγκυρο IBAN (έλεγχος mod-97)' : 'Μη έγκυρο IBAN',
                child: Icon(
                  r.ibanValid ? Icons.check_circle : Icons.cancel,
                  size: 15,
                  color: r.ibanValid ? AppColors.ok : AppColors.error,
                ),
              ),
            ],
          ),
        ),
        DataCell(
          r.blockReason == null && !r.hasAmount
              ? OutlinedButton.icon(
                  onPressed: edit,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Ποσό'),
                  // Orange while ticked (blocks export), neutral once unticked.
                  style: OutlinedButton.styleFrom(
                    foregroundColor: r.included ? AppColors.warn : AppColors.muted,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (r.amountOverrideCents != null)
                      Tooltip(
                        message: 'Ποσό που καταχωρήθηκε χειροκίνητα '
                            '(αναφορά: ${formatCents(r.reportAmountCents)})',
                        child: const Padding(
                          padding: EdgeInsets.only(right: 6),
                          child: Icon(Icons.edit_note, size: 16, color: AppColors.warn),
                        ),
                      ),
                    Text(
                      formatCents(r.amountCents),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: textColor,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ],
                ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (problems.isEmpty)
                const Pill('ΟΚ', tone: Tone.ok)
              else ...[
                Pill(r.blockReason ?? 'Προσοχή', tone: r.blockReason != null ? Tone.error : Tone.warn),
                const SizedBox(width: 6),
                Tooltip(
                  message: problems.join('\n'),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: r.blockReason != null ? AppColors.error : AppColors.warn,
                  ),
                ),
              ],
            ],
          ),
        ),
        DataCell(
          IconButton(
            tooltip: 'Επεξεργασία',
            onPressed: edit,
            icon: const Icon(Icons.edit_outlined, size: 18),
          ),
        ),
      ],
    );
  }
}
