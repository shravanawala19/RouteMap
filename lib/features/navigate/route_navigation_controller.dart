import 'dart:async';
import 'dart:math' as math;
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../../core/audio/voice_guidance_service.dart';
import '../../core/geo/geo_math.dart';
import '../../domain/models/route_point.dart';
import '../../domain/models/route_waypoint.dart';
import '../../domain/models/saved_route.dart';

class NavigationState extends Equatable {
  const NavigationState({
    this.activeRoute,
    this.isNavigating = false,
    this.isReverse = false,
    this.isSimulating = false,
    this.simulateOffRoute = false,
    this.currentLat,
    this.currentLng,
    this.currentSpeedMps = 0.0,
    this.userHeadingDegrees = 0.0,
    this.gpsAccuracyMeters = 0.0,
    this.snappedSegmentIndex = 0,
    this.snappedLat,
    this.snappedLng,
    this.distanceAlongRouteMeters = 0.0,
    this.remainingDistanceMeters = 0.0,
    this.distanceOffRouteMeters = 0.0,
    this.isOffRoute = false,
    this.recoveryBearingDegrees = 0.0,
    this.routeForwardBearingDegrees = 0.0,
    this.nextWaypoint,
    this.distanceToNextWaypointMeters,
    this.hasArrived = false,
    this.voiceMuted = false,
    this.statusBanner = 'Waiting for GPS lock...',
    this.isMappingTrip = false,
    this.mappedPoints = const [],
    this.mappedDistanceMeters = 0.0,
  });

  final SavedRoute? activeRoute;
  final bool isNavigating;
  final bool isReverse;
  final bool isSimulating;
  final bool simulateOffRoute;
  final double? currentLat;
  final double? currentLng;
  final double currentSpeedMps;
  final double userHeadingDegrees;
  final double gpsAccuracyMeters;
  final int snappedSegmentIndex;
  final double? snappedLat;
  final double? snappedLng;
  final double distanceAlongRouteMeters;
  final double remainingDistanceMeters;
  final double distanceOffRouteMeters;
  final bool isOffRoute;
  final double recoveryBearingDegrees;
  final double routeForwardBearingDegrees;
  final RouteWaypoint? nextWaypoint;
  final double? distanceToNextWaypointMeters;
  final bool hasArrived;
  final bool voiceMuted;
  final String statusBanner;
  final bool isMappingTrip;
  final List<RoutePoint> mappedPoints;
  final double mappedDistanceMeters;

  double get progressFraction {
    final total = activeRoute?.totalDistanceMeters ?? 0;
    if (total <= 0) return 0;
    return (distanceAlongRouteMeters / total).clamp(0.0, 1.0);
  }

  /// Relative angle (degrees) for the live directional arrow:
  /// points back to the route if off-route, otherwise along the upcoming path.
  double get relativeArrowDegrees {
    final target = isOffRoute
        ? recoveryBearingDegrees
        : routeForwardBearingDegrees;
    return GeoMath.signedAngleDelta(userHeadingDegrees, target);
  }

  int get estimatedRemainingSeconds {
    final speed = currentSpeedMps > 0.8 ? currentSpeedMps : 4.0;
    return (remainingDistanceMeters / speed).round();
  }

  NavigationState copyWith({
    SavedRoute? activeRoute,
    bool? isNavigating,
    bool? isReverse,
    bool? isSimulating,
    bool? simulateOffRoute,
    double? currentLat,
    double? currentLng,
    double? currentSpeedMps,
    double? userHeadingDegrees,
    double? gpsAccuracyMeters,
    int? snappedSegmentIndex,
    double? snappedLat,
    double? snappedLng,
    double? distanceAlongRouteMeters,
    double? remainingDistanceMeters,
    double? distanceOffRouteMeters,
    bool? isOffRoute,
    double? recoveryBearingDegrees,
    double? routeForwardBearingDegrees,
    RouteWaypoint? nextWaypoint,
    bool clearNextWaypoint = false,
    double? distanceToNextWaypointMeters,
    bool? hasArrived,
    bool? voiceMuted,
    String? statusBanner,
    bool? isMappingTrip,
    List<RoutePoint>? mappedPoints,
    double? mappedDistanceMeters,
  }) {
    return NavigationState(
      activeRoute: activeRoute ?? this.activeRoute,
      isNavigating: isNavigating ?? this.isNavigating,
      isReverse: isReverse ?? this.isReverse,
      isSimulating: isSimulating ?? this.isSimulating,
      simulateOffRoute: simulateOffRoute ?? this.simulateOffRoute,
      currentLat: currentLat ?? this.currentLat,
      currentLng: currentLng ?? this.currentLng,
      currentSpeedMps: currentSpeedMps ?? this.currentSpeedMps,
      userHeadingDegrees: userHeadingDegrees ?? this.userHeadingDegrees,
      gpsAccuracyMeters: gpsAccuracyMeters ?? this.gpsAccuracyMeters,
      snappedSegmentIndex: snappedSegmentIndex ?? this.snappedSegmentIndex,
      snappedLat: snappedLat ?? this.snappedLat,
      snappedLng: snappedLng ?? this.snappedLng,
      distanceAlongRouteMeters:
          distanceAlongRouteMeters ?? this.distanceAlongRouteMeters,
      remainingDistanceMeters:
          remainingDistanceMeters ?? this.remainingDistanceMeters,
      distanceOffRouteMeters:
          distanceOffRouteMeters ?? this.distanceOffRouteMeters,
      isOffRoute: isOffRoute ?? this.isOffRoute,
      recoveryBearingDegrees:
          recoveryBearingDegrees ?? this.recoveryBearingDegrees,
      routeForwardBearingDegrees:
          routeForwardBearingDegrees ?? this.routeForwardBearingDegrees,
      nextWaypoint:
          clearNextWaypoint ? null : (nextWaypoint ?? this.nextWaypoint),
      distanceToNextWaypointMeters: clearNextWaypoint
          ? null
          : (distanceToNextWaypointMeters ?? this.distanceToNextWaypointMeters),
      hasArrived: hasArrived ?? this.hasArrived,
      voiceMuted: voiceMuted ?? this.voiceMuted,
      statusBanner: statusBanner ?? this.statusBanner,
      isMappingTrip: isMappingTrip ?? this.isMappingTrip,
      mappedPoints: mappedPoints ?? this.mappedPoints,
      mappedDistanceMeters: mappedDistanceMeters ?? this.mappedDistanceMeters,
    );
  }

  @override
  List<Object?> get props => [
        activeRoute,
        isNavigating,
        isReverse,
        isSimulating,
        simulateOffRoute,
        currentLat,
        currentLng,
        currentSpeedMps,
        userHeadingDegrees,
        gpsAccuracyMeters,
        snappedSegmentIndex,
        snappedLat,
        snappedLng,
        distanceAlongRouteMeters,
        remainingDistanceMeters,
        distanceOffRouteMeters,
        isOffRoute,
        recoveryBearingDegrees,
        routeForwardBearingDegrees,
        nextWaypoint,
        distanceToNextWaypointMeters,
        hasArrived,
        voiceMuted,
        statusBanner,
        isMappingTrip,
        mappedPoints,
        mappedDistanceMeters,
      ];
}

/// Offline-capable turn-by-turn breadcrumb navigation engine.
/// Guides the user along their exact recorded path without forcing road-snapping,
/// providing off-route recovery vectors, compass heading, and offline voice cues.
class RouteNavigationController extends StateNotifier<NavigationState> {
  RouteNavigationController({
    required VoiceGuidanceService voiceService,
    double offRouteThresholdMeters = 25.0,
  })  : _voiceService = voiceService,
        _offRouteThresholdMeters = offRouteThresholdMeters,
        super(const NavigationState());

  final VoiceGuidanceService _voiceService;
  double _offRouteThresholdMeters;
  static const _uuid = Uuid();

  StreamSubscription<Position>? _posSub;
  StreamSubscription<CompassEvent>? _compassSub;
  Timer? _simTimer;
  int _simIndex = 0;
  final Set<String> _announcedWaypoints = {};
  bool _wasOffRoute = false;

  void setOffRouteThreshold(double meters) {
    _offRouteThresholdMeters = meters;
  }

  Future<void> startNavigation(
    SavedRoute route, {
    bool reverse = false,
    bool simulate = false,
    bool voiceEnabled = true,
  }) async {
    await stopNavigation();
    final targetRoute = reverse ? route.reversed() : route;
    _announcedWaypoints.clear();
    _wasOffRoute = false;

    state = NavigationState(
      activeRoute: targetRoute,
      isNavigating: true,
      isReverse: reverse,
      isSimulating: simulate,
      remainingDistanceMeters: targetRoute.totalDistanceMeters,
      voiceMuted: !voiceEnabled,
      statusBanner: 'Follow recorded route (${targetRoute.name})',
    );

    if (!state.voiceMuted) {
      _voiceService.speak(
        'Starting RouteMap navigation for ${targetRoute.name}. '
        'Total distance ${GeoMath.formatDistance(targetRoute.totalDistanceMeters)}.',
        force: true,
      );
    }

    if (simulate) {
      _startSimulatedNavigation(targetRoute);
      return;
    }

    _compassSub = FlutterCompass.events?.listen((event) {
      final heading = event.heading;
      if (heading != null && state.currentSpeedMps < 1.5) {
        state = state.copyWith(userHeadingDegrees: (heading + 360) % 360);
      }
    });

    final LocationSettings settings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 2,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'RouteMap navigation active',
          notificationText: 'Guiding you along your saved shortcut',
          enableWakeLock: true,
        ),
      );
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      settings = AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        activityType: ActivityType.otherNavigation,
        distanceFilter: 2,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 2,
      );
    }
    _posSub = Geolocator.getPositionStream(locationSettings: settings).listen(
      (pos) => processLocationUpdate(
        latitude: pos.latitude,
        longitude: pos.longitude,
        speedMps: pos.speed.isNaN ? 0.0 : math.max(0.0, pos.speed),
        heading: pos.heading.isNaN ? state.userHeadingDegrees : pos.heading,
        accuracy: pos.accuracy,
      ),
    );
  }

  void toggleVoiceMute() {
    state = state.copyWith(voiceMuted: !state.voiceMuted);
    if (state.voiceMuted) {
      _voiceService.stop();
    }
  }

  void toggleSimulateOffRoute() {
    state = state.copyWith(simulateOffRoute: !state.simulateOffRoute);
  }

  /// Toggles live route mapping (recording the user's actual path) while
  /// navigation is active.
  void toggleTripMapping() {
    final next = !state.isMappingTrip;
    state = state.copyWith(isMappingTrip: next);
    if (next && state.currentLat != null && state.currentLng != null) {
      _appendMappedPoint(
        latitude: state.currentLat!,
        longitude: state.currentLng!,
        speedMps: state.currentSpeedMps,
        heading: state.userHeadingDegrees,
        accuracy: state.gpsAccuracyMeters,
      );
    }
  }

  /// Builds a [SavedRoute] from the breadcrumbs recorded during navigation.
  SavedRoute? buildMappedRoute({
    String? name,
    StorageMode storageMode = StorageMode.localOnly,
  }) {
    final pts = state.mappedPoints;
    if (pts.length < 2) return null;
    final turns = GeoMath.detectTurnWaypoints(pts);
    final now = DateTime.now();
    final durationSec =
        ((pts.last.timestampMs - pts.first.timestampMs) / 1000)
            .round()
            .clamp(0, 86400 * 7);
    final routeName = (name != null && name.trim().isNotEmpty)
        ? name.trim()
        : 'Mapped ${state.activeRoute?.name ?? 'Trip'}';

    return SavedRoute(
      id: _uuid.v4(),
      name: routeName,
      description: 'Mapped while navigating',
      tags: const ['Shortcut', 'Mapped'],
      storageMode: storageMode,
      syncStatus: storageMode == StorageMode.cloudSynced
          ? SyncStatus.pendingUpload
          : SyncStatus.localOnly,
      createdAt: now,
      updatedAt: now,
      totalDistanceMeters: state.mappedDistanceMeters,
      durationSeconds: durationSec,
      bounds: GeoBounds.fromPoints(pts),
      points: pts,
      waypoints: turns,
    );
  }

  /// Purely callable from live GPS, simulator, or unit tests.
  void processLocationUpdate({
    required double latitude,
    required double longitude,
    double speedMps = 0.0,
    double? heading,
    double accuracy = 5.0,
  }) {
    final route = state.activeRoute;
    if (!state.isNavigating || route == null || route.points.isEmpty) return;

    final proj = GeoMath.projectOntoRoute(
      latitude,
      longitude,
      route.points,
      hintSegmentIndex: state.snappedSegmentIndex,
    );

    final remaining = math.max(
      0.0,
      route.totalDistanceMeters - proj.distanceAlongRouteMeters,
    );
    final isOffRoute = proj.distanceToRouteMeters > _offRouteThresholdMeters;

    // Find next upcoming waypoint ahead of current progress
    RouteWaypoint? nextWp;
    double? distToWp;
    for (final wp in route.waypoints) {
      final ahead = wp.distanceFromStartMeters - proj.distanceAlongRouteMeters;
      if (ahead >= -5.0) {
        nextWp = wp;
        distToWp = math.max(0.0, ahead);
        break;
      }
    }

    final dest = route.points.last;
    final distToDest =
        GeoMath.distanceMeters(latitude, longitude, dest.latitude, dest.longitude);
    final arrived = remaining <= 18.0 && distToDest <= 22.0;

    final String banner;
    if (arrived) {
      banner = 'You have arrived at your destination!';
    } else if (isOffRoute) {
      final dir = GeoMath.cardinalDirection(proj.bearingBackToRouteDegrees);
      banner =
          'Off route by ${proj.distanceToRouteMeters.round()} m — head $dir to rejoin';
    } else if (nextWp != null && distToWp != null) {
      final noteSuffix = nextWp.note.isNotEmpty && !nextWp.isAutoGenerated
          ? ' • ${nextWp.note}'
          : '';
      banner =
          'In ${GeoMath.formatDistance(distToWp)}: ${nextWp.title}$noteSuffix';
    } else {
      banner = 'Continue along recorded path';
    }

    state = state.copyWith(
      currentLat: latitude,
      currentLng: longitude,
      currentSpeedMps: speedMps,
      userHeadingDegrees: heading ?? state.userHeadingDegrees,
      gpsAccuracyMeters: accuracy,
      snappedSegmentIndex: proj.segmentIndex,
      snappedLat: proj.snappedLatitude,
      snappedLng: proj.snappedLongitude,
      distanceAlongRouteMeters: proj.distanceAlongRouteMeters,
      remainingDistanceMeters: remaining,
      distanceOffRouteMeters: proj.distanceToRouteMeters,
      isOffRoute: isOffRoute,
      recoveryBearingDegrees: proj.bearingBackToRouteDegrees,
      routeForwardBearingDegrees: proj.routeForwardBearingDegrees,
      nextWaypoint: nextWp,
      clearNextWaypoint: nextWp == null,
      distanceToNextWaypointMeters: distToWp,
      hasArrived: arrived,
      statusBanner: banner,
    );

    if (state.isMappingTrip) {
      _appendMappedPoint(
        latitude: latitude,
        longitude: longitude,
        speedMps: speedMps,
        heading: heading ?? state.userHeadingDegrees,
        accuracy: accuracy,
      );
    }

    _emitVoiceCues(
      arrived: arrived,
      isOffRoute: isOffRoute,
      proj: proj,
      nextWp: nextWp,
      distToWp: distToWp,
    );
  }

  void _appendMappedPoint({
    required double latitude,
    required double longitude,
    required double speedMps,
    required double heading,
    required double accuracy,
  }) {
    final pts = state.mappedPoints;
    var cumDist = state.mappedDistanceMeters;
    var computedHeading = heading;
    if (pts.isNotEmpty) {
      final prev = pts.last;
      final seg = GeoMath.distanceMeters(
        prev.latitude,
        prev.longitude,
        latitude,
        longitude,
      );
      if (seg < 2.5) return;
      cumDist += seg;
      computedHeading = GeoMath.bearingDegrees(
        prev.latitude,
        prev.longitude,
        latitude,
        longitude,
      );
    }
    final nextPt = RoutePoint(
      latitude: latitude,
      longitude: longitude,
      speedMps: speedMps,
      heading: computedHeading,
      accuracy: accuracy,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      cumulativeDistanceMeters: cumDist,
    );
    state = state.copyWith(
      mappedPoints: [...pts, nextPt],
      mappedDistanceMeters: cumDist,
    );
  }

  void _emitVoiceCues({
    required bool arrived,
    required bool isOffRoute,
    required PolylineProjection proj,
    required RouteWaypoint? nextWp,
    required double? distToWp,
  }) {
    if (state.voiceMuted) return;

    if (arrived && !_announcedWaypoints.contains('__arrived__')) {
      _announcedWaypoints.add('__arrived__');
      HapticFeedback.mediumImpact();
      _voiceService.speak('You have arrived at your destination.', force: true);
      return;
    }

    if (isOffRoute && !_wasOffRoute) {
      _wasOffRoute = true;
      HapticFeedback.heavyImpact();
      final dir = GeoMath.cardinalDirection(proj.bearingBackToRouteDegrees);
      _voiceService.speak(
        'Off route. Head ${proj.distanceToRouteMeters.round()} meters $dir to rejoin your path.',
        force: true,
      );
      return;
    } else if (!isOffRoute && _wasOffRoute) {
      _wasOffRoute = false;
      _voiceService.speak('Back on your saved route.', force: true);
    }

    if (!isOffRoute && nextWp != null && distToWp != null) {
      final nearKey = '${nextWp.id}_near';
      final farKey = '${nextWp.id}_far';
      if (distToWp <= 25 && !_announcedWaypoints.contains(nearKey)) {
        _announcedWaypoints.add(nearKey);
        final extra =
            nextWp.note.isNotEmpty && !nextWp.isAutoGenerated ? '. ${nextWp.note}' : '';
        _voiceService.speak('${nextWp.title} now$extra');
      } else if (distToWp <= 90 &&
          distToWp > 30 &&
          !_announcedWaypoints.contains(farKey)) {
        _announcedWaypoints.add(farKey);
        _voiceService.speak(
          'In ${distToWp.round()} meters, ${nextWp.title}',
        );
      }
    }
  }

  void _startSimulatedNavigation(SavedRoute route) {
    _simIndex = 0;
    final pts = route.points;
    if (pts.isEmpty) return;

    void tick() {
      if (!state.isNavigating || _simIndex >= pts.length) {
        _simTimer?.cancel();
        return;
      }
      final RoutePoint p = pts[_simIndex++];
      final latOffset = state.simulateOffRoute ? 0.00045 : 0.0; // ~50m off
      processLocationUpdate(
        latitude: p.latitude + latOffset,
        longitude: p.longitude,
        speedMps: 5.5,
        heading: p.heading,
        accuracy: 4.0,
      );
    }

    tick();
    _simTimer = Timer.periodic(const Duration(milliseconds: 950), (_) => tick());
  }

  Future<void> stopNavigation() async {
    await _posSub?.cancel();
    _posSub = null;
    await _compassSub?.cancel();
    _compassSub = null;
    _simTimer?.cancel();
    _simTimer = null;
    await _voiceService.stop();
    state = const NavigationState();
  }

  @override
  void dispose() {
    unawaited(stopNavigation().catchError((_) {}));
    super.dispose();
  }
}
