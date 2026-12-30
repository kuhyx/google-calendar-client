import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  late World world;
  setUp(() => world = World());

  http.Response refusal(int status, String reason, String message) =>
      http.Response(
        jsonEncode({
          'error': {
            'code': status,
            'message': message,
            'errors': [
              {'reason': reason, 'message': message},
            ],
          },
        }),
        status,
        headers: {'content-type': 'application/json'},
      );

  testWidgets('a sign-in that ran out is asked for again', (tester) async {
    world
      ..google.revoked.add('refresh-$me')
      ..event('lunch', 23, 12);
    final screen = Screen(tester, world);
    await screen.start();
    expect(find.widgetWithIcon(Row, Icons.lock_outline), findsOneWidget);
    world.google.revoked.clear();
    await screen.tap('Login');
    expect(world.oauth.hints, [me]);
    expect(find.byIcon(Icons.lock_outline), findsNothing);
    expect(screen.box('lunch'), findsOneWidget);
  });

  testWidgets('a calendar that cannot be read is named', (tester) async {
    world
      ..event('lunch', 23, 12)
      ..google.meddle = (request) =>
          request.url.path.contains('/calendars/$home/')
          ? refusal(404, 'notFound', 'Not Found, see https://x.pl/why')
          : null;
    final screen = Screen(tester, world);
    await screen.start();
    expect(screen.box('lunch'), findsOneWidget);
    expect(find.textContaining('Home: '), findsOneWidget);
    await tester.tapOnText(find.textRange.ofSubstring('https://x.pl/why'));
    expect(screen.opened, [Uri.parse('https://x.pl/why')]);
  });

  testWidgets('a change waits, or is refused for good', (tester) async {
    final screen = Screen(tester, world);
    await screen.start();
    world.google.meddle = (request) => request.method == 'POST'
        ? refusal(403, 'rateLimitExceeded', 'Slow down')
        : null;
    await screen.tap('New');
    await screen.type('Title', 'cake');
    await screen.tap('Save');
    expect(find.textContaining('1 unsent'), findsOneWidget);
    expect(screen.box('cake'), findsOneWidget);

    world.google.meddle = (request) => request.method == 'POST'
        ? refusal(403, 'forbidden', 'You may not do that')
        : null;
    await screen.resume();
    expect(find.textContaining('You may not do that'), findsOneWidget);
    expect(screen.box('cake'), findsNothing);
    await screen.tap('Dismiss');
    expect(find.textContaining('You may not do that'), findsNothing);
  });
}
