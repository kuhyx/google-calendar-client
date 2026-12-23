import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/site/made_up_google.dart';

import '../support/world.dart';

// The rules of Google the app itself never breaks.
void main() {
  final google = FakeGoogle()..addAccount(me);

  test('a stranger is refused', () async {
    final answer = await google.client.get(
      Uri.parse('http://g/calendar/v3/users/me/calendarList'),
      headers: {'authorization': 'Bearer other@x.pl/0'},
    );
    expect(answer.statusCode, 401);
    expect(answer.body, contains('Invalid Credentials'));
  });

  test('a stolen code is worth nothing without its verifier', () async {
    final back = google.agree(
      Uri.parse('http://g/auth?redirect_uri=http://here/&code_challenge=abc'),
      me,
    );
    final answer = await google.client.post(
      Uri.parse('http://g/token'),
      body: {
        'grant_type': 'authorization_code',
        'code': back.queryParameters['code'],
        'code_verifier': 'guess',
      },
    );
    expect(answer.statusCode, 400);
    expect(answer.body, contains('Wrong code verifier'));
  });
}
