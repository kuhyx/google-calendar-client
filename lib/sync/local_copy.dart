import 'dart:convert';

import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/sync/change.dart';
import 'package:google_calendar_client/sync/shared_tasks.dart';

/// All the app shows without asking Google, kept on this device.
class LocalCopy {
  /// Keeps what was read in [cache] and what is still to be sent in
  /// [outbox], so that losing the first does not lose the second.
  new({required this.cache, required this.outbox, this.tasks});

  /// Where the copy of Google's calendars is.
  final TextStore cache;

  /// Where the unsent changes and the choices made on this device are.
  final TextStore outbox;

  /// Where the things to do are for the owner's other apps, on a device that
  /// has such apps. It is made from the other two, and never read here.
  final TextStore? tasks;

  /// The calendars by account.
  final calendars = <String, List<CalendarInfo>>{};

  /// Google's settings by account.
  final settings = <String, Json>{};

  /// The events as Google last sent them.
  List<CalEvent> events = [];

  /// When all of it was last read.
  DateTime? readAt;

  /// What Google does not know yet, in the order it was done.
  final changes = <Change>[];

  /// What went wrong for good, in words, such as a change Google refused.
  final notices = <String>[];

  /// The calendars switched on or off here, by [key].
  final shown = <String, bool>{};

  /// The name of the view used last.
  String view = '';

  /// Names a calendar in [shown].
  static String key(String account, String calendar) => '$account $calendar';

  static Future<Json> _read(TextStore store) async =>
      jsonDecode(await store.read() ?? '{}') as Json;

  /// Reads both files. Throws a [FormatException] when one is broken, after
  /// it read the other.
  Future<void> load() async {
    try {
      _loadOutbox(await _read(outbox));
    } finally {
      _loadCache(await _read(cache));
    }
  }

  void _loadOutbox(Json json) {
    changes.addAll([
      for (final change in (json['changes'] ?? <dynamic>[]) as List)
        Change.fromJson(change as Json),
    ]);
    notices.addAll(((json['notices'] ?? <dynamic>[]) as List).cast());
    shown.addAll(((json['shown'] ?? <String, dynamic>{}) as Json).cast());
    view = (json['view'] ?? '') as String;
  }

  void _loadCache(Json json) {
    readAt = DateTime.tryParse('${json['readAt']}');
    final accounts = (json['accounts'] ?? <String, dynamic>{}) as Json;
    for (final MapEntry(key: account, :value) in accounts.entries) {
      final kept = value as Json;
      calendars[account] = [
        for (final calendar in kept['calendars'] as List)
          CalendarInfo(account, calendar as Json),
      ];
      settings[account] = kept['settings'] as Json;
      for (final MapEntry(key: calendar, :value)
          in (kept['events'] as Json).entries) {
        events.addAll([
          for (final event in value as List)
            CalEvent(account, calendar, event as Json),
        ]);
      }
    }
  }

  /// Keeps what was read from Google.
  Future<void> saveCache() {
    final kept = <String, Json>{
      for (final MapEntry(key: account, :value) in calendars.entries)
        account: {
          'calendars': [for (final calendar in value) calendar.json],
          'settings': settings[account] ?? const <String, dynamic>{},
          'events': <String, dynamic>{},
        },
    };
    for (final event in events) {
      final account = kept[event.account]!['events'] as Json;
      ((account[event.calendar] ??= <Json>[]) as List).add(event.json);
    }
    return cache.write(
      jsonEncode({'readAt': readAt?.toIso8601String(), 'accounts': kept}),
    );
  }

  /// The events with the unsent changes laid over them; what repeats goes on
  /// until [end].
  List<CalEvent> changed(DateTime end) =>
      changes.fold(events, (events, change) => change.applyTo(events, end));

  /// Writes the things to do among [events], what is shown now, for the
  /// owner's other apps. [signedIn] is whether there is an account to read.
  Future<void> saveTasks(
    List<CalEvent> events, {
    required bool signedIn,
  }) async => await tasks?.write(
    sharedTasks(events, readAt: readAt, signedIn: signedIn),
  );

  /// Keeps the unsent changes and the choices.
  Future<void> saveOutbox() => outbox.write(
    jsonEncode({
      'changes': changes,
      'notices': notices,
      'shown': shown,
      'view': view,
    }),
  );

  /// Takes [change] into the copy, now that Google did it and sent [answer].
  void fold(Change change, Json? answer, DateTime horizon) {
    events = [
      for (final event in change.applyTo(events, horizon))
        if (answer != null && change.isOne(event, answer))
          CalEvent(event.account, event.calendar, {
            ...answer,
            // Google leaves the rules out of the days of a series.
            'recurrence': ?event.json['recurrence'],
          })
        else
          event,
    ];
  }

  /// Replaces the events of [calendar] that touch [from] to [to] with
  /// [fresh], or all of them with [whole].
  void replace(
    CalendarInfo calendar,
    List<CalEvent> fresh, {
    required DateTime from,
    required DateTime to,
    required bool whole,
  }) {
    final read = {for (final event in fresh) event.id};
    events = [
      for (final event in events)
        if (event.account != calendar.account ||
            event.calendar != calendar.id ||
            (!whole && !event.touches(from, to) && !read.contains(event.id)))
          event,
      ...fresh,
    ];
  }

  /// Takes the new list of [account]'s calendars; events of those no longer
  /// in it go.
  void list(String account, List<CalendarInfo> fresh) {
    calendars[account] = fresh;
    final ids = {for (final calendar in fresh) calendar.id};
    events = [
      for (final event in events)
        if (event.account != account || ids.contains(event.calendar)) event,
    ];
  }

  /// Forgets all about [account].
  void forget(String account) {
    calendars.remove(account);
    settings.remove(account);
    events = [
      for (final event in events)
        if (event.account != account) event,
    ];
    changes.removeWhere((change) => change.account == account);
    shown.removeWhere((key, _) => key.startsWith('$account '));
  }
}
