import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/map/community_map_page.dart';
import 'package:myapp/map/map_location_service.dart';
import 'package:myapp/notifications/notification_screens.dart';
import 'package:myapp/notifications/notification_service.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/reports/danger_report_service.dart';
import 'package:myapp/reports/report_details_dialog.dart';

import 'widget_test.dart' show FakeNotificationService;

class _Tiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _Location implements MapLocationService {
  @override
  Future<LatLng> currentLocation() async => const LatLng(20, 0);
}

class _User extends Fake implements User {
  @override
  String get uid => 'viewer';
}

class _Reports extends Fake implements DangerReportService {
  _Reports()
    : report = DangerReport(
        id: 'event',
        reporterId: 'owner',
        type: IncidentType.fire,
        location: const LatLng(20, 0),
        details: 'Smoke beside the library',
        createdAt: DateTime.now().toUtc(),
        confirmedAt: DateTime.now().toUtc(),
        presentVotes: 3,
        absentVotes: 6,
      );
  DangerReport report;
  final changes = StreamController<DangerReport>.broadcast();
  final answers = StreamController<Map<String, dynamic>?>.broadcast();
  Map<String, dynamic>? answer;
  int writes = 0;
  LatLng? checkedLocation;
  @override
  Stream<DangerReport?> watchReport(String id) async* {
    yield report;
    yield* changes.stream;
  }

  @override
  Stream<List<DangerReport>> watchArea(
    ReportArea area, {
    Duration window = DangerReport.lifetime,
  }) async* {
    yield [report];
    yield* changes.stream.map((value) => [value]);
  }

  @override
  Stream<Map<String, dynamic>?> watchMyVote(
    String reportId,
    String userId,
  ) async* {
    yield answer;
    yield* answers.stream;
  }

  @override
  Future<void> answerSurvey({
    required String reportId,
    required String userId,
    required bool isPresent,
    required LatLng location,
  }) async {
    writes++;
    checkedLocation = location;
    answer = {'round': report.extensionCount};
    answers.add(answer);
    report = DangerReport.fromMap(report.id, {
      ...report.toMap(),
      'presentVotes': report.presentVotes + (isPresent ? 1 : 0),
      'absentVotes': report.absentVotes + (isPresent ? 0 : 1),
    });
    changes.add(report);
  }
}

class _Notifications extends FakeNotificationService {
  @override
  Stream<List<InboxNotification>> watchInbox(String userId) => Stream.value([
    InboxNotification(
      id: 'nearby:event:0',
      title: 'Danger reported near you',
      body: 'Original alert snapshot',
      senderEmail: 'SafeSpot',
      createdAt: DateTime.now(),
      readAt: null,
      reportId: 'event',
      incidentType: 'fire',
      location: const LatLng(20, 0),
      isNearbyReport: true,
    ),
  ]);
}

void main() {
  late _Reports reports;
  setUp(() => reports = _Reports());
  tearDown(() async {
    await reports.changes.close();
    await reports.answers.close();
  });

  testWidgets(
    'nearby survey updates the total and possible-incorrect label, then prevents another answer',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ReportDetailsDialog(
            service: reports,
            reportId: 'event',
            viewerId: 'viewer',
            locate: _Location().currentLocation,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Possibly incorrect report'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('survey-no')));
      await tester.tap(find.byKey(const Key('survey-no')));
      await tester.pumpAndSettle();
      expect(reports.writes, 1);
      expect(reports.checkedLocation, const LatLng(20, 0));
      expect(find.text('Yes: 3 · No: 7'), findsOneWidget);
      expect(find.text('Possibly incorrect report'), findsOneWidget);
      expect(find.byKey(const Key('survey-no')), findsNothing);
      expect(
        find.text('You have answered for this reporting period.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('reporter cannot answer their own survey', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ReportDetailsDialog(
          service: reports,
          reportId: 'event',
          viewerId: 'owner',
          locate: _Location().currentLocation,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('survey-no')), findsNothing);
    expect(find.byKey(const Key('survey-yes')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'an open survey disables answers when its reporting period expires',
    (tester) async {
      var now = reports.report.confirmedAt;
      await tester.pumpWidget(
        MaterialApp(
          home: ReportDetailsDialog(
            service: reports,
            reportId: 'event',
            viewerId: 'viewer',
            locate: _Location().currentLocation,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('survey-no')), findsOneWidget);
      now = reports.report.expiresAt;
      await tester.pump(const Duration(hours: 1, seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('survey-no')), findsNothing);
      expect(find.text('Expired'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'map draws a moving 15 m personal circle and fades a disputed flag',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityMapPage(
              reportService: reports,
              reporterId: 'viewer',
              tileProvider: _Tiles(),
              locationService: _Location(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('allow-map-location')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final circles = tester
          .widgetList<CircleLayer>(find.byType(CircleLayer))
          .expand((layer) => layer.circles);
      final personal = circles.singleWhere(
        (circle) => circle.key == const Key('personal-safety-area'),
      );
      expect(personal.radius, 15);
      expect(personal.point, const LatLng(20, 0));
      reports.report = DangerReport.fromMap('event', {
        ...reports.report.toMap(),
        'absentVotes': 7,
      });
      reports.changes.add(reports.report);
      await tester.pumpAndSettle();
      final flag = tester.widget<IconButton>(
        find.byKey(const Key('danger-flag-event')),
      );
      expect(flag.tooltip, 'Possibly incorrect report');
      expect(
        flag.style!.foregroundColor!.resolve({}),
        Colors.grey.withValues(alpha: 0.5),
      );
      await tester.tap(find.byKey(const Key('danger-flag-event')));
      await tester.pumpAndSettle();
      expect(find.text('Possibly incorrect report'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'nearby notification opens current event information and links to its map location',
    (tester) async {
      InboxNotification? target;
      await tester.pumpWidget(
        MaterialApp(
          home: InboxScreen(
            notificationService: _Notifications(),
            user: _User(),
            reportServiceBuilder: () => reports,
            locate: _Location().currentLocation,
            onShowReport: (notification) => target = notification,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();
      expect(find.text('Smoke beside the library'), findsOneWidget);
      expect(find.byKey(const Key('report-created-at')), findsOneWidget);
      expect(find.byKey(const Key('report-expires-at')), findsOneWidget);
      await tester.tap(find.text('View report on map'));
      await tester.pumpAndSettle();
      expect(target!.reportId, 'event');
      expect(target!.location, const LatLng(20, 0));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'notification map target opens details even when the flag has expired',
    (tester) async {
      reports.report = DangerReport(
        id: 'event',
        reporterId: 'owner',
        type: IncidentType.fire,
        location: const LatLng(20, 0),
        details: 'Expired event information',
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        confirmedAt: DateTime.now().subtract(const Duration(hours: 2)),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommunityMapPage(
              reportService: reports,
              reporterId: 'viewer',
              tileProvider: _Tiles(),
              locationService: _Location(),
              focusLocation: const LatLng(20, 0),
              focusReportId: 'event',
              focusRequest: 1,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Expired event information'), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);
      expect(find.byKey(const Key('survey-no')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
