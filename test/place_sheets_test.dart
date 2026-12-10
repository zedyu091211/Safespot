import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/organizations/map_places.dart';
import 'package:myapp/organizations/organization_service.dart';
import 'package:myapp/organizations/place_sheets.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/reports/danger_report_service.dart';

const campus = Organization(
  id: 'place-campus',
  name: 'North College',
  category: 'Education',
  center: LatLng(0, 0),
  radiusMeters: 250,
);
const cafe = Organization(
  id: 'place-cafe',
  name: 'Side Street Cafe',
  category: 'Food and drink',
  center: LatLng(0, .001),
  radiusMeters: 50,
);

class _Places extends Fake implements MapPlaces {
  @override
  Future<List<Organization>> around(LatLng center) async => [campus, cafe];
}

class _Directory extends Fake implements OrganizationService {
  final changes = StreamController<String?>.broadcast();
  Organization? saved;
  @override
  Stream<String?> watchSelection(String userId) async* {
    yield null;
    yield* changes.stream;
  }

  @override
  Future<void> selectOrganization({
    required String userId,
    required String? organizationId,
    Organization? mapPlace,
  }) async {
    saved = mapPlace;
    changes.add(organizationId);
  }
}

class _Reports extends Fake implements DangerReportService {
  @override
  Stream<List<DangerReport>> watchArea(
    ReportArea area, {
    Duration window = DangerReport.lifetime,
  }) {
    expect(window, const Duration(hours: 24));
    final time = DateTime.now().subtract(const Duration(hours: 2));
    return Stream.value([
      for (final (id, lat) in [('At the library', 0.0), ('Another town', 2.0)])
        DangerReport(
          id: id,
          reporterId: 'viewer',
          type: IncidentType.fire,
          location: LatLng(lat, 0),
          details: id,
          createdAt: time,
          confirmedAt: time,
        ),
    ]);
  }
}

void main() {
  testWidgets('filter nearby places by category and name', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaceDirectorySheet(
            center: campus.center,
            places: _Places(),
            directory: Stream.value([]),
            onLoaded: (rows) => expect(rows.length, 2),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(cafe.name), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'Education'));
    await tester.pumpAndSettle();
    expect(find.text(cafe.name), findsNothing);
    expect(find.text(campus.name), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pump();
    expect(find.text('No matching places in this area.'), findsOneWidget);
  });
  testWidgets(
    'a regular user can follow a mapped place, see nearby expired reports, and leave',
    (tester) async {
      final service = _Directory();
      addTearDown(service.changes.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlaceReportsSheet(
              place: campus,
              reports: _Reports(),
              organizations: service,
              userId: 'viewer',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('At the library'), findsOneWidget);
      expect(find.textContaining('Expired'), findsOneWidget);
      expect(find.textContaining('Another town'), findsNothing);
      await tester.tap(find.text('Choose this organization'));
      await tester.pumpAndSettle();
      expect(service.saved, campus);
      await tester.tap(find.text('Leave this organization'));
      await tester.pumpAndSettle();
      expect(service.saved, isNull);
    },
  );
}
