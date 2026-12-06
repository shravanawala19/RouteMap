import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:latlong2/latlong.dart' as ll;
import '../../core/providers/app_providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/rm_tokens.dart';
import '../../data/map/offline_tile_provider.dart';
import '../../domain/models/live_location_session.dart';
import '../../domain/models/route_point.dart';
import '../../domain/models/route_waypoint.dart';

enum ActiveMapEngine { googleMaps, offlineStreetMap, pureGpsRadar }

/// 3-tier Hybrid Map Canvas:
/// 1. Native Google Maps SDK (when API key is set & device is online)
/// 2. Offline-Cached OpenStreetMap (`flutter_map` + SQLite tile cache)
/// 3. Pure GPS Radar Vector Grid (100% zero-data, zero-tile fallback anywhere on Earth)
class HybridRouteMap extends ConsumerStatefulWidget {
  const HybridRouteMap({
    super.key,
    required this.points,
    this.waypoints = const [],
    this.userLat,
    this.userLng,
    this.userHeadingDegrees = 0.0,
    this.snappedLat,
    this.snappedLng,
    this.isOffRoute = false,
    this.completedSegmentIndex,
    this.interactive = true,
    this.onLocateMe,
    this.livePeers = const [],
  });

  final List<RoutePoint> points;
  final List<RouteWaypoint> waypoints;
  final double? userLat;
  final double? userLng;
  final double userHeadingDegrees;
  final double? snappedLat;
  final double? snappedLng;
  final bool isOffRoute;
  final int? completedSegmentIndex;
  final bool interactive;
  final VoidCallback? onLocateMe;
  final List<LivePeerMarker> livePeers;

  @override
  ConsumerState<HybridRouteMap> createState() => _HybridRouteMapState();
}

class _HybridRouteMapState extends ConsumerState<HybridRouteMap> {
  ActiveMapEngine? _manualOverride;
  final fm.MapController _fmController = fm.MapController();
  gmaps.GoogleMapController? _gmapsController;
  bool _followUser = true;

  ActiveMapEngine _resolveEngine(AppSettings settings, bool isOnline) {
    if (_manualOverride != null) return _manualOverride!;
    switch (settings.mapEngine) {
      case MapEnginePreference.googleMaps:
        if (!kIsWeb && settings.hasGoogleMapsKey && isOnline) {
          return ActiveMapEngine.googleMaps;
        }
        return ActiveMapEngine.offlineStreetMap;
      case MapEnginePreference.offlineStreetMap:
        return ActiveMapEngine.offlineStreetMap;
      case MapEnginePreference.pureGpsRadar:
        return ActiveMapEngine.pureGpsRadar;
      case MapEnginePreference.autoHybrid:
        if (!kIsWeb && settings.hasGoogleMapsKey && isOnline) {
          return ActiveMapEngine.googleMaps;
        }
        return ActiveMapEngine.offlineStreetMap;
    }
  }

  ll.LatLng get _focusCenter {
    if (widget.userLat != null && widget.userLng != null) {
      return ll.LatLng(widget.userLat!, widget.userLng!);
    }
    if (widget.points.isNotEmpty) {
      final last = widget.points.last;
      return ll.LatLng(last.latitude, last.longitude);
    }
    return const ll.LatLng(12.9716, 77.5946);
  }

  @override
  void didUpdateWidget(covariant HybridRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_followUser &&
        widget.userLat != null &&
        widget.userLng != null &&
        (widget.userLat != oldWidget.userLat ||
            widget.userLng != oldWidget.userLng)) {
      _gmapsController?.animateCamera(
        gmaps.CameraUpdate.newLatLng(
          gmaps.LatLng(widget.userLat!, widget.userLng!),
        ),
      );
      try {
        _fmController.move(
          ll.LatLng(widget.userLat!, widget.userLng!),
          _fmController.camera.zoom,
        );
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final isOnline = ref.watch(isOnlineProvider).valueOrNull ?? true;
    final engine = _resolveEngine(settings, isOnline);

    return Stack(
      children: [
        Positioned.fill(
          child: switch (engine) {
            ActiveMapEngine.googleMaps => _buildGoogleMap(),
            ActiveMapEngine.offlineStreetMap => _buildOfflineOsmMap(),
            ActiveMapEngine.pureGpsRadar => _buildPureGpsRadar(),
          },
        ),
        if (widget.interactive)
          Positioned(
            right: 16,
            top: MediaQuery.of(context).padding.top + 14,
            child: RmTokens.glass(
              radius: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _AppleMapControlButton(
                    icon: switch (engine) {
                      ActiveMapEngine.googleMaps => CupertinoIcons.map_fill,
                      ActiveMapEngine.offlineStreetMap =>
                        CupertinoIcons.layers_alt_fill,
                      ActiveMapEngine.pureGpsRadar =>
                        CupertinoIcons.dot_radiowaves_left_right,
                    },
                    tooltip: switch (engine) {
                      ActiveMapEngine.googleMaps => 'Google Maps',
                      ActiveMapEngine.offlineStreetMap =>
                        isOnline ? 'Street Map' : 'Offline Map',
                      ActiveMapEngine.pureGpsRadar => 'GPS Radar',
                    },
                    onTap: () => _cycleEngine(engine, settings, isOnline),
                  ),
                  Container(
                    width: 28,
                    height: 0.6,
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                  _AppleMapControlButton(
                    icon: _followUser
                        ? CupertinoIcons.location_fill
                        : CupertinoIcons.location,
                    tooltip: _followUser ? 'Center on my location' : 'Free pan',
                    iconColor: _followUser ? RmTokens.iosBlue : Colors.white,
                    onTap: () {
                      widget.onLocateMe?.call();
                      setState(() => _followUser = true);
                      final c = _focusCenter;
                      _gmapsController?.animateCamera(
                        gmaps.CameraUpdate.newLatLngZoom(
                          gmaps.LatLng(c.latitude, c.longitude),
                          16.5,
                        ),
                      );
                      try {
                        _fmController.move(c, 16.5);
                      } catch (_) {}
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  void _cycleEngine(
    ActiveMapEngine current,
    AppSettings settings,
    bool isOnline,
  ) {
    final order = <ActiveMapEngine>[
      if (!kIsWeb && settings.hasGoogleMapsKey && isOnline)
        ActiveMapEngine.googleMaps,
      ActiveMapEngine.offlineStreetMap,
      ActiveMapEngine.pureGpsRadar,
    ];
    final idx = order.indexOf(current);
    final next = order[(idx + 1) % order.length];
    setState(() => _manualOverride = next);
  }

  Widget _buildGoogleMap() {
    final center = _focusCenter;
    final polylines = <gmaps.Polyline>{};

    if (widget.points.length >= 2) {
      final split = widget.completedSegmentIndex;
      if (split != null && split > 0 && split < widget.points.length - 1) {
        polylines.add(
          gmaps.Polyline(
            polylineId: const gmaps.PolylineId('completed'),
            color: const Color(0xFF64748B),
            width: 5,
            points: widget.points
                .sublist(0, split + 1)
                .map((p) => gmaps.LatLng(p.latitude, p.longitude))
                .toList(),
          ),
        );
        polylines.add(
          gmaps.Polyline(
            polylineId: const gmaps.PolylineId('remaining'),
            color: const Color(0xFF10B981),
            width: 6,
            points: widget.points
                .sublist(split)
                .map((p) => gmaps.LatLng(p.latitude, p.longitude))
                .toList(),
          ),
        );
      } else {
        polylines.add(
          gmaps.Polyline(
            polylineId: const gmaps.PolylineId('route'),
            color: const Color(0xFF10B981),
            width: 6,
            points: widget.points
                .map((p) => gmaps.LatLng(p.latitude, p.longitude))
                .toList(),
          ),
        );
      }
    }

    if (widget.isOffRoute &&
        widget.userLat != null &&
        widget.userLng != null &&
        widget.snappedLat != null &&
        widget.snappedLng != null) {
      polylines.add(
        gmaps.Polyline(
          polylineId: const gmaps.PolylineId('recovery'),
          color: const Color(0xFFEF4444),
          width: 4,
          patterns: [gmaps.PatternItem.dash(16), gmaps.PatternItem.gap(10)],
          points: [
            gmaps.LatLng(widget.userLat!, widget.userLng!),
            gmaps.LatLng(widget.snappedLat!, widget.snappedLng!),
          ],
        ),
      );
    }

    final markers = <gmaps.Marker>{
      for (final wp in widget.waypoints)
        gmaps.Marker(
          markerId: gmaps.MarkerId(wp.id),
          position: gmaps.LatLng(wp.latitude, wp.longitude),
          infoWindow: gmaps.InfoWindow(title: wp.title, snippet: wp.note),
          icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
            wp.isAutoGenerated
                ? gmaps.BitmapDescriptor.hueAzure
                : gmaps.BitmapDescriptor.hueOrange,
          ),
        ),
      for (final peer in widget.livePeers)
        gmaps.Marker(
          markerId: gmaps.MarkerId('peer_${peer.sessionId}'),
          position: gmaps.LatLng(peer.latitude, peer.longitude),
          infoWindow: gmaps.InfoWindow(title: '${peer.name} (Live)'),
          icon: gmaps.BitmapDescriptor.defaultMarkerWithHue(
            gmaps.BitmapDescriptor.hueGreen,
          ),
        ),
    };

    return gmaps.GoogleMap(
      initialCameraPosition: gmaps.CameraPosition(
        target: gmaps.LatLng(center.latitude, center.longitude),
        zoom: 16.5,
      ),
      myLocationEnabled: true,
      myLocationButtonEnabled: false,
      compassEnabled: true,
      polylines: polylines,
      markers: markers,
      onMapCreated: (c) => _gmapsController = c,
    );
  }

  Widget _buildOfflineOsmMap() {
    final db = ref.watch(localDatabaseProvider);
    final center = _focusCenter;
    final split = widget.completedSegmentIndex;

    final polylines = <fm.Polyline>[];
    if (widget.points.length >= 2) {
      if (split != null && split > 0 && split < widget.points.length - 1) {
        polylines.add(
          fm.Polyline(
            points: widget.points
                .sublist(0, split + 1)
                .map((p) => ll.LatLng(p.latitude, p.longitude))
                .toList(),
            strokeWidth: 5,
            color: const Color(0xFF64748B),
          ),
        );
        polylines.add(
          fm.Polyline(
            points: widget.points
                .sublist(split)
                .map((p) => ll.LatLng(p.latitude, p.longitude))
                .toList(),
            strokeWidth: 5,
            color: RmTokens.accent,
          ),
        );
      } else {
        polylines.add(
          fm.Polyline(
            points: widget.points
                .map((p) => ll.LatLng(p.latitude, p.longitude))
                .toList(),
            strokeWidth: 5,
            color: RmTokens.accent,
          ),
        );
      }
    }

    if (widget.isOffRoute &&
        widget.userLat != null &&
        widget.userLng != null &&
        widget.snappedLat != null &&
        widget.snappedLng != null) {
      polylines.add(
        fm.Polyline(
          points: [
            ll.LatLng(widget.userLat!, widget.userLng!),
            ll.LatLng(widget.snappedLat!, widget.snappedLng!),
          ],
          strokeWidth: 4,
          color: const Color(0xFFEF4444),
        ),
      );
    }

    final markers = <fm.Marker>[
      if (widget.points.isNotEmpty)
        fm.Marker(
          point: ll.LatLng(
            widget.points.first.latitude,
            widget.points.first.longitude,
          ),
          width: 24,
          height: 24,
          child: const _PinDot(color: Color(0xFF10B981), label: 'S'),
        ),
      if (widget.points.length >= 2)
        fm.Marker(
          point: ll.LatLng(
            widget.points.last.latitude,
            widget.points.last.longitude,
          ),
          width: 24,
          height: 24,
          child: const _PinDot(color: Color(0xFFF59E0B), label: 'E'),
        ),
      for (final wp in widget.waypoints)
        fm.Marker(
          point: ll.LatLng(wp.latitude, wp.longitude),
          width: 32,
          height: 32,
          child: Tooltip(
            message: '${wp.title}${wp.note.isNotEmpty ? ': ${wp.note}' : ''}',
            child: Icon(
              wp.isAutoGenerated
                  ? Icons.turn_right_rounded
                  : Icons.push_pin_rounded,
              color: wp.isAutoGenerated
                  ? const Color(0xFF38BDF8)
                  : const Color(0xFFF97316),
              size: 24,
            ),
          ),
        ),
      for (final peer in widget.livePeers)
        fm.Marker(
          point: ll.LatLng(peer.latitude, peer.longitude),
          width: 110,
          height: 54,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xE61C1C1E),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(
                  peer.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: RmTokens.ok,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: const [
                    BoxShadow(blurRadius: 6, color: Color(0x66000000)),
                  ],
                ),
              ),
            ],
          ),
        ),
      if (widget.userLat != null && widget.userLng != null)
        fm.Marker(
          point: ll.LatLng(widget.userLat!, widget.userLng!),
          width: 48,
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Apple Maps translucent accuracy halo
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (widget.isOffRoute
                          ? RmTokens.danger
                          : RmTokens.iosBlue)
                      .withValues(alpha: 0.22),
                  shape: BoxShape.circle,
                ),
              ),
              // Crisp white-ringed Apple blue location dot
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: widget.isOffRoute
                      ? RmTokens.danger
                      : RmTokens.iosBlue,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [
                    BoxShadow(
                      blurRadius: 8,
                      color: Color(0x66000000),
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];

    return Container(
      color: RmTokens.bg,
      child: fm.FlutterMap(
        mapController: _fmController,
        options: fm.MapOptions(
          initialCenter: center,
          initialZoom: 16.5,
          interactionOptions: fm.InteractionOptions(
            flags: widget.interactive
                ? fm.InteractiveFlag.all
                : fm.InteractiveFlag.none,
          ),
        ),
        children: [
          fm.TileLayer(
            urlTemplate: SqliteCachingTileProvider.osmTemplate,
            tileProvider: SqliteCachingTileProvider(localDatabase: db),
            userAgentPackageName: 'com.routemap.routemap',
          ),
          fm.PolylineLayer(polylines: polylines),
          fm.MarkerLayer(markers: markers),
        ],
      ),
    );
  }

  /// Zero-data tactical GPS Breadcrumb Radar canvas for completely unmapped
  /// or zero-signal areas where no street tiles were ever cached.
  Widget _buildPureGpsRadar() {
    return Container(
      color: const Color(0xFF0B1120),
      child: CustomPaint(
        painter: _PureGpsRadarPainter(
          points: widget.points,
          waypoints: widget.waypoints,
          userLat: widget.userLat,
          userLng: widget.userLng,
          userHeadingDegrees: widget.userHeadingDegrees,
          snappedLat: widget.snappedLat,
          snappedLng: widget.snappedLng,
          isOffRoute: widget.isOffRoute,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _PureGpsRadarPainter extends CustomPainter {
  _PureGpsRadarPainter({
    required this.points,
    required this.waypoints,
    required this.userLat,
    required this.userLng,
    required this.userHeadingDegrees,
    required this.snappedLat,
    required this.snappedLng,
    required this.isOffRoute,
  });

  final List<RoutePoint> points;
  final List<RouteWaypoint> waypoints;
  final double? userLat;
  final double? userLng;
  final double userHeadingDegrees;
  final double? snappedLat;
  final double? snappedLng;
  final bool isOffRoute;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFF1E293B)
      ..strokeWidth = 1;
    const gridStep = 36.0;
    for (double x = 0; x < size.width; x += gridStep) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += gridStep) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Concentric radar range rings
    final center = Offset(size.width / 2, size.height / 2);
    final ringPaint = Paint()
      ..color = const Color(0xFF10B981).withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final r in [60.0, 120.0, 180.0]) {
      canvas.drawCircle(center, r, ringPaint);
    }

    if (points.isEmpty && userLat == null) return;

    final refLat = userLat ?? points.last.latitude;
    final refLng = userLng ?? points.last.longitude;
    final cosLat = math.cos(refLat * math.pi / 180.0);
    // ~1.4 pixels per meter scale
    const pxPerMeter = 1.4;

    Offset toRadar(double lat, double lng) {
      final dyMeters = (lat - refLat) * 111320.0;
      final dxMeters = (lng - refLng) * 111320.0 * cosLat;
      return Offset(
        center.dx + dxMeters * pxPerMeter,
        center.dy - dyMeters * pxPerMeter,
      );
    }

    if (points.length >= 2) {
      final path = Path();
      final first = toRadar(points.first.latitude, points.first.longitude);
      path.moveTo(first.dx, first.dy);
      for (var i = 1; i < points.length; i++) {
        final o = toRadar(points[i].latitude, points[i].longitude);
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF10B981)
          ..strokeWidth = 4.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    for (final wp in waypoints) {
      final o = toRadar(wp.latitude, wp.longitude);
      canvas.drawCircle(
        o,
        6,
        Paint()
          ..color = wp.isAutoGenerated
              ? const Color(0xFF38BDF8)
              : const Color(0xFFF97316),
      );
    }

    if (isOffRoute && snappedLat != null && snappedLng != null) {
      final snap = toRadar(snappedLat!, snappedLng!);
      canvas.drawLine(
        center,
        snap,
        Paint()
          ..color = const Color(0xFFEF4444)
          ..strokeWidth = 3,
      );
    }

    // Live user GPS puck at center
    canvas.drawCircle(
      center,
      10,
      Paint()
        ..color = isOffRoute
            ? const Color(0xFFEF4444)
            : const Color(0xFF3B82F6),
    );
    canvas.drawCircle(
      center,
      10,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant _PureGpsRadarPainter oldDelegate) => true;
}

class _PinDot extends StatelessWidget {
  const _PinDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _AppleMapControlButton extends StatelessWidget {
  const _AppleMapControlButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor = Colors.white,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 20, color: iconColor),
          ),
        ),
      ),
    );
  }
}
