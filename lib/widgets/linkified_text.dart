import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Renders plain text with tappable HTTP(S) links.
class LinkifiedText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final TextStyle linkStyle;
  final ValueChanged<Uri> onOpenLink;

  const LinkifiedText({
    super.key,
    required this.text,
    required this.style,
    required this.linkStyle,
    required this.onOpenLink,
  });

  @override
  State<LinkifiedText> createState() => _LinkifiedTextState();
}

class _LinkifiedTextState extends State<LinkifiedText> {
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final spans = <TextSpan>[];
    final pattern = RegExp(r'https?://[^\s<>]+', caseSensitive: false);
    var cursor = 0;
    for (final match in pattern.allMatches(widget.text)) {
      final raw = match.group(0)!;
      var link = raw;
      while (link.isNotEmpty && '.,!?;:)]}'.contains(link[link.length - 1])) {
        link = link.substring(0, link.length - 1);
      }
      if (link.isEmpty) continue;
      if (match.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, match.start)));
      }
      final uri = Uri.tryParse(link);
      if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
        final recognizer = TapGestureRecognizer()
          ..onTap = () => widget.onOpenLink(uri);
        _recognizers.add(recognizer);
        spans.add(
          TextSpan(text: link, style: widget.linkStyle, recognizer: recognizer),
        );
      } else {
        spans.add(TextSpan(text: link));
      }
      cursor = match.start + link.length;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }
    return Text.rich(TextSpan(style: widget.style, children: spans));
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }
}
