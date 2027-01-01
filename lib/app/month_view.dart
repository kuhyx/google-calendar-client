import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/views.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/google_settings.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Opens an event.
typedef OpenEvent = void Function(CalEvent event);

/// Something to do with a day, or with a time of it.
typedef OnDay = void Function(DateTime day);

/// The height of an event's box in a row of days.
double rowHeight(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(18);

/// A month, a row for each week.
class MonthView extends StatelessWidget {
  /// Shows the month that [day] is in.
  const new({
    required this.repository,
    required this.day,
    required this.onDay,
    required this.onNew,
    super.key,
  });

  /// Where the events come from.
  final CalendarRepository repository;

  /// A day of the month.
  final DateTime day;

  /// Shows a day.
  final OnDay onDay;

  /// Adds an event on a day.
  final OnDay onNew;

  @override
  Widget build(BuildContext context) {
    final (from, to) = CalendarView.month.range(day, repository.weekStart);
    final names = DateFormat('EEE');
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Text(
                  names.format(addDays(from, i)),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
          ],
        ),
        for (var week = from; week.isBefore(to); week = addDays(week, 7))
          Expanded(child: _week(context, week)),
      ],
    );
  }

  Widget _week(BuildContext context, DateTime from) {
    final line = Theme.of(context).colorScheme.outline;
    final events = repository.eventsIn(from, addDays(from, 7));
    final all = bars(events, from, 7);
    final height = rowHeight(context);
    final today = dayOf(repository.now());
    return LayoutBuilder(
      builder: (context, size) {
        const top = 26.0;
        final width = size.maxWidth / 7;
        final rows = ((size.maxHeight - top) / height).floor();
        final full = {
          for (final bar in all)
            if (bar.row >= rows)
              for (var i = bar.first; i <= bar.last; i++) i,
        };
        bool fits(Bar bar) =>
            bar.row < rows - 1 ||
            (bar.row < rows &&
                !full.any((day) => day >= bar.first && day <= bar.last));
        int hidden(int day) => all
            .where((bar) => day >= bar.first && day <= bar.last && !fits(bar))
            .length;
        return Stack(
          children: [
            for (var i = 0; i < 7; i++)
              Positioned(
                left: i * width,
                width: width,
                top: 0,
                bottom: 0,
                child: _Cell(
                  day: addDays(from, i),
                  today: today,
                  faded: addDays(from, i).month != day.month,
                  events: [
                    for (final bar in all)
                      if (i >= bar.first && i <= bar.last) bar.event,
                  ],
                  more: hidden(i),
                  onDay: onDay,
                  onNew: onNew,
                ),
              ),
            // The lines of the grid: above the week and between its days.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: Divider(height: 1, color: line),
            ),
            for (var i = 1; i < 7; i++)
              Positioned(
                left: i * width,
                top: 0,
                bottom: 0,
                child: VerticalDivider(width: 1, color: line),
              ),
            for (final bar in all.where(fits))
              Positioned(
                left: bar.first * width + 1,
                width: (bar.last - bar.first + 1) * width - 2,
                top: top + bar.row * height,
                height: height,
                // Too low to be a target: a tap goes through to the day,
                // which lists the events large, and the day says their names.
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: EventBox(
                      repository: repository,
                      event: bar.event,
                      text: _text(context, bar.event, width),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  // The time only where the name still fits beside it.
  static String _text(BuildContext context, CalEvent event, double width) =>
      event.spansDays || width < 110
      ? event.title
      : '${Times.of(context).time(event.start)} ${event.title}';
}

class _Cell extends StatelessWidget {
  const new({
    required this.day,
    required this.today,
    required this.faded,
    required this.events,
    required this.more,
    required this.onDay,
    required this.onNew,
  });

  final DateTime day;
  final DateTime today;
  final bool faded;
  final List<CalEvent> events;
  final int more;
  final OnDay onDay;
  final OnDay onNew;

  @override
  Widget build(BuildContext context) => AppTap(
    label: [
      Times.of(context).day(day),
      for (final event in events) event.title,
    ].join(', '),
    onTap: () => onDay(day),
    onLongPress: () => onNew(day),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: DayNumber(day: day, today: day == today, faded: faded),
        ),
        if (more > 0)
          Flexible(
            child: Text(
              '+$more',
              style: const TextStyle(
                fontSize: AppTextSize.caption,
                height: 1.2,
              ),
            ),
          ),
      ],
    ),
  );
}
