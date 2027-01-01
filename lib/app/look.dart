import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/views.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The width from which the calendars stand beside the days.
const double wideWidth = 1000;

/// Whether [context] has room for the calendars beside the days.
bool isWide(BuildContext context) => MediaQuery.widthOf(context) >= wideWidth;

/// Dates and times in words.
class Times {
  /// Writes 15:00 when [use24Hours], else 3:00 PM.
  const new({required this.use24Hours});

  /// What [context] says.
  factory of(BuildContext context) =>
      Times(use24Hours: MediaQuery.alwaysUse24HourFormatOf(context));

  /// Whether hours count to 24.
  final bool use24Hours;

  static final _day = DateFormat('EEE d MMM y');
  static final _short = DateFormat('EEE d MMM');

  /// Such as 15:00.
  String time(DateTime time) =>
      DateFormat(use24Hours ? 'HH:mm' : 'h:mm a').format(time);

  /// Such as 15:00 or 3 PM, for a full [hour].
  String hour(int hour) =>
      DateFormat(use24Hours ? 'HH:mm' : 'h a')
          .format(DateTime(2000, 1, 1, hour));

  /// Such as Wed 23 Dec 2026.
  String day(DateTime day) => _day.format(day);

  /// When [event] is, with its day.
  String when(CalEvent event) =>
      span(event.start, event.end, allDay: event.allDay);

  /// From [from] to [to], with the day.
  String span(DateTime from, DateTime to, {required bool allDay}) {
    final last = lastDay(from, to);
    final oneDay = dayOf(from) == last;
    final start = oneDay || from.year != last.year
        ? day(from)
        : _short.format(from);
    if (allDay) return oneDay ? start : '$start – ${day(last)}';
    if (from == to) return '$start, ${time(from)}';
    return oneDay
        ? '$start, ${time(from)} – ${time(to)}'
        : '$start, ${time(from)} – ${day(to)}, ${time(to)}';
  }
}

/// The colour [event] is shown in.
Color colorOf(CalendarRepository repository, CalEvent event) =>
    Color(eventColors[event.colorId]?.$2 ?? repository.calendarOf(event).color);

/// An event as a box with its name, marked with its colour.
class EventBox extends StatelessWidget {
  /// Shows [text], which tells about [event].
  const new({
    required this.repository,
    required this.event,
    required this.text,
    this.onTap,
    this.lines = 1,
    super.key,
  });

  /// Knows the calendars.
  final CalendarRepository repository;

  /// What it stands for.
  final CalEvent event;

  /// The words in it.
  final String text;

  /// How many lines of [text] fit.
  final int lines;

  /// Opens the event; null where the box only shows it.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final declined = event.declined;
    // The calendar's colour is the line at the start.
    final words = AppQuote(
      color: colorOf(repository, event),
      child: SizedBox(
        width: double.infinity,
        child: Text(
          text,
          maxLines: lines,
          overflow: TextOverflow.clip,
          softWrap: lines > 1,
          style: TextStyle(
            fontSize: AppTextSize.caption,
            height: 1.2,
            decoration: declined ? TextDecoration.lineThrough : null,
          ),
        ),
      ),
    );
    final silent = ExcludeSemantics(child: words);
    // One node that says the whole time and keeps the tap and the focus.
    final plain = onTap == null && declined;
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        label: '${event.title}, ${Times.of(context).when(event)}',
        child: Padding(
          padding: const EdgeInsets.all(0.5),
          // A declined event has no fill of its own.
          child: plain
              ? silent
              : declined
              ? AppTap(onTap: onTap, child: silent)
              : AppCard(onTap: onTap, padding: EdgeInsets.zero, child: silent),
        ),
      ),
    );
  }
}

/// The number of a day, with a line around today's.
class DayNumber extends StatelessWidget {
  /// Shows the number of [day].
  const new({
    required this.day,
    required this.today,
    this.size = 24,
    this.faded = false,
    super.key,
  });

  /// The day.
  final DateTime day;

  /// Whether it is today.
  final bool today;

  /// The width of the cell.
  final double size;

  /// Whether it is of another month.
  final bool faded;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: AppDayCell('${day.day}', onTap: null, today: today, muted: faded),
  );
}

/// Opens [page]: over everything on a phone, in a window of its own where there
/// is room. Escape goes back. Gives what the page was closed with.
Future<T?> showPanel<T>(BuildContext context, Widget page) {
  final navigator = Navigator.of(context);
  // The scope has the focus when no field has it: keys reach the shortcut.
  final panel = CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): navigator.maybePop,
    },
    child: FocusScope(autofocus: true, child: page),
  );
  return isWide(context)
      ? showDialog<T>(
          context: context,
          builder: (_) => AlertDialog(
            clipBehavior: Clip.antiAlias,
            contentPadding: EdgeInsets.zero,
            content: SizedBox(width: 560, height: 720, child: panel),
          ),
        )
      : navigator.push(MaterialPageRoute<T>(builder: (_) => panel));
}
