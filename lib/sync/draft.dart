import 'dart:math';

import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/sync/change.dart';
import 'package:google_calendar_client/sync/shift.dart';

/// Which days of a repeating event an edit is about.
enum Scope {
  /// Only the one that was opened.
  one,

  /// That one and all after it.
  following,

  /// All of them.
  all,
}

/// What the user typed about an event.
class Draft {
  /// An event in [calendar] with these values.
  const new({
    required this.calendar,
    required this.start,
    required this.end,
    this.title = '',
    this.allDay = false,
    this.recurrence = const [],
    this.location = '',
    this.description = '',
    this.colorId,
    this.guests = const [],
    this.reminders,
    this.origin,
    this.trip = '',
  });

  /// What [event] of [calendar] is now.
  factory of(CalEvent event, CalendarInfo calendar) => Draft(
    calendar: calendar,
    start: event.start,
    end: event.end,
    title: (event.json['summary'] ?? '') as String,
    allDay: event.allDay,
    recurrence: event.recurrence,
    location: event.location,
    description: event.description,
    colorId: event.colorId,
    guests: event.guests,
    trip: event.trip,
  );

  /// What another app asks to add, in [calendar]. When it is [app] that keeps
  /// the event up to date, the event says so.
  factory handed(Handed event, CalendarInfo calendar, {String? app}) => Draft(
    calendar: calendar,
    start: event.start,
    end: event.end,
    title: event.title,
    allDay: event.allDay,
    recurrence: event.recurrence,
    location: event.location,
    description: event.description,
    origin: app == null ? null : (app: app, id: event.id),
    trip: event.trip,
  );

  /// The same event with what the app that keeps it says of it now.
  Draft saying(Handed event) => Draft(
    calendar: calendar,
    start: event.start,
    end: event.end,
    title: event.title,
    allDay: event.allDay,
    location: event.location,
    description: event.description,
    colorId: colorId,
    guests: guests,
    trip: event.trip,
  );

  /// The calendar it is in.
  final CalendarInfo calendar;

  /// When it starts, in local time.
  final DateTime start;

  /// When it ends; midnight after the last day of [allDay].
  final DateTime end;

  /// What it is called.
  final String title;

  /// Whether it takes whole days.
  final bool allDay;

  /// The rules it repeats by.
  final List<String> recurrence;

  /// Where it is.
  final String location;

  /// Its text.
  final String description;

  /// Its own colour, if not the calendar's.
  final String? colorId;

  /// Who is invited, as Google writes attendees.
  final List<Json> guests;

  /// The new reminders, as Google names them; null leaves them as they are.
  final Json? reminders;

  /// The other app that keeps it up to date, and its own name for it.
  final ({String app, String id})? origin;

  /// The trip it is, as the link of a `TripRoute`; empty when it is none.
  final String trip;

  /// The fields in which this differs from [old], as Google names them.
  Json _fields(Draft old, String? zone) => {
    if (title != old.title) 'summary': _orNull(title),
    if (location != old.location) 'location': _orNull(location),
    if (description != old.description) 'description': _orNull(description),
    if (colorId != old.colorId) 'colorId': colorId,
    if (_mails(guests) != _mails(old.guests)) 'attendees': guests,
    if (!_sameTime(old)) ...{
      'start': timeJson(start, allDay: allDay, zone: zone),
      'end': timeJson(end, allDay: allDay, zone: zone),
    },
    if (recurrence.join() != old.recurrence.join())
      'recurrence': recurrence.isEmpty ? null : recurrence,
    'reminders': ?reminders,
    if (origin != null || trip != old.trip)
      'extendedProperties': {
        'private': {
          if (origin case (:final app, :final id)) ...{
            'keptBy': app,
            'keptId': id,
          },
          if (trip != old.trip) ...{
            for (final key in _pieces(old.trip).keys) key: null,
            ..._pieces(trip),
          },
        },
      },
  };

  // Google cuts a value after 1024 characters without a word.
  static Map<String, String> _pieces(String trip) => {
    for (var i = 0; i * 1024 < trip.length; i++)
      'trip$i': trip.substring(i * 1024, min((i + 1) * 1024, trip.length)),
  };

  bool _sameTime(Draft old) =>
      start == old.start && end == old.end && allDay == old.allDay;

  static String? _orNull(String text) => text.isEmpty ? null : text;

  static String _mails(List<Json> guests) =>
      guests.map((guest) => guest['email']).join(' ');
}

const _letters = '0123456789abcdefghijklmnopqrstuv';

/// A new id in the letters Google allows.
String newId() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 26; i++) _letters[random.nextInt(_letters.length)],
  ].join();
}

/// What adds [draft] as a new event.
List<Change> adding(Draft draft, {required bool tellGuests}) {
  final calendar = draft.calendar;
  final id = newId();
  final blank = Draft(calendar: calendar, start: DateTime(0), end: DateTime(0));
  return [
    Change(
      kind: ChangeKind.insert,
      account: calendar.account,
      calendar: calendar.id,
      event: id,
      title: draft.title,
      tellGuests: tellGuests,
      data: {
        'event': patched({'id': id}, draft._fields(blank, calendar.timeZone)),
      },
      inverse: [
        Change(
          kind: ChangeKind.delete,
          account: calendar.account,
          calendar: calendar.id,
          event: id,
          title: draft.title,
          tellGuests: tellGuests,
        ),
      ],
    ),
  ];
}

Change _change(
  CalEvent event,
  ChangeKind kind, {
  required bool tellGuests,
  String? id,
  String? calendar,
  Json data = const {},
  List<Change> inverse = const [],
}) => Change(
  kind: kind,
  account: event.account,
  calendar: calendar ?? event.calendar,
  event: id ?? event.id,
  title: event.title,
  tellGuests: tellGuests,
  data: data,
  inverse: inverse,
);

/// What turns [event], now in [from], into [draft]; nothing when they are
/// the same.
List<Change> editing(
  CalEvent event,
  CalendarInfo from,
  Draft draft,
  Scope scope, {
  required bool tellGuests,
}) {
  final old = Draft.of(event, from);
  final zone = event.timeZone ?? from.timeZone;
  final fields = draft._fields(old, zone);
  final to = draft.calendar.id;
  if (scope != Scope.one || fields.containsKey('recurrence')) {
    if (fields.isEmpty) return const [];
    fields
      ..remove('start')
      ..remove('end');
    final following = scope == Scope.following;
    return [
      _change(
        event,
        following ? ChangeKind.split : ChangeKind.series,
        id: event.series,
        tellGuests: tellGuests,
        data: {
          'fields': fields,
          if (!draft._sameTime(old))
            'shift': Shift.between(
              event.originalStart,
              start: draft.start,
              end: draft.end,
              allDay: draft.allDay,
            ).toJson(),
          if (following) ...{
            'cut': event.originalStart.toIso8601String(),
            'newId': newId(),
          },
        },
      ),
    ];
  }
  return [
    if (to != event.calendar)
      _change(
        event,
        ChangeKind.move,
        tellGuests: tellGuests,
        data: {'to': to},
        inverse: [
          _change(
            event,
            ChangeKind.move,
            calendar: to,
            tellGuests: tellGuests,
            data: {'to': event.calendar},
          ),
        ],
      ),
    if (fields.isNotEmpty)
      _change(
        event,
        ChangeKind.patch,
        calendar: to,
        tellGuests: tellGuests,
        data: {'fields': fields},
        inverse: [
          _change(
            event,
            ChangeKind.patch,
            calendar: to,
            tellGuests: tellGuests,
            data: {'fields': presentFields(event.json, fields.keys)},
          ),
        ],
      ),
  ];
}

/// What deletes [event].
List<Change> removing(CalEvent event, Scope scope, {required bool tellGuests}) {
  if (scope == Scope.following) {
    return [
      _change(
        event,
        ChangeKind.truncate,
        id: event.series,
        tellGuests: tellGuests,
        data: {'cut': event.originalStart.toIso8601String()},
      ),
    ];
  }
  final id = scope == Scope.all ? event.series : null;
  return [
    _change(
      event,
      ChangeKind.delete,
      id: id,
      tellGuests: tellGuests,
      inverse: [
        _change(
          event,
          ChangeKind.restore,
          id: id,
          tellGuests: tellGuests,
          data: {if (id == null) 'event': event.json},
        ),
      ],
    ),
  ];
}

/// What says [answer], in Google's word, to the invitation [event] through
/// [calendar], which is its calendar as the answering account has it.
List<Change> answering(
  CalEvent event,
  CalendarInfo calendar,
  String answer,
  Scope scope,
) => [
  Change(
    kind: ChangeKind.answer,
    account: calendar.account,
    calendar: calendar.id,
    event: (scope == Scope.all ? event.series : null) ?? event.id,
    title: event.title,
    // Of a guest's answer only the organizer hears. One who has no Google
    // calendar hears of it in no other way.
    tellGuests: event.invitation?['organizer'] != true,
    data: {'answer': answer},
  ),
];
