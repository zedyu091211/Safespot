import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import 'organization_service.dart';
import 'organization_area_picker.dart';

class OrganizationScreen extends StatefulWidget {
  const OrganizationScreen({
    super.key,
    required this.service,
    required this.userId,
    required this.isAdmin,
    this.onFindPlaces,
  });
  final OrganizationService service;
  final String userId;
  final bool isAdmin;
  final VoidCallback? onFindPlaces;
  @override
  State<OrganizationScreen> createState() => _OrganizationScreenState();
}

class _OrganizationScreenState extends State<OrganizationScreen> {
  late Stream<List<Organization>> _organizations;
  late Stream<String?> _selection;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    _organizations = widget.service.watchOrganizations(userId: widget.userId);
    _selection = widget.service.watchSelection(widget.userId);
  }

  Future<void> _select(String? id, [Organization? place]) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service
          .selectOrganization(
            userId: widget.userId,
            organizationId: id,
            mapPlace: place,
          )
          .timeout(const Duration(seconds: 15));
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: AppText('Organization saved.')));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not save your organization. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _OrganizationNameDialog(),
    );
    if (name == null || !mounted || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await widget.service
          .createOrganization(name: name, creatorId: widget.userId)
          .timeout(const Duration(seconds: 15));
      await widget.service
          .selectOrganization(userId: widget.userId, organizationId: id)
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not save your organization. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const AppText('Organization / school'),
      actions: [
        IconButton(
          tooltip: context.tr('Retry'),
          onPressed: () => setState(_subscribe),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: StreamBuilder<List<Organization>>(
      stream: _organizations,
      builder: (context, units) => StreamBuilder<String?>(
        stream: _selection,
        builder: (context, choice) {
          final loading =
              units.connectionState == ConnectionState.waiting ||
              choice.connectionState == ConnectionState.waiting;
          final failed = units.hasError || choice.hasError;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const AppText(
                'Choose your organization',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const AppText(
                'Managers and students can choose the same school or organization.',
              ),
              const SizedBox(height: 8),
              const AppText(
                'All members receive reports in and around the organization area, even when they are elsewhere.',
              ),
              const SizedBox(height: 8),
              const AppText(
                'Joining an organization does not grant administrator access.',
              ),
              const SizedBox(height: 20),
              if (widget.onFindPlaces != null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.travel_explore),
                  label: const AppText('Find places on map'),
                  onPressed: widget.onFindPlaces,
                ),
              if (loading || _saving) const LinearProgressIndicator(),
              if (failed)
                const AppText(
                  'Could not load organizations. Check your connection and retry.',
                ),
              if (_error != null)
                AppText(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (!loading && !failed) ...[
                ListTile(
                  key: const Key('organization-none'),
                  title: const AppText('No organization'),
                  trailing: choice.data == null
                      ? const Icon(Icons.check)
                      : null,
                  onTap: _saving ? null : () => _select(null),
                ),
                if (units.data!.isEmpty && widget.onFindPlaces == null)
                  const AppText(
                    'No organizations yet. Ask a manager to add your school or organization.',
                  ),
                for (final unit in units.data!)
                  Column(
                    children: [
                      ListTile(
                        key: Key('organization-${unit.id}'),
                        leading: const Icon(Icons.school_outlined),
                        title: Text(unit.name),
                        subtitle: AppText(
                          unit.hasArea
                              ? 'Area radius: ${unit.radiusMeters!.round()} m · 100 m surroundings'
                              : 'Alert area not set. Ask a manager to set it.',
                        ),
                        trailing: unit.id == choice.data
                            ? const Icon(Icons.check)
                            : null,
                        onTap: _saving
                            ? null
                            : () => _select(
                                unit.id,
                                unit.isMapPlace ? unit : null,
                              ),
                      ),
                      if (choice.data == unit.id &&
                          (widget.isAdmin || unit.hasArea))
                        TextButton.icon(
                          key: Key('organization-area-${unit.id}'),
                          onPressed: _saving
                              ? null
                              : () => Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => OrganizationAreaPicker(
                                      organization: unit,
                                      service: widget.service,
                                      canEdit:
                                          widget.isAdmin && !unit.isMapPlace,
                                    ),
                                  ),
                                ),
                          icon: const Icon(Icons.map_outlined),
                          label: AppText(
                            (!widget.isAdmin || unit.isMapPlace)
                                ? 'View alert area'
                                : unit.hasArea
                                ? 'Edit alert area'
                                : 'Set alert area',
                          ),
                        ),
                    ],
                  ),
              ],
              if (widget.isAdmin)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: FilledButton.icon(
                    key: const Key('add-organization'),
                    onPressed: _saving ? null : _add,
                    icon: const Icon(Icons.add),
                    label: const AppText('Add organization'),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _OrganizationNameDialog extends StatefulWidget {
  const _OrganizationNameDialog();

  @override
  State<_OrganizationNameDialog> createState() =>
      _OrganizationNameDialogState();
}

class _OrganizationNameDialogState extends State<_OrganizationNameDialog> {
  final _controller = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const AppText('Add organization'),
    content: Form(
      key: _form,
      child: TextFormField(
        key: const Key('organization-name'),
        controller: _controller,
        maxLength: 100,
        autofocus: true,
        decoration: InputDecoration(labelText: context.tr('Organization name')),
        validator: (value) => (value?.trim().runes.length ?? 0) < 2
            ? context.tr('Enter an organization name (2–100 characters).')
            : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const AppText('Cancel'),
      ),
      FilledButton(
        key: const Key('create-organization'),
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, _controller.text.trim());
          }
        },
        child: const AppText('Add organization'),
      ),
    ],
  );
}
