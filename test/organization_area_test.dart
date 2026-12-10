import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/organizations/organization_area_monitor.dart';
import 'package:myapp/organizations/organization_service.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/reports/danger_report_service.dart';

import 'widget_test.dart' show FakeNotificationService;

const _school = Organization(
  id: 'school',
  name: 'School',
  center: LatLng(0, 0),
  radiusMeters: 500,
);
const _other = Organization(
  id: 'other',
  name: 'Other',
  center: LatLng(40, 40),
  radiusMeters: 300,
);

class _Organizations extends Fake implements OrganizationService {
  final selection = StreamController<String?>.broadcast();
  final directory = StreamController<List<Organization>>.broadcast();
  @override
  Stream<String?> watchSelection(String userId) => selection.stream;
  @override
  Stream<List<Organization>> watchOrganizations({String? userId}) =>
      directory.stream;
}

class _Reports extends Fake implements DangerReportService {
  final changes = StreamController<List<DangerReport>>.broadcast();
  final areas = <ReportArea>[];
  @override
  Stream<List<DangerReport>> watchArea(
    ReportArea area, {
    Duration window = DangerReport.lifetime,
  }) {
    areas.add(area);
    return changes.stream;
  }
}

class _Notifications extends FakeNotificationService {
  final keys = <String>{};
  int calls = 0;
  bool fail = false;
  @override
  Future<bool> recordOrganizationAreaAlert({
    required String userId,
    required Organization organization,
    required DangerReport report,
  }) async {
    calls++;
    if (fail) throw StateError('Disconnected');
    return keys.add(
      '$userId:${organization.id}:${report.id}:${report.extensionCount}',
    );
  }
}

DangerReport _report(
  String id,
  double meters, {
  bool removed = false,
  bool expired = false,
  int round = 0,
}) {
  final now = DateTime.now().toUtc();
  return DangerReport(
    id: id,
    reporterId: 'outside-organization',
    organizationId: 'unrelated-school',
    type: IncidentType.fire,
    location: const Distance(
      roundResult: false,
      calculator: Haversine(),
    ).offset(_school.center!, meters, 0),
    createdAt: now.subtract(const Duration(hours: 2)),
    confirmedAt: now.subtract(
      expired ? const Duration(hours: 2) : const Duration(minutes: 1),
    ),
    extensionCount: round,
    removedAt: removed ? now : null,
  );
}

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _Organizations organizations;
  late _Reports reports;
  late _Notifications notifications;
  late OrganizationAreaMonitor monitor;
  late List<DangerReport> alerts;
  setUp(() {
    organizations = _Organizations();
    reports = _Reports();
    notifications = _Notifications();
    alerts = [];
    monitor = OrganizationAreaMonitor(
      userId: 'member',
      organizations: organizations,
      reports: () => reports,
      notifications: notifications,
      onAlert: alerts.add,
    )..start();
  });
  tearDown(() async {
    monitor.dispose();
    await organizations.selection.close();
    await organizations.directory.close();
    await reports.changes.close();
  });

  Future<void> choose(
    String? id, [
    List<Organization> units = const [_school, _other],
  ]) async {
    organizations.selection.add(id);
    organizations.directory.add(units);
    await _settle();
  }

  test('area bounds cover the site, 100 m surroundings, and an intersecting flag circle', () {
    expect(_school.containsReport(_report('inside', 499)), isTrue);
    expect(_school.containsReport(_report('surroundings', 599)), isTrue);
    expect(_school.containsReport(_report('touching', 614.9)), isTrue);
    expect(_school.containsReport(_report('outside', 615.2)), isFalse);
    expect(
      _school.reportArea
          .paddedByMeters(DangerReport.defaultRadiusMeters)
          .contains(_report('covered', 614).location),
      isTrue,
    );
    expect(const Organization(id: 'unset', name: 'Unset').hasArea, isFalse);
  });

  test('every member receives reports by outsiders without sharing their own GPS location', () async {
    await choose('school');
    expect(reports.areas, hasLength(1));
    reports.changes.add([
      _report('inside', 50),
      _report('surroundings', 600),
      _report('far', 700),
      _report('removed', 0, removed: true),
      _report('expired', 0, expired: true),
    ]);
    await _settle();
    expect(alerts.map((report) => report.id), ['inside', 'surroundings']);
    reports.changes.add([_report('inside', 50), _report('surroundings', 600)]);
    await _settle();
    expect(notifications.calls, 2);
    reports.changes.add([_report('inside', 50, round: 1)]);
    await _settle();
    expect(alerts, hasLength(3));
  });

  test('no selection or an unconfigured organization does not query the whole world', () async {
    await choose(null);
    expect(reports.areas, isEmpty);
    await choose('unset', const [Organization(id: 'unset', name: 'Unset')]);
    expect(reports.areas, isEmpty);
    organizations.directory.add([
      Organization(
        id: 'unset',
        name: 'Unset',
        center: _school.center,
        radiusMeters: 500,
      ),
    ]);
    await _settle();
    expect(reports.areas, hasLength(1));
  });

  test(
    'switching or leaving organizations stops alerts from the previous area',
    () async {
      await choose('school');
      await choose('other');
      expect(reports.areas, hasLength(2));
      reports.changes.add([_report('old-site', 0)]);
      await _settle();
      expect(alerts, isEmpty);
      await choose(null);
      await _settle();
      expect(reports.changes.hasListener, isFalse);
    },
  );

  test('editing an organization area rebinds its report query', () async {
    await choose('school');
    organizations.directory.add(const [
      Organization(
        id: 'school',
        name: 'School',
        center: LatLng(5, 5),
        radiusMeters: 1000,
      ),
    ]);
    await _settle();
    expect(reports.areas, hasLength(2));
    reports.changes.add([_report('old-location', 0)]);
    await _settle();
    expect(alerts, isEmpty);
  });

  test('background pauses subscriptions; reconnect does not repeat an already recorded alert', () async {
    await choose('school');
    notifications.keys.add('member:school:seen:0');
    reports.changes.add([_report('seen', 0)]);
    await _settle();
    expect(alerts, isEmpty);
    monitor.handleAppLifecycle(AppLifecycleState.paused);
    await _settle();
    expect(reports.changes.hasListener, isFalse);
    expect(organizations.selection.hasListener, isFalse);
    monitor.handleAppLifecycle(AppLifecycleState.resumed);
    await choose('school');
    reports.changes.add([_report('new', 0)]);
    await _settle();
    expect(alerts.single.id, 'new');
  });

  test('failed notification save remains retryable', () async {
    await choose('school');
    notifications.fail = true;
    reports.changes.add([_report('retry', 0)]);
    await _settle();
    expect(monitor.error, isNotNull);
    expect(alerts, isEmpty);
    notifications.fail = false;
    monitor.retry();
    await choose('school');
    reports.changes.add([_report('retry', 0)]);
    await _settle();
    expect(alerts.single.id, 'retry');
  });
}
