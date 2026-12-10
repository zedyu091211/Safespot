import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:myapp/main.dart';
import 'package:myapp/map/community_map_page.dart';
import 'package:myapp/map/map_location_service.dart';

import 'widget_test.dart' show FakeAuthService, FakeNotificationService;

class _MapTestUser extends Fake implements User {
  @override
  String get uid => 'map-test-user';

  @override
  String get email => 'map@example.com';

  @override
  String get displayName => 'Map test user';
}

class _MemoryTileProvider extends TileProvider {
  int requests = 0;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    requests++;
    return MemoryImage(TileProvider.transparentImage);
  }
}

class _LocationService implements MapLocationService {
  int requests = 0;
  Future<LatLng> Function()? response;

  @override
  Future<LatLng> currentLocation() async {
    requests++;
    return await response?.call() ?? const LatLng(51.5, -0.12);
  }
}

Widget _mapWithLocation(_LocationService location) => MaterialApp(
  home: Scaffold(
    body: CommunityMapPage(
      tileProvider: _MemoryTileProvider(),
      locationService: location,
    ),
  ),
);

MapController _controller(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;

void main() {
  testWidgets('second tab opens the map and preserves its view across pages', (
    tester,
  ) async {
    final provider = _MemoryTileProvider();
    final location = _LocationService();
    await tester.pumpWidget(
      MaterialApp(
        home: SafeSpotHomeScreen(
          authService: FakeAuthService(),
          notificationService: FakeNotificationService(),
          user: _MapTestUser(),
          isAdmin: false,
          mapPage: CommunityMapPage(
            tileProvider: provider,
            locationService: location,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FlutterMap), findsNothing);
    expect(provider.requests, 0);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Map'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Community map'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(provider.requests, greaterThan(0));
    expect(find.widgetWithText(AppBar, 'Map'), findsOneWidget);
    expect(find.text('Show the map around you?'), findsOneWidget);
    expect(location.requests, 0);
    await tester.tap(find.byKey(const Key('browse-map-without-location')));
    await tester.pumpAndSettle();

    final mapController = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    final zoom = mapController.camera.zoom;
    expect(zoom, greaterThan(2));

    await tester.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Profile'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('map@example.com'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Profile'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Home'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Help keep your community safe'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Map'),
      ),
    );
    await tester.pumpAndSettle();
    final retainedController = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    expect(retainedController, same(mapController));
    expect(retainedController.camera.zoom, zoom);
    expect(find.text('Show the map around you?'), findsNothing);
    expect(location.requests, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('map supports dragging, zoom controls and resetting the view', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommunityMapPage(tileProvider: _MemoryTileProvider()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    final initialCenter = controller.camera.center;
    final initialZoom = controller.camera.zoom;

    // Zoom out at the minimum must stay within the configured map bounds.
    await tester.tap(find.byTooltip('Zoom out'));
    await tester.pumpAndSettle();
    expect(controller.camera.zoom, initialZoom);

    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    expect(controller.camera.zoom, initialZoom + 1);

    await tester.drag(find.byType(FlutterMap), const Offset(100, 40));
    await tester.pumpAndSettle();
    expect(controller.camera.center, isNot(initialCenter));

    await tester.tap(find.byTooltip('Reset map view'));
    await tester.pumpAndSettle();
    expect(controller.camera.center, initialCenter);
    expect(controller.camera.zoom, initialZoom);
    expect(find.text('OpenStreetMap contributors'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'location is optional and is not requested when choosing manual browsing',
    (tester) async {
      final location = _LocationService();
      await tester.pumpWidget(_mapWithLocation(location));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('map-location-choice')), findsOneWidget);
      expect(location.requests, 0);
      await tester.tap(find.byKey(const Key('browse-map-without-location')));
      await tester.pumpAndSettle();
      expect(location.requests, 0);
      expect(find.byKey(const Key('user-location-marker')), findsNothing);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expect(_controller(tester).camera.zoom, 3);
      expect(find.byTooltip('Use my location'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'allowing location centers nearby and offers recenter and hide controls',
    (tester) async {
      final location = _LocationService();
      await tester.pumpWidget(_mapWithLocation(location));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('allow-map-location')));
      await tester.pumpAndSettle();
      expect(location.requests, 1);
      expect(_controller(tester).camera.center, const LatLng(51.5, -0.12));
      expect(_controller(tester).camera.zoom, 13);
      expect(find.byKey(const Key('user-location-marker')), findsOneWidget);
      expect(find.byKey(const Key('map-location-choice')), findsNothing);

      await tester.drag(find.byType(FlutterMap), const Offset(90, 30));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Center on my location'));
      await tester.pumpAndSettle();
      expect(_controller(tester).camera.center, const LatLng(51.5, -0.12));
      expect(location.requests, 1);
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Reset map view'));
      await tester.pumpAndSettle();
      expect(_controller(tester).camera.zoom, 13);

      await tester.tap(find.byTooltip('Hide my location'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('user-location-marker')), findsNothing);
      expect(find.byTooltip('Use my location'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'permission denial leaves manual browsing and a later retry available',
    (tester) async {
      final location = _LocationService();
      location.response = () async =>
          throw const MapLocationException(MapLocationFailure.denied);
      await tester.pumpWidget(_mapWithLocation(location));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('allow-map-location')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Location access wasn’t allowed'),
        findsOneWidget,
      );
      expect(_controller(tester).camera.zoom, 2);
      expect(find.byKey(const Key('user-location-marker')), findsNothing);
      await tester.tap(find.byKey(const Key('browse-map-without-location')));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(FlutterMap), const Offset(90, 20));
      await tester.pumpAndSettle();
      expect(_controller(tester).camera.center, isNot(const LatLng(20, 0)));
      location.response = null;
      await tester.tap(find.byTooltip('Use my location'));
      await tester.pumpAndSettle();
      expect(_controller(tester).camera.zoom, 13);
      expect(location.requests, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('choosing manual browsing ignores a late location result', (
    tester,
  ) async {
    final pending = Completer<LatLng>();
    final location = _LocationService()..response = () => pending.future;
    await tester.pumpWidget(_mapWithLocation(location));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('allow-map-location')));
    await tester.pump();
    expect(location.requests, 1);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('allow-map-location')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const Key('browse-map-without-location')));
    await tester.pumpAndSettle();
    final manualCenter = _controller(tester).camera.center;
    pending.complete(const LatLng(51.5, -0.12));
    await tester.pumpAndSettle();
    expect(_controller(tester).camera.center, manualCenter);
    expect(find.byKey(const Key('user-location-marker')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an unanswered location request times out and supports retry', (
    tester,
  ) async {
    final pending = Completer<LatLng>();
    final location = _LocationService()..response = () => pending.future;
    await tester.pumpWidget(_mapWithLocation(location));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('allow-map-location')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 21));
    expect(
      find.textContaining('couldn’t find your location in time'),
      findsOneWidget,
    );
    expect(_controller(tester).camera.zoom, 2);
    location.response = null;
    await tester.tap(find.byKey(const Key('allow-map-location')));
    await tester.pumpAndSettle();
    expect(_controller(tester).camera.zoom, 13);
    pending.complete(const LatLng(0, 0));
    await tester.pumpAndSettle();
    expect(_controller(tester).camera.center, const LatLng(51.5, -0.12));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'leaving the map during location lookup safely ignores its result',
    (tester) async {
      final pending = Completer<LatLng>();
      final location = _LocationService()..response = () => pending.future;
      await tester.pumpWidget(_mapWithLocation(location));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('allow-map-location')));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(const LatLng(51.5, -0.12));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
