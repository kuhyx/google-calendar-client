import 'dart:io';

import 'package:google_calendar_client/site/made_up_google.dart';
import 'package:http/http.dart' as http;

/// Serves a made-up Google with a full calendar, to try the app on:
///
///     dart run tool/demo.dart
///     GCAL_SERVER=http://127.0.0.1:8099 GCAL_PROFILE=demo flutter run -d linux
///
/// Signing in there needs no password.
Future<void> main(List<String> arguments) async {
  final google = _filled();
  final server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    int.parse(arguments.firstOrNull ?? '8099'),
  );
  stdout.writeln('Made-up Google on http://127.0.0.1:${server.port}');
  await for (final request in server) {
    final uri = request.requestedUri;
    if (uri.queryParameters.containsKey('code_challenge')) {
      final who = uri.queryParameters['login_hint'] ?? 'demo@example.com';
      await request.response.redirect(google.agree(uri, who));
      continue;
    }
    if (!{
      'calendar',
      'token',
      'revoke',
    }.contains(uri.pathSegments.firstOrNull)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      continue;
    }
    final asked = http.Request(request.method, uri);
    request.headers.forEach((name, values) {
      asked.headers[name] = values.join(',');
    });
    asked.bodyBytes = await request.fold(<int>[], (all, part) => all + part);
    final answer = await google.handle(asked);
    request.response.statusCode = answer.statusCode;
    answer.headers.forEach(request.response.headers.set);
    request.response.add(answer.bodyBytes);
    await request.response.close();
  }
}

FakeGoogle _filled() {
  const me = 'demo@example.com';
  final google = FakeGoogle()
    ..addAccount(me)
    ..addAccount('second@example.com')
    ..addCalendar(me, 'family', name: 'Family', color: '#0b8043')
    ..addCalendar(me, 'work', name: 'Work', color: '#f4511e')
    ..addCalendar(
      me,
      'holidays',
      name: 'Holidays in Poland',
      color: '#7986cb',
      role: 'reader',
    );
  final now = DateTime.now();
  final monday = now.day - now.weekday + 1;
  var number = 0;
  void add(
    String calendar,
    String title,
    int day,
    double hour,
    double hours, {
    String? rule,
    Map<String, dynamic> more = const {},
  }) {
    DateTime at(double hour) =>
        DateTime(now.year, now.month, monday + day, 0, (hour * 60).round());
    google.addEvent(
      me,
      calendar,
      'demo${number++}',
      title: title,
      start: at(hour),
      end: at(hour + hours),
      allDay: hours >= 24,
      recurrence: rule == null ? null : ['RRULE:$rule'],
      more: more,
    );
  }

  const workdays = 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR';
  add('work', 'Stand-up', 0, 9, 0.25, rule: workdays);
  add('work', 'Planning', 0, 10, 1.5);
  add(
    'work',
    'Review',
    2,
    14,
    1,
    more: {
      'location': 'Room 4',
      'hangoutLink': 'https://meet.google.com/demo',
      'description': 'Notes are <a href="https://example.com/notes">here</a>.',
      'attendees': [
        {'email': me, 'self': true, 'responseStatus': 'accepted'},
        {'email': 'ann@example.com', 'displayName': 'Ann', 'organizer': true},
      ],
    },
  );
  add('work', 'Call with Bob', 2, 14.5, 1);
  add(me, 'Gym', 1, 18, 1.5, rule: 'FREQ=WEEKLY;BYDAY=TU,TH');
  add(
    me,
    'Dentist',
    3,
    8.5,
    0.75,
    more: {'location': 'Długa 5 https://maps.google.com/?q=50.06773,19.93775'},
  );
  add(me, 'Concert', 4, 21, 4, more: {'colorId': '3'});
  add('family', 'Dinner at home', 6, 17, 2, rule: 'FREQ=WEEKLY;BYDAY=SU');
  add('family', 'Trip to the mountains', 4, 0, 72);
  add('holidays', 'Holiday', 8, 0, 24);
  return google;
}
