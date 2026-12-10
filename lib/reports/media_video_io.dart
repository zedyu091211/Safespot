import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

Future<(VideoPlayerController, Future<void> Function())> prepareVideo(
  Uint8List bytes,
  String mime,
) async {
  final cache = await getTemporaryDirectory();
  final dir = await cache.createTemp('report-preview-');
  final file = File(
    '${dir.path}/clip.${mime == 'video/quicktime' ? 'mov' : 'mp4'}',
  );
  Future<void> clean() async {
    if (await file.exists()) await file.delete();
    if (await dir.exists()) await dir.delete();
  }

  try {
    await file.writeAsBytes(bytes);
    return (VideoPlayerController.file(file), clean);
  } catch (_) {
    await clean();
    rethrow;
  }
}
