import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/core/event.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  const channel = MethodChannel('google_calendar_client/kept');
  const books = 'com.kuhy.ksiegowosc_app';
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late World world;
  late Map<String, String> waiting;

  setUp(() {
    world = World();
    waiting = {};
    messenger.setMockMethodCallHandler(channel, (call) async {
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

  Future<void> arrive(WidgetTester tester) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('arrived')),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  testWidgets('what another app keeps here goes in without a tap', (
    tester,
  ) async {
    waiting = {books: due('ZUS', 28)};
    final screen = Screen(tester, world);
    await screen.start();
    expect(titles(), ['Pay ZUS']);

    waiting = {books: due('VAT', 30)};
    await arrive(tester);
    expect(titles(), ['Pay VAT']);
  });

  testWidgets('it waits until Google was read', (tester) async {
    waiting = {books: due('ZUS', 28)};
    final screen = Screen(tester, world);
    await screen.start(signedIn: false);
    await arrive(tester);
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
}
