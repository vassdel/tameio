import 'package:flutter/material.dart';

import 'app.dart';
import 'home_page.dart';
import 'widgets.dart';

// A gate in front of the screen, not a security boundary: the app is a static
// bundle, so these values ship to every visitor.
const _username = 'tameio';
const _password = 'tameio';

/// Shows [LoginPage] until the user signs in, then the app. The session lasts
/// until the page is reloaded or the app is closed.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _signedIn = false;

  @override
  Widget build(BuildContext context) {
    return _signedIn
        ? const HomePage()
        : LoginPage(onSignedIn: () => setState(() => _signedIn = true));
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onSignedIn});

  final VoidCallback onSignedIn;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _obscure = true;
  bool _failed = false;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _submit() {
    if (_user.text.trim() == _username && _pass.text == _password) {
      widget.onSignedIn();
      return;
    }
    _pass.clear();
    setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: AutofillGroup(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.account_balance_outlined, size: 36, color: AppColors.navy),
                      const SizedBox(height: 12),
                      Text(
                        'Ταμείο',
                        textAlign: TextAlign.center,
                        style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Συνδεθείτε για να συνεχίσετε',
                        textAlign: TextAlign.center,
                        style: t.bodyMedium?.copyWith(color: AppColors.muted),
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        key: const Key('login-username'),
                        controller: _user,
                        autofocus: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        autofillHints: const [AutofillHints.username],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Όνομα χρήστη',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('login-password'),
                        controller: _pass,
                        obscureText: _obscure,
                        autofillHints: const [AutofillHints.password],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Κωδικός',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: _obscure ? 'Εμφάνιση κωδικού' : 'Απόκρυψη κωδικού',
                            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                      if (_failed) ...[
                        const SizedBox(height: 14),
                        const Notice(
                          tone: Tone.error,
                          children: [Text('Λάθος όνομα χρήστη ή κωδικός.')],
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        key: const Key('login-submit'),
                        onPressed: _submit,
                        style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                        child: const Text('Σύνδεση'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
