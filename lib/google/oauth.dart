import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:http/http.dart' as http;

/// What the app asks for: events, and reading the list of calendars and the
/// settings (first day of the week, 24-hour clock).
const scopes = [
  'https://www.googleapis.com/auth/calendar.events',
  'https://www.googleapis.com/auth/calendar.calendarlist.readonly',
  'https://www.googleapis.com/auth/calendar.settings.readonly',
];

/// The app's registration at Google, of the type "Desktop app".
typedef OAuthClient = ({String id, String secret});

/// Where Google's servers are.
class GoogleServers {
  /// Google itself, or the stand-in at [standIn].
  new([String standIn = ''])
    : consent = Uri.parse(
        standIn.isEmpty
            ? 'https://accounts.google.com/o/oauth2/v2/auth'
            : '$standIn/auth',
      ),
      token = Uri.parse(
        '${standIn.isEmpty ? 'https://oauth2.googleapis.com' : standIn}/token',
      ),
      revoke = Uri.parse(
        '${standIn.isEmpty ? 'https://oauth2.googleapis.com' : standIn}/revoke',
      ),
      api = Uri.parse(standIn.isEmpty ? 'https://www.googleapis.com' : standIn);

  /// The page that asks the user.
  final Uri consent;

  /// Trades codes and refresh tokens for access tokens.
  final Uri token;

  /// Ends a sign-in.
  final Uri revoke;

  /// The calendar API.
  final Uri api;
}

String _random(Random random) => base64Url
    .encode([for (var i = 0; i < 48; i++) random.nextInt(256)])
    .replaceAll('=', '');

String _page(String title, String text) =>
    '''
<!doctype html><meta charset="utf-8">
<meta name="viewport" content="width=device-width"><title>$title</title>
<body style="font-family:system-ui;background:#211D1B;color:#ECEAE9;
display:grid;place-items:center;height:100vh;margin:0">
<main style="text-align:center"><h1>$title</h1><p>$text</p></main>''';

/// Where a phone waits for a computer: `scripts/sign_in_phone.sh` leads this
/// port of the computer to it.
const signInPort = 47821;

/// The Google accounts that the phone itself is signed in to: it can let the
/// app in to one of them without a browser.
abstract interface class PhoneAccounts {
  /// Lets the user pick an account, [hint] first, and let the app in. Returns
  /// its address, or null when that did not work.
  Future<String?> pick(String? hint);

  /// An access token for [email], a new one when [fresh].
  Future<String> token(String email, {required bool fresh});
}

/// Signs accounts in and keeps their access tokens fresh.
class OAuth {
  /// Talks to [servers] through [http.Client].
  new({
    required this.client,
    required this.servers,
    this.patience = const Duration(minutes: 5),
    this.door = 0,
    this.phone,
  });

  /// Sends the requests.
  final http.Client client;

  /// Where to send them.
  final GoogleServers servers;

  /// How long the user has to answer in the browser.
  final Duration patience;

  /// The port that waits for the answer, if it is free: [signInPort] where a
  /// computer may help out, 0 for any.
  final int door;

  /// The accounts of the phone, where the app may use them.
  final PhoneAccounts? phone;

  // What is kept instead of a refresh token for an account of [phone], in
  // front of its address.
  static const _phones = 'phone:';

  // The try that waits for its answer now.
  HttpServer? _waiting;

  /// Asks the user in the browser, which [open] shows. Returns the refresh
  /// token to keep.
  ///
  /// Without a browser here one of the accounts of the [phone] will do. If that
  /// does not work either it waits for a browser on a computer, which finds the
  /// page at [door], and tells [elsewhere] so. The computer may also
  /// hand over a sign-in that this app has there. [hint] is the account to
  /// sign in to; without it Google asks for one.
  Future<String> signIn(
    OAuthClient app,
    Future<bool> Function(Uri) open, {
    void Function()? elsewhere,
    String? hint,
  }) async {
    final random = Random.secure();
    final verifier = _random(random);
    final state = _random(random);
    final digest = sha256.convert(ascii.encode(verifier)).bytes;
    final server = await _listen();
    // Kept, as a server that has its answer no longer knows its port.
    final back = 'http://127.0.0.1:${server.port}';
    final led = server.port == door;
    final consent = servers.consent.replace(
      queryParameters: {
        'client_id': app.id,
        'redirect_uri': back,
        'response_type': 'code',
        'scope': scopes.join(' '),
        'state': state,
        'code_challenge': base64Url.encode(digest).replaceAll('=', ''),
        'code_challenge_method': 'S256',
        // Without offline and consent Google gives no refresh token. Without
        // select_account it takes the only account the browser knows, which
        // is often the one that is signed in here already.
        'access_type': 'offline',
        'prompt': hint == null ? 'select_account consent' : 'consent',
        'login_hint': ?hint,
      },
    );
    try {
      // Waited for below; the browser may fail to open before that.
      final answered = _code(server, state, led ? consent : null)..ignore();
      if (!await open(consent)) {
        final email = await phone?.pick(hint);
        if (email != null) return '$_phones$email';
        if (!led) throw const ApiException('No browser could be opened.');
        elsewhere?.call();
      }
      final (kind, value) = await answered;
      if (kind == _handed) return value;
      final answer = await _token({
        'client_id': app.id,
        'client_secret': app.secret,
        'grant_type': 'authorization_code',
        'code': value,
        'code_verifier': verifier,
        'redirect_uri': back,
      });
      final granted = '${answer['scope']}'.split(' ');
      if (!scopes.every(granted.contains)) {
        throw const ApiException(
          'The app needs every box on the Google page ticked. Try again.',
        );
      }
      return answer['refresh_token'] as String;
    } finally {
      await server.close(force: true);
    }
  }

  // Ends the try before, which the user has given up.
  Future<HttpServer> _listen() async {
    await _waiting?.close(force: true);
    final here = InternetAddress.loopbackIPv4;
    try {
      return _waiting = await HttpServer.bind(here, door);
    } on SocketException {
      return _waiting = await HttpServer.bind(here, 0);
    }
  }

  static const _handed = 'refresh_token';

  // A browser that comes without an answer is sent to [consent] for it. With
  // [consent] the answer may be a sign-in that is [_handed] over. That is no
  // way in: who can reach this port could sign in on the page as well.
  Future<(String, String)> _code(
    HttpServer server,
    String state, [
    Uri? consent,
  ]) async {
    final wait = consent == null ? patience : patience * 6;
    try {
      await for (final request in server.timeout(wait)) {
        final posted = consent != null && request.method == 'POST';
        final query = posted
            ? Uri.splitQueryString(await utf8.decodeStream(request))
            : request.uri.queryParameters;
        if (consent != null && !posted && '${request.uri}' == '/') {
          await request.response.redirect(consent);
          continue;
        }
        // Browsers also ask for an icon, and other programs could knock here.
        final ours = query['state'] == state;
        final kind = posted ? _handed : 'code';
        final code = ours ? query[kind] : null;
        request.response
          ..statusCode = ours ? HttpStatus.ok : HttpStatus.notFound
          ..headers.contentType = ContentType.html
          ..write(
            code == null
                ? _page('Not signed in', 'Go back to the app to try again.')
                : _page('Signed in', 'Close this page and go back to the app.'),
          );
        await request.response.close();
        if (code != null) return (kind, code);
        if (ours) throw const ApiException('Google did not get your consent.');
      }
    } on TimeoutException {
      // Told below, like a server that was closed.
    }
    throw const ApiException('The sign-in took too long. Try again.');
  }

  Future<Json> _token(Map<String, String> fields) async {
    final request = http.Request('POST', servers.token)..bodyFields = fields;
    final answer = await sendRequest(client, request);
    if (answer.statusCode >= 500) {
      throw ApiException(
        'Google answered with error ${answer.statusCode}.',
        status: answer.statusCode,
      );
    }
    final json = jsonDecode(answer.body) as Json;
    if (answer.statusCode == 200) return json;
    if (json['error'] == 'invalid_grant') throw const SignInNeeded();
    throw ApiException(
      'Google refused the sign-in: '
      '${json['error_description'] ?? json['error']}',
      status: answer.statusCode,
    );
  }

  /// Gives access tokens for the kept [refreshToken], each for as long as it
  /// lasts.
  Future<String> Function({bool fresh}) tokens(
    OAuthClient app,
    String refreshToken,
  ) {
    if (refreshToken.startsWith(_phones)) {
      // Android knows how long they last.
      final email = refreshToken.substring(_phones.length);
      return ({fresh = false}) async =>
          await phone?.token(email, fresh: fresh) ??
          (throw const SignInNeeded());
    }
    Future<String>? current;
    var ends = DateTime.now();
    Future<String> renew() async {
      final answer = await _token({
        'client_id': app.id,
        'client_secret': app.secret,
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      });
      final seconds = answer['expires_in'] as int;
      ends = DateTime.now().add(Duration(seconds: seconds - 60));
      return answer['access_token'] as String;
    }

    return ({fresh = false}) async {
      final kept = current;
      if (kept != null && !fresh && DateTime.now().isBefore(ends)) {
        return await kept;
      }
      // Requests that run at once share one renewal.
      ends = DateTime.now().add(const Duration(minutes: 1));
      final next = current = renew();
      try {
        return await next;
      } on Object {
        current = null;
        rethrow;
      }
    };
  }

  /// Ends the sign-in at Google. The app forgets it either way, so a failure
  /// does not matter.
  Future<void> revoke(String refreshToken) async {
    try {
      final token = refreshToken.startsWith(_phones)
          ? await tokens((id: '', secret: ''), refreshToken)()
          : refreshToken;
      final request = http.Request('POST', servers.revoke)
        ..bodyFields = {'token': token};
      await sendRequest(client, request);
    } on ApiException {
      return;
    }
  }
}
