import 'dart:convert';

import 'package:google_calendar_client/core/event.dart';

/// The things to do among [events], as the JSON that `KeepEventsProvider.kt`
/// gives the owner's other apps: what an app or a script of his keeps here,
/// and the days he chose for it, with nothing of any other event. [readAt] is
/// when Google was last read, [signedIn] whether there is an account to read.
String sharedTasks(
  Iterable<CalEvent> events, {
  required DateTime? readAt,
  required bool signedIn,
}) => jsonEncode({
  'readAt': readAt?.toIso8601String(),
  'signedIn': signedIn,
  'events': [
    for (final event in events)
      if (event.taskId != null)
        {
          'summary': ?event.json['summary'],
          'description': ?event.json['description'],
          'start': event.json['start'],
          'end': event.json['end'],
          if ({
                if (event.origin case (:final app, :final id)) ...{
                  'keptBy': app,
                  'keptId': id,
                },
                ...event.chosen,
              }
              case final own when own.isNotEmpty)
            'extendedProperties': {'private': own},
        },
  ],
});
