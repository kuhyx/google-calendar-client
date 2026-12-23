import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:http/http.dart' as http;

import '../support/fake_google.dart';

const me = 'me@x.pl';
const OAuthClient app = (id: 'app-id', secret: 'app-secret');

Matcher failure(String message) =>
    throwsA(isA<ApiException>().having((e) => '$e', 'message', message));

void main() {
  late FakeGoogle google;
  late OAuth oauth;
  final pages = <http.Response>[];

  setUp(() {
    google = FakeGoogle()..addAccount(me);
    oauth = OAuth(client: google.client, servers: GoogleServers());
    pages.clear();
  });

  // A browser whose user agrees at once.
  Future<bool> agree(Uri consent) async {
    expect(consent.host, 'accounts.google.com');
    expect(consent.queryParameters['client_id'], 'app-id');
    final back = google.agree(consent, me);
    unawaited(http.get(back).then(pages.add));
    return true;
  }

  test('a stand-in takes the place of all of Google', () {
    final servers = GoogleServers('http://localhost:1');
    expect(
      [servers.consent, servers.token, servers.revoke, servers.api].join(' '),
      'http://localhost:1/auth http://localhost:1/token '
      'http://localhost:1/revoke http://localhost:1',
    );
  });

  test('signing in gives a token that lasts', () async {
    expect(await oauth.signIn(app, agree), 'refresh-$me');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(pages.single.body, contains('Signed in'));
  });

  test('strangers at the door are sent away', () async {
    final knocks = <int>[];
    final token = await oauth.signIn(app, (consent) async {
      final back = Uri.parse(consent.queryParameters['redirect_uri']!);
      for (final path in ['/favicon.ico', '/?state=wrong&code=evil']) {
        knocks.add((await http.get(back.resolve(path))).statusCode);
      }
      return await agree(consent);
    });
    expect(knocks, [404, 404]);
    expect(token, 'refresh-$me');
  });

  test('a user who says no is told so', () async {
    await expectLater(
      oauth.signIn(app, (consent) async {
        final query = consent.queryParameters;
        final back = Uri.parse(query['redirect_uri']!).replace(
          queryParameters: {'state': query['state'], 'error': 'access_denied'},
        );
        unawaited(http.get(back).then(pages.add));
        return true;
      }),
      failure('Google did not get your consent.'),
    );
  });

  test('every box has to be ticked', () async {
    google.granted = scopes.first;
    await expectLater(
      oauth.signIn(app, agree),
      failure('The app needs every box on the Google page ticked. Try again.'),
    );
  });

  test('the sign-in ends without a browser or an answer', () async {
    await expectLater(
      oauth.signIn(app, (_) async => false),
      failure('No browser could be opened.'),
    );
    final hasty = OAuth(
      client: google.client,
      servers: oauth.servers,
      patience: const Duration(milliseconds: 20),
    );
    await expectLater(
      hasty.signIn(app, (_) async => true),
      failure('The sign-in took too long. Try again.'),
    );
  });

  test('access tokens are shared until they end', () async {
    final token = oauth.tokens(app, 'refresh-$me');
    final both = await Future.wait([token(), token()]);
    expect(both.toSet(), hasLength(1));
    expect(await token(), both.first);
    expect(await token(fresh: true), isNot(both.first));
  });

  test('a sign-in that ended asks for a new one', () async {
    google.revoked.add('refresh-$me');
    await expectLater(
      oauth.tokens(app, 'refresh-$me')(),
      throwsA(isA<SignInNeeded>()),
    );
  });

  test('a token server in trouble can be asked again', () async {
    final token = oauth.tokens(app, 'refresh-$me');
    google.meddle = (_) => http.Response('', 502);
    await expectLater(token(), failure('Google answered with error 502.'));
    google.meddle = (_) => http.Response('{"error": "invalid_client"}', 401);
    await expectLater(
      token(),
      failure('Google refused the sign-in: invalid_client'),
    );
    google.meddle = null;
    expect(await token(), startsWith(me));
  });

  test('a sign-out does not depend on the network', () async {
    await oauth.revoke('refresh-$me');
    expect(google.revoked, {'refresh-$me'});
    google.offline = true;
    await oauth.revoke('refresh-$me');
  });

  test('the server at the door is closed afterwards', () async {
    late Uri back;
    await oauth.signIn(app, (consent) {
      back = Uri.parse(consent.queryParameters['redirect_uri']!);
      return await agree(consent);
    });
    await expectLater(http.get(back), throwsA(isA<SocketException>()));
  });
}
