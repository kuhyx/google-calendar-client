import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:google_calendar_client/google/calendar_api.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:material_ui/material_ui.dart';

int _tries = 0;

/// Signs in to a Google account in the browser, or in the phone's own list of
/// accounts where there is no browser: to [hint], or to the one the user picks
/// there.
Future<void> signIn(
  BuildContext context,
  CalendarRepository repository, {
  String? hint,
}) async {
  // One who closes the browser tries again; what the first try says then, some
  // minutes later, is of no interest.
  final number = ++_tries;
  final messenger = ScaffoldMessenger.of(context);
  showToast(context, 'Go on in the window that opens.');
  final navigator = Navigator.of(context, rootNavigator: true);
  // Stays up until the sign-in ends: it takes minutes to do what it says.
  DialogRoute<void>? help;
  void close() {
    final route = help;
    if (route != null && route.isActive) {
      navigator.removeRoute(route);
    }
  }

  void elsewhere() {
    if (!context.mounted) return;
    close();
    final route = help = DialogRoute<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text(
          'No browser here. Connect this device to a computer and run '
          'scripts/sign_in_phone.sh there: it opens the page of Google.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    navigator.push(route);
  }

  try {
    await repository.signIn(elsewhere: elsewhere, hint: hint);
    messenger.clearSnackBars();
  } on ApiException catch (error) {
    if (context.mounted && number == _tries) showError(context, error.message);
  } finally {
    close();
  }
}

/// What the user sees before the first sign-in.
class WelcomePage extends StatefulWidget {
  /// Signs in to [repository].
  const new({required this.repository, required this.openLink, super.key});

  /// Where the account goes.
  final CalendarRepository repository;

  /// Opens links.
  final OpenLink openLink;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  final _id = TextEditingController();
  final _secret = TextEditingController();
  late final bool _unregistered = widget.repository.signedIn.app.id.isEmpty;

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_unregistered) {
      final app = (id: _id.text.trim(), secret: _secret.text.trim());
      if (app.id.isEmpty || app.secret.isEmpty) {
        showError(context, 'Both the client ID and the secret are needed.');
        return;
      }
      widget.repository.signedIn.app = app;
    }
    await signIn(context, widget.repository);
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          spacing: AppSpacing.md,
          children: [
            Icon(
              Icons.calendar_month,
              size: 72,
              color: Theme.of(context).colorScheme.primary,
            ),
            Text(
              'Your Google calendars',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'See, add, change and remove events, also without a network. '
              'They go straight between this device and Google.',
              textAlign: TextAlign.center,
            ),
            if (_unregistered) ...[
              LinkText(
                'This build has no registration at Google yet. Make an OAuth '
                'client of the type “Desktop app” at '
                'https://console.cloud.google.com/apis/credentials and put it '
                'here.',
                openLink: widget.openLink,
              ),
              TextField(
                controller: _id,
                decoration: const InputDecoration(labelText: 'Client ID'),
              ),
              TextField(
                controller: _secret,
                decoration: const InputDecoration(labelText: 'Client secret'),
              ),
            ],
            FilledButton(
              onPressed: _signIn,
              child: const Text('Sign in with Google'),
            ),
          ],
        ),
      ),
    ),
  );
}
