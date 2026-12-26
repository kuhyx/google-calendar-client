import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/google_settings.dart';
import 'package:http/http.dart' as http;

import '../support/world.dart';

void main() {
  late World world;
  setUp(() => world = World());

  test('all shown calendars are read, and kept for the next start', () async {
    world
      ..event('b', 23, 9)
      ..event('a', 23, 9)
      ..event('home', 24, 8, calendar: home)
      ..event('gym', 21, 7, recurrence: ['RRULE:FREQ=DAILY;COUNT=2'])
      ..google.addCalendar(me, 'off', name: 'Off', selected: false)
      ..event('hidden', 24, 8, calendar: 'off')
      ..google.addEvent(
        me,
        me,
        'trip',
        title: 'trip',
        allDay: true,
        start: DateTime(2026, 12, 23),
        end: DateTime(2026, 12, 25),
      );
    final repository = await world.start();
    expect(repository.loaded, isTrue);
    expect(shown(repository), isEmpty);
    await repository.sync();
    const all = [
      'trip 23',
      'gym 21 07:00',
      'gym 22 07:00',
      'a 23 09:00',
      'b 23 09:00',
      'home 24 08:00',
    ];
    expect(shown(repository), all);
    expect(repository.local.readAt, world.now);
    expect(
      repository
          .eventsIn(DateTime(2026, 12, 21), DateTime(2026, 12, 22))
          .single
          .recurrence,
      ['RRULE:FREQ=DAILY;COUNT=2'],
    );

    world.google.offline = true;
    final again = await world.start();
    expect(shown(again), all);
    await again.sync();
    expect(shown(again), all);
    expect(again.offline, isTrue);
    expect(again.problems, isEmpty);
  });

  test('calendars are listed, switched and remembered', () async {
    world.google
      ..accounts[me]!.calendars.insert(0, {
        'id': 'holidays',
        'summary': 'Holidays',
        'accessRole': 'reader',
      })
      ..accounts[me]!.settings.addAll({
        'weekStart': '0',
        'format24HourTime': 'false',
      })
      ..accounts[me]!.events['holidays'] = {};
    world.event('a', 23, 9);
    final repository = await world.start();
    expect(repository.weekStart, DateTime.monday);
    expect(repository.use24Hours, isNull);
    expect(repository.calendars(repository.accounts.single), isEmpty);
    await repository.sync();
    final calendars = repository.calendars(repository.accounts.single);
    expect(calendars.map((c) => c.name), [me, 'Holidays', 'Home']);
    expect(repository.writable.map((c) => c.name), [me, 'Home']);
    expect(repository.weekStart, DateTime.sunday);
    expect(repository.use24Hours, isFalse);
    world.google.accounts[me]!.settings['weekStart'] = '6';
    await repository.sync();
    expect(repository.weekStart, DateTime.saturday);

    expect(repository.shows(calendars.first), isTrue);
    expect(repository.shows(calendars[1]), isFalse);
    await repository.show(calendars.first, on: false);
    expect(shown(repository), isEmpty);
    repository.view = 'week';
    await pumpEventQueue();
    final again = await world.start();
    expect(shown(again), isEmpty);
    expect(again.view, 'week');
  });

  test('a calendar that fails does not hide the others', () async {
    world
      ..event('a', 23, 9)
      ..event('h', 23, 10, calendar: home);
    final repository = await world.start();
    world.google.meddle = (request) => request.url.path.contains('/home/')
        ? http.Response('{"error": {"message": "Not Found"}}', 404)
        : null;
    await repository.sync();
    expect(shown(repository), ['a 23 09:00']);
    expect(repository.problems, {'Home': 'Not Found'});
    world.google.meddle = (request) => request.url.path.contains('/home/')
        ? http.Response('{"items": [{"id": "odd"}]}', 200)
        : null;
    await repository.sync();
    expect(shown(repository), ['a 23 09:00']);
    expect(repository.problems['Home'], startsWith('Google sent something'));
    world.google.meddle = null;
    await repository.sync();
    expect(repository.problems, isEmpty);
    expect(shown(repository), ['a 23 09:00', 'h 23 10:00']);
  });

  test('a calendar that is gone takes its events along', () async {
    world.event('h', 23, 10, calendar: home);
    final repository = await world.start();
    await repository.sync();
    final event = repository
        .eventsIn(DateTime(2026, 12), DateTime(2027))
        .single;
    world.google.accounts[me]!.calendars.removeLast();
    await repository.sync();
    expect(shown(repository), isEmpty);
    expect(repository.calendarOf(event).writable, isFalse);
  });

  test('other times are read when they come on the screen', () async {
    world.google.addEvent(
      me,
      me,
      'old',
      title: 'old',
      start: DateTime(2020, 5, 4, 9),
      end: DateTime(2020, 5, 4, 10),
    );
    final repository = await world.start();
    await repository.sync();
    final (from, to) = (DateTime(2020, 4, 27), DateTime(2020, 6, 8));
    expect(repository.eventsIn(from, to), isEmpty);
    repository.look(from, to);
    await pumpEventQueue();
    expect(repository.eventsIn(from, to).single.title, 'old');

    // Kept until everything is read again.
    final requests = world.google.log.length;
    repository
      ..look(DateTime(2026, 12), DateTime(2027))
      ..look(from, to);
    await pumpEventQueue();
    expect(world.google.log, hasLength(requests));
    await repository.sync();
    expect(repository.eventsIn(from, to), hasLength(1));
    repository.look(DateTime(2026, 12), DateTime(2027));
    await repository.sync();
    expect(repository.eventsIn(from, to), isEmpty);
  });

  test('it signs in, twice as the same and once as another', () async {
    world.event('a', 23, 9);
    final repository = await world.start(signedIn: false);
    expect(repository.accounts, isEmpty);
    await repository.signIn();
    expect(shown(repository), ['a 23 09:00']);
    await repository.signIn();
    expect(repository.accounts, hasLength(1));
    world.google.addAccount('b@x.pl');
    world.oauth.email = 'b@x.pl';
    await repository.signIn();
    expect(repository.accounts.map((a) => a.email), [me, 'b@x.pl']);
    expect((await world.start()).accounts, hasLength(2));
    world.oauth.email = null;
    await expectLater(repository.signIn(), throwsA(isA<ApiException>()));
  });

  test('signing out forgets everything about the account', () async {
    world.event('a', 23, 9);
    final repository = await world.start();
    await repository.sync();
    await repository.show(repository.writable.first, on: true);
    await repository.signOut(repository.accounts.single);
    expect(world.google.revoked, {'refresh-$me'});
    expect(repository.accounts, isEmpty);
    expect(world.cache.text, isNot(contains(me)));
    expect(world.outbox.text, isNot(contains(me)));
    expect(world.secrets.text, isNot(contains(me)));
  });

  test('signing out while Google answers brings nothing back', () async {
    world.event('a', 23, 9);
    for (final path in ['/settings', '/events']) {
      world.secrets.text = null;
      final repository = await world.start();
      await repository.sync();
      late Future<void> out;
      world.google.meddle = (request) {
        if (request.url.path.endsWith(path) && repository.accounts.isNotEmpty) {
          out = repository.signOut(repository.accounts.single);
        }
        return null;
      };
      await repository.sync();
      await out;
      world.google
        ..meddle = null
        ..revoked.clear();
      expect(repository.local.events, isEmpty);
      expect(repository.local.calendars, isEmpty);
    }
  });

  test('a sign-in that ended keeps the calendars and asks', () async {
    world.event('a', 23, 9);
    await (await world.start()).sync();
    world.google.revoked.add('refresh-$me');
    final repository = await world.start();
    await repository.sync();
    expect(repository.accounts.single.signInNeeded, isTrue);
    expect(shown(repository), ['a 23 09:00']);
    world.google.revoked.clear();
    await repository.signIn();
    expect(repository.accounts.single.signInNeeded, isFalse);
  });

  test('an API that is switched off is told with its address', () async {
    final repository = await world.start();
    world.google.meddle = (request) => request.url.path == '/token'
        ? null
        : http.Response(
            '{"error": {"message": "Enable it", '
            '"errors": [{"reason": "accessNotConfigured"}]}}',
            403,
          );
    await repository.sync();
    expect(repository.problems, {me: 'Enable it'});
  });

  test('a locked keyring and damaged files do not stop the start', () async {
    world
      ..secrets.broken = true
      ..outbox.text = 'x';
    final repository = await world.start();
    expect(repository.problems, {'Keyring': 'It is locked.'});
    expect(repository.local.notices.single, contains('damaged'));
    await repository.sync();
    expect(repository.problems, isNotEmpty);
    await repository.dismissNotices();
    expect(repository.local.notices, isEmpty);
    world.secrets.broken = false;
    await repository.signIn();
    expect(repository.problems, isEmpty);

    world.outbox.broken = true;
    await repository.show(repository.writable.first, on: false);
    expect(repository.problems.values.single, contains('It is full.'));
    world.outbox.broken = false;
    await repository.show(repository.writable.first, on: true);
    expect(repository.problems, isEmpty);
  });

  test('a registration the user typed in is kept', () async {
    world.app = (id: '', secret: '');
    final first = await world.start(signedIn: false);
    first.signedIn.app = (id: 'i', secret: 's');
    await first.signIn();
    expect((await world.start()).signedIn.app, (id: 'i', secret: 's'));
  });

  test('it reads again by itself, more often when offline', () {
    fakeAsync((async) {
      late CalendarRepository repository;
      unawaited(world.start().then((r) => repository = r));
      async.flushMicrotasks();
      repository.start();
      async.flushMicrotasks();
      int reads() => world.google.log
          .where((line) => line.endsWith('calendarList'))
          .length;
      expect(reads(), 1);
      async.elapse(const Duration(minutes: 4));
      expect(reads(), 1);
      async.elapse(const Duration(minutes: 1));
      expect(reads(), 2);
      world.google.offline = true;
      async.elapse(const Duration(minutes: 5));
      expect(repository.offline, isTrue);
      world.google.offline = false;
      async.elapse(const Duration(minutes: 1));
      expect(repository.offline, isFalse);
      expect(reads(), 3);
      repository.dispose();
      async.elapse(const Duration(hours: 1));
      expect(reads(), 3);
    });
  });
}
