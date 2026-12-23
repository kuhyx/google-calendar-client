import 'dart:convert';

import 'package:google_calendar_client/app/device.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:google_calendar_client/site/made_up_google.dart';
import 'package:google_calendar_client/sync/accounts.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/local_copy.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Whether this is the version for a web page, which works without Google.
const siteApp = bool.fromEnvironment('SITE_APP');

const _me = 'Kept in this browser';

/// Stands in for Google and keeps the calendars in [store].
class KeptGoogle {
  /// Starts with examples around [now] when [store] is empty.
  new(this.store, {this.now = DateTime.now});

  /// Where the calendars are.
  final TextStore store;

  /// The clock.
  final DateTime Function() now;

  /// Talks to it.
  late final http.Client client = MockClient(_handle);

  Future<void> _last = Future.value();

  // One after the other, as each reads and replaces all of it.
  Future<http.Response> _handle(http.Request request) {
    final answer = _last.then((_) => _answer(request));
    _last = answer.then((_) {}, onError: (_) {});
    return answer;
  }

  // Read each time: another tab may have changed it.
  Future<http.Response> _answer(http.Request request) async {
    final google = FakeGoogle();
    final kept = await store.read();
    google.accounts[_me] = kept == null
        ? _examples(google)
        : FakeAccount.fromJson(jsonDecode(kept) as Json);
    final answer = await google.handle(request);
    if (kept == null || request.method != 'GET') {
      await store.write(jsonEncode(google.accounts[_me]!.toJson()));
    }
    return answer;
  }

  FakeAccount _examples(FakeGoogle google) {
    final account = google.addAccount(_me);
    account.calendars.single['summary'] = 'My calendar';
    google
      ..addCalendar(_me, 'work', name: 'Examples: work', color: '#f4511e')
      ..addCalendar(_me, 'home', name: 'Examples: home', color: '#0b8043');
    final today = now();
    final monday = today.day - today.weekday + 1;
    var number = 0;
    void add(
      String calendar,
      String title,
      int day,
      double hour,
      double hours, [
      String? rule,
    ]) {
      DateTime at(double hour) => DateTime(
        today.year,
        today.month,
        monday + day,
        0,
        (hour * 60).round(),
      );
      google.addEvent(
        _me,
        calendar,
        'example${number++}',
        title: title,
        start: at(hour),
        end: at(hour + hours),
        allDay: hours >= 24,
        recurrence: rule == null ? null : ['RRULE:$rule'],
      );
    }

    add('work', 'Stand-up', 0, 9, 0.5, 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR');
    add('work', 'Planning', 0, 10, 1.5);
    add('work', 'Review', 2, 14, 1);
    add('home', 'Gym', 1, 18, 1.5, 'FREQ=WEEKLY;BYDAY=TU,TH');
    add('home', 'Dentist', 3, 11, 0.75);
    add('home', 'Trip to the mountains', 4, 0, 72);
    return account;
  }
}

/// Calendars of the visitor's own, which never leave the browser.
CalendarRepository siteRepository() => CalendarRepository(
  signedIn: Accounts(
    oauth: OAuth(
      client: KeptGoogle(const SecureStore('site')).client,
      servers: GoogleServers('http://here'),
    ),
    secrets: MemoryStore('{"accounts": {"$_me": "refresh-$_me"}}'),
    app: (id: 'site', secret: ''),
    alone: true,
  ),
  open: (_) async => false,
  local: LocalCopy(
    cache: MemoryStore(),
    outbox: const SecureStore('site-unsent'),
  ),
);
