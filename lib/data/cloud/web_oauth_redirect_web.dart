import 'package:web/web.dart' as web;

/// Navigates the top-level browser window directly to [url] (no popup, no iframe).
void launchWebOAuthUrl(String url) {
  web.window.location.assign(url);
}

/// Reads OAuth response parameters (`id_token`, `error`, `error_description`)
/// captured by `index.html` in `sessionStorage` without deleting them yet,
/// so an interrupted page load cannot lose the token before Firebase finishes signing in.
Map<String, String> peekWebOAuthHashParams() {
  String rawHash = '';
  try {
    final stored = web.window.sessionStorage.getItem('rm_oauth_hash');
    if (stored != null && stored.isNotEmpty) {
      rawHash = stored;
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
    try {
      web.window.sessionStorage.setItem('rm_oauth_hash', rawHash);
    } catch (_) {}
    final cleanUrl =
        '${web.window.location.origin}${web.window.location.pathname}${web.window.location.search}';
    web.window.history.replaceState(null, '', cleanUrl);
  }
  return params;
}

void clearWebOAuthHashParams() {
  try {
    web.window.sessionStorage.removeItem('rm_oauth_hash');
  } catch (_) {}
}
