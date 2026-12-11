// Narrow Firestore fakes exercise the real inbox assembly and read receipts.
// ignore_for_file: subtype_of_sealed_class, must_be_immutable
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/notifications/notification_service.dart';
import 'package:myapp/reports/danger_report.dart';
import 'package:myapp/organizations/organization_service.dart';
import 'package:latlong2/latlong.dart';

typedef _Data = Map<String, dynamic>;

class _Firestore extends Fake implements FirebaseFirestore {
  final data = <String, _Data>{};
  final changes = StreamController<void>.broadcast();
  final active = <String, int>{};
  final writes = <String>[];

  @override
  CollectionReference<_Data> collection(String path) => _Collection(this, path);
  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) => handler(_Transaction(this));

  void put(String path, _Data value) {
    data[path] = value;
    changes.add(null);
  }

  Stream<T> watch<T>(String path, T Function() snapshot) {
    late StreamController<T> controller;
    StreamSubscription<void>? subscription;
    controller = StreamController<T>(
      onListen: () {
        active.update(path, (value) => value + 1, ifAbsent: () => 1);
        controller.add(snapshot());
        subscription = changes.stream.listen((_) => controller.add(snapshot()));
      },
      onCancel: () async {
        active.update(path, (value) => value - 1);
        await subscription?.cancel();
      },
    );
    return controller.stream;
  }
}

class _Transaction extends Fake implements Transaction {
  _Transaction(this.store);
  final _Firestore store;
  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> reference,
  ) async =>
      _Document(reference.path.split('/').last, store.data[reference.path])
          as DocumentSnapshot<T>;
  @override
  Transaction update(DocumentReference reference, Map<Object, Object?> data) {
    final updated = {...store.data[reference.path]!};
    for (final entry in data.entries) {
      final key = entry.key as String;
      if (entry.value is FieldValue && key == 'mapPlace') {
        updated.remove(key);
      } else {
        updated[key] = entry.value is FieldValue ? Timestamp.now() : entry.value;
      }
    }
    store.put(reference.path, updated);
    return this;
  }

  @override
  Transaction delete(DocumentReference reference) {
    store.data.remove(reference.path);
    store.changes.add(null);
    return this;
  }
  @override
  Transaction set<T>(
    DocumentReference<T> reference,
    T data, [
    SetOptions? options,
  ]) {
    store.writes.add(reference.path);
    store.put(reference.path, {
      for (final entry in (data as _Data).entries)
        entry.key: entry.value is FieldValue ? Timestamp.now() : entry.value,
    });
    return this;
  }
}

class _Collection extends Fake implements CollectionReference<_Data> {
  _Collection(this.store, this.path, [this.filters = const {}]);
  final _Firestore store;
  @override
  final String path;
  final _Data filters;

  @override
  DocumentReference<_Data> doc([String? path]) =>
      _Reference(store, '${this.path}/$path');

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #orderBy) return this;
    if (invocation.memberName == #where) {
      return _Collection(store, path, {
        ...filters,
        invocation.positionalArguments.first as String:
            invocation.namedArguments[#isEqualTo],
      });
    }
    if (invocation.memberName == #snapshots) {
      return store.watch<QuerySnapshot<_Data>>(
        path,
        () => _Snapshot([
          for (final entry in store.data.entries)
            if (entry.key.startsWith('$path/') &&
                !entry.key.substring(path.length + 1).contains('/') &&
                filters.entries.every(
                  (filter) => entry.value[filter.key] == filter.value,
                ))
              _Document(entry.key.split('/').last, entry.value),
        ]),
      );
    }
    return super.noSuchMethod(invocation);
  }
}

class _Reference extends Fake implements DocumentReference<_Data> {
  _Reference(this.store, this.path);
  final _Firestore store;
  @override
  final String path;
  @override
  CollectionReference<_Data> collection(String name) =>
      _Collection(store, '$path/$name');
  @override
  Stream<DocumentSnapshot<_Data>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => store.watch(
    path,
    () => _Document(path.split('/').last, store.data[path]),
  );
  @override
  Future<void> set(_Data data, [SetOptions? options]) async {
    store.writes.add(path);
    store.put(path, {
      for (final entry in data.entries)
        entry.key: entry.value is FieldValue ? Timestamp.now() : entry.value,
    });
  }

  @override
  Future<void> update(Map<Object, Object?> data) =>
      set({...?store.data[path], ...data.cast<String, dynamic>()});
}

class _Document extends Fake implements QueryDocumentSnapshot<_Data> {
  _Document(this.id, this.value);
  @override
  final String id;
  final _Data? value;
  @override
  bool get exists => value != null;
  @override
  _Data data() => value ?? {};
}

class _Snapshot extends Fake implements QuerySnapshot<_Data> {
  _Snapshot(this.docs);
  @override
  final List<QueryDocumentSnapshot<_Data>> docs;
}

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

_Data _alert() => {
  'createdAt': Timestamp.fromDate(DateTime.utc(2026, 11, 4)),
  'details': '现场描述 — no translation',
  'location': const GeoPoint(34, -118),
  'incidentType': 'fire',
};

void main() {
  late _Firestore store;
  late FirebaseNotificationService service;
  setUp(() {
    store = _Firestore();
    service = FirebaseNotificationService(store);
  });
  tearDown(() => store.changes.close());

  test('switching keeps personal history and removing it preserves current memberships', () async {
    final units = FirebaseOrganizationService(store);
    const cafe = Organization(id: 'place-test', name: 'Cafe', category: 'Food and drink',
        center: LatLng(34, -118), radiusMeters: 50);
    store.put('organizations/a', {'name': 'School A'});
    store.put('users/member', {'organizationId': 'a'});
    store.put('users/another', {'organizationId': 'a'});
    Future<void> select(String id, [Organization? place]) => units.selectOrganization(
        userId: 'member', organizationId: id, mapPlace: place);
    Future<void> remove(String id, {bool leave = false}) => units.removeFromMyOrganizations(
        userId: 'member', organizationId: id, leaveIfCurrent: leave);
    Future<List<Organization>> history() => units.watchPreviousOrganizations('member').first;

    await select(cafe.id, cafe);
    expect((await history()).single.name, 'School A');
    await remove('a');
    expect(await history(), isEmpty);
    expect(store.data['users/member']!['mapPlace'], cafe.placeData);
    expect(store.data['organizations/a']!['name'], 'School A');
    expect(store.data['users/another']!['organizationId'], 'a');

    await select('a');
    final previousPlace = (await history()).single;
    expect(previousPlace.placeData, cafe.placeData);
    await select(previousPlace.id, previousPlace);
    await remove(cafe.id); // A stale previous-row button on a second device.
    expect(store.data['users/member']!['organizationId'], cafe.id);
    await remove('a', leave: true); // A stale current-row button.
    expect(store.data['users/member']!['organizationId'], cafe.id);
    await remove(cafe.id, leave: true);
    expect(store.data['users/member']!['organizationId'], isNull);
    expect(store.data['users/member']!.containsKey('mapPlace'), isFalse);
    expect(await history(), isEmpty);
  });

  test('organization area alert persists for a student and opens the correct event/read record', () async {
    final now = DateTime.now().toUtc();
    final report = DangerReport(
      id: 'area-event',
      reporterId: 'outside-member',
      type: IncidentType.accident,
      location: const LatLng(34, -118),
      details: 'Event by another organization',
      createdAt: now,
      confirmedAt: now,
    );
    const unit = Organization(
      id: 'school',
      name: 'School',
      center: LatLng(34, -118),
      radiusMeters: 500,
    );
    expect(
      await service.recordOrganizationAreaAlert(
        userId: 'student',
        organization: unit,
        report: report,
      ),
      isTrue,
    );
    expect(
      await service.recordOrganizationAreaAlert(
        userId: 'student',
        organization: unit,
        report: report,
      ),
      isFalse,
    );
    expect(store.writes, [
      'users/student/organizationAreaAlerts/school:area-event:0',
    ]);
    store.put('users/student', {'role': 'user', 'organizationId': 'school'});
    List<InboxNotification> messages = [];
    final subscription = service
        .watchInbox('student')
        .listen((value) => messages = value);
    await _settle();
    expect(messages.single.id, 'area:school:area-event:0');
    expect(messages.single.reportId, 'area-event');
    expect(messages.single.isReport, isTrue);
    expect(messages.single.location, report.location);
    expect(messages.single.body, 'Event by another organization');
    await service.markAsRead(
      userId: 'student',
      notificationId: messages.single.id,
    );
    await _settle();
    expect(messages.single.isRead, isTrue);
    expect(
      store.writes.last,
      'users/student/organizationAreaAlerts/school:area-event:0',
    );
    await subscription.cancel();
  });

  test('nearby alerts persist once, merge into student inbox, and mark the correct receipt read', () async {
    final now = DateTime.now().toUtc();
    final report = DangerReport(
      id: 'event',
      reporterId: 'other',
      type: IncidentType.fire,
      location: const LatLng(34, -118),
      details: 'Original event description',
      createdAt: now,
      confirmedAt: now,
      extensionCount: 2,
    );
    expect(
      await service.recordNearbyAlert(
        userId: 'student',
        report: report,
        observedLocation: report.location,
      ),
      isTrue,
    );
    expect(
      await service.recordNearbyAlert(
        userId: 'student',
        report: report,
        observedLocation: report.location,
      ),
      isFalse,
    );
    expect(store.writes, ['users/student/nearbyAlerts/event:2']);
    store.put('users/student', {'role': 'user'});
    List<InboxNotification> messages = [];
    final subscription = service
        .watchInbox('student')
        .listen((value) => messages = value);
    await _settle();
    expect(messages.single.id, 'nearby:event:2');
    expect(messages.single.isNearbyReport, isTrue);
    expect(messages.single.reportId, 'event');
    expect(messages.single.confirmedAt, now.toLocal());
    expect(messages.single.body, 'Original event description');
    await service.markAsRead(
      userId: 'student',
      notificationId: messages.single.id,
    );
    await _settle();
    expect(messages.single.isRead, isTrue);
    expect(store.writes.last, 'users/student/nearbyAlerts/event:2');
    await subscription.cancel();
  });

  test(
    'all same-unit managers receive an alert with independent read status',
    () async {
      for (final uid in ['manager-a', 'manager-b']) {
        store.put('users/$uid', {'role': 'admin', 'organizationId': 'school'});
      }
      store.put('organizations/school/reportAlerts/report', _alert());
      store.put('users/manager-a/inbox/personal', {
        'title': 'Manual title',
        'body': 'Keep original body',
        'createdAt': Timestamp.fromDate(DateTime.utc(2025)),
      });
      List<InboxNotification> a = [], b = [];
      final first = service
          .watchInbox('manager-a')
          .listen((value) => a = value);
      final second = service
          .watchInbox('manager-b')
          .listen((value) => b = value);
      await _settle();
      expect(a.map((item) => item.id), ['unit:school:report', 'personal']);
      expect(b.single.isOrganizationReport, isTrue);
      expect(a.first.body, '现场描述 — no translation');
      expect(a.first.location!.latitude, 34);
      expect(a.first.isRead, isFalse);
      await service.markAsRead(userId: 'manager-a', notificationId: a.first.id);
      await _settle();
      expect(
        store.writes.single,
        'users/manager-a/organizationReportReads/unit:school:report',
      );
      expect(a.first.isRead, isTrue);
      expect(b.single.isRead, isFalse);
      expect(
        store.data['organizations/school/reportAlerts/report'],
        isNot(contains('readAt')),
      );
      await first.cancel();
      await second.cancel();
    },
  );

  test('switching organization drops old alerts and listeners while retaining personal messages', () async {
    store.put('users/manager', {'role': 'admin', 'organizationId': 'old'});
    store.put('organizations/old/reportAlerts/old-report', _alert());
    store.put('organizations/new/reportAlerts/new-report', _alert());
    store.put('users/manager/inbox/personal', {'title': 'For you'});
    List<InboxNotification> messages = [];
    final subscription = service
        .watchInbox('manager')
        .listen((value) => messages = value);
    await _settle();
    expect(messages.any((item) => item.id == 'unit:old:old-report'), isTrue);
    store.put('users/manager', {'role': 'admin', 'organizationId': 'new'});
    await _settle();
    expect(messages.map((item) => item.id).toSet(), {
      'personal',
      'unit:new:new-report',
    });
    expect(store.active['organizations/old/reportAlerts'], 0);
    store.put('users/manager', {'role': 'admin', 'organizationId': null});
    await _settle();
    expect(messages.single.id, 'personal');
    await subscription.cancel();
    expect(store.active.values.every((listeners) => listeners == 0), isTrue);
  });

  test(
    'student membership does not subscribe to manager-only alerts',
    () async {
      store.put('users/student', {'role': 'user', 'organizationId': 'school'});
      store.put('organizations/school/reportAlerts/report', _alert());
      int? unread;
      final subscription = service
          .watchUnreadCount('student')
          .listen((value) => unread = value);
      await _settle();
      expect(unread, 0);
      expect(
        store.active.keys.where((path) => path.startsWith('organizations/')),
        isEmpty,
      );
      await subscription.cancel();
    },
  );
}
