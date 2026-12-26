import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/add_all_page.dart';
import 'package:google_calendar_client/app/edit_page.dart';
import 'package:google_calendar_client/app/home_page.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  const channel = MethodChannel('google_calendar_client/handed');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late World world;
  String? waiting;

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

  int at(int day, int hour, [int minute = 0]) =>
      DateTime(2026, 12, day, hour, minute).millisecondsSinceEpoch;

  final walk = {
    'title': 'Walk to Szramka',
    'start': at(24, 9),
    'end': at(24, 9, 20),
    'location': 'Home',
    'description': 'Walk 20 min',
  };
  final drive = {
    'title': 'Car to Multikino',
    'start': at(24, 9, 20),
    'end': at(24, 9, 45),
    'location': 'Szramka https://maps.google.com/?q=50.07035,18.92154',
  };

  List<Json> kept([String calendar = me]) =>
      world.google.accounts[me]!.events[calendar]!.values.toList();

  // What Android does when another app hands over [events] to the open app.
  Future<void> hand(WidgetTester tester, List<Json> events) async {
    waiting = jsonEncode(events);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('arrived')),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  testWidgets('one event opens filled in and is added when saved', (
    tester,
  ) async {
    waiting = jsonEncode([walk]);
    final screen = Screen(tester, world);
    await screen.start();
    expect(find.byType(EditPage), findsOneWidget);
    expect(find.text('Walk to Szramka'), findsOneWidget);
    expect(find.text('Thu 24 Dec 2026'), findsNWidgets(2));
    expect(find.text('09:00'), findsOneWidget);
    expect(find.text('09:20'), findsOneWidget);
    // All is filled in: a keyboard would only hide it.
    expect(tester.testTextInput.isVisible, isFalse);
    expect(kept(), isEmpty);

    await screen.tap('Save');
    expect(kept().single, containsPair('summary', 'Walk to Szramka'));
    expect(kept().single, containsPair('location', 'Home'));
    expect(kept().single, containsPair('description', 'Walk 20 min'));
    expect(CalEvent(me, me, kept().single).end, DateTime(2026, 12, 24, 9, 20));
    expect(find.byType(HomePage), findsOneWidget);
  });

  testWidgets('several events are added at once, and taken back at once', (
    tester,
  ) async {
    final screen = Screen(tester, world);
    await screen.start();
    expect(find.byType(EditPage), findsNothing);
    await hand(tester, [walk, drive]);
    expect(find.byType(AddAllPage), findsOneWidget);
    expect(find.text('Add 2 events'), findsOneWidget);
    expect(find.text('Walk to Szramka'), findsOneWidget);
    expect(find.text('Thu 24 Dec 2026, 09:00 – 09:20\nHome'), findsOneWidget);
    // The link to the map is not for reading.
    expect(
      find.text('Thu 24 Dec 2026, 09:20 – 09:45\nSzramka'),
      findsOneWidget,
    );

    await screen.choose('Calendar', 'Home');
    await screen.tap('Add all');
    expect(find.byType(AddAllPage), findsNothing);
    expect(find.text('2 events added'), findsOneWidget);
    expect(kept(), isEmpty);
    expect(kept(home).map((event) => event['summary']), [
      'Walk to Szramka',
      'Car to Multikino',
    ]);
    expect(kept(home).last['location'], drive['location']);

    await screen.tap('Undo');
    expect(kept(home).map((event) => event['status']), [
      'cancelled',
      'cancelled',
    ]);
  });

  testWidgets('the list says which events repeat', (tester) async {
    final screen = Screen(tester, world);
    await screen.start();
    await hand(tester, [
      walk,
      {...drive, 'rule': 'FREQ=WEEKLY;UNTIL=20270930T215959Z'},
    ]);
    expect(find.text('Thu 24 Dec 2026, 09:00 – 09:20\nHome'), findsOneWidget);
    expect(
      find.text(
        'Thu 24 Dec 2026, 09:20 – 09:45\n'
        'Every week, until 30 Sep 2027\nSzramka',
      ),
      findsOneWidget,
    );
    await screen.tap('Add all');
    expect(kept().last['recurrence'], [
      'RRULE:FREQ=WEEKLY;UNTIL=20270930T215959Z',
    ]);
  });

  testWidgets('closing the list adds nothing', (tester) async {
    final screen = Screen(tester, world);
    await screen.start();
    await hand(tester, [walk, drive]);
    await screen.tap('Close');
    expect(find.byType(AddAllPage), findsNothing);
    expect(kept(), isEmpty);
    expect(kept(home), isEmpty);
  });

  testWidgets('the days of the events are shown', (tester) async {
    final screen = Screen(tester, world);
    await screen.start();
    final may = DateTime(2027, 5, 4, 10);
    await hand(tester, [
      {
        'title': 'Trip',
        'start': may.millisecondsSinceEpoch,
        'end': may.add(const Duration(hours: 1)).millisecondsSinceEpoch,
      },
    ]);
    await screen.tap('Save');
    expect(find.text('May 2027'), findsOneWidget);
    expect(screen.box('Trip'), findsOneWidget);
  });

  testWidgets('without a calendar to write to it says so', (tester) async {
    for (final calendar in world.google.accounts[me]!.calendars) {
      calendar['accessRole'] = 'reader';
    }
    final screen = Screen(tester, world);
    await screen.start();
    await hand(tester, [walk]);
    expect(find.byType(EditPage), findsNothing);
    expect(
      find.text('You have no calendar that you may write to.'),
      findsOneWidget,
    );
  });

  testWidgets('what cannot be read is told', (tester) async {
    waiting = 'nonsense';
    final screen = Screen(tester, world);
    await screen.start();
    expect(find.byType(EditPage), findsNothing);
    expect(
      find.text('The other app sent events that cannot be read.'),
      findsOneWidget,
    );
  });

  group('reading', () {
    final now = DateTime(2026, 12, 23, 12, 34);
    List<Handed> read(Object? json) => readHanded(jsonEncode(json), now);

    test('whole days are the days of the calendar, not of the time zone', () {
      final [event] = read([
        {
          'title': 'Trip',
          'allDay': true,
          'start': DateTime.utc(2026, 12, 24).millisecondsSinceEpoch,
          'end': DateTime.utc(2026, 12, 26).millisecondsSinceEpoch,
        },
      ]);
      expect(event.allDay, isTrue);
      expect(event.start, DateTime(2026, 12, 24));
      expect(event.end, DateTime(2026, 12, 26));
    });

    test('a day without an end is one day', () {
      final [event] = read([
        {
          'allDay': true,
          'start': DateTime.utc(2026, 12, 24).millisecondsSinceEpoch,
        },
      ]);
      expect(event.end, DateTime(2026, 12, 25));
    });

    test('what is left out is guessed: an hour from the next full one', () {
      final [event] = read([<String, Object?>{}]);
      expect(event.title, isEmpty);
      expect(event.location, isEmpty);
      expect(event.description, isEmpty);
      expect(event.recurrence, isEmpty);
      expect(event.start, DateTime(2026, 12, 23, 13));
      expect(event.end, DateTime(2026, 12, 23, 14));
    });

    test('a rule makes it repeat', () {
      final [event] = read([
        {'rule': 'FREQ=DAILY'},
      ]);
      expect(event.recurrence, daily);
    });

    test('anything else is refused', () {
      for (final wrong in [
        'text',
        [1],
        [
          {'start': 'noon'},
        ],
      ]) {
        expect(() => read(wrong), throwsFormatException, reason: '$wrong');
      }
    });
  });
}
