import 'dart:io';

import 'package:google_calendar_client/cli/cli.dart';
import 'package:google_calendar_client/cli/keyring.dart';
import 'package:google_calendar_client/google/oauth.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> arguments) async {
  final client = http.Client();
  final environment = Platform.environment;
  exitCode = await runCli(
    arguments,
    oauth: OAuth(
      client: client,
      servers: GoogleServers(environment['GCAL_SERVER'] ?? ''),
    ),
    secrets: () => signIns(environment['GCAL_PROFILE'] ?? ''),
    say: stdout.writeln,
    tell: stderr.writeln,
  );
  client.close();
}
