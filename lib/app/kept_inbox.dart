import 'dart:async';

import 'package:flutter/services.dart';
import 'package:google_calendar_client/core/handed.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';

/// Takes the events that the owner's other Android apps keep up to date here,
/// as soon as it is known which events there are.
class KeptInbox {
  /// Puts them into [repository].
  new(this.repository);

  /// Where the events go.
  final CalendarRepository repository;

  // Android keeps what the other apps say until it is taken here.
  static const _channel = OptionalMethodChannel('google_calendar_client/kept');

  bool _waits = true;

  /// Takes what waits, and from now on what comes.
  void open() {
    repository.addListener(_take);
    _channel.setMethodCallHandler((_) async {
      _waits = true;
      _take();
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
    unawaited(_takeAll());
  }

  Future<void> _takeAll() async {
    final texts = await _channel.invokeMapMethod<String, String>('take');
    for (final MapEntry(key: app, value: text) in (texts ?? const {}).entries) {
      try {
        repository.keep(app, readHanded(text, repository.now()));
      } on FormatException {
        repository.tell('The app $app sent events that cannot be read.');
      }
    }
  }
}
