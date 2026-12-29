/// The time that events are read for: what is always kept, and what the
/// screen shows besides.
class Reach {
  /// Goes by the clock [now].
  new(this.now);

  /// The clock.
  final DateTime Function() now;

  (DateTime, DateTime)? _looked;
  final _seen = <(DateTime, DateTime)>[];

  /// What is always kept: last month and the year that follows it.
  (DateTime, DateTime) get kept {
    final today = now();
    return (
      DateTime(today.year, today.month - 1),
      DateTime(today.year, today.month + 13),
    );
  }

  /// Tells that [from] to [to] is on the screen. Returns whether that has to
  /// be read.
  bool look(DateTime from, DateTime to) {
    bool holds((DateTime, DateTime) range) =>
        !from.isBefore(range.$1) && !to.isAfter(range.$2);
    _looked = holds(kept) ? null : (from, to);
    return _looked != null && !_seen.any(holds);
  }

  /// Tells that what is on the screen gets read now, or [all] of it anew.
  void reading({required bool all}) {
    if (all) _seen.clear();
    if (_looked case final looked?) _seen.add(looked);
  }

  /// What to read: what is on the screen, or [all] of it.
  List<(DateTime, DateTime)> parts({required bool all}) => [
    if (all) kept,
    ?_looked,
  ];
}
