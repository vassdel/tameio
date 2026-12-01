/// Text clean-up for exported values. The text keeps its language (Greek
/// stays Greek); only invisible control characters are removed, whitespace is
/// collapsed and the value is cut to [maxLength] characters.
library;

final _control = RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]');

String cleanText(String input, {int? maxLength}) {
  var s = input.replaceAll(_control, '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (maxLength != null && s.runes.length > maxLength) {
    s = String.fromCharCodes(s.runes.take(maxLength)).trimRight();
  }
  return s;
}
