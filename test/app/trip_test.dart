import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/place_map.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:latlong2/latlong.dart';
import 'package:trip_map/trip_map.dart';

import '../support/maps.dart';
import '../support/screen.dart';
import '../support/world.dart';

const _home = TripEnd(position: LatLng(52.23, 20.98), name: 'Home');
const _stop = TripEnd(position: LatLng(52.22, 20.99), name: 'Szramka');
const _work = TripEnd(position: LatLng(52.17, 21.05), name: 'Work');

TripRoute _route(TripEnd from, TripEnd to, int hour) => TripRoute(
  from: from,
  to: to,
  mode: TripMode.walk,
  start: DateTime(2026, 12, 24, hour).toUtc(),
  end: DateTime(2026, 12, 24, hour, 20).toUtc(),
  legs: [
    TripLeg(points: [from.position, to.position], onFoot: true),
  ],
);

Json _event(String title, TripRoute route) => {
  'title': title,
  'start': route.start.millisecondsSinceEpoch,
  'end': route.end.millisecondsSinceEpoch,
  'location': 'Home https://maps.google.com/?q=52.23000,20.98000',
  'trip': '${route.link}',
};

void main() {
  const channel = MethodChannel('google_calendar_client/handed');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final walk = _route(_home, _stop, 9);
  final further = _route(_stop, _work, 10);
  late World world;
  late Screen screen;
  String? waiting;

  setUp(() {
    world = World();
    messenger.setMockMethodCallHandler(channel, (call) async {
      final text = waiting;
      waiting = null;
      return text;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  // Starts with what Transit hands over.
  Future<void> hand(WidgetTester tester, List<Json> events) async {
    waiting = jsonEncode(events);
    screen = Screen(tester, world);
    await screen.start();
  }

  List<TripRoute> routes(WidgetTester tester) =>
      tester.widget<TripMap>(find.byType(TripMap)).routes;

  testWidgets('a trip is a map while it is added and after', (tester) async {
    await hand(tester, [_event('Walk to Szramka', walk)]);
    expect(routes(tester).single.link, walk.link);
    // The spot where it starts is on that map too.
    expect(find.byType(PlaceMap), findsNothing);
    await screen.reach('Open in Transit');
    expect(screen.opened, [walk.link]);

    await screen.tap('Save');
    await screen.tap(screen.box('Walk to Szramka'));
    expect(routes(tester).single.link, walk.link);
    expect(find.byType(PlaceMap), findsNothing);
    await screen.reach(
      find.ancestor(of: find.byType(TripMap), matching: find.byType(AppTap)),
    );
    expect(screen.opened, [walk.link, walk.link]);
  });

  testWidgets('a phone without Transit gets a web page', (tester) async {
    await hand(tester, [_event('Walk to Szramka', walk)]);
    screen.linkWorks = false;
    await screen.reach('Open in Transit');
    expect(screen.opened, [walk.link, walk.webLink]);
    expect(find.textContaining('Nothing here can open'), findsOneWidget);
  });

  testWidgets('a computer opens the web page at once', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await hand(tester, [_event('Walk to Szramka', walk)]);
    await screen.reach('Open the trip');
    expect(screen.opened, [walk.webLink]);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('an event that was moved opens at its own time', (tester) async {
    final chunks = {'trip0': '${walk.link}'};
    world.event(
      'later',
      25,
      18,
      more: {
        'extendedProperties': {'private': chunks},
      },
    );
    screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('later'));
    expect(routes(tester).single.start, DateTime(2026, 12, 25, 18));
    await screen.tap('Edit');
    expect(routes(tester).single.start, DateTime(2026, 12, 25, 18));
  });

  testWidgets('an event of Google Maps opens in Transit', (tester) async {
    world.event('Praca', 25, 9, more: {'description': mapsText});
    screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('Praca'));
    final route = routes(tester).single;
    expect(route.to.name, 'AI Clearing');
    expect(route.start, DateTime(2026, 12, 25, 9));
    await screen.reach('Open in Transit');
    expect(screen.opened, [route.link]);
    // To look at it changes nothing at Google.
    expect(world.at('Praca'), isNot(contains('extendedProperties')));
  });

  testWidgets('a way of Google Maps that is lost leaves the place', (
    tester,
  ) async {
    world
      ..leads.clear()
      ..event(
        'Praca',
        25,
        9,
        more: {
          'description': mapsText,
          'location': 'Home https://maps.google.com/?q=52.23000,20.98000',
        },
      );
    screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('Praca'));
    expect(find.byType(TripMap), findsNothing);
    expect(find.byType(PlaceMap), findsOneWidget);
  });

  testWidgets('a trip can be taken off an event', (tester) async {
    await hand(tester, [_event('Walk to Szramka', walk)]);
    await screen.reach('Remove the trip');
    expect(find.byType(TripMap), findsNothing);
    expect(find.byType(PlaceMap), findsOneWidget);
    await screen.tap('Save');
    final event = world.google.accounts[me]!.events[me]!.values.single;
    expect(event.containsKey('extendedProperties'), isFalse);
  });

  testWidgets('trips in a row are one map, each opens by itself', (
    tester,
  ) async {
    await hand(tester, [
      _event('Walk to Szramka', walk),
      _event('Walk to work', further),
      {..._event('Cinema', walk), 'trip': 'nonsense'},
    ]);
    expect(routes(tester).map((route) => route.link), [
      walk.link,
      further.link,
    ]);
    expect(find.byTooltip('Open in Transit'), findsNWidgets(2));
    await screen.reach(find.byTooltip('Open in Transit').last);
    expect(screen.opened, [further.link]);
  });
}
