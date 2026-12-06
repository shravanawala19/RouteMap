import 'dart:async';
import 'dart:math' as math;
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../../core/geo/geo_math.dart';
import '../../domain/models/route_point.dart';
import '../../domain/models/route_waypoint.dart';
import '../../domain/models/saved_route.dart';

enum RecordingStatus { idle, recording, paused }

class RecordingState extends Equatable {
  const RecordingState({
    this.status = RecordingStatus.idle,
    this.points = const [],
    this.waypoints = const [],
    this.totalDistanceMeters = 0.0,
    this.elapsedSeconds = 0,
    this.currentSpeedMps = 0.0,
    this.currentAccuracyMeters = 0.0,
    this.isSimulating = false,
    this.errorMessage,
  });

  final RecordingStatus status;
  final List<RoutePoint> points;
  final List<RouteWaypoint> waypoints;
  final double totalDistanceMeters;
  final int elapsedSeconds;
  final double currentSpeedMps;
  final double currentAccuracyMeters;
  final bool isSimulating;
  final String? errorMessage;

  RoutePoint? get latestPoint => points.isNotEmpty ? points.last : null;

  RecordingState copyWith({
    RecordingStatus? status,
    List<RoutePoint>? points,
    List<RouteWaypoint>? waypoints,
    double? totalDistanceMeters,
    int? elapsedSeconds,
    double? currentSpeedMps,
    double? currentAccuracyMeters,
    bool? isSimulating,
    String? errorMessage,
    bool clearError = false,
  }) {
    return RecordingState(
      status: status ?? this.status,
      points: points ?? this.points,
      waypoints: waypoints ?? this.waypoints,
      totalDistanceMeters: totalDistanceMeters ?? this.totalDistanceMeters,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      currentSpeedMps: currentSpeedMps ?? this.currentSpeedMps,
      currentAccuracyMeters:
          currentAccuracyMeters ?? this.currentAccuracyMeters,
      isSimulating: isSimulating ?? this.isSimulating,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        status,
        points,
        waypoints,
        totalDistanceMeters,
        elapsedSeconds,
        currentSpeedMps,
        currentAccuracyMeters,
        isSimulating,
        errorMessage,
      ];
}

/// Records high-precision satellite GPS breadcrumbs (works 100% offline).
/// Also supports a realistic simulated shortcut recorder for indoor/emulator testing.
class RouteRecorderController extends StateNotifier<RecordingState> {
  RouteRecorderController() : super(const RecordingState());

  static const _uuid = Uuid();
  StreamSubscription<Position>? _positionSub;
  Timer? _clockTimer;
  Timer? _simTimer;
  int _simStep = 0;

  Future<bool> _ensureLocationPermission() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      state = state.copyWith(
        errorMessage: 'GPS is disabled. Turn on Location Services to record.',
      );
      return false;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      state = state.copyWith(
        errorMessage:
            'Location permission denied. Grant GPS access in device settings.',
      );
      return false;
    }
    return true;
  }

  Future<void> startRecording({bool simulate = false}) async {
    await _cancelStreams();
    state = RecordingState(
      status: RecordingStatus.recording,
      isSimulating: simulate,
    );

    _startClock();

    if (simulate) {
      _startSimulatedShortcut();
      return;
    }

    final ok = await _ensureLocationPermission();
    if (!ok) {
      state = state.copyWith(status: RecordingStatus.idle);
      _clockTimer?.cancel();
      return;
    }

    final LocationSettings settings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 4,
        intervalDuration: const Duration(seconds: 2),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'RouteMap is recording',
          notificationText: 'Tracking your exact shortcut via GPS',
          enableWakeLock: true,
        ),
      );
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      settings = AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        activityType: ActivityType.otherNavigation,
        distanceFilter: 4,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    } else {
      settings = const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 4,
      );
    }

    _positionSub = Geolocator.getPositionStream(locationSettings: settings)
        .listen(
      (pos) => _ingestRawPosition(
        latitude: pos.latitude,
        longitude: pos.longitude,
        altitude: pos.altitude,
        speedMps: pos.speed.isNaN ? 0.0 : math.max(0.0, pos.speed),
        heading: pos.heading.isNaN ? 0.0 : pos.heading,
        accuracy: pos.accuracy,
        timestampMs: pos.timestamp.millisecondsSinceEpoch,
      ),
      onError: (e) {
        state = state.copyWith(errorMessage: 'GPS signal error: $e');
      },
    );
  }

  void pauseRecording() {
    if (state.status != RecordingStatus.recording) return;
    state = state.copyWith(status: RecordingStatus.paused);
  }

  void resumeRecording() {
    if (state.status != RecordingStatus.paused) return;
    state = state.copyWith(status: RecordingStatus.recording);
  }

  /// Drops a custom landmark pin at the current GPS position while recording.
  void addWaypoint({
    required String title,
    String note = '',
    WaypointType type = WaypointType.customLandmark,
  }) {
    final latest = state.latestPoint;
    if (latest == null) return;
    final wp = RouteWaypoint(
      id: _uuid.v4(),
      latitude: latest.latitude,
      longitude: latest.longitude,
      title: title.trim().isEmpty ? type.label : title.trim(),
      note: note.trim(),
      type: type,
      distanceFromStartMeters: state.totalDistanceMeters,
      isAutoGenerated: false,
    );
    state = state.copyWith(waypoints: [...state.waypoints, wp]);
  }

  /// Stops recording and builds a finalized [SavedRoute] with auto-detected
  /// turn cues merged with the user's manual landmark pins.
  Future<SavedRoute?> finishAndBuildRoute({
    required String name,
    String description = '',
    List<String> tags = const ['Shortcut'],
    StorageMode storageMode = StorageMode.localOnly,
  }) async {
    await _cancelStreams();
    final pts = state.points;
    if (pts.length < 2) {
      state = const RecordingState();
      return null;
    }

    // Detect turns automatically so unnamed alleys/shortcuts get turn-by-turn cues
    final autoTurns = GeoMath.detectTurnWaypoints(pts);
    final mergedWaypoints = <RouteWaypoint>[...state.waypoints];
    for (final turn in autoTurns) {
      final hasNearbyManual = mergedWaypoints.any(
        (w) =>
            (w.distanceFromStartMeters - turn.distanceFromStartMeters).abs() <
            22,
      );
      if (!hasNearbyManual) {
        mergedWaypoints.add(turn);
      }
    }
    mergedWaypoints.sort(
      (a, b) =>
          a.distanceFromStartMeters.compareTo(b.distanceFromStartMeters),
    );

    final now = DateTime.now();
    final route = SavedRoute(
      id: _uuid.v4(),
      name: name.trim().isEmpty ? 'Shortcut Route' : name.trim(),
      description: description.trim(),
      tags: tags,
      storageMode: storageMode,
      syncStatus: storageMode == StorageMode.cloudSynced
          ? SyncStatus.pendingUpload
          : SyncStatus.localOnly,
      createdAt: now,
      updatedAt: now,
      totalDistanceMeters: state.totalDistanceMeters,
      durationSeconds: state.elapsedSeconds,
      bounds: GeoBounds.fromPoints(pts),
      points: pts,
      waypoints: mergedWaypoints,
    );

    state = const RecordingState();
    return route;
  }

  Future<void> discardRecording() async {
    await _cancelStreams();
    state = const RecordingState();
  }

  void _ingestRawPosition({
    required double latitude,
    required double longitude,
    required double altitude,
    required double speedMps,
    required double heading,
    required double accuracy,
    required int timestampMs,
  }) {
    if (state.status != RecordingStatus.recording) return;
    // Reject noisy GPS readings (> 35m error) except for the very first fix
    if (state.points.isNotEmpty && accuracy > 35.0) return;

    var cumDist = state.totalDistanceMeters;
    var computedHeading = heading;
    if (state.points.isNotEmpty) {
      final prev = state.points.last;
      final seg = GeoMath.distanceMeters(
        prev.latitude,
        prev.longitude,
        latitude,
        longitude,
      );
      if (seg < 2.5) {
        // Update live telemetry without adding duplicate stationary points
        state = state.copyWith(
          currentSpeedMps: speedMps,
          currentAccuracyMeters: accuracy,
        );
        return;
      }
      cumDist += seg;
      computedHeading = GeoMath.bearingDegrees(
        prev.latitude,
        prev.longitude,
        latitude,
        longitude,
      );
    }

    final pt = RoutePoint(
      latitude: latitude,
      longitude: longitude,
      altitude: altitude,
      speedMps: speedMps,
      heading: computedHeading,
      accuracy: accuracy,
      timestampMs: timestampMs,
      cumulativeDistanceMeters: cumDist,
    );

    state = state.copyWith(
      points: [...state.points, pt],
      totalDistanceMeters: cumDist,
      currentSpeedMps: speedMps,
      currentAccuracyMeters: accuracy,
      clearError: true,
    );
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state.status == RecordingStatus.recording) {
        state = state.copyWith(elapsedSeconds: state.elapsedSeconds + 1);
      }
    });
  }

  /// Generates a realistic curved shortcut with 2 sharp turns so users can
  /// test recording & navigation immediately on an emulator or indoors.
  void _startSimulatedShortcut() {
    _simStep = 0;
    const baseLat = 12.9716;
    const baseLng = 77.5946;
    final path = <(double, double)>[
      for (var i = 0; i < 8; i++) (baseLat + i * 0.00018, baseLng),
      for (var i = 1; i <= 8; i++)
        (baseLat + 7 * 0.00018, baseLng + i * 0.00020),
      for (var i = 1; i <= 8; i++)
        (baseLat + (7 + i) * 0.00018, baseLng + 8 * 0.00020),
    ];

    void emitStep() {
      if (state.status != RecordingStatus.recording) return;
      if (_simStep >= path.length) {
        _simTimer?.cancel();
        return;
      }
      final (lat, lng) = path[_simStep++];
      _ingestRawPosition(
        latitude: lat,
        longitude: lng,
        altitude: 920.0,
        speedMps: 5.2,
        heading: 0,
        accuracy: 4.0,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      );
    }

    emitStep();
    _simTimer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      emitStep();
    });
  }

  Future<void> _cancelStreams() async {
    await _positionSub?.cancel();
    _positionSub = null;
    _clockTimer?.cancel();
    _clockTimer = null;
    _simTimer?.cancel();
    _simTimer = null;
  }

  @override
  void dispose() {
    _cancelStreams();
    super.dispose();
  }
}
