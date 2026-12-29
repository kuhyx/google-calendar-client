import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:google_calendar_client/sync/accounts.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:google_calendar_client/sync/local_copy.dart';

import '../support/world.dart';

void main() {
  late World world;
  late CalendarRepository repository;
  setUp(() => world = World());

  Future<void> start() async {
    repository = await world.start();
    await repository.sync();
  }

  CalEvent on(int day) => repository
      .eventsIn(DateTime(2026, 12, day), DateTime(2026, 12, day + 1))
      .single;

  String said(Json? event) => [
    for (final guest in event!['attendees'] as List)
      (guest as Json)['responseStatus'],
  ].join(' ');

  Iterable<String?> told() => [
    for (final url in world.google.urls)
      if (url.queryParameters['sendUpdates'] case final String told) told,
  ];

  test('an answer is there at once, and is taken back', () async {
    world.event('talk', 23, 9, more: invited());
    await start();
    // Ann answers after the last look at the calendar.
    world.at('talk')!['attendees'] = invited(others: 'declined')['attendees'];
    final group = repository.answer(on(23), 'accepted', Scope.one);
    expect(said(on(23).json), 'accepted needsAction');
    await pumpEventQueue();
    expect(repository.local.changes, isEmpty);
    expect(said(world.at('talk')), 'accepted declined');
    expect(said(on(23).json), 'accepted declined');
    await repository.undo(group);
    await pumpEventQueue();
    expect(said(world.at('talk')), 'needsAction declined');
    expect(said(on(23).json), 'needsAction declined');
    expect(told(), ['all', 'all']);
  });

  test('an answer waits for the network and outlives the app', () async {
    world.event('talk', 23, 9, more: invited());
    await start();
    world.google.offline = true;
    repository.answer(on(23), 'tentative', Scope.one);
    await pumpEventQueue();
    repository = await world.start();
    expect(said(on(23).json), 'tentative needsAction');
    world.google.offline = false;
    await repository.sync();
    expect(said(world.at('talk')), 'tentative needsAction');
  });

  test('one day or all days are answered', () async {
    world.event('gym', 21, 7, recurrence: daily, more: invited());
    await start();
    repository.answer(on(22), 'declined', Scope.one);
    await pumpEventQueue();
    await repository.sync();
    expect(
      [
        for (final day in [21, 22, 23]) on(day).declined,
      ],
      [false, true, false],
    );
    expect(said(world.at('gym')), 'needsAction needsAction');
    final group = repository.answer(on(23), 'accepted', Scope.all);
    expect(said(on(25).json), 'accepted needsAction');
    await pumpEventQueue();
    expect(said(world.at('gym')), 'accepted needsAction');
    expect(said(on(25).json), 'accepted needsAction');
    expect(on(25).recurrence, daily);
    await repository.undo(group);
    await pumpEventQueue();
    expect(said(world.at('gym')), 'needsAction needsAction');
  });

  test('no guest hears that the organizer comes', () async {
    world.event(
      'talk',
      23,
      9,
      more: {
        'attendees': [
          {'email': me, 'self': true, 'organizer': true},
        ],
      },
    );
    await start();
    repository.answer(on(23), 'accepted', Scope.one);
    await pumpEventQueue();
    expect(said(world.at('talk')), 'accepted');
    expect(told(), ['none']);
  });

  test('a guest list cut short stays whole at Google', () async {
    world.event('talk', 23, 9, more: {...invited(), 'attendeesOmitted': true});
    await start();
    final bodies = <String>[];
    world.google.meddle = (request) {
      if (request.method == 'PATCH') bodies.add(request.body);
      return null;
    };
    repository.answer(on(23), 'accepted', Scope.one);
    await pumpEventQueue();
    expect(bodies.single, contains('"attendeesOmitted":true'));
  });

  test('a calendar of two accounts is there once, and the account that may '
      'change it answers', () async {
    world
      ..share()
      ..event(
        'talk',
        23,
        9,
        calendar: job,
        more: invited(as: job),
      );
    await start();
    final looked = on(23);
    expect(looked.account, me);
    expect(repository.answerer(looked), isNull);
    world.oauth.email = job;
    await repository.signIn();
    expect(on(23).account, job);
    expect(repository.answerer(looked)!.account, job);
    repository.answer(looked, 'accepted', Scope.one);
    expect(said(on(23).json), 'accepted needsAction');
    // The other copy of it knows as well.
    await repository.show(repository.answerer(looked)!, on: false);
    expect(on(23).account, me);
    expect(said(on(23).json), 'accepted needsAction');
    await pumpEventQueue();
    expect(repository.local.notices, isEmpty);
    expect(said(world.at('talk', job)), 'accepted needsAction');
    expect(said(on(23).json), 'accepted needsAction');
  });

  test('without a browser an account of the phone answers', () async {
    world
      ..share()
      ..event(
        'talk',
        23,
        9,
        calendar: job,
        more: invited(as: job),
      );
    final phone = FakePhone()..picked = job;
    CalendarRepository app() => CalendarRepository(
      signedIn: Accounts(
        oauth: OAuth(
          client: world.google.client,
          servers: GoogleServers('http://g'),
          phone: phone,
        ),
        secrets: world.secrets..text ??= '{"accounts": {"$me": "refresh-$me"}}',
        app: world.app,
      ),
      open: (_) async => false,
      local: LocalCopy(cache: world.cache, outbox: world.outbox),
      now: () => world.now,
    );
    repository = app();
    await repository.load();
    await repository.sync();
    expect(repository.answerer(on(23)), isNull);
    await repository.signIn(hint: job);
    expect(phone.hints, [job]);
    // The sign-in is still there after the app was closed.
    repository = app();
    await repository.load();
    await repository.sync();
    repository.answer(on(23), 'accepted', Scope.one);
    await pumpEventQueue();
    expect(repository.local.notices, isEmpty);
    expect(said(world.at('talk', job)), 'accepted needsAction');
  });
}
