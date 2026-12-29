import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/maps_trip.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:google_calendar_client/site/made_up_google.dart';
import 'package:google_calendar_client/sync/accounts.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:google_calendar_client/sync/local_copy.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'maps.dart';

const me = 'me@x.pl';
const home = 'home';
const job = 'job@x.pl';
const daily = ['RRULE:FREQ=DAILY'];

/// What makes an event one that [as] and Ann are invited to. [as] has not
/// answered; Ann has said [others].
Json invited({String as = me, String others = 'needsAction'}) => {
  'attendees': [
    {'email': as, 'self': true, 'responseStatus': 'needsAction'},
    {'email': 'ann@x.pl', 'organizer': true, 'responseStatus': others},
  ],
};

/// A sign-in without a browser; [email] is who agrees.
class FastOAuth extends OAuth {
  /// Asks [google].
  new(FakeGoogle google)
    : super(client: google.client, servers: GoogleServers('http://g'));

  String? email = me;

  /// The apps that asked.
  final apps = <OAuthClient>[];

  /// The accounts the app asked for by name.
  final hints = <String?>[];

  /// Whether the device has no browser.
  bool bare = false;

  /// What the user waits for before agreeing.
  Future<void>? wait;

  @override
  Future<String> signIn(
    OAuthClient app,
    Future<bool> Function(Uri) open, {
    void Function()? elsewhere,
    String? hint,
  }) async {
    apps.add(app);
    hints.add(hint);
    if (bare) elsewhere?.call();
    final who = email;
    await wait;
    if (who == null) {
      throw const ApiException('Google did not get your consent.');
    }
    return 'refresh-$who';
  }
}

/// A phone whose user picks [picked] of its accounts.
class FakePhone implements PhoneAccounts {
  String? picked = me;
  final hints = <String?>[];
  bool offline = false;
  int _tokens = 0;

  @override
  Future<String?> pick(String? hint) async {
    hints.add(hint);
    return picked;
  }

  @override
  Future<String> token(String email, {required bool fresh}) async {
    if (offline) throw const ApiException('Google cannot be reached.');
    return '$email/${fresh ? ++_tokens : _tokens}';
  }
}

/// A store that can break.
class ShakyStore extends MemoryStore {
  bool broken = false;

  @override
  Future<String?> read() async =>
      broken ? throw const ApiException('It is locked.') : await super.read();

  @override
  Future<void> write(String text) async => broken
      ? throw const ApiException('It is full.')
      : await super.write(text);
}

/// The app without its screens, on a made-up Google, at noon on 23 December
/// 2026.
class World {
  /// An account with the calendars `me@x.pl` and `home`.
  new() {
    google
      ..addAccount(me)
      ..addCalendar(me, home, name: 'Home', color: '#0b8043');
  }

  final google = FakeGoogle();
  final secrets = ShakyStore();
  final cache = ShakyStore();
  final outbox = ShakyStore();
  late final oauth = FastOAuth(google);
  OAuthClient app = (id: 'app', secret: 'shh');
  DateTime now = DateTime(2026, 12, 23, 12);

  /// Where the short links of Google Maps lead.
  final leads = <String, String>{mapsShort: mapsLong};
  late final MapsTrips _maps = MapsTrips(
    client: MockClient(
      (request) async => http.Response(
        '',
        302,
        headers: {'location': ?leads['${request.url}']},
      ),
    ),
    kept: MemoryStore(),
  );

  /// The app before it read what it kept.
  CalendarRepository create({bool signedIn = true}) {
    if (signedIn) {
      secrets.text ??= '{"accounts": {"$me": "refresh-$me"}}';
    }
    return CalendarRepository(
      signedIn: Accounts(oauth: oauth, secrets: secrets, app: app),
      open: (_) async => true,
      local: LocalCopy(cache: cache, outbox: outbox),
      maps: _maps,
      now: () => now,
    );
  }

  /// The app as it is after a start.
  Future<CalendarRepository> start({bool signedIn = true}) async {
    final repository = create(signedIn: signedIn);
    await repository.load();
    return repository;
  }

  /// Puts an event at [hour] on [day] December into my own calendar.
  Json event(
    String id,
    int day,
    int hour, {
    String calendar = me,
    String? title,
    List<String>? recurrence,
    Json more = const {},
  }) => google.addEvent(
    me,
    calendar,
    id,
    title: title ?? id,
    start: DateTime(2026, 12, day, hour),
    end: DateTime(2026, 12, day, hour + 1),
    recurrence: recurrence,
    more: more,
  );

  /// Adds the account [job], whose calendar [me] may only look at.
  void share() {
    final events = google.addAccount(job).events[job]!;
    google.addCalendar(me, job, name: job, role: 'reader');
    google.accounts[me]!.events[job] = events;
  }

  /// The event as Google has it.
  Json? at(String id, [String calendar = me]) =>
      google.accounts[me]!.events[calendar]![id];
}

/// Short words for the events of December [from] until [to].
List<String> shown(CalendarRepository repository, [int from = 1, int to = 32]) {
  String two(int number) => '$number'.padLeft(2, '0');
  String time(DateTime time) => ' ${two(time.hour)}:${two(time.minute)}';
  return [
    for (final event in repository.eventsIn(
      DateTime(2026, 12, from),
      DateTime(2026, 12, to),
    ))
      [
        event.title,
        ' ${event.start.day}',
        if (!event.allDay) time(event.start),
      ].join(),
  ];
}

/// [event] with some values changed.
Draft changed(
  CalendarRepository repository,
  CalEvent event, {
  String? title,
  DateTime? start,
  Duration? length,
  bool? allDay,
  List<String>? recurrence,
  CalendarInfo? calendar,
}) {
  final old = Draft.of(event, repository.calendarOf(event));
  final from = start ?? old.start;
  return Draft(
    calendar: calendar ?? old.calendar,
    start: from,
    end: from.add(length ?? old.end.difference(old.start)),
    title: title ?? old.title,
    allDay: allDay ?? old.allDay,
    recurrence: recurrence ?? old.recurrence,
    location: old.location,
    description: old.description,
    colorId: old.colorId,
    guests: old.guests,
  );
}
