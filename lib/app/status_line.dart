import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/link_text.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/app/sign_in.dart';
import 'package:google_calendar_client/sync/calendar_repository.dart';
import 'package:material_ui/material_ui.dart';

/// Tells what keeps the calendars here from being the ones at Google. Takes no
/// room when nothing does.
class StatusLine extends StatelessWidget {
  /// Tells about [repository].
  const new({required this.repository, required this.openLink, super.key});

  /// What it tells about.
  final CalendarRepository repository;

  /// Opens the links Google puts into its messages.
  final OpenLink openLink;

  @override
  Widget build(BuildContext context) {
    final waiting = repository.changes;
    final readAt = repository.readAt;
    final times = Times.of(context);
    final rows = [
      for (final account in repository.accounts)
        if (account.signInNeeded)
          _row(
            context,
            account.email,
            icon: Icons.lock_outline,
            action: 'Login',
            onAction: () => signIn(context, repository, hint: account.email),
          ),
      if (repository.offline)
        _row(
          context,
          [
            'Offline',
            if (readAt != null) '${times.day(readAt)}, ${times.time(readAt)}',
            if (waiting > 0) '↑$waiting',
          ].join(' · '),
          icon: Icons.cloud_off_outlined,
        )
      else if (waiting > 0 && !repository.busy)
        _row(context, '$waiting unsent', icon: Icons.cloud_upload_outlined),
      for (final MapEntry(:key, :value) in repository.problems.entries)
        _row(context, '$key: $value', icon: Icons.error_outline),
      for (final notice in repository.notices)
        _row(context, notice, icon: Icons.info_outline),
      if (repository.notices.isNotEmpty)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: repository.dismissNotices,
            child: const Text('Dismiss'),
          ),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 200),
      child: SingleChildScrollView(
        child: AppCard(
          margin: const EdgeInsets.all(AppSpacing.sm),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          child: Column(children: rows),
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String text, {
    required IconData icon,
    String action = '',
    VoidCallback? onAction,
  }) => Row(
    children: [
      Icon(icon, size: 16),
      const SizedBox(width: AppSpacing.sm),
      Expanded(
        child: LinkText(
          text,
          openLink: openLink,
          style: Theme.of(context).textTheme.labelMedium,
        ),
      ),
      if (onAction != null)
        TextButton(onPressed: onAction, child: Text(action)),
    ],
  );
}
