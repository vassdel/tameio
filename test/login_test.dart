import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tameio/src/ui/login_page.dart';

void main() {
  Future<bool Function()> pump(WidgetTester tester) async {
    var signedIn = false;
    await tester.pumpWidget(MaterialApp(home: LoginPage(onSignedIn: () => signedIn = true)));
    return () => signedIn;
  }

  Future<void> signIn(WidgetTester tester, String user, String pass) async {
    await tester.enterText(find.byKey(const Key('login-username')), user);
    await tester.enterText(find.byKey(const Key('login-password')), pass);
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pump();
  }

  testWidgets('wrong credentials are rejected with a message', (tester) async {
    final signedIn = await pump(tester);
    await signIn(tester, 'tameio', 'wrong');
    expect(signedIn(), isFalse);
    expect(find.text('Λάθος όνομα χρήστη ή κωδικός.'), findsOneWidget);
  });

  testWidgets('tameio / tameio signs in', (tester) async {
    final signedIn = await pump(tester);
    await signIn(tester, 'tameio', 'tameio');
    expect(signedIn(), isTrue);
  });
}
