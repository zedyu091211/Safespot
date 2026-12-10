import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/map/community_map_page.dart';
import 'package:myapp/map/map_location_service.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/reports/danger_report_service.dart';
import 'package:myapp/reports/report_screens.dart';

class _Tiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _LiveLocation implements LiveMapLocationService {
  final positions = StreamController<LatLng>.broadcast();
  int requests = 0;
  int watches = 0;
  @override
  Future<LatLng> currentLocation() async {
    requests++;
    return const LatLng(37.77, -122.41);
  }

  @override
  Stream<LatLng> watchLocation() {
    watches++;
    return positions.stream;
  }
}

class _Reports implements DangerReportService {
  _Reports(this.now);
  final DateTime Function() now;
  final events = StreamController<List<DangerReport>>.broadcast();
  final areas = <ReportArea>[];
  List<DangerReport> records = [];
  int creates = 0;
  @override
  Stream<DangerReport?> watchReport(String reportId) async* {
    yield records.where((r) => r.id == reportId).firstOrNull;
    yield* events.stream.map(
      (rows) => rows.where((r) => r.id == reportId).firstOrNull,
    );
  }

  @override
  Stream<Map<String, dynamic>?> watchMyVote(String reportId, String userId) =>
      Stream.value(null);
  @override
  Future<void> answerSurvey({
    required String reportId,
    required String userId,
    required bool isPresent,
    required LatLng location,
  }) async {}
  @override
  Future<void> setReportRadius(String reportId, double radiusMeters) async {
    records = [
      for (final r in records)
        r.id == reportId
            ? DangerReport.fromMap(r.id, {
                ...r.toMap(),
                'advisoryRadiusMeters': radiusMeters.round(),
              })
            : r,
    ];
    events.add(records);
  }

  int extensions = 0;
  int removals = 0;
  Object? creationError;
  Object? removalError;
  @override
  Stream<List<DangerReport>> watchArea(
    ReportArea area, {
    Duration window = DangerReport.lifetime,
  }) async* {
    areas.add(area);
    yield records.where((r) => area.contains(r.location)).toList();
    yield* events.stream.map(
      (rows) => rows.where((r) => area.contains(r.location)).toList(),
    );
  }

  @override
  Stream<List<DangerReport>> watchMine(String reporterId) async* {
    yield records.where((r) => r.reporterId == reporterId).toList();
    yield* events.stream.map(
      (rows) => rows.where((r) => r.reporterId == reporterId).toList(),
    );
  }

  @override
  Future<String> createReport({
    required String reporterId,
    required IncidentType type,
    required LatLng location,
    String details = '',
    double radiusMeters = DangerReport.defaultRadiusMeters,
  }) async {
    creates++;
    if (creationError != null) throw creationError!;
    final report = DangerReport(
      id: 'new-$creates',
      reporterId: reporterId,
      type: type,
      location: location,
      details: details,
      radiusMeters: radiusMeters,
      createdAt: now(),
      confirmedAt: now(),
    );
    records = [...records, report];
    events.add(records);
    return report.id;
  }

  @override
  Future<void> extendReport({
    required String reportId,
    required String reporterId,
  }) async {
    final original = records.singleWhere((r) => r.id == reportId);
    if (original.reporterId != reporterId ||
        original.isActive(now()) ||
        original.isRemoved) {
      throw StateError('Cannot extend');
    }
    extensions++;
    records = records
        .map(
          (r) => r.id == reportId
              ? DangerReport(
                  id: r.id,
                  reporterId: r.reporterId,
                  type: r.type,
                  location: r.location,
                  details: r.details,
                  createdAt: r.createdAt,
                  confirmedAt: now(),
                  extensionCount: r.extensionCount + 1,
                )
              : r,
        )
        .toList();
    events.add(records);
  }

  @override
  Future<void> removeReport({
    required String reportId,
    required String reporterId,
  }) async {
    if (removalError != null) throw removalError!;
    final original = records.singleWhere((r) => r.id == reportId);
    if (original.reporterId != reporterId) {
      throw StateError('Only the reporter can remove it');
    }
    if (original.isRemoved) return;
    removals++;
    records = records
        .map(
          (r) => r.id == reportId
              ? DangerReport(
                  id: r.id,
                  reporterId: r.reporterId,
                  type: r.type,
                  location: r.location,
                  details: r.details,
                  createdAt: r.createdAt,
                  confirmedAt: r.confirmedAt,
                  extensionCount: r.extensionCount,
                  removedAt: now(),
                )
              : r,
        )
        .toList();
    events.add(records);
  }
}

DangerReport _report(
  String id,
  DateTime confirmedAt, {
  String owner = 'alice',
  IncidentType type = IncidentType.accident,
  LatLng location = const LatLng(20, 0),
}) => DangerReport(
  id: id,
  reporterId: owner,
  type: type,
  location: location,
  createdAt: confirmedAt,
  confirmedAt: confirmedAt,
);

MapController _map(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  test('report time supports exact local seconds without changing history formatting', () {
    final local = DateTime(2026, 10, 28, 12, 34, 56);
    expect(reportTime(local), '2026-10-28 12:34');
    expect(reportTime(local, includeSeconds: true), '2026-10-28 12:34:56');
  });
  testWidgets('category colors match the flags and 15-meter advisory circles', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 10, 28);
    final service = _Reports(() => now)
      ..records = [
        for (final type in IncidentType.values)
          _report(
            type.name,
            now,
            type: type,
            location: LatLng(20, type.index.toDouble()),
          ),
      ];
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await service.events.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommunityMapPage(
            tileProvider: _Tiles(),
            reportService: service,
            reporterId: 'alice',
            now: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.areas, isEmpty);
    await tester.tap(find.byKey(const Key('browse-map-without-location')));
    await _settle(tester);
    final circles = tester
        .widget<CircleLayer>(find.byType(CircleLayer))
        .circles;
    expect(circles, hasLength(6));
    expect(circles.map((c) => c.borderColor).toSet(), hasLength(6));
    expect(circles.every((c) => c.radius == 15 && c.useRadiusInMeter), isTrue);
    final markerLayer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markerLayer.markers, hasLength(6));
    for (final marker in markerLayer.markers) {
      final button = marker.child as IconButton;
      expect(
        button.style!.foregroundColor!.resolve({}),
        IncidentType.values[markerLayer.markers.indexOf(marker)].color,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'manual browsing can place a flag, choose a category and publish',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.utc(2026, 10, 28);
      final service = _Reports(() => now);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await service.events.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityMapPage(
              tileProvider: _Tiles(),
              reportService: service,
              reporterId: 'alice',
              now: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('browse-map-without-location')));
      _map(tester).move(const LatLng(37.77, -122.41), 14);
      await _settle(tester);
      await tester.tap(find.byKey(const Key('drop-map-flag')));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
      await _settle(tester);
      expect(find.text('What happened here?'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('publish-report')));
      await tester.tap(find.byKey(const Key('publish-report')));
      await tester.pumpAndSettle();
      expect(service.creates, 0);
      expect(find.textContaining('Choose what happened'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('incident-fight')));
      await tester.tap(find.byKey(const Key('incident-fight')));
      await tester.ensureVisible(find.byType(Slider));
      await tester.tap(find.byType(Slider));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('report-details')),
        'Avoid this junction for now.',
      );
      await tester.ensureVisible(find.byKey(const Key('publish-report')));
      await tester.tap(find.byKey(const Key('publish-report')));
      await _settle(tester);
      expect(service.creates, 1);
      expect(service.records.single.radiusMeters, greaterThan(15));
      expect(
        tester
            .widget<CircleLayer>(find.byType(CircleLayer))
            .circles
            .single
            .radius,
        service.records.single.radiusMeters,
      );
      expect(service.records.single.reporterId, 'alice');
      expect(service.records.single.type, IncidentType.fight);
      expect(
        service.records.single.expiresAt.difference(now),
        const Duration(hours: 1),
      );
      expect(find.byKey(const Key('danger-flag-new-1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('flags disappear at expiry without a server event', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 10, 28);
    final service = _Reports(() => now)
      ..records = [
        _report(
          'short',
          now.subtract(const Duration(minutes: 59, seconds: 59)),
        ),
      ];
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await service.events.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommunityMapPage(
            tileProvider: _Tiles(),
            reportService: service,
            reporterId: 'alice',
            now: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('browse-map-without-location')));
    await _settle(tester);
    expect(find.byKey(const Key('danger-flag-short')), findsOneWidget);
    now = now.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('danger-flag-short')), findsNothing);
    expect(service.records, hasLength(1));
  });

  testWidgets(
    'live marker follows movement; manual pan pauses follow, not updates',
    (tester) async {
      final location = _LiveLocation();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await location.positions.close();
      });
      Widget app(bool active) => MaterialApp(
        home: Scaffold(
          body: CommunityMapPage(
            tileProvider: _Tiles(),
            locationService: location,
            isActive: active,
          ),
        ),
      );
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      expect(location.watches, 0);
      await tester.tap(find.byKey(const Key('allow-map-location')));
      await tester.pumpAndSettle();
      expect(location.watches, 1);
      location.positions.add(const LatLng(37.771, -122.411));
      await tester.pumpAndSettle();
      expect(_map(tester).camera.center, const LatLng(37.771, -122.411));
      await tester.drag(find.byType(FlutterMap), const Offset(80, 20));
      await tester.pumpAndSettle();
      final browsingCenter = _map(tester).camera.center;
      location.positions.add(const LatLng(37.772, -122.412));
      await tester.pumpAndSettle();
      expect(_map(tester).camera.center, browsingCenter);
      final userLayer = tester.widget<MarkerLayer>(
        find.byType(MarkerLayer).last,
      );
      expect(userLayer.markers.single.point, const LatLng(37.772, -122.412));
      await tester.tap(find.byTooltip('Center on my location'));
      await tester.pumpAndSettle();
      expect(_map(tester).camera.center, const LatLng(37.772, -122.412));
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      expect(location.positions.hasListener, isFalse);
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      expect(location.positions.hasListener, isTrue);
      await tester.tap(find.byTooltip('Hide my location'));
      await tester.pumpAndSettle();
      expect(location.positions.hasListener, isFalse);
      expect(find.byKey(const Key('user-location-marker')), findsNothing);
    },
  );

  testWidgets(
    'own history retains expired flags and can extend them, not active flags',
    (tester) async {
      final now = DateTime.utc(2026, 10, 28);
      final service = _Reports(() => now)
        ..records = [
          _report('expired', now.subtract(const Duration(hours: 2))),
          _report('active', now),
          _report(
            'other-owner',
            now.subtract(const Duration(hours: 2)),
            owner: 'bob',
          ),
        ];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await service.events.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ReportHistoryPage(
            service: service,
            reporterId: 'alice',
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('extend-report-expired')), findsOneWidget);
      expect(find.byKey(const Key('extend-report-active')), findsNothing);
      expect(find.byKey(const Key('extend-report-other-owner')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const Key('extend-report-expired')),
      );
      await tester.tap(find.byKey(const Key('extend-report-expired')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Danger still present'));
      await tester.pumpAndSettle();
      expect(service.extensions, 1);
      expect(find.byKey(const Key('extend-report-expired')), findsNothing);
      expect(
        service.records.first.expiresAt,
        now.add(const Duration(hours: 1)),
      );
    },
  );

  testWidgets('publish failures keep the selected category and draft', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 10, 28);
    final service = _Reports(() => now)
      ..creationError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await service.events.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReportComposerSheet(
            service: service,
            reporterId: 'alice',
            location: const LatLng(20, 0),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('incident-drugs')));
    await tester.enterText(
      find.byKey(const Key('report-details')),
      'Community concern',
    );
    await tester.ensureVisible(find.byKey(const Key('publish-report')));
    await tester.tap(find.byKey(const Key('publish-report')));
    await tester.pumpAndSettle();
    expect(find.textContaining('cannot connect'), findsOneWidget);
    expect(find.text('Community concern'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('incident-drugs')))
          .selected,
      isTrue,
    );
    expect(service.records, isEmpty);
  });

  testWidgets(
    'other users reports load nearby and in a different region after panning',
    (tester) async {
      final now = DateTime.utc(2026, 10, 28);
      final service = _Reports(() => now)
        ..records = [
          _report(
            'nearby-bob',
            now,
            owner: 'bob',
            location: const LatLng(37.77, -122.41),
          ),
          _report(
            'london-bob',
            now,
            owner: 'bob',
            location: const LatLng(51.5, -0.12),
          ),
        ];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await service.events.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityMapPage(
              tileProvider: _Tiles(),
              reportService: service,
              reporterId: 'alice',
              now: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('browse-map-without-location')));
      _map(tester).move(const LatLng(37.77, -122.41), 14);
      await _settle(tester);
      expect(find.byKey(const Key('danger-flag-nearby-bob')), findsOneWidget);
      expect(find.byKey(const Key('danger-flag-london-bob')), findsNothing);
      _map(tester).move(const LatLng(51.5, -0.12), 14);
      await _settle(tester);
      expect(find.byKey(const Key('danger-flag-nearby-bob')), findsNothing);
      expect(find.byKey(const Key('danger-flag-london-bob')), findsOneWidget);
      expect(service.areas.last.contains(const LatLng(51.5, -0.12)), isTrue);
      expect(
        service.areas.last.contains(const LatLng(37.77, -122.41)),
        isFalse,
      );
    },
  );

  testWidgets(
    'history removal can be cancelled, then hides the flag without losing the record',
    (tester) async {
      final now = DateTime.utc(2026, 10, 28);
      final service = _Reports(() => now)..records = [_report('own', now)];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await service.events.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ReportHistoryPage(
            service: service,
            reporterId: 'alice',
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('remove-report-own')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(service.removals, 0);
      await tester.tap(find.byKey(const Key('remove-report-own')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-remove-report-own')));
      await tester.pumpAndSettle();
      expect(service.removals, 1);
      expect(service.records.single.isRemoved, isTrue);
      expect(
        tester.widget<Text>(find.byKey(const Key('report-status-own'))).data,
        'Removed',
      );
      expect(find.byKey(const Key('extend-report-own')), findsNothing);
      expect(find.byKey(const Key('remove-report-own')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reporter can remove a flag from map details; its circle disappears too',
    (tester) async {
      final now = DateTime.utc(2026, 10, 28);
      final service = _Reports(() => now)..records = [_report('own', now)];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await service.events.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityMapPage(
              tileProvider: _Tiles(),
              reportService: service,
              reporterId: 'alice',
              now: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('browse-map-without-location')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('danger-flag-own')));
      await tester.pumpAndSettle();
      expect(find.textContaining('15 m circle'), findsOneWidget);
      await tester.tap(find.byKey(const Key('remove-report-own')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-remove-report-own')));
      await _settle(tester);
      expect(service.removals, 1);
      expect(find.byKey(const Key('danger-flag-own')), findsNothing);
      expect(
        tester.widget<CircleLayer>(find.byType(CircleLayer)).circles,
        isEmpty,
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'other reporters have no remove action and see withdrawn flags disappear live',
    (tester) async {
      final now = DateTime.utc(2026, 10, 28);
      final service = _Reports(() => now)
        ..records = [_report('bobs', now, owner: 'bob')];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await service.events.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityMapPage(
              tileProvider: _Tiles(),
              reportService: service,
              reporterId: 'alice',
              now: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('browse-map-without-location')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('danger-flag-bobs')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('remove-report-bobs')), findsNothing);
      expect(find.text('No additional details provided.'), findsOneWidget);
      expect(find.byKey(const Key('report-created-at')), findsOneWidget);
      expect(find.byKey(const Key('report-expires-at')), findsOneWidget);
      expect(find.byKey(const Key('report-confirmed-at')), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await service.removeReport(reportId: 'bobs', reporterId: 'bob');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('danger-flag-bobs')), findsNothing);
    },
  );

  testWidgets(
    'another user can read full flag details and exact report/extension/expiry times',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.utc(2026, 10, 28, 14, 45, 23);
      final report = DangerReport(
        id: 'bobs-details',
        reporterId: 'bob',
        type: IncidentType.fight,
        location: const LatLng(20, 0),
        details:
            'A fight near the crossing.\nUse the other side of the street.',
        createdAt: now.subtract(const Duration(hours: 3)),
        confirmedAt: now.subtract(const Duration(minutes: 5)),
        extensionCount: 2,
      );
      final service = _Reports(() => now)..records = [report];
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await service.events.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityMapPage(
              tileProvider: _Tiles(),
              reportService: service,
              reporterId: 'alice',
              now: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('browse-map-without-location')));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('danger-flag-bobs-details')));
      await tester.pumpAndSettle();
      expect(find.text('Reported: Fight'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('report-description'))).data,
        report.details,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('report-created-at'))).data,
        'Reported at: ${reportTime(report.createdAt, includeSeconds: true)}',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('report-confirmed-at'))).data,
        'Last confirmed at: ${reportTime(report.confirmedAt, includeSeconds: true)}',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('report-expires-at'))).data,
        'Expires: ${reportTime(report.expiresAt, includeSeconds: true)}',
      );
      expect(find.text('Extensions: 2'), findsOneWidget);
      expect(
        find.text('Times are shown in your device’s local time.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('remove-report-bobs-details')), findsNothing);
      expect(find.byKey(const Key('extend-report-bobs-details')), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed removals retain the flag and allow retry', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 10, 28);
    final service = _Reports(() => now)
      ..records = [_report('own', now)]
      ..removalError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await service.events.close();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: ReportHistoryPage(
          service: service,
          reporterId: 'alice',
          now: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('remove-report-own')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-remove-report-own')));
    await tester.pumpAndSettle();
    expect(find.textContaining('cannot connect'), findsOneWidget);
    expect(service.records.single.isRemoved, isFalse);
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('remove-report-own')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'opening history pauses foreground GPS until returning to the map',
    (tester) async {
      final now = DateTime.utc(2026, 10, 28);
      final service = _Reports(() => now);
      final location = _LiveLocation();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await service.events.close();
        await location.positions.close();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityMapPage(
              tileProvider: _Tiles(),
              reportService: service,
              reporterId: 'alice',
              locationService: location,
              now: () => now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('allow-map-location')));
      await _settle(tester);
      expect(location.positions.hasListener, isTrue);
      await tester.tap(find.byTooltip('My reports'));
      await tester.pumpAndSettle();
      expect(location.positions.hasListener, isFalse);
      expect(find.text('My reports'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await _settle(tester);
      expect(location.positions.hasListener, isTrue);
    },
  );
}
