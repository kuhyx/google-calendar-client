import 'package:google_calendar_client/app/calendar_app.dart';
import 'package:google_calendar_client/app/device.dart';
import 'package:google_calendar_client/site/site.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(
  CalendarApp(
    repository: siteApp ? siteRepository() : deviceRepository(),
    openLink: openLink,
  ),
);
