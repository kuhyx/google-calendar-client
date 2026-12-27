import 'package:google_calendar_client/app/calendar_app.dart';
import 'package:google_calendar_client/app/device.dart';
import 'package:google_calendar_client/app/kept_inbox.dart';
import 'package:google_calendar_client/site/site.dart';
import 'package:material_ui/material_ui.dart';

/// The account that `--sign-in=me@example.com` in [arguments] names.
String? accountIn(List<String> arguments) {
  const option = '--sign-in=';
  return arguments
      .where((argument) => argument.startsWith(option))
      .firstOrNull
      ?.substring(option.length);
}

/// What Android runs, without a screen, when another app keeps events here
/// while this one is shut (`KeepJob.kt`).
@pragma('vm:entry-point')
Future<void> keepJob() {
  WidgetsFlutterBinding.ensureInitialized();
  return bringKeptAlone(deviceRepository());
}

void main([List<String> arguments = const []]) => runApp(
  CalendarApp(
    repository: siteApp ? siteRepository() : deviceRepository(),
    openLink: openLink,
    signInAs: accountIn(arguments),
  ),
);
