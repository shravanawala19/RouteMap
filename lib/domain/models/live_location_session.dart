import 'package:equatable/equatable.dart';

enum LiveSessionStatus { pending, accepted, declined, ended }

class LivePeerCoordinate extends Equatable {
  const LivePeerCoordinate({
    required this.latitude,
    required this.longitude,
    this.heading = 0.0,
    required this.updatedAtMs,
  });

  final double latitude;
  final double longitude;
  final double heading;
  final int updatedAtMs;

  Map<String, dynamic> toMap() => {
        'lat': latitude,
        'lng': longitude,
        'heading': heading,
        'updatedAtMs': updatedAtMs,
      };

  factory LivePeerCoordinate.fromMap(Map<String, dynamic> map) {
    return LivePeerCoordinate(
      latitude: (map['lat'] as num).toDouble(),
      longitude: (map['lng'] as num).toDouble(),
      heading: (map['heading'] as num?)?.toDouble() ?? 0.0,
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  List<Object?> get props => [latitude, longitude, heading, updatedAtMs];
}

/// Represents a live location request & mutual/one-way sharing session
/// between User 1 (fromUid) and User 2 (toUid).
class LiveLocationSession extends Equatable {
  const LiveLocationSession({
    required this.id,
    required this.fromUid,
    required this.fromName,
    required this.fromEmail,
    required this.toUid,
    required this.toName,
    required this.toEmail,
    required this.status,
    required this.fromSharing,
    required this.toSharing,
    this.fromLocation,
    this.toLocation,
    required this.updatedAtMs,
  });

  final String id;
  final String fromUid;
  final String fromName;
  final String fromEmail;
  final String toUid;
  final String toName;
  final String toEmail;
  final LiveSessionStatus status;
  final bool fromSharing;
  final bool toSharing;
  final LivePeerCoordinate? fromLocation;
  final LivePeerCoordinate? toLocation;
  final int updatedAtMs;

  bool isIncomingFor(String myUid) =>
      toUid == myUid && status == LiveSessionStatus.pending;

  bool amISharing(String myUid) =>
      fromUid == myUid ? fromSharing : toSharing;

  String peerName(String myUid) =>
      fromUid == myUid ? (toName.isNotEmpty ? toName : toEmail) : (fromName.isNotEmpty ? fromName : fromEmail);

  String peerEmail(String myUid) => fromUid == myUid ? toEmail : fromEmail;

  /// Returns the peer's live coordinate if the session is accepted and the
  /// peer currently has sharing enabled.
  LivePeerCoordinate? peerLocationFor(String myUid) {
    if (status != LiveSessionStatus.accepted) return null;
    if (fromUid == myUid) {
      return toSharing ? toLocation : null;
    } else {
      return fromSharing ? fromLocation : null;
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'fromUid': fromUid,
        'fromName': fromName,
        'fromEmail': fromEmail,
        'toUid': toUid,
        'toName': toName,
        'toEmail': toEmail,
        'status': status.name,
        'fromSharing': fromSharing,
        'toSharing': toSharing,
        if (fromLocation != null) 'fromLocation': fromLocation!.toMap(),
        if (toLocation != null) 'toLocation': toLocation!.toMap(),
        'updatedAtMs': updatedAtMs,
      };

  factory LiveLocationSession.fromMap(String id, Map<String, dynamic> map) {
    final fromLocMap = map['fromLocation'] as Map<String, dynamic>?;
    final toLocMap = map['toLocation'] as Map<String, dynamic>?;
    return LiveLocationSession(
      id: id,
      fromUid: (map['fromUid'] as String?) ?? '',
      fromName: (map['fromName'] as String?) ?? '',
      fromEmail: (map['fromEmail'] as String?) ?? '',
      toUid: (map['toUid'] as String?) ?? '',
      toName: (map['toName'] as String?) ?? '',
      toEmail: (map['toEmail'] as String?) ?? '',
      status: LiveSessionStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => LiveSessionStatus.pending,
      ),
      fromSharing: map['fromSharing'] == true,
      toSharing: map['toSharing'] == true,
      fromLocation:
          fromLocMap != null ? LivePeerCoordinate.fromMap(fromLocMap) : null,
      toLocation:
          toLocMap != null ? LivePeerCoordinate.fromMap(toLocMap) : null,
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  List<Object?> get props => [
        id,
        fromUid,
        fromName,
        fromEmail,
        toUid,
        toName,
        toEmail,
        status,
        fromSharing,
        toSharing,
        fromLocation,
        toLocation,
        updatedAtMs,
      ];
}

/// Lightweight peer marker rendered on [HybridRouteMap].
class LivePeerMarker extends Equatable {
  const LivePeerMarker({
    required this.sessionId,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.heading = 0.0,
  });

  final String sessionId;
  final String name;
  final double latitude;
  final double longitude;
  final double heading;

  @override
  List<Object?> get props => [sessionId, name, latitude, longitude, heading];
}
