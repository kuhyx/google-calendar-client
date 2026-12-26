import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/ask.dart';
import 'package:google_calendar_client/app/calendar_field.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/trip_view.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/core/place.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trip_map/trip_map.dart';

/// Adds several events that another app handed over. Closes with a [Done]
/// when it did.
class AddAllPage extends StatefulWidget {
  /// Shows [events], to go to [calendar] unless the user chooses another.
  const new({
    required this.repository,
    required this.events,
    required this.calendar,
    required this.openLink,
    super.key,
  });

  /// Takes the events.
  final CalendarRepository repository;

  /// What the other app wants to add.
  final List<Handed> events;

  /// The calendar that is chosen at first.
  final CalendarInfo calendar;

  /// Opens the trips among them.
  final OpenLink openLink;

  @override
  State<AddAllPage> createState() => _AddAllPageState();
}

class _AddAllPageState extends State<AddAllPage> {
  late CalendarInfo _calendar = widget.calendar;

  late final List<TripRoute?> _trips = [
    for (final event in widget.events) TripRoute.read(event.trip),
  ];

  int get _count => widget.events.length;

  void _add() => Navigator.of(context).pop((
    '$_count events added',
    widget.repository.addAll([
      for (final event in widget.events) Draft.handed(event, _calendar),
    ]),
  ));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: const CloseButton(),
      title: Text('Add $_count events'),
      actions: [
        FilledButton(onPressed: _add, child: const Text('Add all')),
        const SizedBox(width: AppSpacing.md),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        CalendarField(
          value: _calendar,
          choices: widget.repository.writable,
          onChanged: (calendar) => setState(() => _calendar = calendar),
        ),
        TripsMap(_trips.nonNulls.toList()),
        for (final (i, event) in widget.events.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(event.title.isEmpty ? '(No title)' : event.title),
            subtitle: Text(_about(event)),
            trailing: switch (_trips[i]) {
              null => null,
              final trip => IconButton(
                tooltip: openTripLabel,
                icon: const Icon(Icons.directions_outlined),
                onPressed: () => openTrip(context, trip, widget.openLink),
              ),
            },
          ),
      ],
    ),
  );

  String _about(Handed event) {
    final place = readPlace(event.location).name;
    return [
      Times.of(context).span(event.start, event.end, allDay: event.allDay),
      if (ruleOf(event.recurrence) case final rule?) rule.describe(),
      if (place.isNotEmpty) place,
    ].join('\n');
  }
}
