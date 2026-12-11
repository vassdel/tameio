import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'login_page.dart';

/// Brand-neutral palette for an internal finance tool.
abstract final class AppColors {
  static const navy = Color(0xFF1D3557);
  static const background = Color(0xFFF4F6F9);
  static const border = Color(0xFFDCE2EA);
  static const muted = Color(0xFF5B6B80);
  static const ok = Color(0xFF1B7F4B);
  static const okBg = Color(0xFFE3F4EA);
  static const warn = Color(0xFF9A5B00);
  static const warnBg = Color(0xFFFFF3DC);
  static const error = Color(0xFFB3261E);
  static const errorBg = Color(0xFFFCE8E6);
  static const neutralBg = Color(0xFFEEF1F5);
}

class TameioApp extends StatelessWidget {
  const TameioApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.navy,
      primary: AppColors.navy,
      surface: Colors.white,
      error: AppColors.error,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'NotoSans',
      scaffoldBackgroundColor: AppColors.background,
      visualDensity: VisualDensity.compact,
    );
    return MaterialApp(
      title: 'Ταμείο · Καταθέσεις σε πελάτες → SEPA',
      debugShowCheckedModeBanner: false,
      locale: const Locale('el', 'GR'),
      supportedLocales: const [Locale('el', 'GR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: base.copyWith(
        cardTheme: const CardThemeData(
          color: Colors.white,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
            side: BorderSide(color: AppColors.border),
          ),
        ),
        dividerTheme: const DividerThemeData(color: AppColors.border, space: 1, thickness: 1),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          isDense: true,
        ),
        tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 300)),
        dataTableTheme: DataTableThemeData(
          headingTextStyle: base.textTheme.labelMedium?.copyWith(
            color: AppColors.muted,
            fontWeight: FontWeight.w600,
          ),
          headingRowHeight: 40,
          dataRowMinHeight: 52,
          dataRowMaxHeight: 64,
          horizontalMargin: 16,
          columnSpacing: 20,
        ),
      ),
      home: const AuthGate(),
    );
  }
}
