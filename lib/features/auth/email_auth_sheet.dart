import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';

/// Modal sheet for Email & Password sign-in, account creation, and password reset.
class EmailAuthSheet extends ConsumerStatefulWidget {
  const EmailAuthSheet({super.key});

  static Future<bool> show(BuildContext context) async {
    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RmTokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const EmailAuthSheet(),
    );
    return res == true;
  }

  @override
  ConsumerState<EmailAuthSheet> createState() => _EmailAuthSheetState();
}

class _EmailAuthSheetState extends ConsumerState<EmailAuthSheet> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _isSignUp = false;
  bool _obscure = true;
  bool _busy = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Please enter a valid email address.');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });

    final service = ref.read(cloudSyncServiceProvider);
    final err = _isSignUp
        ? await service.signUpWithEmail(
            email: email,
            password: pass,
            displayName: _nameCtrl.text.trim(),
          )
        : await service.signInWithEmail(email: email, password: pass);

    if (!mounted) return;
    if (err == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _error = 'Enter your email address first to reset your password.';
        _info = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final err =
        await ref.read(cloudSyncServiceProvider).sendPasswordResetEmail(email);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (err == null) {
        _info = 'Password reset link sent to $email.';
      } else {
        _error = err;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 14, 24, 24 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: RmTokens.textMuted.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              _isSignUp ? 'Create Account' : 'Sign in with Email',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: RmTokens.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 16),
            CupertinoSlidingSegmentedControl<bool>(
              groupValue: _isSignUp,
              backgroundColor: RmTokens.bg,
              thumbColor: RmTokens.surfaceRaised,
              children: const {
                false: Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('Sign In',
                      style: TextStyle(color: RmTokens.textPrimary)),
                ),
                true: Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('Create Account',
                      style: TextStyle(color: RmTokens.textPrimary)),
                ),
              },
              onValueChanged: (v) {
                if (v != null) {
                  setState(() {
                    _isSignUp = v;
                    _error = null;
                    _info = null;
                  });
                }
              },
            ),
            const SizedBox(height: 16),
            if (_isSignUp) ...[
              TextField(
                controller: _nameCtrl,
                textInputAction: TextInputAction.next,
                style: const TextStyle(color: RmTokens.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Name (optional)',
                  prefixIcon: Icon(CupertinoIcons.person),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              style: const TextStyle(color: RmTokens.textPrimary),
              decoration: const InputDecoration(
                labelText: 'Email address',
                prefixIcon: Icon(CupertinoIcons.mail),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passCtrl,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _busy ? null : _submit(),
              style: const TextStyle(color: RmTokens.textPrimary),
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(CupertinoIcons.lock),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? CupertinoIcons.eye
                        : CupertinoIcons.eye_slash,
                    size: 20,
                  ),
                ),
              ),
            ),
            if (!_isSignUp)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : _forgotPassword,
                  child: const Text(
                    'Forgot password?',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              )
            else
              const SizedBox(height: 12),
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: RmTokens.danger.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: RmTokens.danger, fontSize: 13),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_info != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: RmTokens.ok.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _info!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: RmTokens.ok, fontSize: 13),
                ),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(_isSignUp ? 'Create Account' : 'Sign In'),
            ),
          ],
        ),
      ),
    );
  }
}
