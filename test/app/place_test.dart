import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/place_map.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/place.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../support/screen.dart';
import '../support/world.dart';

const _short = 'https://maps.google.com/?q=50.07035,18.92154';
const _long =
    'https://www.google.com/maps/search/?api=1&query=50.070345%2C18.921540'
    '&query_place_id=ChIJAAAAAAAAAAARgXgqNpQQvLc';
const _rough = '$_short&cid=13239475233312372865';

void main() {
  group('a location', () {
    test('is a name and a spot when it has a map link', () {
      for (final location in [
        'Zachodnia 47 $_short',
        'Zachodnia 47\n$_short',
        // How the name and the link of two lines end up in a field of one.
        'Zachodnia 47$_short',
        '$_short Zachodnia 47',
      ]) {
        final place = readPlace(location);
        expect(place.name, 'Zachodnia 47');
        expect(place.link, (
          url: Uri.parse(_short),
          latitude: 50.07035,
          longitude: 18.92154,
          rough: false,
        ));
      }
      final old = readPlace('Zachodnia 47 $_long');
      expect(old.name, 'Zachodnia 47');
      expect(old.link?.url, Uri.parse(_long));
      expect(old.link?.latitude, 50.070345);
      expect(old.link?.rough, isFalse);
      expect(readPlace('Bar $_short, floor 2').name, 'Bar , floor 2');
      expect(readPlace(_short).name, isEmpty);
      expect(
        readPlace('https://maps.google.com/?q=-33.9,-0.00000').link?.latitude,
        -33.9,
      );
    });

    test('is rough when only Google knows the spot', () {
      final place = readPlace('Park $_rough');
      expect(place.name, 'Park');
      expect(place.link?.url, Uri.parse(_rough));
      expect(place.link?.rough, isTrue);
    });

    test('is just words otherwise', () {
      for (final location in [
        '',
        'Rynek 1, Kraków',
        'https://zoom.us/j/1',
        'https://zoom.us/j/1?q=50.07035,18.92154',
        'https://maps.google.com/?q=Rynek+1',
        'https://maps.google.com/?q=95.0,18.92154',
        'https://maps.google.com/?q=50.0,218.92154',
      ]) {
        final place = readPlace(location);
        expect(place.name, location);
        expect(place.link, isNull);
      }
    });
  });

  group('on the screen', () {
    late World world;
    setUp(() => world = World());

    Json only() => world.google.accounts[me]!.events[me]!.values.single;

    Finder raw() => find.textContaining(RegExp('http|50.07'));

    MapOptions map(WidgetTester tester) =>
        tester.widget<FlutterMap>(find.byType(FlutterMap)).options;

    testWidgets('an event shows its place, not the link', (tester) async {
      world.event('party', 23, 18, more: {'location': 'Zachodnia 47 $_long'});
      final screen = Screen(tester, world);
      await screen.start();
      await screen.tap('View');
      await screen.tap('Day');
      expect(find.textContaining('18:00\nZachodnia 47'), findsOneWidget);
      expect(raw(), findsNothing);

      await screen.tap(screen.box('party'));
      expect(find.text('Zachodnia 47'), findsOneWidget);
      expect(raw(), findsNothing);
      expect(map(tester).initialCenter, const LatLng(50.070345, 18.92154));
      expect(find.byIcon(Icons.place), findsOneWidget);
      expect(find.text('© OpenStreetMap'), findsOneWidget);
      await screen.tap('Zachodnia 47');
      await screen.reach(find.byType(PlaceMap));
      expect(screen.opened, [Uri.parse(_long), Uri.parse(_long)]);
    });

    testWidgets('the schedule too', (tester) async {
      world.event('party', 23, 18, more: {'location': 'Zachodnia 47 $_short'});
      final screen = Screen(tester, world);
      await screen.start();
      await screen.tap('View');
      await screen.tap('Schedule');
      expect(find.textContaining('· Zachodnia 47'), findsOneWidget);
      expect(raw(), findsNothing);
    });

    testWidgets('a rough place is a circle', (tester) async {
      world.event('walk', 23, 18, more: {'location': _rough});
      final screen = Screen(tester, world);
      await screen.start();
      await screen.tap(screen.box('walk'));
      expect(find.text('On the map'), findsOneWidget);
      expect(find.byIcon(Icons.place), findsNothing);
      expect(find.byType(CircleLayer), findsOneWidget);
      expect(find.text('Somewhere here, tap for the spot'), findsOneWidget);
    });

    testWidgets('other places have no map', (tester) async {
      world.event('lunch', 23, 18, more: {'location': 'Rynek 1'});
      final screen = Screen(tester, world);
      await screen.start();
      await screen.tap(screen.box('lunch'));
      expect(find.byType(PlaceMap), findsNothing);
    });

    testWidgets('a dark map in the dark', (tester) async {
      Future<void> show(Brightness brightness) => tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: PlaceMap(readPlace(_short).link!, onTap: () {}),
        ),
      );
      TileLayer tiles() => tester.widget(find.byType(TileLayer));
      await show(Brightness.light);
      expect(tiles().tileBuilder, isNull);
      await show(Brightness.dark);
      await tester.pumpAndSettle();
      expect(tiles().tileBuilder, isNotNull);
    });

    testWidgets('a pasted link becomes a map', (tester) async {
      final screen = Screen(tester, world);
      await screen.start();
      await screen.tap('New event');
      await screen.type('Title', 'party');
      await screen.type('Place', 'Zachodnia 47 $_short');
      await tester.pumpAndSettle();
      expect(raw(), findsNothing);
      expect(find.widgetWithText(TextField, 'Zachodnia 47'), findsOneWidget);
      expect(map(tester).initialCenter, const LatLng(50.07035, 18.92154));

      // Another one takes its place; the name can be changed.
      await screen.type(
        'Place',
        'https://maps.google.com/?q=52.23000,21.01000',
      );
      await tester.pumpAndSettle();
      expect(map(tester).initialCenter, const LatLng(52.23, 21.01));
      await screen.type('Place', 'Czarek ');
      await screen.tap('Save');
      expect(
        only()['location'],
        'Czarek https://maps.google.com/?q=52.23000,21.01000',
      );
    });

    testWidgets('a link typed by hand waits until it is whole', (tester) async {
      final screen = Screen(tester, world);
      await screen.start();
      await screen.tap('New event');
      Future<void> byHand(String text) async {
        for (var i = 1; i <= text.length; i++) {
          await screen.type('Place', text.substring(0, i));
        }
        await tester.pumpAndSettle();
      }

      // Its first half is a link already, to a spot in the sea.
      await byHand('Kino $_rough');
      expect(find.byType(PlaceMap), findsNothing);
      await screen.type('Title', 'party');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Kino'), findsOneWidget);
      expect(find.byType(CircleLayer), findsOneWidget);
      expect(map(tester).initialCenter, const LatLng(50.07035, 18.92154));

      // Saving needs no other field first.
      await byHand('Dom $_short');
      await screen.tap('Save');
      expect(only()['location'], 'Dom $_short');
    });

    testWidgets('the map can be taken off', (tester) async {
      world.event('party', 23, 18, more: {'location': 'Zachodnia 47 $_long'});
      final screen = Screen(tester, world);
      await screen.start();
      await screen.tap(screen.box('party'));
      await screen.tap('Edit');
      expect(raw(), findsNothing);
      expect(find.byType(PlaceMap), findsOneWidget);
      await screen.reach('Remove from the map');
      expect(find.byType(PlaceMap), findsNothing);
      await screen.tap('Save');
      expect(only()['location'], 'Zachodnia 47');
    });
  });
}
