import 'package:flutter/material.dart';

import 'app.dart';

const tabularFigures = [FontFeature.tabularFigures()];

enum Tone { ok, warn, error, neutral }

extension on Tone {
  Color get fg => switch (this) {
        Tone.ok => AppColors.ok,
        Tone.warn => AppColors.warn,
        Tone.error => AppColors.error,
        Tone.neutral => AppColors.muted,
      };
  Color get bg => switch (this) {
        Tone.ok => AppColors.okBg,
        Tone.warn => AppColors.warnBg,
        Tone.error => AppColors.errorBg,
        Tone.neutral => AppColors.neutralBg,
      };
}

/// Small rounded label, e.g. status «ΕΝ.» / «ΑΚ.».
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.tone = Tone.neutral, this.icon});

  final String text;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: tone.fg),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(color: tone.fg, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Full-width message strip.
class Notice extends StatelessWidget {
  const Notice({super.key, required this.tone, required this.children, this.icon, this.action});

  final Tone tone;
  final IconData? icon;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon ??
                switch (tone) {
                  Tone.ok => Icons.check_circle_outline,
                  Tone.warn => Icons.warning_amber_rounded,
                  Tone.error => Icons.error_outline,
                  Tone.neutral => Icons.info_outline,
                },
            color: tone.fg,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DefaultTextStyle.merge(
              style: TextStyle(color: tone.fg.withValues(alpha: 0.95), height: 1.35),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 12), action!],
        ],
      ),
    );
  }
}

/// Label above a value, used in summary strips.
class Stat extends StatelessWidget {
  const Stat({super.key, required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: t.labelSmall?.copyWith(color: AppColors.muted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: t.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: valueColor,
            fontFeatures: tabularFigures,
          ),
        ),
      ],
    );
  }
}
