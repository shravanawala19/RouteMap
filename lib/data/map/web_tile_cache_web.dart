import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

const _cacheName = 'routemap-tiles-v1';

String _tileUrlForKey(String key) => 'https://routemap.local/tiles/$key';

Future<Uint8List?> getWebCachedTile(String key) async {
  try {
    final cache = await web.window.caches.open(_cacheName).toDart;
    final resp = await cache.match(_tileUrlForKey(key).toJS).toDart;
    if (resp == null) return null;
    final buf = await resp.arrayBuffer().toDart;
    return buf.toDart.asUint8List();
  } catch (_) {
    return null;
  }
}

Future<void> putWebCachedTile(String key, Uint8List bytes) async {
  try {
    final cache = await web.window.caches.open(_cacheName).toDart;
    final init = web.ResponseInit(
      status: 200,
      headers: {'Content-Type': 'image/png'}.jsify()! as web.HeadersInit,
    );
    final resp = web.Response(bytes.toJS, init);
    await cache.put(_tileUrlForKey(key).toJS, resp).toDart;
  } catch (_) {
    // Ignore quota or private-browsing cache errors gracefully
  }
}

Future<int> getWebCachedTileCount() async {
  try {
    final cache = await web.window.caches.open(_cacheName).toDart;
    final keys = await cache.keys().toDart;
    return keys.toDart.length;
  } catch (_) {
    return 0;
  }
}

Future<void> clearWebCachedTiles() async {
  try {
    await web.window.caches.delete(_cacheName).toDart;
  } catch (_) {}
}
