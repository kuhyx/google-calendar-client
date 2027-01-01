import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/calendar_app.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'world.dart';

/// The app on a made-up device.
class Screen {
  /// Shows [world] to the tester.
  new(this.tester, this.world);

  final WidgetTester tester;
  final World world;
  final opened = <Uri>[];
  bool linkWorks = true;
  late CalendarRepository repository;

  /// Starts the app, as wide as a phone unless told otherwise.
  Future<void> start({
    double width = 400,
    bool signedIn = true,
    String? signInAs,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    repository = world.create(signedIn: signedIn);
    await tester.pumpWidget(
      CalendarApp(
        repository: repository,
        signInAs: signInAs,
        openLink: (link) async {
          opened.add(link);
          return linkWorks;
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Taps [what]: a text, an icon's tooltip or a finder.
  Future<void> tap(Object what) async {
    await tester.tap(_find(what));
    await tester.pumpAndSettle();
  }

  Finder _find(Object what) {
    if (what is Finder) return what;
    final text = find.text('$what');
    return (tester.any(text) ? text : find.byTooltip('$what')).last;
  }

  /// Opens the event whose box [what] finds. A box too small to be a target,
  /// as in the month, has no tap of its own: a tap there shows the day first,
  /// where the box is tapped.
  Future<void> open(Finder what) async {
    final found = tester.widget<EventBox>(what);
    if (found.onTap != null) return await tap(what);
    final title = found.event.title;
    // Near its start: the middle of a long bar can be the line between days.
    await tester.tapAt(tester.getRect(what).centerLeft + const Offset(4, 0));
    await tester.pumpAndSettle();
    await tap(box(title).first);
  }

  /// Taps [what] after scrolling to it.
  Future<void> reach(Object what) async {
    await tester.ensureVisible(_find(what));
    await tester.pumpAndSettle();
    await tap(what);
  }

  /// The box of the event [title].
  Finder box(String title) =>
      find.byWidgetPredicate((w) => w is EventBox && w.event.title == title);

  /// Types [text] into the field [label].
  Future<void> type(String label, String text) async {
    await tester.enterText(find.widgetWithText(TextField, label), text);
    await tester.pump();
  }

  /// Chooses [item] in the menu field [label].
  Future<void> choose(String label, String item) async {
    await reach(
      find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is AppMenuField && w.tooltip == label,
        ),
        matching: find.byType(OutlinedButton),
      ),
    );
    await tap(item);
  }

  /// Presses [key].
  Future<void> press(LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  /// Comes back to the app after a look at another one.
  Future<void> resume() async {
    const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();
  }

  /// Uses the back button of the device.
  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }
}
