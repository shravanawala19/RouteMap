import 'dart:math' as math;
import 'package:uuid/uuid.dart';
import '../../domain/models/route_point.dart';
import '../../domain/models/route_waypoint.dart';
import '../../domain/models/saved_route.dart';

/// Result of projecting a live GPS coordinate onto a saved route polyline.
class PolylineProjection {
  const PolylineProjection({
    required this.segmentIndex,
    required this.snappedLatitude,
    required this.snappedLongitude,
    required this.distanceToRouteMeters,
    required this.distanceAlongRouteMeters,
    required this.routeForwardBearingDegrees,
    required this.bearingBackToRouteDegrees,
  });

  final int segmentIndex;
  final double snappedLatitude;
  final double snappedLongitude;
  final double distanceToRouteMeters;
  final double distanceAlongRouteMeters;
  final double routeForwardBearingDegrees;
  final double bearingBackToRouteDegrees;
}

/// Pure-Dart, zero-network geospatial engine for RouteMap.
/// Handles offline distance/bearing math, snap-to-polyline breadcrumb tracking,
/// off-route recovery vectors, automatic turn detection, and GPX 1.1 I/O.
class GeoMath {
  static const double _earthRadiusMeters = 6371000.0;
  static const _uuid = Uuid();

  static double _degToRad(double deg) => deg * math.pi / 180.0;
  static double _radToDeg(double rad) => rad * 180.0 / math.pi;

  /// Great-circle Haversine distance in meters between two WGS84 coordinates.
  static double distanceMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final rLat1 = _degToRad(lat1);
    final rLat2 = _degToRad(lat2);

    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rLat1) *
            math.cos(rLat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMeters * c;
  }

  /// Initial forward azimuth bearing in degrees [0, 360) from point 1 to point 2.
  static double bearingDegrees(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final rLat1 = _degToRad(lat1);
    final rLat2 = _degToRad(lat2);
    final dLng = _degToRad(lng2 - lng1);

    final y = math.sin(dLng) * math.cos(rLat2);
    final x = math.cos(rLat1) * math.sin(rLat2) -
        math.sin(rLat1) * math.cos(rLat2) * math.cos(dLng);
    return (_radToDeg(math.atan2(y, x)) + 360.0) % 360.0;
  }

  /// Signed smallest angle delta in degrees (-180, 180] from [fromDeg] to [toDeg].
  /// Positive = clockwise (right turn), Negative = counter-clockwise (left turn).
  static double signedAngleDelta(double fromDeg, double toDeg) {
    var diff = (toDeg - fromDeg + 540.0) % 360.0 - 180.0;
    if (diff == -180.0) diff = 180.0;
    return diff;
  }

  /// Human-readable 8-point cardinal direction for voice/UI recovery cues.
  static String cardinalDirection(double bearingDeg) {
    const dirs = [
      'North',
      'North-East',
      'East',
      'South-East',
      'South',
      'South-West',
      'West',
      'North-West',
    ];
    final idx = (((bearingDeg % 360.0) + 360.0) % 360.0 / 45.0).round() % 8;
    return dirs[idx];
  }

  /// Formats meters cleanly for mobile HUDs (e.g., "45 m", "1.4 km").
  static String formatDistance(double meters) {
    if (meters < 1000) {
      return '${meters.round()} m';
    }
    return '${(meters / 1000).toStringAsFixed(2)} km';
  }

  /// Formats seconds cleanly (e.g., "4m 12s", "1h 08m").
  static String formatDuration(int seconds) {
    final s = math.max(0, seconds);
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final rem = s % 60;
    if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m';
    if (m > 0) return '${m}m ${rem.toString().padLeft(2, '0')}s';
    return '${rem}s';
  }

  /// Projects a live GPS point onto the nearest segment of [points].
  /// If [hintSegmentIndex] is provided, slightly favors segments near current
  /// progress so overlapping/looped shortcuts don't jump prematurely.
  static PolylineProjection projectOntoRoute(
    double lat,
    double lng,
    List<RoutePoint> points, {
    int? hintSegmentIndex,
  }) {
    if (points.isEmpty) {
      return PolylineProjection(
        segmentIndex: 0,
        snappedLatitude: lat,
        snappedLongitude: lng,
        distanceToRouteMeters: 0,
        distanceAlongRouteMeters: 0,
        routeForwardBearingDegrees: 0,
        bearingBackToRouteDegrees: 0,
      );
    }
    if (points.length == 1) {
      final p = points.first;
      return PolylineProjection(
        segmentIndex: 0,
        snappedLatitude: p.latitude,
        snappedLongitude: p.longitude,
        distanceToRouteMeters: distanceMeters(lat, lng, p.latitude, p.longitude),
        distanceAlongRouteMeters: 0,
        routeForwardBearingDegrees: p.heading,
        bearingBackToRouteDegrees:
            bearingDegrees(lat, lng, p.latitude, p.longitude),
      );
    }

    var bestScore = double.infinity;
    var bestDist = double.infinity;
    var bestIndex = 0;
    var bestLat = points.first.latitude;
    var bestLng = points.first.longitude;
    var bestAlong = 0.0;
    var bestForwardBearing = 0.0;

    final cosLat = math.cos(_degToRad(lat));

    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];

      // Local equirectangular projection for fast, accurate segment clamping.
      final ax = (a.longitude - lng) * cosLat;
      final ay = a.latitude - lat;
      final bx = (b.longitude - lng) * cosLat;
      final by = b.latitude - lat;

      final abx = bx - ax;
      final aby = by - ay;
      final abLenSq = abx * abx + aby * aby;

      double t = 0.0;
      if (abLenSq > 1e-18) {
        t = (-(ax * abx + ay * aby) / abLenSq).clamp(0.0, 1.0);
      }

      final projLat = a.latitude + t * (b.latitude - a.latitude);
      final projLng = a.longitude + t * (b.longitude - a.longitude);
      final dist = distanceMeters(lat, lng, projLat, projLng);

      // Small continuity bonus near hintSegmentIndex (prevents jumping across
      // self-intersecting shortcuts).
      double score = dist;
      if (hintSegmentIndex != null) {
        final deltaSeg = (i - hintSegmentIndex).abs();
        if (deltaSeg > 12) {
          score += 8.0; // slight 8m penalty for distant loop jumps
        }
      }

      if (score < bestScore) {
        bestScore = score;
        bestDist = dist;
        bestIndex = i;
        bestLat = projLat;
        bestLng = projLng;
        final segLen = distanceMeters(a.latitude, a.longitude, b.latitude, b.longitude);
        bestAlong = a.cumulativeDistanceMeters + t * segLen;
        bestForwardBearing =
            bearingDegrees(a.latitude, a.longitude, b.latitude, b.longitude);
      }
    }

    return PolylineProjection(
      segmentIndex: bestIndex,
      snappedLatitude: bestLat,
      snappedLongitude: bestLng,
      distanceToRouteMeters: bestDist,
      distanceAlongRouteMeters: bestAlong,
      routeForwardBearingDegrees: bestForwardBearing,
      bearingBackToRouteDegrees: bearingDegrees(lat, lng, bestLat, bestLng),
    );
  }

  /// Automatically detects meaningful turns along a recorded shortcut polyline
  /// so RouteMap can give offline turn-by-turn guidance even on unnamed alleys
  /// or dirt trails.
  static List<RouteWaypoint> detectTurnWaypoints(
    List<RoutePoint> points, {
    double minTurnAngleDegrees = 38.0,
    double lookDistanceMeters = 18.0,
    double minSpacingMeters = 35.0,
  }) {
    if (points.length < 4) return const [];

    final turns = <RouteWaypoint>[];
    double lastTurnDistance = -minSpacingMeters;

    for (var i = 1; i < points.length - 1; i++) {
      final curr = points[i];
      if (curr.cumulativeDistanceMeters - lastTurnDistance < minSpacingMeters) {
        continue;
      }

      // Find point ~lookDistanceMeters behind and ahead to smooth out GPS jitter.
      int prevIdx = i - 1;
      while (prevIdx > 0 &&
          curr.cumulativeDistanceMeters -
                  points[prevIdx].cumulativeDistanceMeters <
              lookDistanceMeters) {
        prevIdx--;
      }

      int nextIdx = i + 1;
      while (nextIdx < points.length - 1 &&
          points[nextIdx].cumulativeDistanceMeters -
                  curr.cumulativeDistanceMeters <
              lookDistanceMeters) {
        nextIdx++;
      }

      final prev = points[prevIdx];
      final next = points[nextIdx];
      if (distanceMeters(prev.latitude, prev.longitude, curr.latitude, curr.longitude) < 8 ||
          distanceMeters(curr.latitude, curr.longitude, next.latitude, next.longitude) < 8) {
        continue;
      }

      final inBearing =
          bearingDegrees(prev.latitude, prev.longitude, curr.latitude, curr.longitude);
      final outBearing =
          bearingDegrees(curr.latitude, curr.longitude, next.latitude, next.longitude);
      final delta = signedAngleDelta(inBearing, outBearing);
      final absDelta = delta.abs();

      if (absDelta < minTurnAngleDegrees) continue;

      final WaypointType type;
      if (absDelta >= 140) {
        type = WaypointType.uTurn;
      } else if (delta > 0) {
        type = absDelta >= 65 ? WaypointType.sharpRight : WaypointType.slightRight;
      } else {
        type = absDelta >= 65 ? WaypointType.sharpLeft : WaypointType.slightLeft;
      }

      turns.add(
        RouteWaypoint(
          id: _uuid.v4(),
          latitude: curr.latitude,
          longitude: curr.longitude,
          title: type.label,
          note: 'Auto-detected ${absDelta.round()}° turn on recorded path',
          type: type,
          distanceFromStartMeters: curr.cumulativeDistanceMeters,
          isAutoGenerated: true,
        ),
      );
      lastTurnDistance = curr.cumulativeDistanceMeters;
    }

    return turns;
  }

  /// Exports a [SavedRoute] to standard GPX 1.1 XML for universal backup/sharing.
  static String exportToGpx(SavedRoute route) {
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<gpx version="1.1" creator="RouteMap" xmlns="http://www.topografix.com/GPX/1/1">',
      )
      ..writeln('  <metadata>')
      ..writeln('    <name>${_xmlEscape(route.name)}</name>')
      ..writeln('    <desc>${_xmlEscape(route.description)}</desc>')
      ..writeln('    <time>${route.createdAt.toUtc().toIso8601String()}</time>')
      ..writeln('  </metadata>');

    for (final wp in route.waypoints) {
      buf
        ..writeln('  <wpt lat="${wp.latitude}" lon="${wp.longitude}">')
        ..writeln('    <name>${_xmlEscape(wp.title)}</name>')
        ..writeln('    <desc>${_xmlEscape(wp.note)}</desc>')
        ..writeln('    <type>${_xmlEscape(wp.type.name)}</type>')
        ..writeln('  </wpt>');
    }

    buf
      ..writeln('  <trk>')
      ..writeln('    <name>${_xmlEscape(route.name)}</name>')
      ..writeln('    <trkseg>');

    for (final p in route.points) {
      final iso =
          DateTime.fromMillisecondsSinceEpoch(p.timestampMs, isUtc: true)
              .toIso8601String();
      buf
        ..writeln('      <trkpt lat="${p.latitude}" lon="${p.longitude}">')
        ..writeln('        <ele>${p.altitude.toStringAsFixed(1)}</ele>')
        ..writeln('        <time>$iso</time>')
        ..writeln('      </trkpt>');
    }

    buf
      ..writeln('    </trkseg>')
      ..writeln('  </trk>')
      ..writeln('</gpx>');
    return buf.toString();
  }

  /// Parses a GPX 1.1 XML string back into a [SavedRoute].
  static SavedRoute importFromGpx(String gpxContent, {String? fallbackName}) {
    final nameMatch = RegExp(r'<name>(.*?)</name>', dotAll: true)
        .firstMatch(gpxContent);
    final descMatch = RegExp(r'<desc>(.*?)</desc>', dotAll: true)
        .firstMatch(gpxContent);

    final points = <RoutePoint>[];
    final trkptRegex = RegExp(
      r'<trkpt\s+lat="([^"]+)"\s+lon="([^"]+)"[^>]*>(.*?)</trkpt>',
      dotAll: true,
    );

    double cumDist = 0.0;
    for (final m in trkptRegex.allMatches(gpxContent)) {
      final lat = double.tryParse(m.group(1) ?? '');
      final lng = double.tryParse(m.group(2) ?? '');
      if (lat == null || lng == null) continue;
      final body = m.group(3) ?? '';
      final eleMatch = RegExp(r'<ele>(.*?)</ele>').firstMatch(body);
      final timeMatch = RegExp(r'<time>(.*?)</time>').firstMatch(body);
      final ele = double.tryParse(eleMatch?.group(1) ?? '') ?? 0.0;
      final ts = DateTime.tryParse(timeMatch?.group(1) ?? '')
              ?.millisecondsSinceEpoch ??
          DateTime.now().millisecondsSinceEpoch;

      double heading = 0.0;
      if (points.isNotEmpty) {
        final prev = points.last;
        cumDist += distanceMeters(prev.latitude, prev.longitude, lat, lng);
        heading = bearingDegrees(prev.latitude, prev.longitude, lat, lng);
      }

      points.add(
        RoutePoint(
          latitude: lat,
          longitude: lng,
          altitude: ele,
          heading: heading,
          timestampMs: ts,
          cumulativeDistanceMeters: cumDist,
        ),
      );
    }

    final waypoints = <RouteWaypoint>[];
    final wptRegex = RegExp(
      r'<wpt\s+lat="([^"]+)"\s+lon="([^"]+)"[^>]*>(.*?)</wpt>',
      dotAll: true,
    );
    for (final m in wptRegex.allMatches(gpxContent)) {
      final lat = double.tryParse(m.group(1) ?? '');
      final lng = double.tryParse(m.group(2) ?? '');
      if (lat == null || lng == null) continue;
      final body = m.group(3) ?? '';
      final wpName = _xmlUnescape(
        RegExp(r'<name>(.*?)</name>', dotAll: true).firstMatch(body)?.group(1) ??
            'Waypoint',
      );
      final wpDesc = _xmlUnescape(
        RegExp(r'<desc>(.*?)</desc>', dotAll: true).firstMatch(body)?.group(1) ??
            '',
      );
      final wpTypeRaw =
          RegExp(r'<type>(.*?)</type>').firstMatch(body)?.group(1);

      final proj = projectOntoRoute(lat, lng, points);
      waypoints.add(
        RouteWaypoint(
          id: _uuid.v4(),
          latitude: lat,
          longitude: lng,
          title: wpName,
          note: wpDesc,
          type: WaypointTypeX.fromName(wpTypeRaw),
          distanceFromStartMeters: proj.distanceAlongRouteMeters,
        ),
      );
    }

    if (waypoints.isEmpty && points.length >= 4) {
      waypoints.addAll(detectTurnWaypoints(points));
    }

    final durationSec = points.length >= 2
        ? ((points.last.timestampMs - points.first.timestampMs) / 1000)
            .round()
            .clamp(0, 86400 * 7)
        : 0;

    final now = DateTime.now();
    return SavedRoute(
      id: _uuid.v4(),
      name: _xmlUnescape(nameMatch?.group(1) ?? fallbackName ?? 'Imported Route'),
      description: _xmlUnescape(descMatch?.group(1) ?? ''),
      tags: const ['Imported', 'GPX'],
      storageMode: StorageMode.localOnly,
      syncStatus: SyncStatus.localOnly,
      createdAt: now,
      updatedAt: now,
      totalDistanceMeters: cumDist,
      durationSeconds: durationSec,
      bounds: GeoBounds.fromPoints(points),
      points: points,
      waypoints: waypoints,
    );
  }

  static String _xmlEscape(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _xmlUnescape(String input) => input
      .replaceAll('&apos;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&gt;', '>')
      .replaceAll('&lt;', '<')
      .replaceAll('&amp;', '&');
}
