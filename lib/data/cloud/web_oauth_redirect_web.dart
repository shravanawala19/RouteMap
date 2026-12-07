import 'package:web/web.dart' as web;

/// Navigates the top-level browser window directly to [url] (no popup, no iframe).
void launchWebOAuthUrl(String url) {
  web.window.location.assign(url);
}

/// Reads OAuth response parameters (`id_token`, `error`, `error_description`)
/// captured by `index.html` in `sessionStorage` (before Flutter's router wipes
/// `location.hash`), falling back to `window.location.hash`.
Map<String, String> consumeWebOAuthHashParams() {
  String rawHash = '';
  try {
    final stored = web.window.sessionStorage.getItem('rm_oauth_hash');
    if (stored != null && stored.isNotEmpty) {
      rawHash = stored;
      web.window.sessionStorage.removeItem('rm_oauth_hash');
    }
  } catch (_) {}

  if (rawHash.isEmpty) {
    rawHash = web.window.location.hash;
  }
  if (rawHash.isEmpty || rawHash.length <= 1) return const {};
  final fragment = rawHash.startsWith('#') ? rawHash.substring(1) : rawHash;
  if (!fragment.contains('id_token=') && !fragment.contains('error=')) {
    return const {};
  }
  final params = Uri.splitQueryString(fragment);
  if (web.window.location.hash.contains('id_token=') ||
      web.window.location.hash.contains('error=')) {
    final cleanUrl =
        '${web.window.location.origin}${web.window.location.pathname}${web.window.location.search}';
    web.window.history.replaceState(null, '', cleanUrl);
  }
  return params;
}
