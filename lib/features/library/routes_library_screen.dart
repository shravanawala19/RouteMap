import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/geo/geo_math.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../../domain/models/saved_route.dart';
import '../../shared/widgets/route_mini_preview.dart';
import 'route_detail_screen.dart';

class RoutesLibraryScreen extends ConsumerStatefulWidget {
  const RoutesLibraryScreen({super.key});

  @override
  ConsumerState<RoutesLibraryScreen> createState() =>
      _RoutesLibraryScreenState();
}

class _RoutesLibraryScreenState extends ConsumerState<RoutesLibraryScreen> {
  String _query = '';
  bool _cloudOnly = false;

  @override
  Widget build(BuildContext context) {
    final routesAsync = ref.watch(savedRoutesProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    hintText: 'Search routes',
                    prefixIcon: Icon(Icons.search, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Import GPX route',
                onPressed: _importGpx,
                icon: const Icon(Icons.file_upload_outlined),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              FilterChip(
                label: const Text('All Routes'),
                selected: !_cloudOnly,
                onSelected: (_) => setState(() => _cloudOnly = false),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Cloud Synced'),
                selected: _cloudOnly,
                onSelected: (_) => setState(() => _cloudOnly = true),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () async {
                  final summary =
                      await ref.read(routeRepositoryProvider).syncWithCloud();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(summary.message ?? 'Sync finished')),
                    );
                  }
                },
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: const Text('Sync'),
              ),
            ],
          ),
        ),
        Expanded(
          child: routesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error loading routes: $e')),
            data: (routes) {
              final filtered = routes.where((r) {
                if (_cloudOnly && r.storageMode != StorageMode.cloudSynced) {
                  return false;
                }
                if (_query.isEmpty) return true;
                return r.name.toLowerCase().contains(_query) ||
                    r.description.toLowerCase().contains(_query);
              }).toList();

              if (filtered.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.alt_route_rounded,
                          size: 56,
                          color: Colors.white.withValues(alpha: 0.25),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No saved routes yet',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Record a shortcut on the Record tab (or tap Simulate) to store it locally or in the cloud.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF94A3B8)),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (ctx, i) {
                  final route = filtered[i];
                  return _RouteCard(
                    route: route,
                    onDelete: () => _confirmDeleteRoute(route),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RouteDetailScreen(route: route),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _confirmDeleteRoute(SavedRoute route) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete route?'),
        content: Text('Remove "${route.name}" from Saved Routes?'),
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
    if (ok == true) {
      await ref.read(routeRepositoryProvider).deleteRoute(route);
    }
  }

  Future<void> _importGpx() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['gpx', 'xml'],
      withData: kIsWeb,
    );
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.single;
    String? content;
    if (picked.bytes != null) {
      content = utf8.decode(picked.bytes!);
    } else if (!kIsWeb && picked.path != null) {
      content = await File(picked.path!).readAsString();
    }
    if (content == null || content.trim().isEmpty) return;
    final saved = await ref.read(routeRepositoryProvider).importGpxString(
          content,
          fallbackName: picked.name.replaceAll('.gpx', ''),
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported "${saved.name}"')),
      );
    }
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.route,
    required this.onTap,
    required this.onDelete,
  });
  final SavedRoute route;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: RmTokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(RmTokens.rCard),
        side: const BorderSide(color: RmTokens.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(RmTokens.rCard),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 78,
                height: 78,
                child: RouteMiniPreview(points: route.points),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            route.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Icon(
                          route.storageMode == StorageMode.cloudSynced
                              ? Icons.cloud_done_rounded
                              : Icons.phone_android_rounded,
                          size: 16,
                          color: route.syncStatus == SyncStatus.synced
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF94A3B8),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${GeoMath.formatDistance(route.totalDistanceMeters)} • '
                      '${GeoMath.formatDuration(route.durationSeconds)} • '
                      '${route.waypoints.length} cues',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (route.hasOfflineTiles)
                          const _MiniTag(
                            text: 'Offline Map Ready',
                            color: Color(0xFF10B981),
                          ),
                        if (route.hasOfflineTiles) const SizedBox(width: 6),
                        _MiniTag(
                          text: 'Used ${route.usageCount}x',
                          color: const Color(0xFF64748B),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete route',
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.white54,
                  size: 20,
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white38),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
