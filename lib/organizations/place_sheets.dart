import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_language.dart';
import '../reports/danger_report.dart';
import '../reports/danger_report_service.dart';
import '../reports/report_screens.dart';
import 'map_places.dart';
import 'organization_service.dart';

IconData placeIcon(Organization place) => switch (place.category) {
  'Education' => Icons.school_outlined,
  'Government' => Icons.account_balance_outlined,
  'Food and drink' => Icons.restaurant,
  'Health' => Icons.local_hospital_outlined,
  'Shopping' => Icons.shopping_bag_outlined,
  _ => Icons.location_city,
};

class PlaceDirectorySheet extends StatefulWidget {
  const PlaceDirectorySheet({
    super.key,
    required this.center,
    required this.places,
    required this.directory,
    required this.onLoaded,
  });
  final LatLng? center;
  final MapPlaces places;
  final Stream<List<Organization>> directory;
  final ValueChanged<List<Organization>> onLoaded;
  @override
  State<PlaceDirectorySheet> createState() => _PlaceDirectorySheetState();
}

class _PlaceDirectorySheetState extends State<PlaceDirectorySheet> {
  String _query = '';
  String? _category;
  List<Organization> _nearby = [];
  bool _loading = false;
  bool _failed = false;
  @override
  void initState() {
    super.initState();
    if (widget.center != null) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final rows = await widget.places.around(widget.center!);
      if (!mounted) return;
      widget.onLoaded(rows);
      setState(() => _nearby = rows);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AppText(
                  'Organizations and places',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              CloseButton(onPressed: () => Navigator.pop(context)),
            ],
          ),
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              labelText: context.tr('Search by place name'),
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final category in placeRadii.keys)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: AppText(category),
                      selected: _category == category,
                      onSelected: (on) =>
                          setState(() => _category = on ? category : null),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.center == null)
            const AppText('Zoom in on a neighborhood, then open Places again.'),
          if (_failed)
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const AppText('Could not load map places. Retry'),
            ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: StreamBuilder<List<Organization>>(
              stream: widget.directory,
              builder: (context, snapshot) {
                final indexed = {
                  for (final p in [..._nearby, ...?snapshot.data])
                    if (p.hasArea) p.id: p,
                };
                final rows = indexed.values
                    .where(
                      (p) =>
                          (_category == null || _category == p.category) &&
                          p.name.toLowerCase().contains(_query),
                    )
                    .toList();
                return Column(
                  children: [
                    if (snapshot.hasError)
                      const AppText('Could not load saved organizations.'),
                    Expanded(
                      child: rows.isEmpty
                          ? Center(
                              child: AppText(
                                _loading
                                    ? 'Loading…'
                                    : 'No matching places in this area.',
                              ),
                            )
                          : ListView.builder(
                              itemCount: rows.length,
                              itemBuilder: (context, i) {
                                final p = rows[i];
                                return ListTile(
                                  leading: Icon(placeIcon(p)),
                                  title: Text(p.name),
                                  subtitle: Text(
                                    '${context.tr(p.category ?? 'Organization / school')} · ${p.radiusMeters!.round()} m',
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => Navigator.pop(context, p),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final entry in const {
                'OpenFreeMap': 'https://openfreemap.org/',
                'OpenMapTiles': 'https://openmaptiles.org/',
                '© OpenStreetMap': 'https://www.openstreetmap.org/copyright',
              }.entries)
                TextButton(
                  onPressed: () => launchUrl(Uri.parse(entry.value)),
                  child: Text(entry.key, style: const TextStyle(fontSize: 11)),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

class PlaceReportsSheet extends StatefulWidget {
  const PlaceReportsSheet({
    super.key,
    required this.place,
    required this.reports,
    required this.organizations,
    required this.userId,
  });
  final Organization place;
  final DangerReportService reports;
  final OrganizationService organizations;
  final String userId;
  @override
  State<PlaceReportsSheet> createState() => _PlaceReportsSheetState();
}

class _PlaceReportsSheetState extends State<PlaceReportsSheet> {
  late var _reports = _watch();
  Stream<List<DangerReport>> _watch() => widget.reports.watchArea(
    widget.place.reportArea,
    window: const Duration(hours: 24),
  );
  late final _selection = widget.organizations.watchSelection(widget.userId);
  bool _saving = false;
  bool _failed = false;
  Future<void> _select(bool leave) async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      final p = widget.place;
      await widget.organizations.selectOrganization(
        userId: widget.userId,
        organizationId: leave ? null : p.id,
        mapPlace: !leave && p.isMapPlace ? p : null,
      );
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final place = widget.place;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(placeIcon(place)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    place.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const CloseButton(),
              ],
            ),
            AppText(
              'Area radius: ${place.radiusMeters!.round()} m · 100 m surroundings',
            ),
            StreamBuilder<String?>(
              stream: _selection,
              builder: (context, s) {
                final member = s.data == place.id;
                return FilledButton.tonalIcon(
                  icon: Icon(
                    member
                        ? Icons.check_circle_outline
                        : Icons.add_location_alt_outlined,
                  ),
                  onPressed:
                      _saving ||
                          s.hasError ||
                          s.connectionState == ConnectionState.waiting
                      ? null
                      : () => _select(member),
                  label: AppText(
                    member
                        ? 'Leave this organization'
                        : 'Choose this organization',
                  ),
                );
              },
            ),
            if (_failed)
              const AppText(
                'Could not save your organization. Check your connection and retry.',
              ),
            const SizedBox(height: 12),
            AppText(
              'Reports in the last 24 hours',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Expanded(
              child: StreamBuilder<List<DangerReport>>(
                stream: _reports,
                builder: (context, s) {
                  if (s.hasError) {
                    return Center(
                      child: TextButton.icon(
                        onPressed: () => setState(() => _reports = _watch()),
                        icon: const Icon(Icons.refresh),
                        label: const AppText('Could not load reports. Retry'),
                      ),
                    );
                  }
                  if (!s.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final rows = s.data!.where(place.containsReport).toList()
                    ..sort((a, b) => b.confirmedAt.compareTo(a.confirmedAt));
                  if (rows.isEmpty) {
                    return const Center(
                      child: AppText('No recent reports around this place.'),
                    );
                  }
                  return ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final r = rows[i];
                      return ListTile(
                        leading: Icon(
                          Icons.flag,
                          color: r.isPossiblyIncorrect
                              ? Colors.grey
                              : r.type.color,
                        ),
                        title: AppText(r.type.label),
                        subtitle: Text(
                          [
                            '${reportTime(r.confirmedAt)} · ${context.tr(r.isActive(DateTime.now()) ? 'Active' : 'Expired')}',
                            if (r.details.isNotEmpty) r.details,
                          ].join('\n'),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(context, r),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
