import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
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
    this.isAnonymous = false,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final bool isAnonymous;
}

/// Manages Firebase Google Sign-In + Cloud Firestore sync.
/// Degrades gracefully to local-first storage when offline or before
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
    return CloudAccount(
      uid: u.uid,
      email: u.email,
      displayName: u.displayName,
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
          await Firebase.initializeApp(
            options: FirebaseOptions(
              apiKey: apiKey,
              appId: appId,
              messagingSenderId: senderId,
              projectId: projectId,
              authDomain: authDomain.isNotEmpty ? authDomain : null,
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
      _lastError = 'Firebase unavailable (running in Local-First mode): $e';
      return false;
    }
  }

  bool get hasPendingWebOAuth =>
      kIsWeb && peekWebOAuthQueryParams().isNotEmpty;

  /// Completes any pending web Google OAuth PKCE redirect (`?code=`) on page load.
  Future<String?> consumeWebRedirectResult() async {
    if (!kIsWeb) return null;
    if (!await tryInitialize()) return null;
    try {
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
          return 'Google sign-in session expired. Please try again.';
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
      return null;
    } on FirebaseAuthException catch (e) {
      clearWebOAuthQueryParams();
      clearWebPkceVerifier();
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
    if (e.code == 'unauthorized-domain') {
      return 'This domain is not authorized in Firebase Authentication.';
    }
    return msg;
  }

  Future<String?> signInWithGoogle() async {
    if (!_initialized && !await tryInitialize()) {
      return _lastError ??
          'Firebase Google Sign-In is not configured on this build yet.';
    }
    try {
      if (kIsWeb) {
        final host = Uri.base.host;
        if (host == 'localhost' || host == '127.0.0.1') {
          final provider = GoogleAuthProvider()..addScope('email');
          await FirebaseAuth.instance.signInWithPopup(provider);
        } else {
          await launchGooglePkceOAuth(
            _googleWebClientId,
            '${Uri.base.origin}/',
          );
        }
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
