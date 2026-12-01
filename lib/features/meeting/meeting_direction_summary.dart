import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';

/// Extract only the explicitly generated direction section, leaving the source
/// minutes intact and avoiding classification based on individual keywords.
Map<String, String> parseMeetingDirectionSummary(String markdown) {
  final section = RegExp(
    r'【方向汇总】|^\s*#{1,6}\s*方向汇总\s*$',
    multiLine: true,
  ).firstMatch(markdown);
  if (section == null) return {};
  final content = markdown.substring(section.end);
  final result = <String, String>{};
  String? current;
  for (final raw in content.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (RegExp(r'^【[^】]+】\s*$').hasMatch(line)) break;
    if (RegExp(r'^#{1,3}\s+').hasMatch(line) &&
        !RegExp(r'^#{1,3}\s*(市场向|科技向|经营向|其他)').hasMatch(line)) {
      break;
    }
    final match = RegExp(
      r'^(?:[-*•]\s*)?(?:#{1,6}\s*)?(?:\*\*)?(市场向|科技向|经营向|其他)(?:\*\*)?\s*[:：]\s*(.*)$',
    ).firstMatch(line);
    if (match != null) {
      current = match.group(1)!;
      final value = match.group(2)!.trim();
      if (value.isNotEmpty) result[current] = value;
    } else if (current != null && result.containsKey(current)) {
      result[current] = '${result[current]}\n$line';
    }
  }
  return result;
}

({IconData icon, Color color}) meetingDirectionStyle(
  BuildContext context,
  String direction,
) {
  return switch (direction) {
    '市场向' => (
      icon: Icons.campaign_outlined,
      color: DunesColors.resolve(context, DunesColors.brandPurple),
    ),
    '科技向' => (
      icon: Icons.memory_rounded,
      color: DunesColors.resolve(context, const Color(0xFF2B7FD9)),
    ),
    '经营向' => (
      icon: Icons.trending_up_rounded,
      color: DunesColors.resolve(context, DunesColors.amber),
    ),
    _ => (
      icon: Icons.notes_rounded,
      color: DunesColors.resolve(context, DunesColors.text2),
    ),
  };
}

class MeetingDirectionSummary extends StatelessWidget {
  const MeetingDirectionSummary({super.key, required this.summary});

  final String summary;

  @override
  Widget build(BuildContext context) {
    final directions = parseMeetingDirectionSummary(summary);
    if (directions.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.explore_outlined,
                size: 18,
                color: DunesColors.resolve(context, DunesColors.brandPurple),
              ),
              const SizedBox(width: 8),
              Text(
                '方向汇总',
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, DunesColors.text),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'AI 整理，请结合会议原文核对',
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 11.5,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < directions.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _ReadOnlyDirectionRow(
              direction: directions.entries.elementAt(i).key,
              content: directions.entries.elementAt(i).value,
            ),
          ],
        ],
      ),
    );
  }
}

class _ReadOnlyDirectionRow extends StatelessWidget {
  const _ReadOnlyDirectionRow({
    required this.direction,
    required this.content,
  });

  final String direction;
  final String content;

  @override
  Widget build(BuildContext context) {
    final style = meetingDirectionStyle(context, direction);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: DunesColors.resolveNullable(
                context,
                style.color.withValues(alpha: 0.12),
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(style.icon, size: 13, color: style.color),
                const SizedBox(width: 4),
                Text(
                  direction,
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: style.color,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            content,
            style: DunesTypography.sans(
              context: context,
              fontSize: 13,
              height: 1.55,
              color: DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
        ],
      ),
    );
  }
}
