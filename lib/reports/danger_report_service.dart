import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import 'danger_report.dart';

abstract class DangerReportService {
  Stream<List<DangerReport>> watchArea(
    ReportArea area, {
    Duration window = DangerReport.lifetime,
  });
  Stream<List<DangerReport>> watchMine(String reporterId);
  Stream<DangerReport?> watchReport(String reportId);
  Stream<Map<String, dynamic>?> watchMyVote(String reportId, String userId);
  Future<void> answerSurvey({
    required String reportId,
    required String userId,
    required bool isPresent,
    required LatLng location,
  });

  Future<String> createReport({
    required String reporterId,
    required IncidentType type,
    required LatLng location,
    String details = '',
    double radiusMeters = DangerReport.defaultRadiusMeters,
  });

  Future<void> setReportRadius(String reportId, double radiusMeters);

  Future<void> extendReport({
    required String reportId,
    required String reporterId,
  });

  Future<void> removeReport({
    required String reportId,
    required String reporterId,
  });
}

class FirebaseDangerReportService implements DangerReportService {
  FirebaseDangerReportService(this._firestore);

  final FirebaseFirestore _firestore;

  static const collectionPath = 'dangerReports';
  static const cutoffRefreshInterval = Duration(minutes: 1);

  CollectionReference<Map<String, dynamic>> get _reports =>
      _firestore.collection(collectionPath);

  @override
  Stream<DangerReport?> watchReport(String reportId) => _reports
      .doc(reportId)
      .snapshots(includeMetadataChanges: true)
      .where((doc) => !doc.metadata.hasPendingWrites)
      .map(
        (doc) => doc.exists ? DangerReport.fromMap(doc.id, doc.data()!) : null,
      );

  @override
  Stream<Map<String, dynamic>?> watchMyVote(String reportId, String userId) =>
      _reports
          .doc(reportId)
          .collection('votes')
          .doc(userId)
          .snapshots()
          .map((doc) => doc.data());

  @override
  Future<void> answerSurvey({
    required String reportId,
    required String userId,
    required bool isPresent,
    required LatLng location,
  }) async {
    DangerReport.validateReporterId(userId);
    ReportGrid.validateLocation(location);
    final reference = _reports.doc(reportId);
    final vote = reference.collection('votes').doc(userId);
    await _firestore.runTransaction((transaction) async {
      final document = await transaction.get(reference);
      final prior = await transaction.get(vote);
      if (!document.exists) throw StateError('Report no longer exists.');
      final report = DangerReport.fromMap(document.id, document.data()!);
      if (report.reporterId == userId ||
          !report.isActive(DateTime.now().toUtc()) ||
          const Distance(
                roundResult: false,
                calculator: Haversine(),
              ).as(LengthUnit.Meter, location, report.location) >
              report.surveyDistanceMeters ||
          prior.data()?['round'] == report.extensionCount) {
        throw StateError('Survey answer is not eligible.');
      }
      transaction.set(vote, {
        'isPresent': isPresent,
        'round': report.extensionCount,
        'voterLocation': GeoPoint(location.latitude, location.longitude),
        'createdAt': FieldValue.serverTimestamp(),
      });
      transaction.update(reference, {
        'presentVotes': report.presentVotes + (isPresent ? 1 : 0),
        'absentVotes': report.absentVotes + (isPresent ? 0 : 1),
      });
    });
  }

  @override
  Stream<List<DangerReport>> watchArea(
    ReportArea area, {
    Duration window = DangerReport.lifetime,
  }) {
    final queryArea = area.paddedByMeters(DangerReport.maxRadiusMeters);
    final cells = ReportGrid.coveringCells(queryArea);
    late StreamController<List<DangerReport>> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subscription;
    Timer? refreshTimer;
    Timer? expiryTimer;
    var reports = <DangerReport>[];
    var cancelled = false;
    var live = false;

    void emit() {
      if (cancelled) return;
      expiryTimer?.cancel();
      final now = DateTime.now().toUtc();
      reports = reports
          .where(
            (r) =>
                !r.isRemoved &&
                !now.isBefore(r.confirmedAt) &&
                now.isBefore(r.confirmedAt.add(window)),
          )
          .toList();
      if (live) controller.add(List<DangerReport>.unmodifiable(reports));
      if (reports.isNotEmpty) {
        final next = reports
            .map((report) => report.confirmedAt.add(window))
            .reduce((a, b) => a.isBefore(b) ? a : b);
        expiryTimer = Timer(next.difference(now), emit);
      }
    }

    Future<void> subscribe() async {
      live = false;
      try {
        await subscription?.cancel();
        if (cancelled) return;
        subscription = _reports
            .where('indexCells', arrayContainsAny: cells)
            .where(
              'confirmedAt',
              isGreaterThan: Timestamp.fromDate(
                DateTime.now().toUtc().subtract(window),
              ),
            )
            .orderBy('confirmedAt', descending: true)
            .snapshots(includeMetadataChanges: true)
            .listen(
              (snapshot) {
                if (snapshot.metadata.isFromCache) {
                  live = false;
                  controller.addError(
                    FirebaseException(
                      plugin: 'cloud_firestore',
                      code: 'unavailable',
                      message:
                          'Live danger reports require a server connection.',
                    ),
                  );
                  return;
                }
                if (snapshot.metadata.hasPendingWrites) return;
                try {
                  live = true;
                  reports = _confirmedReports(snapshot)
                      .where(
                        (report) => area
                            .paddedByMeters(report.radiusMeters)
                            .contains(report.location),
                      )
                      .toList();
                  emit();
                } catch (error, stack) {
                  live = false;
                  controller.addError(error, stack);
                }
              },
              onError: (Object error, StackTrace stack) {
                live = false;
                controller.addError(error, stack);
              },
            );
      } catch (error, stack) {
        if (cancelled) return;
        live = false;
        controller.addError(error, stack);
      }
      // Rebind the moving server query, avoiding accumulated expired history.
      refreshTimer = Timer(cutoffRefreshInterval, () {
        unawaited(subscribe());
      });
    }

    controller = StreamController<List<DangerReport>>(
      onListen: () => unawaited(subscribe()),
      onCancel: () async {
        cancelled = true;
        refreshTimer?.cancel();
        expiryTimer?.cancel();
        await subscription?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<DangerReport>> watchMine(String reporterId) {
    DangerReport.validateReporterId(reporterId);
    // Deliberately includes expired documents for the reporter's own history.
    return _reports
        .where('reporterId', isEqualTo: reporterId)
        .orderBy('createdAt', descending: true)
        .snapshots(includeMetadataChanges: true)
        .map(_confirmedReports);
  }

  static List<DangerReport> _confirmedReports(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) => List<DangerReport>.unmodifiable([
    for (final document in snapshot.docs)
      if (!document.metadata.hasPendingWrites &&
          document.data()['confirmedAt'] is Timestamp &&
          document.data()['createdAt'] is Timestamp)
        DangerReport.fromMap(document.id, document.data()),
  ]);

  @override
  Future<String> createReport({
    required String reporterId,
    required IncidentType type,
    required LatLng location,
    String details = '',
    double radiusMeters = DangerReport.defaultRadiusMeters,
  }) async {
    final data = DangerReport.createData(
      reporterId: reporterId,
      type: type,
      location: location,
      details: details,
      radiusMeters: radiusMeters,
    );
    final reference = _reports.doc();
    // Transactions fail offline instead of silently queueing a report that
    // receives a fresh server confirmation long after the user submitted it.
    // Keep the generated ID stable across Firestore's transaction retries.
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (snapshot.exists) throw StateError('Report ID already exists.');
      final profile = await transaction.get(
        _firestore.collection('users').doc(reporterId),
      );
      final organizationId = profile.data()?['organizationId'] as String?;
      transaction.set(reference, {
        ...data,
        'organizationId': ?organizationId,
      });
      if (organizationId != null) {
        transaction.set(
          _firestore
              .collection('organizations')
              .doc(organizationId)
              .collection('reportAlerts')
              .doc(reference.id),
          {
            'reportId': reference.id,
            'reporterId': reporterId,
            'organizationId': organizationId,
            'incidentType': type.name,
            'details': data['details'],
            'location': data['location'],
            'createdAt': FieldValue.serverTimestamp(),
          },
        );
      }
    });
    return reference.id;
  }

  @override
  Future<void> setReportRadius(String reportId, double radiusMeters) async {
    if (!DangerReport.validRadius(radiusMeters)) {
      throw ArgumentError.value(radiusMeters, 'radiusMeters');
    }
    final reference = _reports.doc(reportId);
    await _firestore.runTransaction((tx) async {
      final report = await tx.get(reference);
      if (!report.exists || report.data()?['removedAt'] != null) {
        throw StateError('Report unavailable');
      }
      tx.update(reference, {'advisoryRadiusMeters': radiusMeters.round()});
    });
  }

  @override
  Future<void> extendReport({
    required String reportId,
    required String reporterId,
  }) async {
    DangerReport.validateReporterId(reporterId);
    if (reportId.trim().isEmpty || reportId.contains('/')) {
      throw ArgumentError.value(reportId, 'reportId', 'Invalid report ID.');
    }
    final reference = _reports.doc(reportId);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      final data = snapshot.data();
      if (data == null) throw StateError('Report no longer exists.');
      final report = DangerReport.fromMap(snapshot.id, data);
      if (report.reporterId != reporterId) {
        throw StateError('Only the reporter can renew this report.');
      }
      if (report.isRemoved) {
        throw StateError('Removed reports cannot be renewed.');
      }
      // Rules use request.time for the expiration gate, never the device clock.
      // Concurrent renewals retry and then fail that gate after the first wins.
      transaction.update(reference, {
        'confirmedAt': FieldValue.serverTimestamp(),
        'extensionCount': report.extensionCount + 1,
        'presentVotes': 0,
        'absentVotes': 0,
      });
    });
  }

  @override
  Future<void> removeReport({
    required String reportId,
    required String reporterId,
  }) async {
    DangerReport.validateReporterId(reporterId);
    if (reportId.trim().isEmpty || reportId.contains('/')) {
      throw ArgumentError.value(reportId, 'reportId', 'Invalid report ID.');
    }
    // Keep history and avoid silently queueing a removal while offline.
    await _firestore.runTransaction((transaction) async {
      final reference = _reports.doc(reportId);
      final snapshot = await transaction.get(reference);
      final data = snapshot.data();
      if (data == null) throw StateError('Report no longer exists.');
      final report = DangerReport.fromMap(snapshot.id, data);
      if (report.reporterId != reporterId) {
        throw StateError('Only the reporter can remove this flag.');
      }
      if (report.isRemoved) return;
      transaction.update(reference, {
        'removedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
