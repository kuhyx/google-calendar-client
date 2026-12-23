import 'package:design_system/design_system.dart';
import 'package:google_calendar_client/app/month_view.dart';
import 'package:google_calendar_client/core/views.dart';
import 'package:material_ui/material_ui.dart';

/// Pages of a view to swipe through.
class Pager extends StatefulWidget {
  /// Shows the page of [view] with [day] in it.
  const new({
    required this.view,
    required this.day,
    required this.weekStart,
    required this.onSwiped,
    required this.page,
    super.key,
  });

  /// How the days are shown.
  final CalendarView view;

  /// The day to show.
  final DateTime day;

  /// The first day of the week.
  final int weekStart;

  /// Tells the first day of the page the user swiped to.
  final OnDay onSwiped;

  /// Makes the page with a day in it.
  final Widget Function(DateTime day) page;

  @override
  State<Pager> createState() => _PagerState();
}

class _PagerState extends State<Pager> {
  late final _pages = PageController(initialPage: _number);

  int get _number => widget.view.page(widget.day, widget.weekStart);

  @override
  void didUpdateWidget(Pager old) {
    super.didUpdateWidget(old);
    if (old.view.page(old.day, old.weekStart) == _number) return;
    final away = (_pages.page! - _number).abs();
    if (away <= 1) {
      _pages.animateToPage(
        _number,
        duration: AppDuration.base,
        curve: AppCurve.standard,
      );
    } else {
      _pages.jumpToPage(_number);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: _pages,
    onPageChanged: (number) {
      if (number == _number) return;
      widget.onSwiped(widget.view.dayOfPage(number, widget.weekStart));
    },
    itemBuilder: (_, number) =>
        widget.page(widget.view.dayOfPage(number, widget.weekStart)),
  );
}
