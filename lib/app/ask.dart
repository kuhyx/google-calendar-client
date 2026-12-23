import 'package:google_calendar_client/sync/draft.dart';
import 'package:material_ui/material_ui.dart';

/// What the user did in a page, and the number to take it back with.
typedef Done = (String words, int group);

/// Asks which days of a repeating event to [verb]. Null when the user would
/// rather not. Without [one], a single day is not offered.
Future<Scope?> askScope(BuildContext context, String verb, {bool one = true}) =>
    showDialog<Scope>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('$verb a repeating event'),
        children: [
          for (final (scope, words) in const [
            (Scope.one, 'Only this day'),
            (Scope.following, 'This day and all after it'),
            (Scope.all, 'All days'),
          ])
            if (one || scope != Scope.one)
              SimpleDialogOption(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 14,
                ),
                onPressed: () => Navigator.of(context).pop(scope),
                child: Text(words),
              ),
        ],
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
