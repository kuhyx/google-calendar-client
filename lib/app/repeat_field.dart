import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/look.dart';
import 'package:google_calendar_client/core/event.dart';
import 'package:google_calendar_client/core/rule.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Chooses how an event repeats.
class RepeatField extends StatelessWidget {
  /// Shows [rule] of an event that starts on [start].
  const new({
    required this.rule,
    required this.start,
    required this.allDay,
    required this.onChanged,
    super.key,
  });

  /// How it repeats now; null when it does not.
  final Rule? rule;

  /// When it starts.
  final DateTime start;

  /// Whether it takes whole days.
  final bool allDay;

  /// Takes the new choice.
  final ValueChanged<Rule?> onChanged;

  Future<void> _end(BuildContext context, Rule rule) async {
    final day = await showDatePicker(
      context: context,
      initialDate: rule.until ?? addDays(start, 28),
      firstDate: dayOf(start),
      lastDate: DateTime(start.year + 50),
      helpText: 'Last day',
    );
    if (day != null) onChanged(rule.endingOn(day, allDay: allDay));
  }

  @override
  Widget build(BuildContext context) {
    final now = rule;
    // One's own rule is in the list too, if it is none of the usual ones.
    final choices = {
      '': 'Does not repeat',
      for (final usual in [...usualRules(start), ?now])
        '$usual': usual.describe(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.sm,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('$now'),
          initialValue: '${now ?? ''}',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Repeat'),
          items: [
            for (final MapEntry(:key, :value) in choices.entries)
              DropdownMenuItem(
                value: key,
                child: Text(value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (line) =>
              onChanged(line!.isEmpty ? null : Rule.parse(line)),
        ),
        if (now != null) ...[
          Row(
            children: [
              IconButton(
                tooltip: 'More often',
                icon: const Icon(Icons.remove),
                onPressed: now.interval == 1
                    ? null
                    : () => onChanged(now.every(now.interval - 1)),
              ),
              Text(
                now.interval == 1
                    ? 'Every ${now.units.substring(0, now.units.length - 1)}'
                    : 'Every ${now.interval} ${now.units}',
              ),
              IconButton(
                tooltip: 'Less often',
                icon: const Icon(Icons.add),
                onPressed: () => onChanged(now.every(now.interval + 1)),
              ),
            ],
          ),
          if (now.weekdays.isNotEmpty)
            Wrap(
              spacing: AppSpacing.xs,
              children: [for (var day = 1; day <= 7; day++) _chip(now, day)],
            ),
          Row(
            children: [
              Flexible(
                child: TextButton(
                  onPressed: () => _end(context, now),
                  child: Text(switch ((now.until, now.count)) {
                    (final until?, _) =>
                      'Until ${Times.of(context).day(until)}',
                    (_, final count?) => '$count times',
                    _ => 'No end',
                  }),
                ),
              ),
              if (now.until != null || now.count != null)
                IconButton(
                  tooltip: 'No end',
                  icon: const Icon(Icons.clear),
                  onPressed: () =>
                      onChanged(now.endingOn(null, allDay: allDay)),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _chip(Rule rule, int day) {
    final days = rule.weekdays;
    return FilterChip(
      // 1 January 2024 was a Monday.
      label: Text(DateFormat('EEE').format(DateTime(2024, 1, day))),
      showCheckmark: false,
      selected: days.contains(day),
      onSelected: (on) {
        final chosen = on ? {...days, day} : ({...days}..remove(day));
        if (chosen.isNotEmpty) onChanged(rule.on(chosen));
      },
    );
  }
}
