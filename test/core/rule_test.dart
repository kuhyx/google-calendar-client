import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/rule.dart';

List<String> days(String rule, DateTime start, DateTime horizon) =>
    Rule.parse(rule).starts(start, horizon).map(dateText).toList();

void main() {
  final wednesday = DateTime(2026, 12, 23, 10, 30);

  test('a rule is read and written', () {
    const line = 'RRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=5';
    final rule = Rule.parse(line);
    expect('$rule', line);
    expect(rule.count, 5);
    expect(rule.until, isNull);
    expect('${Rule.parse('RRULE:freq=DAILY;')}', 'RRULE:FREQ=DAILY');
  });

  test('a rule can end on a day', () {
    final rule = Rule.parse('RRULE:FREQ=DAILY;COUNT=5');
    final day = DateTime(2026, 12, 31);
    final whole = rule.endingOn(day, allDay: true);
    expect('$whole', 'RRULE:FREQ=DAILY;UNTIL=20261231');
    expect(whole.until, day);
    final timed = rule.endingOn(day, allDay: false);
    expect(timed.until, day);
    expect(timed.starts(DateTime(2026, 12, 31, 23), DateTime(2027, 2)), [
      DateTime(2026, 12, 31, 23),
    ]);
    expect('${timed.endingOn(null, allDay: false)}', 'RRULE:FREQ=DAILY');
    expect('${rule.withCount(2)}', 'RRULE:FREQ=DAILY;COUNT=2');
  });

  test('a rule can be cut off before a day', () {
    final rule = Rule.parse('RRULE:FREQ=DAILY');
    final cut = DateTime(2026, 12, 25, 10, 30);
    expect(
      rule
          .before(cut, allDay: false)
          .starts(wednesday, DateTime(2027))
          .map(dateText),
      ['2026-12-23', '2026-12-24'],
    );
    expect(
      '${rule.before(DateTime(2026, 12, 25), allDay: true)}',
      'RRULE:FREQ=DAILY;UNTIL=20261224',
    );
  });

  test('a rule follows its event to another day', () {
    String moved(String rule, int shift, DateTime start) =>
        '${Rule.parse('RRULE:$rule').moved(shift, start)}'.substring(6);
    final thursday = DateTime(2026, 12, 24);
    expect(moved('FREQ=WEEKLY;BYDAY=WE', 0, wednesday), contains('WE'));
    expect(
      moved('FREQ=WEEKLY;BYDAY=WE,SU', 1, thursday),
      'FREQ=WEEKLY;BYDAY=TH,MO',
    );
    expect(
      moved('FREQ=MONTHLY;BYDAY=4WE', 1, thursday),
      'FREQ=MONTHLY;BYDAY=4TH',
    );
    expect(
      moved('FREQ=MONTHLY;BYDAY=-1WE', 1, thursday),
      'FREQ=MONTHLY;BYDAY=-1TH',
    );
    expect(
      moved('FREQ=YEARLY;BYMONTH=12;BYMONTHDAY=23', 9, DateTime(2027)),
      'FREQ=YEARLY;BYMONTH=1;BYMONTHDAY=1',
    );
  });

  test('a rule is told in words', () {
    String words(String rule) => Rule.parse('RRULE:$rule').describe();
    expect(words('FREQ=DAILY'), 'Every day');
    expect(words('FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR'), 'Every weekday');
    expect(
      words('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE'),
      'Every 2 weeks on Mon, Wed',
    );
    expect(words('FREQ=MONTHLY;BYMONTHDAY=5'), 'Every month on day 5');
    expect(words('FREQ=MONTHLY;BYDAY=1MO'), 'Every month on the 1st Mon');
    expect(words('FREQ=MONTHLY;BYDAY=2MO'), 'Every month on the 2nd Mon');
    expect(words('FREQ=MONTHLY;BYDAY=3MO'), 'Every month on the 3rd Mon');
    expect(words('FREQ=MONTHLY;BYDAY=4MO'), 'Every month on the 4th Mon');
    expect(words('FREQ=MONTHLY;BYDAY=-1MO'), 'Every month on the last Mon');
    expect(
      words('FREQ=YEARLY;UNTIL=20301231'),
      'Every year, until 31 Dec 2030',
    );
    expect(words('FREQ=DAILY;COUNT=3'), 'Every day, 3 times');
    expect(words('FREQ=HOURLY'), 'Repeats');
  });

  test('the usual rules fit the day', () {
    expect(usualRules(wednesday).map((rule) => '$rule'.substring(6)), [
      'FREQ=DAILY',
      'FREQ=WEEKLY;BYDAY=WE',
      'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR',
      'FREQ=MONTHLY;BYMONTHDAY=23',
      'FREQ=MONTHLY;BYDAY=4WE',
      'FREQ=YEARLY',
    ]);
    expect('${usualRules(DateTime(2026, 12, 30))[4]}', contains('BYDAY=-1WE'));
  });

  test('only the rules in a recurrence are changed', () {
    const lines = ['EXDATE:20261224', 'RRULE:FREQ=DAILY'];
    expect(mapRules(lines, (rule) => rule.withCount(1)), [
      'EXDATE:20261224',
      'RRULE:FREQ=DAILY;COUNT=1',
    ]);
    expect('${ruleOf(lines)}', 'RRULE:FREQ=DAILY');
    expect(ruleOf(const []), isNull);
  });

  test('the days of a rule are worked out', () {
    final horizon = DateTime(2027, 2);
    expect(days('RRULE:FREQ=DAILY;INTERVAL=20', wednesday, horizon), [
      '2026-12-23',
      '2027-01-12',
    ]);
    expect(days('RRULE:FREQ=DAILY;COUNT=2', wednesday, horizon), [
      '2026-12-23',
      '2026-12-24',
    ]);
    expect(
      days('RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE', wednesday, horizon),
      ['2026-12-23', '2027-01-04', '2027-01-06', '2027-01-18', '2027-01-20'],
    );
    expect(days('RRULE:FREQ=WEEKLY;UNTIL=20270106', wednesday, horizon), [
      '2026-12-23',
      '2026-12-30',
      // The rule ends at midnight, before this day's time.
    ]);
    expect(days('RRULE:FREQ=MONTHLY', wednesday, DateTime(2027, 3)), [
      '2026-12-23',
      '2027-01-23',
      '2027-02-23',
    ]);
    expect(
      days(
        'RRULE:FREQ=MONTHLY;BYMONTHDAY=31',
        DateTime(2026, 12, 31),
        DateTime(2027, 4),
      ),
      ['2026-12-31', '2027-01-31', '2027-03-31'],
    );
    expect(days('RRULE:FREQ=MONTHLY;BYDAY=4WE', wednesday, horizon), [
      '2026-12-23',
      '2027-01-27',
    ]);
    expect(
      days('RRULE:FREQ=MONTHLY;BYDAY=-1WE', DateTime(2026, 12, 30), horizon),
      ['2026-12-30', '2027-01-27'],
    );
    expect(days('RRULE:FREQ=YEARLY', wednesday, DateTime(2028)), [
      '2026-12-23',
      '2027-12-23',
    ]);
  });
}
