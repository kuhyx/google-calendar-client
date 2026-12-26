import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/sync/change.dart';
import 'package:google_calendar_client/sync/draft.dart';

/// What makes the events that [app] keeps here be [wanted]. [known] are the
/// ones it has so far; new ones go to [calendar]. What the user set on one,
/// such as a colour or another calendar, stays. One that [isKnowable] denies is
/// never added: this device could not tell the next time that it is there.
List<Change> keeping(
  String app,
  List<Handed> wanted, {
  required List<CalEvent> known,
  required CalendarInfo calendar,
  required bool Function(Handed) isKnowable,
  required CalendarInfo Function(CalEvent) calendarOf,
}) {
  final old = {for (final event in known) event.origin!.id: event};
  final ids = {for (final event in wanted) event.id};
  return [
    for (final event in known)
      if (!ids.contains(event.origin!.id))
        ...removing(event, Scope.one, tellGuests: false),
    for (final event in wanted)
      if (old[event.id] case final before?)
        ...editing(
          before,
          calendarOf(before),
          Draft.of(before, calendarOf(before)).saying(event),
          Scope.one,
          tellGuests: false,
        )
      else if (isKnowable(event))
        ...adding(Draft.handed(event, calendar, app: app), tellGuests: false),
  ];
}
