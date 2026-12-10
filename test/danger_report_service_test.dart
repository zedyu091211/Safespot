// Firestore's public interfaces are implemented only as narrow recording fakes.
// ignore_for_file: subtype_of_sealed_class, must_be_immutable

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/reports/danger_report_service.dart';

typedef _Data = Map<String, dynamic>;

class _Firestore extends Fake implements FirebaseFirestore {
  final collectionFake = _Collection();
  final users = _Collection('users');
  final organizations = _Collection('organizations');
  final transaction = _Transaction();
  int attempts = 1;
  int transactions = 0;
  Object? failure;

  @override
  CollectionReference<_Data> collection(String path) {
    if (path == 'users') return users;
    if (path == 'organizations') return organizations;
    expect(path, FirebaseDangerReportService.collectionPath);
    return collectionFake;
  }

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    transactions++;
    if (failure != null) throw failure!;
    for (var i = 1; i < attempts; i++) {
      await handler(transaction);
    }
    return handler(transaction);
  }
}

class _Collection extends Fake implements CollectionReference<_Data> {
  _Collection([this.path = 'dangerReports']);
  @override
  final String path;
  final events = StreamController<QuerySnapshot<_Data>>.broadcast(sync: true);
  final calls = <Invocation>[];
  int generatedIds = 0;

  @override
  DocumentReference<_Data> doc([String? path]) =>
      _Reference(path ?? 'new-${generatedIds++}', this.path);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add(invocation);
    if (invocation.memberName == #where || invocation.memberName == #orderBy) {
      return this;
    }
    if (invocation.memberName == #snapshots) return events.stream;
    return super.noSuchMethod(invocation);
  }
}

class _Reference extends Fake implements DocumentReference<_Data> {
  _Reference(this.id, [this.parentPath = 'dangerReports']);
  final String parentPath;
  @override
  String get path => '$parentPath/$id';
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection('${this.path}/$path');
  @override
  final String id;
}

class _Transaction extends Fake implements Transaction {
  _Data? current;
  _Data? profile;
  _Data? vote;
  final reads = <String>[];
  final creates = <_Data>[];
  final updates = <Map<Object, Object?>>[];

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> reference,
  ) async {
    reads.add(reference.id);
    final data = reference.path.startsWith('users/')
        ? profile
        : reference.path.contains('/votes/')
        ? vote
        : current;
    return (data == null
            ? _MissingDocument(reference.id)
            : _Document(reference.id, data))
        as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(
    DocumentReference<T> reference,
    T data, [
    SetOptions? options,
  ]) {
    creates.add(data as _Data);
    return this;
  }

  @override
  Transaction update(DocumentReference reference, Map<Object, Object?> data) {
    updates.add(data);
    return this;
  }
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata({this.isFromCache = false, this.hasPendingWrites = false});
  @override
  final bool isFromCache;
  @override
  final bool hasPendingWrites;
}

class _MissingDocument extends Fake implements DocumentSnapshot<_Data> {
  _MissingDocument(this.id);
  @override
  final String id;
  @override
  bool get exists => false;
  @override
  _Data? data() => null;
}

class _Document extends Fake implements QueryDocumentSnapshot<_Data> {
  _Document(this.id, this.value, {bool pending = false})
    : metadata = _Metadata(hasPendingWrites: pending);
  @override
  final String id;
  final _Data? value;
  @override
  bool get exists => value != null;
  @override
  final SnapshotMetadata metadata;
  @override
  _Data data() => value!;
}

class _Snapshot extends Fake implements QuerySnapshot<_Data> {
  _Snapshot(this.docs, {bool cached = false, bool pending = false})
    : metadata = _Metadata(isFromCache: cached, hasPendingWrites: pending);
  @override
  final List<QueryDocumentSnapshot<_Data>> docs;
  @override
  final SnapshotMetadata metadata;
}

_Data _reportData({
  String owner = 'owner',
  LatLng location = const LatLng(0, 0),
  DateTime? confirmed,
}) {
  final time =
      confirmed ?? DateTime.now().toUtc().subtract(const Duration(minutes: 5));
  return DangerReport(
    id: 'report',
    reporterId: owner,
    type: IncidentType.fire,
    location: location,
    createdAt: time,
    confirmedAt: time,
  ).toMap();
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  late _Firestore firestore;
  late FirebaseDangerReportService service;
  setUp(() {
    firestore = _Firestore();
    service = FirebaseDangerReportService(firestore);
  });
  tearDown(() => firestore.collectionFake.events.close());

  test('creation reads and sets online with a stable reference across transaction retries', () async {
    firestore.attempts = 2;
    final id = await service.createReport(
      reporterId: 'owner',
      type: IncidentType.fight,
      location: const LatLng(1, 2),
    );
    expect(id, 'new-0');
    expect(firestore.collectionFake.generatedIds, 1);
    expect(firestore.transaction.reads, ['new-0', 'owner', 'new-0', 'owner']);
    expect(firestore.transaction.creates, hasLength(2));
    expect(
      firestore.transaction.creates.first['confirmedAt'],
      FieldValue.serverTimestamp(),
    );
    expect(firestore.transaction.creates.first['extensionCount'], 0);
  });

  test('offline creation fails without a queued document write', () async {
    firestore.failure = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'unavailable',
    );
    await expectLater(
      service.createReport(
        reporterId: 'owner',
        type: IncidentType.fire,
        location: const LatLng(0, 0),
      ),
      throwsA(isA<FirebaseException>()),
    );
    expect(firestore.transaction.creates, isEmpty);
  });

  test('report and organization alert are written atomically from the current membership', () async {
    firestore.transaction.profile = {'organizationId': 'school-a'};
    await service.createReport(
      reporterId: 'student',
      type: IncidentType.fight,
      location: const LatLng(1, 2),
      details: 'Near the crossing',
    );
    expect(firestore.transactions, 1);
    expect(firestore.transaction.creates, hasLength(2));
    final report = firestore.transaction.creates[0];
    final alert = firestore.transaction.creates[1];
    expect(report['organizationId'], 'school-a');
    expect(alert, {
      'reportId': 'new-0',
      'reporterId': 'student',
      'organizationId': 'school-a',
      'incidentType': 'fight',
      'details': report['details'],
      'location': report['location'],
      'createdAt': FieldValue.serverTimestamp(),
    });
  });

  test(
    'invalid writes fail before allocating documents or starting transactions',
    () async {
      await expectLater(
        service.createReport(
          reporterId: '',
          type: IncidentType.fire,
          location: const LatLng(0, 0),
        ),
        throwsArgumentError,
      );
      await expectLater(
        service.extendReport(reportId: 'x/y', reporterId: 'owner'),
        throwsArgumentError,
      );
      await expectLater(
        service.removeReport(reportId: 'x/y', reporterId: 'owner'),
        throwsArgumentError,
      );
      expect(firestore.transactions, 0);
      expect(firestore.collectionFake.generatedIds, 0);
    },
  );

  test(
    'renewal updates confirmation and round and resets survey counters',
    () async {
      firestore.transaction.current = {..._reportData(), 'extensionCount': 7};
      await service.extendReport(reportId: 'report', reporterId: 'owner');
      expect(firestore.transaction.reads, ['report']);
      expect(firestore.transaction.updates.single, {
        'confirmedAt': FieldValue.serverTimestamp(),
        'extensionCount': 8,
        'presentVotes': 0,
        'absentVotes': 0,
      });
    },
  );

  test(
    'survey answer and its aggregate count are written atomically',
    () async {
      firestore.transaction.current = _reportData();
      await service.answerSurvey(
        reportId: 'report',
        userId: 'voter',
        isPresent: false,
        location: const LatLng(0, 0),
      );
      expect(firestore.transaction.reads, ['report', 'voter']);
      expect(firestore.transaction.creates.single['isPresent'], false);
      expect(
        firestore.transaction.creates.single['voterLocation'],
        const GeoPoint(0, 0),
      );
      expect(firestore.transaction.updates.single, {
        'presentVotes': 0,
        'absentVotes': 1,
      });
    },
  );

  test(
    'survey rejects repeated, self, remote and closed-report answers',
    () async {
      firestore.transaction.current = _reportData();
      firestore.transaction.vote = {'round': 0};
      await expectLater(
        service.answerSurvey(
          reportId: 'report',
          userId: 'voter',
          isPresent: true,
          location: const LatLng(0, 0),
        ),
        throwsStateError,
      );
      firestore.transaction.vote = null;
      await expectLater(
        service.answerSurvey(
          reportId: 'report',
          userId: 'owner',
          isPresent: true,
          location: const LatLng(0, 0),
        ),
        throwsStateError,
      );
      await expectLater(
        service.answerSurvey(
          reportId: 'report',
          userId: 'voter',
          isPresent: true,
          location: const LatLng(1, 0),
        ),
        throwsStateError,
      );
      firestore.transaction.current!['removedAt'] = Timestamp.now();
      await expectLater(
        service.answerSurvey(
          reportId: 'report',
          userId: 'voter',
          isPresent: true,
          location: const LatLng(0, 0),
        ),
        throwsStateError,
      );
      expect(firestore.transaction.creates, isEmpty);
      expect(firestore.transaction.updates, isEmpty);
    },
  );

  test('renewal rejects missing and other-user reports', () async {
    await expectLater(
      service.extendReport(reportId: 'missing', reporterId: 'owner'),
      throwsStateError,
    );
    firestore.transaction.current = _reportData(owner: 'someone-else');
    await expectLater(
      service.extendReport(reportId: 'report', reporterId: 'owner'),
      throwsStateError,
    );
    expect(firestore.transaction.updates, isEmpty);
  });

  test('owner removal changes only the server removal timestamp, even for legacy reports', () async {
    firestore.transaction.current = {..._reportData(), 'radiusMeters': 200};
    await service.removeReport(reportId: 'report', reporterId: 'owner');
    expect(firestore.transaction.reads, ['report']);
    expect(firestore.transaction.updates.single, {
      'removedAt': FieldValue.serverTimestamp(),
    });
  });

  test(
    'removal rejects other users, missing reports and offline requests',
    () async {
      await expectLater(
        service.removeReport(reportId: 'missing', reporterId: 'owner'),
        throwsStateError,
      );
      firestore.transaction.current = _reportData(owner: 'another-user');
      await expectLater(
        service.removeReport(reportId: 'report', reporterId: 'owner'),
        throwsStateError,
      );
      firestore.failure = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      await expectLater(
        service.removeReport(reportId: 'report', reporterId: 'owner'),
        throwsA(isA<FirebaseException>()),
      );
      expect(firestore.transaction.updates, isEmpty);
    },
  );

  test('removal is idempotent and removed records cannot be renewed', () async {
    firestore.transaction.current = {
      ..._reportData(),
      'removedAt': Timestamp.now(),
    };
    await service.removeReport(reportId: 'report', reporterId: 'owner');
    expect(firestore.transaction.updates, isEmpty);
    await expectLater(
      service.extendReport(reportId: 'report', reporterId: 'owner'),
      throwsStateError,
    );
  });

  test(
    'removed reports vanish from live areas but remain in history',
    () async {
      final data = {..._reportData(), 'removedAt': Timestamp.now()};
      final areaValues = <List<DangerReport>>[];
      final area = service
          .watchArea(ReportArea(south: -1, west: -1, north: 1, east: 1))
          .listen(areaValues.add);
      await _settle();
      firestore.collectionFake.events.add(
        _Snapshot([_Document('removed', data)]),
      );
      await _settle();
      expect(areaValues.last, isEmpty);
      await area.cancel();
      final historyValues = <List<DangerReport>>[];
      final history = service.watchMine('owner').listen(historyValues.add);
      firestore.collectionFake.events.add(
        _Snapshot([_Document('removed', data)]),
      );
      expect(historyValues.single.single.isRemoved, isTrue);
      await history.cancel();
    },
  );

  test('the recent place feed keeps expired flags for 24 hours and excludes removed or older reports', () async {
    final rows = <List<DangerReport>>[];
    final subscription = service
        .watchArea(
          ReportArea(south: -90, north: 90, west: -180, east: 180),
          window: const Duration(hours: 24),
        )
        .listen(rows.add);
    await _settle();
    final yesterday = DateTime.now().subtract(const Duration(hours: 25));
    final recent = DateTime.now().subtract(const Duration(hours: 2));
    firestore.collectionFake.events.add(
      _Snapshot([
        _Document('expired', _reportData(confirmed: recent)),
        _Document('old', _reportData(confirmed: yesterday)),
        _Document('removed', {
          ..._reportData(confirmed: recent),
          'removedAt': Timestamp.now(),
        }),
      ]),
    );
    await _settle();
    expect(rows.last.map((r) => r.id), ['expired']);
    await subscription.cancel();
  });

  test('viewport query combines a complete padded grid cover and recent confirmation cutoff', () async {
    final area = ReportArea(south: 0, west: 0, north: 0.01, east: 0.01);
    final values = <List<DangerReport>>[];
    final subscription = service.watchArea(area).listen(values.add);
    await _settle();
    final calls = firestore.collectionFake.calls;
    final filters = calls.where((call) => call.memberName == #where).toList();
    expect(filters, hasLength(2));
    expect(filters[0].positionalArguments, ['indexCells']);
    expect(
      filters[0].namedArguments[#arrayContainsAny],
      ReportGrid.coveringCells(
        area.paddedByMeters(DangerReport.maxRadiusMeters),
      ),
    );
    expect(filters[1].positionalArguments, ['confirmedAt']);
    final cutoff = filters[1].namedArguments[#isGreaterThan] as Timestamp;
    expect(
      DateTime.now().difference(cutoff.toDate()).inSeconds,
      inInclusiveRange(3599, 3601),
    );
    firestore.collectionFake.events.add(
      _Snapshot([
        _Document(
          'touching-circle',
          _reportData(location: const LatLng(-0.00005, 0)),
        ),
        _Document('outside', _reportData(location: const LatLng(40, 40))),
        _Document(
          'expired',
          _reportData(
            confirmed: DateTime.now().subtract(const Duration(hours: 2)),
          ),
        ),
      ]),
    );
    await _settle();
    expect(values.single.map((report) => report.id), ['touching-circle']);
    await subscription.cancel();
  });

  test('cache-only empty snapshots raise unavailable and never emit a safe empty area', () async {
    final values = <List<DangerReport>>[];
    final errors = <Object>[];
    final subscription = service
        .watchArea(ReportArea(south: -1, west: -1, north: 1, east: 1))
        .listen(values.add, onError: errors.add);
    await _settle();
    firestore.collectionFake.events.add(_Snapshot([], cached: true));
    await _settle();
    expect(values, isEmpty);
    expect(
      errors.single,
      isA<FirebaseException>().having((e) => e.code, 'code', 'unavailable'),
    );
    firestore.collectionFake.events.add(
      _Snapshot([_Document('live', _reportData())]),
    );
    await _settle();
    expect(values.single.single.id, 'live');
    firestore.collectionFake.events.add(_Snapshot([], cached: true));
    await _settle();
    expect(values, hasLength(1));
    firestore.collectionFake.events.add(_Snapshot([]));
    await _settle();
    expect(values.last, isEmpty);
    await subscription.cancel();
  });

  test(
    'history includes expired reports and withholds unconfirmed writes',
    () async {
      final values = <List<DangerReport>>[];
      final subscription = service.watchMine('owner').listen(values.add);
      firestore.collectionFake.events.add(
        _Snapshot([
          _Document(
            'old',
            _reportData(
              confirmed: DateTime.now().subtract(const Duration(days: 2)),
            ),
          ),
          _Document('unresolved', {..._reportData(), 'confirmedAt': null}),
          _Document('pending', _reportData(), pending: true),
        ]),
      );
      expect(values.single.map((report) => report.id), ['old']);
      final filters = firestore.collectionFake.calls
          .where((call) => call.memberName == #where)
          .toList();
      expect(filters.single.positionalArguments, ['reporterId']);
      expect(filters.single.namedArguments[#isEqualTo], 'owner');
      await subscription.cancel();
    },
  );

  test(
    'stationary live reports expire without another Firestore event',
    () async {
      final values = <List<DangerReport>>[];
      final subscription = service
          .watchArea(ReportArea(south: -1, west: -1, north: 1, east: 1))
          .listen(values.add);
      await _settle();
      firestore.collectionFake.events.add(
        _Snapshot([
          _Document(
            'expiring',
            _reportData(
              confirmed: DateTime.now()
                  .subtract(DangerReport.lifetime)
                  .add(const Duration(milliseconds: 150)),
            ),
          ),
        ]),
      );
      await _settle();
      expect(values.single.single.id, 'expiring');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(values.last, isEmpty);
      await subscription.cancel();
    },
  );

  test('expiration during an outage does not clear unavailable with an empty success', () async {
    final values = <List<DangerReport>>[];
    final subscription = service
        .watchArea(ReportArea(south: -1, west: -1, north: 1, east: 1))
        .listen(values.add, onError: (Object _) {});
    await _settle();
    firestore.collectionFake.events.add(
      _Snapshot([
        _Document(
          'expiring',
          _reportData(
            confirmed: DateTime.now()
                .subtract(DangerReport.lifetime)
                .add(const Duration(milliseconds: 150)),
          ),
        ),
      ]),
    );
    firestore.collectionFake.events.add(_Snapshot([], cached: true));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(values, hasLength(1));
    await subscription.cancel();
  });
}
