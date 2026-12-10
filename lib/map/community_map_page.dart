import '../l10n/app_language.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../reports/danger_report.dart';
import '../reports/danger_report_service.dart';
import '../reports/report_screens.dart';
import '../reports/report_details_dialog.dart';
import 'map_location_service.dart';
import 'radius_control.dart';
import '../organizations/map_places.dart';
import '../organizations/organization_service.dart';
import '../organizations/place_sheets.dart';

class CommunityMapPage extends StatefulWidget {
  const CommunityMapPage({
    super.key,
    this.tileProvider,
    this.locationService = const DeviceMapLocationService(),
    this.reportService,
    this.reporterId,
    this.isActive = true,
    this.focusLocation,
    this.focusRequest = 0,
    this.focusReportId,
    this.onDisableLocation,
    this.personalRadius = DangerReport.defaultRadiusMeters,
    this.onPersonalRadiusChanged,
    this.organizations,
    this.placesRequest = 0,
    this.selectedPlace,
    this.now,
  });

  final TileProvider? tileProvider;
  final MapLocationService locationService;
  final DangerReportService? reportService;
  final String? reporterId;
  final bool isActive;
  final LatLng? focusLocation;
  final int focusRequest;
  final String? focusReportId;
  final VoidCallback? onDisableLocation;
  final double personalRadius;
  final Future<void> Function(double)? onPersonalRadiusChanged;
  final OrganizationService? organizations;
  final int placesRequest;
  final Organization? selectedPlace;
  final DateTime Function()? now;

  @override
  State<CommunityMapPage> createState() => _CommunityMapPageState();
}

class _CommunityMapPageState extends State<CommunityMapPage>
    with WidgetsBindingObserver {
  // Start with an overview until the user chooses an area to explore.
  static const _initialCenter = LatLng(20, 0);
  static const _initialZoom = 2.0;
  static const _nearbyZoom = 13.0;
  static const _maximumZoom = 18.0;

  final _mapController = MapController();
  final _tileReset = StreamController<void>.broadcast();
  late final TileProvider _tileProvider;
  bool _hasTileError = false;
  bool _errorUpdatePending = false;
  bool _showLocationChoice = true;
  bool _isLocating = false;
  LatLng? _userLocation;
  String? _locationError;
  int _locationRequestId = 0;
  Timer? _locationTimeout;
  StreamSubscription<LatLng>? _locationUpdates;
  bool _trackingEnabled = false;
  bool _followLocation = false;
  bool _foreground = true;
  bool _mapReady = false;
  int _trackingGeneration = 0;
  StreamSubscription<List<DangerReport>>? _reportUpdates;
  List<DangerReport> _reports = [];
  ReportArea? _visibleArea;
  ReportArea? _loadedArea;
  double? _loadedZoom;
  Object? _reportError;
  bool _loadingReports = false;
  Timer? _queryDebounce;
  Timer? _reportTimeout;
  Timer? _expiryTimer;
  int _reportGeneration = 0;
  bool _placingFlag = false;
  bool _composerOpen = false;
  bool _historyOpen = false;
  LatLng? _draftLocation;
  int _openedFocusRequest = -1;
  MapPlaces? _places;
  List<Organization> _placeMarkers = [];
  Organization? _focusedPlace;
  int _openedPlaces = 0;
  bool _directoryOpen = false;
  double _draftRadius = DangerReport.defaultRadiusMeters;

  void _handlePlaceRequest() {
    if (!_mapReady || !widget.isActive || widget.placesRequest == _openedPlaces) {
      return;
    }
    _openedPlaces = widget.placesRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _browsePlaces();
    });
  }

  Future<void> _browsePlaces() async {
    if (!_mapReady ||
        widget.organizations == null ||
        !_canReport ||
        _directoryOpen) {
      return;
    }
    _directoryOpen = true;
    try {
      final directory = widget.organizations!.watchOrganizations(
        userId: widget.reporterId,
      );
      final selected = await showModalBottomSheet<Organization>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => FractionallySizedBox(
          heightFactor: .75,
          child: PlaceDirectorySheet(
            center: _mapController.camera.zoom >= 12
                ? _mapController.camera.center
                : null,
            places: _places ??= MapPlaces(),
            directory: directory,
            onLoaded: (rows) {
              if (mounted) {
                setState(() => _placeMarkers = rows.take(50).toList());
              }
            },
          ),
        ),
      );
      if (selected != null && mounted) await _showPlace(selected);
    } finally {
      _directoryOpen = false;
    }
  }

  Future<void> _showPlace(Organization place) async {
    setState(() {
      _focusedPlace = place;
      _followLocation = false;
    });
    final area = place.reportArea;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds(
          LatLng(area.south, area.west),
          LatLng(area.north, area.east),
        ),
        padding: const EdgeInsets.all(28),
        maxZoom: 17,
      ),
    );
    final report = await showModalBottomSheet<DangerReport>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: .55,
        child: PlaceReportsSheet(
          place: place,
          reports: widget.reportService!,
          organizations: widget.organizations!,
          userId: widget.reporterId!,
        ),
      ),
    );
    if (report != null && mounted) {
      _mapController.move(report.location, 17);
      await _openReport(report);
    }
  }

  Future<void> _editPersonalRadius() async {
    final radius = await chooseRadius(
      context,
      'Personal alert radius',
      widget.personalRadius,
    );
    if (radius == null || !mounted) return;
    try {
      await widget.onPersonalRadiusChanged!(radius);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: AppText('Could not save radius. Try again.')),
        );
      }
    }
  }

  DateTime get _now => widget.now?.call() ?? DateTime.now();
  bool get _canTrack =>
      _foreground && widget.isActive && !_historyOpen && _trackingEnabled;
  bool get _canReport =>
      widget.reportService != null && widget.reporterId != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tileProvider =
        widget.tileProvider ??
        NetworkTileProvider(
          headers: {'User-Agent': 'SafeSpot/1.0 (com.example.myapp)'},
        );
    _restoreForegroundLocation();
  }

  void _restoreForegroundLocation() {
    final session = widget.locationService;
    if (session is ForegroundMapLocationSession &&
        !session.enabled &&
        _trackingEnabled) {
      _stopLocationUpdates();
      _userLocation = null;
      _trackingEnabled = false;
      _followLocation = false;
      _showLocationChoice = true;
    }
    if (session is ForegroundMapLocationSession &&
        session.enabled &&
        session.location != null &&
        !_trackingEnabled) {
      _userLocation = session.location;
      _trackingEnabled = true;
      _showLocationChoice = false;
      _followLocation = true;
      _startLocationUpdates();
    }
  }

  @override
  void didUpdateWidget(covariant CommunityMapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _handlePlaceRequest();
    _restoreForegroundLocation();
    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        _startLocationUpdates();
        _scheduleReportsQuery();
      } else {
        _stopLocationUpdates();
        _stopReports();
      }
    }
    if (oldWidget.focusRequest != widget.focusRequest) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focusRequestedPoint(),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _startLocationUpdates();
      _scheduleReportsQuery();
    } else {
      _stopLocationUpdates();
      _stopReports();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _locationRequestId++;
    _locationTimeout?.cancel();
    _stopLocationUpdates();
    _stopReports();
    _places?.close();
    _mapController.dispose();
    _tileReset.close();
    // TileLayer disposes its tile provider when it leaves the widget tree.
    super.dispose();
  }

  Future<void> _detectLocation() async {
    if (_isLocating) return;
    final requestId = ++_locationRequestId;
    setState(() {
      _isLocating = true;
      _showLocationChoice = true;
      _locationError = null;
    });
    // Keep manual browsing available even if a permission dialog or device
    // location provider never answers. Ignore late results after cancellation.
    _locationTimeout = Timer(const Duration(seconds: 20), () {
      if (!mounted || requestId != _locationRequestId) return;
      _locationRequestId++;
      setState(() {
        _isLocating = false;
        _locationError = const MapLocationException(MapLocationFailure.timedOut)
            .message;
      });
    });
    try {
      final location = await widget.locationService.currentLocation();
      if (!mounted || requestId != _locationRequestId) return;
      _locationTimeout?.cancel();
      setState(() {
        _userLocation = location;
        _isLocating = false;
        _showLocationChoice = false;
        _trackingEnabled = true;
        _followLocation = true;
      });
      _mapController.move(location, _nearbyZoom);
      _startLocationUpdates();
    } catch (error) {
      if (!mounted || requestId != _locationRequestId) return;
      _locationTimeout?.cancel();
      setState(() {
        _isLocating = false;
        _locationError = error is MapLocationException
            ? error.message
            : const MapLocationException(MapLocationFailure.unavailable)
                  .message;
      });
    }
  }

  void _browseWithoutLocation() {
    widget.onDisableLocation?.call();
    _locationRequestId++;
    _locationTimeout?.cancel();
    _stopLocationUpdates();
    setState(() {
      _showLocationChoice = false;
      _isLocating = false;
      _userLocation = null;
      _locationError = null;
      _trackingEnabled = false;
      _followLocation = false;
    });
    _scheduleReportsQuery();
  }

  void _startLocationUpdates() {
    final service = widget.locationService;
    if (!_canTrack ||
        _locationUpdates != null ||
        service is! LiveMapLocationService) {
      return;
    }
    final generation = ++_trackingGeneration;
    _locationUpdates = service.watchLocation().listen(
      (location) {
        if (!mounted || generation != _trackingGeneration || !_canTrack) return;
        setState(() => _userLocation = location);
        if (_followLocation && _mapReady) {
          _mapController.move(location, _mapController.camera.zoom);
        }
      },
      onError: (Object error) {
        if (!mounted || generation != _trackingGeneration) return;
        _stopLocationUpdates();
        setState(() {
          _trackingEnabled = false;
          _followLocation = false;
          _userLocation = null;
          _showLocationChoice = true;
          _locationError = error is MapLocationException ? error.message : 'Live location is unavailable. You can still browse and report manually.';
        });
      },
    );
  }

  void _stopLocationUpdates() {
    _trackingGeneration++;
    _locationUpdates?.cancel();
    _locationUpdates = null;
  }

  void _focusRequestedPoint() {
    if (!mounted || !_mapReady || widget.focusLocation == null) return;
    setState(() => _followLocation = false);
    _mapController.move(widget.focusLocation!, _nearbyZoom + 1);
    if (widget.focusReportId != null &&
        widget.reportService != null &&
        widget.reporterId != null &&
        _openedFocusRequest != widget.focusRequest) {
      _openedFocusRequest = widget.focusRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          showReportDetails(
            context: context,
            service: widget.reportService!,
            reportId: widget.focusReportId!,
            viewerId: widget.reporterId!,
            locate: widget.locationService.currentLocation,
            now: widget.now,
          ),
        );
      });
    }
  }

  void _stopReports() {
    _reportGeneration++;
    _reportUpdates?.cancel();
    _reportUpdates = null;
    _loadedArea = null;
    _queryDebounce?.cancel();
    _reportTimeout?.cancel();
    _expiryTimer?.cancel();
  }

  void _scheduleReportsQuery() {
    if (!_mapReady ||
        !widget.isActive ||
        _historyOpen ||
        !_foreground ||
        (_showLocationChoice && !_trackingEnabled) ||
        widget.reportService == null) {
      return;
    }
    _queryDebounce?.cancel();
    _queryDebounce = Timer(
      const Duration(milliseconds: 350),
      _watchVisibleArea,
    );
  }

  void _watchVisibleArea() {
    if (!mounted ||
        !_mapReady ||
        !widget.isActive ||
        !_foreground ||
        (_showLocationChoice && !_trackingEnabled) ||
        _historyOpen) {
      return;
    }
    final service = widget.reportService;
    if (service == null) return;
    final bounds = _mapController.camera.visibleBounds;
    // Use unwrapped longitude extents so crossing the date line does not drop
    // the part of the viewport that flutter_map clamps to +/-180 degrees.
    final area = ReportArea(
      south: bounds.south,
      north: bounds.north,
      west: bounds.longitudeCenter - bounds.longitudeWidth / 2,
      east: bounds.longitudeCenter + bounds.longitudeWidth / 2,
    );
    if (_reportUpdates != null &&
        _reportError == null &&
        _loadedArea != null &&
        _loadedZoom != null &&
        _mapController.camera.zoom <= _loadedZoom! + 1 &&
        _covers(_loadedArea!, area)) {
      setState(() => _visibleArea = area);
      return;
    }
    // A small preloaded margin avoids re-downloading the same reports after
    // every GPS update. Draw only circles intersecting the current viewport.
    final latitudeMargin = (area.north - area.south) / 2;
    final longitudeMargin = area.longitudeSpan / 2;
    final queryArea = ReportArea(
      south: (area.south - latitudeMargin).clamp(-90, 90),
      north: (area.north + latitudeMargin).clamp(-90, 90),
      west: area.west - longitudeMargin,
      east: area.east + longitudeMargin,
    );
    final generation = ++_reportGeneration;
    _reportUpdates?.cancel();
    _reportTimeout?.cancel();
    setState(() {
      _visibleArea = area;
      _loadedArea = queryArea;
      _loadedZoom = _mapController.camera.zoom;
      _loadingReports = true;
      _reportError = null;
    });
    _reportTimeout = Timer(const Duration(seconds: 12), () {
      if (!mounted || generation != _reportGeneration) return;
      setState(() {
        _loadingReports = false;
        _reportError = TimeoutException('Reports loading');
      });
    });
    _reportUpdates = service
        .watchArea(queryArea)
        .listen(
          (reports) {
            if (!mounted || generation != _reportGeneration) return;
            _reportTimeout?.cancel();
            setState(() {
              _reports = reports;
              _loadingReports = false;
              _reportError = null;
            });
            _scheduleExpiry();
          },
          onError: (Object error) {
            if (!mounted || generation != _reportGeneration) return;
            _reportTimeout?.cancel();
            setState(() {
              _loadingReports = false;
              _reportError = error;
            });
          },
        );
  }

  bool _covers(ReportArea outer, ReportArea inner) {
    if (outer.south > inner.south ||
        outer.north < inner.north ||
        outer.longitudeSpan < inner.longitudeSpan) {
      return false;
    }
    if (outer.longitudeSpan == 360) return true;
    return (inner.west - outer.west) % 360 + inner.longitudeSpan <=
        outer.longitudeSpan;
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final expiry =
        _reports
            .where((report) => report.isActive(_now))
            .map((report) => report.expiresAt)
            .toList()
          ..sort();
    if (expiry.isEmpty) return;
    _expiryTimer = Timer(
      expiry.first.difference(_now) + const Duration(milliseconds: 10),
      () {
        if (!mounted) return;
        setState(() {});
        _scheduleExpiry();
      },
    );
  }

  Future<void> _placeFlag(LatLng point) async {
    if (!_canReport || _composerOpen) return;
    if (_mapController.camera.zoom < 12) {
      _mapController.move(point, _nearbyZoom);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AppText(
            'Zoomed in. Tap the precise incident location to place your flag.',
          ),
        ),
      );
      setState(() {
        _placingFlag = true;
        _followLocation = false;
      });
      return;
    }
    setState(() {
      _placingFlag = false;
      _followLocation = false;
      _draftLocation = point;
      _draftRadius = DangerReport.defaultRadiusMeters;
      _composerOpen = true;
    });
    final published = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => ReportComposerSheet(
        service: widget.reportService!,
        reporterId: widget.reporterId!,
        location: point,
        onRadiusChanged: (value) {
          if (mounted) setState(() => _draftRadius = value);
        },
      ),
    );
    if (!mounted) return;
    setState(() {
      _draftLocation = null;
      _composerOpen = false;
    });
    if (published == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AppText(
            'Flag published for 1 hour. You can extend it in My reports after it expires.',
          ),
        ),
      );
    }
  }

  Future<void> _openReports() async {
    if (!_canReport) return;
    _historyOpen = true;
    _stopLocationUpdates();
    _stopReports();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (routeContext) => ReportHistoryPage(
          service: widget.reportService!,
          reporterId: widget.reporterId!,
          now: widget.now,
          onShowOnMap: (location) {
            Navigator.pop(routeContext);
            setState(() => _followLocation = false);
            _mapController.move(location, _nearbyZoom + 1);
          },
        ),
      ),
    );
    if (!mounted) return;
    _historyOpen = false;
    _startLocationUpdates();
    _scheduleReportsQuery();
  }

  Future<void> _openReport(DangerReport report) => showReportDetails(
    context: context,
    service: widget.reportService!,
    reportId: report.id,
    initialReport: report,
    viewerId: widget.reporterId ?? '',
    locate: widget.locationService.currentLocation,
    now: widget.now,
  );

  Widget _buildLocationChoice() {
    return Material(
      key: const Key('map-location-choice'),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppText(
              'Show the map around you?',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            AppText(
              _locationError ?? 'Enable location for nearby alerts while SafeSpot is open. A private location check is saved only when an alert is recorded or you vote. You can also browse without location.',
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  key: const Key('allow-map-location'),
                  onPressed: _isLocating ? null : _detectLocation,
                  icon: _isLocating
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location, size: 18),
                  label: AppText(
                    _isLocating ? 'Finding location…' : 'Use my location',
                  ),
                ),
                TextButton(
                  key: const Key('browse-map-without-location'),
                  onPressed: _browseWithoutLocation,
                  child: const AppText('Browse without location'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _zoom(double change) {
    final camera = _mapController.camera;
    _mapController.move(
      camera.center,
      (camera.zoom + change).clamp(_initialZoom, _maximumZoom),
    );
  }

  void _onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    if (_hasTileError || _errorUpdatePending) return;
    _errorUpdatePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _errorUpdatePending = false;
      if (mounted) setState(() => _hasTileError = true);
    });
  }

  Future<void> _openAttribution() async {
    try {
      if (await launchUrl(
        Uri.parse('https://www.openstreetmap.org/copyright'),
      )) {
        return;
      }
    } catch (_) {
      // Some platforms may not have an available browser.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AppText(
            'Map credits: https://www.openstreetmap.org/copyright',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final joined = widget.selectedPlace;
    final focused = _focusedPlace ?? joined;
    final visiblePlaces = {
      for (final p in _placeMarkers) p.id: p,
      ?joined?.id: joined!,
      ?focused?.id: focused!,
    };
    final activeReports = _reports
        .where(
          (report) =>
              report.isActive(_now) &&
              (_visibleArea
                      ?.paddedByMeters(report.radiusMeters)
                      .contains(report.location) ??
                  true),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: AppText(
                      'Community map',
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF07142F),
                      ),
                    ),
                  ),
                  if (widget.organizations != null && _canReport)
                    IconButton(
                      tooltip: context.tr('Organizations and places'),
                      onPressed: _browsePlaces,
                      icon: const Icon(Icons.travel_explore),
                    ),
                  if (widget.onPersonalRadiusChanged != null)
                    IconButton(
                      tooltip: context.tr('Personal alert radius'),
                      onPressed: _editPersonalRadius,
                      icon: const Icon(Icons.radar),
                    ),
                  if (_canReport)
                    IconButton(
                      tooltip: context.tr('My reports'),
                      onPressed: _openReports,
                      icon: const Icon(Icons.history),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const AppText(
                'Drag to explore anywhere. Location is optional and private.',
                style: TextStyle(color: Color(0xFF61708E)),
              ),
            ],
          ),
        ),
        if (widget.reportService != null)
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final type in IncidentType.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      children: [
                        Icon(Icons.flag, size: 17, color: type.color),
                        const SizedBox(width: 4),
                        AppText(type.label),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (_showLocationChoice) _buildLocationChoice(),
        if (_reportError != null)
          Material(
            key: const Key('report-connection-banner'),
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppText(
                      'Live reports are unavailable or may be incomplete. '
                      '${reportErrorMessage(_reportError!)}',
                    ),
                  ),
                  TextButton(
                    onPressed: _watchVisibleArea,
                    child: const AppText('Retry'),
                  ),
                ],
              ),
            ),
          ),
        if (_placingFlag)
          Material(
            color: const Color(0xFFE3F2FD),
            child: ListTile(
              dense: true,
              title: const AppText(
                'Tap the incident location on the map, then choose what happened.',
              ),
              trailing: TextButton(
                onPressed: () => setState(() => _placingFlag = false),
                child: const AppText('Cancel'),
              ),
            ),
          ),
        if (_hasTileError)
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_outlined, size: 22),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: AppText(
                      'Some map tiles could not load. Check your connection.',
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _hasTileError = false);
                      _tileReset.add(null);
                    },
                    child: const AppText('Retry'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _userLocation ?? _initialCenter,
                  initialZoom: _userLocation == null
                      ? _initialZoom
                      : _nearbyZoom,
                  minZoom: _initialZoom,
                  maxZoom: _maximumZoom,
                  backgroundColor: const Color(0xFFE6EFF7),
                  onMapReady: () {
                    _mapReady = true;
                    _handlePlaceRequest();
                    _focusRequestedPoint();
                    _scheduleReportsQuery();
                  },
                  onPositionChanged: (camera, hasGesture) {
                    if (hasGesture && _followLocation) {
                      setState(() => _followLocation = false);
                    }
                    _scheduleReportsQuery();
                  },
                  onTap: (_, point) {
                    if (_placingFlag) unawaited(_placeFlag(point));
                  },
                  onLongPress: (_, point) => unawaited(_placeFlag(point)),
                  interactionOptions: InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.example.myapp',
                    tileProvider: _tileProvider,
                    reset: _tileReset.stream,
                    errorTileCallback: _onTileError,
                    // Load only the tiles in view and retain normal HTTP caching.
                    panBuffer: 0,
                  ),
                  if (focused != null)
                    CircleLayer(
                      circles: [
                        for (final radius in [
                          focused.alertRadiusMeters,
                          focused.radiusMeters!,
                        ])
                          CircleMarker(
                            point: focused.center!,
                            radius: radius,
                            useRadiusInMeter: true,
                            color: Colors.teal.withValues(alpha: .07),
                            borderColor: Colors.teal,
                            borderStrokeWidth: 1,
                          ),
                      ],
                    ),
                  if (visiblePlaces.isNotEmpty &&
                      _mapReady &&
                      _mapController.camera.zoom >= 12)
                    MarkerLayer(
                      markers: [
                        for (final p in visiblePlaces.values)
                          Marker(
                            point: p.center!,
                            width: 36,
                            height: 36,
                            child: IconButton(
                              tooltip: p.name,
                              onPressed: () => _showPlace(p),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.teal,
                              ),
                              icon: Icon(placeIcon(p), size: 18),
                            ),
                          ),
                      ],
                    ),
                  CircleLayer(
                    circles: [
                      for (final report in activeReports)
                        CircleMarker(
                          key: Key('danger-area-${report.id}'),
                          point: report.location,
                          radius: report.radiusMeters,
                          useRadiusInMeter: true,
                          color:
                              (report.isPossiblyIncorrect
                                      ? Colors.grey
                                      : report.type.color)
                                  .withValues(
                                    alpha: report.isPossiblyIncorrect
                                        ? 0.08
                                        : 0.18,
                                  ),
                          borderColor: report.isPossiblyIncorrect
                              ? Colors.grey
                              : report.type.color,
                          borderStrokeWidth: 2,
                        ),
                      if (_draftLocation != null)
                        CircleMarker(
                          point: _draftLocation!,
                          radius: _draftRadius,
                          useRadiusInMeter: true,
                          color: Colors.blue.withValues(alpha: 0.12),
                          borderColor: Colors.blue,
                          borderStrokeWidth: 2,
                        ),
                    ],
                  ),
                  if (_userLocation != null)
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          key: const Key('personal-safety-area'),
                          point: _userLocation!,
                          radius: widget.personalRadius,
                          useRadiusInMeter: true,
                          color: Colors.blue.withValues(alpha: 0.12),
                          borderColor: Colors.blue,
                          borderStrokeWidth: 2,
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      for (final report in activeReports)
                        Marker(
                          point: report.location,
                          width: 56,
                          height: 56,
                          alignment: Alignment.topCenter,
                          child: IconButton(
                            key: Key('danger-flag-${report.id}'),
                            tooltip: context.tr(
                              report.isPossiblyIncorrect
                                  ? 'Possibly incorrect report'
                                  : 'Reported ${report.type.label} · ${report.radiusMeters.round()} m advisory area',
                            ),
                            onPressed: () => _openReport(report),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: report.isPossiblyIncorrect
                                  ? Colors.grey.withValues(alpha: 0.5)
                                  : report.type.color,
                              elevation: 2,
                              shadowColor: Colors.black38,
                            ),
                            icon: const Icon(Icons.flag, size: 34),
                          ),
                        ),
                    ],
                  ),
                  if (_userLocation != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: _userLocation!,
                          width: 36,
                          height: 36,
                          child: Tooltip(
                            key: const Key('user-location-marker'),
                            message: context.tr('Your approximate location'),
                            child: const Icon(
                              Icons.my_location,
                              color: Color(0xFF1285E8),
                              size: 32,
                            ),
                          ),
                        ),
                      ],
                    ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Material(
                      color: Colors.white,
                      child: InkWell(
                        onTap: _openAttribution,
                        child: Padding(
                          padding: EdgeInsets.all(4),
                          child: Wrap(
                            children: [
                              if (visiblePlaces.isNotEmpty)
                                Text(
                                  'OpenFreeMap · OpenMapTiles · ',
                                  style: TextStyle(fontSize: 11),
                                ),
                              AppText('© ', style: TextStyle(fontSize: 11)),
                              AppText(
                                'OpenStreetMap contributors',
                                style: TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.reportService != null)
                Positioned(
                  top: 12,
                  left: 12,
                  right: 82,
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        color: Colors.white.withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Text(
                            context.tr(
                              _showLocationChoice && !_trackingEnabled
                                  ? 'Choose location or browse manually to load reports'
                                  : _loadingReports
                                  ? 'Loading community reports…'
                                  : '${activeReports.length} active reports in view · not verified',
                            ),
                            key: const Key('map-report-count'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_canReport)
                Positioned(
                  left: 16,
                  bottom: 38,
                  child: FilledButton.icon(
                    key: const Key('drop-map-flag'),
                    onPressed: _composerOpen
                        ? null
                        : () => setState(() {
                            _placingFlag = !_placingFlag;
                            _followLocation = false;
                          }),
                    icon: Icon(
                      _placingFlag
                          ? Icons.close
                          : Icons.add_location_alt_outlined,
                    ),
                    label: AppText(_placingFlag ? 'Cancel pin' : 'Drop a flag'),
                  ),
                ),
              Positioned(
                top: 16,
                right: 16,
                child: Material(
                  color: Colors.white,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: context.tr('Zoom in'),
                        onPressed: () => _zoom(1),
                        icon: const Icon(Icons.add),
                      ),
                      IconButton(
                        tooltip: context.tr('Zoom out'),
                        onPressed: () => _zoom(-1),
                        icon: const Icon(Icons.remove),
                      ),
                      IconButton(
                        tooltip: context.tr(
                          _userLocation == null
                              ? 'Use my location'
                              : 'Center on my location',
                        ),
                        onPressed: _isLocating
                            ? null
                            : () {
                                final location = _userLocation;
                                if (location == null) {
                                  unawaited(_detectLocation());
                                } else {
                                  setState(() => _followLocation = true);
                                  _mapController.move(location, _nearbyZoom);
                                  _startLocationUpdates();
                                }
                              },
                        icon: Icon(
                          _followLocation ? Icons.gps_fixed : Icons.my_location,
                          color: _followLocation
                              ? const Color(0xFF1285E8)
                              : null,
                        ),
                      ),
                      if (_userLocation != null)
                        IconButton(
                          tooltip: context.tr('Hide my location'),
                          onPressed: _browseWithoutLocation,
                          icon: const Icon(Icons.location_disabled_outlined),
                        ),
                      IconButton(
                        tooltip: context.tr('Reset map view'),
                        onPressed: () => _mapController.move(
                          _userLocation ?? _initialCenter,
                          _userLocation == null ? _initialZoom : _nearbyZoom,
                        ),
                        icon: const Icon(Icons.public),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
