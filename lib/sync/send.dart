import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/sync/change.dart';
import 'package:google_calendar_client/sync/shift.dart';

/// What Google did with a [Change].
typedef Sent = ({
  /// The event as it is now, when the change was about a single one.
  Json? answer,

  /// What takes the change back, in the order to send it.
  List<Change> inverse,

  /// Whether days changed that only a new look at the calendar shows.
  bool wide,
});

/// The fields a series keeps when a part of it becomes a series of its own.
const _copied = [
  'summary',
  'description',
  'location',
  'colorId',
  'attendees',
  'reminders',
  'visibility',
  'transparency',
  'guestsCanModify',
  'guestsCanInviteOthers',
  'guestsCanSeeOtherGuests',
  'conferenceData',
];

/// Sends changes to Google.
extension SendChange on Change {
  /// Tells Google.
  Future<Sent> send(CalendarApi api) async {
    switch (kind) {
      case ChangeKind.insert:
        final json = await api.insert(
          calendar,
          data['event'] as Json,
          tellGuests: tellGuests,
        );
        final repeats = json['recurrence'] != null;
        return (answer: repeats ? null : json, inverse: inverse, wide: repeats);
      case ChangeKind.patch:
        return _single(await _patch(api, fields));
      case ChangeKind.delete:
        await api.delete(calendar, event, tellGuests: tellGuests);
        return (answer: null, inverse: inverse, wide: false);
      case ChangeKind.restore:
        final json = await _patch(api, const {'status': 'confirmed'});
        final repeats = json['recurrence'] != null;
        return (answer: repeats ? null : json, inverse: inverse, wide: repeats);
      case ChangeKind.move:
        return _single(
          await api.move(
            calendar,
            event,
            data['to'] as String,
            tellGuests: tellGuests,
          ),
        );
      case ChangeKind.answer:
        return await _sendAnswer(api, await api.event(calendar, event));
      case ChangeKind.series:
        return await _sendSeries(api, await api.event(calendar, event));
      case ChangeKind.split:
        final whole = await api.event(calendar, event);
        return read(whole).start.isBefore(cut)
            ? await _sendSplit(api, whole)
            : await _sendSeries(api, whole);
      case ChangeKind.truncate:
        final whole = await api.event(calendar, event);
        if (read(whole).start.isBefore(cut)) {
          return _wide([await _shorten(api, whole)]);
        }
        await api.delete(calendar, event, tellGuests: tellGuests);
        return _wide([like(ChangeKind.restore, event)]);
    }
  }

  Sent _single(Json answer) => (answer: answer, inverse: inverse, wide: false);

  Sent _wide(List<Change> inverse) =>
      (answer: null, inverse: inverse, wide: true);

  Future<Json> _patch(CalendarApi api, Json fields) =>
      api.patch(calendar, event, fields, tellGuests: tellGuests);

  // Google takes the guests only as a whole: [json] is the event as it is now,
  // so that what the others said meanwhile stays.
  Future<Sent> _sendAnswer(CalendarApi api, Json json) async {
    final old = read(json);
    final fresh = await _patch(api, {
      'attendees': old.answered(answer),
      // Says that the list is not all of them.
      'attendeesOmitted': ?json['attendeesOmitted'],
    });
    final repeats = old.recurrence.isNotEmpty;
    return (
      answer: repeats ? null : fresh,
      inverse: [
        like(ChangeKind.answer, event, {'answer': old.answer}),
      ],
      wide: repeats,
    );
  }

  // The rules for a series that becomes [allDay] or not, and starts at
  // [start] after moving by [days].
  static List<String> _rules(
    CalEvent whole,
    DateTime start, {
    required int days,
    required bool allDay,
  }) => mapRules(whole.recurrence, (rule) {
    final moved = rule.moved(days, start);
    return allDay == whole.allDay || moved.until == null
        ? moved
        : moved.endingOn(moved.until, allDay: allDay);
  });

  Future<Sent> _sendSeries(CalendarApi api, Json json) async {
    final whole = read(json);
    final moved = shift;
    final values = {
      if (moved != null) ...{
        ...moved.times(whole.start, whole.timeZone),
        if (whole.recurrence.isNotEmpty)
          'recurrence': _rules(
            whole,
            moved.from(whole.start),
            days: moved.days,
            allDay: moved.allDay,
          ),
      },
      ...fields,
    };
    await _patch(api, values);
    return _wide([
      like(ChangeKind.series, event, {
        'fields': presentFields(json, values.keys),
      }),
    ]);
  }

  Future<Sent> _sendSplit(CalendarApi api, Json json) async {
    final whole = read(json);
    final newId = data['newId'] as String;
    final moved =
        shift ??
        Shift.between(
          cut,
          start: cut,
          end: cut.add(whole.end.difference(whole.start)),
          allDay: whole.allDay,
        );
    // The part that goes its own way has only the days that were left.
    final count = ruleOf(whole.recurrence)?.count;
    final past = count == null
        ? 0
        : await api.countBefore(calendar, event, cut);
    final rules = _rules(
      whole,
      moved.from(cut),
      days: moved.days,
      allDay: moved.allDay,
    );
    await api.insert(
      calendar,
      patched(const {}, {
        for (final name in _copied) name: ?json[name],
        ...moved.times(cut, whole.timeZone),
        'recurrence': count == null
            ? rules
            : mapRules(rules, (rule) => rule.withCount(count - past)),
        ...fields,
        'id': newId,
      }),
      tellGuests: tellGuests,
    );
    return _wide([like(ChangeKind.delete, newId), await _shorten(api, json)]);
  }

  // Ends the series [json] before the cut. Returns what takes that back.
  Future<Change> _shorten(CalendarApi api, Json json) async {
    final whole = read(json);
    await _patch(api, {
      'recurrence': mapRules(
        whole.recurrence,
        (rule) => rule.before(cut, allDay: whole.allDay),
      ),
    });
    return like(ChangeKind.series, event, {
      'fields': presentFields(json, const ['recurrence']),
    });
  }
}
