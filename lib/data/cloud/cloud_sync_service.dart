import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../../domain/models/saved_route.dart';

/// Manages Firebase initialization and Cloud Firestore sync.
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

  /// Storage key used to isolate saved routes (defaults to 'guest').
  String get activeOwnerId => _currentUser?.uid ?? 'guest';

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
