import 'package:flutter/gestures.dart';
import 'package:google_calendar_client/core/html_text.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a web address. Returns whether that worked.
typedef OpenLink = Future<bool> Function(Uri link);

/// A text that can be copied and whose web addresses can be opened.
class LinkText extends StatefulWidget {
  /// Shows [text].
  const new(this.text, {required this.openLink, this.style, super.key});

  /// What it says.
  final String text;

  /// Opens the addresses in it.
  final OpenLink openLink;

  /// How it looks.
  final TextStyle? style;

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  final _taps = <TapGestureRecognizer>[];

  void _forget() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _forget();
    final color = Theme.of(context).colorScheme.primary;
    return SelectionArea(
      child: Text.rich(
        TextSpan(
          children: [
            for (final (text, link) in pieces(widget.text))
              if (link == null)
                TextSpan(text: text)
              else
                TextSpan(
                  text: text,
                  style: TextStyle(
                    color: color,
                    decoration: TextDecoration.underline,
                  ),
                  recognizer: _tap(link),
                ),
          ],
        ),
        style: widget.style,
      ),
    );
  }

  TapGestureRecognizer _tap(Uri link) {
    final tap = TapGestureRecognizer()..onTap = () => widget.openLink(link);
    _taps.add(tap);
    return tap;
  }
}
