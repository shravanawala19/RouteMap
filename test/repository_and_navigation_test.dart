import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:routemap/core/audio/voice_guidance_service.dart';
import 'package:routemap/data/cloud/cloud_sync_service.dart';
import 'package:routemap/data/cloud/live_location_service.dart';
import 'package:routemap/data/local/local_database.dart';
import 'package:routemap/data/repositories/route_repository.dart';
import 'package:routemap/domain/models/live_location_session.dart';
import 'package:routemap/domain/models/route_point.dart';
import 'package:routemap/domain/models/route_waypoint.dart';
import 'package:routemap/domain/models/saved_route.dart';
import 'package:routemap/features/navigate/route_navigation_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('LocalDatabase & RouteRepository persist routes, cloud flags, and offline tiles', () async {
    final db = LocalDatabase(overrideDbPath: inMemoryDatabasePath);
    final repo = RouteRepository(
      localDatabase: db,
      cloudSyncService: CloudSyncService(),
    );

    final pts = [
      const RoutePoint(
        latitude: 12.9700,
        longitude: 77.5900,
        timestampMs: 1000,
        cumulativeDistanceMeters: 0,
      ),
      const RoutePoint(
        latitude: 12.9710,
        longitude: 77.5900,
        timestampMs: 5000,
        cumulativeDistanceMeters: 111.2,
      ),
    ];

    final route = SavedRoute(
      id: 'local-1',
      name: 'Market Shortcut',
      storageMode: StorageMode.localOnly,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      totalDistanceMeters: 111.2,
      durationSeconds: 4,
      bounds: GeoBounds.fromPoints(pts),
      points: pts,
      waypoints: const [
        RouteWaypoint(
          id: 'wp-1',
          latitude: 12.9705,
          longitude: 77.5900,
          title: 'Alley Gate',
          distanceFromStartMeters: 55.6,
        ),
      ],
    );

    final saved = await repo.saveRoute(route);
    expect(saved.syncStatus, SyncStatus.localOnly);

    final loaded = await repo.getRoute('local-1');
    expect(loaded, isNotNull);
    expect(loaded!.points.length, 2);
    expect(loaded.waypoints.first.title, 'Alley Gate');

    // Toggle to cloudSynced -> queues pendingUpload when offline/unconfigured
    final cloudQueued =
        await repo.setStorageMode(loaded, StorageMode.cloudSynced);
    expect(cloudQueued.syncStatus, SyncStatus.pendingUpload);

    // Offline tile caching check
    await db.putCachedTile('15/234/567', Uint8List.fromList([1, 2, 3, 4]));
    expect(await db.getCachedTileCount(), 1);
    final tile = await db.getCachedTile('15/234/567');
    expect(tile, isNotNull);

    // Account-wise isolation check
    final userARoute = route.copyWith(id: 'user-a-1', ownerId: 'uid-alice');
    final userBRoute = route.copyWith(id: 'user-b-1', ownerId: 'uid-bob');
    await db.upsertRoute(userARoute);
    await db.upsertRoute(userBRoute);
    final aliceRoutes = await db.getAllRoutes(ownerId: 'uid-alice');
    final bobRoutes = await db.getAllRoutes(ownerId: 'uid-bob');
    expect(aliceRoutes.map((r) => r.id), ['user-a-1']);
    expect(bobRoutes.map((r) => r.id), ['user-b-1']);

    // Mutual live location session visibility check
    final session = LiveLocationSession(
      id: 'sess-1',
      fromUid: 'uid-alice',
      fromName: 'Alice',
      fromEmail: 'alice@example.com',
      toUid: 'uid-bob',
      toName: 'Bob',
      toEmail: 'bob@example.com',
      status: LiveSessionStatus.accepted,
      fromSharing: true,
      toSharing: true,
      fromLocation: const LivePeerCoordinate(
        latitude: 12.9716,
        longitude: 77.5946,
        updatedAtMs: 1000,
      ),
      toLocation: const LivePeerCoordinate(
        latitude: 12.9756,
        longitude: 77.6066,
        updatedAtMs: 1000,
      ),
      updatedAtMs: 1000,
    );
    expect(session.peerLocationFor('uid-alice')?.latitude, 12.9756);
    expect(session.peerLocationFor('uid-bob')?.latitude, 12.9716);

    // Unique username normalization & validation
    expect(LiveLocationService.normalizeUsername(' @Shravan_19 '), 'shravan_19');
    expect(LiveLocationService.isValidUsername('@shravan_19'), isTrue);
    expect(LiveLocationService.isValidUsername('ab'), isFalse);
    expect(LiveLocationService.isValidUsername('bad name!'), isFalse);

    await db.close();
  });

  test('RouteNavigationController tracks progress, detects off-route, and arrives', () async {
    final nav = RouteNavigationController(
      voiceService: VoiceGuidanceService(),
      offRouteThresholdMeters: 25.0,
    );

    final pts = [
      const RoutePoint(
        latitude: 12.9700,
        longitude: 77.5900,
        timestampMs: 1000,
        cumulativeDistanceMeters: 0,
      ),
      const RoutePoint(
        latitude: 12.9710,
        longitude: 77.5900,
        timestampMs: 5000,
        cumulativeDistanceMeters: 111.2,
      ),
    ];

    final route = SavedRoute(
      id: 'nav-1',
      name: 'Test Path',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      totalDistanceMeters: 111.2,
      durationSeconds: 10,
      bounds: GeoBounds.fromPoints(pts),
      points: pts,
    );

    await nav.startNavigation(route, simulate: false, voiceEnabled: false);

    // On-route midpoint
    nav.processLocationUpdate(latitude: 12.9705, longitude: 77.5900);
    expect(nav.state.isOffRoute, isFalse);
    expect(nav.state.progressFraction, closeTo(0.5, 0.08));

    // Stray 55m off-route to the West
    nav.processLocationUpdate(latitude: 12.9705, longitude: 77.5895);
    expect(nav.state.isOffRoute, isTrue);
    expect(nav.state.statusBanner, contains('Off route'));

    // Reach destination
    nav.processLocationUpdate(latitude: 12.9710, longitude: 77.5900);
    expect(nav.state.isOffRoute, isFalse);
    expect(nav.state.hasArrived, isTrue);

    // Map path while navigating
    nav.toggleTripMapping();
    expect(nav.state.isMappingTrip, isTrue);
    nav.processLocationUpdate(latitude: 12.9715, longitude: 77.5905);
    expect(nav.state.mappedPoints.length, 2);
    final mapped = nav.buildMappedRoute(name: 'Detour Shortcut');
    expect(mapped, isNotNull);
    expect(mapped!.name, 'Detour Shortcut');
    expect(mapped.totalDistanceMeters, greaterThan(50));

    await nav.stopNavigation();
  });
}
