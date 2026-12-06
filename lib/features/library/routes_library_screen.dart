import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/geo/geo_math.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../../domain/models/saved_route.dart';
import '../../shared/widgets/route_mini_preview.dart';
import '../navigate/active_navigation_screen.dart';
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

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Saved Routes',
                            style: TextStyle(
                              color: RmTokens.textPrimary,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                            ),
                          ),
                          routesAsync.whenOrNull(
                                data: (all) {
                                  final totalDist = all.fold<double>(
                                    0,
                                    (sum, r) => sum + r.totalDistanceMeters,
                                  );
                                  return Text(
                                    '${all.length} ${all.length == 1 ? 'route' : 'routes'} • ${GeoMath.formatDistance(totalDist)} mapped',
                                    style: const TextStyle(
                                      color: RmTokens.textSecondary,
                                      fontSize: 13,
                                    ),
                                  );
                                },
                              ) ??
                              const SizedBox.shrink(),
                        ],
                      ),
                    ),
                    _HeaderPillButton(
                      icon: CupertinoIcons.arrow_2_circlepath,
                      label: 'Sync',
                      onTap: () async {
                        final summary = await ref
                            .read(routeRepositoryProvider)
                            .syncWithCloud();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content:
                                  Text(summary.message ?? 'Sync finished'),
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    _HeaderPillButton(
                      icon: CupertinoIcons.arrow_up_doc,
                      label: 'Import',
                      accent: true,
                      onTap: _importGpx,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  style: const TextStyle(color: RmTokens.textPrimary),
                  decoration: const InputDecoration(
                    hintText: 'Search saved shortcuts',
                    prefixIcon: Icon(CupertinoIcons.search, size: 18),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<bool>(
                    groupValue: _cloudOnly,
                    backgroundColor: RmTokens.surface,
                    thumbColor: RmTokens.surfaceRaised,
                    children: const {
                      false: Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'All Routes',
                          style: TextStyle(
                            color: RmTokens.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      true: Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Cloud Synced',
                          style: TextStyle(
                            color: RmTokens.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) setState(() => _cloudOnly = v);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: routesAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) =>
                      Center(child: Text('Error loading routes: $e')),
                  data: (routes) {
                    final filtered = routes.where((r) {
                      if (_cloudOnly &&
                          r.storageMode != StorageMode.cloudSynced) {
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
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: RmTokens.surface,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: RmTokens.border),
                                ),
                                child: const Icon(
                                  CupertinoIcons.map_pin_ellipse,
                                  size: 30,
                                  color: RmTokens.iosBlue,
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                'No saved routes yet',
                                style: TextStyle(
                                  color: RmTokens.textPrimary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Record a shortcut on the Record tab or import a GPX file to reuse it anytime.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: RmTokens.textSecondary,
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 112),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (ctx, i) {
                        final route = filtered[i];
                        return _RouteHeroCard(
                          route: route,
                          onDelete: () => _confirmDeleteRoute(route),
                          onNavigate: (reverse) => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ActiveNavigationScreen(
                                route: route,
                                reverse: reverse,
                              ),
                            ),
                          ),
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
          ),
        ),
      ),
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

class _HeaderPillButton extends StatelessWidget {
  const _HeaderPillButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: accent
          ? RmTokens.iosBlue.withValues(alpha: 0.18)
          : RmTokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: accent
              ? RmTokens.iosBlue.withValues(alpha: 0.45)
              : RmTokens.border,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: accent ? RmTokens.iosBlue : RmTokens.textPrimary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: accent ? RmTokens.iosBlue : RmTokens.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteHeroCard extends StatelessWidget {
  const _RouteHeroCard({
    required this.route,
    required this.onTap,
    required this.onNavigate,
    required this.onDelete,
  });

  final SavedRoute route;
  final VoidCallback onTap;
  final ValueChanged<bool> onNavigate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isCloud = route.storageMode == StorageMode.cloudSynced;

    return Material(
      color: RmTokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(RmTokens.rCard),
        side: const BorderSide(color: RmTokens.border, width: 0.7),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Full-width vector map preview banner
            SizedBox(
              height: 132,
              width: double.infinity,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: RouteMiniPreview(
                      points: route.points,
                      strokeColor: RmTokens.accent,
                      backgroundColor: const Color(0xFF131417),
                    ),
                  ),
                  Positioned(
                    left: 12,
                    top: 12,
                    child: RmTokens.glass(
                      radius: 14,
                      blur: 14,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        '${GeoMath.formatDistance(route.totalDistanceMeters)} • ${GeoMath.formatDuration(route.durationSeconds)}',
                        style: RmTokens.monoMeta.copyWith(
                          color: RmTokens.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 12,
                    top: 12,
                    child: RmTokens.glass(
                      radius: 14,
                      blur: 14,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isCloud
                                ? CupertinoIcons.cloud_fill
                                : CupertinoIcons.device_phone_portrait,
                            size: 13,
                            color: isCloud
                                ? RmTokens.iosBlue
                                : RmTokens.textSecondary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isCloud ? 'Cloud' : 'Local',
                            style: const TextStyle(
                              color: RmTokens.textPrimary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Details & 1-tap navigation controls
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
                            color: RmTokens.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${route.waypoints.length} cues • ${route.usageCount}x',
                        style: const TextStyle(
                          color: RmTokens.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => onNavigate(false),
                          icon: const Icon(
                            CupertinoIcons.location_fill,
                            size: 15,
                          ),
                          label: const Text('Navigate'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => onNavigate(true),
                        icon: const Icon(
                          CupertinoIcons.arrow_2_squarepath,
                          size: 15,
                        ),
                        label: const Text('Reverse'),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: OutlinedButton(
                          onPressed: onDelete,
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                          ),
                          child: const Icon(
                            CupertinoIcons.trash,
                            size: 18,
                            color: RmTokens.danger,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
