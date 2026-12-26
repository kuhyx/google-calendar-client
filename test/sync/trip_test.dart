import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';

import '../support/world.dart';

const _app = 'com.kuhy.osm_transit_planner';
final _long = 'osmtransit://trip?leg=${'abcdefghi_' * 210}';

Handed _walk(String trip) => Handed(
  id: 'walk',
  title: 'Walk',
  start: DateTime(2026, 12, 28, 9),
  end: DateTime(2026, 12, 28, 10),
  trip: trip,
);

void main() {
  late World world;
  late CalendarRepository repository;

  setUp(() async {
    world = World();
    repository = await world.start();
    await repository.sync();
  });

  Json own() {
    final event = world.google.accounts[me]!.events[me]!.values.single;
    return (event['extendedProperties'] as Json)['private'] as Json;
  }

  CalEvent event() => repository.eventsIn(world.now, DateTime(2027)).single;
  Draft draft() => Draft.of(event(), repository.calendarOf(event()));

  test('Google keeps a trip in pieces it does not cut', () async {
    repository.add(
      Draft.handed(_walk(_long), repository.writable.first),
      tellGuests: false,
    );
    expect(event().trip, _long);
    await repository.sync();
    expect(own().keys, ['trip0', 'trip1', 'trip2']);
    expect(own().values.map((piece) => '$piece'.length), [1024, 1024, 74]);
    expect(event().trip, _long);
    expect(draft().trip, _long);
  });

  test('a shorter trip leaves nothing of the longer one', () async {
    repository.keep(_app, [_walk(_long)]);
    await repository.sync();
    repository.keep(_app, [_walk('osmtransit://trip?mode=walk')]);
    await repository.sync();
    expect(own(), {
      'keptBy': _app,
      'keptId': 'walk',
      'trip0': 'osmtransit://trip?mode=walk',
    });
    repository.keep(_app, [_walk('')]);
    await repository.sync();
    expect(own(), {'keptBy': _app, 'keptId': 'walk'});
    expect(event().trip, isEmpty);
  });

  test('an event of another kind has no trip', () {
    expect(CalEvent(me, me, const {'id': 'a'}).trip, isEmpty);
  });
}
