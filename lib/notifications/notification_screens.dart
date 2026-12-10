import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/app_language.dart';
import '../reports/danger_report.dart';
import '../reports/danger_report_service.dart';
import '../reports/report_details_dialog.dart';

import 'notification_service.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({
    super.key,
    required this.notificationService,
    required this.user,
    this.onShowReportOnMap,
    this.onShowReport,
    this.reportServiceBuilder,
    this.locate,
  });

  final NotificationService notificationService;
  final User user;
  final ValueChanged<LatLng>? onShowReportOnMap;
  final ValueChanged<InboxNotification>? onShowReport;
  final DangerReportService Function()? reportServiceBuilder;
  final Future<LatLng> Function()? locate;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  late Stream<List<InboxNotification>> _inboxStream;
  Timer? _loadingTimeout;
  bool _loadingTookTooLong = false;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    _loadingTimeout?.cancel();
    _loadingTookTooLong = false;
    _inboxStream = widget.notificationService.watchInbox(widget.user.uid);
    _loadingTimeout = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _loadingTookTooLong = true);
    });
  }

  @override
  void dispose() {
    _loadingTimeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const AppText('Notifications'),
        backgroundColor: const Color(0xFF1285E8),
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<List<InboxNotification>>(
        stream: _inboxStream,
        builder: (context, snapshot) {
          if (snapshot.hasData || snapshot.hasError) _loadingTimeout?.cancel();
          if (snapshot.hasError) {
            return _MessageState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load notifications',
              message: notificationErrorMessage(snapshot.error!),
              onRetry: () => setState(_subscribe),
            );
          }
          if (!snapshot.hasData) {
            if (_loadingTookTooLong) {
              return _MessageState(
                icon: Icons.cloud_off_outlined,
                title: 'Still connecting',
                message: 'Check your connection and try again. You can go back to keep using SafeSpot.',
                onRetry: () => setState(_subscribe),
              );
            }
            return const Center(child: CircularProgressIndicator());
          }

          final notifications = snapshot.data!;
          if (notifications.isEmpty) {
            return const _MessageState(
              icon: Icons.mark_email_read_outlined,
              title: 'No notifications yet',
              message: 'SafeSpot updates will appear here.',
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: notifications.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final notification = notifications[index];
              return Card(
                color: notification.isRead
                    ? Colors.white
                    : const Color(0xFFEAF5FF),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF1285E8),
                    child: Icon(
                      notification.isRead
                          ? Icons.drafts_outlined
                          : Icons.mail_outline,
                      color: Colors.white,
                    ),
                  ),
                  title: Text(
                    notification.isReport
                        ? context.tr(notification.title)
                        : notification.title,
                    style: TextStyle(
                      fontWeight: notification.isRead
                          ? FontWeight.w500
                          : FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    '${notification.isReport ? '${_incidentLabel(context, notification.incidentType)}\n' : ''}${notification.body}\n${_formatDate(notification.createdAt)}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: true,
                  onTap: () => _openNotification(context, notification),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openNotification(
    BuildContext context,
    InboxNotification notification,
  ) async {
    // Reading a downloaded message must not wait for the server to acknowledge
    // its read receipt, which may be queued while offline.
    if (!notification.isRead) unawaited(_markAsRead(notification));

    if (notification.isReport && widget.reportServiceBuilder != null) {
      await showReportDetails(
        context: context,
        service: widget.reportServiceBuilder!(),
        reportId: notification.reportId!,
        viewerId: widget.user.uid,
        locate: widget.locate,
        onViewMap:
            notification.location == null ||
                (widget.onShowReport == null &&
                    widget.onShowReportOnMap == null)
            ? null
            : () {
                if (widget.onShowReport != null) {
                  widget.onShowReport!(notification);
                } else {
                  widget.onShowReportOnMap?.call(notification.location!);
                }
              },
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          notification.isReport
              ? context.tr(notification.title)
              : notification.title,
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (notification.isReport)
                AppText(
                  'Reported: ${_incidentLabel(context, notification.incidentType)}',
                ),
              Text(notification.body),
              const SizedBox(height: 20),
              Text(
                notification.isOrganizationReport
                    ? '${context.tr('Organization report')}\n${_formatDate(notification.createdAt)}'
                    : '${context.tr('From:')} ${notification.senderEmail}\n${_formatDate(notification.createdAt)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          if (notification.location != null && widget.onShowReportOnMap != null)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                widget.onShowReportOnMap!(notification.location!);
              },
              icon: const Icon(Icons.map_outlined),
              label: const AppText('View report on map'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const AppText('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _markAsRead(InboxNotification notification) async {
    try {
      await widget.notificationService
          .markAsRead(userId: widget.user.uid, notificationId: notification.id)
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: AppText(
            'The message is available, but its read status could not sync yet.',
          ),
        ),
      );
    }
  }
}

String _incidentLabel(BuildContext context, String? code) {
  for (final type in IncidentType.values) {
    if (type.name == code) return context.tr(type.label);
  }
  return context.tr('Other');
}

class ComposeNotificationScreen extends StatefulWidget {
  const ComposeNotificationScreen({
    super.key,
    required this.notificationService,
    required this.sender,
    required this.isSuperAdmin,
  });

  final NotificationService notificationService;
  final User sender;
  final bool isSuperAdmin;

  @override
  State<ComposeNotificationScreen> createState() =>
      _ComposeNotificationScreenState();
}

class _ComposeNotificationScreenState extends State<ComposeNotificationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  final Set<String> _selectedUserIds = {};

  Future<List<AppUserProfile>>? _usersFuture;
  NotificationAudience _audience = NotificationAudience.everyone;
  bool _isSending = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _audience = widget.isSuperAdmin
        ? NotificationAudience.everyone
        : NotificationAudience.regularAccounts;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const AppText('Send notification'),
        backgroundColor: const Color(0xFF1285E8),
        foregroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            DropdownButtonFormField<NotificationAudience>(
              initialValue: _audience,
              decoration: InputDecoration(
                labelText: context.tr('Recipients'),
                prefixIcon: const Icon(Icons.groups_outlined),
                border: const OutlineInputBorder(),
              ),
              items: NotificationAudience.values
                  .where(
                    (audience) =>
                        widget.isSuperAdmin ||
                        audience != NotificationAudience.everyone,
                  )
                  .map(
                    (audience) => DropdownMenuItem(
                      value: audience,
                      child: AppText(audience.label),
                    ),
                  )
                  .toList(growable: false),
              onChanged: _isSending
                  ? null
                  : (audience) {
                      if (audience != null) {
                        setState(() {
                          _audience = audience;
                          _errorMessage = null;
                        });
                      }
                    },
            ),
            if (_audience == NotificationAudience.selectedAccounts) ...[
              const SizedBox(height: 16),
              _buildAccountSelector(),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _titleController,
              textInputAction: TextInputAction.next,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: context.tr('Title'),
                hintText: context.tr('SafeSpot version update'),
                prefixIcon: const Icon(Icons.title),
                border: const OutlineInputBorder(),
              ),
              validator: (value) => (value?.trim().isEmpty ?? true)
                  ? context.tr('Enter a notification title')
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _bodyController,
              minLines: 5,
              maxLines: 10,
              maxLength: 1000,
              decoration: InputDecoration(
                labelText: context.tr('Message'),
                hintText: context.tr(
                  'Describe what changed in this version...',
                ),
                alignLabelWithHint: true,
                border: const OutlineInputBorder(),
              ),
              validator: (value) => (value?.trim().isEmpty ?? true)
                  ? context.tr('Enter a message')
                  : null,
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              AppText(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _isSending ? null : _send,
                icon: _isSending
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_outlined),
                label: AppText(_isSending ? 'Sending...' : 'Send notification'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountSelector() {
    return FutureBuilder<List<AppUserProfile>>(
      future: _usersFuture ??= widget.notificationService.loadUsers(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                'Could not load accounts. Check your connection and try again.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(
                onPressed: () => setState(() => _usersFuture = null),
                child: const AppText('Retry loading accounts'),
              ),
            ],
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final users = snapshot.data!;
        return Container(
          constraints: const BoxConstraints(maxHeight: 300),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFD7E0EC)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: users.length,
            itemBuilder: (context, index) {
              final user = users[index];
              return CheckboxListTile(
                value: _selectedUserIds.contains(user.uid),
                title: Text(user.label),
                subtitle: Text(
                  '${user.email}${user.isAdmin ? ' • ${context.tr('Administrator')}' : ''}',
                ),
                onChanged: _isSending
                    ? null
                    : (selected) {
                        setState(() {
                          if (selected == true) {
                            _selectedUserIds.add(user.uid);
                          } else {
                            _selectedUserIds.remove(user.uid);
                          }
                        });
                      },
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _send() async {
    if (_isSending) return;
    if (!_formKey.currentState!.validate()) return;
    if (_audience == NotificationAudience.selectedAccounts &&
        _selectedUserIds.isEmpty) {
      setState(() => _errorMessage = 'Select at least one account.');
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });

    try {
      final recipientCount = await widget.notificationService.sendNotification(
        sender: widget.sender,
        title: _titleController.text,
        body: _bodyController.text,
        audience: _audience,
        selectedUserIds: _selectedUserIds,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: AppText('Sent to $recipientCount account(s).')),
      );
      Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(
          () => _errorMessage = error is StateError ? error.message.toString() : 'Could not send this notification. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.icon,
    required this.title,
    required this.message,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 72, color: const Color(0xFF1285E8)),
            const SizedBox(height: 18),
            AppText(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            AppText(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF61708E)),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 20),
              FilledButton(onPressed: onRetry, child: const AppText('Retry')),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatDate(DateTime dateTime) {
  final local = dateTime.toLocal();
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.month}/${local.day}/${local.year} '
      '${local.hour}:$minute';
}
