import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/cli/cli.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:http/http.dart' as http;

import '../support/world.dart';

void main() {
  late World world;
  late List<String> said;
  late List<String> told;
  late String accounts;

  setUp(() {
    world = World()
      ..event('a', 23, 9, more: {'location': 'Office'})
      ..event('gym', 21, 7, recurrence: ['RRULE:FREQ=DAILY;COUNT=5']);
    accounts = '{"$me": "refresh-$me"}';
    said = [];
    told = [];
  });

  Future<int> run(List<String> arguments) => runCli(
    arguments,
    oauth: world.oauth,
    secrets: () async => '{"accounts": $accounts}',
    say: said.add,
    tell: told.add,
  );

  /// Runs what has to work and gives back what it said.
  Future<List<String>> ok(List<String> arguments) async {
    said.clear();
    expect(await run(arguments), 0, reason: '$told');
    return [...said];
  }

  /// The id at the end of the only line of [lines].
  String id(List<String> lines) => lines.single.split('  ').last;

  const december = ['list', '--from', '2026-12-21', '--to', '2026-12-27'];

  test('help says what there is', () async {
    expect(
      (await ok(['help'])).single,
      allOf(contains('add'), contains('list'), contains('delete')),
    );
    expect((await ok(['add', '--help'])).single, contains('calendar add <ti'));
  });

  test('calendars are listed with what may be done', () async {
    world.google.addCalendar(me, 'holidays', name: 'Holidays', role: 'reader');
    expect(await ok(['calendars']), [
      'me@x.pl  me@x.pl',
      'Home  home',
      'Holidays  holidays  (read only)',
    ]);
  });

  group('list', () {
    test('shows the events of the days in order', () async {
      expect(await ok(['list', '--from', '2026-12-22', '--to', '2026-12-23']), [
        startsWith('2026-12-22 07:00  gym  me@x.pl  gym_'),
        startsWith('2026-12-23 07:00  gym  me@x.pl  gym_'),
        '2026-12-23 09:00  a  Office  me@x.pl  a',
      ]);
    });

    test('finds a text and leaves out hidden calendars', () async {
      world.google.addCalendar(me, 'x', name: 'X', selected: false);
      world.event('b', 23, 9, calendar: 'x', title: 'office party');
      expect(await ok([...december, '--search', 'OFFICE']), [contains('  a')]);
    });

    test('shows a calendar of two accounts once', () async {
      const other = 'other@x.pl';
      world.google
        ..addAccount(other)
        ..addCalendar(other, me, name: me, role: 'reader')
        ..addEvent(
          other,
          me,
          'a',
          title: 'a',
          start: DateTime(2026, 12, 23, 9),
          end: DateTime(2026, 12, 23, 10),
        );
      accounts = '{"$me": "refresh-$me", "$other": "refresh-$other"}';
      expect(await ok([...december, '--search', 'a']), hasLength(1));
    });

    test('starts today and goes on for a week', () async {
      final now = DateTime.now();
      for (final days in [0, 6, 7]) {
        final day = DateTime(now.year, now.month, now.day + days);
        world.google.addEvent(
          me,
          home,
          'in $days',
          start: day,
          end: addDays(day, 1),
          allDay: true,
          title: 'in $days',
        );
      }
      final day = dateText(now);
      expect(await ok(['list', '--search', 'in ']), [
        '$day  in 0  Home  in 0',
        endsWith('in 6'),
      ]);
    });

    test('gives what Google says as JSON', () async {
      final all = jsonDecode(
        (await ok(['--json', ...december, '--search', 'office'])).single,
      );
      expect(all, [world.at('a')]);
    });
  });

  test('an event gets the colour asked for and keeps it', () async {
    final red = await ok(['add', 'Pay', '--at=2026-12-28', '--color=tomato']);
    expect(world.at(id(red))?['colorId'], '11');
    await ok(['change', id(red), '--title=Pay now']);
    expect(world.at(id(red)), containsPair('colorId', '11'));
    await ok(['change', id(red), '--color=sage']);
    expect(world.at(id(red))?['colorId'], isNot('11'));
    expect(await run(['add', 'Pay', '--at=2026-12-28', '--color=mud']), 64);
  });

  group('add', () {
    test('puts an event with reminders into the main calendar', () async {
      final lines = await ok([
        'add',
        'Sign in',
        '--at=2026-12-28 18:00',
        '--minutes=15',
        '--place=Warsaw',
        '--notes=claude auth login',
        '--popup=0',
        '--popup=60',
        '--mail=0',
      ]);
      expect(lines, [
        startsWith('2026-12-28 18:00  Sign in  Warsaw  me@x.pl  '),
      ]);
      final event = CalEvent(me, me, world.at(id(lines))!);
      expect(event.end, DateTime(2026, 12, 28, 18, 15));
      expect(event.description, 'claude auth login');
      expect(event.json['reminders'], {
        'useDefault': false,
        'overrides': [
          {'method': 'popup', 'minutes': 0},
          {'method': 'popup', 'minutes': 60},
          {'method': 'email', 'minutes': 0},
        ],
      });
    });

    test('takes an hour and the usual reminders when not told', () async {
      final json = world.at(
        id(await ok(['add', 'x', '--at=2026-12-28 18:00'])),
      );
      expect(CalEvent(me, me, json!).end, DateTime(2026, 12, 28, 19));
      expect(json, isNot(contains('reminders')));
    });

    test('a day alone is the whole day; it can repeat', () async {
      final lines = await ok([
        'add',
        'Bins',
        '--at=2026-12-28',
        '--calendar=Home',
        '--repeat=FREQ=WEEKLY;COUNT=4',
      ]);
      expect(lines, [startsWith('2026-12-28  Bins  Home  ')]);
      final json = world.at(id(lines), home)!;
      expect((json['start'] as Json)['date'], '2026-12-28');
      expect((json['end'] as Json)['date'], '2026-12-29');
      expect(json['recurrence'], ['RRULE:FREQ=WEEKLY;COUNT=4']);
    });

    test('says what is wrong before Google is asked', () async {
      for (final (wrong, words) in [
        (['add', 'x'], 'Give it --at.'),
        (['add', 'x', '--at=soon'], 'No time: "soon"'),
        (['add', 'x', '--at=2026-12-28', '--popup=x'], 'No number: "x"'),
        (['add', '--at=2026-12-28'], 'It takes: calendar add <title>'),
        (['dance'], 'dance'),
      ]) {
        told.clear();
        expect(await run(wrong), 64);
        expect(told.single, contains(words));
      }
      expect(world.google.log, isEmpty);
    });

    test('an unknown calendar is told', () async {
      expect(await run(['add', 'x', '--at=2026-12-28', '--calendar=y']), 1);
      expect(told, ['No calendar is named "y".']);
    });
  });

  group('change', () {
    test('changes only what is given', () async {
      expect(await ok(['change', 'a', '--title=b', '--at=2026-12-24 10:00']), [
        '2026-12-24 10:00  b  Office  me@x.pl  a',
      ]);
      final event = CalEvent(me, me, world.at('a')!);
      expect(event.end, DateTime(2026, 12, 24, 11));
    });

    test('makes it a whole day and back', () async {
      await ok(['change', 'a', '--at=2026-12-24']);
      expect((world.at('a')!['end'] as Json)['date'], '2026-12-25');
      await ok(['change', 'a', '--at=2026-12-26']);
      expect((world.at('a')!['end'] as Json)['date'], '2026-12-27');
      await ok(['change', 'a', '--at=2026-12-24 10:00']);
      expect(CalEvent(me, me, world.at('a')!).end, DateTime(2026, 12, 24, 11));
    });

    test('changes one day of a series, or all', () async {
      final day = id(
        await ok([
          'list',
          '--from=2026-12-23',
          '--to=2026-12-23',
          '--search=gym',
        ]),
      );
      await ok(['change', day, '--title=swim']);
      expect(await ok([...december, '--search=swim']), hasLength(1));
      await ok(['change', day, '--title=run', '--days=all']);
      expect(world.at('gym')!['summary'], 'run');
    });
  });

  group('delete', () {
    test('deletes an event, also from another calendar', () async {
      world.event('b', 23, 9, calendar: home);
      expect(await ok(['delete', 'b']), ['Deleted: b']);
      expect(world.at('b', home)!['status'], 'cancelled');
      expect(await run(['delete', 'b']), 1);
      expect(told.single, startsWith('No event has the id "b".'));
    });

    test('does not look in a calendar that is read only', () async {
      world.google.addCalendar(me, 'r', name: 'R', role: 'reader');
      world.event('c', 23, 9, calendar: 'r');
      expect(await run(['delete', 'c']), 1);
    });

    test('says why Google refuses', () async {
      world.google.revoked.add('refresh-$me');
      expect(await run(['delete', 'a']), 1);
      expect(told, hasLength(1));
    });
  });

  test('trouble while looking for an event is told', () async {
    world.google.meddle = (request) => request.url.path.endsWith('/events/a')
        ? http.Response('{"error": {"message": "Not now"}}', 403)
        : null;
    expect(await run(['delete', 'a']), 1);
    expect(told, ['Not now']);
  });

  test('no network is told', () async {
    world.google.offline = true;
    expect(await run(['calendars']), 1);
    expect(told, ['Google cannot be reached.']);
  });
}
