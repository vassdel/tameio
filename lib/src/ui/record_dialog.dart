import 'package:flutter/material.dart';

import '../model/report.dart';
import '../util/format.dart';
import '../util/iban.dart';
import '../util/translit.dart';
import 'app.dart';

/// Lets the user correct the Latin beneficiary name and set the amount
/// (needed for «ΟΛΑ» requests, which the report prints as 0,00).
/// Returns true if the record was changed.
Future<bool> showRecordDialog(BuildContext context, PaymentRecord record) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _RecordDialog(record),
  );
  return changed ?? false;
}

class _RecordDialog extends StatefulWidget {
  const _RecordDialog(this.record);
  final PaymentRecord record;

  @override
  State<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends State<_RecordDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.record.latinName);
  late final _amount = TextEditingController(
    text: widget.record.amountCents > 0 ? formatCents(widget.record.amountCents) : '',
  );

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final r = widget.record;
    r.latinName = toSepaText(_name.text, maxLength: 70);
    final cents = parseUserAmountCents(_amount.text);
    r.amountOverrideCents = (cents == null || cents == r.reportAmountCents) ? null : cents;
    // An explicit edit means the user wants this line paid.
    if (r.canInclude) r.includeOverride = true;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final t = Theme.of(context).textTheme;
    Widget info(String label, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 150,
                child: Text(label, style: t.bodySmall?.copyWith(color: AppColors.muted)),
              ),
              Expanded(child: SelectableText(value, style: t.bodyMedium)),
            ],
          ),
        );

    return AlertDialog(
      title: const Text('Επεξεργασία γραμμής'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              info('Επωνυμία (αναφορά)', r.nameGreek),
              info('Κωδικός πελάτη (ΧΑΑ)', r.clientCode),
              info('IBAN', formatIban(r.iban)),
              info('Τύπος αίτησης', r.requestType),
              info('Ποσό στην αναφορά', '${formatCents(r.reportAmountCents)} €'),
              info('Υπόλοιπο', '${formatCents(r.balanceCents)} €'),
              const SizedBox(height: 12),
              TextFormField(
                controller: _name,
                maxLength: 70,
                decoration: const InputDecoration(
                  labelText: 'Επωνυμία δικαιούχου στο αρχείο (λατινικά)',
                  helperText: 'Η αναφορά κόβει τα ονόματα στους ~25 χαρακτήρες.',
                ),
                onChanged: (_) => setState(() {}),
                validator: (v) {
                  final s = toSepaText(v ?? '');
                  return s.isEmpty ? 'Υποχρεωτικό' : null;
                },
              ),
              if (_name.text.isNotEmpty && toSepaText(_name.text) != _name.text.trim())
                Text('Θα γραφτεί ως: ${toSepaText(_name.text, maxLength: 70)}',
                    style: t.bodySmall?.copyWith(color: AppColors.muted)),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                autofocus: r.amountCents == 0,
                decoration: InputDecoration(
                  labelText: 'Ποσό προς κατάθεση (€)',
                  helperText: r.isWholeBalance
                      ? 'Αίτηση «ΟΛΑ»: συμπληρώστε το ποσό του διαθέσιμου υπολοίπου.'
                      : 'Αφήστε το ποσό της αναφοράς, εκτός αν χρειάζεται διόρθωση.',
                ),
                validator: (v) {
                  final c = parseUserAmountCents(v ?? '');
                  if (c == null || c <= 0) return 'Δώστε ποσό μεγαλύτερο από 0 (π.χ. 1.250,00)';
                  return null;
                },
                onFieldSubmitted: (_) => _save(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Άκυρο')),
        FilledButton(onPressed: _save, child: const Text('Εφαρμογή')),
      ],
    );
  }
}
