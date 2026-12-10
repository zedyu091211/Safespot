import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/reports/danger_report_service.dart';
import 'package:myapp/reports/report_media.dart';
import 'package:myapp/reports/report_media_dialog.dart';
import 'package:myapp/reports/report_screens.dart';

final photo = PickedReportMedia.fromBytes(
  'photo.png',
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aEsoAAAAASUVORK5CYII=',
  ),
);

class _Reports extends Fake implements DangerReportService {
  int creates = 0;
  @override
  Future<String> createReport({
    required String reporterId,
    required IncidentType type,
    required LatLng location,
    String details = '',
    double radiusMeters = DangerReport.defaultRadiusMeters,
  }) async {
    return 'flag-${++creates}';
  }
}

class _Media extends Fake implements ReportMediaService {
  bool fail = false;
  final uploads = <String>[];
  final updates = StreamController<List<ReportAttachment>>.broadcast();
  var items = <ReportAttachment>[];
  int downloads = 0;
  @override
  Stream<List<ReportAttachment>> watch(String id) async* {
    yield items;
    yield* updates.stream;
  }

  @override
  Future<void> upload(String id, PickedReportMedia file) async {
    uploads.add(id);
    if (fail) throw StateError('upload unavailable');
    items = [ReportAttachment('0', file.mime, file.bytes.length, file.digest)];
    updates.add(items);
  }

  @override
  Future<Uint8List> download(String id, ReportAttachment item) async {
    downloads++;
    return photo.bytes;
  }
}

void main() {
  test('validates file signatures, including MP4 and MOV, and checks the size before loading', () {
    Uint8List clip(String brand) => Uint8List.fromList([
      0,
      0,
      0,
      24,
      ...'ftyp'.codeUnits,
      ...brand.codeUnits,
      0,
      0,
      0,
      0,
    ]);
    expect(
      PickedReportMedia.fromBytes('clip.mp4', clip('mp42')).mime,
      'video/mp4',
    );
    expect(
      PickedReportMedia.fromBytes('clip.mov', clip('qt  ')).mime,
      'video/quicktime',
    );
    expect(
      () => PickedReportMedia.fromBytes('fake.mp4', clip('avif')),
      throwsA(isA<MediaProblem>()),
    );
    expect(
      () => PickedReportMedia.fromBytes('fake.jpg', Uint8List(10)),
      throwsA(isA<MediaProblem>()),
    );
    expect(
      () => PickedReportMedia.validateSize(0),
      throwsA(isA<MediaProblem>()),
    );
    expect(
      () => PickedReportMedia.validateSize(6291457),
      throwsA(isA<MediaProblem>()),
    );
    PickedReportMedia.validateSize(6291456);
  });

  testWidgets('a failed photo upload retries on the same published flag', (
    tester,
  ) async {
    final reports = _Reports();
    final media = _Media()..fail = true;
    addTearDown(media.updates.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Open'),
              onPressed: () => showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => ReportComposerSheet(
                  service: reports,
                  reporterId: 'owner',
                  location: const LatLng(1, 1),
                  mediaService: media,
                  pickMedia: () async => photo,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Open'));
    await tap(find.byKey(const Key('incident-other')));
    await tap(find.text('Add photo or video (optional)'));
    expect(find.text('photo.png'), findsOneWidget);
    await tap(find.byKey(const Key('publish-report')));
    expect(find.text('Your flag is published.'), findsOneWidget);
    expect(find.text('Add later in My reports'), findsOneWidget);
    media.fail = false;
    await tap(find.text('Retry upload'));
    expect(reports.creates, 1);
    expect(media.uploads, ['flag-1', 'flag-1']);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets(
    'reporter adds later and another viewer opens the photo on demand',
    (tester) async {
      final media = _Media();
      addTearDown(media.updates.close);
      Widget app(bool owner) => MaterialApp(
        home: Scaffold(
          body: ReportMediaDialog(
            key: ValueKey(owner),
            reportId: 'flag',
            canAdd: owner,
            service: media,
            pick: () async => photo,
          ),
        ),
      );
      await tester.pumpWidget(app(true));
      await tester.pumpAndSettle();
      expect(find.text('No attachments yet.'), findsOneWidget);
      await tester.tap(find.text('Add photo or video'));
      await tester.pumpAndSettle();
      expect(media.uploads, ['flag']);
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      expect(find.text('Add photo or video'), findsNothing);
      expect(media.downloads, 0);
      await tester.tap(find.text('Photo 1'));
      await tester.pumpAndSettle();
      expect(media.downloads, 1);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
