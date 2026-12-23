import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/sign_in.dart';
import 'package:google_calendar_client/sync/accounts.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:material_ui/material_ui.dart';

/// The accounts and their calendars, to choose which are shown.
class SidePanel extends StatelessWidget {
  /// Lists the calendars of [repository].
  const new({required this.repository, super.key});

  /// Knows them.
  final CalendarRepository repository;

  Future<void> _signOut(BuildContext context, Account account) async {
    final waiting = repository.changesOf(account);
    final sure = await confirmDestructive(
      context,
      title: 'Sign out of ${account.email}?',
      message: waiting == 0
          ? 'Its calendars go from this device. Google keeps them.'
          : 'Its calendars go from this device, and $waiting of your changes '
                'that Google does not have yet are lost.',
      confirmLabel: 'Sign out',
    );
    if (sure) await repository.signOut(account);
  }

  @override
  Widget build(BuildContext context) {
    final readAt = repository.readAt;
    final times = Times.of(context);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: ListView(
        children: [
          for (final account in repository.accounts) ...[
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      account.email,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  if (repository.signedIn.alone)
                    const SizedBox(height: kMinInteractiveDimension)
                  else
                    IconButton(
                      tooltip: 'Sign out of ${account.email}',
                      icon: const Icon(Icons.logout, size: 20),
                      onPressed: () => _signOut(context, account),
                    ),
                ],
              ),
            ),
            for (final calendar in repository.calendars(account))
              CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: Color(calendar.color),
                side: BorderSide(color: Color(calendar.color), width: 2),
                title: Text(calendar.name),
                value: repository.shows(calendar),
                onChanged: (on) => repository.show(calendar, on: on ?? false),
              ),
          ],
          if (!repository.signedIn.alone) ...[
            const Divider(),
            ListTile(
              leading: const Icon(Icons.person_add_outlined),
              title: const Text('Add account'),
              onTap: () => signIn(context, repository),
            ),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Read again'),
              subtitle: Text(
                repository.busy
                    ? 'Reading…'
                    : readAt == null
                    ? 'Never read'
                    : 'Read ${times.day(readAt)}, ${times.time(readAt)}',
              ),
              onTap: repository.sync,
            ),
          ],
        ],
      ),
    );
  }
}
