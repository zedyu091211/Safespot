import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/app_language.dart';
import 'danger_report.dart';
import 'danger_report_service.dart';
import 'report_screens.dart';
import 'report_media_dialog.dart';
import '../map/radius_control.dart';

Future<void> showReportDetails({
  required BuildContext context,
  required DangerReportService service,
  required String reportId,
  required String viewerId,
  DangerReport? initialReport,
  Future<LatLng> Function()? locate,
  VoidCallback? onViewMap,
  DateTime Function()? now,
}) => showDialog<void>(
  context: context,
  builder: (_) => ReportDetailsDialog(
    service: service,
    reportId: reportId,
    viewerId: viewerId,
    initialReport: initialReport,
    locate: locate,
    onViewMap: onViewMap,
    now: now,
  ),
);

class ReportDetailsDialog extends StatefulWidget {
  const ReportDetailsDialog({
    super.key,
    required this.service,
    required this.reportId,
    required this.viewerId,
    this.initialReport,
    this.locate,
    this.onViewMap,
    this.now,
  });
  final DangerReportService service;
  final String reportId;
  final String viewerId;
  final DangerReport? initialReport;
  final Future<LatLng> Function()? locate;
  final VoidCallback? onViewMap;
  final DateTime Function()? now;
  @override
  State<ReportDetailsDialog> createState() => _ReportDetailsDialogState();
}

class _ReportDetailsDialogState extends State<ReportDetailsDialog> {
  late final _report = widget.service.watchReport(widget.reportId);
  late final _vote = widget.viewerId.isEmpty
      ? Stream<Map<String, dynamic>?>.value(null)
      : widget.service.watchMyVote(widget.reportId, widget.viewerId);
  bool _sending = false;
  String? _error;
  Timer? _expiry;
  DateTime? _expiryAt;

  void _scheduleExpiry(DangerReport report) {
    if (_expiryAt == report.expiresAt) return;
    _expiryAt = report.expiresAt;
    _expiry?.cancel();
    final remaining = report.expiresAt.difference(
      widget.now?.call() ?? DateTime.now(),
    );
    if (!remaining.isNegative && !report.isRemoved) {
      _expiry = Timer(remaining + const Duration(milliseconds: 10), () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  Future<void> _answer(bool present) async {
    if (_sending || widget.locate == null) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final point = await widget.locate!().timeout(const Duration(seconds: 20));
      await widget.service
          .answerSurvey(
            reportId: widget.reportId,
            userId: widget.viewerId,
            isPresent: present,
            location: point,
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not save your answer. Check your connection and proximity to the flag.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<DangerReport?>(
    stream: _report,
    initialData: widget.initialReport,
    builder: (context, snapshot) {
      final report = snapshot.data;
      if (report == null) {
        return AlertDialog(
          title: const AppText('Report details'),
          content: snapshot.connectionState == ConnectionState.waiting
              ? const SizedBox(
                  height: 40,
                  child: Center(child: CircularProgressIndicator()),
                )
              : AppText(
                  snapshot.hasError
                      ? 'Could not load report details. Check your connection and retry.'
                      : 'This report is no longer available.',
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const AppText('Close'),
            ),
          ],
        );
      }
      final active = report.isActive(widget.now?.call() ?? DateTime.now());
      _scheduleExpiry(report);
      return AlertDialog(
        icon: Icon(
          report.type.icon,
          color: report.isPossiblyIncorrect ? Colors.grey : report.type.color,
        ),
        title: AppText('Reported: ${report.type.label}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (report.isPossiblyIncorrect)
                const AppText(
                  'Possibly incorrect report',
                  key: Key('possible-wrong-report'),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.grey,
                  ),
                ),
              AppText(
                'Community report — not independently verified. The ${report.radiusMeters.round()} m circle is an advisory area, not an exact danger boundary.',
              ),
              if (!report.isRemoved && widget.viewerId == report.reporterId)
                TextButton.icon(
                  icon: const Icon(Icons.radar),
                  label: const AppText('Edit flag radius'),
                  onPressed: _sending
                      ? null
                      : () async {
                          final value = await chooseRadius(
                            context,
                            'Flag radius',
                            report.radiusMeters,
                          );
                          if (value == null || !mounted) return;
                          setState(() {
                            _sending = true;
                            _error = null;
                          });
                          try {
                            await widget.service.setReportRadius(
                              report.id,
                              value,
                            );
                          } catch (_) {
                            if (mounted) {
                              setState(
                                () => _error =
                                    'Could not save radius. Try again.',
                              );
                            }
                          } finally {
                            if (mounted) setState(() => _sending = false);
                          }
                        },
                ),
              const SizedBox(height: 12),
              Text(
                context.tr(
                  'Reported at: ${reportTime(report.createdAt, includeSeconds: true)}',
                ),
                key: const Key('report-created-at'),
              ),
              if (report.extensionCount > 0) ...[
                Text(
                  context.tr(
                    'Last confirmed at: ${reportTime(report.confirmedAt, includeSeconds: true)}',
                  ),
                  key: const Key('report-confirmed-at'),
                ),
                AppText('Extensions: ${report.extensionCount}'),
              ],
              Text(
                context.tr(
                  'Expires: ${reportTime(report.expiresAt, includeSeconds: true)}',
                ),
                key: const Key('report-expires-at'),
              ),
              AppText(
                report.isRemoved
                    ? 'Removed'
                    : active
                    ? 'Active'
                    : 'Expired',
              ),
              const AppText(
                'Times are shown in your device’s local time.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 16),
              const AppText(
                'Details',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                report.details.isEmpty
                    ? context.tr('No additional details provided.')
                    : report.details,
                key: const Key('report-description'),
              ),
              const Divider(height: 28),
              if (!report.isRemoved && widget.viewerId.isNotEmpty)
                ReportMediaButton(
                  reportId: report.id,
                  canAdd: widget.viewerId == report.reporterId,
                ),
              const AppText(
                'Is this event still happening?',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              AppText(
                'Yes: ${report.presentVotes} · No: ${report.absentVotes}',
              ),
              const AppText(
                'At least 10 answers and 70% No will fade the flag as possibly incorrect. This does not confirm the area is safe.',
              ),
              if (active &&
                  !snapshot.hasError &&
                  widget.viewerId.isNotEmpty &&
                  report.reporterId != widget.viewerId)
                StreamBuilder<Map<String, dynamic>?>(
                  stream: _vote,
                  builder: (context, vote) {
                    final answered =
                        vote.data?['round'] == report.extensionCount;
                    final ready =
                        vote.connectionState != ConnectionState.waiting &&
                        !vote.hasError;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (answered)
                          const AppText(
                            'You have answered for this reporting period.',
                          )
                        else ...[
                          const AppText(
                            'Nearby users can answer once. Voting saves one private location check; it is not shown to other users.',
                          ),
                          if (vote.hasError)
                            const AppText(
                              'Could not load your answer. Reopen this report to retry.',
                            ),
                          Wrap(
                            spacing: 10,
                            children: [
                              FilledButton(
                                key: const Key('survey-yes'),
                                onPressed:
                                    ready && !_sending && widget.locate != null
                                    ? () => _answer(true)
                                    : null,
                                child: const AppText('Yes, still here'),
                              ),
                              OutlinedButton(
                                key: const Key('survey-no'),
                                onPressed:
                                    ready && !_sending && widget.locate != null
                                    ? () => _answer(false)
                                    : null,
                                child: const AppText('No, no longer here'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    );
                  },
                ),
              if (_sending) const LinearProgressIndicator(),
              if (_error != null)
                AppText(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (snapshot.hasError)
                const AppText(
                  'Live report updates are unavailable. Reopen this report to retry.',
                ),
            ],
          ),
        ),
        actions: [
          if (report.reporterId == widget.viewerId && !report.isRemoved)
            RemoveReportButton(
              service: widget.service,
              reporterId: widget.viewerId,
              report: report,
              onRemoved: () => Navigator.pop(context),
            ),
          if (widget.onViewMap != null)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                widget.onViewMap!();
              },
              icon: const Icon(Icons.map_outlined),
              label: const AppText('View report on map'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const AppText('Close'),
          ),
        ],
      );
    },
  );
}
