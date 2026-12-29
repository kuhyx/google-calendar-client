import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:google_calendar_client/site/made_up_google.dart';
import 'package:http/http.dart' as http;

import '../support/world.dart' show FakePhone, me;

const OAuthClient app = (id: 'app-id', secret: 'app-secret');

Matcher failure(String message) =>
    throwsA(isA<ApiException>().having((e) => '$e', 'message', message));

void main() {
  late FakeGoogle google;
  late OAuth oauth;
  final pages = <http.Response>[];

  // The browser is a real one here: it reads the page of the app's own server.
  // The widget tests' stand-in, on when all files run as one program, says 400.
  HttpOverrides? standIn;
  setUpAll(() {
    standIn = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDownAll(() => HttpOverrides.global = standIn);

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

  test('an account that is named is not asked for', () async {
    final asked = <String, String>{};
    await oauth.signIn(app, (consent) {
      asked.addAll(consent.queryParameters);
      return agree(consent);
    }, hint: me);
    expect([asked['prompt'], asked['login_hint']], ['consent', me]);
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

  group('on a phone', () {
    late OAuth phone;
    late FakePhone accounts;
    late Uri door;

    // A free port, as this computer may be leading a real phone's
    // [signInPort] to it now, or test in another worktree. Each test would
    // wait 30 s for a door that stays shut.
    setUp(() async {
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      door = Uri.parse('http://127.0.0.1:${free.port}/');
      await free.close();
      accounts = FakePhone()..picked = null;
      phone = OAuth(
        client: google.client,
        servers: oauth.servers,
        door: door.port,
        phone: accounts,
      );
    });

    test('without a browser its own account does it', () async {
      accounts.picked = me;
      final kept = await phone.signIn(
        app,
        (_) async => false,
        elsewhere: () => fail('No computer is needed.'),
        hint: me,
      );
      expect(accounts.hints, [me]);
      final token = phone.tokens(app, kept);
      expect(
        [await token(), await token(), await token(fresh: true)],
        ['$me/0', '$me/0', '$me/1'],
      );
      await phone.revoke(kept);
      expect(google.revoked, {'$me/1'});
      accounts.offline = true;
      await phone.revoke(kept);
      // The same sign-in where there are no such accounts.
      await expectLater(
        oauth.tokens(app, kept)(),
        throwsA(isA<SignInNeeded>()),
      );
    });

    test('with a browser its own accounts are left alone', () async {
      expect(await phone.signIn(app, agree), 'refresh-$me');
      expect(accounts.hints, isEmpty);
    });

    Future<Uri> consentAtTheDoor() async {
      final sent = await http.Client().send(
        http.Request('GET', door)..followRedirects = false,
      );
      return Uri.parse(sent.headers['location']!);
    }

    Future<int> hand(String? state) async => (await http.post(
      door,
      body: {'state': ?state, 'refresh_token': 'refresh-$me'},
    )).statusCode;

    test('without a browser one on a computer does it', () async {
      final asked = Completer<void>();
      final token = phone.signIn(
        app,
        (_) async => false,
        elsewhere: asked.complete,
      );
      await asked.future;
      final consent = await consentAtTheDoor();
      expect(consent.queryParameters['redirect_uri'], door.origin);
      expect((await http.get(door.resolve('/favicon.ico'))).statusCode, 404);
      await agree(consent);
      expect(await token, 'refresh-$me');
    });

    test('a computer hands over its own sign-in', () async {
      final asked = Completer<void>();
      final token = phone.signIn(
        app,
        (_) async => false,
        elsewhere: asked.complete,
      );
      await asked.future;
      final state = (await consentAtTheDoor()).queryParameters['state'];
      expect([await hand(null), await hand('wrong')], [404, 404]);
      expect(await hand(state), 200);
      expect(await token, 'refresh-$me');
    });

    test('a computer does so while a browser is open here', () async {
      var elsewhere = false;
      final token = await phone.signIn(app, (_) async {
        final state = (await consentAtTheDoor()).queryParameters['state'];
        expect(await hand(state), 200);
        return true;
      }, elsewhere: () => elsewhere = true);
      expect([token, elsewhere], ['refresh-$me', false]);
    });

    test('another program at the door leaves the browser here', () async {
      final other = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        door.port,
      );
      addTearDown(other.close);
      expect(await phone.signIn(app, agree), 'refresh-$me');
      await expectLater(
        phone.signIn(app, (_) async => false),
        failure('No browser could be opened.'),
      );
    });

    test('a new try ends the one before', () async {
      final asked = Completer<void>();
      final first = expectLater(
        phone.signIn(app, (_) async => false, elsewhere: asked.complete),
        failure('The sign-in took too long. Try again.'),
      );
      await asked.future;
      expect(await phone.signIn(app, agree), 'refresh-$me');
      await first;
    });
  });

  test('a browser here cannot hand over a sign-in', () async {
    final answers = <int>[];
    await oauth.signIn(app, (consent) async {
      final query = consent.queryParameters;
      final answer = await http.post(
        Uri.parse(query['redirect_uri']!),
        body: {'state': query['state'], 'refresh_token': 'evil'},
      );
      answers.add(answer.statusCode);
      return await agree(consent);
    });
    expect(answers, [404]);
  });

  test('a computer needs a browser of its own', () async {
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
