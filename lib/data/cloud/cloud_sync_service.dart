import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../../domain/models/saved_route.dart';

/// Manages optional Firebase Auth + Cloud Firestore synchronization.
/// Designed to degrade gracefully when offline or before `flutterfire configure`
/// has been run, so RouteMap always works 100% locally out of the box.
class CloudSyncService {
  CloudSyncService();

  bool _initialized = false;
  String? _lastError;

  bool get isAvailable => _initialized;
  String? get lastError => _lastError;
  String? get currentUserId =>
      _initialized ? FirebaseAuth.instance.currentUser?.uid : null;

  /// Attempts to initialize Firebase if platform config files exist.
  Future<bool> tryInitialize() async {
    if (_initialized) return true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _initialized = true;
      _lastError = null;
      return true;
    } catch (e) {
      _initialized = false;
      _lastError = 'Firebase not configured yet (running in Local-First mode).';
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
    final uid = await ensureSignedInAnonymously();
    if (uid == null) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('routes')
          .doc(route.id)
          .set(route.toFullJson());
      _lastError = null;
      return true;
    } catch (e) {
      _lastError = 'Upload queued (offline or network error): $e';
      return false;
    }
  }

  Future<bool> deleteRoute(String routeId) async {
    if (!_initialized) return false;
    final uid = await ensureSignedInAnonymously();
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
    final uid = await ensureSignedInAnonymously();
    if (uid == null) return const [];

    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('routes')
          .get();
      return snap.docs
          .map((d) => SavedRoute.fromFullJson(d.data()))
          .toList();
    } catch (e) {
      _lastError = 'Cloud fetch skipped: $e';
      return const [];
    }
  }
}
