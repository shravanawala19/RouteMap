import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../../data/cloud/cloud_sync_service.dart';
import '../../data/cloud/live_location_service.dart';
import '../../data/local/local_database.dart';
import '../../data/navigation/standard_routing_service.dart';
import '../../data/repositories/route_repository.dart';
import '../../domain/models/live_location_session.dart';
import '../../domain/models/saved_route.dart';
import '../../features/navigate/route_navigation_controller.dart';
import '../../features/record/route_recorder_controller.dart';
import '../audio/voice_guidance_service.dart';
import '../settings/app_settings.dart';

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  final db = LocalDatabase();
  ref.onDispose(db.close);
  return db;
});

final cloudSyncServiceProvider = Provider<CloudSyncService>((ref) {
  return CloudSyncService();
});

final authStateProvider = StreamProvider<CloudAccount?>((ref) {
  return ref.watch(cloudSyncServiceProvider).authStateChanges();
});

final standardRoutingProvider = Provider<StandardRoutingService>((ref) {
  return StandardRoutingService();
});

final liveLocationServiceProvider = Provider<LiveLocationService>((ref) {
  final service = LiveLocationService(
    cloudSync: ref.watch(cloudSyncServiceProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

final liveSessionsProvider = StreamProvider<List<LiveLocationSession>>((ref) {
  return ref.watch(liveLocationServiceProvider).watchMySessions();
});

final myActiveShareTokensProvider = StreamProvider<List<String>>((ref) {
  return ref.watch(liveLocationServiceProvider).watchMyActiveShareTokens();
});

/// Reads `?share=<token>` from the browser URL (if opened via a live share link).
final sharedLinkTokenProvider = Provider<String?>((ref) {
  final token = Uri.base.queryParameters['share']?.trim();
  return (token != null && token.isNotEmpty) ? token : null;
});

final sharedLinkPeerProvider = StreamProvider<LivePeerMarker?>((ref) {
  final token = ref.watch(sharedLinkTokenProvider);
  if (token == null) return Stream.value(null);
  return ref.watch(liveLocationServiceProvider).watchSharedLinkMarker(token);
});

final livePeersProvider = Provider<List<LivePeerMarker>>((ref) {
  final sessions = ref.watch(liveSessionsProvider).valueOrNull ?? const [];
  final sharedPeer = ref.watch(sharedLinkPeerProvider).valueOrNull;
  final myUid = ref.watch(cloudSyncServiceProvider).currentUserId;

  final peers = <LivePeerMarker>[];
  if (myUid != null) {
    for (final s in sessions) {
      final loc = s.peerLocationFor(myUid);
      if (loc != null) {
        peers.add(
          LivePeerMarker(
            sessionId: s.id,
            name: s.peerName(myUid),
            latitude: loc.latitude,
            longitude: loc.longitude,
            heading: loc.heading,
          ),
        );
      }
    }
  }
  if (sharedPeer != null) {
    peers.add(sharedPeer);
  }
  return peers;
});

final routeRepositoryProvider = Provider<RouteRepository>((ref) {
  final repo = RouteRepository(
    localDatabase: ref.watch(localDatabaseProvider),
    cloudSyncService: ref.watch(cloudSyncServiceProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final appSettingsProvider =
    StateNotifierProvider<AppSettingsNotifier, AppSettings>(
  (ref) => AppSettingsNotifier(),
);

final voiceGuidanceProvider = Provider<VoiceGuidanceService>((ref) {
  return VoiceGuidanceService();
});

final routeRecorderProvider =
    StateNotifierProvider<RouteRecorderController, RecordingState>(
  (ref) => RouteRecorderController(),
);

final routeNavigationProvider =
    StateNotifierProvider<RouteNavigationController, NavigationState>((ref) {
  final initialSettings = ref.read(appSettingsProvider);
  final controller = RouteNavigationController(
    voiceService: ref.read(voiceGuidanceProvider),
    offRouteThresholdMeters: initialSettings.offRouteThresholdMeters,
  );
  ref.listen<AppSettings>(appSettingsProvider, (_, next) {
    controller.setOffRouteThreshold(next.offRouteThresholdMeters);
  });
  return controller;
});

/// Live internet connectivity status (true = online, false = offline GPS-only).
final isOnlineProvider = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  final initial = await connectivity.checkConnectivity();
  yield initial.any((r) => r != ConnectivityResult.none);
  await for (final results in connectivity.onConnectivityChanged) {
    yield results.any((r) => r != ConnectivityResult.none);
  }
});

/// Reactive list of all saved routes (local + cloud-synced).
final savedRoutesProvider = StreamProvider<List<SavedRoute>>((ref) async* {
  final repo = ref.watch(routeRepositoryProvider);
  final initial = await repo.loadRoutes();
  yield initial;
  yield* repo.routesStream;
});

/// Live current device location stream so the user always sees their real
/// position on the map even before starting a recording or navigation session.
class CurrentLocationNotifier extends StateNotifier<Position?> {
  CurrentLocationNotifier() : super(null) {
    refresh();
  }

  Future<void> refresh() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled && !kIsWeb) return;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (mounted) state = pos;
    } catch (_) {
      // Permission denied or unavailable on headless/simulator devices
    }
  }
}

final currentLocationProvider =
    StateNotifierProvider<CurrentLocationNotifier, Position?>(
  (ref) => CurrentLocationNotifier(),
);
