import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/map/map_location_service.dart';
import 'package:myapp/map/nearby_danger_monitor.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/reports/danger_report_service.dart';

import 'widget_test.dart' show FakeNotificationService;

class _Device implements LiveMapLocationService {
  final positions = StreamController<LatLng>.broadcast();
  Future<LatLng>? pending;
  int watches = 0;
  @override
  Future<LatLng> currentLocation() =>
      pending ?? Future.value(const LatLng(0, 0));
  @override
  Stream<LatLng> watchLocation() {
    watches++;
    return positions.stream;
  }
}

class _Reports extends Fake implements DangerReportService {
  final events = StreamController<List<DangerReport>>.broadcast();
  final areas = <ReportArea>[];
  @override
  Stream<List<DangerReport>> watchArea(
    ReportArea area, {
    Duration window = DangerReport.lifetime,
  }) {
    areas.add(area);
    return events.stream;
  }
}

class _Notifications extends FakeNotificationService {
  final saved = <String>{};
  int attempts = 0;
  bool fail = false;
  @override
  Future<bool> recordNearbyAlert({
    required String userId,
    required DangerReport report,
    required LatLng observedLocation,
    double personalRadiusMeters = 15,
  }) async {
    attempts++;
    if (fail) throw StateError('Offline');
    expect(userId, 'viewer');
    return saved.add('${report.id}:${report.extensionCount}');
  }
}

DangerReport _report(
  String id,
  double longitude, {
  int round = 0,
  double radius = 15,
  bool expired = false,
  bool removed = false,
}) {
  final now = DateTime.now().toUtc();
  return DangerReport(
    id: id,
    reporterId: 'other',
    type: IncidentType.fight,
    location: LatLng(0, longitude),
    radiusMeters: radius,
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
  late _Device device;
  late _Reports reports;
  late _Notifications notifications;
  late NearbyDangerMonitor monitor;
  late List<DangerReport> alerts;
  setUp(() {
    device = _Device();
    reports = _Reports();
    notifications = _Notifications();
    alerts = [];
    monitor = NearbyDangerMonitor(
      userId: 'viewer',
      reports: reports,
      notifications: notifications,
      device: device,
      onAlert: alerts.add,
    );
  });
  tearDown(() async {
    monitor.dispose();
    await device.positions.close();
    await reports.events.close();
  });

  test('does not request or watch location until explicitly enabled', () async {
    await _settle();
    expect(device.watches, 0);
    expect(reports.areas, isEmpty);
    await monitor.currentLocation();
    expect(device.watches, 1);
    expect(reports.areas, hasLength(1));
  });

  test('new nearby flags and walking into overlapping circles generate persisted alerts once', () async {
    await monitor.currentLocation();
    final rows = [
      _report('inside', 0.0001),
      _report('overlap', 0.00024),
      _report('walk-to', 0.0004),
      _report('expired', 0, expired: true),
      _report('removed', 0, removed: true),
    ];
    reports.events.add(rows);
    await _settle();
    expect(alerts.map((report) => report.id).toSet(), {'inside', 'overlap'});
    reports.events.add(rows);
    device.positions.add(const LatLng(0, 0));
    await _settle();
    expect(notifications.attempts, 2);
    device.positions.add(const LatLng(0, 0.0002));
    await _settle();
    expect(alerts.last.id, 'walk-to');
    expect(notifications.saved, hasLength(3));
    device.positions.add(const LatLng(0, 0.01));
    await _settle();
    reports.events.add(rows);
    await _settle();
    device.positions.add(const LatLng(0, 0));
    await _settle();
    reports.events.add(rows);
    await _settle();
    expect(notifications.attempts, 3);
    reports.events.add([_report('inside', 0.0001, round: 1)]);
    await _settle();
    expect(notifications.saved, contains('inside:1'));
  });

  test(
    'changing the personal radius uses both circle sizes for alerts',
    () async {
      await monitor.currentLocation();
      final row = _report('wide', 0.001, radius: 75);
      reports.events.add([row]);
      await _settle();
      expect(alerts, isEmpty);
      monitor.setPersonalRadius(50);
      await _settle();
      reports.events.add([row]);
      await _settle();
      expect(alerts.single.id, 'wide');
    },
  );

  test('30 m boundary uses unrounded distance', () async {
    const distance = Distance(roundResult: false, calculator: Haversine());
    final beyond = distance.offset(const LatLng(0, 0), 30.2, 90);
    await monitor.currentLocation();
    reports.events.add([_report('beyond', beyond.longitude)]);
    await _settle();
    expect(alerts, isEmpty);
  });

  test(
    'a native permission dialog does not cancel the explicit location request',
    () async {
      final permission = Completer<LatLng>();
      device.pending = permission.future;
      final request = monitor.currentLocation();
      monitor.handleAppLifecycle(AppLifecycleState.inactive);
      permission.complete(const LatLng(0, 0));
      await request;
      expect(monitor.enabled, isTrue);
      expect(device.watches, 1);
      monitor.handleAppLifecycle(AppLifecycleState.paused);
      await _settle();
      expect(device.positions.hasListener, isFalse);
      monitor.handleAppLifecycle(AppLifecycleState.resumed);
      expect(device.watches, 2);
    },
  );

  test('background and location opt-out stop both watches and late permission results', () async {
    await monitor.currentLocation();
    monitor.setForeground(false);
    await _settle();
    expect(device.positions.hasListener, isFalse);
    expect(reports.events.hasListener, isFalse);
    monitor.setForeground(true);
    expect(device.watches, 2);
    device.positions.add(const LatLng(0, 0));
    await _settle();
    reports.events.add([_report('resumed', 0)]);
    await _settle();
    expect(alerts, hasLength(1));
    final permission = Completer<LatLng>();
    device.pending = permission.future;
    final pending = monitor.currentLocation();
    final rejected = expectLater(pending, throwsA(isA<MapLocationException>()));
    monitor.disable();
    permission.complete(const LatLng(0, 0));
    await rejected;
    await _settle();
    expect(monitor.enabled, isFalse);
    expect(monitor.location, isNull);
    expect(device.positions.hasListener, isFalse);
    expect(reports.events.hasListener, isFalse);
  });

  test('failed delivery is retryable and previously persisted alerts do not show duplicate banners', () async {
    notifications.fail = true;
    await monitor.currentLocation();
    reports.events.add([_report('retry', 0)]);
    await _settle();
    expect(alerts, isEmpty);
    expect(monitor.error, isNotNull);
    notifications.fail = false;
    notifications.saved.add('retry:0');
    monitor.retry();
    reports.events.add([_report('retry', 0)]);
    await _settle();
    expect(alerts, isEmpty);
    expect(monitor.error, isNull);
  });
}
