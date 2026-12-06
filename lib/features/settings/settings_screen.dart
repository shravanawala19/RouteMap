import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../auth/username_setup_screen.dart';
import '../onboarding/onboarding_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _cachedTiles = 0;

  @override
  void initState() {
    super.initState();
    _loadTileCount();
  }

  Future<void> _loadTileCount() async {
    final count = await ref.read(localDatabaseProvider).getCachedTileCount();
    if (mounted) setState(() => _cachedTiles = count);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final cloud = ref.watch(cloudSyncServiceProvider);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _SectionTitle('Navigation and offline maps'),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Voice turn and landmark cues'),
                subtitle: const Text('Speaks recorded turns and pins offline'),
                value: settings.voiceGuidanceEnabled,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .update(settings.copyWith(voiceGuidanceEnabled: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Auto-cache map along new routes'),
                subtitle: const Text(
                  'Saves street tiles locally so saved shortcuts work without signal',
                ),
                value: settings.autoCacheRouteTiles,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .update(settings.copyWith(autoCacheRouteTiles: v)),
              ),
              const Divider(height: 1),
              ListTile(
                title: Text(
                  'Off-route alert distance: ${settings.offRouteThresholdMeters.round()} m',
                ),
                subtitle: Slider(
                  min: 15,
                  max: 80,
                  divisions: 13,
                  value: settings.offRouteThresholdMeters,
                  onChanged: (v) => ref
                      .read(appSettingsProvider.notifier)
                      .update(settings.copyWith(offRouteThresholdMeters: v)),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                title: Text('Offline map cache ($_cachedTiles tiles)'),
                subtitle: const Text('Stored locally on this device'),
                trailing: TextButton(
                  onPressed: () async {
                    await ref.read(localDatabaseProvider).clearCachedTiles();
                    await _loadTileCount();
                  },
                  child: const Text('Clear'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const _SectionTitle('Account and cloud sync'),
        Card(
          child: Column(
            children: [
              _buildAccountTile(context, cloud),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Back up new routes to cloud by default'),
                value: settings.defaultCloudSync,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .update(settings.copyWith(defaultCloudSync: v)),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.auto_awesome_outlined),
                title: const Text('View welcome guide'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      fullscreenDialog: true,
                      builder: (_) => const OnboardingScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 96),
      ],
    );
  }

  Widget _buildAccountTile(BuildContext context, dynamic cloud) {
    final account = ref.read(cloudSyncServiceProvider).currentAccount;
    final signedIn = account != null && !account.isAnonymous;

    if (signedIn) {
      return ListTile(
        leading: Icon(
          account.providerLabel == 'Apple'
              ? Icons.apple
              : CupertinoIcons.person_crop_circle_fill_badge_checkmark,
          color: RmTokens.ok,
          size: 28,
        ),
        title: Text(
          account.displayName?.isNotEmpty == true
              ? account.displayName!
              : (account.email ?? 'Signed in'),
        ),
        subtitle: Text(
          '${account.providerLabel} • ${account.email ?? account.uid}',
        ),
        trailing: Wrap(
          spacing: 4,
          children: [
            TextButton(
              onPressed: () async {
                final cur =
                    await ref.read(liveLocationServiceProvider).getMyUsername();
                if (context.mounted) {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => UsernameSetupScreen(initialUsername: cur),
                    ),
                  );
                }
              },
              child: const Text('@user'),
            ),
            TextButton(
              onPressed: () async {
                final summary =
                    await ref.read(routeRepositoryProvider).syncWithCloud();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(summary.message ?? 'Synced')),
                  );
                }
              },
              child: const Text('Sync'),
            ),
            TextButton(
              onPressed: () async {
                await ref.read(cloudSyncServiceProvider).signOut();
                await ref.read(routeRepositoryProvider).loadRoutes();
                if (mounted) setState(() {});
              },
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                cloud.isAvailable
                    ? Icons.cloud_queue_rounded
                    : Icons.phone_android_outlined,
                color: RmTokens.iosBlue,
                size: 20,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Sign in to save routes to your account',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Your routes are isolated per account and sync across devices when Firebase is connected.',
            style: TextStyle(color: RmTokens.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _handleOAuth(isApple: false),
                  icon: const Icon(Icons.g_mobiledata_rounded, size: 22),
                  label: const Text('Google'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _handleOAuth(isApple: true),
                  icon: const Icon(Icons.apple, size: 18),
                  label: const Text('Apple'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _handleOAuth({required bool isApple}) async {
    final service = ref.read(cloudSyncServiceProvider);
    final err = isApple
        ? await service.signInWithApple()
        : await service.signInWithGoogle();
    if (err == null) {
      await ref.read(routeRepositoryProvider).syncWithCloud();
      final uname =
          await ref.read(liveLocationServiceProvider).getMyUsername();
      if (uname == null && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const UsernameSetupScreen()),
        );
      }
      if (mounted) setState(() {});
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: RmTokens.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
