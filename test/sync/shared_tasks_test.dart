import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/local_copy.dart';

import '../support/world.dart';

const books = 'com.kuhy.personal_finance';

Handed due(String id, int day) => Handed(
  id: id,
  title: id,
  allDay: true,
  start: DateTime(2026, 12, day),
  end: DateTime(2026, 12, day + 1),
  description: 'Pay it',
);

void main() {
  late World world;
  late MemoryStore tasks;
  late CalendarRepository repository;

  Json file() => jsonDecode(tasks.text!) as Json;
  List<Json> events() => (file()['events'] as List).cast<Json>();

  setUp(() async {
    world = World()..event('Dentist', 28, 10);
    tasks = MemoryStore();
    final plain = world.create();
    repository = CalendarRepository(
      signedIn: plain.signedIn,
      open: plain.open,
      now: plain.now,
      local: LocalCopy(cache: world.cache, outbox: world.outbox, tasks: tasks),
    );
    await repository.load();
    await repository.sync();
  });

  test('only what other apps keep is shared, and nothing more of it', () async {
    repository.keep(books, [due('ZUS', 29)]);
    await repository.sync();
    expect(file()['readAt'], world.now.toIso8601String());
    expect(file()['signedIn'], isTrue);
    expect(events(), [
      {
        'summary': 'ZUS',
        'description': 'Pay it',
        'start': containsPair('date', '2026-12-29'),
        'end': containsPair('date', '2026-12-30'),
        'extendedProperties': {
          'private': {'keptBy': books, 'keptId': 'ZUS'},
        },
      },
    ]);
  });

  test('a duty that a script marked in its text is shared too', () async {
    world.event(
      'Prąd',
      30,
      9,
      more: {'description': '[finanse-duty id=eon v=1a2b]\nDo 15.01.2027.'},
    );
    await repository.sync();
    expect(events().single['summary'], 'Prąd');
    expect(events().single.containsKey('extendedProperties'), isFalse);
  });

  test(
    'the days he chose go with a task, and an app does not undo them',
    () async {
      world.event(
        'Prąd',
        30,
        9,
        more: {'description': '[finanse-duty id=eon v=1a2b]\nDo 15.01.2027.'},
      );
      await repository.sync();
      repository.keep(books, [due('ZUS', 29)]);
      await repository.choose({
        '$books/ZUS': {'starts': '2027-01-11', 'deadline': '2027-01-12'},
        'finanse-duty/eon': {'starts': '2027-01-13'},
        '$books/gone': {'starts': '2027-01-13'},
      });
      await repository.sync();
      Object? own(String title) => switch (events().singleWhere(
        (event) => event['summary'] == title,
      )['extendedProperties']) {
        {'private': final Json own} => own,
        _ => null,
      };
      const kept = {'keptBy': books, 'keptId': 'ZUS'};
      expect(own('ZUS'), {
        ...kept,
        'myStarts': '2027-01-11',
        'myDeadline': '2027-01-12',
      });
      expect(own('Prąd'), {'myStarts': '2027-01-13'});

      repository.keep(books, [due('ZUS', 30)]);
      await repository.choose({
        '$books/ZUS': {'deadline': null},
        'finanse-duty/eon': {'starts': null, 'deadline': null},
      });
      await repository.sync();
      expect(own('ZUS'), {...kept, 'myStarts': '2027-01-11'});
      expect(own('Prąd'), isNull);
    },
  );

  test('a change that Google does not have yet is already in it', () async {
    repository.keep(books, [due('ZUS', 29), due('VAT', 30)]);
    await repository.sync();
    world.google.offline = true;
    repository.keep(books, [due('VAT', 30)]);
    await pumpEventQueue();
    expect([for (final event in events()) event['summary']], ['VAT']);
  });

  test('without an account it says so', () async {
    await repository.signOut(repository.accounts.single);
    expect(file()['signedIn'], isFalse);
    expect(events(), isEmpty);
  });
}
