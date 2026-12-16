import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:devora/src/config/env.dart';
import 'package:devora/src/state/sync.dart';

/// Email + password sign-in / sign-up.
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = false;
  bool _busy = false;
  bool _showPassword = false;
  bool _awaitingAuthCallback = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final auth = ref.read(supabaseClientProvider)?.auth;
    if (auth == null) return;
    setState(() {
      _awaitingAuthCallback = false;
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final email = _cleanEmail(_email.text);
      if (_signUp) {
        final emailRedirect =
            !kIsWeb && Env.emailAuthDeepLink ? Env.authCallback : null;
        final res = await auth.signUp(
          email: email,
          password: _password.text,
          emailRedirectTo: emailRedirect,
        );
        if (!mounted) return;
        if (res.session == null) {
          setState(() {
            _signUp = false;
            _awaitingAuthCallback = emailRedirect != null;
            _info = 'Account created. Open the confirmation link we sent to '
                '$email, then sign in here.';
          });
          return;
        }
      } else {
        await auth.signInWithPassword(email: email, password: _password.text);
      }
      if (mounted) Navigator.of(context).pop();
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = _friendly(e.message));
    } catch (_) {
      if (!mounted) return;
      setState(() => _error =
          'Couldn’t reach the server. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    final auth = ref.read(supabaseClientProvider)?.auth;
    if (auth == null) return;
    setState(() {
      _awaitingAuthCallback = true;
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final launched = await auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? null : Env.authCallback,
      );
      if (!launched && mounted) {
        setState(() {
          _awaitingAuthCallback = false;
          _error = 'Couldn’t open Google sign-in. Try again.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _awaitingAuthCallback = false;
          _error = 'Couldn’t start Google sign-in. Try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _cleanEmail(String v) => v.replaceAll(RegExp(r'\s'), '');

  static String _friendly(String m) {
    final l = m.toLowerCase();
    if (l.contains('invalid login')) return 'Wrong email or password.';
    if (l.contains('not confirmed')) {
      return 'Confirm your email first — check your inbox for the link.';
    }
    if (l.contains('already registered')) {
      return 'An account with this email already exists. Sign in instead.';
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authUserProvider, (_, next) {
      if (_awaitingAuthCallback && next.valueOrNull != null) {
        _awaitingAuthCallback = false;
        Navigator.of(context).maybePop();
      }
    });
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(_signUp ? 'Create account' : 'Sign in')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(
              'Back up your tasks and focus history, and pick up on any device.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              // Some keyboards auto-insert a space after "." — emails never
              // contain whitespace, so disable autocorrect and strip it.
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Email',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final s = _cleanEmail(v ?? '');
                if (s.isEmpty) return 'Enter your email';
                if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) {
                  return 'That doesn’t look like an email address';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: !_showPassword,
              autofillHints: [
                _signUp ? AutofillHints.newPassword : AutofillHints.password
              ],
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Password',
                helperText: _signUp ? 'At least 8 characters' : null,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                  icon: Icon(
                      _showPassword ? Icons.visibility_off : Icons.visibility),
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                ),
              ),
              validator: (v) {
                if ((v ?? '').isEmpty) return 'Enter your password';
                if (_signUp && v!.length < 8) {
                  return 'Use at least 8 characters';
                }
                return null;
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            if (_info != null) ...[
              const SizedBox(height: 16),
              Text(_info!, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
              child: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_signUp ? 'Create account' : 'Sign in'),
            ),
            if (Env.googleSignIn) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy ? null : _signInWithGoogle,
                child: const Text('Continue with Google'),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _signUp = !_signUp;
                        _error = null;
                        _info = null;
                      }),
              child: Text(_signUp
                  ? 'Already have an account? Sign in'
                  : 'New here? Create an account'),
            ),
          ],
        ),
      ),
    );
  }
}
