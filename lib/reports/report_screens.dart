import '../l10n/app_language.dart';

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'danger_report.dart';
import 'danger_report_service.dart';
import 'report_media.dart';
import 'report_media_dialog.dart';
import '../map/radius_control.dart';
import 'report_details_dialog.dart';

extension IncidentAppearance on IncidentType {
  Color get color => switch (this) {
    IncidentType.homicide => const Color(0xFFB71C1C),
    IncidentType.accident => const Color(0xFFEF6C00),
    IncidentType.fight => const Color(0xFF8E24AA),
    IncidentType.drugs => const Color(0xFF3949AB),
    IncidentType.fire => const Color(0xFFD84315),
    IncidentType.other => const Color(0xFF00796B),
  };

  IconData get icon => switch (this) {
    IncidentType.homicide => Icons.report,
    IncidentType.accident => Icons.car_crash_outlined,
    IncidentType.fight => Icons.sports_mma_outlined,
    IncidentType.drugs => Icons.medication_outlined,
    IncidentType.fire => Icons.local_fire_department_outlined,
    IncidentType.other => Icons.warning_amber_rounded,
  };
}

String reportTime(DateTime time, {bool includeSeconds = false}) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}'
      '${includeSeconds ? ':${two(local.second)}' : ''}';
}

String reportErrorMessage(Object error) {
  if (error is TimeoutException) {
    return 'The request took too long to confirm. It may still complete. '
        'Check My reports before trying again.';
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' =>
        'This change is not allowed. Only the reporter '
            'can remove a flag or extend it after it expires. Try refreshing your reports.',
      'unauthenticated' => 'Please log in again to use community reports.',
      'failed-precondition' =>
        'Reports are not ready yet. Please try again shortly.',
      'unavailable' => 'Reports cannot connect right now. Check your connection and try again.',
      _ =>
        'Could not update reports. Please check your connection and try again.',
    };
  }
  return 'Could not update reports. Refresh and try again. '
      'Only expired flags can be extended.';
}

class ReportComposerSheet extends StatefulWidget {
  const ReportComposerSheet({
    super.key,
    required this.service,
    required this.reporterId,
    required this.location,
    this.onRadiusChanged,
    this.mediaService = const ReportMediaService(),
    this.pickMedia = PickedReportMedia.pick,
  });

  final DangerReportService service;
  final String reporterId;
  final LatLng location;
  final ValueChanged<double>? onRadiusChanged;
  final ReportMediaService mediaService;
  final Future<PickedReportMedia?> Function() pickMedia;

  @override
  State<ReportComposerSheet> createState() => _ReportComposerSheetState();
}

class _ReportComposerSheetState extends State<ReportComposerSheet> {
  final _form = GlobalKey<FormState>();
  final _details = TextEditingController();
  IncidentType? _type;
  double _radius = DangerReport.defaultRadiusMeters;
  PickedReportMedia? _media;
  String? _publishedId;
  bool _picking = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await widget.pickMedia();
      if (mounted && file != null) setState(() => _media = file);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is MediaProblem
              ? e.message
              : 'This attachment could not be opened.',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_saving ||
        _picking ||
        (_publishedId == null && !_form.currentState!.validate())) {
      return;
    }
    if (_type == null) {
      setState(() => _error = 'Choose what happened before publishing.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      _publishedId ??= await widget.service
          .createReport(
            reporterId: widget.reporterId,
            type: _type!,
            location: widget.location,
            details: _details.text.trim(),
            radiusMeters: _radius,
          )
          .timeout(const Duration(seconds: 15));
      if (_media != null) {
        if (mounted) setState(() {});
        await widget.mediaService.upload(_publishedId!, _media!);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = _publishedId == null
              ? reportErrorMessage(error)
              : mediaError(error),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_publishedId != null) {
      return PopScope(
        canPop: !_saving,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AppText('Your flag is published.'),
                if (_saving)
                  const LinearProgressIndicator()
                else ...[
                  if (_error != null) AppText(_error!),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton(
                        onPressed: _submit,
                        child: const AppText('Retry upload'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const AppText('Add later in My reports'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            16,
            24,
            MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppText(
                    'What happened here?',
                    style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  AppText(
                    '${widget.location.latitude.toStringAsFixed(5)}, '
                    '${widget.location.longitude.toStringAsFixed(5)}',
                  ),
                  const SizedBox(height: 8),
                  AppText(
                    'Your report is visible to other signed-in users. '
                    'A ${_radius.round()} m advisory circle lasts for 1 hour. '
                    'Reports are community-submitted, not verified. '
                    'SafeSpot is not an emergency service.',
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final type in IncidentType.values)
                        ChoiceChip(
                          key: Key('incident-${type.name}'),
                          avatar: Icon(type.icon, size: 18, color: type.color),
                          label: AppText(type.label),
                          selected: _type == type,
                          onSelected: _saving
                              ? null
                              : (_) => setState(() {
                                  _type = type;
                                  _error = null;
                                }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  RadiusControl(
                    label: 'Flag radius',
                    value: _radius,
                    onChanged: _saving
                        ? null
                        : (v) {
                            setState(() => _radius = v);
                            widget.onRadiusChanged?.call(v);
                          },
                  ),
                  TextFormField(
                    key: const Key('report-details'),
                    controller: _details,
                    enabled: !_saving,
                    maxLength: 300,
                    minLines: 2,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: context.tr('Details (optional)'),
                      helperText: context.tr(
                        'Do not include names, contact details or accusations about people.',
                      ),
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) => (value?.trim().length ?? 0) > 300
                        ? context.tr('Keep details under 300 characters.')
                        : null,
                  ),
                  OutlinedButton.icon(
                    onPressed: _saving || _picking ? null : _pick,
                    icon: const Icon(Icons.attach_file),
                    label: const AppText('Add photo or video (optional)'),
                  ),
                  const AppText(mediaGuidance, style: TextStyle(fontSize: 12)),
                  if (_media != null)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _media!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('Remove attachment'),
                          icon: const Icon(Icons.close),
                          onPressed: _saving || _picking
                              ? null
                              : () => setState(() => _media = null),
                        ),
                      ],
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: AppText(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.pop(context),
                        child: const AppText('Cancel'),
                      ),
                      FilledButton.icon(
                        key: const Key('publish-report'),
                        onPressed: _saving || _picking ? null : _submit,
                        icon: _saving
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.flag),
                        label: AppText(
                          _saving ? 'Publishing…' : 'Publish flag',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RemoveReportButton extends StatefulWidget {
  const RemoveReportButton({
    super.key,
    required this.service,
    required this.reporterId,
    required this.report,
    this.onRemoved,
    this.enabled = true,
    this.onBusyChanged,
  });

  final DangerReportService service;
  final String reporterId;
  final DangerReport report;
  final VoidCallback? onRemoved;
  final ValueChanged<bool>? onBusyChanged;
  final bool enabled;

  @override
  State<RemoveReportButton> createState() => _RemoveReportButtonState();
}

class _RemoveReportButtonState extends State<RemoveReportButton> {
  bool _removing = false;

  Future<void> _remove() async {
    if (_removing ||
        !widget.enabled ||
        widget.report.isRemoved ||
        widget.report.reporterId != widget.reporterId) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('Remove this flag?'),
        content: const AppText(
          'The flag and circle will disappear from everyone’s map. '
          'Your record stays in My reports as Removed and cannot be extended.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            key: Key('confirm-remove-report-${widget.report.id}'),
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('Remove flag'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _removing = true);
    widget.onBusyChanged?.call(true);
    try {
      await widget.service
          .removeReport(
            reportId: widget.report.id,
            reporterId: widget.reporterId,
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AppText(
            'Flag removed from the map. The record stays in My reports.',
          ),
        ),
      );
      widget.onRemoved?.call();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: AppText(reportErrorMessage(error))));
      }
    } finally {
      widget.onBusyChanged?.call(false);
      if (mounted) setState(() => _removing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.report.isRemoved ||
        widget.report.reporterId != widget.reporterId) {
      return const SizedBox.shrink();
    }
    return TextButton.icon(
      key: Key('remove-report-${widget.report.id}'),
      onPressed: _removing || !widget.enabled ? null : _remove,
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
      ),
      icon: const Icon(Icons.delete_outline),
      label: AppText(_removing ? 'Removing…' : 'Remove flag'),
    );
  }
}

class ReportHistoryPage extends StatefulWidget {
  const ReportHistoryPage({
    super.key,
    required this.service,
    required this.reporterId,
    this.onShowOnMap,
    this.now,
  });

  final DangerReportService service;
  final String reporterId;
  final ValueChanged<LatLng>? onShowOnMap;
  final DateTime Function()? now;

  @override
  State<ReportHistoryPage> createState() => _ReportHistoryPageState();
}

class _ReportHistoryPageState extends State<ReportHistoryPage> {
  StreamSubscription<List<DangerReport>>? _subscription;
  Timer? _loadingTimeout;
  Timer? _expiryTimer;
  List<DangerReport> _reports = [];
  final _extending = <String>{};
  final _removing = <String>{};
  Object? _error;
  bool _loading = true;
  int _generation = 0;
  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _generation++;
    _subscription?.cancel();
    _loadingTimeout?.cancel();
    _expiryTimer?.cancel();
    super.dispose();
  }

  void _listen() {
    final generation = ++_generation;
    _subscription?.cancel();
    _loadingTimeout?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    _loadingTimeout = Timer(const Duration(seconds: 12), () {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _error = TimeoutException('Reports loading');
        });
      }
    });
    _subscription = widget.service
        .watchMine(widget.reporterId)
        .listen(
          (reports) {
            if (!mounted || generation != _generation) return;
            _loadingTimeout?.cancel();
            setState(() {
              _reports =
                  reports
                      .where((r) => r.reporterId == widget.reporterId)
                      .toList()
                    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
              _loading = false;
              _error = null;
            });
            _scheduleExpiry();
          },
          onError: (Object error) {
            if (!mounted || generation != _generation) return;
            _loadingTimeout?.cancel();
            setState(() {
              _loading = false;
              _error = error;
            });
          },
        );
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final future =
        _reports.where((r) => r.isActive(_now)).map((r) => r.expiresAt).toList()
          ..sort();
    if (future.isEmpty) return;
    _expiryTimer = Timer(
      future.first.difference(_now) + const Duration(milliseconds: 10),
      () {
        if (!mounted) return;
        setState(() {});
        _scheduleExpiry();
      },
    );
  }

  Future<void> _extend(DangerReport report) async {
    if (_extending.contains(report.id) ||
        _removing.contains(report.id) ||
        report.isActive(_now) ||
        report.isRemoved) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const AppText('Is the danger still present?'),
        content: const AppText(
          'Extend this community report for 1 more hour only if '
          'the danger is still present. Everyone browsing this area will see it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const AppText('Danger still present'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _extending.add(report.id));
    try {
      await widget.service
          .extendReport(reportId: report.id, reporterId: widget.reporterId)
          .timeout(const Duration(seconds: 15));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: AppText('Flag extended for 1 hour.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: AppText(reportErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _extending.remove(report.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const AppText('My reports'),
        actions: [
          IconButton(
            tooltip: context.tr('Refresh reports'),
            onPressed: _listen,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: AppText(
              'Flags disappear from the map after 1 hour. Expired reports stay here. '
              'Only you can remove your flags or extend expired ones if the danger remains. '
              'Removed flags stay in history and cannot be extended.',
            ),
          ),
          if (_error != null)
            Material(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                title: AppText(reportErrorMessage(_error!)),
                trailing: TextButton(
                  onPressed: _listen,
                  child: const AppText('Retry'),
                ),
              ),
            ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: !_loading && _reports.isEmpty && _error == null
                ? const Center(
                    child: AppText(
                      'No reports yet. Drop a flag on the map to report a concern.',
                    ),
                  )
                : ListView.builder(
                    itemCount: _reports.length,
                    itemBuilder: (context, index) {
                      final report = _reports[index];
                      final active = report.isActive(_now);
                      final busy =
                          _extending.contains(report.id) ||
                          _removing.contains(report.id);
                      return Card(
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.flag,
                                    color: report.isPossiblyIncorrect
                                        ? Colors.grey
                                        : report.type.color,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: AppText(
                                      report.type.label,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    context.tr(
                                      report.isRemoved
                                          ? 'Removed'
                                          : active
                                          ? 'Active'
                                          : 'Expired',
                                    ),
                                    key: Key('report-status-${report.id}'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              if (report.isPossiblyIncorrect)
                                const AppText('Possibly incorrect report'),
                              AppText(
                                report.isRemoved
                                    ? 'Removed: ${reportTime(report.removedAt!)}'
                                    : '${active ? 'Expires' : 'Expired'}: ${reportTime(report.expiresAt)}',
                              ),
                              AppText(
                                'Reported: ${reportTime(report.createdAt)} · Extensions: ${report.extensionCount}',
                              ),
                              TextButton.icon(
                                icon: const Icon(Icons.info_outline),
                                label: const AppText('Report details'),
                                onPressed: () => showReportDetails(
                                  context: context,
                                  service: widget.service,
                                  reportId: report.id,
                                  viewerId: widget.reporterId,
                                  initialReport: report,
                                  now: widget.now,
                                ),
                              ),
                              if (report.details.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(report.details),
                                ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  if (!report.isRemoved)
                                    ReportMediaButton(
                                      reportId: report.id,
                                      canAdd: true,
                                    ),
                                  if (widget.onShowOnMap != null)
                                    TextButton.icon(
                                      onPressed: () =>
                                          widget.onShowOnMap!(report.location),
                                      icon: const Icon(Icons.map_outlined),
                                      label: const AppText('View on map'),
                                    ),
                                  if (!active && !report.isRemoved)
                                    FilledButton.icon(
                                      key: Key('extend-report-${report.id}'),
                                      onPressed: busy
                                          ? null
                                          : () => _extend(report),
                                      icon: const Icon(Icons.update),
                                      label: AppText(
                                        busy
                                            ? 'Extending…'
                                            : 'Extend for 1 hour',
                                      ),
                                    ),
                                  if (!report.isRemoved)
                                    RemoveReportButton(
                                      service: widget.service,
                                      reporterId: widget.reporterId,
                                      report: report,
                                      enabled: !_extending.contains(report.id),
                                      onBusyChanged: (busy) {
                                        if (!mounted) return;
                                        setState(() {
                                          if (busy) {
                                            _removing.add(report.id);
                                          } else {
                                            _removing.remove(report.id);
                                          }
                                        });
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
