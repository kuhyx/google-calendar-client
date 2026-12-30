import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses the calendar an event goes to.
class CalendarField extends StatelessWidget {
  /// Shows [value], which can be changed to any of [choices].
  const new({
    required this.value,
    required this.choices,
    required this.onChanged,
    this.helper,
    super.key,
  });

  /// The calendar it is in now; not always one of [choices].
  final CalendarInfo value;

  /// The calendars it can go to.
  final Iterable<CalendarInfo> choices;

  /// Told the new calendar; null when it cannot change.
  final ValueChanged<CalendarInfo>? onChanged;

  /// Words below the field.
  final String? helper;

  bool _isChosen(CalendarInfo other) =>
      other.id == value.id && other.account == value.account;

  @override
  Widget build(BuildContext context) {
    final all = [if (!choices.any(_isChosen)) value, ...choices];
    final field = AppMenuField<CalendarInfo>(
      initialValue: all.firstWhere(_isChosen),
      tooltip: 'Calendar',
      showsLabel: true,
      items: [
        for (final calendar in all)
          DropdownMenuItem(
            value: calendar,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpacing.sm,
              children: [
                Icon(Icons.circle, size: 12, color: Color(calendar.color)),
                Flexible(
                  child: Text(calendar.name, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
      ],
      onChanged: switch (onChanged) {
        null => null,
        final change => (calendar) => change(calendar!),
      },
    );
    if (helper == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        field,
        Text(helper!, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
