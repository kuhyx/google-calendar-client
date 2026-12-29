import 'package:flutter/services.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/google/oauth.dart';

/// The Google accounts in the settings of Android (`PhoneAccounts.kt`).
class AndroidAccounts implements PhoneAccounts {
  /// Asks Android.
  const new();

  static const _channel = OptionalMethodChannel(
    'google_calendar_client/accounts',
  );

  @override
  Future<String?> pick(String? hint) async {
    try {
      return await _channel.invokeMethod<String>('pick', {
        'hint': hint,
        'scopes': scopes.join(' '),
      });
    } on PlatformException {
      // Android has written down why; there are other ways to sign in.
      return null;
    }
  }

  @override
  Future<String> token(String email, {required bool fresh}) async {
    try {
      final token = await _channel.invokeMethod<String>('token', {
        'email': email,
        'scopes': scopes.join(' '),
        'fresh': fresh,
      });
      return token ?? (throw const SignInNeeded());
    } on PlatformException catch (error) {
      throw error.code == 'network'
          ? const ApiException('Google cannot be reached.')
          : const SignInNeeded();
    }
  }
}
