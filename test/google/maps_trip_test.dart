import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/google/maps_trip.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:trip_map/trip_map.dart';

import '../support/maps.dart';

const _data =
    'data=!4m14!4m13!1m5!1m1!1s0x1:0x2!2m2!1d20.98!2d52.23'
    '!1m5!1m1!1s0x3:0x4!2m2!1d21.05!2d52.17';
const _long = 'https://www.google.com/maps/dir/Dom,+Wolska+1/Kino+A%2BB/$_data';

void main() {
  late List<Uri> asked;
  late MemoryStore kept;
  late Map<String, String> leads;
  late bool offline;

  setUp(() {
    asked = [];
    kept = MemoryStore();
    leads = {mapsShort: mapsLong};
    offline = false;
  });

  // The app after a start.
  MapsTrips start() => MapsTrips(
    client: MockClient((request) async {
      asked.add(request.url);
      expect(request.followRedirects, isFalse);
      if (offline) throw http.ClientException('No network');
      final to = leads['${request.url}'];
      return http.Response(
        '',
        to == null ? 404 : 302,
        headers: {'location': ?to},
      );
    }),
    kept: kept,
  );

  CalEvent event(String description, {bool allDay = false}) =>
      CalEvent('me', 'me', {
        'id': 'trip',
        'description': description,
        'start': timeJson(DateTime(2027, 2, 3, 9, 46), allDay: allDay),
        'end': timeJson(DateTime(2027, 2, 3, 10, 29), allDay: allDay),
      });

  Future<TripRoute?> read(String description) =>
      start().tripOf(event(description));

  test('an event of Google Maps is a trip for Transit', () async {
    final found = await read(mapsText);
    // What Transit gets is the link.
    final route = TripRoute.read('${found!.link}')!;
    expect(route.mode, TripMode.transit);
    expect(route.from.name, '');
    expect(route.from.position, const LatLng(52.2285, 20.9661));
    expect(route.to.name, 'AI Clearing');
    expect(route.to.position, const LatLng(52.19491, 21.04782));
    expect(route.start, DateTime(2027, 2, 3, 9, 46).toUtc());
    expect(route.end, DateTime(2027, 2, 3, 10, 29).toUtc());
    expect(route.legs.map((leg) => leg.label), ['11', '19']);
    expect(route.legs.any((leg) => leg.onFoot), isFalse);
  });

  test('the text may be HTML', () async {
    final route = await read(
      '${mapsText.replaceAll('\n', '<br>').replaceAll(mapsShort, '')}'
      '<a href="$mapsShort">$mapsShort</a>',
    );
    expect(route!.legs.map((leg) => leg.label), ['11', '19']);
  });

  test('a long link needs no network', () async {
    for (final (number, mode) in const [
      (0, TripMode.car),
      (1, TripMode.bike),
      (2, TripMode.walk),
      (3, TripMode.transit),
    ]) {
      final route = await read('$_long!3e$number');
      expect(route!.mode, mode);
      expect(route.from.name, 'Dom, Wolska 1');
      expect(route.from.position, const LatLng(52.23, 20.98));
      expect(route.to.name, 'Kino A+B');
      expect(route.to.position, const LatLng(52.17, 21.05));
      expect(route.legs, isEmpty);
    }
    expect(asked, isEmpty);
  });

  test('a short link is followed once, then known without a network', () async {
    final trips = start();
    await trips.tripOf(event(mapsText));
    await trips.tripOf(event(mapsText));
    offline = true;
    expect(await start().tripOf(event(mapsText)), isNotNull);
    expect(asked, [Uri.parse(mapsShort)]);
  });

  test('without a network there is no trip, and later there is', () async {
    final trips = start();
    offline = true;
    expect(await trips.tripOf(event(mapsText)), isNull);
    offline = false;
    expect(await trips.tripOf(event(mapsText)), isNotNull);
  });

  test('a damaged list of links is made anew', () async {
    kept.text = '{"half';
    expect(await read(mapsText), isNotNull);
    expect(kept.text, contains(mapsShort));
  });

  test('a short link may lead to another one, but not in circles', () async {
    const newer = 'https://maps.app.goo.gl/abc';
    leads = {mapsShort: newer, newer: mapsLong};
    expect(await read(mapsText), isNotNull);
    kept.text = null;
    leads = {mapsShort: newer, newer: mapsShort};
    expect(await read(mapsText), isNull);
  });

  test('what is no trip stays as it is', () async {
    expect(await read('Bring a cake'), isNull);
    // Only Google's own short links are followed.
    expect(await read('https://goo.gl/abc https://bit.ly/maps/x'), isNull);
    expect(asked, isEmpty);
    expect(await start().tripOf(event(mapsText, allDay: true)), isNull);
    expect(asked, isEmpty);

    leads = {};
    expect(await read(mapsText), isNull);
    for (final to in [
      'https://www.google.com/maps/place/Kino/data=!3m1!4b1',
      'https://evil.example/maps/dir/1,2/3,4/$_data!3e3',
      // No way to travel, one that Transit does not know, no places at all.
      _long,
      '$_long!3e4',
      'https://www.google.com/maps/dir/Dom/Kino/',
      'https://www.google.com/maps/dir/Dom/Kino/data=!4m2!4m1!3e3',
      'https://www.google.com/maps/dir/Dom/Kino/data=!4mx!nonsense',
      // Transit has no trips by way of somewhere.
      'https://www.google.com/maps/dir/1,2/3,4/5,6/data=!4m2!4m1!3e0',
      'https://www.google.com/maps/dir/91,2/3,4/data=!4m2!4m1!3e0',
    ]) {
      leads = {mapsShort: to};
      kept.text = null;
      expect(await read(mapsText), isNull, reason: to);
    }
  });
}
