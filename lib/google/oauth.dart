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

/// Where a device without a browser waits for one on a computer:
/// `scripts/sign_in_phone.sh` leads this port of the computer to it.
const signInPort = 47821;

/// Signs accounts in and keeps their access tokens fresh.
class OAuth {
  /// Talks to [servers] through [http.Client].
  new({
    required this.client,
    required this.servers,
    this.patience = const Duration(minutes: 5),
  });

  /// Sends the requests.
  final http.Client client;

  /// Where to send them.
  final GoogleServers servers;

  /// How long the user has to answer in the browser.
  final Duration patience;

  // The try that waits for its answer now.
  HttpServer? _waiting;

  /// Asks the user in the browser, which [open] shows. Returns the refresh
  /// token to keep.
  ///
  /// Without a browser here it waits for one on a computer, which finds the
  /// page at [signInPort], and tells [elsewhere] so.
  Future<String> signIn(
    OAuthClient app,
    Future<bool> Function(Uri) open, {
    void Function()? elsewhere,
  }) async {
    final random = Random.secure();
    final verifier = _random(random);
    final state = _random(random);
    final digest = sha256.convert(ascii.encode(verifier)).bytes;
    var server = await _listen(0);
    // Kept, as a server that has its answer no longer knows its port.
    var back = 'http://127.0.0.1:${server.port}';
    Uri consent() => servers.consent.replace(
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
        'prompt': 'select_account consent',
      },
    );
    try {
      // Waited for below; the browser may fail to open before that.
      var code = _code(server, state)..ignore();
      if (!await open(consent())) {
        try {
          server = await _listen(signInPort);
        } on SocketException {
          throw const ApiException('No browser could be opened.');
        }
        back = 'http://127.0.0.1:$signInPort';
        code = _code(server, state, consent())..ignore();
        elsewhere?.call();
      }
      final answer = await _token({
        'client_id': app.id,
        'client_secret': app.secret,
        'grant_type': 'authorization_code',
        'code': await code,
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
  Future<HttpServer> _listen(int port) async {
    await _waiting?.close(force: true);
    return _waiting = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  }

  // A browser that comes without an answer is sent to [consent] for it.
  Future<String> _code(HttpServer server, String state, [Uri? consent]) async {
    final wait = consent == null ? patience : patience * 6;
    try {
      await for (final request in server.timeout(wait)) {
        final query = request.uri.queryParameters;
        if (consent != null && '${request.uri}' == '/') {
          await request.response.redirect(consent);
          continue;
        }
        // Browsers also ask for an icon, and other programs could knock here.
        final ours = query['state'] == state;
        final code = ours ? query['code'] : null;
        request.response
          ..statusCode = ours ? HttpStatus.ok : HttpStatus.notFound
          ..headers.contentType = ContentType.html
          ..write(
            code == null
                ? _page('Not signed in', 'Go back to the app to try again.')
                : _page('Signed in', 'Close this page and go back to the app.'),
          );
        await request.response.close();
        if (code != null) return code;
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
    final request = http.Request('POST', servers.revoke)
      ..bodyFields = {'token': refreshToken};
    try {
      await sendRequest(client, request);
    } on ApiException {
      return;
    }
  }
}
