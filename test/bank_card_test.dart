import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tameio/src/model/report.dart';
import 'package:tameio/src/model/settings.dart';
import 'package:tameio/src/ui/bank_card.dart';

import 'report_parser_test.dart' show parseFixture;

void main() {
  Future<void> pump(WidgetTester tester, TargetBank bank, {VoidCallback? onExportXml}) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BankCard(
            bank: bank,
            section: parseFixture(bank).sectionFor(bank),
            fileName: 'report.pdf',
            settingsProblems: const [],
            fileFormat: ExportFormat.xlsx,
            onChanged: () {},
            onExport: () {},
            onExportXml: onExportXml,
            onOpenSettings: () {},
            onPickFile: () {},
            onRemove: () {},
          ),
        ),
      ),
    ));
  }

  testWidgets('Alpha card offers the XML export next to the Excel one', (tester) async {
    var taps = 0;
    await pump(tester, TargetBank.alpha, onExportXml: () => taps++);
    expect(find.text('Εξαγωγή XLSX'), findsOneWidget);
    expect(find.text('Εξαγωγή XML'), findsOneWidget);
    await tester.tap(find.text('Εξαγωγή XML'));
    expect(taps, 1);
  });

  testWidgets('other banks have no XML button', (tester) async {
    await pump(tester, TargetBank.eurobank);
    expect(find.text('Εξαγωγή XLSX'), findsOneWidget);
    expect(find.text('Εξαγωγή XML'), findsNothing);
  });
}
