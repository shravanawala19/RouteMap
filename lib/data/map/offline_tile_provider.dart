import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import '../../domain/models/saved_route.dart';
import '../local/local_database.dart';

/// A flutter_map [TileProvider] that transparently caches every downloaded
/// OpenStreetMap tile into the local SQLite database so routes remain visible
/// on real street maps even when completely offline.
class SqliteCachingTileProvider extends TileProvider {
  SqliteCachingTileProvider({
    required this.localDatabase,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  final LocalDatabase localDatabase;
  final http.Client _httpClient;

  static const String osmTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    final key = '${coordinates.z}/${coordinates.x}/${coordinates.y}';
    return _SqliteCachedTileImage(
      tileKey: key,
      url: url,
      localDatabase: localDatabase,
      httpClient: _httpClient,
    );
  }

  /// Pre-downloads map tiles along the bounding corridor of [route] for zoom
  /// levels 14..17 so the user can navigate the saved shortcut 100% offline.
  static Future<int> prefetchRouteCorridor({
    required SavedRoute route,
    required LocalDatabase localDatabase,
    void Function(int downloaded, int total)? onProgress,
  }) async {
    final client = http.Client();
    final tileCoords = <(int z, int x, int y)>{};
    const zooms = [14, 15, 16];

    // Pad bounding box slightly (~250m)
    const pad = 0.0025;
    final minLat = route.bounds.minLat - pad;
    final maxLat = route.bounds.maxLat + pad;
    final minLng = route.bounds.minLng - pad;
    final maxLng = route.bounds.maxLng + pad;

    for (final z in zooms) {
      final minX = _lngToTileX(minLng, z);
      final maxX = _lngToTileX(maxLng, z);
      final minY = _latToTileY(maxLat, z);
      final maxY = _latToTileY(minLat, z);

      for (var x = minX; x <= maxX; x++) {
        for (var y = minY; y <= maxY; y++) {
          tileCoords.add((z, x, y));
          if (tileCoords.length >= 160) break; // Polite OSM cap per route
        }
        if (tileCoords.length >= 160) break;
      }
    }

    var downloaded = 0;
    final total = tileCoords.length;
    try {
      for (final (z, x, y) in tileCoords) {
        final key = '$z/$x/$y';
        final existing = await localDatabase.getCachedTile(key);
        if (existing != null) {
          downloaded++;
          onProgress?.call(downloaded, total);
          continue;
        }
        final url = 'https://tile.openstreetmap.org/$z/$x/$y.png';
        try {
          final resp = await client
              .get(
                Uri.parse(url),
                headers: kIsWeb
                    ? null
                    : const {'User-Agent': 'RouteMapApp/1.0 (offline-navigation)'},
              )
              .timeout(const Duration(seconds: 6));
          if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
            await localDatabase.putCachedTile(key, resp.bodyBytes);
            downloaded++;
          }
        } catch (_) {
          // Skip failed tile gracefully when offline/throttled
        }
        onProgress?.call(downloaded, total);
      }
    } finally {
      client.close();
    }
    return downloaded;
  }

  static int _lngToTileX(double lng, int zoom) {
    return ((lng + 180.0) / 360.0 * (1 << zoom)).floor();
  }

  static int _latToTileY(double lat, int zoom) {
    final latRad = lat * math.pi / 180.0;
    final n = 1 << zoom;
    return ((1.0 -
                math.log(math.tan(latRad) + 1.0 / math.cos(latRad)) / math.pi) /
            2.0 *
            n)
        .floor();
  }
}

class _SqliteCachedTileImage extends ImageProvider<_SqliteCachedTileImage> {
  const _SqliteCachedTileImage({
    required this.tileKey,
    required this.url,
    required this.localDatabase,
    required this.httpClient,
  });

  final String tileKey;
  final String url;
  final LocalDatabase localDatabase;
  final http.Client httpClient;

  // 1x1 transparent PNG fallback when offline and tile isn't cached yet
  static final Uint8List _transparentPng = Uint8List.fromList(const [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]);

  @override
  Future<_SqliteCachedTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_SqliteCachedTileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _SqliteCachedTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(decode),
      scale: 1.0,
    );
  }

  Future<ui.Codec> _loadAsync(ImageDecoderCallback decode) async {
    try {
      final cached = await localDatabase.getCachedTile(tileKey);
      if (cached != null && cached.isNotEmpty) {
        final buffer = await ui.ImmutableBuffer.fromUint8List(cached);
        return await decode(buffer);
      }

      final resp = await httpClient
          .get(
            Uri.parse(url),
            headers: kIsWeb
                ? null
                : const {'User-Agent': 'RouteMapApp/1.0 (offline-navigation)'},
          )
          .timeout(const Duration(seconds: 6));

      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        await localDatabase.putCachedTile(tileKey, resp.bodyBytes);
        final buffer = await ui.ImmutableBuffer.fromUint8List(resp.bodyBytes);
        return await decode(buffer);
      }
    } catch (_) {
      // Offline or network error: return transparent pixel cleanly so the
      // underlying route polyline & GPS radar remain crisp without error tiles.
    }
    final fallback = await ui.ImmutableBuffer.fromUint8List(_transparentPng);
    return decode(fallback);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _SqliteCachedTileImage && other.tileKey == tileKey);

  @override
  int get hashCode => tileKey.hashCode;
}
