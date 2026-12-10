import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/organizations/map_places.dart';
import 'package:myapp/organizations/organization_service.dart';
import 'package:myapp/reports/danger_report.dart';

void main() {
  test('place areas use their category and include intersecting flags', () {
    expect(placeCategory('college', 'university'), 'Education');
    expect(placeCategory('office', 'government'), 'Government');
    expect(placeCategory('food', 'cafe'), 'Food and drink');
    expect(placeCategory('unlisted', 'unlisted'), 'Other places');
    const site = Organization(
      id: 'site',
      name: 'Cafe',
      center: LatLng(0, 0),
      radiusMeters: 50,
    );
    final now = DateTime.now();
    DangerReport at(double meters, double radius) => DangerReport(
      id: 'report',
      reporterId: 'reporter',
      type: IncidentType.fire,
      location: const Distance(
        roundResult: false,
        calculator: Haversine(),
      ).offset(site.center!, meters, 0),
      radiusMeters: radius,
      createdAt: now,
      confirmedAt: now,
    );
    expect(site.containsReport(at(225, 80)), isTrue);
    expect(site.containsReport(at(225, 15)), isFalse);
    expect(at(225, 80).surveyDistanceMeters, 95);
    expect(
      DangerReport.fromMap('report', at(225, 80).toMap()).radiusMeters,
      80,
    );
  });
  test('public place directory returns named venues around San Francisco City Hall', () async {
    final source = MapPlaces();
    addTearDown(source.close);
    const center = LatLng(37.7793, -122.4193);
    final results = await source.around(center);
    expect(results.map((p) => p.id).toSet().length, results.length);
    expect(
      results.where((p) => p.name.toLowerCase().contains('city hall')),
      isNotEmpty,
    );
    expect(
      results.map((p) => p.category).toSet(),
      containsAll(['Education', 'Government', 'Food and drink']),
    );
    expect(
      results.every(
        (p) =>
            p.isMapPlace &&
            p.hasArea &&
            const Distance()(p.center!, center) <= 2000,
      ),
      isTrue,
    );
    expect(
      (await source.around(center)).map((p) => p.id),
      results.map((p) => p.id),
    );
  }, skip: !const bool.fromEnvironment('LIVE_PLACES'));
}
