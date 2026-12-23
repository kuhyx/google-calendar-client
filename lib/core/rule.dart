import 'package:google_calendar_client/core/event.dart';
import 'package:intl/intl.dart';

const _days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _workdays = 'MO,TU,WE,TH,FR';
const _units = {
  'DAILY': 'day',
  'WEEKLY': 'week',
  'MONTHLY': 'month',
  'YEARLY': 'year',
};

String _ordinal(int number) => switch (number) {
  -1 => 'last',
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${number}th',
};

/// How an event repeats: one RRULE line.
class Rule {
  /// Holds the parts by name, such as FREQ.
  const new(this.parts);

  /// Reads a line such as `RRULE:FREQ=DAILY`.
  factory parse(String line) => Rule({
    for (final part in line.substring(line.indexOf(':') + 1).split(';'))
      if (part.contains('='))
        part.split('=').first.toUpperCase(): part.split('=').last,
  });

  /// The values by name.
  final Map<String, String> parts;

  @override
  String toString() =>
      'RRULE:${parts.entries.map((e) => '${e.key}=${e.value}').join(';')}';

  Rule _with(Map<String, String?> changes) => Rule({
    for (final MapEntry(:key, :value) in {...parts, ...changes}.entries)
      key: ?value,
  });

  /// How often it happens in all, if that is limited.
  int? get count => int.tryParse(parts['COUNT'] ?? '');

  /// The last day it can happen on, if there is one.
  DateTime? get until {
    final text = parts['UNTIL'];
    if (text == null) return null;
    return dayOf(DateTime.parse(text).toLocal());
  }

  /// The same rule with the end [day], or with no end.
  Rule endingOn(DateTime? day, {required bool allDay}) => _with({
    'COUNT': null,
    'UNTIL': day == null
        ? null
        : allDay
        ? _compact(day)
        : _stamp(addDays(day, 1).subtract(const Duration(seconds: 1))),
  });

  /// The same rule, over just before [cut].
  Rule before(DateTime cut, {required bool allDay}) => _with({
    'COUNT': null,
    'UNTIL': allDay
        ? _compact(addDays(cut, -1))
        : _stamp(cut.subtract(const Duration(seconds: 1))),
  });

  /// The same rule for [times] more times.
  Rule withCount(int times) => _with({'COUNT': '$times'});

  /// The rule after its event moved by [shift] days to [start].
  Rule moved(int shift, DateTime start) {
    if (shift == 0) return this;
    final days = parts['BYDAY']?.split(',');
    final nth = days == null
        ? null
        : RegExp(r'^(-?\d+)[A-Z]{2}$').firstMatch(days.first)?.group(1);
    return _with({
      if (days != null && nth == null)
        'BYDAY': [
          for (final day in days) _days[(_days.indexOf(day) + shift) % 7],
        ].join(','),
      if (nth != null)
        'BYDAY':
            '${nth == '-1' ? -1 : _week(start)}${_days[start.weekday - 1]}',
      if (parts.containsKey('BYMONTHDAY')) 'BYMONTHDAY': '${start.day}',
      if (parts.containsKey('BYMONTH')) 'BYMONTH': '${start.month}',
    });
  }

  /// The rule in words.
  String describe() {
    final unit = _units[parts['FREQ']];
    if (unit == null) return 'Repeats';
    final every = int.tryParse(parts['INTERVAL'] ?? '') ?? 1;
    final days = parts['BYDAY'];
    final text = StringBuffer(
      days == _workdays && every == 1
          ? 'Every weekday'
          : every == 1
          ? 'Every $unit'
          : 'Every $every ${unit}s',
    );
    if (days != null && days != _workdays) {
      text.write(' on ${days.split(',').map(_dayText).join(', ')}');
    }
    if (parts['BYMONTHDAY'] case final day?) text.write(' on day $day');
    if (until case final day?) {
      text.write(', until ${DateFormat('d MMM y').format(day)}');
    }
    if (count case final times?) text.write(', $times times');
    return text.toString();
  }

  static String _dayText(String day) {
    final name = _dayNames[_days.indexOf(day.substring(day.length - 2))];
    final nth = int.tryParse(day.substring(0, day.length - 2));
    return nth == null ? name : 'the ${_ordinal(nth)} $name';
  }
}

int _week(DateTime day) => (day.day - 1) ~/ 7 + 1;

String _compact(DateTime day) => dateText(day).replaceAll('-', '');

String _stamp(DateTime time) {
  final text = time.toUtc().toIso8601String().split('.').first;
  return '${text.replaceAll(RegExp('[-:]'), '')}Z';
}

/// The usual ways to repeat an event that starts on [day].
List<Rule> usualRules(DateTime day) {
  final name = _days[day.weekday - 1];
  return [
    const Rule({'FREQ': 'DAILY'}),
    Rule({'FREQ': 'WEEKLY', 'BYDAY': name}),
    const Rule({'FREQ': 'WEEKLY', 'BYDAY': _workdays}),
    Rule({'FREQ': 'MONTHLY', 'BYMONTHDAY': '${day.day}'}),
    // A fifth weekday is missing in most months; "last" is what is meant.
    Rule({
      'FREQ': 'MONTHLY',
      'BYDAY': '${_week(day) == 5 ? -1 : _week(day)}$name',
    }),
    const Rule({'FREQ': 'YEARLY'}),
  ];
}

/// [recurrence] with every RRULE line changed by [change]; the other lines
/// (dates left out or added) stay.
List<String> mapRules(List<String> recurrence, Rule Function(Rule) change) => [
  for (final line in recurrence)
    if (line.startsWith('RRULE')) change(Rule.parse(line)).toString() else line,
];

/// The first rule of [recurrence].
Rule? ruleOf(List<String> recurrence) => recurrence
    .where((line) => line.startsWith('RRULE'))
    .map(Rule.parse)
    .firstOrNull;
