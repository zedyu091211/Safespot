// Emulator-only security fixtures; no new npm/Dart dependencies or live access.
// Run under `firebase emulators:exec --only firestore --project demo-danger-reports`
// with FIRESTORE_EMULATOR_HOST set (the CLI does this for its child command).
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/reports/danger_report.dart';

class _RulesEmulator {
  _RulesEmulator(String host) : base = Uri.parse('http://$host') {
    if (!{'localhost', '127.0.0.1', '::1'}.contains(base.host)) {
      throw ArgumentError('Rule fixtures must use a loopback emulator.');
    }
  }
  final Uri base;
  final client = HttpClient();
  final project = 'demo-danger-reports';
  final runId = DateTime.now().microsecondsSinceEpoch.toString();
  String get root => 'projects/$project/databases/(default)/documents';
  int sequence = 0;

  String token(String user) {
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return '${part({'alg': 'none', 'typ': 'JWT'})}.${part({
      'sub': user,
      'user_id': user,
      'aud': project,
      'iss': 'https://securetoken.google.com/$project',
      'iat': now,
      'exp': now + 3600,
      'firebase': {'sign_in_provider': 'custom'},
    })}.';
  }

  Future<int> request(
    String method,
    String path,
    Object? body, {
    String? user = 'owner',
  }) async {
    final request = await client.openUrl(method, base.resolve(path));
    request.headers.contentType = ContentType.json;
    if (user != null) {
      request.headers.set(
        'Authorization',
        'Bearer ${user == 'admin-seed' ? 'owner' : token(user)}',
      );
    }
    if (body != null) request.write(jsonEncode(body));
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    if (response.statusCode != 200 && response.statusCode != 403) {
      fail('Emulator HTTP ${response.statusCode}: $text');
    }
    return response.statusCode;
  }

  Future<void> loadRules() async {
    expect(
      await request('PUT', '/emulator/v1/projects/$project:securityRules', {
        'rules': {
          'files': [
            {
              'name': 'firestore.rules',
              'content': File('firestore.rules').readAsStringSync(),
            },
          ],
        },
      }, user: 'admin-seed'),
      200,
    );
  }

  Map<String, dynamic> value(Object? input) {
    if (input is String) return {'stringValue': input};
    if (input is int) return {'integerValue': '$input'};
    if (input is double) return {'doubleValue': input};
    if (input is Timestamp) {
      return {'timestampValue': input.toDate().toUtc().toIso8601String()};
    }
    if (input is GeoPoint) {
      return {
        'geoPointValue': {
          'latitude': input.latitude,
          'longitude': input.longitude,
        },
      };
    }
    if (input is List) {
      return {
        'arrayValue': {'values': input.map(value).toList()},
      };
    }
    if (input == null) return {'nullValue': null};
    throw ArgumentError('Unsupported fixture value: $input');
  }

  Map<String, dynamic> data({LatLng location = const LatLng(0, 0)}) {
    final time = DateTime.now().toUtc().subtract(const Duration(hours: 2));
    return DangerReport(
      id: 'fixture',
      reporterId: 'owner',
      type: IncidentType.fire,
      location: location,
      createdAt: time,
      confirmedAt: time,
    ).toMap();
  }

  Future<int> create(
    Map<String, dynamic> data, {
    String? user = 'owner',
    bool serverCreated = true,
    bool serverConfirmed = true,
  }) {
    final path = '$root/dangerReports/create-$runId-${sequence++}';
    final fields = {...data};
    if (serverCreated) fields.remove('createdAt');
    if (serverConfirmed) fields.remove('confirmedAt');
    return request('POST', '/v1/$root:commit', {
      'writes': [
        {
          'update': {
            'name': path,
            'fields': fields.map((key, item) => MapEntry(key, value(item))),
          },
          'currentDocument': {'exists': false},
          'updateTransforms': [
            if (serverCreated)
              {'fieldPath': 'createdAt', 'setToServerValue': 'REQUEST_TIME'},
            if (serverConfirmed)
              {'fieldPath': 'confirmedAt', 'setToServerValue': 'REQUEST_TIME'},
          ],
        },
      ],
    }, user: user);
  }

  Future<String> seed({bool active = false}) async {
    final id = 'renew-$runId-${sequence++}';
    final fields = data();
    if (active) fields['confirmedAt'] = Timestamp.now();
    expect(
      await request('PATCH', '/v1/$root/dangerReports/$id', {
        'fields': fields.map((key, item) => MapEntry(key, value(item))),
      }, user: 'admin-seed'),
      200,
    );
    return id;
  }

  Future<int> renew(
    String id, {
    String? user = 'owner',
    Map<String, dynamic> changes = const {},
    bool serverConfirmed = true,
    int count = 1,
  }) {
    final fields = <String, dynamic>{'extensionCount': count, ...changes};
    if (!serverConfirmed) fields['confirmedAt'] = Timestamp.now();
    return request('POST', '/v1/$root:commit', {
      'writes': [
        {
          'update': {
            'name': '$root/dangerReports/$id',
            'fields': fields.map((key, item) => MapEntry(key, value(item))),
          },
          'updateMask': {'fieldPaths': fields.keys.toList()},
          if (serverConfirmed)
            'updateTransforms': [
              {'fieldPath': 'confirmedAt', 'setToServerValue': 'REQUEST_TIME'},
            ],
        },
      ],
    }, user: user);
  }
}

void main() {
  test(
    'Firebase config wires the viewport and own-history composite indexes',
    () {
      final config =
          jsonDecode(File('firebase.json').readAsStringSync()) as Map;
      final firestore = config['firestore'] as Map;
      expect(firestore['rules'], 'firestore.rules');
      expect(firestore['indexes'], 'firestore.indexes.json');
      final indexes = jsonDecode(
        File(firestore['indexes'] as String).readAsStringSync(),
      ) as Map;
      expect(
        indexes['indexes'],
        containsAll([
          {
            'collectionGroup': 'dangerReports',
            'queryScope': 'COLLECTION',
            'fields': [
              {'fieldPath': 'indexCells', 'arrayConfig': 'CONTAINS'},
              {'fieldPath': 'confirmedAt', 'order': 'DESCENDING'},
            ],
          },
          {
            'collectionGroup': 'dangerReports',
            'queryScope': 'COLLECTION',
            'fields': [
              {'fieldPath': 'reporterId', 'order': 'ASCENDING'},
              {'fieldPath': 'createdAt', 'order': 'DESCENDING'},
            ],
          },
        ]),
      );
      expect(indexes['fieldOverrides'], [
        {'collectionGroup': 'mediaParts', 'fieldPath': 'payload', 'indexes': []},
      ]);
    },
  );

  final host = Platform.environment['FIRESTORE_EMULATOR_HOST'];
  group(
    'danger report security rules',
    () {
      late _RulesEmulator emulator;
      setUpAll(() async {
        emulator = _RulesEmulator(host!);
        await emulator.loadRules();
      });
      tearDownAll(() => emulator.client.close(force: true));

      test('authenticated server timestamp creation succeeds; anonymous and forged owners fail', () async {
        expect(await emulator.create(emulator.data()), 200);
        expect(await emulator.create(emulator.data(), user: null), 403);
        expect(await emulator.create(emulator.data(), user: 'other'), 403);
      });

      test(
        'server transforms are required for both creation timestamps',
        () async {
          expect(
            await emulator.create(emulator.data(), serverCreated: false),
            403,
          );
          expect(
            await emulator.create(emulator.data(), serverConfirmed: false),
            403,
          );
        },
      );

      test(
        'all allowed categories succeed; unsupported category fails',
        () async {
          for (final type in IncidentType.values) {
            expect(
              await emulator.create({...emulator.data(), 'type': type.name}),
              200,
            );
          }
          expect(
            await emulator.create({...emulator.data(), 'type': 'unsupported'}),
            403,
          );
        },
      );

      test(
        'coordinate and grid fixtures include poles, cell edges and dateline',
        () async {
          for (final location in [
            const LatLng(-90, -180),
            const LatLng(90, -180),
            const LatLng(0, 0),
            const LatLng(51.5, -0.12),
            const LatLng(0, 179.99999999999997),
            const LatLng(89.99999999999999, -179.99),
            const LatLng(-45, -90),
          ]) {
            expect(
              await emulator.create(emulator.data(location: location)),
              200,
              reason: '$location',
            );
          }
          expect(
            await emulator.create({
              ...emulator.data(),
              'location': const GeoPoint(0, 180),
            }),
            403,
          );
        },
      );

      test('each individual forged ancestor cell and extra array element is denied', () async {
        for (var level = 0; level <= ReportGrid.maxLevel; level++) {
          final data = emulator.data();
          final cells = List<int>.from(data['indexCells'] as List);
          cells[level] += 1;
          expect(
            await emulator.create({...data, 'indexCells': cells}),
            403,
            reason: 'level $level',
          );
        }
        expect(
          await emulator.create({
            ...emulator.data(),
            'indexCells': [0],
          }),
          403,
        );
        expect(
          await emulator.create({
            ...emulator.data(),
            'indexCells': [...ReportGrid.ancestorCells(const LatLng(0, 0)), 99],
          }),
          403,
        );
      });

      test('fixed radius, details bound, count and exact field allowlist are enforced', () async {
        for (final patch in <Map<String, dynamic>>[
          {'radiusMeters': 201},
          {'extensionCount': 1},
          {'extensionCount': -1},
          {'details': 'x' * 301},
          {'expiresAt': Timestamp.now()},
          {'email': 'private@example.com'},
          {'displayName': 'Private'},
          {'unexpected': true.toString()},
        ]) {
          expect(
            await emulator.create({...emulator.data(), ...patch}),
            403,
            reason: '$patch',
          );
        }
        expect(
          await emulator.create({...emulator.data(), 'details': 'x' * 300}),
          200,
        );
        expect(
          await emulator.create({...emulator.data(), 'details': '🔥' * 300}),
          200,
        );
        expect(
          await emulator.create({...emulator.data(), 'details': '🔥' * 301}),
          403,
        );
        expect(
          await emulator.create({
            ...emulator.data(),
            'details': 'line1\nline2',
          }),
          200,
        );
      });

      test('only expired owner renewal succeeds, exactly once under concurrent writes', () async {
        final id = await emulator.seed();
        expect(await emulator.renew(id, user: 'other'), 403);
        expect(await emulator.renew(id, user: null), 403);
        final statuses = await Future.wait([
          emulator.renew(id),
          emulator.renew(id),
        ]);
        expect(statuses..sort(), [200, 403]);
        expect(await emulator.renew(id, count: 2), 403);
        expect(await emulator.renew(await emulator.seed(active: true)), 403);
      });

      test('renewal cannot change any immutable field or append TTL/profile fields', () async {
        for (final patch in <Map<String, dynamic>>[
          {'reporterId': 'other'},
          {'type': 'fight'},
          {'location': const GeoPoint(1, 2)},
          {'createdAt': Timestamp.now()},
          {'radiusMeters': 201},
          {'details': 'changed'},
          {
            'indexCells': [0],
          },
          {'expiresAt': Timestamp.now()},
          {'email': 'private@example.com'},
        ]) {
          expect(
            await emulator.renew(await emulator.seed(), changes: patch),
            403,
            reason: '$patch',
          );
        }
        expect(await emulator.renew(await emulator.seed(), count: 0), 403);
        expect(await emulator.renew(await emulator.seed(), count: 2), 403);
        expect(
          await emulator.renew(await emulator.seed(), serverConfirmed: false),
          403,
        );
      });

      test('authenticated reads share reports; deletion is forbidden and expired history retained', () async {
        final id = await emulator.seed();
        final path = '/v1/${emulator.root}/dangerReports/$id';
        expect(await emulator.request('GET', path, null, user: 'other'), 200);
        expect(await emulator.request('GET', path, null, user: null), 403);
        expect(await emulator.request('DELETE', path, null), 403);
        expect(await emulator.request('GET', path, null), 200);
      });
    },
    skip: host == null
        ? 'Requires a local Firestore emulator; never uses cloud.'
        : false,
  );
}
