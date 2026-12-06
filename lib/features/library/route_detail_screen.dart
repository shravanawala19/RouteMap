import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/geo/geo_math.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../../data/map/offline_tile_provider.dart';
import '../../data/map/web_file_download.dart';
import '../../domain/models/saved_route.dart';
import '../../shared/widgets/hybrid_route_map.dart';
import '../navigate/active_navigation_screen.dart';

class RouteDetailScreen extends ConsumerStatefulWidget {
  const RouteDetailScreen({super.key, required this.route});
  final SavedRoute route;

  @override
  ConsumerState<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends ConsumerState<RouteDetailScreen> {
  late SavedRoute _route;
  bool _downloadingTiles = false;
  double _tileProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _route = widget.route;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RmTokens.bg,
      appBar: AppBar(
        title: Text(_route.name),
        actions: [
          IconButton(
            tooltip: 'Edit or trim route',
            onPressed: _showEditTrimSheet,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Export GPX',
            onPressed: _exportGpx,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: 'Delete Route',
            onPressed: _confirmDelete,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 260,
            child: HybridRouteMap(
              points: _route.points,
              waypoints: _route.waypoints,
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    _PillBadge(
                      icon: Icons.straighten_rounded,
                      text: GeoMath.formatDistance(_route.totalDistanceMeters),
                    ),
                    const SizedBox(width: 8),
                    _PillBadge(
                      icon: Icons.schedule_rounded,
                      text: GeoMath.formatDuration(_route.durationSeconds),
                    ),
                    const SizedBox(width: 8),
                    _PillBadge(
                      icon: _route.storageMode == StorageMode.cloudSynced
                          ? Icons.cloud_done_rounded
                          : Icons.phone_android_rounded,
                      text: _route.storageMode == StorageMode.cloudSynced
                          ? 'Cloud + Local'
                          : 'Local Only',
                    ),
                  ],
                ),
                if (_route.description.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    _route.description,
                    style: const TextStyle(color: Color(0xFFCBD5E1)),
                  ),
                ],
                const SizedBox(height: 16),

                // Primary Navigation CTAs
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _launchNav(reverse: false),
                        icon: const Icon(Icons.navigation, size: 16),
                        label: const Text('Navigate'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _launchNav(reverse: true),
                        icon: const Icon(Icons.swap_horiz, size: 16),
                        label: const Text('Reverse'),
                      ),
                    ),
                  ],
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _launchNav(reverse: false, simulate: true),
                    icon: const Icon(Icons.play_arrow_outlined, size: 16),
                    label: const Text('Simulate navigation (Debug)'),
                  ),
                ],
                const SizedBox(height: 16),

                // Storage & Offline Map Controls
                Card(
                  color: const Color(0xFF0F172A),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Sync to Cloud (Firebase)'),
                        subtitle: Text(
                          _route.syncStatus == SyncStatus.synced
                              ? 'Synced to cloud & available locally'
                              : _route.storageMode == StorageMode.cloudSynced
                                  ? 'Queued for cloud upload when online'
                                  : 'Stored only on this device',
                        ),
                        value: _route.storageMode == StorageMode.cloudSynced,
                        onChanged: (v) async {
                          final updated = await ref
                              .read(routeRepositoryProvider)
                              .setStorageMode(
                                _route,
                                v
                                    ? StorageMode.cloudSynced
                                    : StorageMode.localOnly,
                              );
                          if (mounted) setState(() => _route = updated);
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          _route.hasOfflineTiles
                              ? Icons.offline_pin_rounded
                              : Icons.download_for_offline_rounded,
                          color: _route.hasOfflineTiles
                              ? const Color(0xFF10B981)
                              : const Color(0xFF38BDF8),
                        ),
                        title: Text(
                          _route.hasOfflineTiles
                              ? 'Offline Map Tiles Cached'
                              : 'Download Offline Map Along Route',
                        ),
                        subtitle: _downloadingTiles
                            ? LinearProgressIndicator(value: _tileProgress)
                            : const Text(
                                'Pre-cache street tiles along this shortcut for zero-signal use',
                              ),
                        onTap: _downloadingTiles ? null : _downloadTiles,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),
                Text(
                  'Turn Cues & Landmarks (${_route.waypoints.length})',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                if (_route.waypoints.isEmpty)
                  const Text(
                    'No turn cues or custom pins on this route.',
                    style: TextStyle(color: Color(0xFF94A3B8)),
                  )
                else
                  ..._route.waypoints.map(
                    (wp) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        wp.isAutoGenerated
                            ? Icons.turn_right_rounded
                            : Icons.push_pin_rounded,
                        color: wp.isAutoGenerated
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFFF59E0B),
                      ),
                      title: Text(
                        wp.title,
                        style: const TextStyle(color: Colors.white),
                      ),
                      subtitle: wp.note.isNotEmpty
                          ? Text(
                              wp.note,
                              style: const TextStyle(color: Color(0xFF94A3B8)),
                            )
                          : null,
                      trailing: Text(
                        GeoMath.formatDistance(wp.distanceFromStartMeters),
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _launchNav({required bool reverse, bool simulate = false}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActiveNavigationScreen(
          route: _route,
          reverse: reverse,
          simulate: simulate,
        ),
      ),
    );
  }

  Future<void> _downloadTiles() async {
    setState(() {
      _downloadingTiles = true;
      _tileProgress = 0;
    });
    final count = await SqliteCachingTileProvider.prefetchRouteCorridor(
      route: _route,
      localDatabase: ref.read(localDatabaseProvider),
      onProgress: (done, total) {
        if (mounted && total > 0) {
          setState(() => _tileProgress = done / total);
        }
      },
    );
    if (count > 0) {
      final updated =
          await ref.read(routeRepositoryProvider).markOfflineTilesReady(_route);
      if (mounted) setState(() => _route = updated);
    }
    if (mounted) {
      setState(() => _downloadingTiles = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cached $count offline map tiles for this route.')),
      );
    }
  }

  Future<void> _exportGpx() async {
    final gpx = GeoMath.exportToGpx(_route);
    final safeName = _route.name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    if (kIsWeb) {
      await downloadTextFileWeb('$safeName.gpx', gpx);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Downloaded $safeName.gpx')),
        );
      }
      return;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$safeName.gpx');
    await file.writeAsString(gpx);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: 'RouteMap shortcut: ${_route.name}'),
    );
  }

  Future<void> _showEditTrimSheet() async {
    final nameCtrl = TextEditingController(text: _route.name);
    final descCtrl = TextEditingController(text: _route.description);
    final maxIdx = (_route.points.length - 1).clamp(1, 100000);
    var range = RangeValues(0, maxIdx.toDouble());

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RmTokens.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(RmTokens.rPanel)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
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
                'Edit and trim route',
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
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              if (_route.points.length > 3) ...[
                const SizedBox(height: 16),
                Text(
                  'Trim path: point ${range.start.round() + 1} to ${range.end.round() + 1} of ${_route.points.length}',
                  style: const TextStyle(
                    color: RmTokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
                RangeSlider(
                  min: 0,
                  max: maxIdx.toDouble(),
                  values: range,
                  onChanged: (next) {
                    if (next.end - next.start >= 1) {
                      setSheetState(() => range = next);
                    }
                  },
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    final start = range.start.round();
                    final end = range.end.round();
                    final sliced = _route.points.sublist(start, end + 1);
                    final baseDist = sliced.first.cumulativeDistanceMeters;
                    final reindexed = sliced
                        .map(
                          (p) => p.copyWith(
                            cumulativeDistanceMeters:
                                (p.cumulativeDistanceMeters - baseDist)
                                    .clamp(0.0, double.infinity),
                          ),
                        )
                        .toList();
                    final newTotal = reindexed.last.cumulativeDistanceMeters;
                    final updated = _route.copyWith(
                      name: nameCtrl.text.trim().isEmpty
                          ? _route.name
                          : nameCtrl.text.trim(),
                      description: descCtrl.text.trim(),
                      points: reindexed,
                      totalDistanceMeters: newTotal,
                      bounds: GeoBounds.fromPoints(reindexed),
                    );
                    final saved = await ref
                        .read(routeRepositoryProvider)
                        .saveRoute(updated);
                    if (mounted) setState(() => _route = saved);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Text('Save changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Route?'),
        content: Text('Remove "${_route.name}" from RouteMap?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(routeRepositoryProvider).deleteRoute(_route);
      if (mounted) Navigator.of(context).pop();
    }
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF34D399)),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
