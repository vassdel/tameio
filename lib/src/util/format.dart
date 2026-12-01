/// Number/date helpers. Money is kept as integer cents everywhere to avoid
/// floating-point rounding; it is converted to a decimal only when written.
library;

final _greekAmount = RegExp(r'^-?\d{1,3}(?:\.\d{3})*,\d{2}$|^-?\d+,\d{2}$');

bool isGreekAmount(String s) => _greekAmount.hasMatch(s.trim());

/// "190.000,00" → 19000000 (cents). Returns null if not an amount.
int? parseGreekAmountCents(String s) {
  final t = s.trim();
  if (!isGreekAmount(t)) return null;
  final negative = t.startsWith('-');
  final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
  final v = int.parse(digits);
  return negative ? -v : v;
}

/// Lenient user input: accepts "1500", "1.500,50", "1500,5", "1500.50".
int? parseUserAmountCents(String s) {
  var t = s.trim().replaceAll(' ', '').replaceAll('€', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', ''); // "1.500" = χίλια πεντακόσια
  }
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  final whole = int.parse(m.group(1)!);
  final frac = (m.group(2) ?? '0').padRight(2, '0');
  return whole * 100 + int.parse(frac);
}

/// 19000000 → "190.000,00"
String formatCents(int cents, {bool withEuro = false}) {
  final negative = cents < 0;
  final abs = cents.abs();
  final whole = (abs ~/ 100).toString();
  final frac = (abs % 100).toString().padLeft(2, '0');
  final b = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write('.');
    b.write(whole[i]);
  }
  final s = '${negative ? '-' : ''}$b,$frac';
  return withEuro ? '$s €' : s;
}

/// 19000000 → "190000.00" (invariant, for XML / file values).
String centsToDecimalString(int cents) {
  final abs = cents.abs();
  return '${cents < 0 ? '-' : ''}${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

final _shortDate = RegExp(r'^(\d{2})/(\d{2})/(\d{2}|\d{4})$');

bool isShortDate(String s) => _shortDate.hasMatch(s.trim());

/// "01/12/26" or "01/12/2026" → DateTime(2026, 12, 1).
DateTime? parseGreekDate(String s) {
  final m = _shortDate.firstMatch(s.trim());
  if (m == null) return null;
  final d = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  var y = int.parse(m.group(3)!);
  if (y < 100) y += 2000;
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  return DateTime(y, mo, d);
}

String two(int v) => v.toString().padLeft(2, '0');

/// DateTime → "01/12/2026"
String formatGreekDate(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';

/// DateTime → "2026-12-01" (ISO 8601, as required by pain.001 / NBG template)
String formatIsoDate(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// DateTime → "20261201"
String formatCompactDate(DateTime d) => '${d.year}${two(d.month)}${two(d.day)}';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
