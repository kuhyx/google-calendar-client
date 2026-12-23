import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:http/http.dart' as http;

import '../support/world.dart';

void main() {
  late World world;
  late CalendarRepository repository;

  setUp(() async {
    world = World()
      ..event('a', 23, 9)
      ..event('gym', 21, 7, recurrence: ['RRULE:FREQ=DAILY;COUNT=5']);
    repository = await world.start();
    await repository.sync();
  });

  CalEvent on(int day, [String title = 'gym']) => repository
      .eventsIn(DateTime(2026, 12, day), DateTime(2026, 12, day + 1))
      .firstWhere((event) => event.title == title);

  Draft fresh({
    String title = 'new',
    int hour = 14,
    List<String> recurrence = const [],
  }) => Draft(
    calendar: repository.writable.first,
    title: title,
    start: DateTime(2026, 12, 23, hour),
    end: DateTime(2026, 12, 23, hour + 1),
    recurrence: recurrence,
  );

  int edit(CalEvent event, Draft draft, [Scope scope = Scope.one]) =>
      repository.edit(event, draft, scope, tellGuests: false);

  // What is on the screen before Google answered has to be what Google has.
  Future<void> settles(List<String> expected, [int from = 1]) async {
    expect(shown(repository, from), expected);
    await pumpEventQueue();
    expect(repository.local.notices, isEmpty);
    expect(repository.local.changes, isEmpty);
    expect(shown(repository, from), expected);
    await repository.sync();
    expect(shown(repository, from), expected);
  }

  const before = [
    'gym 21 07:00',
    'gym 22 07:00',
    'gym 23 07:00',
    'a 23 09:00',
    'gym 24 07:00',
    'gym 25 07:00',
  ];

  Future<void> undoes(int group) async {
    await repository.undo(group);
    await pumpEventQueue();
    await repository.sync();
    expect(repository.local.notices, isEmpty);
    expect(shown(repository), before);
  }

  test('an added event is there at once', () async {
    final group = repository.add(fresh(), tellGuests: true);
    await settles([...before.take(4), 'new 23 14:00', ...before.skip(4)]);
    expect(
      world.google.urls
          .firstWhere((url) => url.queryParameters.containsKey('sendUpdates'))
          .queryParameters['sendUpdates'],
      'all',
    );
    await undoes(group);
  });

  test('an added series is there at once', () async {
    final group = repository.add(
      fresh(recurrence: ['RRULE:FREQ=WEEKLY']),
      tellGuests: false,
    );
    await settles([
      'gym 23 07:00',
      'a 23 09:00',
      'new 23 14:00',
      'gym 24 07:00',
      'gym 25 07:00',
      'new 30 14:00',
    ], 23);
    await undoes(group);
  });

  test('every field can be changed and taken back', () async {
    final event = on(23, 'a');
    final group = edit(
      event,
      Draft(
        calendar: repository.writable.first,
        title: 'b',
        start: DateTime(2026, 12, 24, 10),
        end: DateTime(2026, 12, 24, 12),
        location: 'Here',
        description: 'Text',
        colorId: '5',
        guests: const [
          {'email': 'you@x.pl'},
        ],
      ),
    );
    await pumpEventQueue();
    final now = on(24, 'b');
    expect(now.end, DateTime(2026, 12, 24, 12));
    expect(now.location, 'Here');
    expect(now.description, 'Text');
    expect(now.colorId, '5');
    expect(now.hasGuests, isTrue);
    expect(world.at('a')!['summary'], 'b');
    await undoes(group);
    expect(world.at('a'), isNot(contains('location')));
    expect(world.at('a'), isNot(contains('attendees')));
  });

  test('an edit without a difference sends nothing', () async {
    final requests = world.google.log.length;
    edit(on(23, 'a'), changed(repository, on(23, 'a')));
    edit(on(23), changed(repository, on(23)), Scope.all);
    await pumpEventQueue();
    expect(world.google.log, hasLength(requests));
  });

  test('an event can become a whole day', () async {
    final group = edit(
      on(23, 'a'),
      changed(
        repository,
        on(23, 'a'),
        start: DateTime(2026, 12, 23),
        length: const Duration(days: 1),
        allDay: true,
      ),
    );
    await settles(['a 23', ...before.where((line) => !line.startsWith('a'))]);
    await undoes(group);
  });

  test('an event can go to another calendar', () async {
    final group = edit(
      on(23, 'a'),
      changed(
        repository,
        on(23, 'a'),
        title: 'b',
        calendar: repository.writable.last,
      ),
    );
    expect(repository.calendarOf(on(23, 'b')).name, 'Home');
    await pumpEventQueue();
    expect(world.at('a', home)!['summary'], 'b');
    expect(repository.calendarOf(on(23, 'b')).name, 'Home');
    await undoes(group);
    expect(world.at('a'), isNotNull);
  });

  test('one day of a series can be changed or deleted', () async {
    var group = edit(
      on(22),
      changed(repository, on(22), start: DateTime(2026, 12, 22, 20)),
    );
    await settles(['gym 21 07:00', 'gym 22 20:00', ...before.skip(2)]);
    expect(on(22).recurrence, isNotEmpty);
    await undoes(group);
    group = repository.remove(on(22), Scope.one, tellGuests: false);
    await settles(['gym 21 07:00', ...before.skip(2)]);
    await undoes(group);
  });

  test('all days of a series can be changed', () async {
    final group = edit(
      on(23),
      changed(
        repository,
        on(23),
        title: 'run',
        start: DateTime(2026, 12, 24, 8),
      ),
      Scope.all,
    );
    await settles([
      'run 22 08:00',
      'run 23 08:00',
      'a 23 09:00',
      'run 24 08:00',
      'run 25 08:00',
      'run 26 08:00',
    ]);
    await undoes(group);
    edit(on(23), changed(repository, on(23), title: 'run'), Scope.all);
    await pumpEventQueue();
    expect(shown(repository, 24), ['run 24 07:00', 'run 25 07:00']);
  });

  test('a day and all after it can be changed', () async {
    var group = edit(
      on(23),
      changed(repository, on(23), start: DateTime(2026, 12, 23, 20)),
      Scope.following,
    );
    const later = [
      'gym 21 07:00',
      'gym 22 07:00',
      'a 23 09:00',
      'gym 23 20:00',
      'gym 24 20:00',
      'gym 25 20:00',
    ];
    await settles(later);
    await undoes(group);
    group = edit(
      on(23),
      changed(repository, on(23), title: 'run'),
      Scope.following,
    );
    await settles([
      ...before.take(2),
      'run 23 07:00',
      'a 23 09:00',
      'run 24 07:00',
      'run 25 07:00',
    ]);
    await undoes(group);
    // From the first day on, that is the whole series.
    group = edit(
      on(21),
      changed(repository, on(21), title: 'run'),
      Scope.following,
    );
    await pumpEventQueue();
    expect(world.at('gym')!['summary'], 'run');
    await undoes(group);
  });

  test('a day and all after it, or all days, can be deleted', () async {
    var group = repository.remove(on(23), Scope.following, tellGuests: false);
    await settles(['gym 21 07:00', 'gym 22 07:00', 'a 23 09:00']);
    await undoes(group);
    group = repository.remove(on(21), Scope.following, tellGuests: false);
    await settles(['a 23 09:00']);
    await undoes(group);
    group = repository.remove(on(23), Scope.all, tellGuests: false);
    await settles(['a 23 09:00']);
    await undoes(group);
  });

  test('an event can start to repeat, and stop', () async {
    final group = edit(
      on(23, 'a'),
      changed(
        repository,
        on(23, 'a'),
        recurrence: ['RRULE:FREQ=DAILY;COUNT=2'],
      ),
    );
    const twice = ['gym 23 07:00', 'a 23 09:00', 'gym 24 07:00', 'a 24 09:00'];
    await settles([...twice, 'gym 25 07:00'], 23);
    await undoes(group);

    edit(on(21), changed(repository, on(21), recurrence: const []), Scope.all);
    await settles(['gym 21 07:00', 'a 23 09:00']);
  });

  test('a series with an end can become whole days', () async {
    world.google.accounts[me]!.events[me]!.clear();
    world.event(
      'gym',
      21,
      7,
      recurrence: [
        Rule.parse(daily.single)
            .endingOn(DateTime(2026, 12, 23), allDay: false)
            .toString(),
      ],
    );
    await repository.sync();
    final draft = changed(
      repository,
      on(22),
      start: DateTime(2026, 12, 22),
      length: const Duration(days: 1),
      allDay: true,
    );
    edit(on(22), draft, Scope.all);
    await settles(['gym 21', 'gym 22', 'gym 23']);
    expect(world.at('gym')!['recurrence'], ['RRULE:FREQ=DAILY;UNTIL=20261223']);
  });

  test('changes made offline wait, outlive the app and are sent', () async {
    world.google.offline = true;
    repository.add(fresh(), tellGuests: false);
    edit(on(23, 'a'), changed(repository, on(23, 'a'), title: 'b'));
    repository.remove(on(24), Scope.one, tellGuests: false);
    edit(
      on(25),
      changed(repository, on(25), start: DateTime(2026, 12, 25, 9)),
      Scope.following,
    );
    const after = [
      'gym 21 07:00',
      'gym 22 07:00',
      'gym 23 07:00',
      'b 23 09:00',
      'new 23 14:00',
      'gym 25 09:00',
    ];
    await pumpEventQueue();
    expect(shown(repository), after);
    expect(repository.offline, isTrue);
    repository = await world.start();
    expect(repository.local.changes, hasLength(4));
    expect(shown(repository), after);
    world.google.offline = false;
    await repository.sync();
    await settles(after);
    expect(repository.offline, isFalse);
  });

  test('an unsent change is taken back without Google', () async {
    world.google.offline = true;
    final group = repository.add(fresh(), tellGuests: false);
    await pumpEventQueue();
    await repository.undo(group);
    expect(shown(repository), before);
    expect(repository.local.changes, isEmpty);
  });

  test('a change on its way is taken back at Google', () async {
    final group = repository.add(fresh(), tellGuests: false);
    await Future<void>.value();
    late Future<void> undone;
    world.google.meddle = (request) {
      if (request.method == 'POST' && request.url.path != '/token') {
        world.google.meddle = null;
        undone = repository.undo(group);
      }
      return null;
    };
    await pumpEventQueue();
    await undone;
    await pumpEventQueue();
    expect(world.google.log.last, startsWith('DELETE'));
    expect(shown(repository), before);
  });

  test('what Google refuses goes back and is told', () async {
    world.google.meddle = (request) => request.method == 'PATCH'
        ? http.Response('{"error": {"message": "Not yours"}}', 403)
        : null;
    edit(on(23, 'a'), changed(repository, on(23, 'a'), title: 'b'));
    await pumpEventQueue();
    expect(shown(repository), before);
    expect(repository.local.changes, isEmpty);
    expect(repository.local.notices, [
      'Google did not take the change of “a”: Not yours',
    ]);
  });

  test('signing out while a change is sent forgets it', () async {
    late Future<void> out;
    world.google.meddle = (request) {
      if (request.method == 'PATCH') {
        out = repository.signOut(repository.accounts.single);
      }
      return null;
    };
    edit(on(23, 'a'), changed(repository, on(23, 'a'), title: 'b'));
    await pumpEventQueue();
    await out;
    expect(repository.local.events, isEmpty);
    expect(repository.local.changes, isEmpty);
  });
}
