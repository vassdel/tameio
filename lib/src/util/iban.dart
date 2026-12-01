/// IBAN helpers (ISO 13616): normalisation, length table, mod-97 check.
library;

/// Official IBAN lengths for SEPA countries (+ a few common neighbours).
const Map<String, int> ibanLengths = {
  'AD': 24, 'AT': 20, 'BE': 16, 'BG': 22, 'CH': 21, 'CY': 28, 'CZ': 24,
  'DE': 22, 'DK': 18, 'EE': 20, 'ES': 24, 'FI': 18, 'FR': 27, 'GB': 22,
  'GI': 23, 'GR': 27, 'HR': 21, 'HU': 28, 'IE': 22, 'IS': 26, 'IT': 27,
  'LI': 21, 'LT': 20, 'LU': 20, 'LV': 21, 'MC': 27, 'MT': 31, 'NL': 18,
  'NO': 15, 'PL': 28, 'PT': 25, 'RO': 24, 'SE': 24, 'SI': 19, 'SK': 24,
  'SM': 27, 'VA': 22, 'GG': 22, 'JE': 22, 'IM': 22, 'AL': 28, 'RS': 22,
  'ME': 22, 'MK': 19, 'TR': 26,
};

/// Greek bank codes (IBAN positions 5–7) → short bank name.
const Map<String, String> greekBankCodes = {
  '011': 'ΕΘΝΙΚΗ',
  '014': 'ALPHA',
  '017': 'ΠΕΙΡΑΙΩΣ',
  '026': 'EUROBANK',
  '016': 'ATTICA',
  '128': 'SNAPPI',
};

/// Uppercase and strip spaces.
String normalizeIban(String raw) => raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// Expected length for the IBAN's country, or null if unknown.
int? expectedIbanLength(String iban) {
  if (iban.length < 2) return null;
  return ibanLengths[iban.substring(0, 2).toUpperCase()];
}

/// True when [raw] is a structurally valid IBAN with a correct check digit.
bool isValidIban(String raw) {
  final iban = normalizeIban(raw);
  if (!RegExp(r'^[A-Z]{2}\d{2}[A-Z0-9]{10,30}$').hasMatch(iban)) return false;
  final expected = expectedIbanLength(iban);
  if (expected != null && iban.length != expected) return false;
  final rearranged = iban.substring(4) + iban.substring(0, 4);
  var remainder = 0;
  for (final code in rearranged.codeUnits) {
    final digits = code >= 65 ? (code - 55).toString() : String.fromCharCode(code);
    for (final d in digits.codeUnits) {
      remainder = (remainder * 10 + (d - 48)) % 97;
    }
  }
  return remainder == 1;
}

/// Greek 3-digit bank code of a GR IBAN, else null.
String? greekBankCode(String iban) {
  final n = normalizeIban(iban);
  if (n.length < 7 || !n.startsWith('GR')) return null;
  return n.substring(4, 7);
}

/// Groups of four for display: "GR16 0110 1250 ...".
String formatIban(String iban) {
  final n = normalizeIban(iban);
  final b = StringBuffer();
  for (var i = 0; i < n.length; i += 4) {
    if (i > 0) b.write(' ');
    b.write(n.substring(i, i + 4 > n.length ? n.length : i + 4));
  }
  return b.toString();
}
