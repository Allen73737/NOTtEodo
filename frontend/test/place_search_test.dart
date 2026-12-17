import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notteodo/core/places/place_search.dart';

void main() {
  group('Google Maps links', () {
    test('the marker wins over the map centre, and the name is kept', () {
      final pin = PlaceSearch.parseMapsUrl(
          'https://www.google.com/maps/place/St.+Mary%27s+Forane+Church,+Kottayam/@9.5916,76.5222,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d9.5921!4d76.5231!16s');
      expect(pin, isNotNull);
      expect(pin!.lat, 9.5921);
      expect(pin.lng, 76.5231);
      expect(pin.name, "St. Mary's Forane Church");
    });

    test('a plain coordinate link works, and nonsense gives nothing', () {
      expect(PlaceSearch.parseMapsUrl('https://maps.google.com/?q=10.0159,76.3419')!.lat, 10.0159);
      expect(PlaceSearch.parseMapsUrl('https://www.google.com/maps/search/gym'), isNull);
    });

    test('finds the link in what Google Maps shares', () {
      const shared = 'Gold\'s Gym Kochi\nMG Road, Kochi, Kerala\nhttps://maps.app.goo.gl/AbCd123';
      expect(PlaceSearch.mapsLinkIn(shared), 'https://maps.app.goo.gl/AbCd123');
      expect(PlaceSearch.mapsLinkIn('see you at 5'), isNull);
    });

    test('a short link is followed to its pin, named from the shared text', () async {
      final client = MockClient((req) async {
        expect(req.url.host, 'maps.app.goo.gl');
        return http.Response('', 302, headers: {'location': 'https://www.google.com/maps/@9.98,76.28,15z/data=!4m5!3m4!8m2!3d9.9812!4d76.2799'});
      });
      final place = await PlaceSearch(client: client)
          .fromMapsLink('https://maps.app.goo.gl/AbCd123', sharedText: 'Gold\'s Gym Kochi\nMG Road, Kochi\nhttps://maps.app.goo.gl/AbCd123');
      expect(place!.name, 'Gold\'s Gym Kochi');
      expect(place.address, 'MG Road, Kochi');
      expect(place.lat, 9.9812);
      expect(place.lng, 76.2799);
    });
  });

  test('search results are named places with their kind', () {
    final body = jsonEncode({
      'features': [
        {
          'geometry': {'coordinates': [76.52, 9.59]},
          'properties': {'name': 'Lulu Hypermarket', 'osm_key': 'shop', 'osm_value': 'supermarket', 'street': 'NH 66', 'city': 'Kochi', 'state': 'Kerala'},
        },
        {
          'geometry': {'coordinates': [76.3, 10.0]},
          'properties': {'name': 'Infant Jesus Church', 'osm_key': 'amenity', 'osm_value': 'place_of_worship', 'city': 'Kochi'},
        },
      ],
    });
    final found = PlaceSearch.parsePhoton(body);
    expect(found.map((p) => p.name), ['Lulu Hypermarket', 'Infant Jesus Church']);
    expect(found.first.kind, 'Supermarket');
    expect(found.first.address, 'NH 66, Kochi, Kerala');
    expect(found.first.lat, 9.59);
  });

  test('nearby lists named places nearest first, skipping nameless ones', () async {
    final client = MockClient((req) async {
      expect(req.url.host, 'overpass-api.de');
      expect(req.body, contains('religion'));
      return http.Response(
          jsonEncode({
            'elements': [
              {'type': 'way', 'center': {'lat': 10.02, 'lon': 76.30}, 'tags': {'name': 'Far Church', 'amenity': 'place_of_worship', 'religion': 'christian'}},
              {'type': 'node', 'lat': 10.001, 'lon': 76.3, 'tags': {'name': 'Near Church', 'amenity': 'place_of_worship', 'religion': 'christian', 'addr:street': 'Church Road'}},
              {'type': 'node', 'lat': 10.0, 'lon': 76.3, 'tags': {'amenity': 'place_of_worship'}},
            ],
          }),
          200);
    });
    final church = PlaceSearch.categories.firstWhere((c) => c.label == 'Church');
    final found = await PlaceSearch(client: client).nearby(church, lat: 10.0, lng: 76.3);
    expect(found.map((p) => p.name), ['Near Church', 'Far Church']);
    expect(found.first.kind, 'Church');
    expect(found.first.address, 'Church Road');
    expect(found.first.distanceLabel, '110 m');
  });
}
