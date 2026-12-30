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
    icon: const Icon(Icons.repeat),
    title: Text(verb),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (scope, icon, word) in const [
          (Scope.one, Icons.looks_one_outlined, 'This'),
          (Scope.following, Icons.keyboard_double_arrow_right, 'Following'),
          (Scope.all, Icons.all_inclusive, 'All'),
        ])
          if ((one || scope != Scope.one) &&
              (following || scope != Scope.following))
            ListTile(
              leading: Icon(icon),
              title: Text(word),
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
    icon: const Icon(Icons.mail_outline),
    title: const Text('Guests?'),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('Silent'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('Notify'),
      ),
    ],
  ),
);
