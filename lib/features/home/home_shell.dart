import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../auth/username_setup_screen.dart';
import '../library/routes_library_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../record/record_screen.dart';
import '../settings/settings_screen.dart';

/// Apple-style full-bleed shell with a floating Liquid Glass pill tab bar
/// (iOS 26 / Apple Maps aesthetic).
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final cloud = ref.read(cloudSyncServiceProvider);
      final hadPendingOAuth = cloud.hasPendingWebOAuthHash;
      await cloud.tryInitialize();
      final redirectErr = await cloud.consumeWebRedirectResult();
      if (redirectErr != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(redirectErr)),
        );
      }

      final account = cloud.currentAccount;
      if (account != null && !account.isAnonymous) {
        if (hadPendingOAuth && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Signed in as ${account.email ?? account.displayName ?? 'RouteMap user'}',
              ),
            ),
          );
        }
        await ref.read(routeRepositoryProvider).syncWithCloud();
        final uname =
            await ref.read(liveLocationServiceProvider).getMyUsername();
        if (uname == null && mounted) {
          await Navigator.of(context).push(
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => const UsernameSetupScreen(),
            ),
          );
          return;
        }
      }

      final show = await OnboardingScreen.shouldShow();
      if (show && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => const OnboardingScreen(),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RmTokens.bg,
      extendBody: true,
      body: IndexedStack(
        index: _index,
        children: const [
          RecordScreen(),
          RoutesLibraryScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: RmTokens.glass(
              radius: 32,
              padding: const EdgeInsets.all(5),
              child: Row(
                children: [
                  _GlassTabItem(
                    icon: CupertinoIcons.location_fill,
                    label: 'Record',
                    selected: _index == 0,
                    onTap: () => setState(() => _index = 0),
                  ),
                  _GlassTabItem(
                    icon: CupertinoIcons.map_fill,
                    label: 'Routes',
                    selected: _index == 1,
                    onTap: () => setState(() => _index = 1),
                  ),
                  _GlassTabItem(
                    icon: CupertinoIcons.slider_horizontal_3,
                    label: 'Settings',
                    selected: _index == 2,
                    onTap: () => setState(() => _index = 2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassTabItem extends StatelessWidget {
  const _GlassTabItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: selected
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? RmTokens.iosBlue : RmTokens.textSecondary,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? Colors.white : RmTokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
