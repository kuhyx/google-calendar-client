import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:google_calendar_client/app/home_page.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:google_calendar_client/app/sign_in.dart';
import 'package:google_calendar_client/app/status_line.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:google_calendar_client/sync/google_settings.dart';
import 'package:material_ui/material_ui.dart';

// The pickers' own words, with the week starting where Google starts it.
class _Words extends DefaultMaterialLocalizations {
  const new(this.firstDayOfWeekIndex);

  @override
  final int firstDayOfWeekIndex;
}

class _WordsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const new(this.firstDay);

  final int firstDay;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(_Words(firstDay));

  @override
  bool shouldReload(_WordsDelegate old) => old.firstDay != firstDay;
}

/// The whole app.
class CalendarApp extends StatefulWidget {
  /// Shows [repository], and ends it with the app.
  const new({
    required this.repository,
    required this.openLink,
    this.signInAs,
    super.key,
  });

  /// The user's calendars.
  final CalendarRepository repository;

  /// Opens links.
  final OpenLink openLink;

  /// The account to sign in to at the start, unless it is signed in.
  final String? signInAs;

  @override
  State<CalendarApp> createState() => _CalendarAppState();
}

class _CalendarAppState extends State<CalendarApp> {
  late final AppLifecycleListener _lifecycle;
  final _navigator = GlobalKey<NavigatorState>();

  CalendarRepository get _repository => widget.repository;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_repository.sync()),
    );
  }

  Future<void> _start() async {
    await _repository.load();
    if (!mounted) return;
    _repository.start();
    final wanted = widget.signInAs;
    if (wanted == null || _repository.accounts.any((a) => a.email == wanted)) {
      return;
    }
    await signIn(_navigator.currentContext!, _repository, hint: wanted);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _repository.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _repository,
    builder: (context, _) => MaterialApp(
      title: 'Calendar',
      navigatorKey: _navigator,
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      debugShowCheckedModeBanner: false,
      localizationsDelegates: [_WordsDelegate(_repository.weekStart % 7)],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          alwaysUse24HourFormat:
              _repository.use24Hours ??
              MediaQuery.alwaysUse24HourFormatOf(context),
        ),
        child: ClearFocus(child: child!),
      ),
      home: _home(),
    ),
  );

  Widget _home() {
    if (!_repository.loaded) return const Scaffold();
    if (_repository.accounts.isNotEmpty) {
      return HomePage(repository: _repository, openLink: widget.openLink);
    }
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            StatusLine(repository: _repository, openLink: widget.openLink),
            Expanded(
              child: WelcomePage(
                repository: _repository,
                openLink: widget.openLink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
