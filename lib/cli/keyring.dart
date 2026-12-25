import 'dart:convert';
import 'dart:io';

import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/google/calendar_api.dart';

/// The sign-ins that the app keeps in the keyring of this PC, for the files of
/// [profile]. [run] asks the keyring.
Future<String> signIns(
  String profile, {
  Future<ProcessResult> Function(String, List<String>) run = Process.run,
}) async {
  // The app's storage keeps all its entries in one secret with this name.
  const entry = 'com.kuhy.google_calendar_client.secureStorage';
  final result = await run('secret-tool', ['lookup', 'account', entry]);
  final text = result.stdout as String;
  final all = text.isEmpty
      ? const <String, dynamic>{}
      : jsonDecode(text) as Json;
  return switch (all[profile.isEmpty ? 'accounts' : 'accounts-$profile']) {
    final String kept => kept,
    _ => throw const ApiException('Sign in first, in the app on this PC.'),
  };
}
