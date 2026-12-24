import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_calendar_client/app/device.dart';
import 'package:google_calendar_client/google/calendar_api.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final link = Uri.parse('https://x.pl/');

  void answer(String channel, Object? Function(MethodCall call) handler) {
    final methods = MethodChannel(channel);
    messenger.setMockMethodCallHandler(methods, (call) async => handler(call));
    addTearDown(() => messenger.setMockMethodCallHandler(methods, null));
  }

  test('a locked keyring is told in words', () async {
    // The real one: a test before this may have left a made-up one behind.
    FlutterSecureStoragePlatform.instance = MethodChannelFlutterSecureStorage();
    const channel = 'plugins.it_nomads.com/flutter_secure_storage';
    var error = PlatformException(code: 'Libsecret', message: 'It is locked');
    answer(channel, (_) => throw error);
    Matcher says(String words) => throwsA(
      isA<ApiException>().having(
        (error) => error.message,
        'message',
        'Sign-ins cannot be kept on this device: $words',
      ),
    );
    await expectLater(
      const SecureStore('accounts').read(),
      says('It is locked'),
    );
    error = PlatformException(code: 'Libsecret');
    await expectLater(
      const SecureStore('accounts').write('x'),
      says('Libsecret'),
    );
  });

  test('a trial has files and secrets of its own', () async {
    final folder = Directory.systemTemp.createTempSync('calendar');
    addTearDown(() => folder.deleteSync(recursive: true));
    answer('plugins.flutter.io/path_provider', (_) => folder.path);
    FlutterSecureStorage.setMockInitialValues({'accounts': 'mine'});
    final trial = deviceRepository({
      'GCAL_PROFILE': 'demo',
      'GCAL_SERVER': 'http://g',
    });
    expect(await trial.signedIn.secrets.read(), isNull);
    await trial.signedIn.secrets.write('{}');
    await trial.local.saveCache();
    await trial.local.saveOutbox();
    expect(
      {for (final file in folder.listSync()) file.uri.pathSegments.last},
      {'calendars-demo.json', 'unsent-demo.json'},
    );
    expect(await const SecureStore('accounts').read(), 'mine');
    expect(await const SecureStore('accounts-demo').read(), '{}');
    expect(deviceRepository().accounts, isEmpty);
    // A busy disk can take seconds for each file.
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('links open outside, the sign-in over the app if it can', () async {
    const channel = 'plugins.flutter.io/url_launcher';
    var tabs = true;
    final calls = <MethodCall>[];
    answer(channel, (call) {
      if (call.method == 'supportsLaunchMode') return tabs;
      calls.add(call);
      return true;
    });
    expect(await openBrowser(link), isTrue);
    tabs = false;
    expect(await openBrowser(link), isTrue);
    expect(await openLink(link), isTrue);
    expect(calls, hasLength(3));

    answer(channel, (_) => throw PlatformException(code: 'none'));
    expect(await openBrowser(link), isFalse);
    expect(await openLink(link), isFalse);
  });
}
