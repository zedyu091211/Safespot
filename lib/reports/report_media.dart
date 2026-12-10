import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';

const maxReportAttachments = 3;
const maxReportMediaBytes = 6 * 1024 * 1024;
const _partSize = 512 * 1024;

class MediaProblem implements Exception {
  const MediaProblem(this.message);
  final String message;
}

class PickedReportMedia {
  PickedReportMedia._(this.name, this.bytes, this.mime)
    : digest = sha256.convert(bytes).toString();

  final String name;
  final Uint8List bytes;
  final String mime;
  final String digest;

  static Future<PickedReportMedia?> pick() async {
    const group = XTypeGroup(
      label: 'JPEG, PNG, MP4, MOV',
      extensions: ['jpg', 'jpeg', 'png', 'mp4', 'mov'],
      mimeTypes: ['image/jpeg', 'image/png', 'video/mp4', 'video/quicktime'],
      uniformTypeIdentifiers: [
        'public.jpeg',
        'public.png',
        'public.mpeg-4',
        'com.apple.quicktime-movie',
      ],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return null;
    validateSize(await file.length());
    return fromBytes(file.name, await file.readAsBytes());
  }

  static void validateSize(int size) {
    if (size <= 0 || size > maxReportMediaBytes) {
      throw const MediaProblem('Choose a nonempty file up to 6 MiB.');
    }
  }

  static PickedReportMedia fromBytes(String name, Uint8List bytes) {
    validateSize(bytes.length);
    final mime = detectMime(bytes);
    if (mime == null) {
      throw const MediaProblem('Choose a JPEG, PNG, MP4 or MOV file.');
    }
    return PickedReportMedia._(name, bytes, mime);
  }

  static String? detectMime(Uint8List bytes) {
    bool startsWith(List<int> header) =>
        bytes.length >= header.length &&
        Iterable<int>.generate(header.length)
            .every((i) => bytes[i] == header[i]);
    if (startsWith([0xff, 0xd8, 0xff])) return 'image/jpeg';
    if (startsWith([137, 80, 78, 71, 13, 10, 26, 10])) return 'image/png';
    if (bytes.length >= 16 && String.fromCharCodes(bytes, 4, 8) == 'ftyp') {
      final brand = String.fromCharCodes(bytes, 8, 12);
      if (brand == 'qt  ') return 'video/quicktime';
      if (RegExp(r'^(isom|iso[2-9]|mp4[12]|avc1|M4V |MSNV|dash)$')
          .hasMatch(brand)) {
        return 'video/mp4';
      }
    }
    return null;
  }
}

class ReportAttachment {
  const ReportAttachment(this.slot, this.mime, this.size, this.digest);
  final String slot;
  final String mime;
  final int size;
  final String digest;
  bool get isVideo => mime.startsWith('video/');
  String get extension => switch (mime) {
    'image/jpeg' => 'jpg',
    'image/png' => 'png',
    'video/quicktime' => 'mov',
    _ => 'mp4',
  };
}

class ReportMediaService {
  const ReportMediaService();

  CollectionReference<Map<String, dynamic>> _attachments(String reportId) =>
      FirebaseFirestore.instance
          .collection('dangerReports')
          .doc(reportId)
          .collection('attachments');

  Stream<List<ReportAttachment>> watch(String reportId) =>
      _attachments(reportId).snapshots().map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            ReportAttachment(
              doc.id,
              doc.get('mime') as String,
              doc.get('size') as int,
              doc.get('digest') as String,
            ),
        ],
      );

  Future<void> upload(String reportId, PickedReportMedia media) async {
    final collection = _attachments(reportId);
    await FirebaseFirestore.instance.runTransaction((tx) async {
      DocumentReference<Map<String, dynamic>>? slot;
      for (var i = 0; i < maxReportAttachments; i++) {
        final ref = collection.doc('$i');
        final existing = await tx.get(ref);
        if (existing.data()?['digest'] == media.digest) return;
        if (!existing.exists) {
          slot = ref;
          break;
        }
      }
      if (slot == null) {
        throw const MediaProblem('This report already has 3 attachments.');
      }
      tx.set(slot, {
        'mime': media.mime,
        'size': media.bytes.length,
        'digest': media.digest,
        'createdAt': FieldValue.serverTimestamp(),
      });
      for (var start = 0; start < media.bytes.length; start += _partSize) {
        final position = start ~/ _partSize;
        final end = math.min(start + _partSize, media.bytes.length);
        tx.set(slot.collection('mediaParts').doc('$position'), {
          'position': position,
          'payload': Blob(Uint8List.sublistView(media.bytes, start, end)),
        });
      }
    }, timeout: const Duration(seconds: 45));
  }

  Future<Uint8List> download(String reportId, ReportAttachment item) async {
    PickedReportMedia.validateSize(item.size);
    final parts = _attachments(reportId)
        .doc(item.slot)
        .collection('mediaParts');
    final count = (item.size + _partSize - 1) ~/ _partSize;
    final docs = await Future.wait([
      for (var i = 0; i < count; i++)
        parts.doc('$i').get(const GetOptions(source: Source.server)),
    ]).timeout(const Duration(seconds: 30));
    final bytes = BytesBuilder(copy: false);
    for (final doc in docs) {
      bytes.add((doc.get('payload') as Blob).bytes);
    }
    final result = bytes.takeBytes();
    if (result.length != item.size ||
        sha256.convert(result).toString() != item.digest ||
        PickedReportMedia.detectMime(result) != item.mime) {
      throw const MediaProblem('This attachment could not be opened.');
    }
    return result;
  }
}
