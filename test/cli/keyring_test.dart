import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/cli/keyring.dart';
import 'package:google_calendar_client/google/calendar_api.dart';

void main() {
  Future<String> read(String profile, String kept) => signIns(
    profile,
    run: (program, arguments) async {
      expect(
        [program, ...arguments],
        [
          'secret-tool',
          'lookup',
          'account',
          'com.kuhy.google_calendar_client.secureStorage',
        ],
      );
      return ProcessResult(0, kept.isEmpty ? 1 : 0, kept, '');
    },
  );

  test('reads the sign-ins of the app, also of a profile', () async {
    const kept = '{"accounts": "mine", "accounts-demo": "invented"}';
    expect(await read('', kept), 'mine');
    expect(await read('demo', kept), 'invented');
  });

  test('without them it says what to do', () {
    for (final kept in ['', '{}']) {
      expect(
        read('', kept),
        throwsA(
          isA<ApiException>().having(
            (error) => '$error',
            'text',
            'Sign in first, in the app on this PC.',
          ),
        ),
      );
    }
  });
}
