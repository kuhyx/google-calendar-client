import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/home_page.dart';
import 'package:google_calendar_client/app/sign_in.dart';
import 'package:google_calendar_client/main.dart' as app;
import 'package:material_ui/material_ui.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  late World world;
  setUp(() => world = World());

  testWidgets('starts on Android with an empty keystore', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    FlutterSecureStorage.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/nowhere',
    );
    await tester.runAsync(() async {
      app.main();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text('Sign in with Google'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('signing in brings the calendars', (tester) async {
    world.event('lunch', 23, 12);
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    expect(find.byType(TextField), findsNothing);
    await screen.tap('Sign in with Google');
    expect(find.byType(HomePage), findsOneWidget);
    expect(screen.box('lunch'), findsOneWidget);
  });

  testWidgets('it can be started to sign in to an account', (tester) async {
    world.google.addAccount('job@x.pl');
    world.oauth.email = 'job@x.pl';
    final screen = Screen(tester, world);
    await screen.start(signInAs: 'job@x.pl');
    expect(world.oauth.hints, ['job@x.pl']);
    expect(screen.repository.accounts.map((a) => a.email), [me, 'job@x.pl']);
    await screen.start(signInAs: 'job@x.pl');
    expect(world.oauth.hints, hasLength(1), reason: 'it is signed in');
  });

  test('the account to sign in to is an argument', () {
    expect(app.accountIn(['--other', '--sign-in=job@x.pl']), 'job@x.pl');
    expect(app.accountIn([]), isNull);
  });

  testWidgets('a sign-in that fails says why, unless one tried again', (
    tester,
  ) async {
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    world.oauth.email = null;
    await screen.tap('Sign in with Google');
    expect(find.text('Google did not get your consent.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    final late = Completer<void>();
    world.oauth.wait = late.future;
    await screen.tap('Sign in with Google');
    world.oauth
      ..email = me
      ..wait = null;
    await screen.tap('Sign in with Google');
    expect(find.byType(HomePage), findsOneWidget);
    late.complete();
    await tester.pumpAndSettle();
    expect(find.text('Google did not get your consent.'), findsNothing);
  });

  testWidgets('without a browser it tells how to use a computer', (
    tester,
  ) async {
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    final agreed = Completer<void>();
    world.oauth
      ..bare = true
      ..wait = agreed.future;
    await screen.tap('Sign in with Google');
    await tester.pump(const Duration(minutes: 10));
    expect(find.textContaining('scripts/sign_in_phone.sh'), findsOneWidget);
    agreed.complete();
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    expect(find.textContaining('scripts/sign_in_phone.sh'), findsNothing);
  });

  testWidgets('the words about having no browser can be closed', (
    tester,
  ) async {
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    final agreed = Completer<void>();
    world.oauth
      ..bare = true
      ..wait = agreed.future;
    await screen.tap('Sign in with Google');
    await screen.tap('Close');
    expect(find.textContaining('scripts/sign_in_phone.sh'), findsNothing);
    expect(find.byType(WelcomePage), findsOneWidget);
    agreed.complete();
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
  });

  testWidgets('a build of ones own asks for its registration', (tester) async {
    world.app = (id: '', secret: '');
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    await screen.type('Client ID', 'mine');
    await screen.reach('Sign in with Google');
    expect(
      find.text('Both the client ID and the secret are needed.'),
      findsOneWidget,
    );
    expect(find.byType(WelcomePage), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await screen.type('Client secret', ' shh ');
    await screen.reach('Sign in with Google');
    expect(world.oauth.apps, [(id: 'mine', secret: 'shh')]);
    expect(find.byType(HomePage), findsOneWidget);
  });

  testWidgets('coming back to the app reads the calendars', (tester) async {
    final screen = Screen(tester, world);
    await screen.start();
    world.event('lunch', 23, 12);
    await screen.resume();
    expect(screen.box('lunch'), findsOneWidget);
  });

  testWidgets('the pickers start the week as Google does', (tester) async {
    double left(String day) => tester
        .getTopLeft(
          find.descendant(of: find.byType(Dialog), matching: find.text(day)),
        )
        .dx;
    final screen = Screen(tester, world);
    await screen.start();
    await screen.tap('Dec 2026');
    // The 21st is a Monday.
    expect(left('21'), lessThan(left('27')));
    await screen.tap('Cancel');
    world.google.accounts[me]!.settings['weekStart'] = '0';
    await screen.resume();
    await screen.tap('Dec 2026');
    expect(left('27'), lessThan(left('21')));
  });

  testWidgets('the bar has the shared text and menu sizes', (tester) async {
    final screen = Screen(tester, world);
    await screen.start();
    final month = tester.widget<RichText>(
      find.descendant(
        of: find.text('Dec 2026'),
        matching: find.byType(RichText),
      ),
    );
    expect(month.text.style!.fontSize, 14);
    final menu = find.byTooltip('View');
    expect(tester.getSize(menu).height, kMinInteractiveDimension);
  });
}
