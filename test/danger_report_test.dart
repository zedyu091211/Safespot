import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:myapp/reports/danger_report.dart';

void main() {
  final confirmed = DateTime.utc(2026, 10, 28, 12);
  final report = DangerReport(
    id: 'report',
    reporterId: 'owner',
    type: IncidentType.fire,
    location: const LatLng(51.5, -0.12),
    details: 'Smoke',
    createdAt: confirmed.subtract(const Duration(days: 2)),
    confirmedAt: confirmed,
    extensionCount: 2,
  );

  test('all agreed incident types have stable names and labels', () {
    expect(IncidentType.values.map((type) => type.name), [
      'homicide',
      'accident',
      'fight',
      'drugs',
      'fire',
      'other',
    ]);
    expect(IncidentType.values.map((type) => type.label), [
      'Homicide',
      'Accident',
      'Fight',
      'Drugs',
      'Fire',
      'Other',
    ]);
  });

  test('activity lasts exactly one hour from latest confirmation', () {
    expect(report.radiusMeters, 15);
    expect(report.expiresAt, DateTime.utc(2026, 10, 28, 13));
    expect(
      report.isActive(confirmed.subtract(const Duration(microseconds: 1))),
      false,
    );
    expect(report.isActive(confirmed), true);
    expect(
      report.isActive(
        report.expiresAt.subtract(const Duration(microseconds: 1)),
      ),
      true,
    );
    expect(report.isActive(report.expiresAt), false);
    expect(
      report.isActive(report.expiresAt.add(const Duration(days: 1))),
      false,
    );
  });

  test('possible incorrect threshold requires ten distinct responses and at least seventy percent No', () {
    DangerReport tally(int yes, int no) => DangerReport(
      id: report.id,
      reporterId: report.reporterId,
      type: report.type,
      location: report.location,
      createdAt: confirmed,
      confirmedAt: confirmed,
      presentVotes: yes,
      absentVotes: no,
    );
    expect(tally(0, 9).isPossiblyIncorrect, isFalse);
    expect(tally(4, 6).isPossiblyIncorrect, isFalse);
    expect(tally(3, 7).isPossiblyIncorrect, isTrue);
    expect(tally(6, 14).isPossiblyIncorrect, isTrue);
    expect(tally(7, 14).isPossiblyIncorrect, isFalse);
    expect(
      DangerReport.fromMap('tally', tally(3, 7).toMap()).isPossiblyIncorrect,
      isTrue,
    );
  });

  test('legacy 200 m records remain readable but render as 15 m', () {
    final decoded = DangerReport.fromMap('legacy', {
      ...report.toMap(),
      'radiusMeters': 200,
    });
    expect(decoded.radiusMeters, 15);
    expect(decoded.toMap()['radiusMeters'], 15);
    expect(decoded.isActive(confirmed), isTrue);
  });

  test('removed records round trip and never become active again', () {
    final removed = DangerReport.fromMap('removed', {
      ...report.toMap(),
      'removedAt': Timestamp.fromDate(confirmed),
    });
    expect(removed.isRemoved, isTrue);
    expect(removed.isActive(confirmed), isFalse);
    expect(
      removed.isActive(confirmed.add(const Duration(minutes: 20))),
      isFalse,
    );
    expect(removed.toMap()['removedAt'], Timestamp.fromDate(confirmed));
    expect(
      () => DangerReport.fromMap('bad', {
        ...report.toMap(),
        'removedAt': 'yesterday',
      }),
      throwsFormatException,
    );
  });

  test(
    'confirmed serialization round trips without identity profile or TTL',
    () {
      final data = report.toMap();
      expect(data.keys.toSet(), {
        'reporterId',
        'type',
        'location',
        'radiusMeters',
        'details',
        'createdAt',
        'confirmedAt',
        'extensionCount',
        'indexCells',
        'presentVotes',
        'absentVotes',
      });
      final decoded = DangerReport.fromMap(report.id, data);
      expect(decoded.id, report.id);
      expect(decoded.reporterId, report.reporterId);
      expect(decoded.location, report.location);
      expect(decoded.type, report.type);
      expect(decoded.details, report.details);
      expect(decoded.createdAt, report.createdAt);
      expect(decoded.confirmedAt, report.confirmedAt);
      expect(decoded.extensionCount, 2);
      expect(decoded.expiresAt, report.expiresAt);
      // Even legacy/untrusted input cannot extend the model's derived lifetime.
      expect(
        DangerReport.fromMap(report.id, {
          ...data,
          'expiresAt': Timestamp.fromDate(
            confirmed.add(const Duration(days: 99)),
          ),
        }).expiresAt,
        report.expiresAt,
      );
    },
  );

  test(
    'creation uses server timestamp transforms and canonical coordinates',
    () {
      final data = DangerReport.createData(
        reporterId: 'owner',
        type: IncidentType.accident,
        location: const LatLng(90, 180),
        details: '  Road blocked  ',
      );
      expect(data['createdAt'], FieldValue.serverTimestamp());
      expect(data['confirmedAt'], FieldValue.serverTimestamp());
      expect(data['extensionCount'], 0);
      expect(data['radiusMeters'], 15);
      expect(data['details'], 'Road blocked');
      expect(data['location'], const GeoPoint(90, -180));
      expect(
        data['indexCells'],
        ReportGrid.ancestorCells(const LatLng(90, -180)),
      );
      expect(data.containsKey('expiresAt'), false);
    },
  );

  test(
    'creation rejects invalid owners, coordinates and excessive details',
    () {
      Map<String, dynamic> create({
        String owner = 'owner',
        LatLng? location,
        String details = '',
      }) => DangerReport.createData(
        reporterId: owner,
        type: IncidentType.other,
        location: location ?? const LatLng(0, 0),
        details: details,
      );
      for (final owner in ['', '  ', 'a/b']) {
        expect(() => create(owner: owner), throwsArgumentError);
      }
      for (final point in [
        const LatLng(91, 0),
        const LatLng(-91, 0),
        const LatLng(0, 181),
        const LatLng(0, -181),
        const LatLng(double.nan, 0),
        const LatLng(0, double.infinity),
      ]) {
        expect(() => create(location: point), throwsArgumentError);
      }
      expect(() => create(details: 'x' * 301), throwsArgumentError);
      expect(create(details: '🔥' * 300)['details'], '🔥' * 300);
    },
  );

  test('decoding rejects unresolved or malformed persisted reports', () {
    for (final patch in <Map<String, dynamic>>[
      {'confirmedAt': null},
      {'createdAt': FieldValue.serverTimestamp()},
      {
        'confirmedAt': Timestamp.fromDate(
          report.createdAt.subtract(const Duration(seconds: 1)),
        ),
      },
      {'type': 'unsupported'},
      {'radiusMeters': 201},
      {'extensionCount': -1},
      {'extensionCount': 1.5},
      {'reporterId': ''},
      {'location': '0,0'},
      {'details': 'x' * 301},
      {
        'indexCells': [0],
      },
      {'indexCells': List<int>.filled(13, 0)},
    ]) {
      expect(
        () => DangerReport.fromMap('report', {...report.toMap(), ...patch}),
        throwsFormatException,
        reason: '$patch',
      );
    }
  });

  test('grid keys have deterministic fixtures shared with rules', () {
    expect(ReportGrid.ancestorCells(const LatLng(-90, -180)), [
      0,
      1,
      5,
      21,
      85,
      341,
      1365,
      5461,
      21845,
      87381,
      349525,
      1398101,
      5592405,
    ]);
    expect(ReportGrid.ancestorCells(const LatLng(0, 0)), [
      0,
      4,
      15,
      57,
      221,
      869,
      3445,
      13717,
      54741,
      218709,
      874325,
      3496277,
      13983061,
    ]);
    expect(
      ReportGrid.ancestorCells(const LatLng(90, 180)),
      ReportGrid.ancestorCells(const LatLng(90, -180)),
    );
  });

  test('dateline and unwrapped viewport representations are equivalent', () {
    final area = ReportArea(south: -10, west: 170, north: 10, east: -170);
    expect(area, ReportArea(south: -10, west: 170, north: 10, east: 190));
    expect(area, ReportArea(south: -10, west: 530, north: 10, east: 550));
    expect(area.contains(const LatLng(0, 180)), true);
    expect(area.contains(const LatLng(0, -179)), true);
    expect(area.contains(const LatLng(0, 0)), false);
    expect(area.contains(const LatLng(11, 179)), false);
    expect(
      area.cacheKey,
      ReportArea(south: -10, west: 170, north: 10, east: 190).cacheKey,
    );
  });

  test('invalid bounds are rejected instead of silently truncated', () {
    for (final values in [
      [-91.0, 0.0, 10.0, 1.0],
      [0.0, 0.0, 91.0, 1.0],
      [10.0, 0.0, -10.0, 1.0],
      [0.0, double.nan, 1.0, 1.0],
      [0.0, 0.0, double.infinity, 1.0],
    ]) {
      expect(
        () => ReportArea(
          south: values[0],
          west: values[1],
          north: values[2],
          east: values[3],
        ),
        throwsArgumentError,
      );
    }
  });

  test('world, poles, dateline and zero-size viewports are fully covered', () {
    final areas = [
      ReportArea(south: -90, west: -180, north: 90, east: 180),
      ReportArea(south: -90, west: 180, north: 90, east: -180),
      ReportArea(south: -90, west: -540, north: 90, east: 900),
      ReportArea(south: 90, west: 180, north: 90, east: 180),
      ReportArea(south: -90, west: -180, north: -90, east: -180),
      ReportArea(south: -1, west: 179.9, north: 1, east: -179.9),
      ReportArea(south: 0, west: 0, north: 0, east: 0),
    ];
    for (final area in areas) {
      _expectCompleteCover(area);
    }
  });

  test('seeded viewport sampling has no missed cells and at most 20 keys', () {
    final random = Random(71321);
    for (var i = 0; i < 250; i++) {
      final south = random.nextDouble() * 180 - 90;
      final north = south + random.nextDouble() * (90 - south);
      final west = random.nextDouble() * 1440 - 720;
      final width = i.isEven
          ? random.nextDouble() * 360
          : random.nextDouble() * 0.1;
      _expectCompleteCover(
        ReportArea(south: south, west: west, north: north, east: west + width),
      );
    }
  });

  test('local view does not fall back to a world cell', () {
    final area = ReportArea(
      south: 51.49,
      west: -0.13,
      north: 51.51,
      east: -0.11,
    );
    final cells = ReportGrid.coveringCells(area).toSet();
    expect(
      cells.intersection(
        ReportGrid.ancestorCells(const LatLng(-33.8, 151.2)).toSet(),
      ),
      isEmpty,
    );
    expect(
      cells.intersection(
        ReportGrid.ancestorCells(const LatLng(51.5, -0.12)).toSet(),
      ),
      isNotEmpty,
    );
  });

  test(
    'radius padding includes touching circles and handles dateline/poles',
    () {
      final area = ReportArea(
        south: 51.49,
        west: -0.13,
        north: 51.51,
        east: -0.11,
      );
      final padded = area.paddedByMeters(200);
      expect(padded.contains(const LatLng(51.4885, -0.12)), true);
      expect(padded.contains(const LatLng(51.5, -0.132)), true);
      expect(padded.contains(const LatLng(51.5, -0.15)), false);
      expect(area.paddedByMeters(0), area);
      final dateline = ReportArea(
        south: 0,
        west: 179.999,
        north: 0.001,
        east: 180,
      ).paddedByMeters(200);
      expect(dateline.contains(const LatLng(0, -179.999)), true);
      final polar = ReportArea(
        south: 89.999,
        west: 0,
        north: 90,
        east: 1,
      ).paddedByMeters(200);
      expect(polar.longitudeSpan, 360);
      expect(polar.contains(const LatLng(90, -100)), true);
      expect(() => area.paddedByMeters(-1), throwsArgumentError);
      expect(() => area.paddedByMeters(double.infinity), throwsArgumentError);
      _expectCompleteCover(dateline);
      _expectCompleteCover(polar);
    },
  );
}

void _expectCompleteCover(ReportArea area) {
  final cells = ReportGrid.coveringCells(area).toSet();
  expect(cells.length, inInclusiveRange(1, 20));
  expect(ReportGrid.coveringCells(area), cells.toList());
  for (var y = 0; y <= 8; y++) {
    for (var x = 0; x <= 8; x++) {
      final point = LatLng(
        area.south + (area.north - area.south) * y / 8,
        ReportGrid.normalizeLongitude(area.west + area.longitudeSpan * x / 8),
      );
      expect(
        cells.intersection(ReportGrid.ancestorCells(point).toSet()),
        isNotEmpty,
        reason: '${area.cacheKey}: $point',
      );
    }
  }
}
