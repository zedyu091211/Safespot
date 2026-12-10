import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

enum IncidentType {
  homicide,
  accident,
  fight,
  drugs,
  fire,
  other;

  String get label => switch (this) {
    homicide => 'Homicide',
    accident => 'Accident',
    fight => 'Fight',
    drugs => 'Drugs',
    fire => 'Fire',
    other => 'Other',
  };
}

/// Server-confirmed report. Expiry is never persisted or accepted from a client.
class DangerReport {
  const DangerReport({
    required this.id,
    required this.reporterId,
    required this.type,
    required this.location,
    required this.createdAt,
    required this.confirmedAt,
    this.radiusMeters = defaultRadiusMeters,
    this.details = '',
    this.extensionCount = 0,
    this.removedAt,
    this.organizationId,
    this.presentVotes = 0,
    this.absentVotes = 0,
  });

  static const double defaultRadiusMeters = 15;
  static const double minRadiusMeters = 5;
  static const double maxRadiusMeters = 100;
  static bool validRadius(Object? value) =>
      value is num &&
      value >= minRadiusMeters &&
      value <= maxRadiusMeters &&
      value == value.round();
  double get surveyDistanceMeters => radiusMeters + defaultRadiusMeters;
  // Older clients require the original field to be either 15 or 200.
  static const double legacyRadiusMeters = 200;
  static const lifetime = Duration(hours: 1);
  static const maxDetailsLength = 300;

  final String id;
  final String reporterId;
  final IncidentType type;
  final LatLng location;
  final double radiusMeters;
  final String details;
  final DateTime createdAt;
  final DateTime confirmedAt;
  final int extensionCount;
  final DateTime? removedAt;
  final String? organizationId;
  final int presentVotes;
  final int absentVotes;
  int get surveyResponses => presentVotes + absentVotes;
  bool get isPossiblyIncorrect =>
      surveyResponses >= 10 && absentVotes * 10 >= surveyResponses * 7;
  bool get isRemoved => removedAt != null;

  DateTime get expiresAt => confirmedAt.add(lifetime);

  bool isActive(DateTime now) =>
      !isRemoved && !now.isBefore(confirmedAt) && now.isBefore(expiresAt);

  /// Null/unresolved timestamps must be withheld until server acknowledgement.
  factory DangerReport.fromMap(String id, Map<String, dynamic> data) {
    final owner = data['reporterId'];
    final typeName = data['type'];
    final point = data['location'];
    final created = data['createdAt'];
    final confirmed = data['confirmedAt'];
    final count = data['extensionCount'];
    final details = data['details'];
    final removed = data['removedAt'];
    final organization = data['organizationId'];
    final yes = data['presentVotes'] ?? 0;
    final no = data['absentVotes'] ?? 0;
    if (id.isEmpty ||
        owner is! String ||
        owner.trim().isEmpty ||
        typeName is! String ||
        !IncidentType.values.any((type) => type.name == typeName) ||
        point is! GeoPoint ||
        created is! Timestamp ||
        confirmed is! Timestamp ||
        confirmed.compareTo(created) < 0 ||
        count is! int ||
        count < 0 ||
        yes is! int ||
        no is! int ||
        yes < 0 ||
        no < 0 ||
        details is! String ||
        details.runes.length > maxDetailsLength ||
        !validRadius(data['advisoryRadiusMeters'] ?? defaultRadiusMeters) ||
        (data['radiusMeters'] != defaultRadiusMeters &&
            data['radiusMeters'] != legacyRadiusMeters) ||
        (organization != null &&
            (organization is! String ||
                organization.isEmpty ||
                organization.contains('/'))) ||
        (removed != null &&
            (removed is! Timestamp || removed.compareTo(created) < 0))) {
      throw const FormatException('Invalid server-confirmed danger report.');
    }
    final location = LatLng(point.latitude, point.longitude);
    final cells = data['indexCells'];
    final expected = ReportGrid.ancestorCells(location);
    if (cells is! List ||
        cells.length != expected.length ||
        Iterable<int>.generate(expected.length)
            .any((i) => cells[i] is! int || cells[i] != expected[i])) {
      throw const FormatException('Invalid danger report spatial index.');
    }
    return DangerReport(
      id: id,
      reporterId: owner,
      type: IncidentType.values.byName(typeName),
      location: location,
      radiusMeters:
          (data['advisoryRadiusMeters'] as num?)?.toDouble() ??
          defaultRadiusMeters,
      details: details,
      createdAt: created.toDate().toUtc(),
      confirmedAt: confirmed.toDate().toUtc(),
      extensionCount: count,
      removedAt: (removed as Timestamp?)?.toDate().toUtc(),
      organizationId: organization as String?,
      presentVotes: yes,
      absentVotes: no,
    );
  }

  Map<String, dynamic> toMap() => {
    'reporterId': reporterId,
    'type': type.name,
    'location': GeoPoint(location.latitude, location.longitude),
    'radiusMeters': defaultRadiusMeters,
    if (radiusMeters != defaultRadiusMeters)
      'advisoryRadiusMeters': radiusMeters.round(),
    'details': details,
    'createdAt': Timestamp.fromDate(createdAt),
    'confirmedAt': Timestamp.fromDate(confirmedAt),
    'extensionCount': extensionCount,
    'presentVotes': presentVotes,
    'absentVotes': absentVotes,
    'indexCells': ReportGrid.ancestorCells(location),
    if (removedAt != null) 'removedAt': Timestamp.fromDate(removedAt!),
    if (organizationId != null) 'organizationId': organizationId,
  };

  /// Only this payload is used for creation; no client clock or identity profile.
  static Map<String, dynamic> createData({
    required String reporterId,
    required IncidentType type,
    required LatLng location,
    String details = '',
    double radiusMeters = defaultRadiusMeters,
  }) {
    validateReporterId(reporterId);
    if (!validRadius(radiusMeters)) {
      throw ArgumentError.value(radiusMeters, 'radiusMeters');
    }
    ReportGrid.validateLocation(location);
    final cleaned = details.trim();
    if (cleaned.runes.length > maxDetailsLength) {
      throw ArgumentError.value(details, 'details', 'Maximum 300 characters.');
    }
    final canonical = LatLng(
      location.latitude,
      ReportGrid.normalizeLongitude(location.longitude),
    );
    return {
      'reporterId': reporterId,
      'type': type.name,
      'location': GeoPoint(canonical.latitude, canonical.longitude),
      'radiusMeters': defaultRadiusMeters,
      if (radiusMeters != defaultRadiusMeters)
        'advisoryRadiusMeters': radiusMeters.round(),
      'details': cleaned,
      'createdAt': FieldValue.serverTimestamp(),
      'confirmedAt': FieldValue.serverTimestamp(),
      'extensionCount': 0,
      'presentVotes': 0,
      'absentVotes': 0,
      'indexCells': ReportGrid.ancestorCells(canonical),
    };
  }

  static void validateReporterId(String reporterId) {
    if (reporterId.trim().isEmpty || reporterId.contains('/')) {
      throw ArgumentError.value(reporterId, 'reporterId', 'Invalid user ID.');
    }
  }
}

/// Closed viewport bounds. East may precede west (dateline) or be unwrapped.
/// An absolute longitude span >= 360 explicitly means the whole world.
class ReportArea {
  factory ReportArea({
    required double south,
    required double west,
    required double north,
    required double east,
  }) {
    if (!south.isFinite ||
        !north.isFinite ||
        !west.isFinite ||
        !east.isFinite ||
        !(east - west).isFinite ||
        south < -90 ||
        north > 90 ||
        south > north) {
      throw ArgumentError('Invalid report viewport bounds.');
    }
    final delta = east - west;
    final span = delta.abs() >= 360 ? 360.0 : delta % 360;
    final start = span == 360 ? -180.0 : ReportGrid.normalizeLongitude(west);
    return ReportArea._(south, start, north, start + span);
  }

  const ReportArea._(this.south, this.west, this.north, this.east);

  final double south;
  final double west;
  final double north;
  final double east;

  double get longitudeSpan => east - west;
  String get cacheKey => '$south:$west:$north:$east';

  /// Conservative spherical padding so circles touching the viewport are read.
  /// At a pole every longitude is potentially relevant. Corner false positives
  /// are harmless; the map clips their circles to the actual viewport.
  ReportArea paddedByMeters(double meters) {
    if (!meters.isFinite || meters < 0) {
      throw ArgumentError.value(meters, 'meters');
    }
    if (meters == 0) return this;
    const earthRadiusMeters = 6371000.0;
    final angular = meters / earthRadiusMeters;
    final latitudePadding = angular * 180 / math.pi;
    final paddedSouth = math.max(-90.0, south - latitudePadding);
    final paddedNorth = math.min(90.0, north + latitudePadding);
    if (paddedSouth == -90 || paddedNorth == 90 || longitudeSpan == 360) {
      return ReportArea(
        south: paddedSouth,
        west: -180,
        north: paddedNorth,
        east: 180,
      );
    }
    final latitude = math.max(south.abs(), north.abs()) * math.pi / 180;
    final longitudePadding =
        math.asin((math.sin(angular) / math.cos(latitude)).clamp(-1.0, 1.0)) *
        180 /
        math.pi;
    return ReportArea(
      south: paddedSouth,
      west: west - longitudePadding,
      north: paddedNorth,
      east: east + longitudePadding,
    );
  }

  bool contains(LatLng location) {
    if (location.latitude < south || location.latitude > north) return false;
    return longitudeSpan == 360 ||
        (ReportGrid.normalizeLongitude(location.longitude) - west) % 360 <=
            longitudeSpan;
  }

  @override
  bool operator ==(Object other) =>
      other is ReportArea &&
      south == other.south &&
      west == other.west &&
      north == other.north &&
      east == other.east;

  @override
  int get hashCode => Object.hash(south, west, north, east);
}

/// Rectangular quadtree, with integer keys also recomputed in firestore.rules.
/// Level L has n=2^L rows/columns and key (n*n-1)/3 + row*n + column.
class ReportGrid {
  ReportGrid._();

  static const maxLevel = 12;
  static const maxQueryCells = 20;

  static double normalizeLongitude(double value) {
    if (!value.isFinite) throw ArgumentError.value(value, 'longitude');
    // Keep canonical doubles unchanged, including values near cell boundaries.
    if (value >= -180 && value < 180) return value == 0 ? 0.0 : value;
    return (value + 180) % 360 - 180;
  }

  static void validateLocation(LatLng point) {
    if (!point.latitude.isFinite ||
        !point.longitude.isFinite ||
        point.latitude < -90 ||
        point.latitude > 90 ||
        point.longitude < -180 ||
        point.longitude > 180) {
      throw ArgumentError.value(point, 'location', 'Invalid coordinates.');
    }
  }

  static int _axis(double value, double origin, double size, int n) =>
      (((value + origin) / size) * n).floor().clamp(0, n - 1);

  static List<int> ancestorCells(LatLng location) {
    validateLocation(location);
    final longitude = normalizeLongitude(location.longitude);
    return List<int>.unmodifiable([
      for (var level = 0; level <= maxLevel; level++)
        _key(
          level,
          _axis(location.latitude, 90, 180, 1 << level),
          _axis(longitude, 180, 360, 1 << level),
        ),
    ]);
  }

  static int _key(int level, int row, int column) {
    final n = 1 << level;
    return (n * n - 1) ~/ 3 + row * n + column;
  }

  /// Finest complete cover fitting one arrayContainsAny query. Never truncated.
  /// Both sides of the dateline, poles and zero-width bounds are included.
  static List<int> coveringCells(ReportArea area) {
    for (var level = maxLevel; level >= 0; level--) {
      final n = 1 << level;
      final firstRow = _axis(area.south, 90, 180, n);
      final lastRow = _axis(area.north, 90, 180, n);
      final columns = <int>{};
      void addColumns(double west, double east) {
        final first = _axis(west, 180, 360, n);
        final last = _axis(east, 180, 360, n);
        for (var x = first; x <= last; x++) {
          columns.add(x);
        }
      }

      if (area.longitudeSpan == 360) {
        if (n * (lastRow - firstRow + 1) > maxQueryCells) continue;
        addColumns(-180, 180);
      } else if (area.east >= 180) {
        addColumns(area.west, 180);
        addColumns(-180, area.east - 360);
      } else {
        addColumns(area.west, area.east);
      }
      if (columns.length * (lastRow - firstRow + 1) > maxQueryCells) {
        continue;
      }
      final ordered = columns.toList()..sort();
      return List<int>.unmodifiable([
        for (var y = firstRow; y <= lastRow; y++)
          for (final x in ordered) _key(level, y, x),
      ]);
    }
    throw StateError('The root cell must cover every valid viewport.');
  }
}
