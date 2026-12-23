import 'dart:async';
import 'dart:convert';

import 'package:google_calendar_client/core/event.dart';
import 'package:http/http.dart' as http;

/// Google said no, or could not be reached.
class ApiException implements Exception {
  /// [message] is shown to the user.
  const new(this.message, {this.status = 0, this.reason = ''});

  /// What went wrong, in words.
  final String message;

  /// The HTTP status; 0 when no answer came.
  final int status;

  /// Google's code word for it.
  final String reason;

  static const _passing = {
    'rateLimitExceeded',
    'userRateLimitExceeded',
    'quotaExceeded',
    // The project's owner has yet to turn the Calendar API on.
    'accessNotConfigured',
  };

  /// Whether the same request can work later.
  bool get transient =>
      status == 0 ||
      status == 401 ||
      status == 429 ||
      status >= 500 ||
      _passing.contains(reason);

  @override
  String toString() => message;
}

/// The account has to sign in again.
class SignInNeeded extends ApiException {
  /// Google no longer takes the kept sign-in.
  const new() : super('Google asks you to sign in again.', status: 401);
}

/// Sends [request]; no answer becomes an [ApiException].
Future<http.Response> sendRequest(
  http.Client client,
  http.BaseRequest request,
) async {
  try {
    return await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
  } on Exception {
    throw const ApiException('Google cannot be reached.');
  }
}

/// Google Calendar's REST API, version 3, for one account.
class CalendarApi {
  /// [token] gives an access token, a new one when `fresh`.
  const new({required this.client, required this.token, required this.base});

  /// Sends the requests.
  final http.Client client;

  /// Gives the access token.
  final Future<String> Function({bool fresh}) token;

  /// `https://www.googleapis.com`, or a stand-in.
  final Uri base;

  Future<Json> _call(
    String method,
    List<String> path, {
    Map<String, String> query = const {},
    Json? body,
  }) async {
    final url = base.replace(
      pathSegments: ['calendar', 'v3', ...path],
      queryParameters: query.isEmpty ? null : query,
    );
    Future<http.Response> attempt({required bool fresh}) async {
      final request = http.Request(method, url);
      request.headers['authorization'] = 'Bearer ${await token(fresh: fresh)}';
      if (body != null) {
        request.headers['content-type'] = 'application/json; charset=utf-8';
        request.body = jsonEncode(body);
      }
      return await sendRequest(client, request);
    }

    var answer = await attempt(fresh: false);
    if (answer.statusCode == 401) answer = await attempt(fresh: true);
    final text = utf8.decode(answer.bodyBytes);
    if (answer.statusCode >= 300) throw _failure(answer.statusCode, text);
    try {
      return text.isEmpty ? {} : jsonDecode(text) as Json;
    } on FormatException {
      // The login page of a hotel's network, for example.
      throw const ApiException('Google cannot be reached.');
    }
  }

  static ApiException _failure(int status, String text) {
    try {
      final error = (jsonDecode(text) as Json)['error'] as Json;
      final first = (error['errors'] as List<dynamic>?)?.firstOrNull as Json?;
      return ApiException(
        error['message'] as String,
        status: status,
        reason: (first?['reason'] ?? '') as String,
      );
    } on Object {
      return ApiException(
        'Google answered with error $status.',
        status: status,
      );
    }
  }

  Future<List<Json>> _all(List<String> path, Map<String, String> query) =>
      _each(path, query).toList();

  Stream<Json> _each(List<String> path, Map<String, String> query) async* {
    String? page;
    do {
      final answer = await _call(
        'GET',
        path,
        query: {...query, 'pageToken': ?page},
      );
      yield* Stream.fromIterable(
        ((answer['items'] ?? <dynamic>[]) as List).cast(),
      );
      page = answer['nextPageToken'] as String?;
    } while (page != null);
  }

  static List<String> _events(String calendar, [String? id]) => [
    'calendars',
    calendar,
    'events',
    ?id,
  ];

  /// The calendars the user sees in Google Calendar.
  ///
  /// Google refuses the whole list when one calendar in it is no longer
  /// shared with the user. Then they are read one by one up to that one, and
  /// the user's own wherever they are: only calendars of others that come
  /// after it are missing.
  Future<List<Json>> calendars() async {
    const list = ['users', 'me', 'calendarList'];
    try {
      return await _all(list, {'maxResults': '250'});
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
    }
    final found = <Object?, Json>{};
    try {
      await for (final one in _each(list, {'maxResults': '1'})) {
        found[one['id']] = one;
      }
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
    }
    for (final one in await _all(list, {'minAccessRole': 'writer'})) {
      found[one['id']] = one;
    }
    return found.values.toList();
  }

  /// The user's settings by name.
  Future<Map<String, String>> settings() async => {
    for (final item in await _all(['users', 'me', 'settings'], const {}))
      item['id'] as String: '${item['value']}',
  };

  /// The events of [calendar] between [from] and [to], each day of a
  /// repeating one by itself.
  Future<List<Json>> events(String calendar, DateTime from, DateTime to) =>
      _all(_events(calendar), {
        'singleEvents': 'true',
        'maxResults': '2500',
        'timeMin': from.toUtc().toIso8601String(),
        'timeMax': to.toUtc().toIso8601String(),
      });

  /// The rules of the repeating events of [calendar] between [from] and [to],
  /// by the event's id. The days [events] gives come without them.
  Future<Map<String, List<dynamic>>> rules(
    String calendar,
    DateTime from,
    DateTime to,
  ) async {
    final items = await _all(_events(calendar), {
      'maxResults': '2500',
      'timeMin': from.toUtc().toIso8601String(),
      'timeMax': to.toUtc().toIso8601String(),
      'fields': 'nextPageToken,items(id,recurrence)',
    });
    return {
      for (final item in items)
        if (item['recurrence'] case final List<dynamic> lines)
          item['id'] as String: lines,
    };
  }

  /// One event; for a repeating one with its rules.
  Future<Json> event(String calendar, String id) =>
      _call('GET', _events(calendar, id));

  /// How many days the repeating event [id] has before [cut], those
  /// deleted included.
  Future<int> countBefore(String calendar, String id, DateTime cut) async {
    final days = await _all(
      [..._events(calendar, id), 'instances'],
      {
        'showDeleted': 'true',
        'maxResults': '2500',
        'timeMax': cut.toUtc().toIso8601String(),
      },
    );
    return days.length;
  }

  static Map<String, String> _tell({required bool guests}) => {
    'sendUpdates': guests ? 'all' : 'none',
  };

  /// Adds [event], which brings its own id. Asking twice adds it once.
  Future<Json> insert(
    String calendar,
    Json event, {
    required bool tellGuests,
  }) async {
    try {
      return await _call(
        'POST',
        _events(calendar),
        query: {
          ..._tell(guests: tellGuests),
          'conferenceDataVersion': '1',
        },
        body: event,
      );
    } on ApiException catch (error) {
      if (error.status != 409) rethrow;
      return await this.event(calendar, event['id'] as String);
    }
  }

  /// Changes what [fields] name of the event [id].
  Future<Json> patch(
    String calendar,
    String id,
    Json fields, {
    required bool tellGuests,
  }) => _call(
    'PATCH',
    _events(calendar, id),
    query: _tell(guests: tellGuests),
    body: fields,
  );

  /// Deletes the event [id]; one already gone is fine.
  Future<void> delete(
    String calendar,
    String id, {
    required bool tellGuests,
  }) async {
    try {
      await _call(
        'DELETE',
        _events(calendar, id),
        query: _tell(guests: tellGuests),
      );
    } on ApiException catch (error) {
      if (error.status != 410 && error.status != 404) rethrow;
    }
  }

  /// Moves the event [id] to the calendar [destination]. Asking twice moves
  /// it once.
  Future<Json> move(
    String calendar,
    String id,
    String destination, {
    required bool tellGuests,
  }) async {
    try {
      return await _call(
        'POST',
        [..._events(calendar, id), 'move'],
        query: {
          ..._tell(guests: tellGuests),
          'destination': destination,
        },
      );
    } on ApiException catch (error) {
      if (error.status != 404) rethrow;
      // An earlier try may have moved it without the answer getting here.
      return await event(destination, id);
    }
  }
}
