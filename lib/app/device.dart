import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_calendar_client/app/phone_accounts.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/maps_trip.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:google_calendar_client/sync/accounts.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/local_copy.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// A text in the keystore of Android or the keyring of Linux.
class SecureStore implements TextStore {
  /// Keeps it under the name [entry].
  const new(this.entry);

  /// Names what is kept.
  final String entry;

  static const _storage = FlutterSecureStorage();

  Future<T> _try<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on PlatformException catch (error) {
      throw ApiException(
        'Sign-ins cannot be kept on this device: '
        '${error.message ?? error.code}',
      );
    }
  }

  @override
  Future<String?> read() => _try(() => _storage.read(key: entry));

  @override
  Future<void> write(String text) =>
      _try(() => _storage.write(key: entry, value: text));
}

/// The app's registration at Google that it was built with, if any.
const OAuthClient _builtIn = (
  id: String.fromEnvironment('GCAL_CLIENT_ID'),
  secret: String.fromEnvironment('GCAL_CLIENT_SECRET'),
);

/// The user's calendars on the device the app runs on.
///
/// `GCAL_SERVER` names a stand-in for Google's servers and `GCAL_PROFILE` a
/// set of files of its own, so that a trial never meets the real calendars.
CalendarRepository deviceRepository([Map<String, String>? environment]) {
  final given = environment ?? Platform.environment;
  final server =
      given['GCAL_SERVER'] ?? const String.fromEnvironment('GCAL_SERVER');
  final profile =
      given['GCAL_PROFILE'] ?? const String.fromEnvironment('GCAL_PROFILE');
  String name(String what) => profile.isEmpty ? what : '$what-$profile';
  FileStore file(String what) => FileStore(() async {
    final directory = await getApplicationSupportDirectory();
    return '${directory.path}/${name(what)}.json';
  });
  return CalendarRepository(
    signedIn: Accounts(
      oauth: OAuth(
        client: http.Client(),
        servers: GoogleServers(server),
        door: Platform.isAndroid ? signInPort : 0,
        // They are at the real Google, never at a stand-in.
        phone: Platform.isAndroid && server.isEmpty
            ? const AndroidAccounts()
            : null,
      ),
      secrets: SecureStore(name('accounts')),
      app: _builtIn,
    ),
    open: openBrowser,
    local: LocalCopy(
      cache: file('calendars'),
      outbox: file('unsent'),
      tasks: Platform.isAndroid ? file('tasks') : null,
    ),
    maps: MapsTrips(client: http.Client(), kept: file('maps-links')),
  );
}

/// Shows [page] in the browser, over the app where the device can do that.
/// Returns whether it worked.
Future<bool> openBrowser(Uri page) async {
  try {
    final over = await supportsLaunchMode(LaunchMode.inAppBrowserView);
    return await launchUrl(
      page,
      mode: over ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication,
    );
  } on PlatformException {
    return false;
  }
}

/// Opens [link] in the app that is made for it.
Future<bool> openLink(Uri link) async {
  try {
    return await launchUrl(link, mode: LaunchMode.externalApplication);
  } on PlatformException {
    return false;
  }
}
