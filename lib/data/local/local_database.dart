import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../../domain/models/route_point.dart';
import '../../domain/models/route_waypoint.dart';
import '../../domain/models/saved_route.dart';
import '../map/web_tile_cache.dart';

/// Offline-first SQLite database storing:
/// 1. Saved routes (metadata, tags, local/cloud sync flags)
/// 2. Full high-resolution GPS breadcrumb points
/// 3. User landmark pins & auto-detected turn waypoints
/// 4. Cached offline map tiles (PNG blobs) for zero-internet map rendering
class LocalDatabase {
  LocalDatabase({String? overrideDbPath}) : _overrideDbPath = overrideDbPath;

  final String? _overrideDbPath;
  Database? _db;

  // Web browser persistence fallback (SharedPreferences + in-memory tile cache)
  static const _webRoutesPrefix = 'rm_web_saved_routes_v2_';
  final Map<String, Uint8List> _webTileCache = {};

  Future<List<SavedRoute>> _webReadRoutes(String ownerId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_webRoutesPrefix$ownerId') ??
        (ownerId == 'guest' ? prefs.getString('rm_web_saved_routes_v1') : null);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => SavedRoute.fromFullJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _webWriteRoutes(String ownerId, List<SavedRoute> routes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_webRoutesPrefix$ownerId',
      jsonEncode(routes.map((r) => r.toFullJson()).toList()),
    );
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final String dbPath;
    if (_overrideDbPath != null) {
      dbPath = _overrideDbPath;
    } else {
      final dir = await getApplicationDocumentsDirectory();
      dbPath = p.join(dir.path, 'routemap_v1.db');
    }

    return openDatabase(
      dbPath,
      version: 2,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE routes ADD COLUMN owner_id TEXT NOT NULL DEFAULT 'guest'",
          );
        }
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE routes (
            id TEXT PRIMARY KEY,
            owner_id TEXT NOT NULL DEFAULT 'guest',
            name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            tags_json TEXT NOT NULL DEFAULT '[]',
            storage_mode TEXT NOT NULL DEFAULT 'localOnly',
            sync_status TEXT NOT NULL DEFAULT 'localOnly',
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            total_distance_meters REAL NOT NULL,
            duration_seconds INTEGER NOT NULL,
            min_lat REAL NOT NULL,
            max_lat REAL NOT NULL,
            min_lng REAL NOT NULL,
            max_lng REAL NOT NULL,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            usage_count INTEGER NOT NULL DEFAULT 0,
            has_offline_tiles INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE route_points (
            route_id TEXT NOT NULL,
            seq_index INTEGER NOT NULL,
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            altitude REAL NOT NULL DEFAULT 0,
            speed_mps REAL NOT NULL DEFAULT 0,
            heading REAL NOT NULL DEFAULT 0,
            accuracy REAL NOT NULL DEFAULT 0,
            timestamp_ms INTEGER NOT NULL,
            cumulative_distance_meters REAL NOT NULL DEFAULT 0,
            PRIMARY KEY (route_id, seq_index),
            FOREIGN KEY (route_id) REFERENCES routes(id) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE TABLE route_waypoints (
            id TEXT PRIMARY KEY,
            route_id TEXT NOT NULL,
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            title TEXT NOT NULL,
            note TEXT NOT NULL DEFAULT '',
            type TEXT NOT NULL DEFAULT 'customLandmark',
            distance_from_start_meters REAL NOT NULL DEFAULT 0,
            is_auto_generated INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY (route_id) REFERENCES routes(id) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE INDEX idx_route_waypoints_route ON route_waypoints(route_id)
        ''');

        await db.execute('''
          CREATE TABLE cached_tiles (
            tile_key TEXT PRIMARY KEY,
            bytes BLOB NOT NULL,
            saved_at_ms INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  Future<void> upsertRoute(SavedRoute route) async {
    if (kIsWeb) {
      final list = await _webReadRoutes(route.ownerId);
      final idx = list.indexWhere((r) => r.id == route.id);
      if (idx >= 0) {
        list[idx] = route;
      } else {
        list.add(route);
      }
      await _webWriteRoutes(route.ownerId, list);
      return;
    }
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert(
        'routes',
        route.toMetadataMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await txn.delete(
        'route_points',
        where: 'route_id = ?',
        whereArgs: [route.id],
      );
      final ptBatch = txn.batch();
      for (var i = 0; i < route.points.length; i++) {
        ptBatch.insert('route_points', {
          ...route.points[i].toMap(),
          'route_id': route.id,
          'seq_index': i,
        });
      }
      await ptBatch.commit(noResult: true);

      await txn.delete(
        'route_waypoints',
        where: 'route_id = ?',
        whereArgs: [route.id],
      );
      final wpBatch = txn.batch();
      for (final wp in route.waypoints) {
        wpBatch.insert(
          'route_waypoints',
          {
            ...wp.toMap(),
            'route_id': route.id,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await wpBatch.commit(noResult: true);
    });
  }

  Future<List<SavedRoute>> getAllRoutes({
    String ownerId = 'guest',
    bool includePendingDelete = false,
  }) async {
    if (kIsWeb) {
      final list = await _webReadRoutes(ownerId);
      final filtered = includePendingDelete
          ? list
          : list
              .where((r) => r.syncStatus != SyncStatus.pendingDelete)
              .toList();
      filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return filtered;
    }
    final db = await database;
    final rows = await db.query(
      'routes',
      where: includePendingDelete
          ? 'owner_id = ?'
          : 'owner_id = ? AND sync_status != ?',
      whereArgs: includePendingDelete
          ? [ownerId]
          : [ownerId, SyncStatus.pendingDelete.name],
      orderBy: 'is_favorite DESC, updated_at_ms DESC',
    );

    final results = <SavedRoute>[];
    for (final row in rows) {
      final id = row['id'] as String;
      final ptRows = await db.query(
        'route_points',
        where: 'route_id = ?',
        whereArgs: [id],
        orderBy: 'seq_index ASC',
      );
      final wpRows = await db.query(
        'route_waypoints',
        where: 'route_id = ?',
        whereArgs: [id],
        orderBy: 'distance_from_start_meters ASC',
      );
      results.add(
        SavedRoute.fromMetadataMap(
          row,
          points: ptRows.map(RoutePoint.fromMap).toList(),
          waypoints: wpRows.map(RouteWaypoint.fromMap).toList(),
        ),
      );
    }
    return results;
  }

  Future<SavedRoute?> getRouteById(String id, {String ownerId = 'guest'}) async {
    if (kIsWeb) {
      final list = await _webReadRoutes(ownerId);
      for (final r in list) {
        if (r.id == id) return r;
      }
      return null;
    }
    final db = await database;
    final rows = await db.query('routes', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final ptRows = await db.query(
      'route_points',
      where: 'route_id = ?',
      whereArgs: [id],
      orderBy: 'seq_index ASC',
    );
    final wpRows = await db.query(
      'route_waypoints',
      where: 'route_id = ?',
      whereArgs: [id],
      orderBy: 'distance_from_start_meters ASC',
    );
    return SavedRoute.fromMetadataMap(
      rows.first,
      points: ptRows.map(RoutePoint.fromMap).toList(),
      waypoints: wpRows.map(RouteWaypoint.fromMap).toList(),
    );
  }

  Future<void> deleteRouteHard(String id, {String ownerId = 'guest'}) async {
    if (kIsWeb) {
      final list = await _webReadRoutes(ownerId);
      list.removeWhere((r) => r.id == id);
      await _webWriteRoutes(ownerId, list);
      return;
    }
    final db = await database;
    await db.delete('routes', where: 'id = ?', whereArgs: [id]);
  }

  // --- Offline Map Tile Cache ---

  Future<Uint8List?> getCachedTile(String key) async {
    if (kIsWeb) {
      return _webTileCache[key] ?? await getWebCachedTile(key);
    }
    final db = await database;
    final rows = await db.query(
      'cached_tiles',
      columns: ['bytes'],
      where: 'tile_key = ?',
      whereArgs: [key],
    );
    if (rows.isEmpty) return null;
    return rows.first['bytes'] as Uint8List;
  }

  Future<void> putCachedTile(String key, Uint8List bytes) async {
    if (kIsWeb) {
      _webTileCache[key] = bytes;
      await putWebCachedTile(key, bytes);
      return;
    }
    final db = await database;
    await db.insert(
      'cached_tiles',
      {
        'tile_key': key,
        'bytes': bytes,
        'saved_at_ms': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> getCachedTileCount() async {
    if (kIsWeb) {
      final count = await getWebCachedTileCount();
      return count > 0 ? count : _webTileCache.length;
    }
    final db = await database;
    final res = await db.rawQuery('SELECT COUNT(*) as c FROM cached_tiles');
    return (res.first['c'] as num?)?.toInt() ?? 0;
  }

  Future<void> clearCachedTiles() async {
    if (kIsWeb) {
      _webTileCache.clear();
      await clearWebCachedTiles();
      return;
    }
    final db = await database;
    await db.delete('cached_tiles');
  }

  Future<void> close() async {
    final db = _db;
    if (db != null) {
      await db.close();
      _db = null;
    }
  }
}
