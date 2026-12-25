import 'package:google_calendar_client/core/event.dart';

/// The first day of the week that [day] is in; weeks start on [weekStart].
DateTime weekOf(DateTime day, int weekStart) =>
    addDays(day, -((day.weekday - weekStart) % 7));

/// The ways to look at the calendars.
enum CalendarView {
  /// A page for each month.
  month('Month'),

  /// Seven days with their hours.
  week('Week'),

  /// One day with its hours.
  day('Day'),

  /// A list of what comes.
  schedule('Schedule');

  new(this.label);

  /// What the user calls it.
  final String label;

  static final _first = DateTime(1970);

  /// The days on the page that shows [day], up to the second one.
  (DateTime, DateTime) range(DateTime day, int weekStart) {
    switch (this) {
      case CalendarView.month:
        final from = weekOf(DateTime(day.year, day.month), weekStart);
        final days = daysBetween(from, DateTime(day.year, day.month + 1));
        return (from, addDays(from, (days / 7).ceil() * 7));
      case CalendarView.week:
        final from = weekOf(day, weekStart);
        return (from, addDays(from, 7));
      case CalendarView.day:
        return (dayOf(day), addDays(day, 1));
      case CalendarView.schedule:
        return (dayOf(day), addDays(day, 366));
    }
  }

  /// The number of the page that shows [day].
  int page(DateTime day, int weekStart) => switch (this) {
    CalendarView.month => day.year * 12 + day.month - 1,
    CalendarView.week => daysBetween(weekOf(_first, weekStart), day) ~/ 7,
    _ => daysBetween(_first, day),
  };

  /// The first day the page [number] is about.
  DateTime dayOfPage(int number, int weekStart) => switch (this) {
    CalendarView.month => DateTime(number ~/ 12, number % 12 + 1),
    CalendarView.week => addDays(weekOf(_first, weekStart), number * 7),
    _ => addDays(_first, number),
  };

  /// The day to show [pages] pages after the one with [day].
  DateTime step(DateTime day, int pages) => switch (this) {
    CalendarView.week => addDays(day, pages * 7),
    CalendarView.day => addDays(day, pages),
    _ => DateTime(day.year, day.month + pages),
  };
}

/// Where an event stands in the rows under some days.
typedef Bar = ({CalEvent event, int row, int first, int last});

/// The last day that [event] takes a part of.
DateTime lastDayOf(CalEvent event) => lastDay(event.start, event.end);

/// The last day that something from [start] to [end] takes a part of.
DateTime lastDay(DateTime start, DateTime end) => end.isAfter(start)
    ? dayOf(end.subtract(const Duration(microseconds: 1)))
    : dayOf(start);

/// Puts [events] into rows under the [days] days that start with [from]. An
/// event that ends in the night after it started stands on its first day only.
List<Bar> bars(List<CalEvent> events, DateTime from, int days) {
  final taken = <Set<int>>[];
  final result = <Bar>[];
  for (final event in events) {
    final start = daysBetween(from, event.start);
    if (!event.spansDays && start < 0) continue;
    final first = start.clamp(0, days - 1);
    final last = event.spansDays
        ? daysBetween(from, lastDayOf(event)).clamp(first, days - 1)
        : first;
    final needs = {for (var day = first; day <= last; day++) day};
    var row = taken.indexWhere((used) => used.intersection(needs).isEmpty);
    if (row < 0) {
      row = taken.length;
      taken.add({});
    }
    taken[row].addAll(needs);
    result.add((event: event, row: row, first: first, last: last));
  }
  return result;
}

/// [events] by the days from [from] to [to] they are on. An event of several
/// days is on each of them.
Map<DateTime, List<CalEvent>> byDay(
  List<CalEvent> events,
  DateTime from,
  DateTime to,
) {
  final result = <DateTime, List<CalEvent>>{};
  for (final event in events) {
    final start = dayOf(event.start);
    if (!event.spansDays && start.isBefore(from)) continue;
    final last = event.spansDays ? lastDayOf(event) : start;
    var day = start.isBefore(from) ? from : start;
    while (!day.isAfter(last) && day.isBefore(to)) {
      (result[day] ??= []).add(event);
      day = addDays(day, 1);
    }
  }
  return {for (final day in result.keys.toList()..sort()) day: result[day]!};
}
