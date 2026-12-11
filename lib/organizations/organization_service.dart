import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import '../reports/danger_report.dart';

class Organization {
  const Organization({
    required this.id,
    required this.name,
    this.center,
    this.radiusMeters,
    this.category,
  });
  final String id;
  final String name;
  final String? category;
  bool get isMapPlace => category != null && id.startsWith('place-');
  Map<String, dynamic> get placeData => {
    'id': id,
    'name': name,
    'category': category,
    'areaCenter': GeoPoint(center!.latitude, center!.longitude),
    'areaRadiusMeters': radiusMeters!.round(),
  };
  final LatLng? center;
  final double? radiusMeters;
  static const surroundingsMeters = 100.0;
  bool get hasArea => center != null && radiusMeters != null;
  double get alertRadiusMeters => radiusMeters! + surroundingsMeters;
  bool containsReport(DangerReport report) =>
      hasArea &&
      const Distance(roundResult: false, calculator: Haversine())(
            center!,
            report.location,
          ) <=
          alertRadiusMeters + report.radiusMeters;
  ReportArea get reportArea => ReportArea(
    south: center!.latitude,
    north: center!.latitude,
    west: center!.longitude,
    east: center!.longitude,
  ).paddedByMeters(alertRadiusMeters);

  factory Organization.fromMap(String id, Map<String, dynamic> data) {
    final point = data['areaCenter'];
    final radius = data['areaRadiusMeters'];
    final valid =
        point is GeoPoint && radius is num && radius >= 50 && radius <= 5000;
    return Organization(
      id: id,
      name: data['name'] as String,
      category: data['category'] as String?,
      center: valid ? LatLng(point.latitude, point.longitude) : null,
      radiusMeters: valid ? radius.toDouble() : null,
    );
  }
}

abstract class OrganizationService {
  Stream<List<Organization>> watchOrganizations({String? userId});
  Stream<String?> watchSelection(String userId);
  Stream<List<Organization>> watchPreviousOrganizations(String userId);
  Future<void> removeFromMyOrganizations({
    required String userId,
    required String organizationId,
    required bool leaveIfCurrent,
  });
  Future<void> setArea({
    required String organizationId,
    required LatLng center,
    required double radiusMeters,
  });
  Future<void> selectOrganization({
    required String userId,
    required String? organizationId,
    Organization? mapPlace,
  });
  Future<String> createOrganization({
    required String name,
    required String creatorId,
  });
}

String organizationKey(String name) {
  final canonical = name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  if (canonical.runes.length < 2 || canonical.runes.length > 100) {
    throw ArgumentError('Organization names require 2–100 characters.');
  }
  return base64Url.encode(utf8.encode(canonical)).replaceAll('=', '');
}

class FirebaseOrganizationService implements OrganizationService {
  FirebaseOrganizationService(this.firestore);
  final FirebaseFirestore firestore;
  @override
  Stream<List<Organization>> watchOrganizations({String? userId}) {
    final directory = firestore
        .collection('organizations')
        .orderBy('name')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Organization.fromMap(doc.id, doc.data()))
              .toList(),
        );
    if (userId == null) return directory;
    late StreamController<List<Organization>> controller;
    StreamSubscription<List<Organization>>? sharedSubscription;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
    profileSubscription;
    List<Organization>? shared;
    Organization? saved;
    void emit() {
      if (shared != null) controller.add([...shared!, ?saved]);
    }

    controller = StreamController(
      onListen: () {
        sharedSubscription = directory.listen((rows) {
          shared = rows;
          emit();
        }, onError: controller.addError);
        profileSubscription = firestore
            .collection('users')
            .doc(userId)
            .snapshots()
            .listen((doc) {
              final data = doc.data()?['mapPlace'];
              saved =
                  data is Map<String, dynamic> &&
                      data['id'] == doc.data()?['organizationId']
                  ? Organization.fromMap(data['id'], data)
                  : null;
              emit();
            }, onError: controller.addError);
      },
      onCancel: () async {
        await Future.wait([
          if (sharedSubscription != null) sharedSubscription!.cancel(),
          if (profileSubscription != null) profileSubscription!.cancel(),
        ]);
      },
    );
    return controller.stream;
  }

  @override
  Stream<String?> watchSelection(String userId) => firestore
      .collection('users')
      .doc(userId)
      .snapshots()
      .map((snapshot) => snapshot.data()?['organizationId'] as String?);

  @override
  Stream<List<Organization>> watchPreviousOrganizations(String userId) =>
      firestore
          .collection('users')
          .doc(userId)
          .collection('previousOrganizations')
          .orderBy('name')
          .snapshots()
          .map(
            (snapshot) => [
              for (final doc in snapshot.docs)
                Organization.fromMap(doc.id, doc.data()),
            ],
          );

  @override
  Future<void> removeFromMyOrganizations({
    required String userId,
    required String organizationId,
    required bool leaveIfCurrent,
  }) async {
    final user = firestore.collection('users').doc(userId);
    await firestore.runTransaction((transaction) async {
      final profile = await transaction.get(user);
      if (leaveIfCurrent &&
          profile.data()?['organizationId'] == organizationId) {
        transaction.update(user, {
          'organizationId': null,
          'mapPlace': FieldValue.delete(),
          'lastSeenAt': FieldValue.serverTimestamp(),
        });
      }
      transaction.delete(
        user.collection('previousOrganizations').doc(organizationId),
      );
    });
  }

  @override
  Future<void> setArea({
    required String organizationId,
    required LatLng center,
    required double radiusMeters,
  }) async {
    ReportGrid.validateLocation(center);
    if (!radiusMeters.isFinite || radiusMeters < 50 || radiusMeters > 5000) {
      throw ArgumentError('Invalid organization radius.');
    }
    final reference = firestore.collection('organizations').doc(organizationId);
    await firestore.runTransaction((transaction) async {
      if (!(await transaction.get(reference)).exists) {
        throw StateError('Organization no longer exists.');
      }
      transaction.update(reference, {
        'areaCenter': GeoPoint(
          center.latitude,
          ReportGrid.normalizeLongitude(center.longitude),
        ),
        'areaRadiusMeters': radiusMeters,
        'areaUpdatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> selectOrganization({
    required String userId,
    required String? organizationId,
    Organization? mapPlace,
  }) async {
    await firestore.runTransaction((transaction) async {
      final user = firestore.collection('users').doc(userId);
      final profile = await transaction.get(user);
      if (!profile.exists) {
        throw StateError('Account profile is still connecting.');
      }
      if (mapPlace != null) {
        if (!mapPlace.isMapPlace ||
            !mapPlace.hasArea ||
            mapPlace.id != organizationId) {
          throw ArgumentError('Invalid map place.');
        }
      } else if (organizationId != null) {
        final unit = await transaction.get(
          firestore.collection('organizations').doc(organizationId),
        );
        if (!unit.exists) throw StateError('Organization no longer exists.');
      }
      final previousId = profile.data()?['organizationId'] as String?;
      final history = user.collection('previousOrganizations');
      if (previousId != organizationId && previousId != null) {
        if (organizationId == null) {
          transaction.delete(history.doc(previousId));
        } else {
          final savedPlace =
              profile.data()?['mapPlace'] as Map<String, dynamic>?;
          if (savedPlace != null) {
            transaction.set(history.doc(previousId), savedPlace);
          } else {
            final oldUnit = await transaction.get(
              firestore.collection('organizations').doc(previousId),
            );
            if (oldUnit.exists) {
              transaction.set(history.doc(previousId), {
                'name': oldUnit.data()!['name'],
              });
            }
          }
        }
      }
      if (organizationId != null && previousId != organizationId) {
        transaction.delete(history.doc(organizationId));
      }
      transaction.update(user, {
        'organizationId': organizationId,
        'mapPlace': mapPlace?.placeData ?? FieldValue.delete(),
        'lastSeenAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<String> createOrganization({
    required String name,
    required String creatorId,
  }) async {
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    final id = organizationKey(clean);
    final reference = firestore.collection('organizations').doc(id);
    await firestore.runTransaction((transaction) async {
      if ((await transaction.get(reference)).exists) return;
      transaction.set(reference, {
        'name': clean,
        'createdBy': creatorId,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
    return id;
  }
}
