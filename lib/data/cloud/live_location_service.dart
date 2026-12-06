import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../../domain/models/live_location_session.dart';
import 'cloud_sync_service.dart';

/// Real-time mutual & one-way live location request/tracking service backed
/// by Cloud Firestore (`user_profiles` + `live_location_sessions`).
class LiveLocationService {
  LiveLocationService({required CloudSyncService cloudSync})
      : _cloudSync = cloudSync;

  final CloudSyncService _cloudSync;
  static const _uuid = Uuid();

  StreamSubscription<Position>? _broadcastSub;
  final Set<String> _activeBroadcastSessionIds = {};

  /// Publishes the signed-in user's profile so friends can find them by email.
  Future<void> syncMyProfile() async {
    if (!_cloudSync.isAvailable) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return;
    final email = user.email?.trim().toLowerCase() ?? '';
    if (email.isEmpty) return;

    await FirebaseFirestore.instance
        .collection('user_profiles')
        .doc(user.uid)
        .set({
      'uid': user.uid,
      'email': email,
      'displayName': user.displayName ?? email.split('@').first,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
    }, SetOptions(merge: true));
  }

  /// Watches all live location sessions involving the current user
  /// (incoming requests, outgoing requests, and active accepted sessions).
  Stream<List<LiveLocationSession>> watchMySessions() async* {
    if (!await _cloudSync.tryInitialize()) {
      yield const [];
      return;
    }
    await for (final user in FirebaseAuth.instance.authStateChanges()) {
      if (user == null || user.isAnonymous) {
        _stopBroadcast();
        yield const [];
        continue;
      }
      await syncMyProfile();

      final db = FirebaseFirestore.instance;
      final controller = StreamController<List<LiveLocationSession>>();
      List<LiveLocationSession> fromList = const [];
      List<LiveLocationSession> toList = const [];

      void emitMerged() {
        final byId = <String, LiveLocationSession>{};
        for (final s in [...fromList, ...toList]) {
          if (s.status != LiveSessionStatus.ended &&
              s.status != LiveSessionStatus.declined) {
            byId[s.id] = s;
          }
        }
        final merged = byId.values.toList()
          ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
        _syncBroadcastTargets(user.uid, merged);
        if (!controller.isClosed) controller.add(merged);
      }

      final sub1 = db
          .collection('live_location_sessions')
          .where('fromUid', isEqualTo: user.uid)
          .snapshots()
          .listen((snap) {
        fromList = snap.docs
            .map((d) => LiveLocationSession.fromMap(d.id, d.data()))
            .toList();
        emitMerged();
      });

      final sub2 = db
          .collection('live_location_sessions')
          .where('toUid', isEqualTo: user.uid)
          .snapshots()
          .listen((snap) {
        toList = snap.docs
            .map((d) => LiveLocationSession.fromMap(d.id, d.data()))
            .toList();
        emitMerged();
      });

      try {
        yield* controller.stream;
      } finally {
        await sub1.cancel();
        await sub2.cancel();
        await controller.close();
      }
    }
  }

  /// User 1 sends a live location request to User 2 by email.
  /// User 1 can also choose [shareMineToo] so User 2 sees User 1 live too.
  Future<String?> sendLocationRequest({
    required String targetEmail,
    bool shareMineToo = true,
  }) async {
    if (!await _cloudSync.tryInitialize()) {
      return 'Sign in with Google or Apple first to share live locations.';
    }
    final me = FirebaseAuth.instance.currentUser;
    if (me == null || me.isAnonymous) {
      return 'Please sign in with Google or Apple in Settings first.';
    }

    final cleanEmail = targetEmail.trim().toLowerCase();
    if (cleanEmail.isEmpty) return 'Enter a valid email address.';
    if (cleanEmail == me.email?.toLowerCase()) {
      return 'You cannot send a location request to yourself.';
    }

    final db = FirebaseFirestore.instance;
    final query = await db
        .collection('user_profiles')
        .where('email', isEqualTo: cleanEmail)
        .limit(1)
        .get();

    if (query.docs.isEmpty) {
      return 'No RouteMap user found for $cleanEmail. Ask them to sign in once first.';
    }

    final target = query.docs.first.data();
    final sessionId = _uuid.v4();
    final session = LiveLocationSession(
      id: sessionId,
      fromUid: me.uid,
      fromName: me.displayName ?? me.email?.split('@').first ?? 'User',
      fromEmail: me.email ?? '',
      toUid: '${target['uid']}',
      toName: '${target['displayName'] ?? cleanEmail}',
      toEmail: cleanEmail,
      status: LiveSessionStatus.pending,
      fromSharing: shareMineToo,
      toSharing: false,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    await db
        .collection('live_location_sessions')
        .doc(sessionId)
        .set(session.toMap());
    return null;
  }

  /// User 2 accepts User 1's request (optionally also requesting/viewing User 1).
  Future<void> acceptRequest(LiveLocationSession session) async {
    await FirebaseFirestore.instance
        .collection('live_location_sessions')
        .doc(session.id)
        .update({
      'status': LiveSessionStatus.accepted.name,
      'toSharing': true,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> declineRequest(LiveLocationSession session) async {
    await FirebaseFirestore.instance
        .collection('live_location_sessions')
        .doc(session.id)
        .update({
      'status': LiveSessionStatus.declined.name,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Either User 1 or User 2 can toggle sharing their own live location ON/OFF.
  Future<void> toggleMySharing(LiveLocationSession session) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final isFrom = session.fromUid == uid;
    final field = isFrom ? 'fromSharing' : 'toSharing';
    final nextVal = !(isFrom ? session.fromSharing : session.toSharing);

    await FirebaseFirestore.instance
        .collection('live_location_sessions')
        .doc(session.id)
        .update({
      field: nextVal,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> endSession(LiveLocationSession session) async {
    await FirebaseFirestore.instance
        .collection('live_location_sessions')
        .doc(session.id)
        .update({
      'status': LiveSessionStatus.ended.name,
      'fromSharing': false,
      'toSharing': false,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _syncBroadcastTargets(
    String myUid,
    List<LiveLocationSession> sessions,
  ) {
    final needed = <String>{};
    for (final s in sessions) {
      if (s.status == LiveSessionStatus.accepted && s.amISharing(myUid)) {
        needed.add(s.id);
      }
    }
    _activeBroadcastSessionIds
      ..clear()
      ..addAll(needed);

    if (needed.isEmpty) {
      _stopBroadcast();
    } else if (_broadcastSub == null) {
      _startBroadcast(myUid, sessions);
    }
  }

  Future<void> _startBroadcast(
    String myUid,
    List<LiveLocationSession> initialSessions,
  ) async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return;
      }

      // Push an immediate position first so the peer sees us right away
      final first = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
      await _publishPosition(myUid, first, initialSessions);

      _broadcastSub = Geolocator.getPositionStream(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: kIsWeb ? 5 : 4,
        ),
      ).listen((pos) {
        _publishPosition(myUid, pos, null);
      });
    } catch (_) {}
  }

  Future<void> _publishPosition(
    String myUid,
    Position pos,
    List<LiveLocationSession>? cached,
  ) async {
    if (_activeBroadcastSessionIds.isEmpty) return;
    final db = FirebaseFirestore.instance;
    final coord = LivePeerCoordinate(
      latitude: pos.latitude,
      longitude: pos.longitude,
      heading: pos.heading.isNaN ? 0.0 : pos.heading,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    ).toMap();

    for (final sid in _activeBroadcastSessionIds.toList()) {
      try {
        final docRef = db.collection('live_location_sessions').doc(sid);
        LiveLocationSession? match;
        if (cached != null) {
          for (final s in cached) {
            if (s.id == sid) match = s;
          }
        }
        bool isFrom;
        if (match != null) {
          isFrom = match.fromUid == myUid;
        } else {
          final snap = await docRef.get();
          isFrom = snap.data()?['fromUid'] == myUid;
        }
        await docRef.update({
          isFrom ? 'fromLocation' : 'toLocation': coord,
          'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
        });
      } catch (_) {}
    }
  }

  void _stopBroadcast() {
    _broadcastSub?.cancel();
    _broadcastSub = null;
  }

  void dispose() {
    _stopBroadcast();
  }
}
