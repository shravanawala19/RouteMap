import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/geo/geo_math.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../../domain/models/saved_route.dart';
import '../../shared/widgets/hybrid_route_map.dart';
import 'route_navigation_controller.dart';

class ActiveNavigationScreen extends ConsumerStatefulWidget {
  const ActiveNavigationScreen({
    super.key,
    required this.route,
    this.reverse = false,
    this.simulate = false,
  });

  final SavedRoute route;
  final bool reverse;
  final bool simulate;

  @override
  ConsumerState<ActiveNavigationScreen> createState() =>
      _ActiveNavigationScreenState();
}

class _ActiveNavigationScreenState
    extends ConsumerState<ActiveNavigationScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await WakelockPlus.enable();
      } catch (_) {}
      final settings = ref.read(appSettingsProvider);
      await ref.read(routeRepositoryProvider).incrementUsage(widget.route);
      await ref.read(routeNavigationProvider.notifier).startNavigation(
            widget.route,
            reverse: widget.reverse,
            simulate: widget.simulate,
            voiceEnabled: settings.voiceGuidanceEnabled,
          );
    });
  }

  @override
  void dispose() {
    try {
      WakelockPlus.disable();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nav = ref.watch(routeNavigationProvider);
    final livePeers = ref.watch(livePeersProvider);
    final activeRoute = nav.activeRoute ?? widget.route;

    return Scaffold(
      backgroundColor: RmTokens.bg,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: HybridRouteMap(
                points: activeRoute.points,
                waypoints: activeRoute.waypoints,
                userLat: nav.currentLat,
                userLng: nav.currentLng,
                userHeadingDegrees: nav.userHeadingDegrees,
                snappedLat: nav.snappedLat,
                snappedLng: nav.snappedLng,
                isOffRoute: nav.isOffRoute,
                completedSegmentIndex: nav.snappedSegmentIndex,
                livePeers: livePeers,
              ),
            ),

            // Top Turn-by-Turn / Off-Route Banner
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: nav.hasArrived
                          ? RmTokens.ok
                          : nav.isOffRoute
                              ? RmTokens.danger
                              : RmTokens.surface.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(RmTokens.rPanel),
                      border: Border.all(color: RmTokens.borderStrong),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius:
                                BorderRadius.circular(RmTokens.rControl),
                          ),
                          child: Transform.rotate(
                            angle: nav.relativeArrowDegrees * math.pi / 180.0,
                            child: Icon(
                              nav.hasArrived
                                  ? Icons.flag_outlined
                                  : Icons.navigation,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                nav.isOffRoute
                                    ? 'Off saved route'
                                    : nav.hasArrived
                                        ? 'Arrived'
                                        : (nav.nextWaypoint?.title ?? 'On route'),
                                style: const TextStyle(
                                  color: RmTokens.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                nav.statusBanner,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: RmTokens.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => ref
                              .read(routeNavigationProvider.notifier)
                              .toggleVoiceMute(),
                          icon: Icon(
                            nav.voiceMuted
                                ? Icons.volume_off_outlined
                                : Icons.volume_up_outlined,
                            color: RmTokens.textSecondary,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Bottom Telemetry & Controls
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: RmTokens.surface.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(RmTokens.rPanel),
                      border: Border.all(color: RmTokens.borderStrong),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: nav.progressFraction,
                            minHeight: 4,
                            backgroundColor: RmTokens.surfaceRaised,
                            valueColor: const AlwaysStoppedAnimation(
                              RmTokens.accent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _NavStat(
                              label: 'Remaining',
                              value: GeoMath.formatDistance(
                                nav.remainingDistanceMeters,
                              ),
                            ),
                            _NavStat(
                              label: 'Eta',
                              value: GeoMath.formatDuration(
                                nav.estimatedRemainingSeconds,
                              ),
                            ),
                            _NavStat(
                              label: 'Speed',
                              value:
                                  '${(nav.currentSpeedMps * 3.6).toStringAsFixed(1)} km/h',
                            ),
                            FilledButton(
                              onPressed: () => _handleEndNavigation(context, nav),
                              style: FilledButton.styleFrom(
                                backgroundColor: RmTokens.danger,
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('End'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => ref
                                    .read(routeNavigationProvider.notifier)
                                    .toggleTripMapping(),
                                icon: Icon(
                                  nav.isMappingTrip
                                      ? Icons.radio_button_checked
                                      : Icons.add_road_rounded,
                                  size: 16,
                                  color: nav.isMappingTrip
                                      ? RmTokens.accent
                                      : RmTokens.textPrimary,
                                ),
                                label: Text(
                                  nav.isMappingTrip
                                      ? 'Mapping (${GeoMath.formatDistance(nav.mappedDistanceMeters)})'
                                      : 'Map path while navigating',
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(
                                    color: nav.isMappingTrip
                                        ? RmTokens.accent
                                        : RmTokens.borderStrong,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (nav.isSimulating) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Simulate off-route recovery',
                                  style: TextStyle(
                                    color: RmTokens.textSecondary,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Switch(
                                value: nav.simulateOffRoute,
                                onChanged: (_) => ref
                                    .read(routeNavigationProvider.notifier)
                                    .toggleSimulateOffRoute(),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
  Future<void> _handleEndNavigation(
    BuildContext context,
    NavigationState nav,
  ) async {
    final ctrl = ref.read(routeNavigationProvider.notifier);
    if (nav.mappedPoints.length >= 2) {
      final nameCtrl = TextEditingController(
        text: 'Mapped ${nav.activeRoute?.name ?? 'Shortcut'}',
      );
      final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Save mapped path?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'You mapped ${GeoMath.formatDistance(nav.mappedDistanceMeters)} (${nav.mappedPoints.length} points) during this trip.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Route name'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Discard'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save route'),
            ),
          ],
        ),
      );
      if (save == true) {
        final mapped = ctrl.buildMappedRoute(name: nameCtrl.text);
        if (mapped != null) {
          await ref.read(routeRepositoryProvider).saveRoute(mapped);
        }
      }
    }
    await ctrl.stopNavigation();
    if (context.mounted) Navigator.of(context).pop();
  }
}

class _NavStat extends StatelessWidget {
  const _NavStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: RmTokens.metricValue),
        const SizedBox(height: 2),
        Text(label, style: RmTokens.metricLabel),
      ],
    );
  }
}
