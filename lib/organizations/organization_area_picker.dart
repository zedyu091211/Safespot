import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_language.dart';
import '../map/map_location_service.dart';
import 'organization_service.dart';

class OrganizationAreaPicker extends StatefulWidget {
  const OrganizationAreaPicker({
    super.key,
    required this.organization,
    required this.service,
    this.tileProvider,
    this.canEdit = true,
    this.locationService = const DeviceMapLocationService(),
  });
  final Organization organization;
  final OrganizationService service;
  final TileProvider? tileProvider;
  final MapLocationService locationService;
  final bool canEdit;
  @override
  State<OrganizationAreaPicker> createState() => _OrganizationAreaPickerState();
}

class _OrganizationAreaPickerState extends State<OrganizationAreaPicker> {
  final _map = MapController();
  late LatLng? _center = widget.organization.center;
  late double _radius = widget.organization.radiusMeters ?? 500;
  late final TileProvider _tiles =
      widget.tileProvider ??
      NetworkTileProvider(
        headers: {'User-Agent': 'SafeSpot/1.0 (com.example.myapp)'},
      );
  bool _saving = false;
  bool _locating = false;
  String? _error;

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final point = await widget.locationService.currentLocation().timeout(
        const Duration(seconds: 20),
      );
      if (!mounted) return;
      setState(() => _center = point);
      _map.move(point, 15);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Location is unavailable. You can choose the area on the map.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    if (_center == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service
          .setArea(
            organizationId: widget.organization.id,
            center: _center!,
            radiusMeters: _radius,
          )
          .timeout(const Duration(seconds: 15));
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not save the organization area. Check your connection and manager access.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const AppText('Organization alert area')),
    body: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.organization.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (widget.canEdit)
                    const AppText(
                      'Zoom in and tap your school or organization to set its center.',
                    ),
                  const AppText(
                    'All members receive reports in this area and within 100 m around it, regardless of who reported them.',
                  ),
                  if (widget.canEdit)
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: _locating || _saving ? null : _locate,
                          icon: const Icon(Icons.my_location),
                          label: AppText(
                            _locating ? 'Finding location…' : 'Use my location',
                          ),
                        ),
                        FilledButton(
                          key: const Key('save-organization-area'),
                          onPressed: _saving || _center == null ? null : _save,
                          child: AppText(_saving ? 'Saving…' : 'Save area'),
                        ),
                      ],
                    ),
                  AppText('Area radius: ${_radius.round()} m'),
                  if (widget.canEdit)
                    Slider(
                      key: const Key('organization-area-radius'),
                      value: _radius,
                      min: 50,
                      max: 5000,
                      divisions: 99,
                      label: '${_radius.round()} m',
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _radius = value),
                    ),
                  if (_center != null)
                    Text(
                      '${_center!.latitude.toStringAsFixed(5)}, ${_center!.longitude.toStringAsFixed(5)}',
                    ),
                  if (_error != null)
                    AppText(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            if (_saving) const LinearProgressIndicator(),
            SizedBox(
              height: (constraints.maxHeight * 0.6).clamp(280, 600),
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: _center ?? const LatLng(20, 0),
                  initialZoom: _center == null ? 2 : 15,
                  minZoom: 2,
                  maxZoom: 18,
                  onTap: (_, point) {
                    if (_saving || !widget.canEdit) return;
                    if (_map.camera.zoom < 12) {
                      _map.move(point, 15);
                      return;
                    }
                    setState(() => _center = point);
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    tileProvider: _tiles,
                    userAgentPackageName: 'com.example.myapp',
                    panBuffer: 0,
                  ),
                  if (_center != null)
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          point: _center!,
                          radius: _radius + Organization.surroundingsMeters,
                          useRadiusInMeter: true,
                          color: Colors.blue.withValues(alpha: 0.06),
                          borderColor: Colors.blueGrey,
                        ),
                        CircleMarker(
                          point: _center!,
                          radius: _radius,
                          useRadiusInMeter: true,
                          color: Colors.blue.withValues(alpha: 0.15),
                          borderColor: Colors.blue,
                          borderStrokeWidth: 2,
                        ),
                      ],
                    ),
                  if (_center != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: _center!,
                          child: const Icon(
                            Icons.school,
                            color: Colors.blue,
                            size: 32,
                          ),
                        ),
                      ],
                    ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Material(
                      child: InkWell(
                        onTap: () => launchUrl(
                          Uri.parse('https://www.openstreetmap.org/copyright'),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: AppText(
                            'OpenStreetMap contributors',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FloatingActionButton.small(
                            heroTag: 'area-zoom-in',
                            onPressed: () => _map.move(
                              _map.camera.center,
                              (_map.camera.zoom + 1).clamp(2, 18),
                            ),
                            child: const Icon(Icons.add),
                          ),
                          FloatingActionButton.small(
                            heroTag: 'area-zoom-out',
                            onPressed: () => _map.move(
                              _map.camera.center,
                              (_map.camera.zoom - 1).clamp(2, 18),
                            ),
                            child: const Icon(Icons.remove),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
