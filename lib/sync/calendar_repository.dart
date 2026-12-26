import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/sync/accounts.dart';
import 'package:google_calendar_client/sync/change.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:google_calendar_client/sync/keep.dart';
import 'package:google_calendar_client/sync/local_copy.dart';
import 'package:google_calendar_client/sync/send.dart';

/// How much to read from Google.
enum _Read { nothing, screen, all }

/// The user's calendars: what the screens show, what they change, and the
/// work of keeping both the same at Google.
class CalendarRepository extends ChangeNotifier {
  /// Shows the calendars of [signedIn], signs in in the browser that [open]
  /// shows, and keeps everything in [local].
  new({
    required this.signedIn,
    required this.open,
    required this.local,
    this.now = DateTime.now,
  });

  /// The accounts and how to add one.
  final Accounts signedIn;

  /// Shows a page in the browser.
  final Future<bool> Function(Uri) open;

  /// The copy on this device.
  final LocalCopy local;

  /// The clock.
  final DateTime Function() now;

  /// The signed-in accounts.
  List<Account> get accounts => signedIn.all;

  static const _device = 'This device';
  static const _keyring = 'Keyring';

  /// What does not work, by the name of what it is about.
  final problems = <String, String>{};

  /// How many changes Google does not have yet.
  int get changes => local.changes.length;

  /// How many changes of [account] Google does not have yet.
  int changesOf(Account account) =>
      local.changes.where((change) => change.account == account.email).length;

  /// What went wrong for good, such as a change Google refused.
  List<String> get notices => local.notices;

  /// When all of it was last read.
  DateTime? get readAt => local.readAt;

  /// Whether [load] is done.
  bool loaded = false;

  /// Whether Google could not be reached the last time.
  bool offline = false;

  /// Whether it talks to Google right now.
  bool busy = false;

  List<CalEvent>? _view;
  final _inverses = <int, List<Change>>{};
  final _sending = <Change>{};
  int _groups = 0;
  Timer? _timer;

  void _changed() {
    _view = null;
    notifyListeners();
  }

  /// Reads what this device knows.
  Future<void> load() async {
    try {
      await local.load();
    } on FormatException {
      local.notices.add(
        'The saved copy was damaged. Changes that were not sent may be lost.',
      );
    }
    try {
      await signedIn.load();
    } on ApiException catch (error) {
      problems[_keyring] = error.message;
    }
    loaded = true;
    _changed();
  }

  /// Reads Google now and again every few minutes; more often while
  /// something waits to be sent.
  void start() {
    unawaited(sync());
    _timer = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (offline || local.changes.isNotEmpty || timer.tick % 5 == 0) {
        unawaited(sync());
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Accounts.

  /// Lets the user sign in to one more account, or to [hint]. Throws an
  /// [ApiException] when that did not work.
  Future<void> signIn({void Function()? elsewhere, String? hint}) async {
    final (account, calendars) = await signedIn.signIn(
      open,
      elsewhere: elsewhere,
      hint: hint,
    );
    local.list(account.email, calendars);
    problems.remove(_keyring);
    _changed();
    await sync();
  }

  /// Forgets [account] here and ends its sign-in at Google.
  Future<void> signOut(Account account) async {
    local.forget(account.email);
    problems.clear();
    final done = signedIn.signOut(account);
    _changed();
    await _saveCache();
    await _saveOutbox();
    await done;
  }

  // What the screens show.

  /// The calendars of [account] in Google's order, its own first.
  List<CalendarInfo> calendars(Account account) {
    final all = local.calendars[account.email] ?? const [];
    return [
      ...all.where((calendar) => calendar.primary),
      ...all.where((calendar) => !calendar.primary),
    ];
  }

  /// The calendars new events can go to.
  List<CalendarInfo> get writable => [
    for (final account in accounts)
      ...calendars(account).where((calendar) => calendar.writable),
  ];

  /// The calendar [event] is in.
  CalendarInfo calendarOf(CalEvent event) =>
      (local.calendars[event.account] ?? const []).firstWhere(
        (calendar) => calendar.id == event.calendar,
        orElse: () => CalendarInfo(event.account, {'id': event.calendar}),
      );

  /// Whether the events of [calendar] are shown.
  bool shows(CalendarInfo calendar) =>
      local.shown[LocalCopy.key(calendar.account, calendar.id)] ??
      calendar.selected;

  /// Shows or hides the events of [calendar], on this device only.
  Future<void> show(CalendarInfo calendar, {required bool on}) {
    local.shown[LocalCopy.key(calendar.account, calendar.id)] = on;
    _changed();
    return _saveOutbox();
  }

  /// The name of the view used last.
  String get view => local.view;

  set view(String name) {
    local.view = name;
    unawaited(_saveOutbox());
  }

  // The events of all calendars, shown or not, with the waiting changes.
  List<CalEvent> get _all => _view ??= local.changes.fold<List<CalEvent>>(
    local.events,
    (events, change) => change.applyTo(events, _window.$2),
  );

  /// The shown events that touch [from] to [to]: whole days first, then by
  /// time.
  List<CalEvent> eventsIn(DateTime from, DateTime to) {
    final on = {
      for (final account in accounts)
        for (final calendar in calendars(account))
          if (shows(calendar)) (calendar.account, calendar.id),
    };
    return [
      for (final event in _all)
        if (on.contains((event.account, event.calendar)) &&
            event.touches(from, to))
          event,
    ]..sort((a, b) {
      if (a.spansDays != b.spansDays) return a.spansDays ? -1 : 1;
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.title.compareTo(b.title);
    });
  }

  // Changes.

  int _do(List<Change> changes) {
    final group = ++_groups;
    if (changes.isEmpty) return group;
    local.changes.addAll([for (final change in changes) change.inGroup(group)]);
    _changed();
    unawaited(_saveOutbox());
    unawaited(sync(read: false));
    return group;
  }

  /// Adds [draft]. The number it returns is for [undo].
  int add(Draft draft, {required bool tellGuests}) =>
      _do(adding(draft, tellGuests: tellGuests));

  /// Adds all [drafts] as one change. The number it returns is for [undo].
  int addAll(List<Draft> drafts) =>
      _do([for (final draft in drafts) ...adding(draft, tellGuests: false)]);

  /// Whether it knows enough for [keep].
  bool get canKeep => readAt != null && writable.isNotEmpty;

  /// Makes the events that the other app [app] keeps here be [wanted], and no
  /// others.
  void keep(String app, List<Handed> wanted) => _do(
    keeping(
      app,
      wanted,
      known: [
        for (final event in _all)
          if (event.origin?.app == app) event,
      ],
      calendar: writable.first,
      calendarOf: calendarOf,
      isKnowable: (event) =>
          event.end.isAfter(_window.$1) && event.start.isBefore(_window.$2),
    ),
  );

  /// Changes [event] to [draft]. The number it returns is for [undo].
  int edit(
    CalEvent event,
    Draft draft,
    Scope scope, {
    required bool tellGuests,
  }) => _do(
    editing(event, calendarOf(event), draft, scope, tellGuests: tellGuests),
  );

  /// Deletes [event]. The number it returns is for [undo].
  int remove(CalEvent event, Scope scope, {required bool tellGuests}) =>
      _do(removing(event, scope, tellGuests: tellGuests));

  /// Takes back what returned [group].
  Future<void> undo(int group) async {
    // Google may be doing it right now; then it has to be taken back there.
    if (_sending.any((change) => change.group == group)) await _last;
    local.changes.removeWhere((change) => change.group == group);
    final inverse = _inverses.remove(group) ?? const [];
    _do(inverse);
    _changed();
    await _saveOutbox();
  }

  /// Adds [notice] to what went wrong for good.
  void tell(String notice) {
    local.notices.add(notice);
    _changed();
    unawaited(_saveOutbox());
  }

  /// Forgets the notices, once the user read them.
  Future<void> dismissNotices() {
    local.notices.clear();
    _changed();
    return _saveOutbox();
  }

  Future<void> _saveOutbox() => _save(local.saveOutbox);

  Future<void> _saveCache() => _save(local.saveCache);

  Future<void> _save(Future<void> Function() save) async {
    try {
      await save();
      problems.remove(_device);
    } on Exception catch (error) {
      problems[_device] = 'Nothing can be saved: $error';
      _changed();
    }
  }

  // Google.

  Future<void> _last = Future.value();
  Future<void>? _next;
  _Read _wanted = _Read.nothing;

  /// Sends what waits, then reads everything again unless [read] is false.
  /// Calls that come while one runs share the next one.
  Future<void> sync({bool read = true}) =>
      _sync(read ? _Read.all : _Read.nothing);

  Future<void> _sync(_Read read) {
    if (read.index > _wanted.index) _wanted = read;
    if (_next case final next?) return next;
    final next = _last.then((_) {
      _next = null;
      final wanted = _wanted;
      _wanted = _Read.nothing;
      return _run(wanted);
    });
    return _last = _next = next;
  }

  Future<void> _run(_Read read) async {
    busy = true;
    _changed();
    final wide = await Future.wait(accounts.toList().map(_send));
    final all = read == _Read.all || wide.contains(true);
    if (all || read == _Read.screen) {
      final before = {...problems};
      problems.removeWhere((about, _) => about != _device && about != _keyring);
      offline = false;
      if (all) _seen.clear();
      if (_looked case final looked?) _seen.add(looked);
      await Future.wait([
        for (final account in accounts.toList())
          if (!account.signInNeeded) _readAccount(account, all: all),
      ]);
      if (offline) problems.addAll(before);
      if (all && !offline) local.readAt = now();
      await _saveCache();
    }
    busy = false;
    _changed();
  }

  void _failed(Account account, String about, Object error) {
    switch (error) {
      case SignInNeeded():
        account.signInNeeded = true;
      case ApiException(status: 0):
        offline = true;
      case ApiException(:final message):
        problems[about] = message;
      default:
        problems[about] = 'Google sent something unexpected: $error';
    }
  }

  // Sends what waits for [account]. Returns whether that changed more than
  // the answers tell.
  Future<bool> _send(Account account) async {
    var wide = false;
    while (!account.signInNeeded) {
      final change = local.changes
          .where((change) => change.account == account.email)
          .firstOrNull;
      if (change == null) break;
      _sending.add(change);
      try {
        final sent = await change.send(account.api);
        if (!accounts.contains(account)) break;
        offline = false;
        wide |= sent.wide;
        local.fold(change, sent.answer, _window.$2);
        _inverses.update(
          change.group,
          (later) => [...sent.inverse, ...later],
          ifAbsent: () => sent.inverse,
        );
      } on Object catch (error) {
        if (error is ApiException && error.transient) {
          _failed(account, account.email, error);
          break;
        }
        local.notices.add(
          'Google did not take the change of “${change.title}”: $error',
        );
      } finally {
        _sending.remove(change);
      }
      local.changes.remove(change);
      _changed();
      // The copy first: a change sent twice is harmless, one lost is not.
      await _saveCache();
      await _saveOutbox();
    }
    return wide;
  }

  (DateTime, DateTime)? _looked;
  final _seen = <(DateTime, DateTime)>[];

  // What is always kept: last month and the year that follows it.
  (DateTime, DateTime) get _window {
    final today = now();
    return (
      DateTime(today.year, today.month - 1),
      DateTime(today.year, today.month + 13),
    );
  }

  /// Tells that [from] to [to] is on the screen, so that it gets read when
  /// it is not kept anyway.
  void look(DateTime from, DateTime to) {
    bool holds((DateTime, DateTime) range) =>
        !from.isBefore(range.$1) && !to.isAfter(range.$2);
    if (holds(_window)) {
      _looked = null;
    } else {
      _looked = (from, to);
      if (!_seen.any(holds)) unawaited(_sync(_Read.screen));
    }
  }

  Future<void> _readAccount(Account account, {required bool all}) async {
    try {
      if (all) {
        final list = await account.api.calendars();
        final settings = await account.api.settings();
        if (!accounts.contains(account)) return;
        local
          ..settings[account.email] = settings
          ..list(account.email, [
            for (final json in list) CalendarInfo(account.email, json),
          ]);
        _changed();
      }
    } on Object catch (error) {
      _failed(account, account.email, error);
      return;
    }
    await Future.wait([
      for (final calendar in calendars(account))
        _readCalendar(account, calendar, all: all),
    ]);
  }

  Future<void> _readCalendar(
    Account account,
    CalendarInfo calendar, {
    required bool all,
  }) async {
    try {
      for (final (from, to) in [if (all) _window, ?_looked]) {
        final fresh = await _readRange(account, calendar, from, to);
        if (!accounts.contains(account)) return;
        local.replace(
          calendar,
          fresh,
          from: from,
          to: to,
          whole: all && from == _window.$1,
        );
        _changed();
      }
    } on Object catch (error) {
      _failed(account, calendar.name, error);
    }
  }

  Future<List<CalEvent>> _readRange(
    Account account,
    CalendarInfo calendar,
    DateTime from,
    DateTime to,
  ) async {
    // Whole days are at another time in the calendar's own time zone, so a
    // day more is read on both sides.
    final early = addDays(from, -1);
    final late = addDays(to, 1);
    final reading = account.api.rules(calendar.id, early, late)..ignore();
    final events = await account.api.events(calendar.id, early, late);
    final rules = await reading;
    return [
      for (final json in events)
        CalEvent(account.email, calendar.id, {
          ...json,
          'recurrence': ?rules[json['recurringEventId']],
        }),
    ].where((event) => event.touches(from, to)).toList();
  }
}
