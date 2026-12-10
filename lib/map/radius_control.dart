import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../reports/danger_report.dart';

class RadiusControl extends StatelessWidget {
  const RadiusControl({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final double value;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('${context.tr(label)} · ${value.round()} m'),
      Slider(
        value: value,
        min: DangerReport.minRadiusMeters,
        max: DangerReport.maxRadiusMeters,
        divisions: 19,
        label: '${value.round()} m',
        onChanged: onChanged,
      ),
    ],
  );
}

Future<double?> chooseRadius(
  BuildContext context,
  String label,
  double initial,
) {
  var radius = initial;
  return showDialog<double>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: AppText(label),
        content: RadiusControl(
          label: 'Radius',
          value: radius,
          onChanged: (v) => update(() => radius = v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const AppText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, radius),
            child: const AppText('Save'),
          ),
        ],
      ),
    ),
  );
}
