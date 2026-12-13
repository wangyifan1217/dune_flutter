import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';

typedef OverviewBlock = ({String title, List<String> details});

// A blank line separates conclusions. A legacy paragraph stays intact.
List<OverviewBlock> parseWeeklyOverview(String text) {
  final blocks = <OverviewBlock>[];
  for (final part in text.trim().split(RegExp(r'\r?\n\s*\r?\n'))) {
    final lines = part
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.length < 2 ||
        !lines.skip(1).every((line) => line.startsWith('• '))) {
      return const [];
    }
    blocks.add((
      title: lines.first,
      details: lines.skip(1).map((line) => line.substring(2).trim()).toList(),
    ));
  }
  return blocks;
}

String weeklyOverviewPreview(String text) {
  final blocks = parseWeeklyOverview(text);
  if (blocks.isEmpty) return text;
  return blocks.take(3).map((block) => block.title).join('\n');
}

class WeeklyOverview extends StatelessWidget {
  const WeeklyOverview({super.key, required this.text, required this.legacy});
  final String text;
  final WidgetBuilder legacy;

  @override
  Widget build(BuildContext context) {
    final blocks = parseWeeklyOverview(text);
    if (blocks.isEmpty) return legacy(context);
    final accent = DunesColors.resolve(context, const Color(0xFF5139B8));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, block) in blocks.indexed) ...[
          if (index > 0) const Divider(height: 32),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  (index + 1).toString().padLeft(2, '0'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: accent,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Semantics(
                  header: true,
                  child: SelectableText(
                    block.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Container(
            margin: const EdgeInsets.only(left: 13, top: 8),
            padding: const EdgeInsets.only(left: 19),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: accent.withValues(alpha: 0.2),
                  width: 2,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, detail) in block.details.indexed)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 7),
                    child: _detail(context, detail),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _detail(BuildContext context, String text) {
    final label = RegExp(r'^(科技|业务|经营|风险|需协调|待协调|建议)[：:]').firstMatch(text);
    final color = switch (label?.group(1)) {
      '科技' => const Color(0xFF6742C3),
      '经营' => const Color(0xFF087964),
      '需协调' || '待协调' || '风险' => const Color(0xFFAB5509),
      _ => const Color(0xFF2367B7),
    };
    return SelectableText.rich(
      TextSpan(
        style: const TextStyle(fontSize: 14, height: 1.6),
        children: [
          if (label != null)
            TextSpan(
              text: label.group(0),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: DunesColors.resolve(context, color),
              ),
            ),
          TextSpan(text: text.substring(label?.end ?? 0)),
        ],
      ),
    );
  }
}
