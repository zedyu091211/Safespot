import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import '../reports/danger_report.dart';
import '../organizations/organization_service.dart';

bool isRetryableNotificationError(Object error) {
  return error is TimeoutException ||
      (error is FirebaseException &&
          const {
            'unavailable',
            'deadline-exceeded',
            'aborted',
            'network-request-failed',
          }.contains(error.code));
}

String notificationErrorMessage(Object error) {
  if (isRetryableNotificationError(error)) {
    return 'Notifications are temporarily unavailable. We’ll reconnect automatically.';
  }
  if (error is FirebaseException && error.code == 'permission-denied') {
    return 'Notifications aren’t available for this account. Please contact support.';
  }
  return 'Could not connect to notifications. Please try again.';
}

enum NotificationAudience {
  everyone,
  regularAccounts,
  administrators,
  selectedAccounts,
}

extension NotificationAudienceLabel on NotificationAudience {
  String get label {
    switch (this) {
      case NotificationAudience.everyone:
        return 'All accounts';
      case NotificationAudience.regularAccounts:
        return 'Regular accounts';
      case NotificationAudience.administrators:
        return 'Administrators';
      case NotificationAudience.selectedAccounts:
        return 'Selected accounts';
    }
  }
}

class AppUserProfile {
  const AppUserProfile({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.role,
  });

  factory AppUserProfile.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? const <String, dynamic>{};
    return AppUserProfile(
      uid: document.id,
      email: data['email'] as String? ?? '',
      displayName: data['displayName'] as String? ?? '',
      role: data['role'] as String? ?? 'user',
    );
  }

  final String uid;
  final String email;
  final String displayName;
  final String role;

  bool get isAdmin => role == 'admin';

  String get label {
    if (displayName.trim().isNotEmpty) {
      return displayName.trim();
    }
    return email;
  }
}

class InboxNotification {
  const InboxNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.senderEmail,
    required this.createdAt,
    required this.readAt,
    this.organizationId,
    this.reportId,
    this.incidentType,
    this.location,
    this.reportCreatedAt,
    this.confirmedAt,
    this.isNearbyReport = false,
  });

  factory InboxNotification.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? const <String, dynamic>{};
    return InboxNotification(
      id: document.id,
      title: data['title'] as String? ?? 'SafeSpot update',
      body: data['body'] as String? ?? '',
      senderEmail: data['senderEmail'] as String? ?? 'SafeSpot',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      readAt: (data['readAt'] as Timestamp?)?.toDate(),
      reportId: data['reportId'] as String?,
      incidentType: data['incidentType'] as String?,
      location: data['location'] is GeoPoint
          ? LatLng(
              (data['location'] as GeoPoint).latitude,
              (data['location'] as GeoPoint).longitude,
            )
          : null,
      reportCreatedAt: (data['reportCreatedAt'] as Timestamp?)?.toDate(),
      confirmedAt: (data['confirmedAt'] as Timestamp?)?.toDate(),
    );
  }

  final String id;
  final String title;
  final String body;
  final String senderEmail;
  final DateTime createdAt;
  final DateTime? readAt;
  final String? organizationId;
  final String? reportId;
  final String? incidentType;
  final LatLng? location;
  final DateTime? reportCreatedAt;
  final DateTime? confirmedAt;
  final bool isNearbyReport;
  bool get isReport => reportId != null;
  bool get isOrganizationReport => organizationId != null && reportId != null;

  bool get isRead => readAt != null;
}

abstract class NotificationService {
  Future<void> ensureUserProfile({required User user, required bool isAdmin});

  Stream<List<InboxNotification>> watchInbox(String userId);

  Stream<int> watchUnreadCount(String userId);
  Future<bool> recordOrganizationAreaAlert({
    required String userId,
    required Organization organization,
    required DangerReport report,
  });
  Future<bool> recordNearbyAlert({
    required String userId,
    required DangerReport report,
    required LatLng observedLocation,
    double personalRadiusMeters = DangerReport.defaultRadiusMeters,
  });

  Future<void> markAsRead({
    required String userId,
    required String notificationId,
  });

  Future<List<AppUserProfile>> loadUsers();

  Future<int> sendNotification({
    required User sender,
    required String title,
    required String body,
    required NotificationAudience audience,
    Set<String> selectedUserIds,
  });
}

class FirebaseNotificationService implements NotificationService {
  FirebaseNotificationService(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  @override
  Future<void> ensureUserProfile({
    required User user,
    required bool isAdmin,
  }) async {
    final reference = _users.doc(user.uid);
    final snapshot = await reference.get();
    final profile = <String, dynamic>{
      'email': user.email ?? '',
      'displayName': user.displayName ?? '',
      'lastSeenAt': FieldValue.serverTimestamp(),
    };

    if (!snapshot.exists) {
      await reference.set({
        ...profile,
        'role': isAdmin ? 'admin' : 'user',
        'createdAt': FieldValue.serverTimestamp(),
      });
      return;
    }

    if (isAdmin) {
      profile['role'] = 'admin';
    }
    await reference.update(profile);
  }

  @override
  Stream<List<InboxNotification>> watchInbox(String userId) {
    late StreamController<List<InboxNotification>> controller;
    StreamSubscription? personalSubscription,
        profileSubscription,
        alertSubscription,
        readSubscription;
    var personal = <InboxNotification>[];
    var nearby = <InboxNotification>[];
    StreamSubscription? nearbySubscription;
    StreamSubscription? areaSubscription;
    var areaMessages = <InboxNotification>[];
    var alerts = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    var receipts = <String, DateTime>{};
    String? organizationId;
    var generation = 0;
    var cancelled = false;

    void emit() {
      if (cancelled) return;
      final unit = organizationId;
      final combined = [...personal, ...nearby, ...areaMessages];
      if (unit != null) {
        for (final document in alerts) {
          final data = document.data();
          final point = data['location'] as GeoPoint;
          final id = 'unit:$unit:${document.id}';
          combined.add(
            InboxNotification(
              id: id,
              title: 'New report in your organization',
              body: data['details'] as String? ?? '',
              senderEmail: 'SafeSpot',
              createdAt: (data['createdAt'] as Timestamp).toDate(),
              readAt: receipts[id],
              organizationId: unit,
              reportId: document.id,
              incidentType: data['incidentType'] as String,
              location: LatLng(point.latitude, point.longitude),
              reportCreatedAt: (data['createdAt'] as Timestamp).toDate(),
              confirmedAt: (data['createdAt'] as Timestamp).toDate(),
            ),
          );
        }
      }
      combined.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(combined);
    }

    void selectUnit(String? next) {
      if (organizationId == next && generation > 0) return;
      organizationId = next;
      final current = ++generation;
      alertSubscription?.cancel();
      readSubscription?.cancel();
      alerts = [];
      receipts = {};
      emit();
      if (next == null) return;
      alertSubscription = _firestore
          .collection('organizations')
          .doc(next)
          .collection('reportAlerts')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .listen(
            (snapshot) {
              if (cancelled || current != generation) return;
              alerts = snapshot.docs
                  .where((doc) => doc.data()['createdAt'] is Timestamp)
                  .toList();
              emit();
            },
            onError: (Object error) {
              if (!cancelled && current == generation) {
                controller.addError(error);
              }
            },
          );
      readSubscription = _users
          .doc(userId)
          .collection('organizationReportReads')
          .where('organizationId', isEqualTo: next)
          .snapshots()
          .listen(
            (snapshot) {
              if (cancelled || current != generation) return;
              receipts = {
                for (final doc in snapshot.docs)
                  if (doc.data()['readAt'] is Timestamp)
                    doc.id: (doc.data()['readAt'] as Timestamp).toDate(),
              };
              emit();
            },
            onError: (Object error) {
              if (!cancelled && current == generation) {
                controller.addError(error);
              }
            },
          );
    }

    controller = StreamController<List<InboxNotification>>(
      onListen: () {
        areaSubscription = _users
            .doc(userId)
            .collection('organizationAreaAlerts')
            .orderBy('createdAt', descending: true)
            .snapshots()
            .listen((snapshot) {
              areaMessages = [
                for (final doc in snapshot.docs)
                  if (doc.data()['createdAt'] is Timestamp)
                    InboxNotification(
                      id: 'area:${doc.id}',
                      title: 'Danger in your organization area',
                      body: doc.data()['details'] as String,
                      senderEmail: 'SafeSpot',
                      createdAt: (doc.data()['createdAt'] as Timestamp)
                          .toDate(),
                      readAt: (doc.data()['readAt'] as Timestamp?)?.toDate(),
                      organizationId: doc.data()['organizationId'] as String,
                      reportId: doc.data()['reportId'] as String,
                      incidentType: doc.data()['incidentType'] as String,
                      location: LatLng(
                        (doc.data()['location'] as GeoPoint).latitude,
                        (doc.data()['location'] as GeoPoint).longitude,
                      ),
                      reportCreatedAt:
                          (doc.data()['reportCreatedAt'] as Timestamp).toDate(),
                      confirmedAt: (doc.data()['confirmedAt'] as Timestamp)
                          .toDate(),
                    ),
              ];
              emit();
            }, onError: controller.addError);
        nearbySubscription = _users
            .doc(userId)
            .collection('nearbyAlerts')
            .orderBy('createdAt', descending: true)
            .snapshots()
            .listen((snapshot) {
              nearby = [
                for (final doc in snapshot.docs)
                  if (doc.data()['createdAt'] is Timestamp)
                    InboxNotification(
                      id: 'nearby:${doc.id}',
                      title: 'Danger reported near you',
                      body: doc.data()['details'] as String,
                      senderEmail: 'SafeSpot',
                      createdAt: (doc.data()['createdAt'] as Timestamp)
                          .toDate(),
                      readAt: (doc.data()['readAt'] as Timestamp?)?.toDate(),
                      reportId: doc.data()['reportId'] as String,
                      incidentType: doc.data()['incidentType'] as String,
                      location: LatLng(
                        (doc.data()['location'] as GeoPoint).latitude,
                        (doc.data()['location'] as GeoPoint).longitude,
                      ),
                      reportCreatedAt:
                          (doc.data()['reportCreatedAt'] as Timestamp).toDate(),
                      confirmedAt: (doc.data()['confirmedAt'] as Timestamp)
                          .toDate(),
                      isNearbyReport: true,
                    ),
              ];
              emit();
            }, onError: controller.addError);
        personalSubscription = _users
            .doc(userId)
            .collection('inbox')
            .orderBy('createdAt', descending: true)
            .snapshots()
            .listen((snapshot) {
              personal = snapshot.docs
                  .map(InboxNotification.fromDocument)
                  .toList();
              emit();
            }, onError: controller.addError);
        profileSubscription = _users.doc(userId).snapshots().listen((snapshot) {
          final profile = snapshot.data();
          final unit = profile == null
              ? null
              : profile['organizationId'] as String?;
          selectUnit(
            profile != null && profile['role'] == 'admin' ? unit : null,
          );
        }, onError: controller.addError);
      },
      onCancel: () async {
        cancelled = true;
        generation++;
        await personalSubscription?.cancel();
        await profileSubscription?.cancel();
        await alertSubscription?.cancel();
        await readSubscription?.cancel();
        await nearbySubscription?.cancel();
        await areaSubscription?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Stream<int> watchUnreadCount(String userId) {
    return watchInbox(userId)
        .map((messages) => messages.where((message) => !message.isRead).length);
  }

  @override
  Future<bool> recordNearbyAlert({
    required String userId,
    required DangerReport report,
    required LatLng observedLocation,
    double personalRadiusMeters = DangerReport.defaultRadiusMeters,
  }) async {
    final reference = _users
        .doc(userId)
        .collection('nearbyAlerts')
        .doc('${report.id}:${report.extensionCount}');
    return _firestore.runTransaction((transaction) async {
      if ((await transaction.get(reference)).exists) return false;
      transaction.set(reference, {
        'reportId': report.id,
        'incidentType': report.type.name,
        'details': report.details,
        'location': GeoPoint(
          report.location.latitude,
          report.location.longitude,
        ),
        'reportCreatedAt': Timestamp.fromDate(report.createdAt),
        'confirmedAt': Timestamp.fromDate(report.confirmedAt),
        'extensionCount': report.extensionCount,
        'observedLocation': GeoPoint(
          observedLocation.latitude,
          observedLocation.longitude,
        ),
        if (personalRadiusMeters != DangerReport.defaultRadiusMeters)
          'personalRadiusMeters': personalRadiusMeters.round(),
        'createdAt': FieldValue.serverTimestamp(),
        'readAt': null,
      });
      return true;
    });
  }

  @override
  Future<bool> recordOrganizationAreaAlert({
    required String userId,
    required Organization organization,
    required DangerReport report,
  }) async {
    final reference = _users
        .doc(userId)
        .collection('organizationAreaAlerts')
        .doc('${organization.id}:${report.id}:${report.extensionCount}');
    return _firestore.runTransaction((transaction) async {
      if ((await transaction.get(reference)).exists) return false;
      transaction.set(reference, {
        'organizationId': organization.id,
        'reportId': report.id,
        'incidentType': report.type.name,
        'details': report.details,
        'location': GeoPoint(
          report.location.latitude,
          report.location.longitude,
        ),
        'reportCreatedAt': Timestamp.fromDate(report.createdAt),
        'confirmedAt': Timestamp.fromDate(report.confirmedAt),
        'extensionCount': report.extensionCount,
        'createdAt': FieldValue.serverTimestamp(),
        'readAt': null,
      });
      return true;
    });
  }

  @override
  Future<void> markAsRead({
    required String userId,
    required String notificationId,
  }) {
    if (notificationId.startsWith('area:')) {
      return _users
          .doc(userId)
          .collection('organizationAreaAlerts')
          .doc(notificationId.substring(5))
          .update({'readAt': FieldValue.serverTimestamp()});
    }
    if (notificationId.startsWith('nearby:')) {
      return _users
          .doc(userId)
          .collection('nearbyAlerts')
          .doc(notificationId.substring(7))
          .update({'readAt': FieldValue.serverTimestamp()});
    }
    final unitMessage = RegExp(r'^unit:([^:]+):([^:]+)$')
        .firstMatch(notificationId);
    if (unitMessage != null) {
      return _users
          .doc(userId)
          .collection('organizationReportReads')
          .doc(notificationId)
          .set({
            'organizationId': unitMessage.group(1),
            'reportId': unitMessage.group(2),
            'readAt': FieldValue.serverTimestamp(),
          });
    }
    return _users.doc(userId).collection('inbox').doc(notificationId).update({
      'readAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<List<AppUserProfile>> loadUsers() async {
    final snapshot = await _users
        .orderBy('email')
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 12));
    return snapshot.docs
        .map(AppUserProfile.fromDocument)
        .toList(growable: false);
  }

  @override
  Future<int> sendNotification({
    required User sender,
    required String title,
    required String body,
    required NotificationAudience audience,
    Set<String> selectedUserIds = const {},
  }) async {
    final users = await loadUsers();
    final recipients = switch (audience) {
      NotificationAudience.everyone => users,
      NotificationAudience.regularAccounts =>
        users.where((user) => !user.isAdmin).toList(growable: false),
      NotificationAudience.administrators =>
        users.where((user) => user.isAdmin).toList(growable: false),
      NotificationAudience.selectedAccounts =>
        users
            .where((user) => selectedUserIds.contains(user.uid))
            .toList(growable: false),
    };

    if (recipients.isEmpty) {
      throw StateError('No matching recipients were found.');
    }

    final masterReference = _firestore.collection('notifications').doc();
    final messageData = <String, dynamic>{
      'title': title.trim(),
      'body': body.trim(),
      'senderId': sender.uid,
      'senderEmail': sender.email ?? '',
      'audience': audience.name,
      'createdAt': FieldValue.serverTimestamp(),
      'readAt': null,
    };

    await masterReference.set({
      ...messageData,
      'recipientCount': recipients.length,
      'selectedUserIds': selectedUserIds.toList(growable: false),
    });

    const batchSize = 450;
    for (var offset = 0; offset < recipients.length; offset += batchSize) {
      final batch = _firestore.batch();
      final end = (offset + batchSize < recipients.length)
          ? offset + batchSize
          : recipients.length;

      for (final recipient in recipients.sublist(offset, end)) {
        final inboxReference = _users
            .doc(recipient.uid)
            .collection('inbox')
            .doc(masterReference.id);
        batch.set(inboxReference, messageData);
      }
      await batch.commit();
    }

    return recipients.length;
  }
}
