import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _signUp = false;
  bool _busy = false;

  Future<void> _submit() async {
    final auth = Supabase.instance.client.auth;
    final email = _email.text.trim();
    final pass = _password.text;
    if (email.isEmpty || pass.length < 8) {
      showMessage(context, 'Enter your email and a password of at least 8 characters.', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      if (_signUp) {
        final res = await auth.signUp(email: email, password: pass, data: {'full_name': _name.text.trim()});
        if (res.session == null && mounted) {
          showMessage(context, 'Account created. Open the email we sent you, confirm, then sign in.');
          setState(() => _signUp = false);
        }
      } else {
        await auth.signInWithPassword(email: email, password: pass);
      }
    } on AuthException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } catch (e) {
      if (mounted) showMessage(context, 'Could not connect. Check the internet and try again.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(color: heart, borderRadius: BorderRadius.circular(12)),
                        child: const Icon(Icons.monitor_heart_outlined, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      const Text('CardioReg', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 6),
                    const Text('Cardiac surgery research registry', style: TextStyle(color: Colors.black54)),
                    const SizedBox(height: 24),
                    if (_signUp) ...[
                      TextField(controller: _name, decoration: const InputDecoration(labelText: 'Your name (e.g. Dr Khan)')),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password (8+ characters)'),
                      onSubmitted: (_) => _submit(),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      child: Text(_busy ? 'Please wait…' : (_signUp ? 'Create account' : 'Sign in')),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => setState(() => _signUp = !_signUp),
                      child: Text(_signUp ? 'I already have an account' : 'First time? Create an account'),
                    ),
                    if (_signUp)
                      const Text('The first account created becomes the owner of the registry.',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
