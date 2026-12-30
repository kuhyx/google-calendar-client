import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/calendar_app.dart';
import 'package:google_calendar_client/app/side_panel.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/site/site.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/draft.dart';
import 'package:material_ui/material_ui.dart';

import '../support/screen.dart';
import '../support/world.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  // The page as it is after a load.
  Future<CalendarRepository> open() async {
    final repository = siteRepository();
    await repository.load();
    await repository.sync();
    expect(repository.problems, isEmpty);
    expect(repository.offline, isFalse);
    return repository;
  }

  List<CalEvent> week(CalendarRepository repository) {
    final monday = addDays(today, 1 - today.weekday);
    return repository.eventsIn(monday, addDays(monday, 7));
  }

  List<String> titles(CalendarRepository repository) => [
    for (final event in week(repository)) event.title,
  ];

  test('the first visit shows examples beside an empty calendar', () async {
    final page = await open();
    expect(
      [
        for (final calendar in page.calendars(page.accounts.single))
          calendar.name,
      ],
      ['My calendar', 'Examples: work', 'Examples: home'],
    );
    expect(page.writable, hasLength(3));
    expect(await page.open(Uri()), isFalse);
    expect(titles(page).where((title) => title == 'Stand-up'), hasLength(5));
    expect(titles(page).where((title) => title == 'Gym'), hasLength(2));
    expect(
      titles(page),
      containsAll(['Planning', 'Review', 'Dentist', 'Trip to the mountains']),
    );
  });

  test('what the visitor does is there after a reload', () async {
    var page = await open();
    page.add(
      Draft(
        calendar: page.writable.first,
        title: 'Zażółć',
        start: today.add(const Duration(hours: 12)),
        end: today.add(const Duration(hours: 13)),
      ),
      tellGuests: false,
    );
    CalEvent find(String title) =>
        week(page).firstWhere((event) => event.title == title);
    page
      ..remove(find('Stand-up'), Scope.one, tellGuests: false)
      ..remove(find('Gym'), Scope.all, tellGuests: false)
      ..edit(
        find('Review'),
        changed(page, find('Review'), title: 'Long review'),
        Scope.one,
        tellGuests: false,
      )
      ..view = 'week';
    await page.show(page.writable.last, on: false);
    await page.sync();
    expect(page.changes, 0);
    expect(page.notices, isEmpty);

    page = await open();
    expect(page.view, 'week');
    expect(page.shows(page.writable.last), isFalse);
    expect(titles(page), isNot(contains('Dentist')));
    await page.show(page.writable.last, on: true);
    expect(titles(page).where((title) => title == 'Stand-up'), hasLength(4));
    expect(titles(page), isNot(contains('Gym')));
    expect(titles(page), isNot(contains('Review')));
    expect(titles(page), containsAll(['Zażółć', 'Long review', 'Dentist']));
  });

  test('changes made at once are all kept', () async {
    final store = ShakyStore();
    final api = CalendarApi(
      client: KeptGoogle(store).client,
      token: ({fresh = false}) async => 'Kept in this browser/0',
      base: Uri.parse('http://here/calendar/v3'),
    );
    Future<Json> insert(String id) => api.insert('work', {
      'id': id,
      'start': {'date': '2026-12-23'},
      'end': {'date': '2026-12-24'},
    }, tellGuests: false);
    Json kept() =>
        ((jsonDecode(store.text!) as Json)['events'] as Json)['work'] as Json;
    await Future.wait(['a', 'b', 'c'].map(insert));
    expect(kept().keys, containsAll(['a', 'b', 'c']));

    // One that fails does not hold up the next.
    store.broken = true;
    await expectLater(insert('d'), throwsA(isA<ApiException>()));
    store.broken = false;
    await insert('e');
    expect(kept().keys, isNot(contains('d')));
    expect(kept().keys, contains('e'));
  });

  testWidgets('nothing on the page asks for Google', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1200, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      CalendarApp(repository: siteRepository(), openLink: (_) async => true),
    );
    await tester.pumpAndSettle();
    expect(Screen(tester, World()).box('Stand-up'), findsWidgets);
    await tester.tap(find.byTooltip('Calendars'));
    await tester.pumpAndSettle();
    final heading = tester.getRect(find.text('Kept in this browser'));
    final panel = tester.getRect(find.byType(SidePanel));
    expect(heading.top - panel.top, greaterThan(12));
    expect(find.text('Add account'), findsNothing);
    expect(find.text('Read again'), findsNothing);
    expect(find.byIcon(Icons.logout), findsNothing);
    await tester.tapAt(const Offset(600, 5));
    await tester.pumpAndSettle();
    expect(find.byType(SidePanel), findsNothing);
    await tester.tap(find.byTooltip('New event'));
    await tester.pumpAndSettle();
    expect(find.text('Place'), findsOneWidget);
    expect(find.text('Guests'), findsNothing);
  });
}
