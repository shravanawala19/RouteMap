import 'dart:async';
import '../../core/geo/geo_math.dart';
import '../../domain/models/saved_route.dart';
import '../cloud/cloud_sync_service.dart';
import '../local/local_database.dart';

class SyncSummary {
  const SyncSummary({
    required this.uploaded,
    required this.downloaded,
    required this.deleted,
    required this.cloudConfigured,
    this.message,
  });

  final int uploaded;
  final int downloaded;
  final int deleted;
  final bool cloudConfigured;
  final String? message;
}

/// Offline-first repository combining SQLite local persistence with optional
/// Firebase Cloud Sync and GPX import/export.
class RouteRepository {
  RouteRepository({
    required this.localDatabase,
    required this.cloudSyncService,
  });

  final LocalDatabase localDatabase;
  final CloudSyncService cloudSyncService;

  final _routesController = StreamController<List<SavedRoute>>.broadcast();
  Stream<List<SavedRoute>> get routesStream => _routesController.stream;

  String get _ownerId => cloudSyncService.activeOwnerId;

  Future<List<SavedRoute>> loadRoutes() async {
    final routes = await localDatabase.getAllRoutes(ownerId: _ownerId);
    if (!_routesController.isClosed) {
      _routesController.add(routes);
    }
    return routes;
  }

  Future<SavedRoute?> getRoute(String id) =>
      localDatabase.getRouteById(id, ownerId: _ownerId);

  /// Saves a route locally first (scoped to the active account), and if
  /// [StorageMode.cloudSynced] is selected, queues or uploads to Firestore.
  Future<SavedRoute> saveRoute(SavedRoute route) async {
    final desiredStatus = route.storageMode == StorageMode.cloudSynced
        ? SyncStatus.pendingUpload
        : SyncStatus.localOnly;

    var toSave = route.copyWith(
      ownerId: _ownerId,
      syncStatus: desiredStatus,
      updatedAt: DateTime.now(),
    );

    await localDatabase.upsertRoute(toSave);

    if (toSave.storageMode == StorageMode.cloudSynced &&
        cloudSyncService.isAvailable) {
      final uploaded = await cloudSyncService.uploadRoute(toSave);
      if (uploaded) {
        toSave = toSave.copyWith(syncStatus: SyncStatus.synced);
        await localDatabase.upsertRoute(toSave);
      }
    }

    await loadRoutes();
    return toSave;
  }

  /// Toggles a route between Local-Only and Cloud-Synced storage.
  Future<SavedRoute> setStorageMode(SavedRoute route, StorageMode mode) async {
    if (mode == StorageMode.localOnly &&
        route.syncStatus == SyncStatus.synced &&
        cloudSyncService.isAvailable) {
      await cloudSyncService.deleteRoute(route.id);
    }
    return saveRoute(route.copyWith(storageMode: mode));
  }

  Future<SavedRoute> toggleFavorite(SavedRoute route) async {
    return saveRoute(route.copyWith(isFavorite: !route.isFavorite));
  }

  Future<SavedRoute> markOfflineTilesReady(SavedRoute route) async {
    final updated = route.copyWith(hasOfflineTiles: true);
    await localDatabase.upsertRoute(updated);
    await loadRoutes();
    return updated;
  }

  Future<void> incrementUsage(SavedRoute route) async {
    final existing = await getRoute(route.id);
    if (existing == null) return;
    final updated = existing.copyWith(usageCount: existing.usageCount + 1);
    await localDatabase.upsertRoute(updated);
    await loadRoutes();
  }

  Future<void> deleteRoute(SavedRoute route) async {
    if (route.storageMode == StorageMode.cloudSynced &&
        route.syncStatus == SyncStatus.synced) {
      if (cloudSyncService.isAvailable) {
        final ok = await cloudSyncService.deleteRoute(route.id);
        if (ok) {
          await localDatabase.deleteRouteHard(route.id, ownerId: _ownerId);
        } else {
          await localDatabase.upsertRoute(
            route.copyWith(syncStatus: SyncStatus.pendingDelete),
          );
        }
      } else {
        await localDatabase.upsertRoute(
          route.copyWith(syncStatus: SyncStatus.pendingDelete),
        );
      }
    } else {
      await localDatabase.deleteRouteHard(route.id, ownerId: _ownerId);
    }
    await loadRoutes();
  }

  /// Imports a GPX 1.1 file string and stores it locally.
  Future<SavedRoute> importGpxString(String gpx, {String? fallbackName}) async {
    final parsed = GeoMath.importFromGpx(gpx, fallbackName: fallbackName);
    return saveRoute(parsed);
  }

  /// Reconciles pending uploads, pending deletes, and remote routes with Cloud.
  Future<SyncSummary> syncWithCloud() async {
    if (!cloudSyncService.isAvailable) {
      final ready = await cloudSyncService.tryInitialize();
      if (!ready) {
        return SyncSummary(
          uploaded: 0,
          downloaded: 0,
          deleted: 0,
          cloudConfigured: false,
          message: cloudSyncService.lastError ??
              'Firebase is not configured yet. Routes remain safely stored locally.',
        );
      }
    }

    var uploaded = 0;
    var downloaded = 0;
    var deleted = 0;

    final allLocal = await localDatabase.getAllRoutes(
      ownerId: _ownerId,
      includePendingDelete: true,
    );

    for (final route in allLocal) {
      if (route.syncStatus == SyncStatus.pendingDelete) {
        final ok = await cloudSyncService.deleteRoute(route.id);
        if (ok) {
          await localDatabase.deleteRouteHard(route.id, ownerId: _ownerId);
          deleted++;
        }
      } else if (route.storageMode == StorageMode.cloudSynced &&
          route.syncStatus == SyncStatus.pendingUpload) {
        final ok = await cloudSyncService.uploadRoute(route);
        if (ok) {
          await localDatabase.upsertRoute(
            route.copyWith(syncStatus: SyncStatus.synced),
          );
          uploaded++;
        }
      }
    }

    final remoteRoutes = await cloudSyncService.fetchCloudRoutes();
    final localById = {for (final r in allLocal) r.id: r};
    for (final remote in remoteRoutes) {
      final local = localById[remote.id];
      if (local == null || remote.updatedAt.isAfter(local.updatedAt)) {
        await localDatabase.upsertRoute(
          remote.copyWith(
            ownerId: _ownerId,
            storageMode: StorageMode.cloudSynced,
            syncStatus: SyncStatus.synced,
          ),
        );
        downloaded++;
      }
    }

    await loadRoutes();
    return SyncSummary(
      uploaded: uploaded,
      downloaded: downloaded,
      deleted: deleted,
      cloudConfigured: true,
      message: 'Synced $uploaded up, $downloaded down, $deleted removed.',
    );
  }

  void dispose() {
    _routesController.close();
  }
}
