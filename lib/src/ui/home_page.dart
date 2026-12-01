import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../export/exporter.dart';
import '../model/report.dart';
import '../model/settings.dart';
import '../parser/pdf_items.dart';
import '../parser/report_parser.dart';
import '../platform/browser.dart';
import '../util/format.dart';
import 'app.dart';
import 'bank_card.dart';
import 'settings_dialog.dart';
import 'widgets.dart';

const _settingsKey = 'tameio.settings.v1';
const _templateAsset = 'assets/templates/nbg_payments_template.xltx';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late ExportSettings _settings = ExportSettings.decode(loadLocal(_settingsKey));
  late final WindowFileDrop _drop = WindowFileDrop(
    onHover: (h) => setState(() => _dragging = h),
    onDrop: _process,
  );

  bool _dragging = false;
  bool _busy = false;
  String? _error;
  String? _fileName;
  ParsedReport? _report;
  DateTime _executionDate = dateOnly(DateTime.now());
  Uint8List? _template;

  @override
  void initState() {
    super.initState();
    _drop.attach();
  }

  @override
  void dispose() {
    _drop.detach();
    super.dispose();
  }

  // ---- actions --------------------------------------------------------------

  Future<void> _pick() async {
    final f = await pickPdfFile();
    if (f != null) await _process(f);
  }

  Future<void> _process(PickedFile file) async {
    if (!file.name.toLowerCase().endsWith('.pdf')) {
      setState(() => _error = 'Το αρχείο «${file.name}» δεν είναι PDF.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final json = await extractPdfTextJson(file.bytes);
      final doc = PdfDocumentText.fromJsonString(json);
      if (doc.pages.every((p) => p.items.isEmpty)) {
        throw const FormatException(
          'Το PDF δεν περιέχει κείμενο (ίσως είναι σαρωμένη εικόνα). '
          'Χρησιμοποιήστε το PDF όπως εξάγεται από το σύστημα.',
        );
      }
      final report = ReportParser().parse(doc);
      if (report.recordCount == 0) {
        throw const FormatException(
          'Δεν βρέθηκαν αιτήσεις στο αρχείο. Βεβαιωθείτε ότι είναι η αναφορά '
          '«Αιτήσεις καταθέσεων σε πελάτες».',
        );
      }
      final today = dateOnly(DateTime.now());
      final reportDate = report.paymentDateFrom;
      setState(() {
        _report = report;
        _fileName = file.name;
        _executionDate = reportDate != null && reportDate.isAfter(today) ? reportDate : today;
      });
    } on FormatException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail('Αποτυχία ανάγνωσης του PDF: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Errors show in the intake card, or as a snackbar over existing results.
  void _fail(String message) {
    if (_report != null) {
      _toast(message, error: true);
    } else {
      setState(() => _error = message);
    }
  }

  void _reset() => setState(() {
        _report = null;
        _fileName = null;
        _error = null;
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
    if (d != null) setState(() => _executionDate = d);
  }

  Future<ExportFile?> _build(TargetBank bank) async {
    final section = _report?.sectionFor(bank);
    if (section == null) return null;
    if (bank == TargetBank.nbg && _template == null) {
      try {
        _template = (await rootBundle.load(_templateAsset)).buffer.asUint8List();
      } catch (_) {
        throw StateError('Λείπει το πρότυπο της ΕΤΕ από την εφαρμογή '
            '($_templateAsset). Δείτε το assets/templates/README.md.');
      }
    }
    return Exporter(nbgTemplate: _template ?? Uint8List(0)).export(
      section: section,
      settings: _settings,
      executionDate: _executionDate,
    );
  }

  Future<void> _export(TargetBank bank) async {
    try {
      final f = await _build(bank);
      if (f == null) return;
      downloadBytes(f.bytes, f.fileName, f.mimeType);
      _toast('${f.fileName}: ${f.count} πληρωμές, ${formatCents(f.totalCents)} €');
    } catch (e) {
      _toast('Σφάλμα εξαγωγής ${bank.label}: $e', error: true);
    }
  }

  Future<void> _exportAll() async {
    final ready = _readyBanks;
    for (final b in ready) {
      await _export(b);
      // Browsers throttle bursts of downloads; space them out a little.
      await Future<void>.delayed(const Duration(milliseconds: 600));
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
          if ((_report?.sectionFor(b)?.included.isNotEmpty ?? false) &&
              (_report?.sectionFor(b)?.missingAmount.isEmpty ?? false) &&
              _settings.problemsFor(b).isEmpty)
            b,
      ];

  // ---- UI -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return Scaffold(
      body: Stack(
        children: [
          Column(
            children: [
              _TopBar(
                onSettings: _openSettings,
                onNewFile: report != null ? _reset : null,
                settingsIncomplete: _settings.problemsFor(TargetBank.nbg).isNotEmpty,
              ),
              SizedBox(height: 3, child: _busy ? const LinearProgressIndicator() : null),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1240),
                      child: report == null ? _intake() : _results(report),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_dragging) const _DropOverlay(),
        ],
      ),
    );
  }

  Widget _intake() {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[
          Notice(tone: Tone.error, children: [Text(_error!)]),
          const SizedBox(height: 16),
        ],
        Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _busy ? null : _pick,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 24),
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
                      'Σύρετε εδώ το PDF «Αιτήσεις καταθέσεων σε πελάτες»',
                      style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text('ή', style: t.bodyMedium?.copyWith(color: AppColors.muted)),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _pick,
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Επιλογή αρχείου'),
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
          children: const [
            _HowItWorks(
              icon: Icons.lock_outline,
              title: 'Τοπική επεξεργασία',
              text: 'Το PDF διαβάζεται μέσα στον browser. Τίποτα δεν αποστέλλεται σε διακομιστή.',
            ),
            _HowItWorks(
              icon: Icons.account_balance_outlined,
              title: 'Ένα αρχείο ανά τράπεζα',
              text: 'Eurobank, Alpha Bank και Εθνική. Οι υπόλοιπες τράπεζες '
                  '(π.χ. Πειραιώς, Snappi) εμφανίζονται αλλά δεν εξάγονται.',
            ),
            _HowItWorks(
              icon: Icons.rule_rounded,
              title: 'Έλεγχοι',
              text: 'Παραλείπονται οι αιτήσεις «ΑΚ.». Κάθε IBAN ελέγχεται (mod-97) και τα σύνολα '
                  'συγκρίνονται με τα σύνολα της αναφοράς.',
            ),
          ],
        ),
      ],
    );
  }

  Widget _results(ParsedReport report) {
    final t = Theme.of(context).textTheme;
    final today = dateOnly(DateTime.now());
    final ready = _readyBanks;
    final skipped = report.skippedSections;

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
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_fileName ?? '',
                              overflow: TextOverflow.ellipsis,
                              style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                          Text('${report.pageCount} σελίδες · ${report.recordCount} αιτήσεις',
                              style: t.bodySmall?.copyWith(color: AppColors.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
                Stat(
                  label: 'Ημ/νία πληρωμών (αναφορά)',
                  value: report.paymentDateFrom == null ? '—' : formatGreekDate(report.paymentDateFrom!),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Ημ/νία εκτέλεσης στο αρχείο',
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
                                : 'Πρότυπο Excel (.xltx)',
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
        if (report.warnings.isNotEmpty) ...[
          const SizedBox(height: 12),
          Notice(
            tone: Tone.error,
            children: [
              Text('Ελέγξτε την αναφορά πριν την εξαγωγή:',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              for (final w in report.warnings) Text('• $w'),
            ],
          ),
        ],
        for (final bank in TargetBank.values) ...[
          const SizedBox(height: 20),
          BankCard(
            bank: bank,
            section: report.sectionFor(bank),
            settingsProblems: _settings.problemsFor(bank),
            fileFormat: _settings.fileFormat,
            onChanged: () => setState(() {}),
            onExport: () => _export(bank),
            onOpenSettings: _openSettings,
          ),
        ],
        if (skipped.isNotEmpty) ...[
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Τράπεζες που δεν εξάγονται',
                      style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  for (final s in skipped)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          const Icon(Icons.remove_circle_outline, size: 16, color: AppColors.muted),
                          const SizedBox(width: 8),
                          Expanded(child: Text(s.heading)),
                          Text(
                            '${s.records.length} αιτήσεις · ${formatCents(s.parsedTotalCents)} €',
                            style: const TextStyle(color: AppColors.muted, fontFeatures: tabularFigures),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSettings, required this.onNewFile, required this.settingsIncomplete});

  final VoidCallback onSettings;
  final VoidCallback? onNewFile;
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
                    Text('Καταθέσεις σε πελάτες → Αρχεία SEPA',
                        style: t.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                    Text('Ταμείο · ISO 20022 pain.001',
                        style: t.bodySmall?.copyWith(color: Colors.white70)),
                  ],
                ),
              ),
              if (onNewFile != null)
                TextButton.icon(
                  onPressed: onNewFile,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Νέο αρχείο'),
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
                'Αφήστε το PDF εδώ',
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
