import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:vector_tile/vector_tile.dart';

import 'organization_service.dart';

const placeRadii = <String, double>{
  'Education': 250,
  'Government': 150,
  'Food and drink': 50,
  'Health': 100,
  'Shopping': 100,
  'Other places': 100,
};

String placeCategory(String kind, String subtype) {
  final tags = {kind, subtype};
  bool has(Set<String> values) => values.any(tags.contains);
  if (has(const {
    'school',
    'university',
    'college',
    'kindergarten',
    'library',
    'education',
  })) {
    return 'Education';
  }
  if (has(const {
    'government',
    'town_hall',
    'townhall',
    'police',
    'courthouse',
    'embassy',
    'fire_station',
    'post_office',
    'public_building',
  })) {
    return 'Government';
  }
  if (has(const {
    'restaurant',
    'fast_food',
    'bar',
    'pub',
    'cafe',
    'food',
    'food_court',
    'biergarten',
    'ice_cream',
    'bakery',
  })) {
    return 'Food and drink';
  }
  if (has(const {
    'health',
    'hospital',
    'clinic',
    'doctor',
    'doctors',
    'dentist',
    'pharmacy',
  })) {
    return 'Health';
  }
  if (has(const {
    'shop',
    'grocery',
    'supermarket',
    'mall',
    'convenience',
    'clothing',
    'marketplace',
  })) {
    return 'Shopping';
  }
  return 'Other places';
}

class MapPlaces {
  MapPlaces({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const zoom = 14;
  static const size = 1 << zoom;
  Future<String>? _template;
  final _tiles = <(int, int), List<Organization>>{};
  void close() => _client.close();

  Future<String> _tileTemplate() async {
    final response = await _client
        .get(Uri.https('tiles.openfreemap.org', '/planet'))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw StateError('Place directory unavailable');
    }
    final template =
        (jsonDecode(response.body)['tiles'] as List).first as String;
    final uri = Uri.parse(template);
    if (uri.scheme != 'https' || uri.host != 'tiles.openfreemap.org') {
      throw const FormatException('Invalid tile source');
    }
    return template;
  }

  Future<List<Organization>> _tile(int x, int y, String template) async {
    final key = (x, y);
    final cached = _tiles.remove(key);
    if (cached != null) {
      _tiles[key] = cached;
      return cached;
    }
    final url = template
        .replaceAll('{z}', '$zoom')
        .replaceAll('{x}', '$x')
        .replaceAll('{y}', '$y');
    final response = await _client
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 && response.statusCode != 204) {
      throw StateError('Place tile unavailable');
    }
    final rows = decodePlaces(response.bodyBytes, x, y);
    if (_tiles.length >= 36) _tiles.remove(_tiles.keys.first);
    return _tiles[key] = rows;
  }

  Future<List<Organization>> around(LatLng center) async {
    final latitude = center.latitude.clamp(-85.0511, 85.0511) * math.pi / 180;
    final x = ((center.longitude + 180) / 360 * size).floor();
    final y =
        ((1 - math.log(math.tan(latitude) + 1 / math.cos(latitude)) / math.pi) /
                2 *
                size)
            .floor();
    try {
      final template = await (_template ??= _tileTemplate());
      final tiles = await Future.wait([
        for (var dx = -1; dx <= 1; dx++)
          for (var dy = -1; dy <= 1; dy++)
            if (y + dy >= 0 && y + dy < size)
              _tile((x + dx) % size, y + dy, template),
      ]);
      final ranked = <String, (double, Organization)>{};
      for (final place in tiles.expand((rows) => rows)) {
        final distance = const Distance()(center, place.center!);
        if (distance <= 2000) ranked[place.id] = (distance, place);
      }
      return (ranked.values.toList()..sort((a, b) => a.$1.compareTo(b.$1)))
          .map((entry) => entry.$2)
          .toList();
    } catch (_) {
      _template = null;
      rethrow;
    }
  }

  static List<Organization> decodePlaces(Uint8List bytes, int x, int y) {
    if (bytes.isEmpty) return [];
    final result = <Organization>[];
    for (final layer in VectorTile.fromBytes(
      bytes: bytes,
    ).layers.where((l) => l.name == 'poi')) {
      for (final feature in layer.features) {
        if (feature.type != VectorTileGeomType.POINT) continue;
        final tags = feature.decodeProperties();
        final name = (tags['name']?.value ?? tags['name:en']?.value)
            ?.toString()
            .trim();
        if (name == null || name.isEmpty || name.length > 200) continue;
        final point = feature.toGeoJson(x: x, y: y, z: zoom);
        if (point is! GeoJsonPoint || point.geometry == null) continue;
        final xy = point.geometry!.coordinates;
        final category = placeCategory(
          tags['class']?.value.toString() ?? '',
          tags['subclass']?.value.toString() ?? '',
        );
        final key = feature.id.toString() == '0'
            ? '$name|${xy[0].toStringAsFixed(5)}|${xy[1].toStringAsFixed(5)}'
            : 'poi:${feature.id}';
        result.add(
          Organization(
            id: 'place-${sha256.convert(utf8.encode(key))}',
            name: name,
            category: category,
            center: LatLng(xy[1], xy[0]),
            radiusMeters: placeRadii[category],
          ),
        );
      }
    }
    return result;
  }
}
