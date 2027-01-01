import 'dart:convert';
import 'dart:io';

import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trip_map/trip_map.dart';

import '../support/screen.dart';
import '../support/world.dart';

/// The font the app is drawn in. The test's own font has no bold: the engine
/// fattens it past its box, where the contrast sample takes the smear for the
/// background.
Future<void> _loadRoboto() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('$dir/Roboto-$weight.ttf').readAsBytes();
    loader.addFont(bytes.then(ByteData.sublistView));
  }
  await loader.load();
}

/// Takes a toast away: design_system colours it when it is shown, so the
/// check's change of theme would leave it in the other theme's ink.
Future<void> dropToast(WidgetTester tester) async {
  ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
      .removeCurrentSnackBar();
  await tester.pumpAndSettle();
}

/// The pin where a trip ends is red inside a white edge (trip_map draws it with
/// shadows): 5.8:1 against that edge, which is what lies next to it (WCAG
/// 1.4.11). The check samples past the edge and reads the dark map.
final Map<Finder, String> pinOfTrip = {
  find.descendant(of: find.byType(TripMap), matching: find.byIcon(Icons.place)):
      'a white edge parts the pin from the map',
};

void main() {
  const channel = MethodChannel('google_calendar_client/handed');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late World world;
  String? waiting;

  setUpAll(_loadRoboto);
  setUp(() {
    world = World();
    waiting = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final text = waiting;
      waiting = null;
      return text;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  // The trip map asks for a folder to keep its tiles in.
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tiles;
  setUp(() {
    tiles = Directory.systemTemp.createTempSync('tiles');
    messenger.setMockMethodCallHandler(paths, (_) async => tiles.path);
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(paths, null);
    tiles.deleteSync(recursive: true);
  });

  void fill() {
    world
      ..share()
      ..event('lunch', 23, 12, more: {'location': 'Bar'})
      ..event('dinner', 23, 12, calendar: home, more: invited())
      ..event('gym', 22, 7, recurrence: daily)
      ..google.addEvent(
        me,
        me,
        'trip',
        title: 'trip',
        allDay: true,
        start: DateTime(2026, 12, 24),
        end: DateTime(2026, 12, 26),
      );
  }

  Future<Screen> start(WidgetTester tester, {double width = 400}) async {
    final screen = Screen(tester, world);
    await screen.start(width: width);
    return screen;
  }

  testWidgets('every view of the calendar', (tester) async {
    fill();
    final screen = await start(tester);
    await expectWcagAaa(tester);
    for (final view in ['Week', 'Day', 'Schedule']) {
      await screen.tap('View');
      await screen.tap(view);
      await expectWcagAaa(tester);
    }
  });

  testWidgets('wide, with the side panel', (tester) async {
    fill();
    final screen = await start(tester, width: 1280);
    await expectWcagAaa(tester);
    await screen.tap('Week');
    await expectWcagAaa(tester);
    await screen.open(screen.box('lunch').first);
    await expectWcagAaa(tester);
  });

  testWidgets('the calendars and the date picker', (tester) async {
    fill();
    final screen = await start(tester);
    await screen.tap('Calendars');
    await expectWcagAaa(tester);
    await screen.back();
    await screen.tap(find.text('Dec 2026'));
    await expectWcagAaa(tester);
  });

  testWidgets('an event, its questions and its form', (tester) async {
    fill();
    final screen = await start(tester);
    await screen.tap('View');
    await screen.tap('Day');
    await screen.open(screen.box('dinner').first);
    await expectWcagAaa(tester);
    await screen.tap('Delete');
    await expectWcagAaa(tester);
    await screen.back();
    await screen.back();
    await screen.open(screen.box('gym').first);
    await screen.tap('Edit');
    await expectWcagAaa(tester);
    await screen.tap('Save');
    await expectWcagAaa(tester);
  });

  testWidgets('a new event and its pickers', (tester) async {
    final screen = await start(tester);
    await screen.tap('New');
    await expectWcagAaa(tester);
    await screen.tap('13:00');
    await expectWcagAaa(tester);
    await screen.back();
    await screen.tap(find.text('Wed 23 Dec 2026').first);
    await expectWcagAaa(tester);
    await screen.back();
    await screen.choose('Repeat', 'Every week on Wed');
    await expectWcagAaa(tester);
  });

  testWidgets('events another app hands over', (tester) async {
    int at(int hour) => DateTime(2026, 12, 24, hour).millisecondsSinceEpoch;
    waiting = jsonEncode([
      {'title': 'Walk', 'start': at(9), 'end': at(10), 'location': 'Home'},
      {
        'title': 'Drive',
        'start': at(10),
        'end': at(11),
        'location': 'Bar https://maps.google.com/?q=50.07035,18.92154',
      },
    ]);
    await start(tester);
    await expectWcagAaa(tester);
  });

  testWidgets('who to write, and which days', (tester) async {
    fill();
    final screen = await start(tester);
    await screen.open(screen.box('dinner').first);
    await screen.tap('Edit');
    await screen.type('Title', 'Supper');
    await screen.tap('Save');
    expect(find.text('Guests?'), findsOneWidget);
    await expectWcagAaa(tester);
    await screen.tap('Cancel');
    await screen.back();
    await screen.tap('Discard');
    await screen.back();
    await screen.back();
    await screen.open(screen.box('gym').first);
    await screen.tap('Edit');
    await screen.type('Title', 'Run');
    await screen.tap('Save');
    expect(find.text('Following'), findsOneWidget);
    await expectWcagAaa(tester);
  });

  testWidgets('a trip, while it is added and after', (tester) async {
    final walk = TripRoute(
      from: const TripEnd(position: LatLng(50, 19), name: 'Home'),
      to: const TripEnd(position: LatLng(50.07, 18.92), name: 'Bar'),
      mode: TripMode.walk,
      start: DateTime(2026, 12, 24, 9).toUtc(),
      end: DateTime(2026, 12, 24, 10).toUtc(),
      legs: const [
        TripLeg(points: [LatLng(50, 19), LatLng(50.07, 18.92)], onFoot: true),
      ],
    );
    waiting = jsonEncode([
      {
        'title': 'Walk',
        'start': DateTime(2026, 12, 24, 9).millisecondsSinceEpoch,
        'end': DateTime(2026, 12, 24, 10).millisecondsSinceEpoch,
        'location': 'Bar https://maps.google.com/?q=50.07035,18.92154',
        'trip': '${walk.link}',
      },
    ]);
    final screen = await start(tester);
    expect(find.byType(TripMap), findsOneWidget);
    await expectWcagAaa(tester, except: pinOfTrip);
    await screen.tap('Save');
    await dropToast(tester);
    await screen.open(screen.box('Walk'));
    expect(find.byType(TripMap), findsOneWidget);
    await expectWcagAaa(tester, except: pinOfTrip);
    await screen.tap('Edit');
    await expectWcagAaa(tester, except: pinOfTrip);
  });

  testWidgets('a sign-in that fails', (tester) async {
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    world.oauth.email = null;
    await screen.tap('Google');
    expect(find.text('Declined'), findsOneWidget);
    await expectWcagAaa(tester);
  });

  testWidgets('signed out', (tester) async {
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    await expectWcagAaa(tester);
  });

  testWidgets('offline and a store that breaks', (tester) async {
    fill();
    final screen = await start(tester);
    world.secrets.broken = true;
    world.cache.broken = true;
    world.outbox.broken = true;
    await screen.tap('New');
    await screen.type('Title', 'Tea');
    await screen.reach('Save');
    await dropToast(tester);
    await expectWcagAaa(tester);
  });
}
