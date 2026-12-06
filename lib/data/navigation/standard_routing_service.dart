import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../../core/geo/geo_math.dart';
import '../../domain/models/route_point.dart';
import '../../domain/models/route_waypoint.dart';
import '../../domain/models/saved_route.dart';

enum TravelMode { driving, cycling, walking }

extension TravelModeX on TravelMode {
  String get label {
    switch (this) {
      case TravelMode.driving:
        return 'Drive';
      case TravelMode.cycling:
        return 'Bike';
      case TravelMode.walking:
        return 'Walk';
    }
  }

  String get osrmProfile {
    switch (this) {
      case TravelMode.driving:
        return 'driving';
      case TravelMode.cycling:
        return 'cycling';
      case TravelMode.walking:
        return 'foot';
    }
  }
}

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.name,
    required this.subtitle,
    required this.latitude,
    required this.longitude,
  });

  final String name;
  final String subtitle;
  final double latitude;
  final double longitude;
}

/// Standard point-to-point search (Nominatim) + turn-by-turn routing (OSRM)
/// so RouteMap also works like a regular navigation app alongside custom
/// shortcut mapping.
class StandardRoutingService {
  StandardRoutingService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;
  static const _uuid = Uuid();

  Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    double? nearLat,
    double? nearLng,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const [];

    final params = <String, String>{
      'q': trimmed,
      'format': 'jsonv2',
      'limit': '6',
      'addressdetails': '1',
    };
    if (nearLat != null && nearLng != null) {
      params['viewbox'] =
          '${nearLng - 0.5},${nearLat + 0.5},${nearLng + 0.5},${nearLat - 0.5}';
    }

    final uri = Uri.https('nominatim.openstreetmap.org', '/search', params);
    final resp = await _client.get(uri).timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return const [];

    final list = jsonDecode(resp.body) as List<dynamic>;
    return list.map((item) {
      final map = Map<String, dynamic>.from(item as Map);
      final display = (map['display_name'] as String?) ?? '';
      final parts = display.split(',').map((s) => s.trim()).toList();
      final title = (map['name'] as String?)?.isNotEmpty == true
          ? map['name'] as String
          : (parts.isNotEmpty ? parts.first : display);
      final subtitle =
          parts.length > 1 ? parts.skip(1).take(3).join(', ') : '';

      return PlaceSuggestion(
        name: title,
        subtitle: subtitle,
        latitude: double.parse('${map['lat']}'),
        longitude: double.parse('${map['lon']}'),
      );
    }).toList();
  }

  /// Fetches a standard turn-by-turn route from (startLat, startLng) to
  /// [destination] and converts it into a [SavedRoute] compatible with
  /// [ActiveNavigationScreen].
  Future<SavedRoute?> buildRouteToPlace({
    required double startLat,
    required double startLng,
    required PlaceSuggestion destination,
    TravelMode mode = TravelMode.driving,
  }) async {
    final path =
        '/route/v1/${mode.osrmProfile}/$startLng,$startLat;${destination.longitude},${destination.latitude}';
    final uri = Uri.https('router.project-osrm.org', path, {
      'overview': 'full',
      'geometries': 'geojson',
      'steps': 'true',
    });

    final resp = await _client.get(uri).timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return null;

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final routes = data['routes'] as List<dynamic>? ?? const [];
    if (routes.isEmpty) return null;

    final primary = Map<String, dynamic>.from(routes.first as Map);
    final geometry = Map<String, dynamic>.from(primary['geometry'] as Map);
    final coords = geometry['coordinates'] as List<dynamic>;

    final points = <RoutePoint>[];
    double cumDist = 0.0;
    final baseTs = DateTime.now().millisecondsSinceEpoch;

    for (var i = 0; i < coords.length; i++) {
      final c = coords[i] as List<dynamic>;
      final lng = (c[0] as num).toDouble();
      final lat = (c[1] as num).toDouble();
      double heading = 0.0;
      if (points.isNotEmpty) {
        final prev = points.last;
        cumDist +=
            GeoMath.distanceMeters(prev.latitude, prev.longitude, lat, lng);
        heading =
            GeoMath.bearingDegrees(prev.latitude, prev.longitude, lat, lng);
      }
      points.add(
        RoutePoint(
          latitude: lat,
          longitude: lng,
          heading: heading,
          timestampMs: baseTs + i * 1000,
          cumulativeDistanceMeters: cumDist,
        ),
      );
    }

    if (points.length < 2) return null;

    final waypoints = <RouteWaypoint>[];
    final legs = primary['legs'] as List<dynamic>? ?? const [];
    for (final legRaw in legs) {
      final leg = Map<String, dynamic>.from(legRaw as Map);
      final steps = leg['steps'] as List<dynamic>? ?? const [];
      for (final stepRaw in steps) {
        final step = Map<String, dynamic>.from(stepRaw as Map);
        final maneuver =
            Map<String, dynamic>.from(step['maneuver'] as Map? ?? const {});
        final loc = maneuver['location'] as List<dynamic>?;
        if (loc == null || loc.length < 2) continue;

        final lng = (loc[0] as num).toDouble();
        final lat = (loc[1] as num).toDouble();
        final typeStr = '${maneuver['type'] ?? ''}';
        final modStr = '${maneuver['modifier'] ?? ''}';
        final street = '${step['name'] ?? ''}'.trim();

        final wpType = _mapManeuverType(typeStr, modStr);
        final title = _formatManeuverTitle(typeStr, modStr, street);
        final proj = GeoMath.projectOntoRoute(lat, lng, points);

        waypoints.add(
          RouteWaypoint(
            id: _uuid.v4(),
            latitude: lat,
            longitude: lng,
            title: title,
            note: street,
            type: wpType,
            distanceFromStartMeters: proj.distanceAlongRouteMeters,
            isAutoGenerated: false,
          ),
        );
      }
    }

    final durationSec =
        ((primary['duration'] as num?)?.toDouble() ?? 0).round();
    final now = DateTime.now();

    return SavedRoute(
      id: _uuid.v4(),
      name: 'To ${destination.name}',
      description: destination.subtitle,
      tags: ['Navigation', mode.label],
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

  static WaypointType _mapManeuverType(String type, String modifier) {
    if (modifier.contains('uturn')) return WaypointType.uTurn;
    if (modifier == 'left' || modifier == 'sharp left') {
      return WaypointType.sharpLeft;
    }
    if (modifier == 'slight left') return WaypointType.slightLeft;
    if (modifier == 'right' || modifier == 'sharp right') {
      return WaypointType.sharpRight;
    }
    if (modifier == 'slight right') return WaypointType.slightRight;
    if (type == 'depart' || type == 'arrive') return WaypointType.customLandmark;
    return WaypointType.customLandmark;
  }

  static String _formatManeuverTitle(
    String type,
    String modifier,
    String street,
  ) {
    if (type == 'arrive') return 'Arrive at destination';
    if (type == 'depart') {
      return street.isNotEmpty ? 'Start on $street' : 'Start route';
    }
    final action = switch (modifier) {
      'left' => 'Turn left',
      'sharp left' => 'Sharp left',
      'slight left' => 'Bear left',
      'right' => 'Turn right',
      'sharp right' => 'Sharp right',
      'slight right' => 'Bear right',
      'uturn' => 'Make a U-turn',
      _ => 'Continue',
    };
    return street.isNotEmpty ? '$action onto $street' : action;
  }
}
