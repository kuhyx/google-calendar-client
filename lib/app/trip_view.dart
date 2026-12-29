import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trip_map/trip_map.dart';

// Transit is an Android app; elsewhere a web page shows the same trip.
bool get _phone => defaultTargetPlatform == TargetPlatform.android;

/// What [openTrip] does, for a button.
String get openTripLabel => _phone ? 'Open in Transit' : 'Open the trip';

/// Opens [route] in Transit, or on a web page where that is missing.
Future<void> openTrip(
  BuildContext context,
  TripRoute route,
  OpenLink openLink,
) async {
  if (_phone && await openLink(route.link)) return;
  if (await openLink(route.webLink) || !context.mounted) return;
  showError(context, 'Nothing here can open ${route.webLink}');
}

/// The map of trips that follow each other.
class TripsMap extends StatelessWidget {
  /// Shows [routes].
  const new(this.routes, {super.key});

  /// The trips.
  final List<TripRoute> routes;

  @override
  Widget build(BuildContext context) =>
      TripMap(routes, userAgentPackageName: 'com.kuhy.google_calendar_client');
}

/// The map of a trip and the way into Transit.
class TripView extends StatelessWidget {
  /// Shows [route].
  const new(this.route, {required this.openLink, this.onRemove, super.key});

  /// The trip.
  final TripRoute route;

  /// Opens it.
  final OpenLink openLink;

  /// Takes it off the event, if that can be done here.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    void open() => openTrip(context, route, openLink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          alignment: Alignment.topRight,
          children: [
            AppTap(label: openTripLabel, onTap: open, child: TripsMap([route])),
            if (onRemove != null)
              IconButton.filled(
                tooltip: 'Remove the trip',
                icon: const Icon(Icons.close),
                onPressed: onRemove,
              ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: open,
            icon: const Icon(Icons.directions_outlined),
            label: Text(openTripLabel),
          ),
        ),
      ],
    );
  }
}

/// A trip that has to be looked up first.
class FoundTrip extends StatefulWidget {
  /// Shows what [find] finds, and [otherwise] until then or if it is nothing.
  const new({
    required this.find,
    required this.openLink,
    required this.otherwise,
    super.key,
  });

  /// Looks the trip up.
  final Future<TripRoute?> Function() find;

  /// Opens it.
  final OpenLink openLink;

  /// What is there without a trip.
  final Widget otherwise;

  @override
  State<FoundTrip> createState() => _FoundTripState();
}

class _FoundTripState extends State<FoundTrip> {
  late final Future<TripRoute?> _trip = widget.find();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _trip,
    builder: (context, found) => switch (found.data) {
      final trip? => TripView(trip, openLink: widget.openLink),
      null => widget.otherwise,
    },
  );
}
