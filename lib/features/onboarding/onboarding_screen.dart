import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/theme/rm_tokens.dart';
import '../auth/login_screen.dart';

/// Apple-style first-run onboarding sheet introducing RouteMap's offline GPS
/// shortcut recording, turn-by-turn breadcrumb navigation, and local/cloud storage.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  static const _prefKey = 'rm_onboarding_done_v1';

  static Future<bool> shouldShow() async {
    final prefs = await SharedPreferences.getInstance();
    return !(prefs.getBool(_prefKey) ?? false);
  }

  static Future<void> markDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, true);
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
                  maxWidth: 460,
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
                      width: 84,
                      height: 84,
                      errorBuilder: (_, __, ___) => Container(
                        width: 84,
                        height: 84,
                        color: RmTokens.surface,
                        child: const Icon(
                          CupertinoIcons.location_fill,
                          color: RmTokens.accent,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Welcome to RouteMap',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: RmTokens.textPrimary,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.7,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Record any shortcut once and follow the exact path again, even without internet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: RmTokens.textSecondary,
                      fontSize: 15,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 32),
                  const _OnboardingRow(
                    icon: CupertinoIcons.location_north_fill,
                    iconColor: RmTokens.accent,
                    title: 'Exact Shortcut Recording',
                    subtitle:
                        'Captures your real GPS path through unmarked alleys and backroads without forced rerouting.',
                  ),
                  const SizedBox(height: 20),
                  const _OnboardingRow(
                    icon: CupertinoIcons.compass_fill,
                    iconColor: RmTokens.iosBlue,
                    title: 'Offline Breadcrumb Guidance',
                    subtitle:
                        'Works in zero-signal areas with offline voice turn cues, cached maps, and off-route recovery.',
                  ),
                  const SizedBox(height: 20),
                  const _OnboardingRow(
                    icon: CupertinoIcons.cloud_fill,
                    iconColor: RmTokens.ok,
                    title: 'Local or Cloud Storage',
                    subtitle:
                        'Save routes privately on your device, back them up to the cloud, or export as GPX.',
                  ),
                  const SizedBox(height: 24),
                  const Spacer(flex: 2),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () async {
                        if (!kIsWeb) {
                          try {
                            await Geolocator.requestPermission();
                          } catch (_) {}
                        }
                        await markDone();
                        if (context.mounted) {
                          await Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              fullscreenDialog: true,
                              builder: (_) => const LoginScreen(),
                            ),
                          );
                        }
                      },
                      child: const Text('Continue'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () async {
                      await markDone();
                      if (context.mounted) {
                        await Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            fullscreenDialog: true,
                            builder: (_) => const LoginScreen(),
                          ),
                        );
                      }
                    },
                    child: const Text(
                      'Skip for now',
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

class _OnboardingRow extends StatelessWidget {
  const _OnboardingRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: iconColor, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: RmTokens.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  color: RmTokens.textSecondary,
                  fontSize: 13.5,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
