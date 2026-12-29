import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/kept_inbox.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/main.dart' as app;

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  const channel = MethodChannel('google_calendar_client/kept');
  const books = 'com.kuhy.ksiegowosc_app';
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late World world;
  late Map<String, String> waiting;
  late Map<String, String> chosen;
  Object? done;

  setUp(() {
    world = World();
    waiting = {};
    chosen = {};
    done = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'done') {
        done = call.arguments;
        return null;
      }
      if (call.method == 'chosen') return chosen;
      if (call.method == 'saved') {
        final saved = call.arguments as Map;
        chosen.removeWhere((id, days) => saved[id] == days);
        return null;
      }
      final all = waiting;
      waiting = {};
      return all;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  String due(String id, int day) => jsonEncode([
    {
      'id': id,
      'title': 'Pay $id',
      'allDay': true,
      'start': DateTime.utc(2026, 12, day).millisecondsSinceEpoch,
      'end': DateTime.utc(2026, 12, day + 1).millisecondsSinceEpoch,
    },
  ]);

  List<Object?> titles() => [
    for (final Json event in world.google.accounts[me]!.events[me]!.values)
      if (event['status'] != 'cancelled') event['summary'],
  ];

  // Returns what the screens answer Android; nothing before there are any.
  Future<Object?> arrive(WidgetTester tester) async {
    Object? answer;
    unawaited(
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('arrived')),
        (reply) =>
            answer = reply == null ? null : channel.codec.decodeEnvelope(reply),
      ),
    );
    await tester.pumpAndSettle();
    return answer;
  }

  Map<String, Object> went({
    bool again = false,
    bool signedIn = true,
    int left = 0,
  }) => {'again': again, 'signedIn': signedIn, 'left': left, 'notices': 0};

  testWidgets('what another app keeps here goes in without a tap', (
    tester,
  ) async {
    waiting = {books: due('ZUS', 28)};
    final screen = Screen(tester, world);
    await screen.start();
    expect(titles(), ['Pay ZUS']);

    waiting = {books: due('VAT', 30)};
    expect(await arrive(tester), went());
    expect(titles(), ['Pay VAT']);

    world.google.offline = true;
    waiting = {books: due('PIT', 30)};
    expect(await arrive(tester), went(again: true, left: 2));
    world.google.offline = false;
    expect(await arrive(tester), went());
    expect(titles(), ['Pay PIT']);
  });

  testWidgets('the days he chose in his to-do app go on the event', (
    tester,
  ) async {
    waiting = {books: due('ZUS', 28)};
    chosen = {
      '$books/ZUS': '{"starts":"2027-01-11","deadline":"2027-01-15"}',
      '$books/VAT': 'no days',
    };
    final screen = Screen(tester, world);
    await screen.start();
    final event = world.google.accounts[me]!.events[me]!.values.single;
    expect(event['extendedProperties'], {
      'private': {
        'keptBy': books,
        'keptId': 'ZUS',
        'myStarts': '2027-01-11',
        'myDeadline': '2027-01-15',
      },
    });
    expect(chosen, isEmpty);
    await tester.tap(find.text('Pay ZUS').first);
    await tester.pumpAndSettle();
    expect(find.text('Your days in Tasks'), findsOneWidget);
    expect(find.text('From 11 Jan 2027, until 15 Jan 2027'), findsOneWidget);
  });

  testWidgets('it waits until Google was read', (tester) async {
    waiting = {books: due('ZUS', 28)};
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    expect(await arrive(tester), isNull);
    expect(waiting, hasLength(1));
  });

  testWidgets('what cannot be read is told', (tester) async {
    waiting = {books: '{}'};
    final screen = Screen(tester, world);
    await screen.start();
    expect(screen.repository.notices, [
      'The app $books sent events that cannot be read.',
    ]);
  });

  test('with the app shut it goes to Google too', () async {
    waiting = {books: due('ZUS', 28)};
    await bringKeptAlone(world.create());
    expect(titles(), ['Pay ZUS']);
    expect(done, went());

    // The next run knows the event, and does not add it twice.
    waiting = {books: due('ZUS', 28)};
    await bringKeptAlone(world.create());
    expect(titles(), ['Pay ZUS']);
  });

  test('signed out, it waits with the app shut', () async {
    waiting = {books: due('ZUS', 28)};
    await bringKeptAlone(world.create(signedIn: false));
    expect(waiting, hasLength(1));
    expect(done, went(signedIn: false));
  });

  test('offline with the app shut, it waits for another run', () async {
    world.google.offline = true;
    waiting = {books: due('ZUS', 28)};
    await bringKeptAlone(world.create());
    expect(waiting, hasLength(1));
    expect(done, went(again: true));
  });

  test('Android starts it on the calendars of the device', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => '/nowhere');
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    await app.keepJob();
    expect(done, went(signedIn: false));
  });
}
