import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:google_calendar_client/sync/shift.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// What one account has at [FakeGoogle].
class FakeAccount {
  /// Has nothing yet.
  new();

  /// Has what [toJson] gave.
  new fromJson(Json json) {
    calendars.addAll((json['calendars'] as List<dynamic>).cast());
    for (final MapEntry(:key, :value) in (json['events'] as Json).entries) {
      events[key] = (value as Json).cast();
    }
  }

  /// Its calendars and events, to keep them.
  Json toJson() => {'calendars': calendars, 'events': events};

  /// Its calendarList.
  final calendars = <Json>[];

  /// Its settings.
  final settings = <String, String>{
    'weekStart': '1',
    'format24HourTime': 'true',
  };

  /// Single events, whole series and changed days of them, by calendar and
  /// id.
  final events = <String, Map<String, Json>>{};
}

class _Refusal implements Exception {
  const new(this.status, this.reason, this.message);

  final int status;
  final String reason;
  final String message;
}

/// Google's sign-in and calendar API in memory, with the rules the app
/// depends on.
class FakeGoogle {
  /// The accounts by address.
  final accounts = <String, FakeAccount>{};

  /// Every request to the calendar API, as `PATCH /calendars/x/events/y`.
  final log = <String>[];

  /// The full address of every request.
  final urls = <Uri>[];

  /// Answers a request in place of this server, or returns null.
  http.Response? Function(http.Request)? meddle;

  /// Whether the network is gone.
  bool offline = false;

  /// How many events come in one answer.
  int pageSize = 100;

  /// The refresh tokens that no longer work.
  final revoked = <String>{};

  /// The boxes ticked on the consent page.
  String granted = scopes.join(' ');

  final _challenges = <String, String>{};
  int _tokens = 0;

  /// Talks to this server.
  late final http.Client client = MockClient(handle);

  /// Adds an account with its own calendar and gives it back.
  FakeAccount addAccount(String email) {
    accounts[email] = FakeAccount();
    addCalendar(email, email, name: email, primary: true);
    return accounts[email]!;
  }

  /// Adds a calendar to the list of [account].
  void addCalendar(
    String account,
    String id, {
    required String name,
    String color = '#4285f4',
    String role = 'owner',
    bool primary = false,
    bool selected = true,
  }) {
    accounts[account]!
      ..calendars.add({
        'id': id,
        'summary': name,
        'backgroundColor': color,
        'accessRole': role,
        'timeZone': 'Europe/Warsaw',
        if (primary) 'primary': true,
        if (selected) 'selected': true,
      })
      ..events[id] = {};
  }

  /// Puts an event into [calendar] of [account].
  Json addEvent(
    String account,
    String calendar,
    String id, {
    required DateTime start,
    required DateTime end,
    String? title,
    bool allDay = false,
    List<String>? recurrence,
    Json more = const {},
  }) => accounts[account]!.events[calendar]![id] = {
    'id': id,
    'status': 'confirmed',
    'summary': ?title,
    'start': patched({}, timeJson(start, allDay: allDay, zone: _zone)),
    'end': patched({}, timeJson(end, allDay: allDay, zone: _zone)),
    'recurrence': ?recurrence,
    ...more,
  };

  static const _zone = 'Europe/Warsaw';

  /// What the browser does when the user agrees as [email]: the address it
  /// goes to after the page [consent].
  Uri agree(Uri consent, String email) {
    final query = consent.queryParameters;
    final code = 'code-$email';
    _challenges[code] = query['code_challenge']!;
    return Uri.parse(query['redirect_uri']!)
        .replace(queryParameters: {'state': query['state'], 'code': code});
  }

  static http.Response _json(Object? json, [int status = 200]) => http.Response(
    jsonEncode(json),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  /// Answers [request].
  Future<http.Response> handle(http.Request request) async {
    if (offline) throw http.ClientException('No route to host', request.url);
    urls.add(request.url);
    final path = request.url.path;
    if (meddle?.call(request) case final answer?) return answer;
    if (path == '/token') return _token(request.bodyFields);
    if (path == '/revoke') {
      revoked.add(request.bodyFields['token']!);
      return http.Response('', 200);
    }
    log.add('${request.method} ${path.substring('/calendar/v3'.length)}');
    final bearer = request.headers['authorization'] ?? '';
    final account =
        accounts[bearer.split('/').first.replaceFirst('Bearer ', '')];
    if (account == null) {
      return _refuse(const _Refusal(401, 'authError', 'Invalid Credentials'));
    }
    try {
      return _api(account, request);
    } on _Refusal catch (refusal) {
      return _refuse(refusal);
    }
  }

  static http.Response _refuse(_Refusal refusal) => _json({
    'error': {
      'code': refusal.status,
      'message': refusal.message,
      'errors': [
        {'reason': refusal.reason, 'message': refusal.message},
      ],
    },
  }, refusal.status);

  http.Response _token(Map<String, String> fields) {
    final String email;
    if (fields['grant_type'] == 'refresh_token') {
      final token = fields['refresh_token']!;
      if (revoked.contains(token)) {
        return _json({'error': 'invalid_grant'}, 400);
      }
      email = token.substring('refresh-'.length);
    } else {
      final code = fields['code']!;
      final digest = sha256.convert(ascii.encode(fields['code_verifier']!));
      if (_challenges[code] !=
          base64Url.encode(digest.bytes).replaceAll('=', '')) {
        return _json({
          'error': 'invalid_request',
          'error_description': 'Wrong code verifier',
        }, 400);
      }
      email = code.substring('code-'.length);
      revoked.remove('refresh-$email');
    }
    return _json({
      'access_token': '$email/${_tokens++}',
      'expires_in': 3599,
      'scope': granted,
      if (fields['grant_type'] != 'refresh_token')
        'refresh_token': 'refresh-$email',
    });
  }

  http.Response _api(FakeAccount account, http.Request request) {
    final path = request.url.pathSegments.skip(2).toList();
    final query = request.url.queryParameters;
    if (path case ['users', 'me', 'calendarList']) {
      return _calendars(account.calendars, query);
    }
    if (path case ['users', 'me', 'settings']) {
      return _page([
        for (final MapEntry(:key, :value) in account.settings.entries)
          {'id': key, 'value': value},
      ], query);
    }
    final calendar = path[1];
    final events = account.events[calendar];
    if (events == null) throw const _Refusal(404, 'notFound', 'Not Found');
    final id = path.length > 3 ? path[3] : null;
    if (request.method != 'GET') {
      final entry = account.calendars.firstWhere(
        (json) => json['id'] == calendar,
      );
      if (!const {'owner', 'writer'}.contains(entry['accessRole'])) {
        throw const _Refusal(
          403,
          'requiredAccessLevel',
          'You need to have writer access to this calendar.',
        );
      }
    }
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Json;
    switch ((request.method, id, path.length)) {
      case ('GET', null, _):
        return _page(_list(events, query), query);
      case ('GET', final String id, 5):
        final whole = _find(events, id);
        final days = _days(events, whole, _time(query['timeMax']!));
        return _page([
          for (final day in days)
            if (_start(day).isBefore(_time(query['timeMax']!))) day,
        ], query);
      case ('GET', final String id, _):
        return _json(_find(events, id));
      case ('POST', null, _):
        if (events.containsKey(body['id'])) {
          throw const _Refusal(
            409,
            'duplicate',
            'The requested identifier already exists.',
          );
        }
        return _json(
          events[body['id'] as String] = _checked({
            'status': 'confirmed',
            ...body,
          }),
        );
      case ('POST', final String id, _):
        final event = _find(events, id);
        if (event['recurringEventId'] != null) {
          throw const _Refusal(
            400,
            'cannotChangeOrganizerOfInstance',
            'Cannot change the organizer of an instance.',
          );
        }
        events.remove(id);
        account.events[query['destination']]![id] = event;
        return _json(event);
      case ('PATCH', final String id, _):
        return _json(events[id] = _checked(patched(_find(events, id), body)));
      case (_, final String id, _):
        final event = _find(events, id);
        if (event['status'] == 'cancelled') {
          throw const _Refusal(410, 'deleted', 'Resource has been deleted');
        }
        events[id] = {...event, 'status': 'cancelled'};
        return http.Response('', 204);
      case _:
        throw const _Refusal(404, 'notFound', 'Not Found');
    }
  }

  // Google refuses what is not a whole event.
  static Json _checked(Json event) {
    final start = event['start'] as Json;
    final end = event['end'] as Json;
    if (start.containsKey('date') != end.containsKey('date') ||
        !parseTime(start).isBefore(parseTime(end))) {
      throw const _Refusal(
        400,
        'timeRangeEmpty',
        'The specified time range is empty.',
      );
    }
    final rules = (event['recurrence'] as List<dynamic>? ?? []).join('\n');
    if (rules.isNotEmpty && start['date'] == null) {
      if (start['timeZone'] == null) {
        throw const _Refusal(
          400,
          'required',
          'Missing time zone definition for start time.',
        );
      }
    }
    final until = RegExp(r'UNTIL=(\w+)').firstMatch(rules)?.group(1);
    if (until != null && until.contains('T') != (start['date'] == null)) {
      throw const _Refusal(400, 'invalid', 'Invalid recurrence rule.');
    }
    return event;
  }

  static DateTime _time(String text) => DateTime.parse(text).toLocal();

  static DateTime _start(Json event) => parseTime(event['start'] as Json);

  static bool _repeats(Json event) => event['recurrence'] != null;

  // The days of the series [whole] up to [horizon], the deleted ones too.
  static List<Json> _days(
    Map<String, Json> events,
    Json whole,
    DateTime horizon,
  ) {
    final event = CalEvent('', '', whole);
    final shift = Shift.between(
      event.start,
      start: event.start,
      end: event.end,
      allDay: event.allDay,
    );
    return [
      for (final start in ruleOf(
        event.recurrence,
      )!.starts(event.start, horizon))
        _day(events, whole, event, start, shift),
    ];
  }

  static Json _day(
    Map<String, Json> events,
    Json whole,
    CalEvent event,
    DateTime start,
    Shift shift,
  ) {
    final id = dayId(event.id, start, allDay: event.allDay);
    final times = patched(const {}, shift.times(start, event.timeZone));
    return events[id] ??
        ({
          ...whole,
          ...times,
          'id': id,
          'recurringEventId': event.id,
          'originalStartTime': times['start'],
        }..remove('recurrence'));
  }

  static Json _find(Map<String, Json> events, String id) {
    if (events[id] case final event?) return event;
    final whole = events[id.split('_').first];
    final date = DateTime.tryParse(id.split('_').last);
    if (whole != null && date != null && _repeats(whole)) {
      for (final day in _days(events, whole, addDays(date, 2))) {
        if (day['id'] == id) return day;
      }
    }
    throw const _Refusal(404, 'notFound', 'Not Found');
  }

  static List<Json> _list(Map<String, Json> events, Map<String, String> query) {
    final from = _time(query['timeMin']!);
    final to = _time(query['timeMax']!);
    final single = query['singleEvents'] == 'true';
    final found = [
      for (final event in events.values)
        if (event['status'] != 'cancelled')
          if (_repeats(event) && single)
            ..._days(events, event, to)
          else if (!single || event['recurringEventId'] == null)
            event,
    ];
    return [
      for (final event in found)
        if (event['status'] != 'cancelled' &&
            (_repeats(event) || CalEvent('', '', event).touches(from, to)))
          if (query.containsKey('fields'))
            {'id': event['id'], 'recurrence': ?event['recurrence']}
          else
            event,
    ];
  }

  /// Like Google, it refuses a page with a calendar the account may not see.
  http.Response _calendars(List<Json> all, Map<String, String> query) {
    final size = min(pageSize, int.parse(query['maxResults'] ?? '100'));
    final from = int.parse(query['pageToken'] ?? '0');
    final own = query['minAccessRole'] == 'writer';
    final items = [
      for (final one in all)
        if (!own || const {'owner', 'writer'}.contains(one['accessRole'])) one,
    ];
    if (items.skip(from).take(size).any((one) => one['accessRole'] == 'none')) {
      throw const _Refusal(404, 'notFound', 'Not Found');
    }
    return _page(items, query, size: size);
  }

  http.Response _page(
    List<Json> items,
    Map<String, String> query, {
    int? size,
  }) {
    final from = int.parse(query['pageToken'] ?? '0');
    final to = from + (size ?? pageSize);
    return _json({
      'items': items.skip(from).take(to - from).toList(),
      if (to < items.length) 'nextPageToken': '$to',
    });
  }
}
