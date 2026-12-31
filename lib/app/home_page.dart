import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:google_calendar_client/app/add_all_page.dart';
import 'package:google_calendar_client/app/ask.dart';
import 'package:google_calendar_client/app/edit_page.dart';
import 'package:google_calendar_client/app/event_page.dart';
import 'package:google_calendar_client/app/kept_inbox.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/month_view.dart';
import 'package:google_calendar_client/app/pager.dart';
import 'package:google_calendar_client/app/schedule_view.dart';
import 'package:google_calendar_client/app/side_panel.dart';
import 'package:google_calendar_client/app/status_line.dart';
import 'package:google_calendar_client/app/time_grid.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/core/views.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:google_calendar_client/sync/google_settings.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The calendars, a month, week or day at a time or as a list.
class HomePage extends StatefulWidget {
  /// Shows [repository], which has at least one account.
  const new({required this.repository, required this.openLink, super.key});

  /// The user's calendars.
  final CalendarRepository repository;

  /// Opens links.
  final OpenLink openLink;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  CalendarRepository get _repository => widget.repository;

  late CalendarView _view = CalendarView.values.firstWhere(
    (view) => view.name == _repository.view,
    orElse: () => CalendarView.month,
  );
  late DateTime _day = dayOf(_repository.now());
  final _hours = HoursShown();

  // Where the user was before a tap on a day led to it.
  (CalendarView, DateTime)? _before;

  // Android keeps what other apps hand over until it is taken here.
  static const _handed = OptionalMethodChannel('google_calendar_client/handed');
  late final _kept = KeptInbox(_repository);

  @override
  void initState() {
    super.initState();
    // Answered at once: the page it opens may stay open for long.
    _handed.setMethodCallHandler((_) async => unawaited(_takeHanded()));
    unawaited(_takeHanded());
    _kept.open();
  }

  @override
  void dispose() {
    _kept.close();
    _handed.setMethodCallHandler(null);
    super.dispose();
  }

  void _show(CalendarView view, DateTime day, {bool forth = false}) {
    setState(() {
      _before = forth && view != _view ? (_view, _day) : null;
      _view = view;
      _day = dayOf(day);
    });
    if (_repository.view != view.name) _repository.view = view.name;
    final (from, to) = view.range(_day, _repository.weekStart);
    _repository.look(from, to);
  }

  void _step(int pages) => _show(_view, _view.step(_day, pages));

  void _today() => _show(_view, _repository.now());

  void _openDay(DateTime day) => _show(CalendarView.day, day, forth: true);

  Future<void> _pickDay() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(1970),
      lastDate: DateTime(2200),
    );
    if (day != null) _show(_view, day);
  }

  // Changes.

  void _told(Done? done) {
    if (done == null || !mounted) return;
    final (words, group) = done;
    showToast(
      context,
      words,
      action: (label: 'Undo', onPressed: () => _repository.undo(group)),
    );
  }

  Future<void> _open(CalEvent event) async => _told(
    await showPanel<Done>(
      context,
      EventPage(
        repository: _repository,
        event: event,
        openLink: widget.openLink,
      ),
    ),
  );

  // Where new events go unless the user chooses; says so when there is none.
  CalendarInfo? _target() {
    final calendar = _repository.writable.firstOrNull;
    if (calendar == null) {
      showError(context, 'Read-only');
    }
    return calendar;
  }

  Future<void> _takeHanded() async {
    final text = await _handed.invokeMethod<String>('take');
    if (text == null || !mounted) return;
    final List<Handed> events;
    try {
      events = readHanded(text, _repository.now());
    } on FormatException {
      showError(context, 'Unreadable');
      return;
    }
    final calendar = _target();
    if (events.isEmpty || calendar == null) return;
    _show(_view, events.first.start);
    _told(
      await showPanel<Done>(
        context,
        events.length == 1
            ? EditPage(
                repository: _repository,
                draft: Draft.handed(events.single, calendar),
                openLink: widget.openLink,
              )
            : AddAllPage(
                repository: _repository,
                events: events,
                calendar: calendar,
                openLink: widget.openLink,
              ),
      ),
    );
  }

  Future<void> _new(DateTime start) async {
    final calendar = _target();
    if (calendar == null) return;
    final draft = Draft(
      calendar: calendar,
      start: start,
      end: start.add(const Duration(hours: 1)),
    );
    _told(
      await showPanel<Done>(
        context,
        EditPage(
          repository: _repository,
          draft: draft,
          openLink: widget.openLink,
        ),
      ),
    );
  }

  // On the day that is shown, at the next full hour.
  Future<void> _newOn(DateTime day) {
    final hour = _repository.now().hour + 1;
    return _new(DateTime(day.year, day.month, day.day, hour));
  }

  Future<void> _newHere() {
    final today = dayOf(_repository.now());
    final (from, to) = _view.range(_day, _repository.weekStart);
    final here = !today.isBefore(from) && today.isBefore(to);
    return _newOn(here ? today : _day);
  }

  // Screens.

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final body = Column(
      children: [
        StatusLine(repository: _repository, openLink: widget.openLink),
        Expanded(child: _days()),
      ],
    );
    return PopScope(
      canPop: _before == null,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        final (view, day) = _before!;
        _show(view, day);
      },
      child: CallbackShortcuts(
        bindings: _keys(),
        child: Focus(
          autofocus: true,
          child: AppPage(
            name: 'Calendar',
            body: body,
            bottomNavigationBar: _controls(context, wide: wide),
            floatingActionButton: FloatingActionButton(
              tooltip: 'New',
              onPressed: _newHere,
              child: const Icon(Icons.add),
            ),
          ),
        ),
      ),
    );
  }

  Map<ShortcutActivator, VoidCallback> _keys() => {
    for (final (key, action) in [
      (LogicalKeyboardKey.keyT, _today),
      (LogicalKeyboardKey.keyJ, () => _step(1)),
      (LogicalKeyboardKey.keyN, () => _step(1)),
      (LogicalKeyboardKey.keyK, () => _step(-1)),
      (LogicalKeyboardKey.keyP, () => _step(-1)),
      (LogicalKeyboardKey.keyM, () => _show(CalendarView.month, _day)),
      (LogicalKeyboardKey.keyW, () => _show(CalendarView.week, _day)),
      (LogicalKeyboardKey.keyD, () => _show(CalendarView.day, _day)),
      (LogicalKeyboardKey.keyA, () => _show(CalendarView.schedule, _day)),
      (LogicalKeyboardKey.keyC, _newHere),
      (LogicalKeyboardKey.keyR, _repository.sync),
    ])
      SingleActivator(key): action,
  };

  Future<void> _calendars() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ListenableBuilder(
      listenable: _repository,
      builder: (_, _) => SidePanel(repository: _repository),
    ),
  );

  // Under the days: the grid never scrolls, so nothing may lie over it.
  Widget _controls(BuildContext context, {required bool wide}) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Calendars',
            icon: const Icon(Icons.menu),
            onPressed: _calendars,
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              // As high as the button: a bottom bar may be any height.
              heightFactor: 1,
              child: TextButton(
                onPressed: _pickDay,
                child: Text(DateFormat(wide ? 'MMMM y' : 'MMM y').format(_day)),
              ),
            ),
          ),
          if (wide) ...[
            IconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _step(-1),
            ),
            IconButton(
              tooltip: 'Forward',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _step(1),
            ),
          ],
          IconButton(
            tooltip: 'Today',
            icon: const Icon(Icons.today),
            onPressed: _today,
          ),
          if (wide)
            SegmentedButton<CalendarView>(
              showSelectedIcon: false,
              segments: [
                for (final view in CalendarView.values)
                  ButtonSegment(value: view, label: Text(view.label)),
              ],
              selected: {_view},
              onSelectionChanged: (views) => _show(views.single, _day),
            )
          else
            AppMenuField<CalendarView>(
              tooltip: 'View',
              initialValue: _view,
              items: [
                for (final view in CalendarView.values)
                  DropdownMenuItem(value: view, child: Text(view.label)),
              ],
              onChanged: (view) => _show(view!, _day),
            ),
        ],
      ),
    ),
  );

  Widget _days() => _view == CalendarView.schedule
      ? ScheduleView(
          repository: _repository,
          day: _day,
          onEvent: _open,
          onDay: _openDay,
        )
      : Pager(
          key: ValueKey((_view, _repository.weekStart)),
          view: _view,
          day: _day,
          weekStart: _repository.weekStart,
          onSwiped: (day) => _show(_view, day),
          page: (day) => _view == CalendarView.month
              ? MonthView(
                  repository: _repository,
                  day: day,
                  onEvent: _open,
                  onDay: _openDay,
                  onNew: _newOn,
                )
              : TimeGrid(
                  repository: _repository,
                  from: day,
                  days: _view == CalendarView.week ? 7 : 1,
                  hours: _hours,
                  onEvent: _open,
                  onDay: _openDay,
                  onNew: _new,
                ),
        );
}
