import 'dart:async';
import 'dart:math';

import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/month_view.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/lanes.dart';
import 'package:google_calendar_client/core/views.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

const double _gutter = 52;
const double _hour = 52;

/// Remembers which hours are on the screen while the days change.
class HoursShown {
  /// How far it is scrolled down.
  double offset = 7 * _hour;
}

/// Days side by side with their hours.
class TimeGrid extends StatefulWidget {
  /// Shows [days] days from [from] on.
  const new({
    required this.repository,
    required this.from,
    required this.days,
    required this.hours,
    required this.onEvent,
    required this.onDay,
    required this.onNew,
    super.key,
  });

  /// Where the events come from.
  final CalendarRepository repository;

  /// The first day.
  final DateTime from;

  /// How many days.
  final int days;

  /// The hours to show first.
  final HoursShown hours;

  /// Opens an event.
  final OpenEvent onEvent;

  /// Shows a day.
  final OnDay onDay;

  /// Adds an event at a time.
  final OnDay onNew;

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<TimeGrid> {
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: widget.hours.offset,
  )..addListener(() => widget.hours.offset = _scroll.offset);

  // Moves the line that shows the time.
  late final Timer _minutes;

  @override
  void initState() {
    super.initState();
    _minutes = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _minutes.cancel();
    _scroll.dispose();
    super.dispose();
  }

  List<DateTime> get _days => [
    for (var i = 0; i < widget.days; i++) addDays(widget.from, i),
  ];

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          const SizedBox(width: _gutter),
          for (final day in _days) Expanded(child: _head(context, day)),
        ],
      ),
      _wholeDays(context),
      const Divider(height: 1),
      Expanded(
        child: SingleChildScrollView(
          controller: _scroll,
          child: SizedBox(
            height: 24 * _hour,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: _gutter, child: _hours(context)),
                for (final day in _days) Expanded(child: _day(context, day)),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  // one-look: a day head of the calendar grid, not a control.
  Widget _head(BuildContext context, DateTime day) => InkWell(
    onTap: () => widget.onDay(day),
    child: Semantics(
      button: true,
      label: Times.of(context).day(day),
      excludeSemantics: true,
      child: Column(
        children: [
          Text(
            DateFormat('EEE').format(day),
            style: Theme.of(context).textTheme.labelSmall,
          ),
          DayNumber(
            day: day,
            today: day == dayOf(widget.repository.now()),
            size: 32,
          ),
        ],
      ),
    ),
  );

  Widget _wholeDays(BuildContext context) {
    final to = addDays(widget.from, widget.days);
    final all = bars(
      widget.repository
          .eventsIn(widget.from, to)
          .where((event) => event.spansDays)
          .toList(),
      widget.from,
      widget.days,
    );
    if (all.isEmpty) return const SizedBox(height: AppSpacing.xs);
    final height = rowHeight(context);
    final rows = all.map((bar) => bar.row).reduce(max) + 1;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * 5.5),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.only(left: _gutter),
          child: SizedBox(
            height: rows * height,
            child: LayoutBuilder(
              builder: (context, size) {
                final width = size.maxWidth / widget.days;
                return Stack(
                  children: [
                    for (final bar in all)
                      Positioned(
                        left: bar.first * width,
                        width: (bar.last - bar.first + 1) * width,
                        top: bar.row * height,
                        height: height,
                        child: _box(bar.event, bar.event.title, 1),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _box(CalEvent event, String text, int lines) => EventBox(
    repository: widget.repository,
    event: event,
    text: text,
    lines: lines,
    onTap: () => widget.onEvent(event),
  );

  Widget _hours(BuildContext context) => Stack(
    children: [
      for (var hour = 1; hour < 24; hour++)
        Positioned(
          top: hour * _hour - 8,
          right: AppSpacing.xs,
          child: Text(
            Times.of(context).hour(hour),
            textScaler: TextScaler.noScaling,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
    ],
  );

  static double _y(DateTime time) => (time.hour + time.minute / 60) * _hour;

  Widget _day(BuildContext context, DateTime day) {
    final colors = Theme.of(context).colorScheme;
    final next = addDays(day, 1);
    final placed = lanes([
      for (final event in widget.repository.eventsIn(day, next))
        if (!event.spansDays) event,
    ]);
    final now = widget.repository.now();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (tap) {
        final half = tap.localPosition.dy ~/ (_hour / 2);
        widget.onNew(DateTime(day.year, day.month, day.day, 0, half * 30));
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: colors.outline)),
        ),
        child: LayoutBuilder(
          builder: (context, size) => Stack(
            children: [
              for (var hour = 1; hour < 24; hour++)
                Positioned(
                  top: hour * _hour,
                  left: 0,
                  right: 0,
                  child: Divider(height: 1, color: colors.outline),
                ),
              for (final (:event, :column, :columns) in placed)
                _placed(day, next, event, size.maxWidth / columns, column),
              if (day == dayOf(now))
                Positioned(
                  top: _y(now) - 1,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Container(
                      key: const Key('now'),
                      height: 2,
                      color: colors.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placed(
    DateTime day,
    DateTime next,
    CalEvent event,
    double width,
    int column,
  ) {
    final top = event.start.isBefore(day) ? 0.0 : _y(event.start);
    final bottom = event.end.isBefore(next) ? _y(event.end) : 24 * _hour;
    final height = max(bottom - top, _hour / 3);
    return Positioned(
      left: column * width,
      width: width,
      top: top,
      height: height,
      child: _box(
        event,
        height < 30
            ? event.title
            : [
                event.title,
                Times.of(context).time(event.start),
                if (event.place.name.isNotEmpty) event.place.name,
              ].join('\n'),
        max(1, height ~/ 15),
      ),
    );
  }
}
