import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/geo/geo_math.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../../data/map/offline_tile_provider.dart';
import '../../domain/models/route_waypoint.dart';
import '../../domain/models/saved_route.dart';
import '../../shared/widgets/hybrid_route_map.dart';
import 'destination_search_sheet.dart';
import 'live_location_sheet.dart';
import 'route_recorder_controller.dart';

class RecordScreen extends ConsumerWidget {
  const RecordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rec = ref.watch(routeRecorderProvider);
    final isOnline = ref.watch(isOnlineProvider).valueOrNull ?? true;
    final currentPos = ref.watch(currentLocationProvider);
    final livePeers = ref.watch(livePeersProvider);
    final liveSessions = ref.watch(liveSessionsProvider).valueOrNull ?? const [];
    final myUid = ref.watch(cloudSyncServiceProvider).currentUserId;
    final hasIncoming = myUid != null &&
        liveSessions.any((s) => s.isIncomingFor(myUid));
    final latest = rec.latestPoint;

    final userLat = latest?.latitude ?? currentPos?.latitude;
    final userLng = latest?.longitude ?? currentPos?.longitude;
    final userHeading = latest?.heading ?? currentPos?.heading ?? 0.0;
    final topInset = MediaQuery.of(context).padding.top;

    return Stack(
      children: [
        Positioned.fill(
          child: HybridRouteMap(
            points: rec.points,
            waypoints: rec.waypoints,
            userLat: userLat,
            userLng: userLng,
            userHeadingDegrees: userHeading,
            livePeers: livePeers,
            onLocateMe: () =>
                ref.read(currentLocationProvider.notifier).refresh(),
          ),
        ),

        // Floating Apple Maps-style Liquid Glass GPS status pill + Search trigger
        Positioned(
          left: 16,
          top: topInset + 14,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RmTokens.glass(
                radius: 22,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: rec.status == RecordingStatus.recording
                            ? RmTokens.accent
                            : userLat != null
                                ? RmTokens.ok
                                : isOnline
                                    ? RmTokens.iosBlue
                                    : RmTokens.warn,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      rec.status == RecordingStatus.recording
                          ? 'Recording'
                          : userLat != null
                              ? 'Location live'
                              : isOnline
                                  ? 'Locating GPS…'
                                  : 'Offline GPS',
                      style: const TextStyle(
                        color: RmTokens.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (rec.currentAccuracyMeters > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        '±${rec.currentAccuracyMeters.round()}m',
                        style: RmTokens.monoMeta,
                      ),
                    ],
                  ],
                ),
              ),
              if (rec.status == RecordingStatus.idle) ...[
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Search destination',
                  child: GestureDetector(
                    onTap: () => _openDestinationSearch(
                      context,
                      userLat ?? 12.9716,
                      userLng ?? 77.5946,
                    ),
                    child: RmTokens.glass(
                      radius: 22,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.search,
                            size: 15,
                            color: RmTokens.iosBlue,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Navigate to…',
                            style: TextStyle(
                              color: RmTokens.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Live location share',
                  child: GestureDetector(
                    onTap: () => _openLiveShareSheet(context),
                    child: RmTokens.glass(
                      radius: 22,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.person_2_fill,
                            size: 16,
                            color: livePeers.isNotEmpty
                                ? RmTokens.ok
                                : hasIncoming
                                    ? RmTokens.accent
                                    : Colors.white,
                          ),
                          if (livePeers.isNotEmpty || hasIncoming) ...[
                            const SizedBox(width: 5),
                            Text(
                              hasIncoming
                                  ? 'Req'
                                  : '${livePeers.length}',
                              style: const TextStyle(
                                color: RmTokens.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        if (rec.errorMessage != null)
          Positioned(
            left: 16,
            right: 16,
            top: topInset + 68,
            child: RmTokens.glass(
              radius: 14,
              tint: RmTokens.danger,
              padding: const EdgeInsets.all(12),
              child: Text(
                rec.errorMessage!,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ),

        // Floating Apple Maps Liquid Glass Bottom Action Sheet
        Positioned(
          left: 16,
          right: 16,
          bottom: 94,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: RmTokens.glass(
                radius: RmTokens.rPanel,
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Apple sheet grabber handle
                    Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    rec.status != RecordingStatus.idle
                        ? _buildActiveRecorder(context, ref, rec)
                        : _buildIdleRecorder(ref),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIdleRecorder(WidgetRef ref) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Record a Shortcut',
          style: TextStyle(
            color: RmTokens.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Saves your exact GPS path offline so you can follow it again anytime.',
          style: TextStyle(
            color: RmTokens.textSecondary,
            fontSize: 13.5,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () async {
                  try {
                    await WakelockPlus.enable();
                  } catch (_) {}
                  await ref
                      .read(routeRecorderProvider.notifier)
                      .startRecording(simulate: false);
                },
                icon: const Icon(CupertinoIcons.smallcircle_fill_circle, size: 18),
                label: const Text('Start Recording'),
              ),
            ),
            if (kDebugMode) ...[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  await ref
                      .read(routeRecorderProvider.notifier)
                      .startRecording(simulate: true);
                },
                icon: const Icon(CupertinoIcons.play_fill, size: 15),
                label: const Text('Simulate'),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildActiveRecorder(
    BuildContext context,
    WidgetRef ref,
    RecordingState rec,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _MetricCell(
              label: 'Distance',
              value: GeoMath.formatDistance(rec.totalDistanceMeters),
            ),
            _MetricCell(
              label: 'Elapsed',
              value: GeoMath.formatDuration(rec.elapsedSeconds),
            ),
            _MetricCell(
              label: 'Pins',
              value: '${rec.waypoints.length}',
            ),
            _MetricCell(
              label: 'Points',
              value: '${rec.points.length}',
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _showDropPinDialog(context, ref),
                icon: const Icon(Icons.push_pin_outlined, size: 16),
                label: const Text('Pin landmark'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () {
                final ctrl = ref.read(routeRecorderProvider.notifier);
                if (rec.status == RecordingStatus.recording) {
                  ctrl.pauseRecording();
                } else {
                  ctrl.resumeRecording();
                }
              },
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              child: Icon(
                rec.status == RecordingStatus.recording
                    ? Icons.pause
                    : Icons.play_arrow,
                size: 18,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => _showSaveRouteSheet(context, ref),
              icon: const Icon(Icons.stop, size: 16),
              label: const Text('Save'),
              style: FilledButton.styleFrom(
                backgroundColor: RmTokens.accent,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _openLiveShareSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RmTokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(RmTokens.rPanel)),
      ),
      builder: (_) => const LiveLocationSheet(),
    );
  }

  Future<void> _openDestinationSearch(
    BuildContext context,
    double startLat,
    double startLng,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RmTokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(RmTokens.rPanel)),
      ),
      builder: (_) => DestinationSearchSheet(
        startLat: startLat,
        startLng: startLng,
        onPreviewRoute: (_) {},
      ),
    );
  }

  Future<void> _showDropPinDialog(BuildContext context, WidgetRef ref) async {
    final titleCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var selectedType = WaypointType.shortcutEntry;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RmTokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(RmTokens.rPanel)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pin landmark',
                style: TextStyle(
                  color: RmTokens.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  WaypointType.shortcutEntry,
                  WaypointType.customLandmark,
                  WaypointType.hazard,
                ].map((t) {
                  final selected = t == selectedType;
                  return ChoiceChip(
                    label: Text(t.label),
                    selected: selected,
                    onSelected: (_) => setState(() => selectedType = t),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Landmark name',
                  hintText: 'Turn after blue gate',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Voice note (optional)',
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    ref.read(routeRecorderProvider.notifier).addWaypoint(
                          title: titleCtrl.text,
                          note: noteCtrl.text,
                          type: selectedType,
                        );
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Save pin'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSaveRouteSheet(BuildContext context, WidgetRef ref) async {
    final settings = ref.read(appSettingsProvider);
    final nameCtrl = TextEditingController(
      text:
          'Shortcut ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}',
    );
    final descCtrl = TextEditingController();
    var storageMode = settings.defaultCloudSync
        ? StorageMode.cloudSynced
        : StorageMode.localOnly;
    var cacheOfflineTiles = settings.autoCacheRouteTiles;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RmTokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(RmTokens.rPanel)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Save route',
                style: TextStyle(
                  color: RmTokens.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes',
                  hintText: 'Avoids main road traffic',
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<StorageMode>(
                segments: const [
                  ButtonSegment(
                    value: StorageMode.localOnly,
                    icon: Icon(Icons.phone_android_outlined, size: 16),
                    label: Text('Local only'),
                  ),
                  ButtonSegment(
                    value: StorageMode.cloudSynced,
                    icon: Icon(Icons.cloud_upload_outlined, size: 16),
                    label: Text('Local and cloud'),
                  ),
                ],
                selected: {storageMode},
                onSelectionChanged: (s) =>
                    setState(() => storageMode = s.first),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: cacheOfflineTiles,
                onChanged: (v) => setState(() => cacheOfflineTiles = v ?? true),
                title: const Text(
                  'Pre-download offline map tiles along route',
                  style: TextStyle(color: RmTokens.textPrimary, fontSize: 13),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () async {
                      await ref
                          .read(routeRecorderProvider.notifier)
                          .discardRecording();
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    child: const Text(
                      'Discard',
                      style: TextStyle(color: RmTokens.danger),
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () async {
                      try {
                        await WakelockPlus.disable();
                      } catch (_) {}
                      final route = await ref
                          .read(routeRecorderProvider.notifier)
                          .finishAndBuildRoute(
                            name: nameCtrl.text,
                            description: descCtrl.text,
                            storageMode: storageMode,
                          );
                      if (route != null) {
                        final repo = ref.read(routeRepositoryProvider);
                        final saved = await repo.saveRoute(route);
                        if (cacheOfflineTiles) {
                          SqliteCachingTileProvider.prefetchRouteCorridor(
                            route: saved,
                            localDatabase: ref.read(localDatabaseProvider),
                          ).then((count) {
                            if (count > 0) {
                              repo.markOfflineTilesReady(saved);
                            }
                          });
                        }
                      }
                      if (ctx.mounted) {
                        Navigator.of(ctx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              route != null
                                  ? 'Saved ${route.name} (${route.waypoints.length} cues)'
                                  : 'Need at least 2 GPS points to save',
                            ),
                          ),
                        );
                      }
                    },
                    child: const Text('Save route'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: RmTokens.metricValue),
        const SizedBox(height: 2),
        Text(label, style: RmTokens.metricLabel),
      ],
    );
  }
}
