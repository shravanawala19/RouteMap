import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:routemap/data/navigation/standard_routing_service.dart';
import 'package:routemap/domain/models/route_waypoint.dart';

void main() {
  test('StandardRoutingService parses Nominatim search and OSRM route steps',
      () async {
    final mock = MockClient((req) async {
      if (req.url.host.contains('nominatim')) {
        return http.Response(
          jsonEncode([
            {
              'name': 'MG Road Metro',
              'display_name': 'MG Road Metro, Bengaluru, Karnataka, India',
              'lat': '12.9756',
              'lon': '77.6066',
            }
          ]),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'routes': [
            {
              'duration': 240.0,
              'geometry': {
                'coordinates': [
                  [77.5946, 12.9716],
                  [77.6000, 12.9735],
                  [77.6066, 12.9756],
                ],
              },
              'legs': [
                {
                  'steps': [
                    {
                      'name': 'Kasturba Road',
                      'maneuver': {
                        'type': 'depart',
                        'modifier': '',
                        'location': [77.5946, 12.9716],
                      },
                    },
                    {
                      'name': 'MG Road',
                      'maneuver': {
                        'type': 'turn',
                        'modifier': 'right',
                        'location': [77.6000, 12.9735],
                      },
                    },
                    {
                      'name': '',
                      'maneuver': {
                        'type': 'arrive',
                        'modifier': '',
                        'location': [77.6066, 12.9756],
                      },
                    },
                  ],
                }
              ],
            }
          ]
        }),
        200,
      );
    });

    final service = StandardRoutingService(client: mock);
    final places = await service.searchPlaces('MG Road');
    expect(places.length, 1);
    expect(places.first.name, 'MG Road Metro');

    final route = await service.buildRouteToPlace(
      startLat: 12.9716,
      startLng: 77.5946,
      destination: places.first,
      mode: TravelMode.driving,
    );
    expect(route, isNotNull);
    expect(route!.points.length, 3);
    expect(route.waypoints.length, 3);
    expect(route.waypoints[1].type, WaypointType.sharpRight);
    expect(route.waypoints[1].title, 'Turn right onto MG Road');
  });
}
