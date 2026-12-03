/// Text helpers.
library;

final _control = RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]');

/// Clean-up for exported values. The text keeps its language (Greek stays
/// Greek); only invisible control characters are removed, whitespace is
/// collapsed and the value is cut to [maxLength] characters.
String cleanText(String input, {int? maxLength}) {
  var s = input.replaceAll(_control, '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (maxLength != null && s.runes.length > maxLength) {
    s = String.fromCharCodes(s.runes.take(maxLength)).trimRight();
  }
  return s;
}

const _lookalikes = {
  'Ά': 'A', 'Έ': 'E', 'Ή': 'H', 'Ί': 'I', 'Ό': 'O', 'Ύ': 'Y', 'Ώ': 'Ω',
  'Α': 'A', 'Β': 'B', 'Ε': 'E', 'Ζ': 'Z', 'Η': 'H', 'Ι': 'I', 'Κ': 'K',
  'Μ': 'M', 'Ν': 'N', 'Ο': 'O', 'Ρ': 'P', 'Τ': 'T', 'Υ': 'Y', 'Χ': 'X',
};

/// Key for comparing labels only (never for output): upper case, no accents,
/// and Greek letters that look like Latin ones written as Latin. The reports
/// mix the two alphabets, e.g. «EΘΝΙΚΗ» with a Latin E and «XAA» in Latin.
String foldLookalikes(String s) {
  final b = StringBuffer();
  for (final r in s.toUpperCase().runes) {
    final c = String.fromCharCode(r);
    b.write(_lookalikes[c] ?? c);
  }
  return b.toString();
}
