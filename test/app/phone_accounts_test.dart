import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/phone_accounts.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/oauth.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('google_calendar_client/accounts');
  const accounts = AndroidAccounts();
  final calls = <MethodCall>[];

  void answer(Object? Function() handler) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return handler();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  setUp(calls.clear);

  test('the user picks one of the accounts of the phone', () async {
    answer(() => 'job@x.pl');
    expect(await accounts.pick('job@x.pl'), 'job@x.pl');
    expect(calls.single.method, 'pick');
    expect(calls.single.arguments, {
      'hint': 'job@x.pl',
      'scopes': scopes.join(' '),
    });
  });

  test('a phone that cannot do it picks none', () async {
    expect(await accounts.pick(null), isNull);
    answer(() => throw PlatformException(code: 'refused'));
    expect(await accounts.pick(null), isNull);
  });

  test('Android gives the access tokens', () async {
    answer(() => 'secret');
    expect(await accounts.token('job@x.pl', fresh: true), 'secret');
    expect(calls.single.method, 'token');
    expect(calls.single.arguments, {
      'email': 'job@x.pl',
      'scopes': scopes.join(' '),
      'fresh': true,
    });
  });

  test('no network is not the end of a sign-in, a refusal is', () async {
    Matcher fails<T>() => throwsA(isA<T>());
    answer(() => throw PlatformException(code: 'network'));
    await expectLater(
      accounts.token('job@x.pl', fresh: false),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 0)),
    );
    answer(() => throw PlatformException(code: 'refused'));
    await expectLater(
      accounts.token('job@x.pl', fresh: false),
      fails<SignInNeeded>(),
    );
    answer(() => null);
    await expectLater(
      accounts.token('job@x.pl', fresh: false),
      fails<SignInNeeded>(),
    );
  });
}
