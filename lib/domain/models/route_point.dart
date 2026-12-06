import 'package:equatable/equatable.dart';

/// A single GPS coordinate sample along a recorded route.
class RoutePoint extends Equatable {
  const RoutePoint({
    required this.latitude,
    required this.longitude,
    this.altitude = 0.0,
    this.speedMps = 0.0,
    this.heading = 0.0,
    this.accuracy = 0.0,
    required this.timestampMs,
    this.cumulativeDistanceMeters = 0.0,
  });

  final double latitude;
  final double longitude;
  final double altitude;
  final double speedMps;
  final double heading;
  final double accuracy;
  final int timestampMs;
  final double cumulativeDistanceMeters;

  RoutePoint copyWith({
    double? latitude,
    double? longitude,
    double? altitude,
    double? speedMps,
    double? heading,
    double? accuracy,
    int? timestampMs,
    double? cumulativeDistanceMeters,
  }) {
    return RoutePoint(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      speedMps: speedMps ?? this.speedMps,
      heading: heading ?? this.heading,
      accuracy: accuracy ?? this.accuracy,
      timestampMs: timestampMs ?? this.timestampMs,
      cumulativeDistanceMeters:
          cumulativeDistanceMeters ?? this.cumulativeDistanceMeters,
    );
  }

  Map<String, dynamic> toMap() => {
        'latitude': latitude,
        'longitude': longitude,
        'altitude': altitude,
        'speed_mps': speedMps,
        'heading': heading,
        'accuracy': accuracy,
        'timestamp_ms': timestampMs,
        'cumulative_distance_meters': cumulativeDistanceMeters,
      };

  factory RoutePoint.fromMap(Map<String, dynamic> map) {
    return RoutePoint(
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble() ?? 0.0,
      speedMps: (map['speed_mps'] as num?)?.toDouble() ?? 0.0,
      heading: (map['heading'] as num?)?.toDouble() ?? 0.0,
      accuracy: (map['accuracy'] as num?)?.toDouble() ?? 0.0,
      timestampMs: (map['timestamp_ms'] as num?)?.toInt() ?? 0,
      cumulativeDistanceMeters:
          (map['cumulative_distance_meters'] as num?)?.toDouble() ?? 0.0,
    );
  }

  @override
  List<Object?> get props => [
        latitude,
        longitude,
        altitude,
        speedMps,
        heading,
        accuracy,
        timestampMs,
        cumulativeDistanceMeters,
      ];
}
