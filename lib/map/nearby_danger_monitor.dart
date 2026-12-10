import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:latlong2/latlong.dart';

import '../notifications/notification_service.dart';
import '../reports/danger_report.dart';
import '../reports/danger_report_service.dart';
import 'map_location_service.dart';

/// One foreground GPS watch, independent of the map camera and selected tab.
/// No continuous location is uploaded. Only an alert/vote stores a private check.
class NearbyDangerMonitor extends ChangeNotifier
    implements ForegroundMapLocationSession {
  NearbyDangerMonitor({
    required this.userId,
    required this.reports,
    required this.notifications,
    required this.onAlert,
    this.device = const DeviceMapLocationService(),
  });

  final String userId;
  final DangerReportService reports;
  final NotificationService notifications;
  final ValueChanged<DangerReport> onAlert;
  final MapLocationService device;
  final _positions = StreamController<LatLng>.broadcast();
  StreamSubscription<LatLng>? _gps;
  StreamSubscription<List<DangerReport>>? _query;
  Timer? _retry;
  @override
  LatLng? location;
  LatLng? _queryCenter;
  List<DangerReport> _reports = [];
  final _delivered = <String>{};
  final _inFlight = <String>{};
  @override
  bool enabled = false;
  bool _foreground = true;
  bool _disposed = false;
  int _generation = 0;
  int _consentRequest = 0;
  int _gpsGeneration = 0;
  Object? error;
  double _personalRadius = DangerReport.defaultRadiusMeters;
  double get personalRadius => _personalRadius;
  bool _changedRadius = false;
  Future<void> loadRadius() async {
    try {
      final saved = await SharedPreferencesAsync().getDouble(
        'personalRadius.$userId',
      );
      if (saved != null && !_changedRadius) setPersonalRadius(saved);
    } catch (_) {
      /* Preferences may be unavailable in private browsing. */
    }
  }

  Future<void> saveRadius(double value) async {
    _changedRadius = true;
    await SharedPreferencesAsync().setDouble('personalRadius.$userId', value);
    setPersonalRadius(value);
  }

  void setPersonalRadius(double value) {
    if (!DangerReport.validRadius(value) ||
        value == _personalRadius ||
        _disposed) {
      return;
    }
    _personalRadius = value;
    if (location != null && enabled && _foreground) {
      _queryCenter = null;
      _accept(location!);
    } else {
      notifyListeners();
    }
  }

  static const _distance = Distance(
    roundResult: false,
    calculator: Haversine(),
  );

  @override
  Future<LatLng> currentLocation() async {
    final request = ++_consentRequest;
    final point = await device.currentLocation().timeout(
      const Duration(seconds: 20),
    );
    if (_disposed || !_foreground || request != _consentRequest) {
      throw const MapLocationException(MapLocationFailure.unavailable);
    }
    enabled = true;
    _accept(point);
    _start();
    return point;
  }

  @override
  Stream<LatLng> watchLocation() => _positions.stream;

  void handleAppLifecycle(AppLifecycleState state) {
    // A permission dialog can briefly make the app inactive. Preserve that
    // explicit request, but stop GPS when the app actually leaves the screen.
    if (state == AppLifecycleState.resumed) {
      setForeground(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      setForeground(false);
    }
  }

  void setForeground(bool value) {
    _foreground = value;
    if (value) {
      if (enabled) _start();
    } else {
      _consentRequest++;
      _stop();
      location = null;
    }
  }

  void disable() {
    _consentRequest++;
    enabled = false;
    location = null;
    error = null;
    _stop();
    notifyListeners();
  }

  void _stop() {
    _gpsGeneration++;
    _generation++;
    _gps?.cancel();
    _gps = null;
    _query?.cancel();
    _query = null;
    _queryCenter = null;
    _reports = [];
    _retry?.cancel();
    _retry = null;
  }

  void _start() {
    if (_disposed || !enabled || !_foreground || _gps != null) return;
    final source = device;
    if (source is LiveMapLocationService) {
      final generation = ++_gpsGeneration;
      _gps = source.watchLocation().listen(
        (point) {
          if (generation == _gpsGeneration) _accept(point);
        },
        onError: (Object failure) {
          if (_disposed || generation != _gpsGeneration) return;
          _stop();
          location = null;
          enabled = false;
          error = failure;
          _positions.addError(failure);
          notifyListeners();
        },
      );
    }
  }

  void _accept(LatLng point) {
    if (_disposed || !_foreground || !enabled) return;
    location = point;
    _positions.add(point);
    notifyListeners();
    if (_queryCenter == null || _distance(_queryCenter!, point) > 50) {
      _query?.cancel();
      _queryCenter = point;
      final generation = ++_generation;
      // watchArea includes intersecting flag circles. Allow for the next GPS rebind.
      final area = ReportArea(
        south: point.latitude,
        north: point.latitude,
        west: point.longitude,
        east: point.longitude,
      ).paddedByMeters(personalRadius + 55);
      _query = reports
          .watchArea(area)
          .listen(
            (rows) {
              if (_disposed || generation != _generation) return;
              _reports = rows;
              error = null;
              notifyListeners();
              _check();
            },
            onError: (Object failure) {
              if (_disposed || generation != _generation) return;
              _reports = [];
              error = failure;
              notifyListeners();
            },
          );
    }
    _check();
  }

  void retry() {
    if (!enabled || location == null) return;
    _queryCenter = null;
    _accept(location!);
  }

  void _check() {
    final point = location;
    if (_disposed || !enabled || !_foreground || point == null) return;
    for (final report in _reports) {
      final key = '${report.id}:${report.extensionCount}';
      if (!report.isActive(DateTime.now().toUtc()) ||
          _delivered.contains(key) ||
          _inFlight.contains(key) ||
          _distance(point, report.location) >
              personalRadius + report.radiusMeters) {
        continue;
      }
      _inFlight.add(key);
      unawaited(_deliver(report, point, key));
    }
  }

  Future<void> _deliver(DangerReport report, LatLng point, String key) async {
    try {
      final created = await notifications
          .recordNearbyAlert(
            userId: userId,
            report: report,
            observedLocation: point,
            personalRadiusMeters: personalRadius,
          )
          .timeout(const Duration(seconds: 12));
      _delivered.add(key);
      if (!_disposed && enabled && _foreground && created) onAlert(report);
    } catch (failure) {
      if (_disposed || !enabled || !_foreground) return;
      error = failure;
      notifyListeners();
      _retry ??= Timer(const Duration(seconds: 20), () {
        _retry = null;
        retry();
      });
    } finally {
      _inFlight.remove(key);
    }
  }

  @override
  void dispose() {
    _consentRequest++;
    _disposed = true;
    _stop();
    _positions.close();
    super.dispose();
  }
}
