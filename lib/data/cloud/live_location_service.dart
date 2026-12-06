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
  final Set<String> _activeShareLinkTokens = {};

  static final _usernameRegex = RegExp(r'^[a-z0-9_]{3,20}$');

  static String normalizeUsername(String raw) {
    var s = raw.trim().toLowerCase();
    if (s.startsWith('@')) s = s.substring(1);
    return s;
  }

  static bool isValidUsername(String raw) =>
      _usernameRegex.hasMatch(normalizeUsername(raw));

  Future<String?> getMyUsername() async {
    if (!await _cloudSync.tryInitialize()) return null;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return null;
    final snap = await FirebaseFirestore.instance
        .collection('user_profiles')
        .doc(user.uid)
        .get();
    final uname = snap.data()?['username'] as String?;
    return (uname != null && uname.isNotEmpty) ? uname : null;
  }

  Future<bool> isUsernameAvailable(String raw) async {
    final clean = normalizeUsername(raw);
    if (!isValidUsername(clean)) return false;
    if (!await _cloudSync.tryInitialize()) return false;
    final doc = await FirebaseFirestore.instance
        .collection('usernames')
        .doc(clean)
        .get();
    return !doc.exists;
  }

  /// Atomically claims a unique username for the signed-in user.
  /// Returns null on success, or a human-readable error message.
  Future<String?> claimUsername(String raw) async {
    final clean = normalizeUsername(raw);
    if (!isValidUsername(clean)) {
      return 'Use 3–20 lowercase letters, numbers, or underscores.';
    }
    if (!await _cloudSync.tryInitialize()) {
      return 'Firebase is not connected yet.';
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      return 'Sign in with Google or Apple first.';
    }

    final db = FirebaseFirestore.instance;
    final unameRef = db.collection('usernames').doc(clean);
    final profileRef = db.collection('user_profiles').doc(user.uid);

    try {
      await db.runTransaction((tx) async {
        final existing = await tx.get(unameRef);
        if (existing.exists && existing.data()?['uid'] != user.uid) {
          throw StateError('TAKEN');
        }
        final profileSnap = await tx.get(profileRef);
        final oldUsername = profileSnap.data()?['username'] as String?;
        if (oldUsername != null &&
            oldUsername.isNotEmpty &&
            oldUsername != clean) {
          tx.delete(db.collection('usernames').doc(oldUsername));
        }
        tx.set(unameRef, {
          'uid': user.uid,
          'createdAtMs': DateTime.now().millisecondsSinceEpoch,
        });
        tx.set(
          profileRef,
          {
            'uid': user.uid,
            'email': (user.email ?? '').trim().toLowerCase(),
            'displayName': user.displayName ?? clean,
            'username': clean,
            'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
          },
          SetOptions(merge: true),
        );
      });
      return null;
    } on StateError catch (e) {
      if (e.message == 'TAKEN') {
        return '@$clean is already taken. Try another username.';
      }
      return 'Could not claim username.';
    } catch (e) {
      return 'Could not save username: $e';
    }
  }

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

  /// User 1 sends a live location request to User 2 by `@username` or email.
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

    final rawInput = targetEmail.trim().toLowerCase();
    if (rawInput.isEmpty) return 'Enter a @username or email address.';

    final db = FirebaseFirestore.instance;
    Map<String, dynamic>? target;

    final looksLikeEmail =
        rawInput.contains('@') && rawInput.split('@').last.contains('.');
    if (looksLikeEmail) {
      if (rawInput == me.email?.toLowerCase()) {
        return 'You cannot send a location request to yourself.';
      }
      final query = await db
          .collection('user_profiles')
          .where('email', isEqualTo: rawInput)
          .limit(1)
          .get();
      if (query.docs.isNotEmpty) {
        target = query.docs.first.data();
      }
    } else {
      final cleanUname = normalizeUsername(rawInput);
      final unameDoc = await db.collection('usernames').doc(cleanUname).get();
      if (unameDoc.exists) {
        final targetUid = unameDoc.data()?['uid'] as String?;
        if (targetUid == me.uid) {
          return 'You cannot send a location request to yourself.';
        }
        if (targetUid != null) {
          final prof =
              await db.collection('user_profiles').doc(targetUid).get();
          target = prof.data();
        }
      }
    }

    if (target == null) {
      return 'No RouteMap user found for "$rawInput". Ask them to sign in and pick a username first.';
    }

    final myUname = await getMyUsername();
    final sessionId = _uuid.v4();
    final session = LiveLocationSession(
      id: sessionId,
      fromUid: me.uid,
      fromName: myUname != null
          ? '@$myUname'
          : (me.displayName ?? me.email?.split('@').first ?? 'User'),
      fromEmail: me.email ?? '',
      toUid: '${target['uid']}',
      toName: (target['username'] as String?)?.isNotEmpty == true
          ? '@${target['username']}'
          : '${target['displayName'] ?? rawInput}',
      toEmail: '${target['email'] ?? ''}',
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

  /// Creates a shareable live location URL (`?share=<token>`) and begins
  /// broadcasting the user's live GPS to it.
  Future<String?> createShareLink() async {
    if (!await _cloudSync.tryInitialize()) return null;
    final me = FirebaseAuth.instance.currentUser;
    if (me == null || me.isAnonymous) return null;

    final myUname = await getMyUsername();
    final token = _uuid.v4().replaceAll('-', '').substring(0, 12);
    await FirebaseFirestore.instance
        .collection('live_share_links')
        .doc(token)
        .set({
      'token': token,
      'ownerUid': me.uid,
      'ownerName': myUname != null
          ? '@$myUname'
          : (me.displayName ?? me.email?.split('@').first ?? 'User'),
      'active': true,
      'createdAtMs': DateTime.now().millisecondsSinceEpoch,
    });

    _activeShareLinkTokens.add(token);
    if (_broadcastSub == null) {
      _startBroadcast(me.uid, const []);
    }

    final base = kIsWeb && Uri.base.scheme.startsWith('http')
        ? Uri.base.origin
        : 'https://routemap-eight.vercel.app';
    return '$base/?share=$token';
  }

  Future<void> stopShareLink(String token) async {
    _activeShareLinkTokens.remove(token);
    if (!_cloudSync.isAvailable) return;
    await FirebaseFirestore.instance
        .collection('live_share_links')
        .doc(token)
        .update({'active': false});
    if (_activeBroadcastSessionIds.isEmpty && _activeShareLinkTokens.isEmpty) {
      _stopBroadcast();
    }
  }

  Stream<List<String>> watchMyActiveShareTokens() async* {
    if (!await _cloudSync.tryInitialize()) {
      yield const [];
      return;
    }
    await for (final user in FirebaseAuth.instance.authStateChanges()) {
      if (user == null || user.isAnonymous) {
        yield const [];
        continue;
      }
      yield* FirebaseFirestore.instance
          .collection('live_share_links')
          .where('ownerUid', isEqualTo: user.uid)
          .where('active', isEqualTo: true)
          .snapshots()
          .map((snap) {
        final tokens = snap.docs.map((d) => d.id).toList();
        _activeShareLinkTokens
          ..clear()
          ..addAll(tokens);
        if (tokens.isNotEmpty && _broadcastSub == null) {
          _startBroadcast(user.uid, const []);
        }
        return tokens;
      });
    }
  }

  /// Watches a shared `?share=<token>` link in real time (works even without login).
  Stream<LivePeerMarker?> watchSharedLinkMarker(String token) async* {
    if (!await _cloudSync.tryInitialize()) {
      yield null;
      return;
    }
    yield* FirebaseFirestore.instance
        .collection('live_share_links')
        .doc(token)
        .snapshots()
        .map((snap) {
      final data = snap.data();
      if (data == null || data['active'] != true) return null;
      final loc = data['location'] as Map<String, dynamic>?;
      if (loc == null) return null;
      final coord = LivePeerCoordinate.fromMap(loc);
      return LivePeerMarker(
        sessionId: 'link_$token',
        name: '${data['ownerName'] ?? 'Live'} (Link)',
        latitude: coord.latitude,
        longitude: coord.longitude,
        heading: coord.heading,
      );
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

    if (needed.isEmpty && _activeShareLinkTokens.isEmpty) {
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
    if (_activeBroadcastSessionIds.isEmpty && _activeShareLinkTokens.isEmpty) {
      return;
    }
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

    for (final token in _activeShareLinkTokens.toList()) {
      try {
        await db.collection('live_share_links').doc(token).update({
          'location': coord,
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
