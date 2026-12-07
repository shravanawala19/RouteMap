import 'package:flutter/cupertino.dart';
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
  bool _authBusy = false;

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    final count = await ref.read(localDatabaseProvider).getCachedTileCount();
    if (mounted) {
      setState(() => _cachedTiles = count);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final account = ref.watch(authStateProvider).valueOrNull ??
        ref.read(cloudSyncServiceProvider).currentAccount;

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 112),
            children: [
              const Text(
                'Settings',
                style: TextStyle(
                  color: RmTokens.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 16),
              _buildGoogleAccountCard(context, account),
              const SizedBox(height: 24),
              const _SectionTitle('Navigation and offline maps'),
            _SettingsGroup(
              children: [
                _SettingsSwitchRow(
                  icon: CupertinoIcons.speaker_2_fill,
                  iconBg: RmTokens.iosBlue,
                  title: 'Voice turn and landmark cues',
                  subtitle: 'Speaks recorded turns and pins offline',
                  value: settings.voiceGuidanceEnabled,
                  onChanged: (v) => ref
                      .read(appSettingsProvider.notifier)
                      .update(settings.copyWith(voiceGuidanceEnabled: v)),
                ),
                const _IndentedDivider(),
                _SettingsSwitchRow(
                  icon: CupertinoIcons.arrow_down_circle_fill,
                  iconBg: RmTokens.ok,
                  title: 'Auto-cache map along new routes',
                  subtitle: 'Saves street tiles locally for zero-signal use',
                  value: settings.autoCacheRouteTiles,
                  onChanged: (v) => ref
                      .read(appSettingsProvider.notifier)
                      .update(settings.copyWith(autoCacheRouteTiles: v)),
                ),
                const _IndentedDivider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const _SquircleIcon(
                            icon: CupertinoIcons.compass_fill,
                            bg: RmTokens.accent,
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Text(
                              'Off-route alert distance',
                              style: TextStyle(
                                color: RmTokens.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: RmTokens.surfaceRaised,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${settings.offRouteThresholdMeters.round()} m',
                              style: RmTokens.monoMeta.copyWith(
                                color: RmTokens.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: double.infinity,
                        child: CupertinoSlider(
                          min: 15,
                          max: 80,
                          divisions: 13,
                          activeColor: RmTokens.iosBlue,
                          value: settings.offRouteThresholdMeters,
                          onChanged: (v) => ref
                              .read(appSettingsProvider.notifier)
                              .update(
                                settings.copyWith(offRouteThresholdMeters: v),
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                const _IndentedDivider(),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      const _SquircleIcon(
                        icon: CupertinoIcons.tray_full_fill,
                        bg: Color(0xFF5E5CE6),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Offline map cache',
                              style: TextStyle(
                                color: RmTokens.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              '$_cachedTiles tiles stored on this device',
                              style: const TextStyle(
                                color: RmTokens.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        color: RmTokens.surfaceRaised,
                        borderRadius: BorderRadius.circular(14),
                        minimumSize: const Size(44, 32),
                        onPressed: () async {
                          await ref
                              .read(localDatabaseProvider)
                              .clearCachedTiles();
                          await _loadMeta();
                        },
                        child: const Text(
                          'Clear',
                          style: TextStyle(
                            color: RmTokens.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const _SectionTitle('Cloud and app'),
            _SettingsGroup(
              children: [
                _SettingsSwitchRow(
                  icon: CupertinoIcons.cloud_upload_fill,
                  iconBg: const Color(0xFF32ADE6),
                  title: 'Back up new routes to cloud',
                  subtitle: 'Syncs saved shortcuts across your devices',
                  value: settings.defaultCloudSync,
                  onChanged: (v) => ref
                      .read(appSettingsProvider.notifier)
                      .update(settings.copyWith(defaultCloudSync: v)),
                ),
                const _IndentedDivider(),
                InkWell(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        fullscreenDialog: true,
                        builder: (_) => const OnboardingScreen(),
                      ),
                    );
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                    child: Row(
                      children: [
                        _SquircleIcon(
                          icon: CupertinoIcons.sparkles,
                          bg: RmTokens.warn,
                        ),
                        SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            'View welcome guide',
                            style: TextStyle(
                              color: RmTokens.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Icon(
                          CupertinoIcons.chevron_forward,
                          size: 16,
                          color: RmTokens.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _buildGoogleAccountCard(BuildContext context, dynamic account) {
    final signedIn = account != null && !account.isAnonymous;
    if (signedIn) {
      final display = (account.displayName?.isNotEmpty == true)
          ? account.displayName!
          : (account.email ?? 'Google User');
      return _SettingsGroup(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: RmTokens.iosBlue,
                  child: Text(
                    display[0].toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        display,
                        style: const TextStyle(
                          color: RmTokens.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (account.email != null)
                        Text(
                          account.email!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: RmTokens.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await ref.read(cloudSyncServiceProvider).signOut();
                    await ref.read(routeRepositoryProvider).loadRoutes();
                  },
                  child: const Text(
                    'Sign out',
                    style: TextStyle(color: RmTokens.danger),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return _SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(
                CupertinoIcons.person_crop_circle_fill,
                color: RmTokens.iosBlue,
                size: 32,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sign in with Google',
                      style: TextStyle(
                        color: RmTokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Sync saved shortcuts across devices',
                      style: TextStyle(
                        color: RmTokens.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: _authBusy ? null : _handleGoogleSignIn,
                child: _authBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Sign in'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() => _authBusy = true);
    try {
      final service = ref.read(cloudSyncServiceProvider);
      final err = await service.signInWithGoogle();
      if (err == null) {
        if (service.currentAccount == null ||
            service.currentAccount!.isAnonymous) {
          return;
        }
        await ref.read(routeRepositoryProvider).syncWithCloud();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err)),
        );
      }
    } finally {
      if (mounted) setState(() => _authBusy = false);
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

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(RmTokens.rCard),
      child: Container(
        decoration: BoxDecoration(
          color: RmTokens.surface,
          borderRadius: BorderRadius.circular(RmTokens.rCard),
          border: Border.all(color: RmTokens.border, width: 0.6),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}

class _IndentedDivider extends StatelessWidget {
  const _IndentedDivider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(left: 58),
      child: Divider(height: 1),
    );
  }
}

class _SquircleIcon extends StatelessWidget {
  const _SquircleIcon({required this.icon, required this.bg});
  final IconData icon;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: Colors.white, size: 17),
    );
  }
}

class _SettingsSwitchRow extends StatelessWidget {
  const _SettingsSwitchRow({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconBg;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          _SquircleIcon(icon: icon, bg: iconBg),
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
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: RmTokens.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          CupertinoSwitch(
            value: value,
            activeTrackColor: RmTokens.ok,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
