/// Greek → Latin transliteration (ELOT 743, the scheme used on Greek
/// passports) and sanitising to the SEPA / NBG allowed character set:
///   a-z A-Z 0-9 / - ? : ( ) . , ' + space
library;

const _base = <String, String>{
  'Α': 'A', 'Β': 'V', 'Γ': 'G', 'Δ': 'D', 'Ε': 'E', 'Ζ': 'Z', 'Η': 'I',
  'Θ': 'TH', 'Ι': 'I', 'Κ': 'K', 'Λ': 'L', 'Μ': 'M', 'Ν': 'N', 'Ξ': 'X',
  'Ο': 'O', 'Π': 'P', 'Ρ': 'R', 'Σ': 'S', 'Τ': 'T', 'Υ': 'Y', 'Φ': 'F',
  'Χ': 'CH', 'Ψ': 'PS', 'Ω': 'O',
};

/// Accented / dialytika forms → base letter, plus a flag for dialytika.
const _accents = <String, String>{
  'Ά': 'Α', 'Έ': 'Ε', 'Ή': 'Η', 'Ί': 'Ι', 'Ό': 'Ο', 'Ύ': 'Υ', 'Ώ': 'Ω',
  'Ϊ': 'Ι', 'Ϋ': 'Υ', 'ΐ': 'Ι', 'ΰ': 'Υ', 'ς': 'Σ',
};
const _dialytika = {'Ϊ', 'Ϋ', 'ΐ', 'ΰ', 'ϊ', 'ϋ'};

/// Letters after which ΑΥ/ΕΥ/ΗΥ become AF/EF/IF (voiceless consonants).
const _voiceless = {'Θ', 'Κ', 'Ξ', 'Π', 'Σ', 'Τ', 'Φ', 'Χ', 'Ψ'};

bool _isGreekLetter(String c) => _base.containsKey(c);

/// Transliterates Greek text to uppercase Latin per ELOT 743.
/// Non-Greek characters are kept as-is (upper-cased).
String greekToLatin(String input) {
  // Upper-case and fold accents, remembering where dialytika were.
  final chars = <String>[];
  final diaeresis = <bool>[];
  for (final rune in input.runes) {
    var c = String.fromCharCode(rune);
    final hadDia = _dialytika.contains(c);
    c = c.toUpperCase();
    c = _accents[c] ?? c;
    chars.add(c);
    diaeresis.add(hadDia);
  }

  final out = StringBuffer();
  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    final next = i + 1 < chars.length ? chars[i + 1] : '';
    final nextDia = i + 1 < chars.length && diaeresis[i + 1];

    if (!_isGreekLetter(c)) {
      out.write(c);
      continue;
    }

    // Digraphs.
    if (!nextDia) {
      if (c == 'Ο' && next == 'Υ') {
        out.write('OU');
        i++;
        continue;
      }
      if ((c == 'Α' || c == 'Ε' || c == 'Η') && next == 'Υ') {
        final after = i + 2 < chars.length ? chars[i + 2] : '';
        final voiceless = after.isEmpty || !_isGreekLetter(after) || _voiceless.contains(after);
        out.write({'Α': 'A', 'Ε': 'E', 'Η': 'I'}[c]);
        out.write(voiceless ? 'F' : 'V');
        i++;
        continue;
      }
      if (c == 'Γ' && next == 'Γ') {
        out.write('NG');
        i++;
        continue;
      }
      if (c == 'Γ' && next == 'Ξ') {
        out.write('NX');
        i++;
        continue;
      }
      if (c == 'Γ' && next == 'Χ') {
        out.write('NCH');
        i++;
        continue;
      }
    }
    out.write(_base[c]);
  }
  return out.toString();
}

final _disallowed = RegExp(r"[^A-Za-z0-9/\-?:().,'+ ]");

/// Transliterates, replaces characters outside the SEPA basic set,
/// collapses whitespace and truncates to [maxLength].
String toSepaText(String input, {int? maxLength}) {
  var s = greekToLatin(input)
      .replaceAll('&', '+')
      .replaceAll(RegExp(r'[_|\\]'), '-')
      .replaceAll(RegExp(r'["«»“”]'), '')
      .replaceAll(_disallowed, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (maxLength != null && s.length > maxLength) {
    s = s.substring(0, maxLength).trimRight();
  }
  return s;
}

/// True when [s] only contains SEPA-allowed characters.
bool isSepaText(String s) => !_disallowed.hasMatch(s);
