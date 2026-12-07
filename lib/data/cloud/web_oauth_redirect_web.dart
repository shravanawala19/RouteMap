import 'dart:js_interop';
import 'package:web/web.dart' as web;

@JS('rmStartGooglePkce')
external JSPromise<JSAny?> _rmStartGooglePkce(
  JSString clientId,
  JSString redirectUri,
);

/// Starts Google OAuth 2.0 Authorization Code + PKCE top-level redirect.
Future<void> launchGooglePkceOAuth(String clientId, String redirectUri) async {
  await _rmStartGooglePkce(clientId.toJS, redirectUri.toJS).toDart;
}

/// Reads `?code=` / `?error=` captured by `index.html` without deleting it yet.
Map<String, String> peekWebOAuthQueryParams() {
  String rawSearch = '';
  try {
    final stored = web.window.sessionStorage.getItem('rm_oauth_query');
    if (stored != null && stored.isNotEmpty) {
      rawSearch = stored;
    }
  } catch (_) {}

  if (rawSearch.isEmpty) {
    rawSearch = web.window.location.search;
  }
  if (rawSearch.isEmpty || rawSearch.length <= 1) return const {};
  final query = rawSearch.startsWith('?') ? rawSearch.substring(1) : rawSearch;
  if (!query.contains('code=') && !query.contains('error=')) {
    return const {};
  }
  final params = Uri.splitQueryString(query);
  if (web.window.location.search.contains('code=') ||
      web.window.location.search.contains('error=')) {
    try {
      web.window.sessionStorage.setItem('rm_oauth_query', rawSearch);
    } catch (_) {}
    final cleanUrl =
        '${web.window.location.origin}${web.window.location.pathname}${web.window.location.hash}';
    web.window.history.replaceState(null, '', cleanUrl);
  }
  return params;
}

void clearWebOAuthQueryParams() {
  try {
    web.window.sessionStorage.removeItem('rm_oauth_query');
  } catch (_) {}
}

String? getWebPkceVerifier() {
  try {
    final s = web.window.sessionStorage.getItem('rm_pkce_verifier');
    if (s != null && s.isNotEmpty) return s;
    final l = web.window.localStorage.getItem('rm_pkce_verifier');
    if (l != null && l.isNotEmpty) return l;
  } catch (_) {}
  return null;
}

void clearWebPkceVerifier() {
  try {
    web.window.sessionStorage.removeItem('rm_pkce_verifier');
    web.window.localStorage.removeItem('rm_pkce_verifier');
  } catch (_) {}
}
