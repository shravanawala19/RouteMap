import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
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
        const _SectionTitle('Cloud backup'),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  cloud.isAvailable
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_off_outlined,
                  color: cloud.isAvailable ? RmTokens.ok : RmTokens.textMuted,
                ),
                title: Text(
                  cloud.isAvailable ? 'Cloud sync active' : 'Local storage active',
                ),
                subtitle: Text(
                  cloud.isAvailable
                      ? 'Routes marked for cloud sync are backed up automatically'
                      : 'All routes are saved locally on this device',
                ),
              ),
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
