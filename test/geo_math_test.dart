import 'package:flutter_test/flutter_test.dart';
import 'package:routemap/core/geo/geo_math.dart';
import 'package:routemap/domain/models/route_point.dart';
import 'package:routemap/domain/models/route_waypoint.dart';
import 'package:routemap/domain/models/saved_route.dart';

List<RoutePoint> _makeLShapedShortcut() {
  final pts = <RoutePoint>[];
  double cum = 0;
  final coords = <(double, double)>[
    for (var i = 0; i <= 5; i++) (12.9700 + i * 0.0002, 77.5900),
    for (var i = 1; i <= 5; i++) (12.9710, 77.5900 + i * 0.0002),
  ];
  for (var i = 0; i < coords.length; i++) {
    final (lat, lng) = coords[i];
    if (i > 0) {
      cum += GeoMath.distanceMeters(
        coords[i - 1].$1,
        coords[i - 1].$2,
        lat,
        lng,
      );
    }
    pts.add(
      RoutePoint(
        latitude: lat,
        longitude: lng,
        timestampMs: 1700000000000 + i * 5000,
        cumulativeDistanceMeters: cum,
      ),
    );
  }
  return pts;
}

void main() {
  test('GeoMath Haversine & bearing accuracy', () {
    final d = GeoMath.distanceMeters(12.9700, 77.5900, 12.9710, 77.5900);
    expect(d, closeTo(111.2, 2.0));
    final b = GeoMath.bearingDegrees(12.9700, 77.5900, 12.9710, 77.5900);
    expect(b, closeTo(0.0, 0.5));
    expect(GeoMath.cardinalDirection(b), 'North');
  });

  test('GeoMath detects 90-degree right turn on L-shaped shortcut', () {
    final pts = _makeLShapedShortcut();
    final turns = GeoMath.detectTurnWaypoints(pts);
    expect(turns.length, 1);
    expect(turns.first.type, WaypointType.sharpRight);
  });

  test('GeoMath projects on-route and off-route points with recovery bearing', () {
    final pts = _makeLShapedShortcut();
    // Point ~50m west of the north-bound leg
    final offProj = GeoMath.projectOntoRoute(12.9705, 77.5895, pts);
    expect(offProj.distanceToRouteMeters, greaterThan(45));
    expect(GeoMath.cardinalDirection(offProj.bearingBackToRouteDegrees), 'East');
  });

  test('SavedRoute reversal flips turns and preserves endpoints', () {
    final pts = _makeLShapedShortcut();
    final turns = GeoMath.detectTurnWaypoints(pts);
    final route = SavedRoute(
      id: 'r1',
      name: 'Back Alley',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      totalDistanceMeters: pts.last.cumulativeDistanceMeters,
      durationSeconds: 50,
      bounds: GeoBounds.fromPoints(pts),
      points: pts,
      waypoints: turns,
    );
    final rev = route.reversed();
    expect(rev.points.first.latitude, route.points.last.latitude);
    expect(rev.waypoints.first.type, WaypointType.sharpLeft);
  });

  test('GPX 1.1 export and import round-trip preserves points & waypoints', () {
    final pts = _makeLShapedShortcut();
    final route = SavedRoute(
      id: 'gpx-1',
      name: 'Tea Shop Shortcut',
      description: 'Avoids main signal',
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
      totalDistanceMeters: pts.last.cumulativeDistanceMeters,
      durationSeconds: 50,
      bounds: GeoBounds.fromPoints(pts),
      points: pts,
      waypoints: [
        RouteWaypoint(
          id: 'w1',
          latitude: pts[5].latitude,
          longitude: pts[5].longitude,
          title: 'Turn by blue gate',
          note: 'Narrow lane',
          type: WaypointType.shortcutEntry,
          distanceFromStartMeters: pts[5].cumulativeDistanceMeters,
        ),
      ],
    );
    final gpx = GeoMath.exportToGpx(route);
    final parsed = GeoMath.importFromGpx(gpx);
    expect(parsed.name, 'Tea Shop Shortcut');
    expect(parsed.points.length, route.points.length);
    expect(parsed.waypoints.length, 1);
    expect(parsed.waypoints.first.title, 'Turn by blue gate');
  });
}
