import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import 'email_auth_sheet.dart';
import 'username_setup_screen.dart';

/// Post-onboarding sign-in screen offering Google OAuth, Apple OAuth,
/// or continuing locally as a Guest.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _signIn({required bool isApple}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final service = ref.read(cloudSyncServiceProvider);
    final err = isApple
        ? await service.signInWithApple()
        : await service.signInWithGoogle();
    if (err == null) {
      if (service.currentAccount == null) {
        // Web redirect in progress; if browser stays on page after 4s, recover UI.
        await Future<void>.delayed(const Duration(seconds: 4));
        if (mounted && service.currentAccount == null) {
          setState(() {
            _busy = false;
            _error =
                'Could not open sign-in window. Allow popups for this site or open in Chrome/Safari.';
          });
        }
        return;
      }
      await ref.read(routeRepositoryProvider).syncWithCloud();
      final existingUname =
          await ref.read(liveLocationServiceProvider).getMyUsername();
      if (mounted) {
        if (existingUname == null) {
          await Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => const UsernameSetupScreen(),
            ),
          );
        } else {
          Navigator.of(context).pop();
        }
      }
    } else if (mounted) {
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  Future<void> _signInWithEmail() async {
    final signedIn = await EmailAuthSheet.show(context);
    if (!signedIn || !mounted) return;
    setState(() => _busy = true);
    await ref.read(routeRepositoryProvider).syncWithCloud();
    final existingUname =
        await ref.read(liveLocationServiceProvider).getMyUsername();
    if (mounted) {
      if (existingUname == null) {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => const UsernameSetupScreen(),
          ),
        );
      } else {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RmTokens.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 440,
                  minHeight: (constraints.maxHeight - 44).clamp(0, double.infinity),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                  const Spacer(),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.asset(
                      'assets/icon/routemap_icon.png',
                      width: 76,
                      height: 76,
                      errorBuilder: (_, __, ___) => Container(
                        width: 76,
                        height: 76,
                        color: RmTokens.surface,
                        child: const Icon(
                          CupertinoIcons.person_crop_circle,
                          color: RmTokens.iosBlue,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Sign in to RouteMap',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: RmTokens.textPrimary,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Save shortcuts to your account and sync them across your devices, or continue as a guest.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: RmTokens.textSecondary,
                      fontSize: 15,
                      height: 1.35,
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: RmTokens.danger.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(RmTokens.rControl),
                      ),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: RmTokens.danger,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  const Spacer(flex: 2),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _signIn(isApple: false),
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.g_mobiledata_rounded, size: 24),
                      label: const Text('Continue with Google'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : () => _signIn(isApple: true),
                      icon: const Icon(Icons.apple, size: 20),
                      label: const Text('Continue with Apple'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _signInWithEmail,
                      icon: const Icon(CupertinoIcons.mail, size: 18),
                      label: const Text('Continue with Email'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: const Text(
                      'Continue as guest',
                      style: TextStyle(
                        color: RmTokens.textSecondary,
                        fontSize: 14,
                      ),
                    ),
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
