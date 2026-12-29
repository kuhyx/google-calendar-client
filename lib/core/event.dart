import 'package:google_calendar_client/core/place.dart';

/// A decoded JSON object, as Google sends it.
typedef Json = Map<String, dynamic>;

/// Midnight at the start of [time]'s day.
DateTime dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

/// Midnight [days] days after [day]; also right when the clocks change.
DateTime addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

/// The number of calendar days from [from] to [to].
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

String _two(int number) => '$number'.padLeft(2, '0');

/// [day] as Google writes dates: 2026-12-23.
String dateText(DateTime day) =>
    '${'${day.year}'.padLeft(4, '0')}-${_two(day.month)}-${_two(day.day)}';

/// A calendar of the user's list.
class CalendarInfo {
  /// Reads the calendarList entry [json] of [account].
  const new(this.account, this.json);

  /// The Google account it is listed in.
  final String account;

  /// The entry as Google sent it.
  final Json json;

  /// Google's id of the calendar.
  String get id => json['id'] as String;

  /// The name the user sees.
  String get name =>
      (json['summaryOverride'] ?? json['summary'] ?? id) as String;

  /// The colour of its events, as ARGB.
  int get color => parseColor(json['backgroundColor'] as String?);

  /// Whether Google Calendar shows it.
  bool get selected => json['selected'] == true;

  /// Whether this is the account's own calendar.
  bool get primary => json['primary'] == true;

  /// Whether the user may change its events.
  bool get writable => const {'writer', 'owner'}.contains(json['accessRole']);

  /// The IANA name of its time zone.
  String get timeZone => (json['timeZone'] ?? 'UTC') as String;
}

/// Each of [calendars] once, by its id. Of one that two accounts have it is
/// the copy that may be changed.
Map<String, CalendarInfo> onceEach(Iterable<CalendarInfo> calendars) {
  final once = <String, CalendarInfo>{};
  for (final calendar in calendars) {
    final other = once[calendar.id];
    if (other == null || (calendar.writable && !other.writable)) {
      once[calendar.id] = calendar;
    }
  }
  return once;
}

/// `#rrggbb` as ARGB; Google's blue when there is none.
int parseColor(String? text) =>
    0xFF000000 | int.parse((text ?? '#4285f4').substring(1), radix: 16);

/// The colours an event can have of its own: Google's id, name and ARGB.
const eventColors = {
  '11': ('Tomato', 0xFFD50000),
  '4': ('Flamingo', 0xFFE67C73),
  '6': ('Tangerine', 0xFFF4511E),
  '5': ('Banana', 0xFFF6BF26),
  '2': ('Sage', 0xFF33B679),
  '10': ('Basil', 0xFF0B8043),
  '7': ('Peacock', 0xFF039BE5),
  '9': ('Blueberry', 0xFF3F51B5),
  '1': ('Lavender', 0xFF7986CB),
  '3': ('Grape', 0xFF8E24AA),
  '8': ('Graphite', 0xFF616161),
};

/// The local time that [time], a `start` or `end` of Google's, stands for.
DateTime parseTime(Json time) => time['date'] == null
    ? DateTime.parse(time['dateTime'] as String).toLocal()
    : DateTime.parse(time['date'] as String);

/// [time] as Google wants it. All three keys are always there, because a
/// patch keeps what it does not name.
Json timeJson(DateTime time, {required bool allDay, String? zone}) => {
  'date': allDay ? dateText(time) : null,
  'dateTime': allDay ? null : time.toUtc().toIso8601String(),
  'timeZone': allDay ? null : zone,
};

// The finance scripts put this in the text of the events they keep, as they
// write them through the command `calendar` and not as an Android app.
final _duty = RegExp(r'\[finanse-duty id=(.+?) v=\w+\]');

/// The days that the owner can choose in his to-do app, and where Google keeps
/// them on the event: the first day for it and the last one.
const chosenDays = {'starts': 'myStarts', 'deadline': 'myDeadline'};

/// One event, or one day of a repeating one.
class CalEvent {
  /// Reads the event [json] of [calendar] in [account].
  new(this.account, this.calendar, this.json);

  /// The Google account it was read from.
  final String account;

  /// The id of its calendar.
  final String calendar;

  /// The event as Google sent it, with unsent changes laid over it.
  final Json json;

  Json get _start => json['start'] as Json;

  /// Google's id of the event.
  String get id => json['id'] as String;

  /// What it is called.
  String get title => switch (json['summary']) {
    final String text when text.isNotEmpty => text,
    // Calendars that only share busy times name nothing.
    _ => json['visibility'] == 'private' ? 'Busy' : '(No title)',
  };

  /// Whether it takes whole days.
  bool get allDay => _start['date'] != null;

  /// When it starts, in local time.
  late final DateTime start = parseTime(_start);

  /// When it ends, in local time; midnight after the last day of [allDay].
  late final DateTime end = parseTime(json['end'] as Json);

  /// The time zone it was made in.
  String? get timeZone => _start['timeZone'] as String?;

  /// Whether it stands in the row above the hours.
  bool get spansDays => allDay || end.difference(start).inHours >= 24;

  /// The id of the repeating event this is one day of.
  String? get series => json['recurringEventId'] as String?;

  /// When this day of the series was before anyone moved it.
  DateTime get originalStart => switch (json['originalStartTime']) {
    final Json time => parseTime(time),
    _ => start,
  };

  /// The rules of a repeating event. The app also gives them to its days.
  List<String> get recurrence => [
    ...?(json['recurrence'] as List<dynamic>?)?.cast<String>(),
  ];

  /// The other app that keeps this event up to date, and its own name for it.
  ({String app, String id})? get origin => switch (json['extendedProperties']) {
    {'private': {'keptBy': final String app, 'keptId': final String id}} => (
      app: app,
      id: id,
    ),
    _ => null,
  };

  /// What the owner's to-do app calls it: the app that keeps it and that app's
  /// name for it. Null for an event that is nothing to do.
  String? get taskId => switch (origin) {
    (:final app, :final id) => '$app/$id',
    null => switch (_duty.firstMatch(description)) {
      final duty? => 'finanse-duty/${duty[1]}',
      null => null,
    },
  };

  /// The days its owner chose in his to-do app, by the names in [chosenDays].
  Map<String, String> get chosen => switch (json['extendedProperties']) {
    {'private': final Json own} => {
      for (final name in chosenDays.values)
        if (own[name] case final String day) name: day,
    },
    _ => const {},
  };

  /// The trip it is, as the link of a `TripRoute`; empty when it is none.
  String get trip => switch (json['extendedProperties']) {
    {'private': final Json own} => [
      for (var i = 0; own['trip$i'] is String; i++) own['trip$i'] as String,
    ].join(),
    _ => '',
  };

  /// Whether it is part of something that repeats.
  bool get repeats => series != null || recurrence.isNotEmpty;

  /// Where it is, as Google keeps it.
  String get location => (json['location'] ?? '') as String;

  /// Where it is, to show it.
  EventPlace get place => readPlace(location);

  /// The text of the event, HTML as Google keeps it.
  String get description => (json['description'] ?? '') as String;

  /// The id of its own colour in [eventColors].
  String? get colorId => json['colorId'] as String?;

  /// The people invited, the user included.
  List<Json> get guests => [
    ...?(json['attendees'] as List<dynamic>?)?.cast<Json>(),
  ];

  /// The invitation of the one whose calendar it is in, if there is one.
  Json? get invitation =>
      guests.where((guest) => guest['self'] == true).firstOrNull;

  /// What the user said to the [invitation], in Google's word.
  String get answer =>
      (invitation?['responseStatus'] ?? 'needsAction') as String;

  /// The [guests] once the user said [answer] to the [invitation].
  List<Json> answered(String answer) => [
    for (final guest in guests)
      if (guest['self'] == true)
        {...guest, 'responseStatus': answer}
      else
        guest,
  ];

  /// Whether the user said no to it.
  bool get declined => answer == 'declined';

  /// Whether anyone but the user is invited.
  bool get hasGuests => guests.any((guest) => guest['self'] != true);

  /// The video call.
  String? get call => json['hangoutLink'] as String?;

  /// Whether a part of it falls into [from] to [to].
  bool touches(DateTime from, DateTime to) =>
      start.isBefore(to) &&
      (end.isAfter(from) || (start == end && !start.isBefore(from)));
}

/// [json] with [changes] laid over it the way a PATCH does: null takes a
/// value away, and objects are merged.
Json patched(Json json, Json changes) {
  final result = {...json};
  for (final MapEntry(:key, :value) in changes.entries) {
    final old = result[key];
    if (value == null) {
      result.remove(key);
    } else if (value is Json) {
      result[key] = patched(old is Json ? old : const {}, value);
    } else {
      result[key] = value;
    }
  }
  return result;
}
