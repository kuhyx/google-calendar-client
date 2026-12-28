import 'dart:convert';

import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/oauth.dart';

/// A signed-in Google account.
class Account {
  /// [email] is read and changed through [api].
  new(this.email, this.refreshToken, this.api);

  /// Its address.
  final String email;

  /// The kept sign-in.
  final String refreshToken;

  /// Its calendars at Google.
  final CalendarApi api;

  /// Whether Google no longer takes [refreshToken].
  bool signInNeeded = false;

  /// The events of [calendar] that touch [from] to [to], as Google has them.
  Future<List<CalEvent>> events(
    CalendarInfo calendar,
    DateTime from,
    DateTime to,
  ) async {
    // Whole days are at another time in the calendar's own time zone, so a
    // day more is read on both sides.
    final early = addDays(from, -1);
    final late = addDays(to, 1);
    final reading = api.rules(calendar.id, early, late)..ignore();
    final events = await api.events(calendar.id, early, late);
    final rules = await reading;
    return [
      for (final json in events)
        CalEvent(email, calendar.id, {
          ...json,
          'recurrence': ?rules[json['recurringEventId']],
        }),
    ].where((event) => event.touches(from, to)).toList();
  }
}

/// The signed-in accounts and the app's own registration at Google.
class Accounts {
  /// Signs in through [oauth], as [app] unless that is empty, and keeps the
  /// sign-ins in [secrets].
  new({
    required this.oauth,
    required this.secrets,
    required this.app,
    this.alone = false,
  });

  /// Whether the calendars are kept here only, with no Google behind them: the
  /// version for a web page.
  final bool alone;

  /// Google's sign-in.
  final OAuth oauth;

  /// Where the sign-ins are kept.
  final TextStore secrets;

  /// The registration; empty until the user gave one.
  OAuthClient app;

  /// All accounts.
  final all = <Account>[];

  /// Whether one of them can be read without signing in again.
  bool get usable => all.any((account) => !account.signInNeeded);

  /// Reads the kept sign-ins.
  Future<void> load() async {
    final kept = jsonDecode(await secrets.read() ?? '{}') as Json;
    if (kept['client'] case final Json client when app.id.isEmpty) {
      app = (id: client['id'] as String, secret: client['secret'] as String);
    }
    final tokens = (kept['accounts'] ?? <String, dynamic>{}) as Json;
    for (final MapEntry(:key, :value) in tokens.entries) {
      final token = value as String;
      all.add(Account(key, token, _api(token)));
    }
  }

  Future<void> _save() => secrets.write(
    jsonEncode({
      'client': {'id': app.id, 'secret': app.secret},
      'accounts': {
        for (final account in all) account.email: account.refreshToken,
      },
    }),
  );

  CalendarApi _api(String token) => CalendarApi(
    client: oauth.client,
    token: oauth.tokens(app, token),
    base: oauth.servers.api,
  );

  /// Lets the user sign in in the browser that [open] shows. Returns the
  /// account, which replaces an older sign-in of the same one, and its
  /// calendars. [elsewhere] hears when it takes the browser of a computer.
  /// [hint] is the account to sign in to, if that is known.
  Future<(Account, List<CalendarInfo>)> signIn(
    Future<bool> Function(Uri) open, {
    void Function()? elsewhere,
    String? hint,
  }) async {
    final token = await oauth.signIn(
      app,
      open,
      elsewhere: elsewhere,
      hint: hint,
    );
    final api = _api(token);
    final list = await api.calendars();
    final own = list.firstWhere((json) => json['primary'] == true);
    final account = Account(own['id'] as String, token, api);
    all
      ..removeWhere((other) => other.email == account.email)
      ..add(account);
    await _save();
    return (
      account,
      [for (final json in list) CalendarInfo(account.email, json)],
    );
  }

  /// Forgets [account] here and ends its sign-in at Google.
  Future<void> signOut(Account account) async {
    all.remove(account);
    await _save();
    await oauth.revoke(account.refreshToken);
  }
}
