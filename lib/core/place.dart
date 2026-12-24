/// A link to a spot on Google Maps. It is rough when only Google knows the
/// exact one: the coordinates may be up to 3 km off.
typedef MapLink = ({Uri url, double latitude, double longitude, bool rough});

/// Where an event is: its name, and the map link that was written with it.
typedef EventPlace = ({String name, MapLink? link});

// `https://maps.google.com/?q=50.07035,18.92154` is what kuhy's transit app
// shares, with `&cid=` for a rough place. Longer links with `query=` are from
// its first version and in Google's documentation.
final _link = RegExp(
  r'https?://(?:www|maps)\.google\.[a-z.]+/[^\s?]*\?(?:[^\s&]+&)*?'
  r'(?:q|query)=(-?\d+(?:\.\d+)?)(?:,|%2C)(-?\d+(?:\.\d+)?)'
  r'(?:&[^\s,;)]*)?(?=[\s,;)]|$)',
  caseSensitive: false,
);

/// Takes the map link out of [location], the words Google keeps for a place.
EventPlace readPlace(String location) {
  final match = _link.firstMatch(location);
  if (match == null) return (name: location, link: null);
  final latitude = double.parse(match[1]!);
  final longitude = double.parse(match[2]!);
  if (latitude.abs() > 90 || longitude.abs() > 180) {
    return (name: location, link: null);
  }
  final url = match[0]!;
  return (
    name: location
        .replaceRange(match.start, match.end, ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' '),
    link: (
      url: Uri.parse(url),
      latitude: latitude,
      longitude: longitude,
      rough: url.contains('&cid='),
    ),
  );
}
