import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:http/http.dart' as http;
import '../../domain/models/saved_route.dart';
import 'web_oauth_redirect.dart';

const String _googleWebClientId = String.fromEnvironment(
  'GOOGLE_WEB_CLIENT_ID',
  defaultValue:
      '51118516994-iam9jhqlfuueeatl836slsn39n51s9eo.apps.googleusercontent.com',
);

class CloudAccount {
  const CloudAccount({
    required this.uid,
    this.email,
    this.displayName,
    this.providerLabel,
    this.isAnonymous = false,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final String? providerLabel;
  final bool isAnonymous;
}

/// Manages Firebase OAuth (Google & Apple Sign-In) + Cloud Firestore sync.
/// Degrades gracefully to local-first guest storage when offline or before
/// Firebase credentials are configured.
class CloudSyncService {
  CloudSyncService();

  bool _initialized = false;
  Future<bool>? _initFuture;
  String? _lastError;

  bool get isAvailable => _initialized;
  String? get lastError => _lastError;

  User? get _currentUser =>
      _initialized ? FirebaseAuth.instance.currentUser : null;

  String? get currentUserId => _currentUser?.uid;

  /// Storage key used to isolate saved routes per account (falls back to 'guest').
  String get activeOwnerId => _currentUser?.uid ?? 'guest';

  CloudAccount? get currentAccount => _toAccount(_currentUser);

  CloudAccount? _toAccount(User? u) {
    if (u == null) return null;
    final providerId =
        u.providerData.isNotEmpty ? u.providerData.first.providerId : null;
    final label = switch (providerId) {
      'google.com' => 'Google',
      'apple.com' => 'Apple',
      'password' => 'Email',
      _ => u.isAnonymous ? 'Guest' : 'Account',
    };
    return CloudAccount(
      uid: u.uid,
      email: u.email,
      displayName: u.displayName,
      providerLabel: label,
      isAnonymous: u.isAnonymous,
    );
  }

  Stream<CloudAccount?> authStateChanges() async* {
    if (!_initialized) {
      await tryInitialize();
    }
    if (!_initialized) {
      yield null;
      return;
    }
    yield* FirebaseAuth.instance.authStateChanges().map(_toAccount);
  }

  /// Attempts to initialize Firebase from native config files or `--dart-define`
  /// web options (`FIREBASE_API_KEY`, `FIREBASE_APP_ID`, etc.).
  Future<bool> tryInitialize() {
    if (_initialized) return Future.value(true);
    return _initFuture ??= _doInitialize();
  }

  Future<bool> _doInitialize() async {
    try {
      if (Firebase.apps.isEmpty) {
        const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
        const appId = String.fromEnvironment('FIREBASE_APP_ID');
        const senderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
        const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
        const authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');

        if (apiKey.isNotEmpty && appId.isNotEmpty && projectId.isNotEmpty) {
          // Use same-origin authDomain on routemap-eight.vercel.app (proxied via vercel.json)
          // so iOS Safari ITP never blocks signInWithRedirect storage.
          final effectiveAuthDomain = kIsWeb &&
                  Uri.base.host == 'routemap-eight.vercel.app'
              ? 'routemap-eight.vercel.app'
              : (authDomain.isNotEmpty ? authDomain : null);
          await Firebase.initializeApp(
            options: FirebaseOptions(
              apiKey: apiKey,
              appId: appId,
              messagingSenderId: senderId,
              projectId: projectId,
              authDomain: effectiveAuthDomain,
            ),
          );
        } else {
          await Firebase.initializeApp();
        }
      }
      _initialized = true;
      _lastError = null;
      return true;
    } catch (e) {
      if (Firebase.apps.isNotEmpty) {
        _initialized = true;
        _lastError = null;
        return true;
      }
      _initialized = false;
      _initFuture = null;
      _lastError = 'Firebase OAuth unavailable: $e';
      return false;
    }
  }

  bool get hasPendingWebOAuthHash =>
      kIsWeb &&
      (peekWebOAuthQueryParams().isNotEmpty ||
          peekWebOAuthHashParams().isNotEmpty);

  /// Completes any pending web OAuth redirect (PKCE `?code=`, `#id_token=`,
  /// or Firebase `getRedirectResult`) on page load.
  Future<String?> consumeWebRedirectResult() async {
    if (!kIsWeb) return null;
    if (!await tryInitialize()) return null;
    try {
      // 1. Check PKCE ?code= response first
      final queryParams = peekWebOAuthQueryParams();
      final queryErr = queryParams['error'];
      if (queryErr != null && queryErr.isNotEmpty) {
        clearWebOAuthQueryParams();
        clearWebPkceVerifier();
        final desc = queryParams['error_description'] ?? queryErr;
        return 'Google sign-in failed: $desc';
      }
      final code = queryParams['code'];
      if (code != null && code.isNotEmpty) {
        final verifier = getWebPkceVerifier();
        if (verifier == null || verifier.isEmpty) {
          clearWebOAuthQueryParams();
          return 'Google sign-in session expired. Please tap Continue with Google again.';
        }
        final resp = await http.post(
          Uri.parse('${Uri.base.origin}/api/google-auth'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'code': code,
            'code_verifier': verifier,
            'redirect_uri': '${Uri.base.origin}/',
          }),
        );
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final idToken = decoded['id_token'] as String?;
        if (resp.statusCode != 200 || idToken == null || idToken.isEmpty) {
          clearWebOAuthQueryParams();
          clearWebPkceVerifier();
          return decoded['error']?.toString() ??
              'Google token exchange failed (${resp.statusCode}).';
        }
        final credential = GoogleAuthProvider.credential(idToken: idToken);
        await FirebaseAuth.instance.signInWithCredential(credential);
        clearWebOAuthQueryParams();
        clearWebPkceVerifier();
        _lastError = null;
        return null;
      }

      // 2. Fallback: #id_token hash response
      final hashParams = peekWebOAuthHashParams();
      final oauthError = hashParams['error'];
      if (oauthError != null && oauthError.isNotEmpty) {
        clearWebOAuthHashParams();
        final desc = hashParams['error_description'] ?? oauthError;
        return 'Google sign-in failed: $desc';
      }
      final idToken = hashParams['id_token'];
      if (idToken != null && idToken.isNotEmpty) {
        final credential = GoogleAuthProvider.credential(idToken: idToken);
        await FirebaseAuth.instance.signInWithCredential(credential);
        clearWebOAuthHashParams();
        _lastError = null;
        return null;
      }
      await FirebaseAuth.instance.getRedirectResult();
      _lastError = null;
      return null;
    } on FirebaseAuthException catch (e) {
      clearWebOAuthQueryParams();
      clearWebPkceVerifier();
      clearWebOAuthHashParams();
      return _friendlyAuthError(e);
    } catch (e) {
      return '$e';
    }
  }

  String _friendlyAuthError(FirebaseAuthException e) {
    final msg = e.message ?? e.code;
    final lower = msg.toLowerCase();
    if (e.code == 'disallowed_useragent' ||
        lower.contains('disallowed_useragent')) {
      return 'Google sign-in is blocked in in-app browsers. Open this link in Chrome or Safari.';
    }
    if (e.code == 'web-storage-unsupported' ||
        lower.contains('missing initial state')) {
      return 'Browser storage/cookies are blocked. Enable cookies or open in Chrome/Safari to sign in.';
    }
    if (e.code == 'unauthorized-domain') {
      return 'This domain is not authorized in Firebase Authentication.';
    }
    if (e.code == 'operation-not-allowed') {
      return 'This sign-in method is not enabled in Firebase Authentication yet.';
    }
    if (e.code == 'invalid-credential' ||
        e.code == 'wrong-password' ||
        e.code == 'user-not-found') {
      return 'Invalid email or password.';
    }
    if (e.code == 'email-already-in-use') {
      return 'An account with this email already exists. Try signing in instead.';
    }
    if (e.code == 'weak-password') {
      return 'Password should be at least 6 characters.';
    }
    if (e.code == 'invalid-email') {
      return 'Please enter a valid email address.';
    }
    return msg;
  }

  bool get _isMobileWeb =>
      kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  Future<String?> _signInWebWithPopupOrRedirect(AuthProvider provider) async {
    if (_isMobileWeb) {
      try {
        await FirebaseAuth.instance
            .signInWithRedirect(provider)
            .timeout(const Duration(seconds: 8));
        _lastError = null;
        return null;
      } on FirebaseAuthException catch (e) {
        return _friendlyAuthError(e);
      } catch (e) {
        return 'Sign-in redirect failed: $e';
      }
    }
    try {
      await FirebaseAuth.instance.signInWithPopup(provider);
      _lastError = null;
      return null;
    } on FirebaseAuthException catch (e) {
      final msgLower = (e.message ?? '').toLowerCase();
      final isPopupBlockedOrBroken = e.code == 'popup-blocked' ||
          e.code == 'operation-not-supported-in-this-environment' ||
          (e.code != 'popup-closed-by-user' &&
              e.code != 'cancelled-popup-request' &&
              msgLower.contains('popup'));
      if (isPopupBlockedOrBroken) {
        try {
          await FirebaseAuth.instance
              .signInWithRedirect(provider)
              .timeout(const Duration(seconds: 6));
          _lastError = null;
          return null;
        } on FirebaseAuthException catch (redirectErr) {
          return _friendlyAuthError(redirectErr);
        } catch (_) {
          return 'Popups are blocked on this browser. Allow popups for routemap-eight.vercel.app or open in Chrome/Safari.';
        }
      }
      return _friendlyAuthError(e);
    } catch (e) {
      return '$e';
    }
  }

  Future<String?> signInWithGoogle() async {
    if (!_initialized && !await tryInitialize()) {
      return _lastError ??
          'Firebase OAuth is not configured on this build yet. Add Firebase config to enable Google Sign-In.';
    }
    try {
      if (kIsWeb) {
        // Direct OAuth 2.0 Authorization Code + PKCE top-level redirect:
        // Zero popups, zero hidden iframes, no #hash token loss on iOS Safari.
        await launchGooglePkceOAuth(_googleWebClientId, '${Uri.base.origin}/');
        _lastError = null;
        return null;
      } else {
        final provider = GoogleAuthProvider()..addScope('email');
        await FirebaseAuth.instance.signInWithProvider(provider);
      }
      _lastError = null;
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (e) {
      return '$e';
    }
  }

  Future<String?> signInWithApple() async {
    if (!_initialized && !await tryInitialize()) {
      return _lastError ??
          'Firebase OAuth is not configured on this build yet. Add Firebase config to enable Sign in with Apple.';
    }
    try {
      final provider = OAuthProvider('apple.com')
        ..addScope('email')
        ..addScope('name');
      if (kIsWeb) {
        return await _signInWebWithPopupOrRedirect(provider);
      } else {
        await FirebaseAuth.instance.signInWithProvider(provider);
      }
      _lastError = null;
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (e) {
      return '$e';
    }
  }

  Future<String?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    if (!_initialized && !await tryInitialize()) {
      return _lastError ?? 'Firebase Auth is not configured on this build yet.';
    }
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      _lastError = null;
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (e) {
      return '$e';
    }
  }

  Future<String?> signUpWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    if (!_initialized && !await tryInitialize()) {
      return _lastError ?? 'Firebase Auth is not configured on this build yet.';
    }
    try {
      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final trimmedName = displayName?.trim();
      if (trimmedName != null && trimmedName.isNotEmpty) {
        await cred.user?.updateDisplayName(trimmedName);
        await cred.user?.reload();
      }
      _lastError = null;
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (e) {
      return '$e';
    }
  }

  Future<String?> sendPasswordResetEmail(String email) async {
    if (!_initialized && !await tryInitialize()) {
      return _lastError ?? 'Firebase Auth is not configured on this build yet.';
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
      return null;
    } on FirebaseAuthException catch (e) {
      return _friendlyAuthError(e);
    } catch (e) {
      return '$e';
    }
  }

  Future<void> signOut() async {
    if (!_initialized) return;
    await FirebaseAuth.instance.signOut();
  }

  Future<String?> ensureSignedInAnonymously() async {
    if (!_initialized) return null;
    final auth = FirebaseAuth.instance;
    if (auth.currentUser != null) return auth.currentUser!.uid;
    try {
      final cred = await auth.signInAnonymously();
      return cred.user?.uid;
    } catch (e) {
      _lastError = 'Cloud sign-in unavailable: $e';
      return null;
    }
  }

  Future<bool> uploadRoute(SavedRoute route) async {
    if (!_initialized) return false;
    final uid = currentUserId ?? await ensureSignedInAnonymously();
    if (uid == null) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('routes')
          .doc(route.id)
          .set(route.copyWith(ownerId: uid).toFullJson());
      _lastError = null;
      return true;
    } catch (e) {
      _lastError = 'Upload queued (offline or network error): $e';
      return false;
    }
  }

  Future<bool> deleteRoute(String routeId) async {
    if (!_initialized) return false;
    final uid = currentUserId ?? await ensureSignedInAnonymously();
    if (uid == null) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('routes')
          .doc(routeId)
          .delete();
      return true;
    } catch (e) {
      _lastError = 'Cloud delete queued: $e';
      return false;
    }
  }

  Future<List<SavedRoute>> fetchCloudRoutes() async {
    if (!_initialized) return const [];
    final uid = currentUserId ?? await ensureSignedInAnonymously();
    if (uid == null) return const [];

    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('routes')
          .get();
      return snap.docs
          .map(
            (d) => SavedRoute.fromFullJson(d.data()).copyWith(ownerId: uid),
          )
          .toList();
    } catch (e) {
      _lastError = 'Cloud fetch skipped: $e';
      return const [];
    }
  }
}
