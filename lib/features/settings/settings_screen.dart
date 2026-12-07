import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../auth/email_auth_sheet.dart';
import '../auth/username_setup_screen.dart';
import '../onboarding/onboarding_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _cachedTiles = 0;
  String? _username;
  bool _authBusy = false;

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    final count = await ref.read(localDatabaseProvider).getCachedTileCount();
    final uname =
        await ref.read(liveLocationServiceProvider).getMyUsername();
    if (mounted) {
      setState(() {
        _cachedTiles = count;
        _username = uname;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final cloud = ref.watch(cloudSyncServiceProvider);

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
              _buildProfileHero(context, cloud),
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

  Widget _buildProfileHero(BuildContext context, dynamic cloud) {
    final account = ref.watch(authStateProvider).valueOrNull ??
        ref.read(cloudSyncServiceProvider).currentAccount;
    final signedIn = account != null && !account.isAnonymous;

    if (signedIn) {
      final display = account.displayName?.isNotEmpty == true
          ? account.displayName!
          : (account.email ?? 'RouteMap User');
      final initials = display
          .trim()
          .split(RegExp(r'\s+'))
          .where((s) => s.isNotEmpty)
          .take(2)
          .map((s) => s[0].toUpperCase())
          .join();

      return _SettingsGroup(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [RmTokens.iosBlue, Color(0xFF5E5CE6)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initials.isEmpty ? 'RM' : initials,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            display,
                            style: const TextStyle(
                              color: RmTokens.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _username != null
                                ? '@$_username • ${account.email ?? ''}'
                                : '${account.providerLabel} • ${account.email ?? account.uid}',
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
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _ActionPill(
                        icon: CupertinoIcons.at,
                        label: _username != null ? '@$_username' : 'Set username',
                        onTap: () async {
                          final changed = await Navigator.of(context).push<bool>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  UsernameSetupScreen(initialUsername: _username),
                            ),
                          );
                          if (changed == true) _loadMeta();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ActionPill(
                        icon: CupertinoIcons.arrow_2_circlepath,
                        label: 'Sync now',
                        onTap: () async {
                          final summary = await ref
                              .read(routeRepositoryProvider)
                              .syncWithCloud();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(summary.message ?? 'Synced'),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    _ActionPill(
                      icon: CupertinoIcons.square_arrow_right,
                      label: 'Sign out',
                      color: RmTokens.danger,
                      onTap: () async {
                        await ref.read(cloudSyncServiceProvider).signOut();
                        await ref.read(routeRepositoryProvider).loadRoutes();
                        if (mounted) {
                          setState(() => _username = null);
                        }
                      },
                    ),
                  ],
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
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: RmTokens.iosBlue.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      CupertinoIcons.person_crop_circle_fill,
                      color: RmTokens.iosBlue,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sign in to RouteMap',
                          style: TextStyle(
                            color: RmTokens.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Sync shortcuts & share live location with friends',
                          style: TextStyle(
                            color: RmTokens.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          _authBusy ? null : () => _handleOAuth(isApple: false),
                      icon: _authBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.g_mobiledata_rounded, size: 22),
                      label: const Text('Google'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _authBusy ? null : () => _handleOAuth(isApple: true),
                      icon: const Icon(Icons.apple, size: 18),
                      label: const Text('Apple'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _authBusy ? null : _handleEmailSignIn,
                  icon: const Icon(CupertinoIcons.mail, size: 18),
                  label: const Text('Continue with Email'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _handleEmailSignIn() async {
    final signedIn = await EmailAuthSheet.show(context);
    if (!signedIn || !mounted) return;
    await ref.read(routeRepositoryProvider).syncWithCloud();
    final uname = await ref.read(liveLocationServiceProvider).getMyUsername();
    if (uname == null && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const UsernameSetupScreen()),
      );
    }
    await _loadMeta();
  }

  Future<void> _handleOAuth({required bool isApple}) async {
    setState(() => _authBusy = true);
    try {
      final service = ref.read(cloudSyncServiceProvider);
      final err = isApple
          ? await service.signInWithApple()
          : await service.signInWithGoogle();
      if (err == null) {
        if (service.currentAccount == null) return;
        await ref.read(routeRepositoryProvider).syncWithCloud();
        final uname =
            await ref.read(liveLocationServiceProvider).getMyUsername();
        if (uname == null && mounted) {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const UsernameSetupScreen()),
          );
        }
        await _loadMeta();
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

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = RmTokens.textPrimary,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: RmTokens.surfaceRaised,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
