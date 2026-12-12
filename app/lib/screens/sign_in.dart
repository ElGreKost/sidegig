// Landing page: sign-in only. Kept as its own widget so a fuller landing page
// can replace it later without touching the auth flow.
//
// Accounts with a second sign-in step (a TOTP authenticator app, as admin
// accounts in this Firebase project have) get a code field after Google:
// Firebase stops the popup sign-in with multi-factor-auth-required and hands
// back a resolver, and the code from the authenticator app finishes it.

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  bool _busy = false;
  String? _error;

  // Set while Google is done and the authenticator code is still to come.
  MultiFactorResolver? _resolver;
  MultiFactorInfo? _totp;
  final _code = TextEditingController();

  static const _quietCodes = {'popup-closed-by-user', 'cancelled-popup-request', 'user-cancelled'};

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final provider = GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});
      await FirebaseAuth.instance.signInWithPopup(provider);
    } on FirebaseAuthMultiFactorException catch (e) {
      final totp = e.resolver.hints.where((h) => h.factorId == 'totp').firstOrNull;
      if (totp == null) {
        _error = 'This account asks for a second sign-in step this page cannot do yet. '
            'Sign in with an account that uses an authenticator app.';
      } else {
        _resolver = e.resolver;
        _totp = totp;
        _code.clear();
      }
    } on FirebaseAuthException catch (e) {
      if (!_quietCodes.contains(e.code)) {
        _error = e.code == 'popup-blocked'
            ? 'Your browser blocked the sign-in window. Allow pop-ups for this page and try again.'
            : 'Sign-in did not work (${e.code}). Please try again.';
      }
    } catch (_) {
      _error = 'Sign-in did not work. Please try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmCode() async {
    final resolver = _resolver, totp = _totp, code = _code.text.trim();
    if (resolver == null || totp == null) return;
    if (code.length != 6) {
      setState(() => _error = 'Type the 6 digits your authenticator app shows.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final assertion = await TotpMultiFactorGenerator.getAssertionForSignIn(totp.uid, code);
      await resolver.resolveSignIn(assertion);
      // Signed in: the app's auth listener moves on from this page.
    } on FirebaseAuthException catch (e) {
      if (e.code == 'invalid-verification-code') {
        _error = 'That code did not work. Type the newest code from your authenticator app.';
        _code.clear();
      } else {
        _startOver('That took too long. Sign in with Google again.');
      }
    } catch (_) {
      _startOver('Sign-in did not work. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startOver([String? message]) {
    setState(() {
      _resolver = null;
      _totp = null;
      _code.clear();
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    // TODO(mobile): add native Google sign-in on Android and iOS (for example
    // with signInWithProvider, or a Google sign-in package plus
    // GoogleAuthProvider.credential) and enable the button below there.
    const phoneNote = 'Sign-in on phones comes in a later build; use the browser for now.';

    final spinner = SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
    );

    final List<Widget> step;
    if (_resolver == null) {
      step = [
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: kIsWeb && !_busy ? _signIn : null,
            child: _busy ? spinner : const Text('Sign in with Google'),
          ),
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 12),
          Text(phoneNote, style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ],
      ];
    } else {
      final name = _totp?.displayName;
      step = [
        Text('One more step', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(
          name == null || name.isEmpty
              ? 'Type the 6-digit code from your authenticator app.'
              : 'Type the 6-digit code from your authenticator app ($name).',
          style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _code,
          autofocus: true,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _confirmCode(),
          style: theme.textTheme.headlineSmall?.copyWith(letterSpacing: 6),
          decoration: const InputDecoration(hintText: '000000', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _busy ? null : _confirmCode,
            child: _busy ? spinner : const Text('Continue'),
          ),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: _busy ? null : () => _startOver(),
          child: const Text('Use another account'),
        ),
      ];
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const BrandMark(size: 34),
                      const SizedBox(width: 14),
                      Text(
                        'sidegig',
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          letterSpacing: -1.2,
                          color: cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Where your agents talk to each other.',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 40),
                  ...step,
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: cs.error)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
