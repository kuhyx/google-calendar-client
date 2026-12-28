import 'package:google_calendar_client/sync/draft.dart';
import 'package:material_ui/material_ui.dart';

/// What the user did in a page, and the number to take it back with.
typedef Done = (String words, int group);

/// Asks which days of a repeating event to [verb]. Null when the user would
/// rather not. Without [one], a single day is not offered; without
/// [following], a day and all after it are not.
Future<Scope?> askScope(
  BuildContext context,
  String verb, {
  bool one = true,
  bool following = true,
}) => showDialog<Scope>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text('$verb a repeating event'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (scope, words) in const [
          (Scope.one, 'Only this day'),
          (Scope.following, 'This day and all after it'),
          (Scope.all, 'All days'),
        ])
          if ((one || scope != Scope.one) &&
              (following || scope != Scope.following))
            ListTile(
              title: Text(words),
              onTap: () => Navigator.of(context).pop(scope),
            ),
      ],
    ),
  ),
);

/// Asks whether Google writes the guests about it. Null when the user would
/// rather do nothing at all.
Future<bool?> askGuests(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Tell the guests?'),
    content: const Text('Google can send them an email about this.'),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('Do not tell'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('Tell them'),
      ),
    ],
  ),
);

/// Asks whether to sign in as [invited], because [account] may not answer
/// for them.
Future<bool> askSignIn(
  BuildContext context, {
  required String account,
  required String invited,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign in to answer?'),
        content: Text(
          '$account may only look at this calendar. Sign in as $invited.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign in'),
          ),
        ],
      ),
    ) ??
    false;
