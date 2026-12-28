import 'dart:convert';

import 'package:google_calendar_client/core/event.dart';

// The finance scripts put this in the text of the events they keep, as they
// write them through the command `calendar` and not as an Android app.
final _duty = RegExp(r'\[finanse-duty id=.+? v=\w+\]');

/// The things to do among [events], as the JSON that `KeepEventsProvider.kt`
/// gives the owner's other apps: what an app or a script of his keeps here,
/// with nothing about any other event. [readAt] is when Google was last read,
/// [signedIn] whether there is an account to read.
String sharedTasks(
  Iterable<CalEvent> events, {
  required DateTime? readAt,
  required bool signedIn,
}) => jsonEncode({
  'readAt': readAt?.toIso8601String(),
  'signedIn': signedIn,
  'events': [
    for (final event in events)
      if (event.origin != null ||
          _duty.hasMatch('${event.json['description']}'))
        {
          'summary': ?event.json['summary'],
          'description': ?event.json['description'],
          'start': event.json['start'],
          'end': event.json['end'],
          if (event.origin case (:final app, :final id))
            'extendedProperties': {
              'private': {'keptBy': app, 'keptId': id},
            },
        },
  ],
});
