import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../export/exporter.dart';
import '../model/report.dart';
import '../model/settings.dart';
import '../parser/pdf_items.dart';
import '../parser/report_parser.dart';
import '../platform/platform.dart';
import '../util/format.dart';
import 'app.dart';
import 'bank_card.dart';
import 'settings_dialog.dart';
import 'widgets.dart';

const _settingsKey = 'tameio.settings.v1';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

/// One bank's loaded PDF.
class _Loaded {
  _Loaded({
    required this.fileName,
    required this.section,
    required this.paymentDate,
    required this.pageCount,
    required this.warnings,
  });

  final String fileName;
  final BankSection section;
  final DateTime? paymentDate;
  final int pageCount;
  final List<String> warnings;
}

class _HomePageState extends State<HomePage> {
  late ExportSettings _settings = ExportSettings.decode(loadLocal(_settingsKey));
  bool _dragging = false;
  bool _busy = false;

  /// Files of the last pick/drop that could not be used.
  List<String> _errors = const [];

  /// Up to one PDF per bank; the bank is read from the PDF itself.
  final Map<TargetBank, _Loaded> _loaded = {};
  DateTime _executionDate = dateOnly(DateTime.now());
  bool _dateChosen = false;
  final Map<TargetBank, Uint8List> _templates = {};

  // ---- actions --------------------------------------------------------------

  Future<void> _pick() async {
    final files = await pickPdfFiles();
    if (files.isNotEmpty) await _addFiles(files);
  }

  Future<void> _addFiles(List<PickedFile> files) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const [];
    });
    final errors = <String>[];
    final done = <String>[];
    for (final file in files) {
      try {
        final report = await _read(file);
        for (final bank in TargetBank.values) {
          final section = report.sectionFor(bank);
          if (section == null) continue;
          final previous = _loaded[bank];
          _loaded[bank] = _Loaded(
            fileName: file.name,
            section: section,
            paymentDate: section.records.firstOrNull?.paymentDate ?? report.paymentDateFrom,
            pageCount: report.pageCount,
            warnings: report.warnings,
          );
          done.add('${bank.label}: «${file.name}», ${section.records.length} πληρωμές'
              '${previous == null ? '' : ' (αντικατέστησε το «${previous.fileName}»)'}');
        }
        for (final s in report.skippedSections) {
          errors.add('«${file.name}»: η τράπεζα «${s.heading}» δεν εξάγεται '
              '(μόνο ${TargetBank.values.map((b) => b.label).join(', ')}).');
        }
      } on FormatException catch (e) {
        errors.add('«${file.name}»: ${e.message}');
      } catch (e) {
        errors.add('«${file.name}»: αποτυχία ανάγνωσης του PDF ($e).');
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _errors = errors;
      _syncExecutionDate();
    });
    if (done.isNotEmpty) _toast(done.join('\n'));
  }

  Future<ParsedReport> _read(PickedFile file) async {
    if (!file.name.toLowerCase().endsWith('.pdf')) {
      throw const FormatException('δεν είναι PDF.');
    }
    final doc = PdfDocumentText.fromJsonString(await extractPdfTextJson(file.bytes));
    if (doc.pages.every((p) => p.items.isEmpty)) {
      throw const FormatException(
        'Το PDF δεν περιέχει κείμενο (ίσως είναι σαρωμένη εικόνα). '
        'Χρησιμοποιήστε το PDF όπως εξάγεται από το σύστημα.',
      );
    }
    final report = ReportParser().parse(doc);
    if (report.recordCount == 0) {
      throw const FormatException(
        'Δεν βρέθηκαν πληρωμές. Βεβαιωθείτε ότι είναι η αναφορά πληρωμών μιας τράπεζας '
        '(στήλες ΧΑΑ, ΥΠΟΚ., ΟΝΟΜΑΤΟΠΩΝΥΜΟ, ΛΟΓΑΡΙΑΣΜΟΣ, ΠΛΗΡΩΜΗ).',
      );
    }
    return report;
  }

  List<DateTime> get _paymentDates =>
      {for (final l in _loaded.values) if (l.paymentDate != null) l.paymentDate!}.toList()..sort();

  /// Until the user picks a date: the reports' (latest) date, never the past.
  void _syncExecutionDate() {
    if (_dateChosen) return;
    final today = dateOnly(DateTime.now());
    final dates = _paymentDates;
    _executionDate = dates.isNotEmpty && dates.last.isAfter(today) ? dates.last : today;
  }

  void _remove(TargetBank bank) => setState(() {
        _loaded.remove(bank);
        if (_loaded.isEmpty) _dateChosen = false;
        _syncExecutionDate();
      });

  void _reset() => setState(() {
        _loaded.clear();
        _errors = const [];
        _dateChosen = false;
        _syncExecutionDate();
      });

  Future<void> _openSettings() async {
    final s = await showSettingsDialog(context, _settings);
    if (s == null) return;
    saveLocal(_settingsKey, s.encode());
    setState(() => _settings = s);
  }

  Future<void> _pickDate() async {
    final today = dateOnly(DateTime.now());
    final d = await showDatePicker(
      context: context,
      initialDate: _executionDate.isBefore(today) ? today : _executionDate,
      firstDate: today,
      lastDate: today.add(const Duration(days: 90)),
      helpText: 'Ημερομηνία εκτέλεσης',
    );
    if (d != null) {
      setState(() {
        _executionDate = d;
        _dateChosen = true;
      });
    }
  }

  Future<ExportFile?> _build(TargetBank bank, {bool alphaXml = false}) async {
    final section = _loaded[bank]?.section;
    if (section == null) return null;
    final asset = alphaXml ? null : Exporter.templateAssets[bank];
    if (asset != null && !_templates.containsKey(bank)) {
      try {
        _templates[bank] = (await rootBundle.load(asset)).buffer.asUint8List();
      } catch (_) {
        // Not bundled: the exporter reports which template is missing.
      }
    }
    return Exporter(templates: _templates).export(
      section: section,
      settings: _settings,
      executionDate: _executionDate,
      alphaXml: alphaXml,
    );
  }

  Future<void> _export(TargetBank bank, {bool alphaXml = false}) async {
    try {
      final f = await _build(bank, alphaXml: alphaXml);
      if (f == null) return;
      final saved = await saveFile(OutputFile(f.fileName, f.bytes, f.mimeType));
      if (!saved) return;
      // Alpha ignores the date inside the XML file: remind the user to set it.
      final setDate = alphaXml && _executionDate.isAfter(dateOnly(DateTime.now()))
          ? ' · Ορίστε ημερομηνία εκτέλεσης ${formatGreekDate(_executionDate)} στο Alpha Web Banking: '
              'το XML δεν τη μεταφέρει.'
          : '';
      _toast('${f.fileName}: ${f.count} πληρωμές, ${formatCents(f.totalCents)} €$setDate');
    } catch (e) {
      _toast('Σφάλμα εξαγωγής ${bank.label}: $e', error: true);
    }
  }

  Future<void> _exportAll() async {
    final files = <OutputFile>[];
    try {
      for (final b in _readyBanks) {
        final f = await _build(b);
        if (f != null) files.add(OutputFile(f.fileName, f.bytes, f.mimeType));
      }
      if (files.isEmpty) return;
      final where = await saveFiles(files);
      if (where == null) return;
      _toast(where.isEmpty
          ? 'Λήψη ${files.length} αρχείων: ${files.map((f) => f.name).join(', ')}'
          : 'Αποθηκεύτηκαν ${files.length} αρχεία στο $where');
    } catch (e) {
      _toast('Σφάλμα εξαγωγής: $e', error: true);
    }
  }

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppColors.error : null,
      behavior: SnackBarBehavior.floating,
      width: 560,
    ));
  }

  List<TargetBank> get _readyBanks => [
        for (final b in TargetBank.values)
          if ((_loaded[b]?.section.included.isNotEmpty ?? false) &&
              (_loaded[b]?.section.missingAmount.isEmpty ?? false) &&
              _settings.problemsFor(b).isEmpty)
            b,
      ];

  // ---- UI -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FileDropRegion(
        onHover: (h) => setState(() => _dragging = h),
        onDrop: _addFiles,
        child: Stack(
          children: [
            Column(
              children: [
                _TopBar(
                  onSettings: _openSettings,
                  onClear: _loaded.isNotEmpty ? _reset : null,
                  settingsIncomplete: _settings.problemsFor(TargetBank.nbg).isNotEmpty,
                ),
                SizedBox(height: 3, child: _busy ? const LinearProgressIndicator() : null),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1240),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_errors.isNotEmpty) ...[
                              Notice(
                                tone: Tone.error,
                                action: IconButton(
                                  tooltip: 'Κλείσιμο',
                                  onPressed: () => setState(() => _errors = const []),
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                                children: [for (final e in _errors) Text(e)],
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (_loaded.isEmpty) _intake() else _results(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_dragging) const _DropOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _intake() {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _busy ? null : _pick,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Column(
                children: [
                  if (_busy) ...[
                    const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3)),
                    const SizedBox(height: 20),
                    Text('Ανάγνωση PDF…', style: t.titleMedium),
                  ] else ...[
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: AppColors.navy.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.upload_file_rounded, size: 36, color: AppColors.navy),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Σύρετε εδώ τα PDF πληρωμών: έως 3, ένα ανά τράπεζα',
                      style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${TargetBank.values.map((b) => b.label).join(' · ')}. '
                      'Μαζί ή ένα-ένα· η τράπεζα αναγνωρίζεται από το περιεχόμενο κάθε αρχείου.',
                      style: t.bodyMedium?.copyWith(color: AppColors.muted),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _pick,
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Επιλογή αρχείων'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            const _HowItWorks(
              icon: Icons.lock_outline,
              title: 'Τοπική επεξεργασία',
              text: localProcessingHint,
            ),
            const _HowItWorks(
              icon: Icons.account_balance_outlined,
              title: 'Ένα PDF και ένα αρχείο ανά τράπεζα',
              text: 'Κάθε PDF αφορά μία τράπεζα: Εθνική, Eurobank ή Alpha Bank. '
                  'Δεν χρειάζονται και τα τρία· εξάγονται όσες τράπεζες έχουν PDF.',
            ),
            const _HowItWorks(
              icon: Icons.rule_rounded,
              title: 'Έλεγχοι',
              text: 'Κάθε IBAN ελέγχεται (mod-97) και το άθροισμα των γραμμών '
                  'συγκρίνεται με το «ΣΥΝΟΛΟ» της αναφοράς.',
            ),
          ],
        ),
      ],
    );
  }

  Widget _results() {
    final t = Theme.of(context).textTheme;
    final today = dateOnly(DateTime.now());
    final ready = _readyBanks;
    final dates = _paymentDates;
    final lines = _loaded.values.fold(0, (a, l) => a + l.section.records.length);
    final warnings = [
      for (final bank in TargetBank.values)
        for (final w in _loaded[bank]?.warnings ?? const <String>[]) '«${_loaded[bank]!.fileName}»: $w',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Summary strip.
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Wrap(
              spacing: 36,
              runSpacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.picture_as_pdf_outlined, color: AppColors.error),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${_loaded.length} από ${TargetBank.values.length} PDF',
                            style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                        Text('$lines πληρωμές', style: t.bodySmall?.copyWith(color: AppColors.muted)),
                      ],
                    ),
                  ],
                ),
                Stat(
                  label: 'Ημ/νία πληρωμών (αναφορά)',
                  value: dates.isEmpty ? '—' : dates.map(formatGreekDate).join(' · '),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Ημ/νία εκτέλεσης στα αρχεία',
                        style: t.labelSmall?.copyWith(color: AppColors.muted)),
                    TextButton.icon(
                      onPressed: _pickDate,
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                      icon: const Icon(Icons.event_outlined, size: 18),
                      label: Text(formatGreekDate(_executionDate),
                          style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Μορφή αρχείου', style: t.labelSmall?.copyWith(color: AppColors.muted)),
                    const SizedBox(height: 4),
                    SegmentedButton<ExportFormat>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: [
                        for (final f in ExportFormat.values)
                          ButtonSegment(
                            value: f,
                            label: Text(f.label),
                            tooltip: f == ExportFormat.xlsx
                                ? 'Βιβλίο εργασίας Excel (.xlsx)'
                                : 'Πρότυπο Excel (.xltx) — η ΕΤΕ εξάγεται πάντα ως .xlsx',
                          ),
                      ],
                      selected: {_settings.fileFormat},
                      onSelectionChanged: (s) {
                        setState(() => _settings.fileFormat = s.single);
                        saveLocal(_settingsKey, _settings.encode());
                      },
                    ),
                  ],
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pick,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Προσθήκη PDF'),
                ),
                FilledButton.tonalIcon(
                  onPressed: ready.isEmpty ? null : _exportAll,
                  icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                  label: Text('Λήψη όλων (${ready.length})'),
                ),
              ],
            ),
          ),
        ),
        if (_executionDate.isBefore(today)) ...[
          const SizedBox(height: 12),
          const Notice(
            tone: Tone.warn,
            children: [Text('Η ημερομηνία εκτέλεσης είναι στο παρελθόν· η τράπεζα θα απορρίψει το αρχείο.')],
          ),
        ],
        if (dates.length > 1) ...[
          const SizedBox(height: 12),
          const Notice(
            tone: Tone.warn,
            children: [
              Text('Τα PDF έχουν διαφορετικές ημερομηνίες πληρωμής. '
                  'Όλα τα αρχεία γράφονται με την ίδια ημερομηνία εκτέλεσης.'),
            ],
          ),
        ],
        if (warnings.isNotEmpty) ...[
          const SizedBox(height: 12),
          Notice(
            tone: Tone.error,
            children: [
              const Text('Ελέγξτε τις αναφορές πριν την εξαγωγή:',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              for (final w in warnings) Text('• $w'),
            ],
          ),
        ],
        for (final bank in TargetBank.values) ...[
          const SizedBox(height: 20),
          BankCard(
            bank: bank,
            section: _loaded[bank]?.section,
            fileName: _loaded[bank]?.fileName,
            settingsProblems: _settings.problemsFor(bank),
            fileFormat: _settings.formatFor(bank),
            onChanged: () => setState(() {}),
            onExport: () => _export(bank),
            onExportXml: bank == TargetBank.alpha ? () => _export(bank, alphaXml: true) : null,
            onOpenSettings: _openSettings,
            onPickFile: _busy ? null : _pick,
            onRemove: () => _remove(bank),
          ),
        ],
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSettings, required this.onClear, required this.settingsIncomplete});

  final VoidCallback onSettings;
  final VoidCallback? onClear;
  final bool settingsIncomplete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
      color: AppColors.navy,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.swap_horiz_rounded, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Πληρωμές προς πελάτες → Αρχεία SEPA',
                        style: t.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                    Text('Ταμείο · ISO 20022 pain.001',
                        style: t.bodySmall?.copyWith(color: Colors.white70)),
                  ],
                ),
              ),
              if (onClear != null)
                TextButton.icon(
                  onPressed: onClear,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Καθαρισμός'),
                ),
              const SizedBox(width: 8),
              Badge(
                isLabelVisible: settingsIncomplete,
                backgroundColor: Colors.amber,
                smallSize: 9,
                child: OutlinedButton.icon(
                  onPressed: onSettings,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                  ),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Ρυθμίσεις'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: 396,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.navy),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(text, style: t.bodySmall?.copyWith(color: AppColors.muted, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          color: AppColors.navy.withValues(alpha: 0.12),
          padding: const EdgeInsets.all(24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.navy, width: 2),
              borderRadius: BorderRadius.circular(16),
              color: Colors.white.withValues(alpha: 0.6),
            ),
            child: Center(
              child: Text(
                'Αφήστε τα PDF εδώ',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
