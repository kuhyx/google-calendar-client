import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/html_text.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/core/views.dart';
import 'package:google_calendar_client/sync/local_copy.dart';

DateTime dec(int day, [int hour = 0]) => DateTime(2026, 12, day, hour);

CalEvent event(String id, DateTime start, DateTime end, {bool allDay = true}) {
  Json time(DateTime time) => allDay
      ? {'date': '$time'.substring(0, 10)}
      : {'dateTime': time.toUtc().toIso8601String()};
  return CalEvent('me', 'cal', {
    'id': id,
    'summary': id,
    'start': time(start),
    'end': time(end),
  });
}

void main() {
  test('a page shows whole weeks, a week, a day or a year', () {
    const month = CalendarView.month;
    expect(month.range(dec(23), 1), (
      DateTime(2026, 11, 30),
      DateTime(2027, 1, 4),
    ));
    expect(month.range(dec(23), 7), (
      DateTime(2026, 11, 29),
      DateTime(2027, 1, 3),
    ));
    // Starts on a Monday and has 28 days.
    expect(month.range(DateTime(2027, 2, 9), 1), (
      DateTime(2027, 2),
      DateTime(2027, 3),
    ));
    expect(CalendarView.week.range(dec(23), 1), (dec(21), dec(28)));
    expect(CalendarView.week.range(dec(20), 7), (dec(20), dec(27)));
    expect(CalendarView.day.range(dec(23, 9), 1), (dec(23), dec(24)));
    expect(CalendarView.schedule.range(dec(23), 1), (
      dec(23),
      DateTime(2027, 12, 24),
    ));
  });

  test('pages are numbered, and a number leads back to its days', () {
    for (final start in [1, 6, 7]) {
      for (var i = 0; i < 800; i++) {
        final day = addDays(dec(23), i);
        for (final view in CalendarView.values) {
          final number = view.page(day, start);
          final first = view.dayOfPage(number, start);
          expect(view.page(first, start), number);
          expect(day.isBefore(first), isFalse);
          if (view == CalendarView.week) expect(first, weekOf(day, start));
          if (view != CalendarView.schedule) {
            expect(view.page(view.step(day, 1), start), number + 1);
          }
        }
      }
    }
    expect(CalendarView.schedule.step(dec(23), 1), DateTime(2027));
    expect(
      CalendarView.month.step(DateTime(2027, 1, 31), 1),
      DateTime(2027, 2),
    );
  });

  test('events of several days lie beside the others', () {
    final placed = bars(
      [
        event('old', dec(18), dec(23)),
        event('trip', dec(22), dec(31)),
        event('late', dec(20, 23), dec(21, 2), allDay: false),
        event('party', dec(23, 23), dec(24, 2), allDay: false),
        event('lunch', dec(24, 12), dec(24, 13), allDay: false),
      ],
      dec(21),
      7,
    );
    expect(
      [
        for (final bar in placed)
          (bar.event.title, bar.row, bar.first, bar.last),
      ],
      [
        ('old', 0, 0, 1),
        ('trip', 1, 1, 6),
        ('party', 0, 2, 2),
        ('lunch', 0, 3, 3),
      ],
    );
  });

  test('a list has events of several days on each of them', () {
    final days = byDay(
      [
        event('trip', dec(20), dec(23)),
        event('night', dec(20, 23), dec(21, 2), allDay: false),
        event('party', dec(23, 23), dec(24, 2), allDay: false),
        event('fair', dec(23), dec(28)),
        event('call', dec(22, 9), dec(22, 9), allDay: false),
      ],
      dec(21),
      dec(25),
    );
    expect(
      {
        for (final MapEntry(:key, :value) in days.entries)
          key.day: [for (final event in value) event.title],
      },
      {
        21: ['trip'],
        22: ['trip', 'call'],
        23: ['party', 'fair'],
        24: ['fair'],
      },
    );
  });

  test('HTML becomes words', () {
    expect(htmlText('a > b, plain'), 'a > b, plain');
    expect(
      htmlText(
        '<p>Hello&nbsp;<b>you</b></p><ul><li>one</li><li>two</li></ul>'
        'See <a href="https://x.pl/a">the page</a> or '
        '<a href="https://x.pl">x.pl</a><br>End<!-- no --><a>.</a>',
      ),
      'Hello\u00a0you\n• one\n• two\nSee the page (https://x.pl/a) or '
      'x.pl\nEnd.',
    );
  });

  test('web addresses in a text are found', () {
    expect(pieces('Go to https://x.pl/a?b=1. Or (http://y.pl)!'), [
      ('Go to ', null),
      ('https://x.pl/a?b=1', Uri.parse('https://x.pl/a?b=1')),
      ('. Or (', null),
      ('http://y.pl', Uri.parse('http://y.pl')),
      (')!', null),
    ]);
    expect(pieces('https://x.pl'), [
      ('https://x.pl', Uri.parse('https://x.pl')),
    ]);
    expect(pieces(''), isEmpty);
  });

  test('a rule can be changed bit by bit', () {
    final rule = Rule.parse('RRULE:FREQ=WEEKLY;BYDAY=MO,WE;INTERVAL=2');
    expect(rule.interval, 2);
    expect(rule.units, 'weeks');
    expect(rule.weekdays, {1, 3});
    expect('${rule.every(1)}', 'RRULE:FREQ=WEEKLY;BYDAY=MO,WE');
    expect('${rule.on({7, 2})}', 'RRULE:FREQ=WEEKLY;BYDAY=TU,SU;INTERVAL=2');
    final monthly = Rule.parse('RRULE:FREQ=MONTHLY;BYDAY=4WE');
    expect(monthly.weekdays, isEmpty);
    expect('${monthly.every(3)}', 'RRULE:FREQ=MONTHLY;BYDAY=4WE;INTERVAL=3');
    expect(Rule.parse('RRULE:FREQ=WEEKLY').weekdays, isEmpty);
  });

  test('reading some days leaves the other days of a calendar alone', () {
    final copy = LocalCopy(cache: MemoryStore(), outbox: MemoryStore())
      ..events = [
        event('before', dec(1), dec(2)),
        event('gone', dec(23), dec(24)),
        event('moved', dec(2), dec(3)),
      ]
      ..replace(
        const CalendarInfo('me', {'id': 'cal'}),
        [event('moved', dec(23), dec(24))],
        from: dec(20),
        to: dec(27),
        whole: false,
      );
    expect(
      [for (final event in copy.events) (event.id, event.start.day)],
      [('before', 1), ('moved', 23)],
    );
  });
}
