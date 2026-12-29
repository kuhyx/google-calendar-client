import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';

// Android keeps what the other apps say until it is taken here.
const _channel = OptionalMethodChannel('google_calendar_client/kept');

/// Puts what the owner's other Android apps keep here into [repository], which
/// has to know which events there are.
Future<void> takeKept(CalendarRepository repository) async {
  final texts = await _channel.invokeMapMethod<String, String>('take');
  for (final MapEntry(key: app, value: text) in (texts ?? const {}).entries) {
    try {
      repository.keep(app, readHanded(text, repository.now()));
    } on FormatException {
      repository.tell('The app $app sent events that cannot be read.');
    }
  }
  await _takeChosen(repository);
}

// The days he chose in his to-do app. Nobody sends them twice, so Android
// forgets them only once they are saved here.
Future<void> _takeChosen(CalendarRepository repository) async {
  final texts = await _channel.invokeMapMethod<String, String>('chosen');
  if (texts == null || texts.isEmpty) return;
  await repository.choose({
    for (final MapEntry(key: id, value: text) in texts.entries)
      id: ?_daysIn(text),
  });
  await _channel.invokeMethod<void>('saved', texts);
}

Json? _daysIn(String text) {
  try {
    return jsonDecode(text) as Json;
  } on FormatException {
    return null;
  }
}

/// Reads Google, puts in what waits and sends it. Returns how that went, for
/// Android: whether it should start this `again` later, whether there is an
/// account to write to, how many changes are `left` and how many notices the
/// user has to read.
Future<Map<String, Object>> bringKept(CalendarRepository repository) async {
  await repository.sync();
  if (!repository.offline && repository.canKeep) {
    await takeKept(repository);
    await repository.sync(read: false);
  }
  final able = repository.accounts.where((account) => !account.signInNeeded);
  return {
    'again':
        repository.offline ||
        able.any((account) => repository.changesOf(account) > 0),
    'signedIn': able.isNotEmpty,
    'left': repository.changes,
    'notices': repository.notices.length,
  };
}

/// Does that while the app is shut, and tells Android when it is done.
Future<void> bringKeptAlone(CalendarRepository repository) async {
  await repository.load();
  await _channel.invokeMethod<void>('done', await bringKept(repository));
}

/// Takes the events that the owner's other Android apps keep up to date here,
/// as soon as it is known which events there are.
class KeptInbox {
  /// Puts them into [repository].
  new(this.repository);

  /// Where the events go.
  final CalendarRepository repository;

  bool _waits = true;

  /// Takes what waits, and from now on what comes.
  void open() {
    repository.addListener(_take);
    _channel.setMethodCallHandler((_) {
      _waits = true;
      return bringKept(repository);
    });
    _take();
  }

  /// Leaves what comes for the next time.
  void close() {
    repository.removeListener(_take);
    _channel.setMethodCallHandler(null);
  }

  void _take() {
    if (!_waits || !repository.canKeep) return;
    _waits = false;
    unawaited(takeKept(repository));
  }
}
