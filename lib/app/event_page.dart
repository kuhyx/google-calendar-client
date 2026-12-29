import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:google_calendar_client/app/ask.dart';
import 'package:google_calendar_client/app/edit_page.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/place_map.dart';
import 'package:google_calendar_client/app/trip_view.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/html_text.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trip_map/trip_map.dart';

const Map<String, (IconData, String)> _answers = {
  'accepted': (Icons.check_circle_outline, 'comes'),
  'declined': (Icons.cancel_outlined, 'does not come'),
  'tentative': (Icons.help_outline, 'may come'),
};

/// All there is to know about an event. Closes with a [Done] after a change.
class EventPage extends StatelessWidget {
  /// Shows [event].
  const new({
    required this.repository,
    required this.event,
    required this.openLink,
    super.key,
  });

  /// Where it comes from.
  final CalendarRepository repository;

  /// What it shows.
  final CalEvent event;

  /// Opens links, places and video calls.
  final OpenLink openLink;

  Future<void> _edit(BuildContext context) async {
    final done = await showPanel<Done>(
      context,
      EditPage(
        repository: repository,
        draft: Draft.of(event, repository.calendarOf(event)),
        event: event,
        openLink: openLink,
      ),
    );
    if (done != null && context.mounted) Navigator.of(context).pop(done);
  }

  Future<void> _delete(BuildContext context) async {
    final scope = event.repeats ? await askScope(context, 'Delete') : Scope.one;
    if (scope == null || !context.mounted) return;
    final tell = event.hasGuests ? await askGuests(context) : false;
    if (tell == null || !context.mounted) return;
    final group = repository.remove(event, scope, tellGuests: tell);
    Navigator.of(context).pop(('Deleted', group));
  }

  Future<void> _answer(BuildContext context, String answer) async {
    // Google has no answer for a day and all after it.
    final scope = event.repeats
        ? await askScope(context, 'Answer', following: false)
        : Scope.one;
    if (scope == null || !context.mounted) return;
    final group = repository.answer(event, answer, scope);
    Navigator.of(context).pop(('Answered', group));
  }

  // Android asks which map to use; elsewhere the browser shows a free one.
  Uri get _place {
    if (event.place.link case final link?) return link.url;
    final text = event.location;
    if (pieces(text) case [(_, final link?), ...]) return link;
    return defaultTargetPlatform == TargetPlatform.android
        ? Uri.parse('geo:0,0?q=${Uri.encodeQueryComponent(text)}')
        : Uri.https('www.openstreetmap.org', '/search', {'query': text});
  }

  // The days he chose for it in his to-do app: "From 11 Jan 2027, until ...".
  String get _chosen {
    final text = [
      for (final MapEntry(:key, value: name) in chosenDays.entries)
        if (DateTime.tryParse(event.chosen[name] ?? '') case final day?)
          DateFormat(key == 'starts' ? "'from' d MMM y" : "'until' d MMM y")
              .format(day),
    ].join(', ');
    return text.isEmpty ? '' : text[0].toUpperCase() + text.substring(1);
  }

  Future<void> _open(BuildContext context, Uri link) async {
    if (!await openLink(link) && context.mounted) {
      showError(context, 'Nothing here can open $link');
    }
  }

  @override
  Widget build(BuildContext context) {
    final calendar = repository.calendarOf(event);
    final rule = ruleOf(event.recurrence);
    final text = htmlText(event.description);
    final (:name, :link) = event.place;
    final trip = TripRoute.read(event.trip)?.startingAt(event.start);
    final place = link == null
        ? const SizedBox.shrink()
        : PlaceMap(link, onTap: () => _open(context, _place));
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        actions: [
          if (event.json['htmlLink'] case final String link)
            IconButton(
              tooltip: 'Open in Google Calendar',
              icon: const Icon(Icons.open_in_new),
              onPressed: () => _open(context, Uri.parse(link)),
            ),
          if (calendar.writable) ...[
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(context),
            ),
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(context),
            ),
          ],
        ],
      ),
      body: ListView(
        children: [
          ListTile(
            leading: Icon(Icons.circle, color: colorOf(repository, event)),
            title: SelectionArea(
              child: Text(
                event.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.schedule),
            title: Text(Times.of(context).when(event)),
            subtitle: event.repeats
                ? Text(rule?.describe() ?? 'Repeats')
                : null,
          ),
          if (_chosen case final days when days.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.checklist),
              title: const Text('Your days in Tasks'),
              subtitle: Text(days),
            ),
          // Google takes no answer in a calendar that is only to look at.
          if (event.invitation case final invitation?
              when repository.answerer(event) != null)
            ListTile(
              leading: const Icon(Icons.how_to_reg_outlined),
              title: const Text('Are you coming?'),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (invitation['email'] != event.account)
                    Text('${invitation['email']}'),
                  const SizedBox(height: AppSpacing.sm),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    emptySelectionAllowed: true,
                    segments: const [
                      ButtonSegment(value: 'accepted', label: Text('Yes')),
                      ButtonSegment(value: 'tentative', label: Text('Maybe')),
                      ButtonSegment(value: 'declined', label: Text('No')),
                    ],
                    selected: {
                      if (_answers.containsKey(event.answer)) event.answer,
                    },
                    // A tap on the answer already given takes it out.
                    onSelectionChanged: (answers) {
                      if (answers.firstOrNull case final answer?) {
                        unawaited(_answer(context, answer));
                      }
                    },
                  ),
                ],
              ),
            ),
          if (event.call case final call?)
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('Join the video call'),
              subtitle: Text(call),
              onTap: () => _open(context, Uri.parse(call)),
            ),
          if (event.location.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.place_outlined),
              title: Text(name.isEmpty ? 'On the map' : name),
              subtitle: link != null && link.rough
                  ? const Text('Somewhere here, tap for the spot')
                  : null,
              onTap: () => _open(context, _place),
            ),
          if (trip != null)
            TripView(trip, openLink: openLink)
          else
            FoundTrip(
              find: () async => await repository.maps?.tripOf(event),
              openLink: openLink,
              otherwise: place,
            ),
          if (text.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.notes),
              title: LinkText(text, openLink: openLink),
            ),
          for (final guest in event.guests) _guest(guest),
          ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(calendar.name),
            subtitle: calendar.name == event.account
                ? null
                : Text(event.account),
          ),
        ],
      ),
    );
  }

  static Widget _guest(Json guest) {
    final (icon, answer) =
        _answers[guest['responseStatus']] ??
        (Icons.person_outline, 'has not answered');
    final email = '${guest['email']}';
    return ListTile(
      leading: Icon(icon),
      title: Text('${guest['displayName'] ?? email}'),
      subtitle: Text(
        [
          if (guest['displayName'] != null) email,
          if (guest['organizer'] == true) 'organizes it',
          answer,
        ].join(' · '),
      ),
    );
  }
}
