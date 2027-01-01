import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/edit_page.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/month_view.dart';
import 'package:google_calendar_client/app/schedule_view.dart';
import 'package:google_calendar_client/app/time_grid.dart';
import 'package:material_ui/material_ui.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  late World world;
  setUp(() => world = World());

  testWidgets('a month shows the events, as many as fit', (tester) async {
    world
      ..event('lunch', 23, 12)
      ..event('run', 24, 7)
      ..google.addEvent(
        me,
        home,
        'trip',
        title: 'trip',
        allDay: true,
        start: DateTime(2026, 12, 22),
        end: DateTime(2026, 12, 26),
      );
    for (var i = 0; i < 9; i++) {
      world.event('busy $i', 24, 8 + i);
    }
    final screen = Screen(tester, world);
    await screen.start();
    expect(find.text('Dec 2026'), findsOneWidget);
    expect(find.byType(MonthView), findsOneWidget);
    expect(tester.widgetList(find.text('Mon')), hasLength(1));
    expect(tester.getSize(screen.box('trip')).width, 4 * 400 / 7 - 2);
    expect(screen.box('lunch'), findsOneWidget);
    // Six rows fit; the last one tells about the rest.
    final boxes = tester.widgetList(find.byType(EventBox)).length;
    expect(find.text('+${12 - boxes}'), findsOneWidget);

    // The names get their time where there is room.
    await screen.start(width: 1200);
    expect(find.text('12:00 lunch'), findsOneWidget);
  });

  testWidgets('a day opens from the month, and back leads back', (
    tester,
  ) async {
    world.event('lunch', 23, 12);
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap('24');
    expect(find.byType(TimeGrid), findsOneWidget);
    expect(screen.repository.view, 'day');
    await screen.back();
    expect(find.byType(MonthView), findsOneWidget);

    // A view that was chosen is where one is; back leaves the app.
    await screen.tap('View');
    await screen.tap('Day');
    await screen.open(screen.box('lunch'));
    expect(find.text('Wed 23 Dec 2026, 12:00 – 13:00'), findsOneWidget);
    await screen.back();
    expect(find.byKey(const Key('now')), findsOneWidget);
    expect(
      tester
          .widget<PopScope>(find.byWidgetPredicate((w) => w is PopScope))
          .canPop,
      isTrue,
    );
    await screen.start();
    expect(find.byType(TimeGrid), findsOneWidget);
  });

  testWidgets('swiping turns the pages', (tester) async {
    world.google.addEvent(
      me,
      me,
      'may',
      title: 'may',
      start: DateTime(2028, 5, 20, 8),
      end: DateTime(2028, 5, 20, 9),
    );
    final screen = Screen(tester, world);
    await screen.start();
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Jan 2027'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Dec 2026'), findsOneWidget);

    // Far away is read when one goes there.
    await screen.tap('Dec 2026');
    await screen.tap(find.byIcon(Icons.edit_outlined));
    await tester.enterText(find.byType(TextField), '05/20/2028');
    await screen.tap('OK');
    expect(find.text('May 2028'), findsOneWidget);
    expect(screen.box('may'), findsOneWidget);
    await screen.tap('Today');
    expect(find.text('Dec 2026'), findsOneWidget);
    await screen.tap('Dec 2026');
    await screen.tap('Cancel');
    expect(find.text('Dec 2026'), findsOneWidget);
  });

  testWidgets('keys do it all', (tester) async {
    world.event('lunch', 23, 12);
    final screen = Screen(tester, world);
    await screen.start(width: 1200);
    expect(find.text('December 2026'), findsOneWidget);
    await screen.press(LogicalKeyboardKey.keyJ);
    await screen.press(LogicalKeyboardKey.keyN);
    expect(find.text('February 2027'), findsOneWidget);
    await screen.press(LogicalKeyboardKey.keyK);
    await screen.press(LogicalKeyboardKey.keyP);
    await screen.press(LogicalKeyboardKey.keyP);
    expect(find.text('November 2026'), findsOneWidget);
    await screen.press(LogicalKeyboardKey.keyT);
    expect(find.text('December 2026'), findsOneWidget);
    await screen.press(LogicalKeyboardKey.keyW);
    expect(tester.widget<TimeGrid>(find.byType(TimeGrid)).days, 7);
    await screen.press(LogicalKeyboardKey.keyD);
    expect(tester.widget<TimeGrid>(find.byType(TimeGrid)).days, 1);
    await screen.press(LogicalKeyboardKey.keyA);
    expect(find.byType(ScheduleView), findsOneWidget);
    await screen.press(LogicalKeyboardKey.keyM);
    expect(find.byType(MonthView), findsOneWidget);
    world.event('new', 23, 14);
    await screen.press(LogicalKeyboardKey.keyR);
    expect(screen.box('new'), findsOneWidget);
    await screen.press(LogicalKeyboardKey.keyC);
    expect(find.byType(EditPage), findsOneWidget);
    expect(find.text('13:00'), findsOneWidget);
    await screen.back();

    await screen.tap('Forward');
    expect(find.text('January 2027'), findsOneWidget);
    // The hour of now, on the day that is shown.
    await screen.press(LogicalKeyboardKey.keyC);
    expect(find.text('Fri 1 Jan 2027'), findsNWidgets(2));
    await screen.back();
    await screen.tap('Back');
    await screen.tap('Week');
    expect(tester.widget<TimeGrid>(find.byType(TimeGrid)).days, 7);
  });

  testWidgets('a week has hours, whole days and nights', (tester) async {
    world
      ..event('one', 23, 9, more: {'location': 'Room 1'})
      ..event('two', 23, 9)
      ..event(
        'declined',
        22,
        9,
        more: {
          'attendees': [
            {'email': me, 'self': true, 'responseStatus': 'declined'},
          ],
        },
      )
      ..google.accounts[me]!.settings['format24HourTime'] = 'false'
      ..google.accounts[me]!.settings['weekStart'] = '0';
    for (final (id, from, to, allDay) in [
      ('fair', DateTime(2026, 12, 18), DateTime(2026, 12, 22), true),
      ('trip', DateTime(2026, 12, 21, 9), DateTime(2026, 12, 23, 9), false),
      ('night', DateTime(2026, 12, 22, 22), DateTime(2026, 12, 23, 3), false),
      ('call', DateTime(2026, 12, 24, 9), DateTime(2026, 12, 24, 9, 10), false),
    ]) {
      world.google.addEvent(
        me,
        me,
        id,
        title: id,
        start: from,
        end: to,
        allDay: allDay,
      );
    }
    final screen = Screen(tester, world);
    await screen.start(width: 1200);
    await screen.press(LogicalKeyboardKey.keyW);
    double left(String title) => tester.getTopLeft(screen.box(title).last).dx;
    // Sunday first.
    expect(
      tester.getTopLeft(find.text('Sun')).dx,
      lessThan(tester.getTopLeft(find.text('Mon')).dx),
    );
    expect(find.text('8 AM'), findsOneWidget);
    expect(find.text('one\n9:00 AM\nRoom 1'), findsOneWidget);
    expect(left('two'), greaterThan(left('one')));
    expect(screen.box('fair'), findsOneWidget);
    expect(screen.box('trip'), findsOneWidget);
    // The night is on both its days.
    expect(screen.box('night'), findsNWidgets(2));
    expect(find.textContaining('call'), findsOneWidget);

    // The line of the time moves by itself.
    final before = tester.getTopLeft(find.byKey(const Key('now'))).dy;
    world.now = world.now.add(const Duration(hours: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('now'))).dy, before + 52);

    // The hours stay when the week changes.
    await tester.drag(find.text('8 AM'), const Offset(0, 104));
    await tester.pumpAndSettle();
    final eight = tester.getTopLeft(find.text('8 AM'));
    await screen.press(LogicalKeyboardKey.keyJ);
    await screen.press(LogicalKeyboardKey.keyK);
    expect(tester.getTopLeft(find.text('8 AM')), eight);
    await screen.press(LogicalKeyboardKey.keyJ);

    await screen.tap('30');
    expect(tester.widget<TimeGrid>(find.byType(TimeGrid)).days, 1);
    await screen.back();
    expect(tester.widget<TimeGrid>(find.byType(TimeGrid)).days, 7);
  });

  testWidgets('a tap on a crowded day of a week shows that day', (
    tester,
  ) async {
    world
      ..event('one', 23, 9)
      ..event('two', 23, 9);
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap('View');
    await screen.tap('Week');

    // Below the events, where there is nothing.
    await tester.tapAt(
      tester.getBottomLeft(screen.box('one')) + const Offset(4, 60),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TimeGrid>(find.byType(TimeGrid)).days, 1);
  });

  testWidgets('a schedule lists what comes', (tester) async {
    world
      ..event('lunch', 24, 12, more: {'location': 'Bar'})
      ..event(
        'no',
        24,
        14,
        more: {
          'attendees': [
            {'email': me, 'self': true, 'responseStatus': 'declined'},
          ],
        },
      )
      ..google.addEvent(
        me,
        me,
        'trip',
        title: 'trip',
        allDay: true,
        start: DateTime(2026, 12, 31),
        end: DateTime(2027, 1, 2),
      )
      ..google.addEvent(
        me,
        me,
        'eve',
        title: 'eve',
        allDay: true,
        start: DateTime(2026, 12, 25),
        end: DateTime(2026, 12, 26),
      );
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap('View');
    await screen.tap('Schedule');
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('January 2027'), findsOneWidget);
    expect(find.textContaining('12:00 – 13:00'), findsOneWidget);
    expect(find.textContaining('All-day'), findsOneWidget);
    expect(find.textContaining('Day 2/2'), findsOneWidget);
    expect(find.text('Until Fri 24 Dec 2027'), findsOneWidget);
    await screen.tap('lunch');
    expect(find.text('Thu 24 Dec 2026, 12:00 – 13:00'), findsOneWidget);
    await screen.back();
    await screen.tap('24');
    expect(find.byType(TimeGrid), findsOneWidget);
    await screen.back();
    expect(find.byType(ScheduleView), findsOneWidget);
  });

  testWidgets('new events go where one taps, and can be taken back', (
    tester,
  ) async {
    final screen = Screen(tester, world);
    await screen.start();
    await tester.longPress(find.text('26'));
    await tester.pumpAndSettle();
    expect(find.text('Sat 26 Dec 2026'), findsNWidgets(2));
    await screen.type('Title', 'cake');
    await screen.tap('Save');
    expect(screen.box('cake'), findsOneWidget);
    expect(world.google.accounts[me]!.events[me], hasLength(1));
    await screen.tap('Undo');
    expect(screen.box('cake'), findsNothing);
    expect(
      world.google.accounts[me]!.events[me]!.values.single['status'],
      'cancelled',
    );

    await screen.tap('23');
    final eight = tester.getTopLeft(find.text('08:00'));
    await tester.tapAt(eight + const Offset(100, 40));
    await tester.pumpAndSettle();
    expect(find.text('08:30'), findsOneWidget);
    expect(find.text('09:30'), findsOneWidget);
    await screen.back();
    await screen.tap('New');
    expect(find.text('13:00'), findsOneWidget);
  });

  testWidgets('without a calendar of ones own nothing is added', (
    tester,
  ) async {
    for (final calendar in world.google.accounts[me]!.calendars) {
      calendar['accessRole'] = 'reader';
    }
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap('New');
    expect(find.text('Read-only'), findsOneWidget);
  });
}
