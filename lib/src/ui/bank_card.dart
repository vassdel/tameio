import 'package:flutter/material.dart';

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
    required this.settingsProblems,
    required this.fileFormat,
    required this.onChanged,
    required this.onExport,
    required this.onOpenSettings,
  });

  final TargetBank bank;
  final BankSection? section;
  final List<String> settingsProblems;
  final ExportFormat fileFormat;
  final VoidCallback onChanged;
  final VoidCallback onExport;
  final VoidCallback onOpenSettings;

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
                        s?.heading ?? bank.fullName,
                        style: t.bodySmall?.copyWith(color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                if (s != null) ...[
                  _ReconcilePill(s),
                  const SizedBox(width: 16),
                ],
                Tooltip(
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
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Notice(
                tone: Tone.neutral,
                children: [Text('Δεν υπάρχουν αιτήσεις για αυτή την τράπεζα στο αρχείο.')],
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
                  if (_count(s, (r) => r.status == RequestStatus.cancelled) > 0)
                    Stat(
                      label: 'Ακυρωμένες (ΑΚ.)',
                      value: '${_count(s, (r) => r.status == RequestStatus.cancelled)}',
                      valueColor: AppColors.muted,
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
                          ? '1 επιλεγμένη αίτηση «ΟΛΑ» έχει ποσό 0,00.'
                          : '${s.missingAmount.length} επιλεγμένες αιτήσεις «ΟΛΑ» έχουν ποσό 0,00.',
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
    if (s == null) return 'Δεν υπάρχουν αιτήσεις';
    if (s.included.isEmpty) return 'Δεν έχει επιλεγεί καμία γραμμή';
    if (s.missingAmount.isNotEmpty) {
      return 'Συμπληρώστε ποσό ή αποεπιλέξτε ${s.missingAmount.length} γραμμές «ΟΛΑ»';
    }
    if (settingsProblems.isNotEmpty) return settingsProblems.first;
    return null;
  }

  static int _count(BankSection s, bool Function(PaymentRecord) f) => s.records.where(f).length;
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
    final details = 'Αναφορά: ${s.reportedCount ?? '—'} γραμμές, $total\n'
        'Διαβάστηκαν: ${s.records.length} γραμμές, ${formatCents(s.parsedTotalCents)} €';
    return Tooltip(
      message: details,
      child: switch (s.reconciles) {
        true => const Pill('Συμφωνεί με τα σύνολα αναφοράς', tone: Tone.ok, icon: Icons.verified_outlined),
        false => const Pill('Διαφορά με τα σύνολα αναφοράς', tone: Tone.error, icon: Icons.error_outline),
        null => const Pill('Χωρίς σύνολα αναφοράς', tone: Tone.warn, icon: Icons.help_outline),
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
              DataColumn(label: Text('IBAN')),
              DataColumn(label: Text('Αίτηση')),
              DataColumn(label: Text('Ποσό (€)'), numeric: true),
              DataColumn(label: Text('Κατάσταση')),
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
    final cancelled = r.status == RequestStatus.cancelled;
    final dim = !r.included;
    final strike = cancelled ? TextDecoration.lineThrough : null;
    final textColor = dim ? AppColors.muted : null;

    final problems = [if (r.blockReason != null) r.blockReason!, ...r.notes];

    Future<void> edit() async {
      if (await showRecordDialog(context, r)) onChanged();
    }

    return DataRow(
      selected: r.included,
      color: cancelled ? const WidgetStatePropertyAll(Color(0xFFF7F8FA)) : null,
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
                    decoration: strike,
                  ),
                ),
                if (r.beneficiaryName != r.nameGreek)
                  Text(
                    'Στο αρχείο: ${r.beneficiaryName}',
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: AppColors.warn, decoration: strike),
                  ),
              ],
            ),
          ),
        ),
        DataCell(Text(r.clientCode, style: TextStyle(color: textColor, fontFeatures: tabularFigures))),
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
                  decoration: strike,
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
        DataCell(Text(r.requestType, style: TextStyle(color: textColor))),
        DataCell(
          !cancelled && r.blockReason == null && !r.hasAmount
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
                        decoration: strike,
                      ),
                    ),
                  ],
                ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              switch (r.status) {
                RequestStatus.active => const Pill('ΕΝ.', tone: Tone.ok),
                RequestStatus.cancelled => const Pill('ΑΚ. · παραλείπεται', tone: Tone.neutral),
                RequestStatus.unknown => const Pill('Άγνωστη', tone: Tone.warn),
              },
              if (problems.isNotEmpty && !cancelled) ...[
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
          cancelled
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Επεξεργασία',
                  onPressed: edit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
        ),
      ],
    );
  }
}
