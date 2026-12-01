import 'package:flutter/material.dart';

import '../model/report.dart';
import '../model/settings.dart';
import '../util/iban.dart';
import '../util/translit.dart';
import 'app.dart';

/// Edits [ExportSettings]. Returns the new settings, or null if cancelled.
Future<ExportSettings?> showSettingsDialog(BuildContext context, ExportSettings current) {
  return showDialog<ExportSettings>(
    context: context,
    builder: (_) => _SettingsDialog(current),
  );
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog(this.initial);
  final ExportSettings initial;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial.debtorName);
  late final _code = TextEditingController(text: widget.initial.nbgClientCode);
  late final _street = TextEditingController(text: widget.initial.debtorStreet);
  late final _number = TextEditingController(text: widget.initial.debtorNumber);
  late final _city = TextEditingController(text: widget.initial.debtorCity);
  late final _remittance = TextEditingController(text: widget.initial.remittanceTemplate);
  late final Map<TargetBank, TextEditingController> _ibans = {
    for (final b in TargetBank.values)
      b: TextEditingController(text: formatIban(widget.initial.debtorIbans[b] ?? '')),
  };
  late String _paymentType = widget.initial.paymentType;
  late String _charges = widget.initial.chargeBearer;
  late String _purpose = widget.initial.purposeCode;

  @override
  void dispose() {
    for (final c in [_name, _code, _street, _number, _city, _remittance, ..._ibans.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop(ExportSettings(
      debtorName: _name.text.trim(),
      nbgClientCode: _code.text.trim().toUpperCase(),
      debtorCountry: widget.initial.debtorCountry,
      debtorStreet: _street.text.trim(),
      debtorNumber: _number.text.trim(),
      debtorCity: _city.text.trim(),
      debtorIbans: {for (final e in _ibans.entries) e.key: normalizeIban(e.value.text)},
      paymentType: _paymentType,
      chargeBearer: _charges,
      purposeCode: _purpose,
      remittanceTemplate: _remittance.text.trim(),
    ));
  }

  String? _ibanValidator(TargetBank bank, String? v) {
    final iban = normalizeIban(v ?? '');
    if (iban.isEmpty) return null; // optional until that bank is exported
    if (!isValidIban(iban)) return 'Μη έγκυρο IBAN';
    if (greekBankCode(iban) != bank.ibanBankCode) {
      return 'Δεν είναι IBAN ${bank.label} (κωδ. ${bank.ibanBankCode})';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget section(String title, String? help) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              if (help != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(help, style: t.bodySmall?.copyWith(color: AppColors.muted)),
                ),
            ],
          ),
        );

    Widget latinField(TextEditingController c, String label, {int max = 70, bool required = false}) {
      return TextFormField(
        controller: c,
        decoration: InputDecoration(labelText: label),
        maxLength: max,
        onChanged: (_) => setState(() {}),
        validator: (v) => required && (v == null || v.trim().isEmpty) ? 'Υποχρεωτικό' : null,
        buildCounter: (context, {required currentLength, required isFocused, maxLength}) {
          final latin = toSepaText(c.text);
          if (c.text.isEmpty || latin == c.text.trim()) return null;
          return Text('Στο αρχείο: $latin', style: t.bodySmall?.copyWith(color: AppColors.muted));
        },
      );
    }

    return AlertDialog(
      title: const Text('Ρυθμίσεις εξαγωγής'),
      content: SizedBox(
        width: 640,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Αποθηκεύονται μόνο σε αυτόν τον browser. Ελληνικοί χαρακτήρες μετατρέπονται '
                  'αυτόματα σε λατινικούς (ΕΛΟΤ 743), όπως απαιτεί η ΕΤΕ.',
                  style: t.bodySmall?.copyWith(color: AppColors.muted),
                ),
                section('Εντολέας', 'Κεφαλίδα του προτύπου ΕΤΕ (κελιά C1–C6).'),
                latinField(_name, 'Επωνυμία εντολέα', required: true),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 170,
                      child: TextFormField(
                        controller: _code,
                        decoration: const InputDecoration(
                          labelText: 'Κωδικός πελάτη ΕΤΕ',
                          helperText: '4 ψηφία ή SFU',
                        ),
                        validator: (v) => RegExp(r'^(\d{4}|SFU)$').hasMatch((v ?? '').trim().toUpperCase())
                            ? null
                            : '4 ψηφία ή SFU',
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: InputDecorator(
                        decoration: InputDecoration(labelText: 'Χώρα'),
                        child: Text('GR - GREECE'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: latinField(_street, 'Οδός', required: true)),
                    const SizedBox(width: 12),
                    Expanded(child: latinField(_number, 'Αριθμός', required: true)),
                  ],
                ),
                const SizedBox(height: 12),
                latinField(_city, 'Πόλη / Περιοχή', required: true),
                section(
                  'Λογαριασμοί χρέωσης εταιρείας',
                  'Ο λογαριασμός της εταιρείας σε κάθε τράπεζα από τον οποίο θα γίνουν οι πληρωμές.',
                ),
                for (final b in TargetBank.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextFormField(
                      controller: _ibans[b],
                      decoration: InputDecoration(
                        labelText: 'IBAN ${b.label}',
                        hintText: 'GR.. ${b.ibanBankCode}.. .... ....',
                      ),
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      validator: (v) => _ibanValidator(b, v),
                    ),
                  ),
                section('Παράμετροι πληρωμής', null),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _paymentType,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Είδος εργασίας (ΕΤΕ)'),
                        items: [
                          for (final e in ExportSettings.paymentTypes.entries)
                            DropdownMenuItem(value: e.key, child: Text(e.value)),
                        ],
                        onChanged: (v) => setState(() => _paymentType = v!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _charges,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Έξοδα (ChrgBr)'),
                        items: [
                          for (final e in ExportSettings.chargeBearers.entries)
                            DropdownMenuItem(value: e.key, child: Text(e.value)),
                        ],
                        onChanged: (v) => setState(() => _charges = v!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _purpose,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Κωδικός σκοπού (Purpose)'),
                  items: [
                    for (final e in ExportSettings.purposeCodes.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _purpose = v!),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _remittance,
                  maxLength: 140,
                  decoration: const InputDecoration(
                    labelText: 'Αιτιολογία πληρωμής',
                    helperText: 'Πεδία: {XAA} κωδικός πελάτη · {NAME} επωνυμία · {DATE} ημ/νία',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Άκυρο')),
        FilledButton(onPressed: _save, child: const Text('Αποθήκευση')),
      ],
    );
  }
}
