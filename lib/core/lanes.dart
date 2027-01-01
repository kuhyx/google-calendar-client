import 'package:google_calendar_client/core/event.dart';

/// Where an event stands beside those at the same time.
typedef Lane = ({CalEvent event, int column, int columns});

/// The least length an event is drawn with: at 52 pixels an hour it is then
/// as high as a target.
const shortestDrawn = Duration(minutes: 51);

/// Puts [events] of one day into columns so that none covers another.
List<Lane> lanes(List<CalEvent> events) {
  final sorted = [...events]
    ..sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : b.end.compareTo(a.end);
    });
  final result = <Lane>[];
  // Events that touch each other in a chain share their number of columns.
  var group = <(CalEvent, int)>[];
  var ends = <DateTime>[];
  void close() {
    for (final (event, column) in group) {
      result.add((event: event, column: column, columns: ends.length));
    }
    group = [];
    ends = [];
  }

  for (final event in sorted) {
    if (ends.every((end) => !end.isAfter(event.start))) close();
    // Drawn at least this long, so short events do not cover the next one.
    final shortest = event.start.add(shortestDrawn);
    final end = event.end.isAfter(shortest) ? event.end : shortest;
    var column = ends.indexWhere((end) => !end.isAfter(event.start));
    if (column < 0) {
      column = ends.length;
      ends.add(end);
    } else {
      ends[column] = end;
    }
    group.add((event, column));
  }
  close();
  return result;
}
