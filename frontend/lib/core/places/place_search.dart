import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'places.dart';

/// A place found by name, by category nearby, or from a Google Maps link.
class FoundPlace {
  final String name;
  final String address;
  final double lat;
  final double lng;

  /// What kind of place it is, in plain words ("Church", "Gym", "Supermarket").
  final String kind;

  /// Metres from where the person is, when known.
  final double? distance;

  const FoundPlace({required this.name, required this.address, required this.lat, required this.lng, this.kind = '', this.distance});

  FoundPlace withDistanceFrom(double? lat0, double? lng0) => lat0 == null || lng0 == null
      ? this
      : FoundPlace(name: name, address: address, lat: lat, lng: lng, kind: kind, distance: PlaceSearch.metres(lat0, lng0, lat, lng));

  /// "350 m" or "2.4 km".
  String get distanceLabel {
    final d = distance;
    if (d == null) return '';
    return d < 1000 ? '${(d / 10).round() * 10} m' : '${(d / 1000).toStringAsFixed(d < 10000 ? 1 : 0)} km';
  }
}

/// A kind of place to list nearby, as OpenStreetMap tags it.
class PlaceCategory {
  final String label;
  final String emoji;

  /// Overpass filters; a place matching any of them counts.
  final List<String> filters;
  const PlaceCategory(this.label, this.emoji, this.filters);
}

/// Finds real, named places: shops, gyms, churches, temples, mosques and so on.
///
/// Android's own geocoder only knows street addresses, so names come from OpenStreetMap:
/// Photon for search by name (biased to where the person is) and Overpass for "what is
/// near me". Both are free and need no key. A link shared or pasted from Google Maps is
/// read for its exact pin, so anything Google Maps lists can be saved too.
///
/// Privacy: the search words and a rounded location (about 1 km) go to the search
/// service. Saved places and where the person goes never leave the phone.
class PlaceSearch {
  PlaceSearch({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const _headers = {'User-Agent': 'NOTtEodo/2.5 (Android app; place search)', 'Accept': 'application/json'};
  static const _timeout = Duration(seconds: 12);

  static const categories = <PlaceCategory>[
    PlaceCategory('Church', '⛪', ['["amenity"="place_of_worship"]["religion"="christian"]']),
    PlaceCategory('Temple', '🛕', ['["amenity"="place_of_worship"]["religion"~"hindu|jain|buddhist|sikh"]']),
    PlaceCategory('Mosque', '🕌', ['["amenity"="place_of_worship"]["religion"="muslim"]']),
    PlaceCategory('Gym', '🏋️', ['["leisure"="fitness_centre"]', '["leisure"="sports_centre"]', '["amenity"="gym"]']),
    PlaceCategory('Supermarket', '🛒', ['["shop"~"supermarket|convenience|grocery|department_store|mall|general"]']),
    PlaceCategory('Market', '🧺', ['["amenity"="marketplace"]', '["shop"~"greengrocer|butcher|seafood|bakery"]']),
    PlaceCategory('Shop', '🏪', ['["shop"]']),
    PlaceCategory('Pharmacy', '💊', ['["amenity"="pharmacy"]', '["shop"="chemist"]']),
    PlaceCategory('Hospital', '🏥', ['["amenity"~"hospital|clinic|doctors"]']),
    PlaceCategory('School', '🏫', ['["amenity"~"school|college|university|kindergarten"]']),
    PlaceCategory('Café', '☕', ['["amenity"~"cafe|restaurant|fast_food"]']),
    PlaceCategory('Bank', '🏦', ['["amenity"~"bank|atm"]']),
    PlaceCategory('Station', '🚉', ['["railway"="station"]', '["amenity"="bus_station"]', '["highway"="bus_stop"]']),
    PlaceCategory('Fuel', '⛽', ['["amenity"="fuel"]']),
    PlaceCategory('Park', '🌳', ['["leisure"~"park|garden|playground"]']),
  ];

  /// Straight-line distance in metres.
  static double metres(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLng = rad(lng2 - lng1);
    final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.sqrt(a.toDouble()));
  }

  static double _round(double v, int places) {
    final f = math.pow(10, places);
    return (v * f).round() / f;
  }

  // --- By name -------------------------------------------------------------------

  /// Places matching [query], nearest first when [lat]/[lng] are known. Combines named
  /// places from OpenStreetMap with Android's address search, so both "St Mary's
  /// Church" and "12 MG Road" work.
  Future<List<FoundPlace>> search(String query, {double? lat, double? lng}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final results = await Future.wait([
      _photon(q, lat: lat, lng: lng).catchError((Object e) {
        debugPrint('place search: $e');
        return const <FoundPlace>[];
      }),
      _android(q),
    ]);
    final merged = _dedupe([...results[0], ...results[1]].map((p) => p.withDistanceFrom(lat, lng)));
    if (lat != null) merged.sort((a, b) => (a.distance ?? 1e12).compareTo(b.distance ?? 1e12));
    return merged.take(15).toList();
  }

  Future<List<FoundPlace>> _photon(String q, {double? lat, double? lng}) async {
    final params = {
      'q': q,
      'limit': '12',
      if (lat != null && lng != null) ...{'lat': '${_round(lat, 2)}', 'lon': '${_round(lng, 2)}', 'location_bias_scale': '0.3'},
    };
    final res = await _client.get(Uri.https('photon.komoot.io', '/api/', params), headers: _headers).timeout(_timeout);
    if (res.statusCode != 200) return const [];
    return parsePhoton(utf8.decode(res.bodyBytes));
  }

  @visibleForTesting
  static List<FoundPlace> parsePhoton(String body) {
    final features = (jsonDecode(body) as Map)['features'] as List? ?? const [];
    final out = <FoundPlace>[];
    for (final f in features.whereType<Map>()) {
      final c = ((f['geometry'] as Map?)?['coordinates'] as List?) ?? const [];
      final p = (f['properties'] as Map?) ?? const {};
      if (c.length < 2) continue;
      final street = [p['housenumber'], p['street']].whereType<String>().join(' ');
      final name = (p['name'] as String?)?.trim();
      final area = [p['district'] ?? p['locality'], p['city'] ?? p['county'], p['state']].whereType<String>().toSet().join(', ');
      out.add(FoundPlace(
        name: (name == null || name.isEmpty) ? (street.isEmpty ? area : street) : name,
        address: [if (name != null && name.isNotEmpty && street.isNotEmpty) street, area].where((s) => s.isNotEmpty).join(', '),
        lat: (c[1] as num).toDouble(),
        lng: (c[0] as num).toDouble(),
        kind: kindOf('${p['osm_key']}', '${p['osm_value']}'),
      ));
    }
    return out;
  }

  Future<List<FoundPlace>> _android(String q) async {
    final hits = await PlacesBridge.search(q);
    return [for (final h in hits) FoundPlace(name: h.name, address: h.label, lat: h.lat, lng: h.lng, kind: 'Address')];
  }

  /// Drops the same place found twice (same name within 60 m), keeping the first.
  static List<FoundPlace> _dedupe(Iterable<FoundPlace> all) {
    final out = <FoundPlace>[];
    for (final p in all) {
      final dup = out.any((o) => o.name.toLowerCase() == p.name.toLowerCase() && metres(o.lat, o.lng, p.lat, p.lng) < 60);
      if (!dup) out.add(p);
    }
    return out;
  }

  // --- Nearby ----------------------------------------------------------------------

  /// Named places of [category] within [radius] metres, nearest first.
  Future<List<FoundPlace>> nearby(PlaceCategory category, {required double lat, required double lng, int radius = 4000}) async {
    final la = _round(lat, 3);
    final lo = _round(lng, 3);
    final parts = [for (final f in category.filters) 'nwr$f["name"](around:$radius,$la,$lo);'].join();
    final query = '[out:json][timeout:20];($parts);out center 60;';
    final res = await _client
        .post(Uri.https('overpass-api.de', '/api/interpreter'), headers: {..._headers, 'Content-Type': 'application/x-www-form-urlencoded'}, body: {'data': query})
        .timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) throw StateError('Nearby search is busy right now.');
    final found = parseOverpass(utf8.decode(res.bodyBytes), fallbackKind: category.label).map((p) => p.withDistanceFrom(lat, lng)).toList()
      ..sort((a, b) => (a.distance ?? 0).compareTo(b.distance ?? 0));
    return _dedupe(found).take(40).toList();
  }

  @visibleForTesting
  static List<FoundPlace> parseOverpass(String body, {String fallbackKind = ''}) {
    final elements = (jsonDecode(body) as Map)['elements'] as List? ?? const [];
    final out = <FoundPlace>[];
    for (final e in elements.whereType<Map>()) {
      final tags = (e['tags'] as Map?) ?? const {};
      final name = (tags['name:en'] ?? tags['name']) as String?;
      final lat = (e['lat'] ?? (e['center'] as Map?)?['lat']) as num?;
      final lng = (e['lon'] ?? (e['center'] as Map?)?['lon']) as num?;
      if (name == null || name.trim().isEmpty || lat == null || lng == null) continue;
      final address = [
        [tags['addr:housenumber'], tags['addr:street']].whereType<String>().join(' '),
        tags['addr:suburb'] ?? tags['addr:place'],
        tags['addr:city'],
      ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
      String kind = fallbackKind;
      for (final k in const ['amenity', 'shop', 'leisure', 'railway', 'highway']) {
        final v = tags[k];
        if (v is String) {
          kind = kindOf(k, v, religion: tags['religion'] as String?);
          break;
        }
      }
      out.add(FoundPlace(name: name.trim(), address: address, lat: lat.toDouble(), lng: lng.toDouble(), kind: kind));
    }
    return out;
  }

  /// OpenStreetMap's key and value as plain words.
  static String kindOf(String key, String value, {String? religion}) {
    if (value == 'place_of_worship') {
      return switch (religion) {
        'christian' => 'Church',
        'muslim' => 'Mosque',
        'hindu' || 'jain' || 'buddhist' || 'sikh' => 'Temple',
        _ => 'Place of worship',
      };
    }
    const named = {
      'fitness_centre': 'Gym',
      'sports_centre': 'Sports centre',
      'supermarket': 'Supermarket',
      'convenience': 'Shop',
      'marketplace': 'Market',
      'mall': 'Mall',
      'pharmacy': 'Pharmacy',
      'chemist': 'Pharmacy',
      'hospital': 'Hospital',
      'clinic': 'Clinic',
      'school': 'School',
      'college': 'College',
      'university': 'University',
      'cafe': 'Café',
      'restaurant': 'Restaurant',
      'fast_food': 'Restaurant',
      'bank': 'Bank',
      'atm': 'ATM',
      'station': 'Station',
      'bus_station': 'Bus station',
      'bus_stop': 'Bus stop',
      'fuel': 'Fuel',
      'park': 'Park',
    };
    final known = named[value];
    if (known != null) return known;
    if (key == 'shop') return 'Shop';
    if (key == 'place' || key == 'boundary' || key == 'highway' || key == 'building') return 'Area';
    if (value.isEmpty || value == 'yes' || value == 'null') return '';
    final words = value.replaceAll('_', ' ');
    return words[0].toUpperCase() + words.substring(1);
  }

  // --- Google Maps links -------------------------------------------------------------

  static final _mapsLink = RegExp(r'https?://(?:maps\.app\.goo\.gl|goo\.gl/maps|(?:www\.)?google\.[a-z.]+/maps|maps\.google\.[a-z.]+)\S*', caseSensitive: false);

  /// The Google Maps link in [text], if any (as Google Maps shares it).
  static String? mapsLinkIn(String text) => _mapsLink.firstMatch(text)?.group(0);

  /// The place a Google Maps link points at. Short links are followed to the full URL,
  /// which carries the exact pin. [sharedText] is the rest of what was shared, whose
  /// first line is usually the place's name.
  Future<FoundPlace?> fromMapsLink(String link, {String sharedText = ''}) async {
    var url = link;
    for (var hop = 0; hop < 6 && parseMapsUrl(url) == null; hop++) {
      final req = http.Request('GET', Uri.parse(url))
        ..followRedirects = false
        ..headers.addAll({'User-Agent': 'Mozilla/5.0 (Linux; Android 14) NOTtEodo/2.5'});
      final res = await _client.send(req).timeout(_timeout);
      final next = res.headers['location'];
      await res.stream.drain<void>();
      if (next == null || next.isEmpty) break;
      url = Uri.parse(url).resolve(next).toString();
    }
    final pin = parseMapsUrl(url);
    if (pin == null) return null;
    final lines = sharedText.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('http')).toList();
    final name = pin.name.isNotEmpty ? pin.name : (lines.isNotEmpty ? lines.first : 'Saved from Google Maps');
    final address = lines.length > 1 ? lines.sublist(1).join(', ') : '';
    return FoundPlace(name: name, address: address, lat: pin.lat, lng: pin.lng, kind: 'Google Maps');
  }

  /// Reads the pin and name out of a full Google Maps URL, or null when it has none.
  @visibleForTesting
  static ({double lat, double lng, String name})? parseMapsUrl(String url) {
    final u = Uri.decodeFull(url.replaceAll('+', ' '));
    final nameMatch = RegExp(r'/maps/place/([^/@?]+)').firstMatch(u);
    final name = nameMatch?.group(1)?.trim() ?? '';
    // The marker itself (!3d lat !4d lng) beats the map's centre (@lat,lng).
    final pin = RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)').allMatches(u).lastOrNull;
    final at = RegExp(r'@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)').firstMatch(u);
    final q = RegExp(r'[?&](?:q|query|ll|center|destination)=(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)').firstMatch(u);
    final m = pin ?? q ?? at;
    if (m == null) return null;
    final lat = double.parse(m.group(1)!);
    final lng = double.parse(m.group(2)!);
    if (lat.abs() > 90 || lng.abs() > 180) return null;
    // "Place name, street…" in the path: keep the place's own name.
    final cleanName = RegExp(r'^-?\d+(\.\d+)?,\s*-?\d+(\.\d+)?$').hasMatch(name) ? '' : name.split(',').first.trim();
    return (lat: lat, lng: lng, name: cleanName);
  }

  /// Where to look a place up in Google Maps, so it can be shared back to the app.
  static Uri googleMapsSearch(String query, {double? lat, double? lng}) => Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': query.trim().isEmpty && lat != null ? '$lat,$lng' : query.trim(),
      });
}
