import 'package:flutter/material.dart';

/// Expanding a preview is local-only; the enclosing tile owns navigation.
class NotificationPreview extends StatefulWidget {
  const NotificationPreview(
      {super.key, required this.title, required this.body});
  final String title, body;
  @override
  State<NotificationPreview> createState() => _NotificationPreviewState();
}

class _NotificationPreviewState extends State<NotificationPreview> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, size) {
        final titleStyle = Theme.of(context).textTheme.titleSmall!;
        final bodyStyle = Theme.of(context).textTheme.bodyMedium!;
        final scaledBodyStyle = bodyStyle.copyWith(
            fontSize: MediaQuery.textScalerOf(context)
                .scale(bodyStyle.fontSize ?? 14));
        bool overflows(String text, TextStyle style, int lines) {
          final painter = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: lines)
            ..layout(maxWidth: size.maxWidth);
          final result = painter.didExceedMaxLines;
          painter.dispose();
          return result;
        }

        final canExpand = overflows(widget.title, titleStyle, 1) ||
            overflows(widget.body, bodyStyle, 2);
        Widget link() => TextButton(
            style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                textStyle: bodyStyle.copyWith(fontWeight: FontWeight.w600)),
            onPressed: () => setState(() => expanded = !expanded),
            child: Text(expanded ? 'See less' : 'See more'));
        // Account for the inline control before choosing a grapheme boundary.
        // The 48px hit target stays in the paragraph, not a footer row.
        final labelPainter = TextPainter(
            text: TextSpan(
                text: expanded ? 'See less' : 'See more',
                style: bodyStyle.copyWith(fontWeight: FontWeight.w600)),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context))
          ..layout();
        final linkWidth = (labelPainter.width + 8).clamp(48.0, size.maxWidth);
        labelPainter.dispose();
        List<InlineSpan> spans(String body, {required bool cut}) => [
              TextSpan(text: cut ? '${body.trimRight()}\u2026 ' : '$body '),
              WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: SizedBox(width: linkWidth, child: link())),
            ];
        String preview = widget.body;
        if (canExpand && !expanded) {
          final characters = widget.body.characters.toList();
          var low = 0, high = characters.length;
          while (low < high) {
            final middle = (low + high + 1) ~/ 2;
            final painter = TextPainter(
                text: TextSpan(
                    style: bodyStyle,
                    children: spans(characters.take(middle).join(), cut: true)),
                textScaler: MediaQuery.textScalerOf(context),
                textDirection: Directionality.of(context),
                maxLines: 2)
              ..setPlaceholderDimensions([
                PlaceholderDimensions(
                    size: Size(linkWidth, 48),
                    alignment: PlaceholderAlignment.middle)
              ])
              ..layout(maxWidth: size.maxWidth);
            final fits = !painter.didExceedMaxLines;
            painter.dispose();
            if (fits) {
              low = middle;
            } else {
              high = middle - 1;
            }
          }
          preview = characters.take(low).join();
          if (low < characters.length) {
            final wordEnd = preview.lastIndexOf(RegExp(r'\s'));
            if (wordEnd > 0) preview = preview.substring(0, wordEnd);
          }
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.title,
              style: titleStyle,
              maxLines: expanded ? null : 1,
              overflow:
                  expanded ? TextOverflow.visible : TextOverflow.ellipsis),
          const SizedBox(height: 4),
          if (canExpand)
            Text.rich(
                TextSpan(
                    style: scaledBodyStyle,
                    children: spans(expanded ? widget.body : preview,
                        cut: !expanded)),
                textScaler: TextScaler.noScaling,
                maxLines: expanded ? null : 2,
                overflow:
                    expanded ? TextOverflow.visible : TextOverflow.ellipsis)
          else
            Text(widget.body,
                style: bodyStyle, maxLines: 2, overflow: TextOverflow.ellipsis),
        ]);
      });
}
