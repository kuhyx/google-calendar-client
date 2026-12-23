import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:google_calendar_client/site/made_up_google.dart';
import 'package:http/http.dart' as http;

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

  test('a second account can be picked while the first is logged in', () async {
    final asked = <String?>[];
    await oauth.signIn(app, (consent) {
      asked.add(consent.queryParameters['prompt']);
      return agree(consent);
    });
    expect(asked, ['select_account consent']);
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

  test('without a browser one on a computer does it', () async {
    final asked = Completer<void>();
    final token = oauth.signIn(
      app,
      (_) async => false,
      elsewhere: asked.complete,
    );
    await asked.future;
    final door = Uri.parse('http://127.0.0.1:$signInPort/');
    final sent = await http.Client().send(
      http.Request('GET', door)..followRedirects = false,
    );
    final consent = Uri.parse(sent.headers['location']!);
    expect(consent.queryParameters['redirect_uri'], door.origin);
    expect((await http.get(door.resolve('/favicon.ico'))).statusCode, 404);
    await agree(consent);
    expect(await token, 'refresh-$me');
  });

  test('a new try ends the one before', () async {
    final asked = Completer<void>();
    final first = expectLater(
      oauth.signIn(app, (_) async => false, elsewhere: asked.complete),
      failure('The sign-in took too long. Try again.'),
    );
    await asked.future;
    expect(await oauth.signIn(app, agree), 'refresh-$me');
    await first;
  });

  test('another program at the door of the computer', () async {
    final other = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      signInPort,
    );
    addTearDown(other.close);
    await expectLater(
      oauth.signIn(app, (_) async => false),
      failure('No browser could be opened.'),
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
      return agree(consent);
    });
    await expectLater(http.get(back), throwsA(isA<SocketException>()));
  });
}
