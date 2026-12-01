import 'package:flutter_test/flutter_test.dart';
import 'package:tameio/src/model/report.dart';
import 'package:tameio/src/util/format.dart';
import 'package:tameio/src/util/iban.dart';
import 'package:tameio/src/util/translit.dart';

void main() {
  group('IBAN', () {
    test('valid / invalid', () {
      expect(isValidIban('GR16 0110 1250 0000 0001 2300 695'), isTrue);
      expect(isValidIban('GR1601101250000000012300694'), isFalse); // bad check digit
      expect(isValidIban('GR160110125000000001230069'), isFalse); // too short
      expect(isValidIban('DE89370400440532013000'), isTrue);
    });
    test('bank code', () {
      expect(greekBankCode('GR1601101250000000012300695'), '011');
    });
  });

  group('amounts', () {
    test('Greek format round-trip', () {
      expect(parseGreekAmountCents('190.000,00'), 19000000);
      expect(parseGreekAmountCents('0,48'), 48);
      expect(parseGreekAmountCents('1.240,12'), 124012);
      expect(parseGreekAmountCents('ΠΟΣΟ'), isNull);
      expect(formatCents(22380085), '223.800,85');
      expect(formatCents(48), '0,48');
      expect(centsToDecimalString(22380085), '223800.85');
    });
    test('user input', () {
      expect(parseUserAmountCents('1500'), 150000);
      expect(parseUserAmountCents('1.500'), 150000);
      expect(parseUserAmountCents('1.500,5'), 150050);
      expect(parseUserAmountCents('1500.25'), 150025);
      expect(parseUserAmountCents('abc'), isNull);
    });
  });

  group('transliteration (ELOT 743)', () {
    test('names', () {
      expect(greekToLatin('ΚΕΜ-ΠΑΠΑΔΟΠΟΥΛΟΣ ΔΗΜΗΤΡΙΟΣ'), 'KEM-PAPADOPOULOS DIMITRIOS');
      expect(greekToLatin('ΧΑΤΖΗΓΕΩΡΓΙΟΥ ΑΝΑΣΤΑΣΙΟΣ-ΜΑ'), 'CHATZIGEORGIOU ANASTASIOS-MA');
      expect(greekToLatin('ΘΕΟΔΩΡΟΣ'), 'THEODOROS');
      expect(greekToLatin('ΕΥΘΥΜΙΟΣ'), 'EFTHYMIOS');
      expect(greekToLatin('ΕΥΑΓΓΕΛΟΣ'), 'EVANGELOS');
      expect(greekToLatin('ΑΛΕΞΑΝΔΡΟΣ'), 'ALEXANDROS');
      expect(greekToLatin('ΨΑΡΡΑΣ'), 'PSARRAS');
      expect(greekToLatin('Παύλος'), 'PAVLOS');
      expect(greekToLatin('ΜΑΪΟΣ'), 'MAIOS');
    });
    test('SEPA character set', () {
      expect(toSepaText('ΑΛΦΑ ΛΟΓΙΣΤΙΚΗ  ΙΚΕ .'), 'ALFA LOGISTIKI IKE .');
      expect(toSepaText('A & B_C "D"'), 'A + B-C D');
      expect(isSepaText(toSepaText('Ω!@#\$%^*=~ΞΨ')), isTrue);
      expect(toSepaText('Α' * 100, maxLength: 70), hasLength(70));
    });
  });

  group('bank / status mapping', () {
    test('headings', () {
      expect(TargetBank.fromHeading('EFG EUROBANK ERGASIAS AE'), TargetBank.eurobank);
      expect(TargetBank.fromHeading('ΑΛΦΑ ΤΡΑΠΕΖΑ ΠΙΣΤΕΩΣ'), TargetBank.alpha);
      expect(TargetBank.fromHeading('ΕΘΝΙΚΗ ΤΡΑΠΕΖΑ'), TargetBank.nbg);
      expect(TargetBank.fromHeading('ΤΡΑΠΕΖΑ ΠΕΙΡΑΙΩΣ'), isNull);
      expect(TargetBank.fromHeading('SNAPPI BANK'), isNull);
    });
    test('status with Latin or Greek letters', () {
      expect(RequestStatus.parse('EN.'), RequestStatus.active);
      expect(RequestStatus.parse('ΕΝ.'), RequestStatus.active);
      expect(RequestStatus.parse('AK.'), RequestStatus.cancelled);
      expect(RequestStatus.parse('ΑΚ.'), RequestStatus.cancelled);
      expect(RequestStatus.parse(null), RequestStatus.unknown);
    });
  });
}
