import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:google_calendar_client/app/ask.dart';
import 'package:google_calendar_client/app/calendar_field.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/place_map.dart';
import 'package:google_calendar_client/app/repeat_field.dart';
import 'package:google_calendar_client/app/trip_view.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/html_text.dart';
import 'package:google_calendar_client/core/place.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trip_map/trip_map.dart';

/// Changes an event or makes a new one. Closes with a [Done] when it did.
class EditPage extends StatefulWidget {
  /// Starts with [draft], which is what [event] is now if there is one.
  const new({
    required this.repository,
    required this.draft,
    required this.openLink,
    this.event,
    super.key,
  });

  /// Takes the change.
  final CalendarRepository repository;

  /// What the fields start with.
  final Draft draft;

  /// Opens the trip that the event is.
  final OpenLink openLink;

  /// The event to change; null for a new one.
  final CalEvent? event;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  late final Draft _old = widget.draft;
  late final String _oldText = htmlText(_old.description);
  late final _title = TextEditingController(text: _old.title);
  late final EventPlace _oldPlace = readPlace(_old.location);
  late final _place = TextEditingController(text: _oldPlace.name);
  late MapLink? _link = _oldPlace.link;
  late String _placeBefore = _oldPlace.name;
  late String _trip = _old.trip;
  late final _text = TextEditingController(text: _oldText);
  late final _guests = TextEditingController(
    text: _old.guests.map((guest) => guest['email']).join(', '),
  );
  late CalendarInfo _calendar = _old.calendar;
  late DateTime _start = _old.start;
  late DateTime _end = _old.end;
  late bool _allDay = _old.allDay;
  late String? _color = _old.colorId;
  late Rule? _rule = ruleOf(_old.recurrence);
  bool _newRule = false;
  late final String _before;

  @override
  void initState() {
    super.initState();
    _before = _mark();
  }

  @override
  void dispose() {
    for (final field in [_title, _place, _text, _guests]) {
      field.dispose();
    }
    super.dispose();
  }

  // All that was typed, to see whether anything was.
  String _mark() => [
    for (final field in [_title, _place, _text, _guests]) field.text,
    _link?.url,
    _trip,
    _calendar.id,
    _start,
    _end,
    _allDay,
    _color,
    _newRule,
  ].join('\u0000');

  bool get _repeats => widget.event?.repeats ?? false;

  // Moves the start; the length stays and the rule comes along.
  void _startAt(DateTime start) => setState(() {
    _end = _allDay
        ? addDays(start, daysBetween(_start, _end))
        : start.add(_end.difference(_start));
    _rule = _rule?.moved(daysBetween(_start, start), start);
    _start = start;
  });

  void _wholeDays({required bool on}) => setState(() {
    _allDay = on;
    if (on) {
      final last = _end.isAfter(_start)
          ? _end.subtract(const Duration(microseconds: 1))
          : _start;
      _start = dayOf(_start);
      _end = addDays(last, 1);
    } else {
      _start = _at(_start, 9, 0);
      _end = _at(addDays(_end, -1), 10, 0);
    }
  });

  // A pasted link is whole. One typed by hand is a link to some other spot
  // before its last digit, so that waits until the field is left.
  void _placeTyped(String text) {
    final before = _placeBefore.toLowerCase();
    _placeBefore = text;
    final link = readPlace(text).link;
    if (link == null) return;
    final url = '${link.url}'.toLowerCase();
    if (!before.contains(url.substring(0, url.length - 1))) _readLink();
  }

  // A link to a map is not for reading: it becomes the map below the field.
  void _readLink() {
    final (:name, :link) = readPlace(_place.text);
    if (link == null) return;
    setState(() => _link = link);
    _placeBefore = name;
    _place.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );
  }

  Future<DateTime?> _askDay(DateTime day) => showDatePicker(
    context: context,
    initialDate: day,
    firstDate: DateTime(1900),
    lastDate: DateTime(2200),
  );

  Future<TimeOfDay?> _askTime(DateTime time) => showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(time),
  );

  static DateTime _at(DateTime day, int hour, int minute) =>
      DateTime(day.year, day.month, day.day, hour, minute);

  List<Json> _invited() {
    final known = {for (final guest in _old.guests) guest['email']: guest};
    return [
      for (final email in _guests.text.split(RegExp(r'[,;\s]+')))
        if (email.isNotEmpty) known[email] ?? {'email': email},
    ];
  }

  Draft _draft() => Draft(
    calendar: _calendar,
    start: _start,
    end: _end,
    title: _title.text.trim(),
    allDay: _allDay,
    recurrence: !_newRule
        ? _old.recurrence
        : switch (_rule) {
            null => const [],
            final rule when _old.recurrence.isEmpty => ['$rule'],
            final rule => mapRules(_old.recurrence, (_) => rule),
          },
    location: [_place.text.trim(), ?_link?.url].join(' ').trim(),
    // Text that was not touched keeps its formatting.
    description: _text.text == _oldText ? _old.description : _text.text.trim(),
    colorId: _color,
    guests: _invited(),
    trip: _trip,
  );

  Future<void> _save() async {
    _readLink();
    final event = widget.event;
    final draft = _draft();
    final wrong = draft.guests
        .map((guest) => '${guest['email']}')
        .where((email) => !email.contains('@'));
    if (_end.isBefore(_start) || (_allDay && _end == _start)) {
      return _complain('Ends: ${Times.of(context).day(_end)}');
    }
    if (wrong.isNotEmpty) return _complain('Invalid: ${wrong.first}');
    if (event != null && _mark() == _before) return Navigator.of(context).pop();
    final scope = _repeats
        ? await askScope(context, 'Change', one: !_newRule)
        : Scope.one;
    if (scope == null || !mounted) return;
    final invited =
        (event?.hasGuests ?? false) ||
        draft.guests.any((guest) => guest['self'] != true);
    final tell = invited ? await askGuests(context) : false;
    if (tell == null || !mounted) return;
    final repository = widget.repository;
    final done = event == null
        ? ('Added', repository.add(draft, tellGuests: tell))
        : ('Changed', repository.edit(event, draft, scope, tellGuests: tell));
    Navigator.of(context).pop(done);
  }

  void _complain(String text) => showError(context, text);

  Future<void> _close() async {
    if (_mark() != _before &&
        !await confirmDestructive(
          context,
          title: 'Discard?',
          message: _title.text.isEmpty ? 'Unsaved' : _title.text,
          confirmLabel: 'Discard',
        )) {
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) => popped ? null : _close(),
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      },
      child: FocusScope(
        autofocus: true,
        child: AppPage(
          name: widget.event == null ? 'New' : 'Edit',
          // Above the keyboard, which the bottom bar's place does not do.
          bottomNavigationBar: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: FilledButton(
                  onPressed: _save,
                  child: const Text('Save'),
                ),
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              for (final field in _fields(context))
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: field,
                ),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _fields(BuildContext context) => [
    TextField(
      controller: _title,
      // What another app filled in is read first, without a keyboard over it.
      autofocus: widget.event == null && _old.title.isEmpty,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Title'),
    ),
    CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('All-day'),
      value: _allDay,
      onChanged: (on) => _wholeDays(on: on!),
    ),
    _when('Starts', _start, _start, _startAt),
    // The day after the last one is how a calendar counts, not how one speaks.
    _when(
      'Ends',
      _allDay ? addDays(_end, -1) : _end,
      _end,
      (time) => setState(() => _end = _allDay ? addDays(time, 1) : time),
    ),
    _calendars(),
    RepeatField(
      rule: _rule,
      start: _start,
      allDay: _allDay,
      onChanged: (rule) => setState(() {
        _rule = rule;
        _newRule = true;
      }),
    ),
    Focus(
      onFocusChange: (_) => _readLink(),
      canRequestFocus: false,
      skipTraversal: true,
      child: TextField(
        controller: _place,
        onChanged: _placeTyped,
        // A pasted Google Maps link becomes a map.
        decoration: const InputDecoration(
          labelText: 'Place',
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.link, size: 18),
              Icon(Icons.arrow_right, size: 18),
              Icon(Icons.map_outlined, size: 18),
              SizedBox(width: 12),
            ],
          ),
        ),
      ),
    ),
    if (TripRoute.read(_trip) case final trip?)
      TripView(
        trip.startingAt(_start),
        openLink: widget.openLink,
        onRemove: () => setState(() => _trip = ''),
      )
    else if (_link case final link?)
      Stack(
        alignment: Alignment.topRight,
        children: [
          PlaceMap(link),
          IconButton.filled(
            tooltip: 'Remove',
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _link = null),
          ),
        ],
      ),
    if (!widget.repository.signedIn.alone)
      TextField(
        controller: _guests,
        keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(
          labelText: 'Guests',
          hintText: 'ann@example.com, bob@example.com',
        ),
      ),
    TextField(
      controller: _text,
      minLines: 3,
      maxLines: null,
      decoration: const InputDecoration(labelText: 'Text'),
    ),
    _colors(context),
  ];

  Widget _when(
    String label,
    DateTime day,
    DateTime time,
    ValueChanged<DateTime> onChanged,
  ) {
    final times = Times.of(context);
    return Row(
      children: [
        SizedBox(width: 56, child: Text(label)),
        Expanded(
          child: Wrap(
            children: [
              TextButton(
                onPressed: () async {
                  final to = await _askDay(day);
                  if (to != null) onChanged(_at(to, time.hour, time.minute));
                },
                child: Text(times.day(day)),
              ),
              if (!_allDay)
                TextButton(
                  onPressed: () async {
                    final to = await _askTime(time);
                    if (to != null) onChanged(_at(time, to.hour, to.minute));
                  },
                  child: Text(times.time(time)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _calendars() => CalendarField(
    value: _calendar,
    choices: widget.repository.writable.where(
      // Google moves events between calendars of one account only.
      (other) => widget.event == null || other.account == widget.event!.account,
    ),
    helper: _repeats ? 'Locked' : null,
    onChanged: _repeats
        ? null
        : (calendar) => setState(() => _calendar = calendar),
  );

  Widget _colors(BuildContext context) => Wrap(
    children: [
      for (final (id, name, color) in [
        (null, 'Default', _calendar.color),
        for (final MapEntry(:key, :value) in eventColors.entries)
          (key, value.$1, value.$2),
      ])
        IconButton(
          tooltip: name,
          isSelected: id == _color,
          icon: CircleAvatar(radius: 14, backgroundColor: Color(color)),
          selectedIcon: CircleAvatar(
            radius: 14,
            backgroundColor: Color(color),
            child: Icon(
              Icons.check,
              size: AppTextSize.body,
              color: Color(color).computeLuminance() > 0.18
                  ? AppPalette.onFill
                  : AppPalette.textOnDark,
            ),
          ),
          onPressed: () => setState(() => _color = id),
        ),
    ],
  );
}
