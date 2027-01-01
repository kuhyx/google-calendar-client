import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/month_view.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/views.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/google_settings.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// What comes from one day on, for a year.
class ScheduleView extends StatelessWidget {
  /// Lists the events from [day] on.
  const new({
    required this.repository,
    required this.day,
    required this.onEvent,
    required this.onDay,
    super.key,
  });

  /// Where the events come from.
  final CalendarRepository repository;

  /// The first day.
  final DateTime day;

  /// Opens an event.
  final OpenEvent onEvent;

  /// Shows a day.
  final OnDay onDay;

  @override
  Widget build(BuildContext context) {
    final (from, to) = CalendarView.schedule.range(day, repository.weekStart);
    // The first day is always there, to say so when it is free.
    final days = {
      from: const <CalEvent>[],
      ...byDay(repository.eventsIn(from, to), from, to),
    }.entries.toList();
    return ListView.builder(
      key: ValueKey(from),
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: days.length + 1,
      // A context of its own for each row: one of the list's keeps the colours
      // of the theme that was there when the row was first built.
      itemBuilder: (_, index) => Builder(
        builder: (context) => index == days.length
            ? Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'Until ${Times.of(context).day(to)}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              )
            : _day(
                context,
                days[index].key,
                days[index].value,
                newMonth:
                    index == 0 ||
                    days[index - 1].key.month != days[index].key.month,
              ),
      ),
    );
  }

  Widget _day(
    BuildContext context,
    DateTime day,
    List<CalEvent> events, {
    required bool newMonth,
  }) {
    final small = Theme.of(context).textTheme.labelSmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (newMonth)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: SectionHeader(DateFormat('MMMM y').format(day)),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppTap(
              onTap: () => onDay(day),
              child: SizedBox(
                width: 64,
                child: Column(
                  children: [
                    Text(DateFormat('EEE').format(day), style: small),
                    DayNumber(
                      day: day,
                      today: day == dayOf(repository.now()),
                      size: 32,
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (events.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text('Free', style: small),
                    ),
                  for (final event in events) _event(context, day, event),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }

  Widget _event(BuildContext context, DateTime day, CalEvent event) {
    final times = Times.of(context);
    final days = daysBetween(event.start, lastDayOf(event)) + 1;
    final time = event.spansDays
        ? days == 1
              ? 'All-day'
              : 'Day ${daysBetween(event.start, day) + 1}/$days'
        : '${times.time(event.start)} – ${times.time(event.end)}';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      horizontalTitleGap: AppSpacing.sm,
      minLeadingWidth: 0,
      leading: AppDot(color: colorOf(repository, event)),
      title: Text(
        event.title,
        style: event.declined
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: Text(
        [time, if (event.place.name.isNotEmpty) event.place.name].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => onEvent(event),
    );
  }
}
