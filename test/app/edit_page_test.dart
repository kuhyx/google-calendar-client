import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/edit_page.dart';
import 'package:google_calendar_client/app/event_page.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  late World world;
  setUp(() => world = World());

  Json only() => world.google.accounts[me]!.events[me]!.values.single;

  Future<Screen> open(
    WidgetTester tester, [
    String? title,
    double width = 400,
  ]) async {
    final screen = Screen(tester, world);
    await screen.start(width: width);
    if (title == null) {
      await screen.tap('New event');
    } else {
      await screen.tap(screen.box(title).first);
      await screen.tap('Edit');
    }
    return screen;
  }

  // Types a date into the picker that is open.
  Future<void> date(Screen screen, String date) async {
    await screen.tap(find.byIcon(Icons.edit_outlined));
    await screen.tester.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      date,
    );
    await screen.tap('OK');
  }

  Future<void> time(Screen screen, String hour, String minute) async {
    await screen.tap(find.byIcon(Icons.keyboard_outlined));
    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await screen.tester.enterText(fields.first, hour);
    await screen.tester.enterText(fields.last, minute);
    await screen.tap('OK');
  }

  testWidgets('a new event has all one gave it', (tester) async {
    final screen = await open(tester);
    await screen.type('Title', ' Dinner ');
    await screen.tap('13:00');
    await time(screen, '18', '30');
    // The end comes along.
    expect(find.text('19:30'), findsOneWidget);
    await screen.tap('19:30');
    await time(screen, '21', '00');
    await screen.tap(find.text('Wed 23 Dec 2026').first);
    await date(screen, '12/24/2026');
    expect(find.text('Thu 24 Dec 2026'), findsNWidgets(2));
    await screen.type('Place', 'Bar');
    await screen.type('Guests', 'ann@x.pl; bob@x.pl');
    await tester.ensureVisible(find.widgetWithText(TextField, 'Text'));
    await screen.type('Text', 'Bring cake');
    await screen.reach('Tomato');
    await screen.tap('Save');
    await screen.tap('Tell them');
    expect(find.text('Added'), findsOneWidget);
    expect(only(), containsPair('summary', 'Dinner'));
    expect(only(), containsPair('location', 'Bar'));
    expect(only(), containsPair('description', 'Bring cake'));
    expect(only(), containsPair('colorId', '11'));
    expect(only()['attendees'], [
      {'email': 'ann@x.pl'},
      {'email': 'bob@x.pl'},
    ]);
    final event = CalEvent(me, me, only());
    expect(event.start, DateTime(2026, 12, 24, 18, 30));
    expect(event.end, DateTime(2026, 12, 24, 21));
  });

  testWidgets('a whole day has no hours', (tester) async {
    final screen = await open(tester);
    await screen.tap('All day');
    expect(find.text('13:00'), findsNothing);
    expect(find.text('Wed 23 Dec 2026'), findsNWidgets(2));
    await screen.tap(find.text('Wed 23 Dec 2026').last);
    await date(screen, '12/25/2026');
    await screen.tap(find.text('Wed 23 Dec 2026'));
    await date(screen, '12/28/2026');
    expect(find.text('Wed 30 Dec 2026'), findsOneWidget);
    // An end before the start is seen.
    await screen.tap(find.text('Wed 30 Dec 2026'));
    await date(screen, '12/27/2026');
    await screen.tap('Save');
    expect(find.text('It ends before it starts.'), findsOneWidget);
    await screen.tap(find.text('Sun 27 Dec 2026'));
    await date(screen, '12/29/2026');
    await screen.tap('Save');
    expect(only()['start'], containsPair('date', '2026-12-28'));
    expect(only()['end'], containsPair('date', '2026-12-30'));
  });

  testWidgets('hours come back when a day is not whole', (tester) async {
    world.google
      ..addEvent(
        me,
        me,
        'fair',
        title: 'fair',
        allDay: true,
        start: DateTime(2026, 12, 23),
        end: DateTime(2026, 12, 25),
      )
      ..addEvent(
        me,
        home,
        'bell',
        title: 'bell',
        start: DateTime(2026, 12, 21, 8),
        end: DateTime(2026, 12, 21, 8),
      );
    var screen = await open(tester, 'fair');
    await screen.tap('All day');
    expect(find.text('09:00'), findsOneWidget);
    expect(find.text('Thu 24 Dec 2026'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    // Back again it is what it was, so there is nothing to save.
    await screen.tap('All day');
    await screen.tap('Save');
    expect(find.text('Changed'), findsNothing);

    screen = await open(tester, 'bell');
    await screen.tap('All day');
    await screen.tap('Save');
    expect(world.at('bell', home)!['end'], containsPair('date', '2026-12-22'));
  });

  testWidgets('an event changes, and its HTML stays when not touched', (
    tester,
  ) async {
    world.event('lunch', 23, 12, more: {'description': '<b>Hi</b>'});
    final screen = await open(tester, 'lunch', 1200);
    expect(find.widgetWithText(TextField, 'Hi'), findsOneWidget);
    await screen.type('Title', 'late lunch');
    await screen.choose('Calendar', 'Home');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await screen.press(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(find.text('Changed'), findsOneWidget);
    final moved = world.at('lunch', home)!;
    expect(moved, containsPair('summary', 'late lunch'));
    expect(moved, containsPair('description', '<b>Hi</b>'));
    await screen.tap('Undo');
    expect(world.at('lunch'), containsPair('summary', 'lunch'));
  });

  testWidgets('a guest needs an address', (tester) async {
    world.event(
      'lunch',
      23,
      12,
      more: {
        'attendees': [
          {'email': 'ann@x.pl', 'responseStatus': 'accepted'},
        ],
      },
    );
    final screen = await open(tester, 'lunch');
    await screen.type('Guests', 'ann@x.pl, bob');
    await screen.tap('Save');
    expect(find.text('bob is no address.'), findsOneWidget);
    await screen.type('Guests', 'ann@x.pl, bob@x.pl');
    await screen.tap('Save');
    await screen.tap('Cancel');
    expect(find.byType(EditPage), findsOneWidget);
    await screen.tap('Save');
    await screen.tap('Do not tell');
    // What Ann said is not forgotten.
    expect(world.at('lunch')!['attendees'], [
      {'email': 'ann@x.pl', 'responseStatus': 'accepted'},
      {'email': 'bob@x.pl'},
    ]);
  });

  testWidgets('Ctrl+S saves before a field was touched', (tester) async {
    world.event('lunch', 23, 12);
    final screen = await open(tester, 'lunch');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await screen.press(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(find.byType(EditPage), findsNothing);
  });

  testWidgets('Escape closes the page, on a phone and in a window', (
    tester,
  ) async {
    world.event('lunch', 23, 12);
    for (final width in [400.0, 1280.0]) {
      final screen = Screen(tester, world);
      await screen.start(width: width);
      await screen.tap('New event');
      await screen.press(LogicalKeyboardKey.escape);
      expect(find.byType(EditPage), findsNothing);
      await screen.tap('New event');
      await screen.type('Title', 'x');
      await screen.press(LogicalKeyboardKey.escape);
      expect(find.text('Discard your changes?'), findsOneWidget);
      await screen.tap('Discard');
      expect(find.byType(EditPage), findsNothing);
      await screen.tap(screen.box('lunch'));
      expect(find.byType(EventPage), findsOneWidget);
      await screen.press(LogicalKeyboardKey.escape);
      expect(find.byType(EventPage), findsNothing);
    }
  });

  testWidgets('what one typed is not lost by accident', (tester) async {
    final screen = await open(tester);
    await screen.type('Title', 'x');
    await screen.back();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await screen.tap('Cancel');
    expect(find.byType(EditPage), findsOneWidget);
    await screen.tap('Close');
    await screen.tap('Discard');
    expect(find.byType(EditPage), findsNothing);
    await screen.tap('New event');
    await screen.back();
    expect(find.byType(EditPage), findsNothing);
    // Nor does a picker that is closed change anything.
    await screen.tap('New event');
    await screen.tap('13:00');
    await screen.tap('Cancel');
    await screen.tap(find.text('Wed 23 Dec 2026').first);
    await screen.tap('Cancel');
    await screen.tap('Close');
    expect(find.byType(EditPage), findsNothing);
  });

  testWidgets('a new event can repeat as one likes', (tester) async {
    final screen = await open(tester);
    await screen.type('Title', 'gym');
    await screen.choose('Repeat', 'Every week on Wed');
    await screen.reach('Less often');
    await screen.reach('Less often');
    expect(find.text('Every 3 weeks'), findsOneWidget);
    await screen.tap('More often');
    await screen.reach('Fri');
    await screen.reach('Wed');
    // The last day cannot go.
    await screen.reach('Fri');
    expect(
      find.text('Every 2 weeks on Fri', skipOffstage: false),
      findsWidgets,
    );
    await screen.reach('Wed');
    await screen.reach('No end');
    await screen.tap('Cancel');
    await screen.reach('No end');
    await date(screen, '01/31/2027');
    expect(find.text('Until Sun 31 Jan 2027'), findsOneWidget);
    await screen.reach(find.byTooltip('No end'));
    expect(find.text('No end'), findsOneWidget);
    await screen.reach('No end');
    await date(screen, '01/31/2027');
    await screen.tap('Save');
    // The end of that day here, as Google wants it: in UTC.
    final until = DateFormat(
      "yyyyMMdd'T'HHmmss'Z'",
    ).format(DateTime(2027, 1, 31, 23, 59, 59).toUtc());
    expect(only()['recurrence'], [
      'RRULE:FREQ=WEEKLY;BYDAY=WE,FR;INTERVAL=2;UNTIL=$until',
    ]);
  });

  testWidgets('a rule follows its event to another day', (tester) async {
    final screen = await open(tester);
    await screen.choose('Repeat', 'Every week on Wed');
    await tester.ensureVisible(find.text('Starts'));
    await screen.tap(find.text('Wed 23 Dec 2026').first);
    await date(screen, '12/25/2026');
    expect(find.text('Every week on Fri'), findsOneWidget);
  });

  testWidgets('a series changes for a day, or gets another rule', (
    tester,
  ) async {
    world.event(
      'gym',
      21,
      7,
      recurrence: ['RRULE:FREQ=DAILY;COUNT=5', 'EXDATE:20261223T060000Z'],
    );
    var screen = await open(tester, 'gym');
    expect(find.text('5 times'), findsOneWidget);
    expect(
      find.text('A repeating event stays in its calendar.'),
      findsOneWidget,
    );
    await screen.type('Title', 'run');
    await screen.tap('Save');
    await screen.press(LogicalKeyboardKey.escape);
    expect(find.byType(EditPage), findsOneWidget);
    await screen.tap('Save');
    await screen.tap('Only this day');
    expect(screen.box('run'), findsOneWidget);
    expect(screen.box('gym'), findsNWidgets(4));

    screen = await open(tester, 'gym');
    await screen.reach('Less often');
    await screen.tap('Save');
    expect(find.text('Only this day'), findsNothing);
    await screen.tap('All days');
    expect(world.at('gym')!['recurrence'], [
      'RRULE:FREQ=DAILY;COUNT=5;INTERVAL=2',
      'EXDATE:20261223T060000Z',
    ]);

    screen = await open(tester, 'gym');
    await screen.choose('Repeat', 'Does not repeat');
    await screen.tap('Save');
    await screen.tap('All days');
    expect(world.at('gym')!['recurrence'], anyOf(isNull, isEmpty));
  });
}
