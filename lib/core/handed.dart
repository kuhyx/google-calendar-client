import 'dart:convert';

import 'package:google_calendar_client/core/event.dart';

/// An event that another app asks to add.
class Handed {
  /// An event with these values.
  const new({
    required this.start,
    required this.end,
    this.id = '',
    this.title = '',
    this.allDay = false,
    this.location = '',
    this.description = '',
    this.recurrence = const [],
    this.trip = '',
  });

  // Android counts whole days in UTC, whatever the time zone of the phone.
  factory _read(Map<String, dynamic> json, DateTime now) {
    T? value<T>(String key) => switch (json[key]) {
      null => null,
      final T value => value,
      final other => throw FormatException('$key is no $T', other),
    };
    final allDay = value<bool>('allDay') ?? false;
    DateTime? time(String key) => switch (value<int>(key)) {
      null => null,
      final ms when allDay => dayOf(
        DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      ),
      final ms => DateTime.fromMillisecondsSinceEpoch(ms),
    };
    final hour = DateTime(now.year, now.month, now.day, now.hour + 1);
    final start = time('start') ?? (allDay ? dayOf(now) : hour);
    final end = time('end');
    return Handed(
      id: value<String>('id') ?? '',
      title: value<String>('title') ?? '',
      allDay: allDay,
      start: start,
      end: end != null && end.isAfter(start)
          ? end
          : allDay
          ? addDays(start, 1)
          : start.add(const Duration(hours: 1)),
      location: value<String>('location') ?? '',
      description: value<String>('description') ?? '',
      recurrence: [if (value<String>('rule') case final rule?) 'RRULE:$rule'],
      trip: value<String>('trip') ?? '',
    );
  }

  /// What the other app calls it, if it keeps the event up to date.
  final String id;

  /// When it starts, in local time.
  final DateTime start;

  /// When it ends; midnight after the last day of [allDay].
  final DateTime end;

  /// What it is called.
  final String title;

  /// Whether it takes whole days.
  final bool allDay;

  /// Where it is.
  final String location;

  /// Its text.
  final String description;

  /// The rules it repeats by.
  final List<String> recurrence;

  /// The trip it is, as the link of a `TripRoute`; empty when it is none.
  final String trip;
}

/// The events in [text], the JSON list that `MainActivity.kt` makes. What the
/// other app left out is guessed from [now]. Throws a [FormatException] when
/// it is something else.
List<Handed> readHanded(String text, DateTime now) =>
    switch (jsonDecode(text)) {
      final List<dynamic> all => [
        for (final one in all)
          if (one is Map<String, dynamic>)
            Handed._read(one, now)
          else
            throw FormatException('No event', one),
      ],
      final other => throw FormatException('No list', other),
    };
