import 'package:google_calendar_client/sync/calendar_repository.dart';

/// What the user set at Google about how a calendar looks.
extension GoogleSettings on CalendarRepository {
  String? _setting(String name) => local.settings.values
      .map((settings) => settings[name] as String?)
      .nonNulls
      .firstOrNull;

  /// The first day of the week as in [DateTime.weekday]; Monday until Google
  /// said something else.
  int get weekStart => switch (_setting('weekStart')) {
    '0' => DateTime.sunday,
    '6' => DateTime.saturday,
    _ => DateTime.monday,
  };

  /// Whether times are shown as 15:00, if Google knows.
  bool? get use24Hours => switch (_setting('format24HourTime')) {
    final String text => text == 'true',
    _ => null,
  };
}
