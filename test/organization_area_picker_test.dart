import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/organizations/organization_area_picker.dart';
import 'package:myapp/organizations/organization_service.dart';

class _Tiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _Organizations extends Fake implements OrganizationService {
  LatLng? center;
  double? radius;
  String? unit;
  @override
  Future<void> setArea({
    required String organizationId,
    required LatLng center,
    required double radiusMeters,
  }) async {
    unit = organizationId;
    this.center = center;
    radius = radiusMeters;
  }
}

void main() {
  testWidgets('manager chooses a map center and radius, then saves the area', (
    tester,
  ) async {
    final service = _Organizations();
    await tester.pumpWidget(
      MaterialApp(
        home: OrganizationAreaPicker(
          organization: const Organization(id: 'school', name: 'School'),
          service: service,
          tileProvider: _Tiles(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('save-organization-area')))
          .onPressed,
      isNull,
    );
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    map.mapController!.move(const LatLng(34, -118), 15);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(FlutterMap));
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pumpAndSettle();
    tester
        .widget<Slider>(find.byKey(const Key('organization-area-radius')))
        .onChanged!(1000);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save-organization-area')));
    await tester.tap(find.byKey(const Key('save-organization-area')));
    await tester.pumpAndSettle();
    expect(service.unit, 'school');
    expect(service.radius, 1000);
    expect(service.center!.latitude, closeTo(34, 0.002));
    expect(service.center!.longitude, closeTo(-118, 0.002));
    expect(tester.takeException(), isNull);
  });

  testWidgets('regular member can view the zone without editing or saving it', (
    tester,
  ) async {
    final service = _Organizations();
    await tester.pumpWidget(
      MaterialApp(
        home: OrganizationAreaPicker(
          organization: const Organization(
            id: 'school',
            name: 'School',
            center: LatLng(34, -118),
            radiusMeters: 500,
          ),
          service: service,
          canEdit: false,
          tileProvider: _Tiles(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('save-organization-area')), findsNothing);
    expect(find.byType(Slider), findsNothing);
    final circles = tester
        .widget<CircleLayer>(find.byType(CircleLayer))
        .circles;
    expect(circles.map((circle) => circle.radius).toSet(), {500, 600});
    expect(service.unit, isNull);
    expect(tester.takeException(), isNull);
  });
}
