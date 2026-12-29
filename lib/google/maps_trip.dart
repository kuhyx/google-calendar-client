import 'dart:convert';

import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/html_text.dart';
import 'package:google_calendar_client/core/text_store.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:trip_map/trip_map.dart';

/// The trips that Google Maps put into the calendar, as Transit wants them.
///
/// Such an event has the ride in words and a short link to the way in Google
/// Maps. Where that leads says the two places and how to travel.
class MapsTrips {
  /// Follows short links with [client] and keeps in [kept] where they lead.
  new({required this.client, required this.kept});

  /// Asks Google.
  final http.Client client;

  /// Where the short links lead, so that a trip is there without a network.
  final TextStore kept;

  late final Future<Json> _known = _load();

  Future<Json> _load() async {
    try {
      return jsonDecode(await kept.read() ?? '{}') as Json;
    } on FormatException {
      return {};
    }
  }

  /// The trip that [event] is, or null when it is none or Google cannot be
  /// asked.
  Future<TripRoute?> tripOf(CalEvent event) async {
    if (event.allDay) return null;
    final text = htmlText(event.description);
    final link = pieces(text)
        .map((piece) => piece.$2)
        .nonNulls
        .where((link) => _isShort(link) || _isWay(link))
        .firstOrNull;
    if (link == null) return null;
    try {
      final way = await _follow(link);
      return way == null
          ? null
          : _read(
              way,
              start: event.start,
              end: event.end,
              // Only the Polish words are known. Without the lines Transit
              // shows all trips at that time.
              lines: [for (final match in _ride.allMatches(text)) match[1]!],
            );
    } on Exception {
      return null;
    }
  }

  Future<Uri?> _follow(Uri link) async {
    if (_isWay(link)) return link;
    final known = await _known;
    if (known['$link'] case final String way) return Uri.parse(way);
    var next = link;
    for (var hops = 0; hops < 3 && _isShort(next); hops++) {
      // The page itself is of no use, only its address is.
      final answer = await client
          .send(http.Request('HEAD', next)..followRedirects = false)
          .timeout(const Duration(seconds: 15));
      next = next.resolve(answer.headers['location'] ?? '/');
    }
    if (!_isWay(next)) return null;
    known['$link'] = '$next';
    await kept.write(jsonEncode(known));
    return next;
  }
}

final _ride = RegExp('Wsiądź do: (.+?) w kierunku: ');

bool _isShort(Uri link) =>
    link.host == 'maps.app.goo.gl' ||
    (link.host == 'goo.gl' && link.path.startsWith('/maps/'));

final _google = RegExp(r'^(?:www|maps)\.google\.[a-z.]+$');

bool _isWay(Uri link) =>
    _google.hasMatch(link.host) && link.path.startsWith('/maps/dir/');

/// The way from one place to another that the address [way] of Google Maps
/// shows: `/maps/dir/FROM/TO/data=...`.
TripRoute? _read(
  Uri way, {
  required DateTime start,
  required DateTime end,
  required List<String> lines,
}) {
  final parts = way.path.split('/').skip(3).toList();
  final names = [
    for (final part in parts.takeWhile((part) => !part.startsWith('data=')))
      if (part.isNotEmpty && !part.startsWith('@'))
        Uri.decodeQueryComponent(part),
  ];
  final data = parts.where((part) => part.startsWith('data=')).firstOrNull;
  if (names.length != 2 || data == null) return null;
  final all = _fields(data.split('!').skip(1).toList()).inside(4).inside(4);
  final places = all.where((field) => field.name == '1m').toList();
  final mode = switch (all.value('3e')) {
    '0' => TripMode.car,
    '1' => TripMode.bike,
    '2' => TripMode.walk,
    '3' => TripMode.transit,
    _ => null,
  };
  final from = _end(names.first, places.firstOrNull);
  final to = _end(names.last, places.elementAtOrNull(1));
  if (mode == null || from == null || to == null) return null;
  return TripRoute(
    from: from,
    to: to,
    mode: mode,
    start: start,
    end: end,
    // Google does not say where they go, so the map shows the ends only.
    legs: [for (final line in lines) TripLeg(points: const [], label: line)],
  );
}

final _spot = RegExp(r'^(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)$');

/// The place called [name], which says where it is or leaves that to [place].
TripEnd? _end(String name, _Field? place) {
  final spot = _spot.firstMatch(name);
  final inside = place?.inside ?? const [];
  final (latitude, longitude) = spot != null
      ? (spot[1], spot[2])
      : (
          inside.inside(2).value('2d') ??
              inside.inside(1).inside(8).value('3d'),
          inside.inside(2).value('1d') ??
              inside.inside(1).inside(8).value('4d'),
        );
  final position = switch ((
    double.tryParse(latitude ?? ''),
    double.tryParse(longitude ?? ''),
  )) {
    (final latitude?, final longitude?) => LatLng(latitude, longitude),
    _ => null,
  };
  if (position == null || !position.isValid) return null;
  return TripEnd(position: position, name: spot == null ? name : '');
}

/// A piece of `data=`: `!3e2` is the value 2 of the name `3e`, and `!1m5` a
/// group with the name `1m` that holds the next five pieces.
class _Field {
  const new(this.name, this.value, this.inside);

  final String name;
  final String value;
  final List<_Field> inside;
}

List<_Field> _fields(List<String> pieces) {
  final fields = <_Field>[];
  for (var i = 0; i < pieces.length; i++) {
    final match = RegExp(r'^(\d+[a-z])(.*)$').firstMatch(pieces[i]);
    if (match == null) continue;
    final (name, value) = (match[1]!, match[2]!);
    final count = name.endsWith('m') ? int.tryParse(value) ?? 0 : 0;
    final inside = pieces.skip(i + 1).take(count).toList();
    fields.add(_Field(name, value, _fields(inside)));
    i += count;
  }
  return fields;
}

extension on List<_Field> {
  /// What is in the first group [number].
  List<_Field> inside(int number) =>
      where((field) => field.name == '${number}m').firstOrNull?.inside ??
      const [];

  /// The value called [name].
  String? value(String name) =>
      where((field) => field.name == name).firstOrNull?.value;
}
