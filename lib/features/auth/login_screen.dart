import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';

/// Post-onboarding sign-in screen offering Google Sign-In or continuing as a Guest.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _signInWithGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final service = ref.read(cloudSyncServiceProvider);
    final err = await service.signInWithGoogle();
    if (err == null) {
      if (service.currentAccount == null ||
          service.currentAccount!.isAnonymous) {
        // Production web PKCE redirect in progress; recover UI if still here after 3s.
        await Future<void>.delayed(const Duration(seconds: 3));
        if (mounted &&
            (service.currentAccount == null ||
                service.currentAccount!.isAnonymous)) {
          setState(() {
            _busy = false;
            _error =
                'Google Sign-In did not open automatically. Please try again.';
          });
        }
        return;
      }
      await ref.read(routeRepositoryProvider).syncWithCloud();
      if (mounted) Navigator.of(context).pop();
    } else if (mounted) {
      setState(() {
        _busy = false;
        _error = err;
      });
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
                        'Save shortcuts to your Google account and sync them across your devices.',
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
                          onPressed: _busy ? null : _signInWithGoogle,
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
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed:
                            _busy ? null : () => Navigator.of(context).pop(),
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
