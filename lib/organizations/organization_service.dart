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
  });
  final String id;
  final String name;
  final LatLng? center;
  final double? radiusMeters;
  static const surroundingsMeters = 100.0;
  bool get hasArea => center != null && radiusMeters != null;
  double get alertRadiusMeters =>
      radiusMeters! + surroundingsMeters + DangerReport.fixedRadiusMeters;
  bool containsReport(DangerReport report) =>
      hasArea &&
      const Distance(roundResult: false, calculator: Haversine())(
            center!,
            report.location,
          ) <=
          alertRadiusMeters;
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
      center: valid ? LatLng(point.latitude, point.longitude) : null,
      radiusMeters: valid ? radius.toDouble() : null,
    );
  }
}

abstract class OrganizationService {
  Stream<List<Organization>> watchOrganizations();
  Stream<String?> watchSelection(String userId);
  Future<void> setArea({
    required String organizationId,
    required LatLng center,
    required double radiusMeters,
  });
  Future<void> selectOrganization({
    required String userId,
    required String? organizationId,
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
  Stream<List<Organization>> watchOrganizations() => firestore
      .collection('organizations')
      .orderBy('name')
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map((doc) => Organization.fromMap(doc.id, doc.data()))
            .toList(),
      );
  @override
  Stream<String?> watchSelection(String userId) => firestore
      .collection('users')
      .doc(userId)
      .snapshots()
      .map((snapshot) => snapshot.data()?['organizationId'] as String?);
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
  }) async {
    await firestore.runTransaction((transaction) async {
      final user = firestore.collection('users').doc(userId);
      final profile = await transaction.get(user);
      if (!profile.exists) {
        throw StateError('Account profile is still connecting.');
      }
      if (organizationId != null) {
        final unit = await transaction.get(
          firestore.collection('organizations').doc(organizationId),
        );
        if (!unit.exists) throw StateError('Organization no longer exists.');
      }
      transaction.update(user, {
        'organizationId': organizationId,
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
