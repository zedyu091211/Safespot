import 'dart:async';

import 'package:flutter/widgets.dart';

import '../notifications/notification_service.dart';
import '../reports/danger_report.dart';
import '../reports/danger_report_service.dart';
import 'organization_service.dart';

/// Watches the selected organization's map area, without using the user's GPS.
class OrganizationAreaMonitor extends ChangeNotifier {
  OrganizationAreaMonitor({
    required this.userId,
    required this.organizations,
    required this.reports,
    required this.notifications,
    required this.onAlert,
  });
  final String userId;
  final OrganizationService organizations;
  final DangerReportService Function() reports;
  final NotificationService notifications;
  final ValueChanged<DangerReport> onAlert;
  StreamSubscription? _selection;
  StreamSubscription? _directory;
  StreamSubscription? _area;
  Timer? _retry;
  String? _selected;
  List<Organization> _organizations = [];
  Organization? _unit;
  Organization? get selectedArea => _unit;
  int _generation = 0;
  int _sessionGeneration = 0;
  bool _foreground = true;
  bool _disposed = false;
  bool _selectionReady = false;
  final _delivered = <String>{};
  final _pending = <String>{};
  Object? error;

  void start() {
    if (_disposed || !_foreground || _selection != null) return;
    final session = ++_sessionGeneration;
    _selectionReady = false;
    _selection = organizations
        .watchSelection(userId)
        .listen(
          (id) {
            if (_disposed || session != _sessionGeneration) return;
            _selected = id;
            _selectionReady = true;
            _bindArea();
          },
          onError: (Object failure) {
            if (session == _sessionGeneration) _failed(failure);
          },
        );
    _directory = organizations
        .watchOrganizations(userId: userId)
        .listen(
          (units) {
            if (_disposed || session != _sessionGeneration) return;
            _organizations = units;
            _bindArea();
          },
          onError: (Object failure) {
            if (session == _sessionGeneration) _failed(failure);
          },
        );
  }

  void _bindArea() {
    if (_disposed || !_foreground || !_selectionReady) return;
    final next = _organizations
        .where((unit) => unit.id == _selected && unit.hasArea)
        .firstOrNull;
    if (_area != null &&
        next?.id == _unit?.id &&
        next?.center == _unit?.center &&
        next?.radiusMeters == _unit?.radiusMeters) {
      return;
    }
    _area?.cancel();
    _area = null;
    _retry?.cancel();
    _retry = null;
    final generation = ++_generation;
    _unit = next;
    error = null;
    notifyListeners();
    if (next == null) return;
    _area = reports()
        .watchArea(next.reportArea)
        .listen(
          (rows) {
            if (_disposed || !_foreground || generation != _generation) return;
            error = null;
            notifyListeners();
            for (final report in rows) {
              final key = '${next.id}:${report.id}:${report.extensionCount}';
              if (!report.isActive(DateTime.now().toUtc()) ||
                  !next.containsReport(report) ||
                  _delivered.contains(key) ||
                  _pending.contains(key)) {
                continue;
              }
              _pending.add(key);
              unawaited(_deliver(next, report, key, generation));
            }
          },
          onError: (Object failure) {
            if (generation == _generation) _failed(failure);
          },
        );
  }

  Future<void> _deliver(
    Organization unit,
    DangerReport report,
    String key,
    int generation,
  ) async {
    try {
      final created = await notifications
          .recordOrganizationAreaAlert(
            userId: userId,
            organization: unit,
            report: report,
          )
          .timeout(const Duration(seconds: 12));
      _delivered.add(key);
      if (!_disposed && _foreground && generation == _generation && created) {
        onAlert(report);
      }
    } catch (failure) {
      if (!_disposed && _foreground && generation == _generation) {
        _failed(failure);
      }
    } finally {
      _pending.remove(key);
    }
  }

  void _failed(Object failure) {
    if (_disposed || !_foreground) return;
    error = failure;
    notifyListeners();
    _retry ??= Timer(const Duration(seconds: 20), () {
      _retry = null;
      retry();
    });
  }

  void retry() {
    _stop();
    start();
  }

  void handleAppLifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      start();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      _stop();
    }
  }

  void _stop() {
    _sessionGeneration++;
    _generation++;
    _selection?.cancel();
    _selection = null;
    _directory?.cancel();
    _directory = null;
    _area?.cancel();
    _area = null;
    _retry?.cancel();
    _retry = null;
    _organizations = [];
    _selectionReady = false;
    _unit = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}
