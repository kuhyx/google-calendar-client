import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';

import '../support/world.dart';

const books = 'com.kuhy.ksiegowosc_app';

Handed due(String id, int day, {String? title, String text = '', int? month}) =>
    Handed(
      id: id,
      title: title ?? id,
      allDay: true,
      start: DateTime(2026, month ?? 12, day),
      end: DateTime(2026, month ?? 12, day + 1),
      description: text,
    );

void main() {
  late World world;
  late CalendarRepository repository;

  setUp(() async {
    world = World()..event('Dentist', 28, 10);
    repository = await world.start();
    await repository.sync();
  });

  List<Json> all([String calendar = me]) =>
      world.google.accounts[me]!.events[calendar]!.values.toList();

  test('an app keeps its events: new, changed and gone', () async {
    repository.keep(books, [due('ZUS', 29), due('VAT', 30)]);
    expect(shown(repository), ['ZUS 29', 'VAT 30', 'Dentist 28 10:00']);
    await repository.sync();
    expect(all().last['extendedProperties'], {
      'private': {'keptBy': books, 'keptId': 'VAT'},
    });

    repository.keep(books, [due('VAT', 31, title: 'Pay VAT', text: '100 zł')]);
    await repository.sync();
    expect(shown(repository), ['Pay VAT 31', 'Dentist 28 10:00']);
    expect(all().last['description'], '100 zł');
    expect(repository.notices, isEmpty);
  });

  test('the same events again change nothing', () async {
    repository.keep(books, [due('ZUS', 29)]);
    await repository.sync();
    repository.keep(books, [due('ZUS', 29)]);
    expect(repository.changes, 0);
    expect(shown(repository), ['ZUS 29', 'Dentist 28 10:00']);
  });

  test('one app cannot touch the events of another', () async {
    repository
      ..keep(books, [due('ZUS', 29)])
      ..keep('com.kuhy.other', [due('ZUS', 30)])
      ..keep('com.kuhy.other', const []);
    expect(shown(repository), ['ZUS 29', 'Dentist 28 10:00']);
  });

  test('what the user set on a kept event stays', () async {
    repository.keep(books, [due('ZUS', 29)]);
    final event = repository.eventsIn(world.now, DateTime(2027)).first;
    final old = Draft.of(event, repository.calendarOf(event));
    repository.edit(
      event,
      Draft(
        calendar: repository.writable.last,
        start: old.start,
        end: old.end,
        allDay: true,
        title: old.title,
        colorId: '5',
      ),
      Scope.one,
      tellGuests: false,
    );
    repository.keep(books, [due('ZUS', 30)]);
    await repository.sync();
    expect(all(home).single['colorId'], '5');
    expect(shown(repository), ['ZUS 30', 'Dentist 28 10:00']);
  });

  // The device only knows the events of about a year: one outside of that
  // would look new each time.
  test('an event too far away waits', () {
    repository.keep(books, [
      due('Old', 1, month: 10),
      due('Far', 1, month: 30),
    ]);
    expect(repository.changes, 0);
  });

  test('an event that got old is not deleted while the app still has it', () {
    repository.keep(books, [due('ZUS', 29)]);
    world.now = DateTime(2027, 3);
    repository.keep(books, [due('ZUS', 29)]);
    expect(shown(repository), ['ZUS 29', 'Dentist 28 10:00']);
  });

  test('nothing can be kept before Google was read', () async {
    final fresh = await World().start();
    expect(fresh.canKeep, isFalse);
    await fresh.sync();
    expect(fresh.canKeep, isTrue);
    expect((await World().start(signedIn: false)).canKeep, isFalse);
  });
}
