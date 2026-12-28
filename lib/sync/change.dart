import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:google_calendar_client/sync/shift.dart';

/// What a [Change] does to an event.
enum ChangeKind {
  /// Adds one.
  insert,

  /// Changes fields of one event, or of one day of a repeating one.
  patch,

  /// Deletes one, one day of a repeating one, or a whole series.
  delete,

  /// Brings a deleted one back.
  restore,

  /// Puts one into another calendar.
  move,

  /// Says whether the user comes, to one event or to a whole series.
  answer,

  /// Changes every day of a repeating event.
  series,

  /// Changes one day of a repeating event and all after it.
  split,

  /// Deletes one day of a repeating event and all after it.
  truncate,
}

/// One edit, kept until Google has it and shown as if it had it already.
class Change {
  /// Does [kind] to [event].
  const new({
    required this.kind,
    required this.account,
    required this.calendar,
    required this.event,
    required this.title,
    this.data = const {},
    this.tellGuests = false,
    this.group = 0,
    this.inverse = const [],
  });

  /// Reads what [toJson] wrote.
  factory fromJson(Json json) => Change(
    kind: ChangeKind.values.byName(json['kind'] as String),
    account: json['account'] as String,
    calendar: json['calendar'] as String,
    event: json['event'] as String,
    title: json['title'] as String,
    data: json['data'] as Json,
    tellGuests: json['tellGuests'] as bool,
  );

  /// What it does.
  final ChangeKind kind;

  /// The Google account.
  final String account;

  /// The id of the calendar.
  final String calendar;

  /// The id of the event; for the last three kinds, of the whole series.
  final String event;

  /// The event's title, to talk about it.
  final String title;

  /// What [kind] needs: `event`, `fields`, `to`, `answer`, `shift`, `cut` or
  /// `newId`.
  final Json data;

  /// Whether Google writes the guests about it.
  final bool tellGuests;

  /// Changes made by one tap share this number.
  final int group;

  /// What takes it back, where that is known before it is sent.
  final List<Change> inverse;

  /// The values it sets, by the name of the field.
  Json get fields => (data['fields'] ?? const <String, dynamic>{}) as Json;

  /// What the user says to an invitation, in Google's word.
  String get answer => data['answer'] as String;

  /// The new times, if they change.
  Shift? get shift => switch (data['shift']) {
    final Json shift => Shift.fromJson(shift),
    _ => null,
  };

  /// The first day a [ChangeKind.split] or [ChangeKind.truncate] is about.
  DateTime get cut => DateTime.parse(data['cut'] as String);

  /// For the outbox.
  Json toJson() => {
    'kind': kind.name,
    'account': account,
    'calendar': calendar,
    'event': event,
    'title': title,
    'data': data,
    'tellGuests': tellGuests,
  };

  /// The same change, made by the tap [group].
  Change inGroup(int group) => like(kind, event, data, group);

  /// Another [kind] of change to [event] of the same calendar.
  Change like(
    ChangeKind kind,
    String event, [
    Json data = const {},
    int group = 0,
  ]) => Change(
    kind: kind,
    account: account,
    calendar: calendar,
    event: event,
    title: title,
    data: data,
    tellGuests: tellGuests,
    group: group,
    inverse: inverse,
  );

  /// The event [json] of the same calendar.
  CalEvent read(Json json) => CalEvent(account, calendar, json);

  bool _isOne(CalEvent other) =>
      other.account == account &&
      other.calendar == calendar &&
      other.id == event;

  /// Whether [other] is the event that Google sent as [answer].
  bool isOne(CalEvent other, Json answer) =>
      other.account == account && other.id == answer['id'];

  bool _isPart(CalEvent other) =>
      _isOne(other) ||
      (other.account == account &&
          other.calendar == calendar &&
          other.series == event);

  /// [events] as they are after this change. A repeating event is worked out
  /// up to [horizon].
  List<CalEvent> applyTo(List<CalEvent> events, DateTime horizon) {
    switch (kind) {
      case ChangeKind.insert:
        final fresh = read(data['event'] as Json);
        return [
          for (final other in events)
            if (!_isPart(other)) other,
          ..._days(fresh, horizon),
        ];
      case ChangeKind.patch:
        return [
          for (final other in events)
            if (_isOne(other)) read(patched(other.json, fields)) else other,
        ];
      case ChangeKind.delete:
        return [
          for (final other in events)
            if (!_isPart(other)) other,
        ];
      case ChangeKind.restore:
        return [
          for (final other in events)
            if (!_isOne(other)) other,
          if (data['event'] case final Json json) read(json),
        ];
      case ChangeKind.move:
        final to = data['to'] as String;
        return [
          for (final other in events)
            if (_isOne(other)) CalEvent(account, to, other.json) else other,
        ];
      case ChangeKind.answer:
        // Another account may show the same calendar: its copy changes too.
        return [
          for (final other in events)
            if (other.calendar == calendar &&
                (other.id == event || other.series == event))
              CalEvent(other.account, calendar, {
                ...other.json,
                'attendees': other.answered(answer),
              })
            else
              other,
        ];
      case ChangeKind.series:
        return _change(events, _isPart, event, horizon);
      case ChangeKind.split:
        return _change(
          events,
          (other) => _isPart(other) && !other.originalStart.isBefore(cut),
          data['newId'] as String,
          horizon,
        );
      case ChangeKind.truncate:
        return [
          for (final other in events)
            if (!_isPart(other) || other.originalStart.isBefore(cut)) other,
        ];
    }
  }

  // The days of the repeating event that [fresh] describes.
  List<CalEvent> _days(CalEvent fresh, DateTime horizon) {
    final rule = ruleOf(fresh.recurrence);
    if (rule == null) return [fresh];
    final shift = Shift.between(
      fresh.start,
      start: fresh.start,
      end: fresh.end,
      allDay: fresh.allDay,
    );
    return [
      for (final start in rule.starts(fresh.start, horizon))
        _day(fresh.json, fresh.id, shift.times(start, fresh.timeZone)),
    ];
  }

  // One day of [series], at [times].
  CalEvent _day(Json json, String series, Json times) {
    final clean = patched(const {}, times);
    final start = parseTime(clean['start'] as Json);
    final allDay = (clean['start'] as Json)['date'] != null;
    return read({
      ...json,
      ...clean,
      'id': dayId(series, start, allDay: allDay),
      'recurringEventId': series,
      'originalStartTime': clean['start'],
    });
  }

  List<CalEvent> _change(
    List<CalEvent> events,
    bool Function(CalEvent) mine,
    String series,
    DateTime horizon,
  ) {
    // Times and rules belong to the series, not to each of its days.
    final values = {...fields}
      ..remove('start')
      ..remove('end')
      ..remove('recurrence');
    final moved = shift;
    final changed = [
      for (final other in events.where(mine))
        if (moved == null && series == event)
          read(patched(other.json, values))
        else
          _day(
            patched(other.json, values),
            series,
            moved?.times(other.start, other.timeZone) ??
                presentFields(other.json, const ['start', 'end']),
          ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final others = events.where((other) => !mine(other));
    if (!fields.containsKey('recurrence') || changed.isEmpty) {
      return [...others, ...changed];
    }
    final first = read(
      {...changed.first.json, 'id': series, 'recurrence': fields['recurrence']}
        ..removeWhere(
          (key, _) => key == 'recurringEventId' || key == 'originalStartTime',
        ),
    );
    return [...others, ..._days(first, horizon)];
  }
}
