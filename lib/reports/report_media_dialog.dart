import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../l10n/app_language.dart';
import 'media_video_io.dart'
    if (dart.library.js_interop) 'media_video_web.dart';
import 'report_media.dart';

const mediaGuidance =
    'JPEG, PNG, MP4 or MOV · Up to 6 MiB each. Avoid showing faces or personal details.';
String mediaError(Object e) => e is MediaProblem
    ? e.message
    : 'Could not upload the attachment. Check your connection and try again.';

class ReportMediaButton extends StatelessWidget {
  const ReportMediaButton({
    super.key,
    required this.reportId,
    required this.canAdd,
  });
  final String reportId;
  final bool canAdd;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.perm_media_outlined),
    label: AppText(canAdd ? 'View or add attachments' : 'View attachments'),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => ReportMediaDialog(reportId: reportId, canAdd: canAdd),
    ),
  );
}

class ReportMediaDialog extends StatefulWidget {
  const ReportMediaDialog({
    super.key,
    required this.reportId,
    required this.canAdd,
    this.service = const ReportMediaService(),
    this.pick = PickedReportMedia.pick,
  });
  final String reportId;
  final bool canAdd;
  final ReportMediaService service;
  final Future<PickedReportMedia?> Function() pick;
  @override
  State<ReportMediaDialog> createState() => _ReportMediaDialogState();
}

class _ReportMediaDialogState extends State<ReportMediaDialog> {
  late final _items = widget.service.watch(widget.reportId);
  PickedReportMedia? _pending;
  String? _error;
  bool _busy = false;

  Future<void> _add() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _pending ??= await widget.pick();
      if (_pending == null || !mounted) return;
      await widget.service.upload(widget.reportId, _pending!);
      _pending = null;
    } catch (e) {
      if (mounted) setState(() => _error = mediaError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const AppText('Report attachments'),
    content: StreamBuilder<List<ReportAttachment>>(
      stream: _items,
      builder: (context, snapshot) {
        final items = snapshot.data ?? [];
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (snapshot.hasError)
                const AppText('Could not load attachments. Reopen to retry.')
              else if (!snapshot.hasData)
                const LinearProgressIndicator()
              else if (items.isEmpty)
                const AppText('No attachments yet.'),
              for (final item in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item.isVideo
                        ? Icons.play_circle_outline
                        : Icons.photo_outlined,
                  ),
                  title: AppText(
                    '${item.isVideo ? 'Video' : 'Photo'} ${int.parse(item.slot) + 1}',
                  ),
                  subtitle: Text(
                    '${(item.size / (1024 * 1024)).toStringAsFixed(2)} MiB',
                  ),
                  onTap: _busy
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => _Preview(
                            reportId: widget.reportId,
                            item: item,
                            service: widget.service,
                          ),
                        ),
                ),
              if (widget.canAdd &&
                  snapshot.hasData &&
                  !snapshot.hasError &&
                  items.length < maxReportAttachments) ...[
                const SizedBox(height: 12),
                const AppText(mediaGuidance),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _add,
                  icon: const Icon(Icons.attach_file),
                  label: AppText(
                    _pending == null ? 'Add photo or video' : 'Retry upload',
                  ),
                ),
              ],
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                AppText(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        );
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const AppText('Close'),
      ),
    ],
  );
}

class _Preview extends StatefulWidget {
  const _Preview({
    required this.reportId,
    required this.item,
    required this.service,
  });
  final String reportId;
  final ReportAttachment item;
  final ReportMediaService service;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  VideoPlayerController? _player;
  Future<void> Function()? _clean;
  late final _load = _prepare();
  bool get _desktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  Future<Uint8List> _prepare() async {
    final bytes = await widget.service.download(widget.reportId, widget.item);
    if (mounted && widget.item.isVideo && !_desktop) {
      final (player, clean) = await prepareVideo(bytes, widget.item.mime);
      try {
        await player.initialize().timeout(const Duration(seconds: 15));
        if (mounted) {
          _player = player;
          _clean = clean;
          return bytes;
        }
      } catch (_) {
        await player.dispose();
        await clean();
        rethrow;
      }
      await player.dispose();
      await clean();
    }
    return bytes;
  }

  @override
  void dispose() {
    final player = _player;
    if (player != null) unawaited(player.dispose().whenComplete(_clean!));
    super.dispose();
  }

  Future<void> _save(Uint8List bytes) async {
    try {
      final name = 'report-video.${widget.item.extension}';
      final location = await getSaveLocation(suggestedName: name);
      if (location != null) {
        await XFile.fromData(
          bytes,
          name: name,
          mimeType: widget.item.mime,
        ).saveTo(location.path);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: AppText('This attachment could not be opened.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: AppText(widget.item.isVideo ? 'Video' : 'Photo'),
    content: SizedBox(
      width: 460,
      child: FutureBuilder<Uint8List>(
        future: _load,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (snapshot.hasError) {
            return const AppText('This attachment could not be opened.');
          }
          if (bytes == null) return const LinearProgressIndicator();
          if (!widget.item.isVideo) {
            return InteractiveViewer(
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                cacheWidth: 1200,
                errorBuilder: (_, _, _) =>
                    const AppText('This attachment could not be opened.'),
              ),
            );
          }
          if (_desktop) {
            return OutlinedButton(
              onPressed: () => _save(bytes),
              child: const AppText('Save video to watch'),
            );
          }
          final player = _player!;
          return ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: player,
            builder: (context, value, _) {
              if (value.hasError) {
                return const AppText('This attachment could not be opened.');
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AspectRatio(
                      aspectRatio: value.aspectRatio,
                      child: VideoPlayer(player),
                    ),
                    VideoProgressIndicator(player, allowScrubbing: true),
                    IconButton(
                      tooltip: context.tr(value.isPlaying ? 'Pause' : 'Play'),
                      onPressed: value.isPlaying ? player.pause : player.play,
                      icon: Icon(
                        value.isPlaying ? Icons.pause : Icons.play_arrow,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const AppText('Close'),
      ),
    ],
  );
}
