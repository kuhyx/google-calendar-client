import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/event_page.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:material_ui/material_ui.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  late World world;
  setUp(() => world = World());

  testWidgets('an event tells all about it', (tester) async {
    world.event(
      'dinner',
      23,
      18,
      more: {
        'htmlLink': 'https://calendar.google.com/x',
        'hangoutLink': 'https://meet.google.com/abc',
        'location': 'Rynek 1, Kraków',
        'description': 'Menu: <a href="https://x.pl/menu">here</a>',
        'colorId': '11',
        'attendees': [
          {'email': me, 'self': true, 'responseStatus': 'accepted'},
          {
            'email': 'ann@x.pl',
            'displayName': 'Ann',
            'organizer': true,
            'responseStatus': 'declined',
          },
          {'email': 'bob@x.pl', 'responseStatus': 'tentative'},
          {'email': 'cy@x.pl', 'responseStatus': 'needsAction'},
        ],
      },
    );
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('dinner'));
    expect(find.text('Wed 23 Dec 2026, 18:00 – 19:00'), findsOneWidget);
    expect(find.text('comes'), findsOneWidget);
    expect(
      find.text('ann@x.pl · organizes it · does not come'),
      findsOneWidget,
    );
    expect(find.text('may come'), findsOneWidget);
    await screen.reach('cy@x.pl');
    expect(find.text('has not answered'), findsOneWidget);

    await screen.reach('Join the video call');
    await screen.reach('Open in Google Calendar');
    await screen.reach('Rynek 1, Kraków');
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await screen.tap('Rynek 1, Kraków');
    debugDefaultTargetPlatformOverride = null;
    final text = find.descendant(
      of: find.byType(LinkText),
      matching: find.byType(RichText),
    );
    await tester.ensureVisible(text);
    await tester.tapOnText(find.textRange.ofSubstring('https://x.pl/menu'));
    expect(screen.opened, [
      Uri.parse('https://meet.google.com/abc'),
      Uri.parse('https://calendar.google.com/x'),
      Uri.parse('geo:0,0?q=Rynek+1%2C+Krak%C3%B3w'),
      Uri.parse(
        'https://www.openstreetmap.org/search?query=Rynek+1%2C+Krak%C3%B3w',
      ),
      Uri.parse('https://x.pl/menu'),
    ]);

    screen.linkWorks = false;
    await screen.reach('Join the video call');
    expect(
      find.text('Nothing here can open https://meet.google.com/abc'),
      findsOneWidget,
    );
  });

  testWidgets('a place that is a link opens as one', (tester) async {
    world.event('call', 23, 18, more: {'location': 'https://zoom.us/j/1'});
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('call'));
    await screen.tap('https://zoom.us/j/1');
    expect(screen.opened, [Uri.parse('https://zoom.us/j/1')]);
  });

  testWidgets('times are told as short as can be', (tester) async {
    void add(String id, DateTime start, DateTime end, {bool allDay = false}) =>
        world.google.addEvent(
          me,
          me,
          id,
          title: id,
          start: start,
          end: end,
          allDay: allDay,
        );
    add('fair', DateTime(2026, 12, 22), DateTime(2026, 12, 25), allDay: true);
    add('trip', DateTime(2026, 12, 30, 9), DateTime(2027, 1, 2, 17));
    add('bell', DateTime(2026, 12, 23, 9), DateTime(2026, 12, 23, 9));
    final screen = Screen(tester, world);
    await screen.start(width: 1200);
    for (final (title, words) in [
      ('fair', 'Tue 22 Dec – Thu 24 Dec 2026'),
      ('trip', 'Wed 30 Dec 2026, 09:00 – Sat 2 Jan 2027, 17:00'),
      ('bell', 'Wed 23 Dec 2026, 09:00'),
    ]) {
      await screen.tap(screen.box(title).first);
      expect(find.text(words), findsOneWidget);
      await screen.tap('Close');
    }
  });

  testWidgets('an event of others cannot be changed', (tester) async {
    world.google.addCalendar(me, 'job', name: 'Job', role: 'reader');
    world.event('meeting', 23, 9, calendar: 'job');
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('meeting'));
    expect(find.text('Job'), findsOneWidget);
    expect(find.text(me), findsOneWidget);
    expect(find.byTooltip('Edit'), findsNothing);
    expect(find.byTooltip('Delete'), findsNothing);
  });

  Set<String> answer(WidgetTester tester) => tester
      .widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>))
      .selected;

  String said(String id, [String calendar = me]) =>
      ((world.at(id, calendar)!['attendees'] as List).first
              as Json)['responseStatus']
          as String;

  testWidgets('an invitation is answered, and taken back', (tester) async {
    world.event('talk', 23, 12, more: invited());
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('talk'));
    expect(find.text('Are you coming?'), findsOneWidget);
    expect(answer(tester), isEmpty);
    await screen.tap('No');
    expect(find.byType(EventPage), findsNothing);
    expect(find.text('Answered'), findsOneWidget);
    expect(said('talk'), 'declined');
    await screen.tap(screen.box('talk'));
    expect(answer(tester), {'declined'});
    // The same answer again is none.
    await screen.tap('No');
    expect(find.byType(EventPage), findsOneWidget);
    await screen.tap('Maybe');
    expect(said('talk'), 'tentative');
    await screen.tap('Undo');
    expect(said('talk'), 'declined');
  });

  testWidgets('an event without an invitation asks nothing', (tester) async {
    world.event('lunch', 23, 12);
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('lunch'));
    expect(find.text('Are you coming?'), findsNothing);
  });

  testWidgets('one day of an invitation is answered, or all', (tester) async {
    world.event('gym', 21, 7, recurrence: daily, more: invited());
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('gym').at(1));
    await screen.tap('Yes');
    expect(find.text('Answer a repeating event'), findsOneWidget);
    expect(find.text('This day and all after it'), findsNothing);
    await screen.press(LogicalKeyboardKey.escape);
    expect(find.byType(EventPage), findsOneWidget);
    expect(answer(tester), isEmpty);
    await screen.tap('Yes');
    await screen.tap('All days');
    expect(said('gym'), 'accepted');
  });

  testWidgets('who may only look signs in as who is invited', (tester) async {
    world
      ..share()
      ..event(
        'talk',
        23,
        12,
        calendar: job,
        more: invited(as: job),
      );
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('talk'));
    await screen.tap('Yes');
    expect(
      find.text('$me may only look at this calendar. Sign in as $job.'),
      findsOneWidget,
    );
    await screen.tap('Cancel');
    expect(world.oauth.hints, isEmpty);

    // It does not work out.
    world.oauth.email = null;
    await screen.tap('Yes');
    await screen.tap('Sign in');
    expect(find.text('Google did not get your consent.'), findsOneWidget);
    expect(find.byType(EventPage), findsOneWidget);
    expect(said('talk', job), 'needsAction');

    world.oauth.email = job;
    await screen.tap('Yes');
    await screen.tap('Sign in');
    expect(world.oauth.hints, [job, job]);
    expect(find.byType(EventPage), findsNothing);
    expect(said('talk', job), 'accepted');
    expect(screen.box('talk'), findsOneWidget);
    // From now on it is one tap.
    await screen.tap(screen.box('talk'));
    expect(answer(tester), {'accepted'});
    await screen.tap('No');
    expect(said('talk', job), 'declined');
  });

  for (final brightness in Brightness.values) {
    testWidgets('Undo can be read, ${brightness.name}', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      world.event('lunch', 23, 12);
      final screen = Screen(tester, world);
      await screen.start();
      await screen.tap(screen.box('lunch'));
      await screen.tap('Delete');
      final words = tester.renderObject<RenderParagraph>(find.text('Undo'));
      final bar = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      final light = words.text.style!.color!.computeLuminance();
      final behind = bar.color!.computeLuminance();
      final (high, low) = light > behind ? (light, behind) : (behind, light);
      expect((high + 0.05) / (low + 0.05), greaterThan(4.5));
    });
  }

  testWidgets('an event is deleted, and comes back with Undo', (tester) async {
    world.event('lunch', 23, 12);
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('lunch'));
    await screen.tap('Delete');
    expect(find.byType(EventPage), findsNothing);
    expect(screen.box('lunch'), findsNothing);
    expect(find.text('Deleted'), findsOneWidget);
    expect(world.at('lunch')!['status'], 'cancelled');
    await screen.tap('Undo');
    expect(screen.box('lunch'), findsOneWidget);
    expect(world.at('lunch')!['status'], 'confirmed');
  });

  testWidgets('of a repeating event one chooses how much goes', (tester) async {
    world.event('gym', 21, 7, recurrence: ['RRULE:FREQ=DAILY;COUNT=5']);
    final screen = Screen(tester, world);
    await screen.start();
    expect(screen.box('gym'), findsNWidgets(5));
    await screen.tap(screen.box('gym').at(1));
    expect(find.text('Every day, 5 times'), findsOneWidget);
    await screen.tap('Delete');
    await screen.press(LogicalKeyboardKey.escape);
    expect(find.byType(EventPage), findsOneWidget);
    await screen.tap('Delete');
    await screen.tap('Only this day');
    expect(screen.box('gym'), findsNWidgets(4));
    await screen.tap(screen.box('gym').at(1));
    await screen.tap('Delete');
    await screen.tap('This day and all after it');
    expect(screen.box('gym'), findsOneWidget);
    await screen.tap(screen.box('gym'));
    await screen.tap('Delete');
    await screen.tap('All days');
    expect(screen.box('gym'), findsNothing);
  });

  testWidgets('guests are told about it, or not', (tester) async {
    const guests = {
      'attendees': [
        {'email': 'ann@x.pl'},
      ],
    };
    world
      ..event('a', 21, 7, more: guests)
      ..event('b', 22, 7, more: guests);
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap(screen.box('a'));
    await screen.tap('Delete');
    await screen.tap('Cancel');
    expect(find.byType(EventPage), findsOneWidget);
    await screen.tap('Delete');
    await screen.tap('Tell them');
    await screen.tap(screen.box('b'));
    await screen.tap('Delete');
    await screen.tap('Do not tell');
    expect(
      [
        for (final url in world.google.urls)
          if (url.queryParameters['sendUpdates'] case final String told) told,
      ],
      ['all', 'none'],
    );
  });

  testWidgets('a rule nobody knows is still a rule', (tester) async {
    final repository = await world.start();
    await tester.pumpWidget(
      MaterialApp(
        home: EventPage(
          repository: repository,
          event: CalEvent(
            me,
            me,
            world.event('odd', 23, 7, recurrence: ['RDATE:20261224T060000Z']),
          ),
          openLink: (_) async => true,
        ),
      ),
    );
    expect(find.text('Repeats'), findsOneWidget);
  });
}
