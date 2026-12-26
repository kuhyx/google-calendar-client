import 'dart:convert';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:google_calendar_client/sync/accounts.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:google_calendar_client/sync/send.dart';

/// The calendar without a screen, for a terminal or a script. Returns the exit
/// code. It asks Google itself and leaves the files of the app alone, so the
/// app may run meanwhile. [secrets] gives the sign-ins that the app keeps,
/// [say] hears the answer and [tell] what went wrong.
Future<int> runCli(
  List<String> arguments, {
  required OAuth oauth,
  required Future<String> Function() secrets,
  required void Function(String) say,
  required void Function(String) tell,
}) async {
  final cli = _Cli(oauth, secrets, say);
  try {
    await cli.runner.run(arguments);
    return 0;
  } on UsageException catch (error) {
    tell('$error');
    return 64;
  } on ApiException catch (error) {
    tell('$error');
    return 1;
  }
}

typedef _Do = Future<void> Function(ArgResults options, List<String> rest);

class _Verb extends Command<void> {
  new(
    this.name,
    this._takes,
    this.description,
    this._do, [
    void Function(ArgParser)? options,
  ]) {
    options?.call(argParser);
  }

  @override
  final String name;
  @override
  final String description;
  final String _takes;
  final _Do _do;

  @override
  String get invocation => 'calendar $name $_takes'.trim();

  @override
  void printUsage() => (runner! as _Runner)._say(usage);

  @override
  Future<void> run() async {
    final rest = argResults!.rest;
    if (rest.length != (_takes.isEmpty ? 0 : 1)) {
      usageException('It takes: $invocation');
    }
    await _do(argResults!, rest);
  }
}

class _Runner extends CommandRunner<void> {
  new(this._say)
    : super(
        'calendar',
        'Your Google calendars without a screen. A time is "2026-12-28 18:00"; '
            'a day alone, "2026-12-28", is the whole day.',
      );

  final void Function(String) _say;

  @override
  void printUsage() => _say(usage);
}

class _Cli {
  new(this.oauth, this.secrets, this.say) {
    void fields(ArgParser p) => p
      ..addOption('at', help: 'When it starts.')
      ..addOption('minutes', help: 'How long it takes; 60 for a new event.')
      ..addOption('place', help: 'Where it is.')
      ..addOption('notes', help: 'Its text.')
      ..addOption('color', allowed: _colors.keys, help: 'Its colour.')
      ..addMultiOption('popup', help: 'Remind so many minutes before.')
      ..addMultiOption('mail', help: 'Send an email so many minutes before.');
    void which(ArgParser p) => p.addOption(
      'days',
      allowed: ['one', 'following', 'all'],
      defaultsTo: 'one',
      help: 'Which days of a repeating event.',
    );
    [
      _Verb('calendars', '', 'All your calendars.', _calendars),
      _Verb('list', '', 'The events of some days.', _list, (p) {
        p
          ..addOption('from', help: 'The first day; today when not given.')
          ..addOption('to', help: 'The last day; a week on when not given.')
          ..addOption('search', defaultsTo: '', help: 'Only with this text.');
      }),
      _Verb('add', '<title>', 'Add an event.', _add, (p) {
        fields(p);
        p
          ..addOption('calendar', help: 'Its name or id; else your main one.')
          ..addOption('repeat', help: 'A rule, such as FREQ=WEEKLY;COUNT=4.');
      }),
      _Verb('change', '<id>', 'Change an event.', _change, (p) {
        fields(p);
        which(p);
        p.addOption('title', help: 'Its new name.');
      }),
      _Verb('delete', '<id>', 'Delete an event.', _delete, which),
    ].forEach(runner.addCommand);
  }

  final OAuth oauth;
  final Future<String> Function() secrets;
  final void Function(String) say;
  late final runner = _Runner(say)
    ..argParser.addFlag(
      'json',
      negatable: false,
      help: 'Print what Google says, as JSON.',
      callback: (on) => _json = on,
    );
  bool _json = false;

  Future<List<(Account, CalendarInfo)>> _all() async {
    final accounts = Accounts(
      oauth: oauth,
      secrets: MemoryStore(await secrets()),
      app: (id: '', secret: ''),
    );
    await accounts.load();
    return [
      for (final account in accounts.all)
        for (final json in await account.api.calendars())
          (account, CalendarInfo(account.email, json)),
    ];
  }

  void _show(Iterable<Json> all, Iterable<String> lines) =>
      _json ? say(jsonEncode([...all])) : lines.forEach(say);

  void _showEvents(List<(CalendarInfo, CalEvent)> all) => _show(
    all.map((e) => e.$2.json),
    all.map((e) {
      final (calendar, event) = e;
      final start = '${event.start}'.substring(0, event.allDay ? 10 : 16);
      final place = event.location;
      return [
        start,
        event.title,
        if (place.isNotEmpty) place,
        calendar.name,
        event.id,
      ].join('  ');
    }),
  );

  Future<void> _calendars(ArgResults _, List<String> _) async {
    final all = [for (final (_, calendar) in await _all()) calendar];
    _show(
      all.map((c) => c.json),
      all.map((c) => '${c.name}  ${c.id}${c.writable ? '' : '  (read only)'}'),
    );
  }

  DateTime _time(String text) =>
      DateTime.tryParse(text) ?? runner.usageException('No time: "$text"');

  int _number(String text) =>
      int.tryParse(text) ?? runner.usageException('No number: "$text"');

  static final Map<String, String> _colors = {
    for (final MapEntry(key: id, value: (name, _)) in eventColors.entries)
      name.toLowerCase(): id,
  };

  static bool _isDay(String text) => text.trim().length == 10;

  Future<void> _list(ArgResults options, List<String> _) async {
    final from = _time(options.option('from') ?? dateText(DateTime.now()));
    final last = options.option('to');
    final to = addDays(last == null ? from : _time(last), last == null ? 7 : 1);
    final text = options.option('search')!.toLowerCase();
    // Two accounts can have the same calendar.
    final seen = <String>{};
    final found = [
      for (final (account, calendar) in await _all())
        if (calendar.selected && seen.add(calendar.id))
          for (final json in await account.api.events(calendar.id, from, to))
            if ('${json['summary']} ${json['location']} ${json['description']}'
                .toLowerCase()
                .contains(text))
              (calendar, CalEvent(account.email, calendar.id, json)),
    ]..sort((a, b) => a.$2.start.compareTo(b.$2.start));
    _showEvents(found);
  }

  Json? _reminders(ArgResults options) {
    final all = [
      for (final method in ['popup', 'mail'])
        for (final minutes in options.multiOption(method))
          {
            'method': method == 'mail' ? 'email' : method,
            'minutes': _number(minutes),
          },
    ];
    return all.isEmpty ? null : {'useDefault': false, 'overrides': all};
  }

  /// [old] with what the user typed in [options].
  Draft _typed(Draft old, ArgResults options, {String? title, String? rule}) {
    final at = options.option('at');
    final start = at == null ? old.start : _time(at);
    final allDay = at == null ? old.allDay : _isDay(at);
    final minutes = options.option('minutes');
    final length = minutes != null
        ? Duration(minutes: _number(minutes))
        : allDay == old.allDay
        ? old.end.difference(old.start)
        : const Duration(hours: 1);
    return Draft(
      calendar: old.calendar,
      start: start,
      end: !allDay
          ? start.add(length)
          : addDays(start, old.allDay ? (length.inHours / 24).round() : 1),
      title: title ?? old.title,
      allDay: allDay,
      recurrence: rule == null ? old.recurrence : ['RRULE:$rule'],
      location: options.option('place') ?? old.location,
      description: options.option('notes') ?? old.description,
      colorId: _colors[options.option('color')] ?? old.colorId,
      guests: old.guests,
      reminders: _reminders(options),
    );
  }

  Future<void> _add(ArgResults options, List<String> rest) async {
    if (options.option('at') == null) runner.usageException('Give it --at.');
    final now = DateTime.now();
    final name = options.option('calendar');
    // Read before Google is asked, so that a typo is told at once.
    Draft draft(CalendarInfo calendar) => _typed(
      Draft(
        calendar: calendar,
        start: now,
        end: now.add(const Duration(hours: 1)),
      ),
      options,
      title: rest.single,
      rule: options.option('repeat'),
    );
    draft(const CalendarInfo('', {'id': ''}));
    final (account, calendar) = (await _all()).firstWhere(
      (c) => name == null ? c.$2.primary : name == c.$2.id || name == c.$2.name,
      orElse: () => throw ApiException('No calendar is named "$name".'),
    );
    final change = adding(draft(calendar), tellGuests: false).single;
    await change.send(account.api);
    await _read(account, calendar, change.event);
  }

  /// Shows what Google now has.
  Future<void> _read(Account account, CalendarInfo calendar, String id) async {
    final json = await account.api.event(calendar.id, id);
    _showEvents([(calendar, CalEvent(account.email, calendar.id, json))]);
  }

  Future<(Account, CalendarInfo, CalEvent)> _find(String id) async {
    for (final (account, calendar) in await _all()) {
      if (!calendar.writable) continue;
      try {
        final json = await account.api.event(calendar.id, id);
        if (json['status'] == 'cancelled') continue;
        return (account, calendar, CalEvent(account.email, calendar.id, json));
      } on ApiException catch (error) {
        if (error.status != 404) rethrow;
      }
    }
    throw ApiException('No event has the id "$id". "calendar list" shows ids.');
  }

  static Scope _scope(ArgResults options, CalEvent event) =>
      !event.repeats ? Scope.one : Scope.values.byName(options.option('days')!);

  Future<void> _change(ArgResults options, List<String> rest) async {
    final (account, calendar, event) = await _find(rest.single);
    final changes = editing(
      event,
      calendar,
      _typed(
        Draft.of(event, calendar),
        options,
        title: options.option('title'),
      ),
      _scope(options, event),
      tellGuests: false,
    );
    for (final change in changes) {
      await change.send(account.api);
    }
    await _read(account, calendar, event.id);
  }

  Future<void> _delete(ArgResults options, List<String> rest) async {
    final (account, _, event) = await _find(rest.single);
    final changes = removing(event, _scope(options, event), tellGuests: false);
    for (final change in changes) {
      await change.send(account.api);
    }
    say('Deleted: ${event.title}');
  }
}
