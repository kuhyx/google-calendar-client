import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/lanes.dart';
import 'package:google_calendar_client/core/text_store.dart';

CalEvent event(Json json) => CalEvent('me', 'c', json);

CalEvent timed(int hour, int minute, int length) {
  final start = DateTime(2026, 12, 23, hour, minute);
  return event({
    'id': '$hour:$minute',
    'start': patched({}, timeJson(start, allDay: false)),
    'end': patched(
      {},
      timeJson(start.add(Duration(minutes: length)), allDay: false),
    ),
  });
}

void main() {
  // The store waits for the disk, which can take seconds when it is busy.
  const slowDisk = Timeout(Duration(minutes: 5));

  test('days are counted and written by the calendar', () {
    final day = DateTime(2026, 3, 28, 15);
    // The clocks change on 29 March 2026.
    expect(addDays(dayOf(day), 2), DateTime(2026, 3, 30));
    expect(daysBetween(day, DateTime(2026, 3, 30, 1)), 2);
    expect(dateText(DateTime(2026, 3, 5)), '2026-03-05');
  });

  test('a calendar has the name and colour the user gave it', () {
    const info = CalendarInfo('me', {
      'id': 'x',
      'summary': 'Work',
      'summaryOverride': 'Job',
      'backgroundColor': '#ff0010',
      'accessRole': 'writer',
      'selected': true,
      'primary': true,
      'timeZone': 'Europe/Warsaw',
    });
    expect(info.name, 'Job');
    expect(info.color, 0xFFFF0010);
    expect(info.writable, isTrue);
    expect(info.selected, isTrue);
    expect(info.primary, isTrue);
    expect(info.timeZone, 'Europe/Warsaw');
    const bare = CalendarInfo('me', {'id': 'x', 'accessRole': 'reader'});
    expect(bare.name, 'x');
    expect(bare.color, 0xFF4285F4);
    expect(bare.writable, isFalse);
    expect(bare.timeZone, 'UTC');
  });

  test('an event reads what Google sends', () {
    final whole = event({
      'id': 'a',
      'summary': 'Trip',
      'start': {'date': '2026-12-23'},
      'end': {'date': '2026-12-25'},
      'location': 'Oslo',
      'description': 'Pack',
      'colorId': '5',
      'hangoutLink': 'https://meet',
      'attendees': [
        {'email': 'me', 'self': true, 'responseStatus': 'declined'},
      ],
    });
    expect(whole.title, 'Trip');
    expect(whole.allDay, isTrue);
    expect(whole.spansDays, isTrue);
    expect(whole.start, DateTime(2026, 12, 23));
    expect(whole.end, DateTime(2026, 12, 25));
    expect(whole.originalStart, whole.start);
    expect(whole.location, 'Oslo');
    expect(whole.description, 'Pack');
    expect(whole.colorId, '5');
    expect(whole.call, 'https://meet');
    expect(whole.declined, isTrue);
    expect(whole.hasGuests, isFalse);
    expect(whole.repeats, isFalse);

    final day = event({
      'id': 'b_1',
      'recurringEventId': 'b',
      'originalStartTime': {'dateTime': '2026-12-23T08:00:00Z'},
      'start': {'dateTime': '2026-12-23T09:00:00Z', 'timeZone': 'UTC'},
      'end': {'dateTime': '2026-12-23T10:00:00Z'},
      'visibility': 'private',
      'attendees': [
        {'email': 'you'},
      ],
    });
    expect(day.title, 'Busy');
    expect(day.spansDays, isFalse);
    expect(day.timeZone, 'UTC');
    expect(day.originalStart, DateTime.utc(2026, 12, 23, 8).toLocal());
    expect(day.repeats, isTrue);
    expect(day.hasGuests, isTrue);
    expect(day.declined, isFalse);
    expect(timed(9, 0, 30).title, '(No title)');
  });

  test(
    'an event touches the time it takes, and its moment if it takes none',
    () {
      final from = DateTime(2026, 12, 23, 10);
      final to = DateTime(2026, 12, 23, 11);
      expect(timed(9, 0, 60).touches(from, to), isFalse);
      expect(timed(9, 0, 61).touches(from, to), isTrue);
      expect(timed(11, 0, 30).touches(from, to), isFalse);
      expect(timed(10, 0, 0).touches(from, to), isTrue);
      expect(timed(9, 0, 0).touches(from, to), isFalse);
    },
  );

  test('a patch takes away, merges and sets', () {
    expect(
      patched(
        {
          'a': 1,
          'b': {'x': 1, 'y': 2},
          'c': 3,
        },
        {
          'a': null,
          'b': {'x': null, 'z': 3},
          'd': {'e': null, 'f': 1},
          'c': 4,
        },
      ),
      {
        'b': {'y': 2, 'z': 3},
        'c': 4,
        'd': {'f': 1},
      },
    );
  });

  test('events at the same time stand side by side', () {
    List<(String, int, int)> placed(List<CalEvent> events) => [
      for (final lane in lanes(events))
        (lane.event.id, lane.column, lane.columns),
    ];
    expect(
      placed([
        timed(9, 0, 60),
        timed(9, 30, 60),
        timed(10, 0, 60),
        timed(12, 0, 5),
        timed(12, 10, 30),
        timed(14, 0, 30),
      ]),
      [
        ('9:0', 0, 2),
        ('9:30', 1, 2),
        ('10:0', 0, 2),
        // Too short to draw as it is, so the next one steps aside.
        ('12:0', 0, 2),
        ('12:10', 1, 2),
        ('14:0', 0, 1),
      ],
    );
  });

  test('a store keeps its text', () async {
    final memory = MemoryStore('a');
    expect(await memory.read(), 'a');
    await memory.write('b');
    expect(await memory.read(), 'b');

    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = FileStore(() async => '${dir.path}/deep/x.json');
    expect(await file.read(), isNull);
    await Future.wait([file.write('one'), file.write('two')]);
    expect(await file.read(), 'two');
    expect(
      await FileStore(() async => '${dir.path}/deep/x.json').read(),
      'two',
    );
  }, timeout: slowDisk);

  test('a store goes on after a write that failed', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/deep').writeAsStringSync('in the way');
    final file = FileStore(() async => '${dir.path}/deep/x.json');
    await expectLater(file.write('one'), throwsA(isA<FileSystemException>()));
    File('${dir.path}/deep').deleteSync();
    await file.write('two');
    expect(await file.read(), 'two');
  }, timeout: slowDisk);
}
