import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/map/map_location_service.dart';

class _DeviceLocation extends GeolocatorPlatform {
  bool servicesEnabled = true;
  LocationPermission permission = LocationPermission.denied;
  LocationPermission requestedPermission = LocationPermission.whileInUse;
  int serviceChecks = 0;
  int permissionChecks = 0;
  int permissionRequests = 0;
  int positionRequests = 0;
  int streamRequests = 0;
  LocationSettings? lastSettings;
  LocationSettings? lastStreamSettings;
  Object? positionError;
  Object? streamError;
  Object? permissionError;
  Future<LocationPermission> Function()? permissionResponse;
  Stream<Position> positionStream = const Stream.empty();
  double latitude = 51.5;
  double longitude = -0.12;

  @override
  Future<bool> isLocationServiceEnabled() async {
    serviceChecks++;
    return servicesEnabled;
  }

  @override
  Future<LocationPermission> checkPermission() async {
    permissionChecks++;
    if (permissionError != null) throw permissionError!;
    if (permissionResponse != null) return permissionResponse!();
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    permissionRequests++;
    permission = requestedPermission;
    return permission;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    positionRequests++;
    lastSettings = locationSettings;
    if (positionError != null) throw positionError!;
    return _position(latitude, longitude);
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    streamRequests++;
    lastStreamSettings = locationSettings;
    if (streamError != null) throw streamError!;
    return positionStream;
  }
}

Position _position(double latitude, double longitude) => Position(
  latitude: latitude,
  longitude: longitude,
  timestamp: DateTime(2026, 10, 21),
  accuracy: 100,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Matcher _failure(MapLocationFailure failure) => isA<MapLocationException>()
    .having((error) => error.failure, 'failure', failure);

Matcher _fails(MapLocationFailure failure) => throwsA(_failure(failure));

void main() {
  test(
    'native permission grants produce a single bounded position lookup',
    () async {
      final platform = _DeviceLocation();
      final service = DeviceMapLocationService(
        platform: platform,
        isWeb: false,
      );
      expect(await service.currentLocation(), const LatLng(51.5, -0.12));
      expect(platform.permissionRequests, 1);
      expect(platform.positionRequests, 1);
      expect(platform.lastSettings!.accuracy, LocationAccuracy.high);
      expect(platform.lastSettings!.timeLimit, const Duration(seconds: 15));
    },
  );

  test('denying permission never reads the device position', () async {
    final platform = _DeviceLocation()
      ..requestedPermission = LocationPermission.denied;
    await expectLater(
      DeviceMapLocationService(platform: platform).currentLocation(),
      _fails(MapLocationFailure.denied),
    );
    expect(platform.positionRequests, 0);
  });

  test('permanently blocked permission is not requested again', () async {
    final platform = _DeviceLocation()
      ..permission = LocationPermission.deniedForever;
    await expectLater(
      DeviceMapLocationService(platform: platform).currentLocation(),
      _fails(MapLocationFailure.blocked),
    );
    expect(platform.permissionRequests, 0);
    expect(platform.positionRequests, 0);
  });

  test('already granted permission is reused', () async {
    final platform = _DeviceLocation()
      ..permission = LocationPermission.whileInUse;
    await DeviceMapLocationService(platform: platform).currentLocation();
    expect(platform.permissionRequests, 0);
    expect(platform.positionRequests, 1);
  });

  test('disabled location services never prompt or read position', () async {
    final platform = _DeviceLocation()..servicesEnabled = false;
    await expectLater(
      DeviceMapLocationService(platform: platform).currentLocation(),
      _fails(MapLocationFailure.disabled),
    );
    expect(platform.permissionRequests, 0);
    expect(platform.positionRequests, 0);
  });

  test(
    'browsers request permission as part of a single timed position call',
    () async {
      final platform = _DeviceLocation();
      await DeviceMapLocationService(
        platform: platform,
        isWeb: true,
      ).currentLocation();
      expect(platform.permissionRequests, 0);
      expect(platform.positionRequests, 1);
      expect(platform.lastSettings!.timeLimit, const Duration(seconds: 15));
    },
  );

  test('browser permission denial is handled without an unbounded permission lookup', () async {
    final platform = _DeviceLocation()
      ..positionError = PermissionDeniedException('Denied');
    await expectLater(
      DeviceMapLocationService(
        platform: platform,
        isWeb: true,
      ).currentLocation(),
      _fails(MapLocationFailure.denied),
    );
    expect(platform.permissionRequests, 0);
  });

  test('lookup timeout becomes a recoverable location failure', () async {
    final platform = _DeviceLocation()
      ..positionError = TimeoutException('No fix');
    await expectLater(
      DeviceMapLocationService(platform: platform).currentLocation(),
      _fails(MapLocationFailure.timedOut),
    );
  });

  test('invalid device coordinates are rejected', () async {
    final platform = _DeviceLocation()..latitude = double.nan;
    await expectLater(
      DeviceMapLocationService(platform: platform).currentLocation(),
      _fails(MapLocationFailure.unavailable),
    );
  });

  group('foreground location updates', () {
    test('starts only on listen and emits multiple validated fixes', () async {
      final listening = Completer<void>();
      final positions = StreamController<Position>(
        onListen: listening.complete,
      );
      addTearDown(positions.close);
      final platform = _DeviceLocation()
        ..permission = LocationPermission.whileInUse
        ..positionStream = positions.stream;
      final service = DeviceMapLocationService(platform: platform);
      expect(service, isA<LiveMapLocationService>());

      final updates = service.watchLocation();
      await Future<void>.value();
      expect(platform.serviceChecks, 0);
      expect(platform.permissionChecks, 0);
      expect(platform.streamRequests, 0);

      final received = expectLater(
        updates,
        emitsInOrder([
          const LatLng(51.5, -0.12),
          const LatLng(51.501, -0.121),
          const LatLng(90, 180),
          const LatLng(-90, -180),
          emitsDone,
        ]),
      );
      await listening.future;
      expect(platform.streamRequests, 1);
      expect(platform.lastStreamSettings.runtimeType, LocationSettings);
      expect(platform.lastStreamSettings!.accuracy, LocationAccuracy.high);
      expect(platform.lastStreamSettings!.distanceFilter, 5);
      expect(platform.lastStreamSettings!.timeLimit, isNull);

      positions.add(_position(51.5, -0.12));
      positions.add(_position(51.501, -0.121));
      positions.add(_position(90, 180));
      positions.add(_position(-90, -180));
      await positions.close();
      await received;
      expect(platform.permissionRequests, 0);
      expect(platform.positionRequests, 0);
    });

    test('reuses the explicit currentLocation permission flow', () async {
      final platform = _DeviceLocation()
        ..positionStream = Stream.value(_position(51.501, -0.121));
      final service = DeviceMapLocationService(
        platform: platform,
        isWeb: false,
      );

      await service.currentLocation();
      expect(platform.permissionRequests, 1);
      await expectLater(
        service.watchLocation(),
        emitsInOrder([const LatLng(51.501, -0.121), emitsDone]),
      );
      expect(platform.permissionRequests, 1);
      expect(platform.positionRequests, 1);
      expect(platform.streamRequests, 1);
    });

    for (final isWeb in [false, true]) {
      for (final permission in [
        LocationPermission.whileInUse,
        LocationPermission.always,
      ]) {
        test('reuses $permission without prompting (web: $isWeb)', () async {
          final platform = _DeviceLocation()
            ..permission = permission
            ..positionStream = Stream.value(_position(51.5, -0.12));
          await expectLater(
            DeviceMapLocationService(
              platform: platform,
              isWeb: isWeb,
            ).watchLocation(),
            emitsInOrder([const LatLng(51.5, -0.12), emitsDone]),
          );
          expect(platform.permissionRequests, 0);
          expect(platform.positionRequests, 0);
          expect(platform.streamRequests, 1);
        });
      }

      for (final permission in [
        LocationPermission.denied,
        LocationPermission.deniedForever,
        LocationPermission.unableToDetermine,
      ]) {
        test('rejects $permission without prompting (web: $isWeb)', () async {
          final platform = _DeviceLocation()..permission = permission;
          await expectLater(
            DeviceMapLocationService(
              platform: platform,
              isWeb: isWeb,
            ).watchLocation(),
            emitsInOrder([
              emitsError(
                _failure(
                  permission == LocationPermission.deniedForever
                      ? MapLocationFailure.blocked
                      : MapLocationFailure.denied,
                ),
              ),
              emitsDone,
            ]),
          );
          expect(platform.permissionRequests, 0);
          expect(platform.positionRequests, 0);
          expect(platform.streamRequests, 0);
        });
      }
    }

    test('disabled services never prompt or start updates', () async {
      final platform = _DeviceLocation()
        ..permission = LocationPermission.whileInUse
        ..servicesEnabled = false;
      await expectLater(
        DeviceMapLocationService(platform: platform).watchLocation(),
        emitsInOrder([
          emitsError(_failure(MapLocationFailure.disabled)),
          emitsDone,
        ]),
      );
      expect(platform.permissionRequests, 0);
      expect(platform.positionRequests, 0);
      expect(platform.streamRequests, 0);
    });

    test('permission check errors are typed and never prompt', () async {
      final platform = _DeviceLocation()
        ..permissionError = TimeoutException('Permission check timed out');
      await expectLater(
        DeviceMapLocationService(platform: platform).watchLocation(),
        emitsInOrder([
          emitsError(_failure(MapLocationFailure.timedOut)),
          emitsDone,
        ]),
      );
      expect(platform.permissionRequests, 0);
      expect(platform.positionRequests, 0);
      expect(platform.streamRequests, 0);
    });

    final invalidCoordinates = <String, (double, double)>{
      'NaN latitude': (double.nan, 0),
      'NaN longitude': (0, double.nan),
      'infinite latitude': (double.infinity, 0),
      'infinite longitude': (0, double.negativeInfinity),
      'latitude above 90': (90.001, 0),
      'latitude below -90': (-90.001, 0),
      'longitude above 180': (0, 180.001),
      'longitude below -180': (0, -180.001),
    };
    for (final invalid in invalidCoordinates.entries) {
      test('rejects ${invalid.key} and can receive the next fix', () async {
        final platform = _DeviceLocation()
          ..permission = LocationPermission.whileInUse
          ..positionStream = Stream.fromIterable([
            _position(invalid.value.$1, invalid.value.$2),
            _position(51.5, -0.12),
          ]);
        await expectLater(
          DeviceMapLocationService(platform: platform).watchLocation(),
          emitsInOrder([
            emitsError(_failure(MapLocationFailure.unavailable)),
            const LatLng(51.5, -0.12),
            emitsDone,
          ]),
        );
      });
    }

    final errors = <Object, MapLocationFailure>{
      PermissionDeniedException('Denied'): MapLocationFailure.denied,
      LocationServiceDisabledException(): MapLocationFailure.disabled,
      TimeoutException('No fix'): MapLocationFailure.timedOut,
      StateError('Position unavailable'): MapLocationFailure.unavailable,
      const MapLocationException(MapLocationFailure.blocked):
          MapLocationFailure.blocked,
    };
    for (final entry in errors.entries) {
      test(
        'maps synchronous ${entry.key.runtimeType} to ${entry.value}',
        () async {
          final platform = _DeviceLocation()
            ..permission = LocationPermission.whileInUse
            ..streamError = entry.key;
          await expectLater(
            DeviceMapLocationService(platform: platform).watchLocation(),
            emitsInOrder([emitsError(_failure(entry.value)), emitsDone]),
          );
          expect(platform.permissionRequests, 0);
          expect(platform.positionRequests, 0);
        },
      );

      test(
        'maps streamed ${entry.key.runtimeType} to ${entry.value}',
        () async {
          final platform = _DeviceLocation()
            ..permission = LocationPermission.whileInUse
            ..positionStream = Stream<Position>.multi((controller) {
              controller.add(_position(51.5, -0.12));
              controller.addError(entry.key);
              controller.add(_position(51.501, -0.121));
              controller.close();
            });
          await expectLater(
            DeviceMapLocationService(platform: platform).watchLocation(),
            emitsInOrder([
              const LatLng(51.5, -0.12),
              emitsError(_failure(entry.value)),
              const LatLng(51.501, -0.121),
              emitsDone,
            ]),
          );
          expect(platform.permissionRequests, 0);
          expect(platform.positionRequests, 0);
        },
      );
    }

    test('cancel during permission check never activates the stream', () async {
      final checkingPermission = Completer<void>();
      final permission = Completer<LocationPermission>();
      var streamListeners = 0;
      final positions = StreamController<Position>.broadcast(
        onListen: () => streamListeners++,
      );
      addTearDown(positions.close);
      final platform = _DeviceLocation()
        ..permissionResponse = () {
          checkingPermission.complete();
          return permission.future;
        }
        ..positionStream = positions.stream;
      final subscription = DeviceMapLocationService(platform: platform)
          .watchLocation()
          .listen((_) => fail('Received a fix after cancellation'));
      await checkingPermission.future;

      final cancellation = subscription.cancel();
      permission.complete(LocationPermission.whileInUse);
      await cancellation;
      expect(streamListeners, 0);
      expect(positions.hasListener, isFalse);
      expect(platform.permissionRequests, 0);
    });

    test(
      'cancel awaits platform cancellation and stops further fixes',
      () async {
        final listening = Completer<void>();
        final cancelStarted = Completer<void>();
        final cancelFinished = Completer<void>();
        final positions = StreamController<Position>(
          onListen: listening.complete,
          onCancel: () {
            cancelStarted.complete();
            return cancelFinished.future;
          },
        );
        addTearDown(positions.close);
        final platform = _DeviceLocation()
          ..permission = LocationPermission.whileInUse
          ..positionStream = positions.stream;
        final firstFix = Completer<void>();
        final received = <LatLng>[];
        final subscription = DeviceMapLocationService(platform: platform)
            .watchLocation()
            .listen((position) {
              received.add(position);
              firstFix.complete();
            });
        await listening.future;
        positions.add(_position(51.5, -0.12));
        await firstFix.future;

        var canceled = false;
        final cancellation = subscription.cancel().then((_) => canceled = true);
        await cancelStarted.future;
        expect(positions.hasListener, isFalse);
        expect(canceled, isFalse);
        cancelFinished.complete();
        await cancellation;
        expect(canceled, isTrue);

        positions.add(_position(51.501, -0.121));
        await positions.close();
        expect(received, [const LatLng(51.5, -0.12)]);
        expect(platform.permissionRequests, 0);
      },
    );
  });
}
