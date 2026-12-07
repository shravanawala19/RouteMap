import 'package:web/web.dart' as web;

/// Navigates the top-level browser window directly to [url] (no popup, no iframe).
void launchWebOAuthUrl(String url) {
  web.window.location.assign(url);
}

/// Reads OAuth response parameters (`id_token`, `error`, `error_description`)
/// from `window.location.hash`, then scrubs the hash from the URL bar.
Map<String, String> consumeWebOAuthHashParams() {
  final rawHash = web.window.location.hash;
  if (rawHash.isEmpty || rawHash.length <= 1) return const {};
  final fragment = rawHash.startsWith('#') ? rawHash.substring(1) : rawHash;
  if (!fragment.contains('id_token=') && !fragment.contains('error=')) {
    return const {};
  }
  final params = Uri.splitQueryString(fragment);
  // Scrub token from address bar without reloading the page.
  final cleanUrl =
      '${web.window.location.origin}${web.window.location.pathname}${web.window.location.search}';
  web.window.history.replaceState(null, '', cleanUrl);
  return params;
}
