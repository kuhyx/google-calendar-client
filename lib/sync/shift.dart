import 'package:google_calendar_client/core/event.dart';

/// New times, told so that they fit every day of a repeating event.
class Shift {
  /// Moves by [days] to [minute] of the day, for [length].
  const new({
    required this.days,
    required this.minute,
    required this.length,
    required this.allDay,
  });

  /// What turns an event that started at [old] into one with these times.
  factory between(
    DateTime old, {
    required DateTime start,
    required DateTime end,
    required bool allDay,
  }) => Shift(
    days: daysBetween(old, start),
    minute: start.hour * 60 + start.minute,
    length: allDay ? daysBetween(start, end) : end.difference(start).inMinutes,
    allDay: allDay,
  );

  /// Reads what [toJson] wrote.
  factory fromJson(Json json) => Shift(
    days: json['days'] as int,
    minute: json['minute'] as int,
    length: json['length'] as int,
    allDay: json['allDay'] as bool,
  );

  /// How many days later it starts.
  final int days;

  /// When in the day it starts.
  final int minute;

  /// How long it takes: days when [allDay], else minutes.
  final int length;

  /// Whether it takes whole days.
  final bool allDay;

  /// For the outbox.
  Json toJson() => {
    'days': days,
    'minute': minute,
    'length': length,
    'allDay': allDay,
  };

  /// The new start of the day that started at [old].
  DateTime from(DateTime old) => allDay
      ? DateTime(old.year, old.month, old.day + days)
      : DateTime(old.year, old.month, old.day + days, 0, minute);

  /// The new `start` and `end` of the day that started at [old].
  Json times(DateTime old, String? zone) {
    final start = from(old);
    final end = allDay
        ? addDays(start, length)
        : start.add(Duration(minutes: length));
    return {
      'start': timeJson(start, allDay: allDay, zone: zone),
      'end': timeJson(end, allDay: allDay, zone: zone),
    };
  }
}

/// The id Google gives the day of [series] that starts at [start].
String dayId(String series, DateTime start, {required bool allDay}) {
  final text = allDay
      ? dateText(start)
      : '${start.toUtc().toIso8601String().split('.').first}Z';
  return '${series}_${text.replaceAll(RegExp('[-:]'), '')}';
}

/// [event] with new values for the fields [names] as a PATCH that brings the
/// present ones back.
Json presentFields(Json event, Iterable<String> names) => {
  for (final name in names)
    name: switch (event[name]) {
      final Json time when name == 'start' || name == 'end' => {
        'date': time['date'],
        'dateTime': time['dateTime'],
        'timeZone': time['timeZone'],
      },
      final value => value,
    },
};
