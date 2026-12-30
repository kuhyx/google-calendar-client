import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/sign_in.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  late World world;
  setUp(() => world = World());

  testWidgets('calendars are hidden and shown', (tester) async {
    world.event('cake', 23, 12, calendar: home);
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap('Calendars');
    await screen.tap('Home');
    expect(screen.box('cake'), findsNothing);
    await screen.tap('Home');
    expect(screen.box('cake'), findsOneWidget);
  });

  testWidgets('accounts come and go', (tester) async {
    world.google.addAccount('job@x.pl');
    final screen = Screen(tester, world);
    await screen.start(width: 1200);
    await screen.tap('Calendars');
    expect(find.text('Read Wed 23 Dec 2026, 12:00'), findsOneWidget);
    world.oauth.email = 'job@x.pl';
    await screen.tap('Add account');
    expect(find.text('job@x.pl'), findsNWidgets(2));

    await screen.tap('Sign out of job@x.pl');
    expect(
      find.text('Its calendars go from this device. Google keeps them.'),
      findsOneWidget,
    );
    await screen.tap('Cancel');
    expect(find.text('job@x.pl'), findsNWidgets(2));
    await screen.tap('Sign out of job@x.pl');
    await screen.tap('Sign out');
    expect(find.text('job@x.pl'), findsNothing);
    expect(world.google.revoked, {'refresh-job@x.pl'});
    await screen.tap('Sign out of $me');
    await screen.tap('Sign out');
    expect(find.byType(WelcomePage), findsOneWidget);
  });

  testWidgets('leaving with changes that wait is warned about', (tester) async {
    world.google.offline = true;
    final screen = Screen(tester, world);
    await screen.start(width: 1200);
    await screen.tap('Calendars');
    expect(find.text('Never read'), findsOneWidget);
    expect(find.textContaining('Offline'), findsOneWidget);
    world.google.offline = false;
    await screen.tap('Read again');
    expect(find.textContaining('Offline'), findsNothing);
    await screen.back();
    world
      ..google.offline = true
      ..event('new', 23, 9);
    for (final (title, words) in [
      ('a', '1 change waits to be sent'),
      ('b', '2 changes wait to be sent'),
    ]) {
      await screen.tap('New event');
      await screen.type('Title', title);
      await screen.tap('Save');
      expect(screen.box(title), findsOneWidget);
      expect(
        find.text('Offline · as of Wed 23 Dec 2026, 12:00 · $words'),
        findsOneWidget,
      );
    }
    await screen.tap('Calendars');
    await screen.tap('Sign out of $me');
    expect(find.textContaining('2 of your changes'), findsOneWidget);
    await screen.tap('Cancel');
    // Back in the network they are sent.
    world.google.offline = false;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Offline'), findsNothing);
    expect(world.google.accounts[me]!.events[me], hasLength(3));
  });
}
