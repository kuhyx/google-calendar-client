import 'package:html/dom.dart';
import 'package:html/parser.dart';

const _blocks = {'p', 'div', 'ul', 'ol', 'h1', 'h2', 'h3', 'h4', 'tr', 'pre'};

/// The words of [html], an event's description as Google keeps it. Links that
/// hide where they go show it.
String htmlText(String html) {
  if (!html.contains(RegExp('[<&]'))) return html;
  final text = StringBuffer();
  void newLine() {
    if (text.isNotEmpty && !'$text'.endsWith('\n')) text.write('\n');
  }

  void walk(Node node) {
    if (node is Text) {
      text.write(node.text);
    } else if (node is Element) {
      final name = node.localName;
      if (name == 'br') text.write('\n');
      if (name == 'li') {
        newLine();
        text.write('• ');
      }
      if (_blocks.contains(name)) newLine();
      node.nodes.forEach(walk);
      if (_blocks.contains(name)) newLine();
      final to = node.attributes['href'];
      if (name == 'a' && to != null && !to.endsWith(node.text)) {
        text.write(' ($to)');
      }
    }
  }

  parseFragment(html).nodes.forEach(walk);
  return '$text'.trim();
}

/// A piece of text, and the address when it is one.
typedef Piece = (String text, Uri? link);

final _address = RegExp(r'https?://[^\s<>"]*[^\s<>".,:;!?)\]]');

/// [text] cut into words and web addresses.
List<Piece> pieces(String text) {
  final result = <Piece>[];
  var done = 0;
  for (final match in _address.allMatches(text)) {
    if (match.start > done) {
      result.add((text.substring(done, match.start), null));
    }
    result.add((match[0]!, Uri.tryParse(match[0]!)));
    done = match.end;
  }
  if (done < text.length) result.add((text.substring(done), null));
  return result;
}
