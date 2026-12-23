import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/site/made_up_google.dart';
import 'package:http/http.dart' as http;

const me = 'me@x.pl';

Matcher failure(String message, {bool transient = false}) => throwsA(
  isA<ApiException>()
      .having((e) => '$e', 'message', message)
      .having((e) => e.transient, 'transient', transient),
);

void main() {
  late FakeGoogle google;
  late CalendarApi api;
  final seen = <bool>[];
  final from = DateTime(2026, 12);
  final to = DateTime(2027);

  setUp(() {
    google = FakeGoogle()..addAccount(me);
    seen.clear();
    api = CalendarApi(
      client: google.client,
      base: Uri.parse('https://google.test'),
      token: ({fresh = false}) async {
        seen.add(fresh);
        return '$me/1';
      },
    );
  });

  void add(String id, int day, {List<String>? recurrence}) => google.addEvent(
    me,
    me,
    id,
    title: id,
    start: DateTime(2026, 12, day, 9),
    end: DateTime(2026, 12, day, 10),
    recurrence: recurrence,
  );

  test('the calendars and settings are read', () async {
    expect((await api.calendars()).single['id'], me);
    expect(await api.settings(), {
      'weekStart': '1',
      'format24HourTime': 'true',
    });
  });

  test('a calendar Google lost does not hide the others', () async {
    google
      ..addCalendar(me, 'before', name: 'Before')
      ..addCalendar(me, 'lost', name: 'Lost', role: 'none')
      ..addCalendar(me, 'after', name: 'After');
    Future<List<Object?>> ids() async => [
      for (final one in await api.calendars()) one['id'],
    ];
    expect(await ids(), [me, 'before', 'after']);
    google.offline = true;
    await expectLater(api.calendars(), throwsA(isA<ApiException>()));
  });

  test('all pages of the events are read', () async {
    google.pageSize = 2;
    add('daily', 1, recurrence: ['RRULE:FREQ=DAILY;COUNT=4']);
    add('once', 2);
    final events = await api.events(me, from, to);
    expect(events, hasLength(5));
    expect(events.first['recurringEventId'], 'daily');
    expect(await api.rules(me, from, to), {
      'daily': ['RRULE:FREQ=DAILY;COUNT=4'],
    });
    expect(await api.countBefore(me, 'daily', DateTime(2026, 12, 3, 9)), 2);
  });

  test('a new access token is asked for once', () async {
    var first = true;
    google.meddle = (_) {
      if (!first) return null;
      first = false;
      return http.Response('', 401);
    };
    expect(await api.calendars(), hasLength(1));
    expect(seen, [false, true]);
    google.meddle = (_) => http.Response('', 401);
    await expectLater(
      api.calendars(),
      failure('Google answered with error 401.', transient: true),
    );
  });

  test('no network, and pages that are not Google, can be tried again', () {
    google.offline = true;
    expect(
      api.calendars(),
      failure('Google cannot be reached.', transient: true),
    );
    google
      ..offline = false
      ..meddle = (_) => http.Response('<html>Hotel login', 200);
    expect(
      api.calendars(),
      failure('Google cannot be reached.', transient: true),
    );
  });

  test('what Google says about a refusal is passed on', () async {
    http.Response refusal(int status, String? reason) => http.Response(
      jsonEncode({
        'error': {
          'message': 'Because',
          if (reason != null)
            'errors': [
              {'reason': reason},
            ],
        },
      }),
      status,
    );
    for (final (status, reason, transient) in [
      (403, 'forbidden', false),
      (403, null, false),
      (403, 'rateLimitExceeded', true),
      (403, 'accessNotConfigured', true),
      (429, null, true),
      (503, null, true),
    ]) {
      google.meddle = (_) => refusal(status, reason);
      await expectLater(
        api.calendars(),
        failure('Because', transient: transient),
      );
    }
  });

  test('sending twice changes once', () async {
    final event = {
      'id': 'new1',
      'summary': 'New',
      'start': {'dateTime': '2026-12-23T09:00:00Z'},
      'end': {'dateTime': '2026-12-23T10:00:00Z'},
    };
    for (var i = 0; i < 2; i++) {
      final added = await api.insert(me, event, tellGuests: false);
      expect(added['summary'], 'New');
    }
    expect(google.urls.first.queryParameters['sendUpdates'], 'none');

    google.addCalendar(me, 'other', name: 'Other');
    for (var i = 0; i < 2; i++) {
      final moved = await api.move(me, 'new1', 'other', tellGuests: true);
      expect(moved['id'], 'new1');
    }
    expect(google.urls.last.path, endsWith('/calendars/other/events/new1'));

    for (var i = 0; i < 2; i++) {
      await api.delete('other', 'new1', tellGuests: true);
    }
    await api.delete('other', 'never-there', tellGuests: false);
  });

  test('other refusals of an insert, move or delete come through', () async {
    google.addCalendar(me, 'read', name: 'Read', role: 'reader');
    const refused = 'You need to have writer access to this calendar.';
    expect(
      api.insert('read', {'id': 'x'}, tellGuests: false),
      failure(refused),
    );
    expect(api.move('read', 'x', me, tellGuests: false), failure(refused));
    expect(api.delete('read', 'x', tellGuests: false), failure(refused));
  });

  test('a patch keeps what it does not name', () async {
    add('a', 3);
    final json = await api.patch(me, 'a', {
      'location': 'Here',
    }, tellGuests: false);
    expect(json['summary'], 'a');
    expect(CalEvent(me, me, json).location, 'Here');
  });
}
