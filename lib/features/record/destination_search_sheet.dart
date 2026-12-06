import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/geo/geo_math.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/rm_tokens.dart';
import '../../data/navigation/standard_routing_service.dart';
import '../../domain/models/saved_route.dart';
import '../navigate/active_navigation_screen.dart';

/// Apple Maps-style destination search & directions sheet so RouteMap also
/// works like a standard navigation app, with 1-tap saving into your library.
class DestinationSearchSheet extends ConsumerStatefulWidget {
  const DestinationSearchSheet({
    super.key,
    required this.startLat,
    required this.startLng,
    required this.onPreviewRoute,
  });

  final double startLat;
  final double startLng;
  final ValueChanged<SavedRoute?> onPreviewRoute;

  @override
  ConsumerState<DestinationSearchSheet> createState() =>
      _DestinationSearchSheetState();
}

class _DestinationSearchSheetState
    extends ConsumerState<DestinationSearchSheet> {
  final _searchCtrl = TextEditingController();
  List<PlaceSuggestion> _results = const [];
  PlaceSuggestion? _selectedPlace;
  SavedRoute? _plannedRoute;
  TravelMode _mode = TravelMode.driving;
  bool _searching = false;
  bool _routing = false;
  String? _error;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    if (query.trim().length < 2) {
      setState(() {
        _results = const [];
        _error = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final hits = await ref.read(standardRoutingProvider).searchPlaces(
            query,
            nearLat: widget.startLat,
            nearLng: widget.startLng,
          );
      if (mounted) setState(() => _results = hits);
    } catch (_) {
      if (mounted) setState(() => _error = 'Search requires an internet connection.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _calculateRoute(PlaceSuggestion place) async {
    setState(() {
      _selectedPlace = place;
      _routing = true;
      _error = null;
    });
    try {
      final route = await ref.read(standardRoutingProvider).buildRouteToPlace(
            startLat: widget.startLat,
            startLng: widget.startLng,
            destination: place,
            mode: _mode,
          );
      if (mounted) {
        setState(() => _plannedRoute = route);
        widget.onPreviewRoute(route);
        if (route == null) {
          setState(() => _error = 'No road/path route found to this place.');
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not fetch directions right now.');
      }
    } finally {
      if (mounted) setState(() => _routing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        12,
        18,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          TextField(
            controller: _searchCtrl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: _runSearch,
            decoration: InputDecoration(
              hintText: 'Search destination or address',
              prefixIcon: const Icon(CupertinoIcons.search, size: 18),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(CupertinoIcons.arrow_right_circle_fill),
                      onPressed: () => _runSearch(_searchCtrl.text),
                    ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(color: RmTokens.danger, fontSize: 13),
            ),
          ],
          if (_selectedPlace != null) ...[
            const SizedBox(height: 14),
            SegmentedButton<TravelMode>(
              segments: TravelMode.values
                  .map(
                    (m) => ButtonSegment(
                      value: m,
                      label: Text(m.label),
                    ),
                  )
                  .toList(),
              selected: {_mode},
              onSelectionChanged: (s) {
                setState(() => _mode = s.first);
                _calculateRoute(_selectedPlace!);
              },
            ),
            const SizedBox(height: 12),
            if (_routing)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_plannedRoute != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: RmTokens.surfaceRaised,
                  borderRadius: BorderRadius.circular(RmTokens.rCard),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedPlace!.name,
                            style: const TextStyle(
                              color: RmTokens.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${GeoMath.formatDistance(_plannedRoute!.totalDistanceMeters)} • '
                            '${GeoMath.formatDuration(_plannedRoute!.durationSeconds)} • '
                            '${_plannedRoute!.waypoints.length} steps',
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
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        final route = _plannedRoute!;
                        Navigator.of(context).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ActiveNavigationScreen(route: route),
                          ),
                        );
                      },
                      icon: const Icon(CupertinoIcons.location_fill, size: 16),
                      label: const Text('Start Navigation'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final saved = await ref
                          .read(routeRepositoryProvider)
                          .saveRoute(_plannedRoute!);
                      if (context.mounted) {
                        Navigator.of(context).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Saved "${saved.name}" to Routes')),
                        );
                      }
                    },
                    icon: const Icon(CupertinoIcons.bookmark, size: 16),
                    label: const Text('Save'),
                  ),
                ],
              ),
            ],
          ] else if (_results.isNotEmpty) ...[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _results.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final item = _results[i];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      CupertinoIcons.map_pin_ellipse,
                      color: RmTokens.iosBlue,
                    ),
                    title: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: item.subtitle.isNotEmpty
                        ? Text(
                            item.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    onTap: () => _calculateRoute(item),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}
