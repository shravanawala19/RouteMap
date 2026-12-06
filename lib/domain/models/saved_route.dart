import 'dart:convert';
import 'package:equatable/equatable.dart';
import 'route_point.dart';
import 'route_waypoint.dart';

enum StorageMode {
  localOnly,
  cloudSynced,
}

enum SyncStatus {
  localOnly,
  pendingUpload,
  synced,
  pendingDelete,
}

class GeoBounds extends Equatable {
  const GeoBounds({
    required this.minLat,
    required this.maxLat,
    required this.minLng,
    required this.maxLng,
  });

  final double minLat;
  final double maxLat;
  final double minLng;
  final double maxLng;

  double get centerLat => (minLat + maxLat) / 2.0;
  double get centerLng => (minLng + maxLng) / 2.0;

  factory GeoBounds.fromPoints(List<RoutePoint> points) {
    if (points.isEmpty) {
      return const GeoBounds(minLat: 0, maxLat: 0, minLng: 0, maxLng: 0);
    }
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    return GeoBounds(
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
    );
  }

  Map<String, dynamic> toMap() => {
        'min_lat': minLat,
        'max_lat': maxLat,
        'min_lng': minLng,
        'max_lng': maxLng,
      };

  factory GeoBounds.fromMap(Map<String, dynamic> map) => GeoBounds(
        minLat: (map['min_lat'] as num?)?.toDouble() ?? 0.0,
        maxLat: (map['max_lat'] as num?)?.toDouble() ?? 0.0,
        minLng: (map['min_lng'] as num?)?.toDouble() ?? 0.0,
        maxLng: (map['max_lng'] as num?)?.toDouble() ?? 0.0,
      );

  @override
  List<Object?> get props => [minLat, maxLat, minLng, maxLng];
}

/// Complete saved shortcut/custom route with GPS breadcrumbs, landmarks,
/// and local/cloud sync state.
class SavedRoute extends Equatable {
  const SavedRoute({
    required this.id,
    required this.name,
    this.ownerId = 'guest',
    this.description = '',
    this.tags = const [],
    this.storageMode = StorageMode.localOnly,
    this.syncStatus = SyncStatus.localOnly,
    required this.createdAt,
    required this.updatedAt,
    required this.totalDistanceMeters,
    required this.durationSeconds,
    required this.bounds,
    required this.points,
    this.waypoints = const [],
    this.isFavorite = false,
    this.usageCount = 0,
    this.hasOfflineTiles = false,
  });

  final String id;
  final String name;
  final String ownerId;
  final String description;
  final List<String> tags;
  final StorageMode storageMode;
  final SyncStatus syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
  final double totalDistanceMeters;
  final int durationSeconds;
  final GeoBounds bounds;
  final List<RoutePoint> points;
  final List<RouteWaypoint> waypoints;
  final bool isFavorite;
  final int usageCount;
  final bool hasOfflineTiles;

  SavedRoute copyWith({
    String? id,
    String? name,
    String? ownerId,
    String? description,
    List<String>? tags,
    StorageMode? storageMode,
    SyncStatus? syncStatus,
    DateTime? createdAt,
    DateTime? updatedAt,
    double? totalDistanceMeters,
    int? durationSeconds,
    GeoBounds? bounds,
    List<RoutePoint>? points,
    List<RouteWaypoint>? waypoints,
    bool? isFavorite,
    int? usageCount,
    bool? hasOfflineTiles,
  }) {
    return SavedRoute(
      id: id ?? this.id,
      name: name ?? this.name,
      ownerId: ownerId ?? this.ownerId,
      description: description ?? this.description,
      tags: tags ?? this.tags,
      storageMode: storageMode ?? this.storageMode,
      syncStatus: syncStatus ?? this.syncStatus,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      totalDistanceMeters: totalDistanceMeters ?? this.totalDistanceMeters,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      bounds: bounds ?? this.bounds,
      points: points ?? this.points,
      waypoints: waypoints ?? this.waypoints,
      isFavorite: isFavorite ?? this.isFavorite,
      usageCount: usageCount ?? this.usageCount,
      hasOfflineTiles: hasOfflineTiles ?? this.hasOfflineTiles,
    );
  }

  /// Creates a reversed copy of this route (End -> Start) so users can navigate
  /// back out of a recorded shortcut.
  SavedRoute reversed() {
    if (points.isEmpty) return this;
    final total = totalDistanceMeters;
    final revPoints = points.reversed.map((p) {
      final revDist = (total - p.cumulativeDistanceMeters).clamp(0.0, total);
      final revHeading = (p.heading + 180.0) % 360.0;
      return p.copyWith(
        cumulativeDistanceMeters: revDist,
        heading: revHeading,
      );
    }).toList();

    final revWaypoints = waypoints.reversed.map((w) {
      final revDist = (total - w.distanceFromStartMeters).clamp(0.0, total);
      final revType = w.type.reversed;
      return w.copyWith(
        distanceFromStartMeters: revDist,
        type: revType,
        title: w.isAutoGenerated ? revType.label : w.title,
      );
    }).toList();

    return copyWith(
      name: '$name (Reverse)',
      points: revPoints,
      waypoints: revWaypoints,
    );
  }

  Map<String, dynamic> toMetadataMap() => {
        'id': id,
        'owner_id': ownerId,
        'name': name,
        'description': description,
        'tags_json': jsonEncode(tags),
        'storage_mode': storageMode.name,
        'sync_status': syncStatus.name,
        'created_at_ms': createdAt.millisecondsSinceEpoch,
        'updated_at_ms': updatedAt.millisecondsSinceEpoch,
        'total_distance_meters': totalDistanceMeters,
        'duration_seconds': durationSeconds,
        'min_lat': bounds.minLat,
        'max_lat': bounds.maxLat,
        'min_lng': bounds.minLng,
        'max_lng': bounds.maxLng,
        'is_favorite': isFavorite ? 1 : 0,
        'usage_count': usageCount,
        'has_offline_tiles': hasOfflineTiles ? 1 : 0,
      };

  Map<String, dynamic> toFullJson() => {
        ...toMetadataMap(),
        'points': points.map((p) => p.toMap()).toList(),
        'waypoints': waypoints.map((w) => w.toMap()).toList(),
      };

  factory SavedRoute.fromMetadataMap(
    Map<String, dynamic> map, {
    required List<RoutePoint> points,
    required List<RouteWaypoint> waypoints,
  }) {
    final rawTags = map['tags_json'] as String?;
    final tags = rawTags != null && rawTags.isNotEmpty
        ? (jsonDecode(rawTags) as List<dynamic>).map((e) => '$e').toList()
        : <String>[];

    return SavedRoute(
      id: map['id'] as String,
      ownerId: (map['owner_id'] as String?) ?? 'guest',
      name: map['name'] as String,
      description: (map['description'] as String?) ?? '',
      tags: tags,
      storageMode: StorageMode.values.firstWhere(
        (e) => e.name == map['storage_mode'],
        orElse: () => StorageMode.localOnly,
      ),
      syncStatus: SyncStatus.values.firstWhere(
        (e) => e.name == map['sync_status'],
        orElse: () => SyncStatus.localOnly,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['created_at_ms'] as num).toInt(),
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updated_at_ms'] as num).toInt(),
      ),
      totalDistanceMeters: (map['total_distance_meters'] as num).toDouble(),
      durationSeconds: (map['duration_seconds'] as num).toInt(),
      bounds: GeoBounds.fromMap(map),
      points: points,
      waypoints: waypoints,
      isFavorite: map['is_favorite'] == 1 || map['is_favorite'] == true,
      usageCount: (map['usage_count'] as num?)?.toInt() ?? 0,
      hasOfflineTiles:
          map['has_offline_tiles'] == 1 || map['has_offline_tiles'] == true,
    );
  }

  factory SavedRoute.fromFullJson(Map<String, dynamic> json) {
    final pts = (json['points'] as List<dynamic>? ?? const [])
        .map((e) => RoutePoint.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    final wps = (json['waypoints'] as List<dynamic>? ?? const [])
        .map((e) => RouteWaypoint.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
    return SavedRoute.fromMetadataMap(json, points: pts, waypoints: wps);
  }

  @override
  List<Object?> get props => [
        id,
        ownerId,
        name,
        description,
        tags,
        storageMode,
        syncStatus,
        createdAt,
        updatedAt,
        totalDistanceMeters,
        durationSeconds,
        bounds,
        points,
        waypoints,
        isFavorite,
        usageCount,
        hasOfflineTiles,
      ];
}
