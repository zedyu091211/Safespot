import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

abstract class MapLocationService {
  Future<LatLng> currentLocation();
}

/// Optional foreground updates for services that support live location.
abstract class LiveMapLocationService implements MapLocationService {
  /// Starts on listen, using an existing permission grant without prompting.
  ///
  /// Call [currentLocation] through the explicit permission flow first. Cancel
  /// the subscription when the map is inactive or the app leaves the foreground.
  Stream<LatLng> watchLocation();
}

abstract class ForegroundMapLocationSession implements LiveMapLocationService {
  LatLng? get location;
  bool get enabled;
}

enum MapLocationFailure { denied, blocked, disabled, timedOut, unavailable }

class MapLocationException implements Exception {
  const MapLocationException(this.failure);

  final MapLocationFailure failure;

  String get message => switch (failure) {
    MapLocationFailure.denied =>
      'Location access wasn’t allowed. You can still browse the map.',
    MapLocationFailure.blocked => 'Location access is blocked. You can enable it in your device or browser settings, or browse without it.',
    MapLocationFailure.disabled => 'Location services are turned off. You can turn them on or browse without location.',
    MapLocationFailure.timedOut => 'We couldn’t find your location in time. Try again or browse without location.',
    MapLocationFailure.unavailable =>
      'Your location is unavailable right now. You can still browse the map.',
  };
}

class DeviceMapLocationService implements LiveMapLocationService {
  const DeviceMapLocationService({this.platform, this.isWeb = kIsWeb});

  final GeolocatorPlatform? platform;
  final bool isWeb;

  @override
  Future<LatLng> currentLocation() async {
    final platform = this.platform ?? GeolocatorPlatform.instance;
    try {
      if (!await platform.isLocationServiceEnabled().timeout(
        const Duration(seconds: 5),
      )) {
        throw const MapLocationException(MapLocationFailure.disabled);
      }
      var permission = await platform.checkPermission().timeout(
        const Duration(seconds: 5),
      );
      if (permission == LocationPermission.deniedForever) {
        throw const MapLocationException(MapLocationFailure.blocked);
      }
      // On the web, getCurrentPosition both prompts and obtains the position.
      // Avoid a separate, unbounded browser lookup just to request permission.
      if (!isWeb && permission == LocationPermission.denied) {
        permission = await platform.requestPermission();
        if (permission == LocationPermission.denied) {
          throw const MapLocationException(MapLocationFailure.denied);
        }
        if (permission == LocationPermission.deniedForever) {
          throw const MapLocationException(MapLocationFailure.blocked);
        }
      }

      final position = await platform.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return _coordinates(position);
    } catch (error) {
      throw _locationException(error);
    }
  }

  @override
  Stream<LatLng> watchLocation() async* {
    final platform = this.platform ?? GeolocatorPlatform.instance;
    try {
      if (!await platform.isLocationServiceEnabled().timeout(
        const Duration(seconds: 5),
      )) {
        throw const MapLocationException(MapLocationFailure.disabled);
      }
      final permission = await platform.checkPermission().timeout(
        const Duration(seconds: 5),
      );
      if (permission == LocationPermission.deniedForever) {
        throw const MapLocationException(MapLocationFailure.blocked);
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        // An unknown browser permission must not start a potentially prompting
        // watchPosition call either. Only a confirmed grant starts updates.
        throw const MapLocationException(MapLocationFailure.denied);
      }

      yield* platform
          .getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
            ),
          )
          .map(_coordinates)
          .handleError((Object error) {
            throw _locationException(error);
          });
    } catch (error) {
      throw _locationException(error);
    }
  }
}

LatLng _coordinates(Position position) {
  if (!position.latitude.isFinite ||
      !position.longitude.isFinite ||
      position.latitude.abs() > 90 ||
      position.longitude.abs() > 180) {
    throw const MapLocationException(MapLocationFailure.unavailable);
  }
  return LatLng(position.latitude, position.longitude);
}

MapLocationException _locationException(Object error) => switch (error) {
  MapLocationException() => error,
  PermissionDeniedException() => const MapLocationException(
    MapLocationFailure.denied,
  ),
  LocationServiceDisabledException() => const MapLocationException(
    MapLocationFailure.disabled,
  ),
  TimeoutException() => const MapLocationException(MapLocationFailure.timedOut),
  _ => const MapLocationException(MapLocationFailure.unavailable),
};
