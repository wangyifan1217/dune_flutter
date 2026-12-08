import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import 'weekly_report_models.dart';

/// 高质感文字周报展示组（同时用于「三列双树汇总」页与 IM 转发打开的周报阅读页）：
/// - 每份文字周报独立卡片 + 左侧板块色条 + 板块/周期徽章 + 折叠态 2 行精华预览
/// - 智能排版中文周报层级（一、二、 / 1、2、 / (1)（1）），告别大段纯文本堆砌
class WeeklyTextReportDeck extends StatefulWidget {
  const WeeklyTextReportDeck({
    super.key,
    required this.reports,
    this.initiallyExpandFirst = true,
  });

  final List<WeeklyTextReportModel> reports;
  final bool initiallyExpandFirst;

  @override
  State<WeeklyTextReportDeck> createState() => _WeeklyTextReportDeckState();
}

class _WeeklyTextReportDeckState extends State<WeeklyTextReportDeck> {
  final Set<int> _expanded = <int>{};

  static const _sectorPalette = <Color>[
    Color(0xFF6B4FD1),
    Color(0xFF2F7E9E),
    Color(0xFF2F8F7E),
    Color(0xFFB07A2B),
    Color(0xFF9C4B86),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initiallyExpandFirst && widget.reports.isNotEmpty) {
      _expanded.add(0);
    }
  }

  @override
  void didUpdateWidget(covariant WeeklyTextReportDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_expanded.isEmpty &&
        widget.initiallyExpandFirst &&
        widget.reports.isNotEmpty) {
      _expanded.add(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reports.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: DunesColors.brandPurple.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.article_outlined,
                  size: 14,
                  color: DunesColors.brandPurple,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '板块文字周报',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: ink,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: DunesColors.brandPurpleSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${widget.reports.length} 份',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.brandPurple,
                  ),
                ),
              ),
              const Spacer(),
              if (widget.reports.length > 1)
                TextButton(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (_expanded.length == widget.reports.length) {
                        _expanded
                          ..clear()
                          ..add(0);
                      } else {
                        for (var i = 0; i < widget.reports.length; i++) {
                          _expanded.add(i);
                        }
                      }
                    });
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: DunesColors.brandPurple,
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(
                    _expanded.length == widget.reports.length
                        ? '仅展开首份'
                        : '全部展开',
                  ),
                ),
            ],
          ),
        ),
        for (var i = 0; i < widget.reports.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _buildSingleReportCard(
            context: context,
            index: i,
            report: widget.reports[i],
            accent: _sectorPalette[i % _sectorPalette.length],
            isDark: isDark,
            ink: ink,
            sub: sub,
          ),
        ],
      ],
    );
  }

  Widget _buildSingleReportCard({
    required BuildContext context,
    required int index,
    required WeeklyTextReportModel report,
    required Color accent,
    required bool isDark,
    required Color ink,
    required Color sub,
  }) {
    final isOpen = _expanded.contains(index);
    final nonEmptySections = report.sections.entries
        .where((e) => e.value.trim().isNotEmpty)
        .toList(growable: false);
    final previewLine = nonEmptySections.isEmpty
        ? '暂无正文内容'
        : nonEmptySections.first.value
              .trim()
              .replaceAll(RegExp(r'\s+'), ' ');
    final sectorTitle = report.sector.trim().isEmpty
        ? '综合板块'
        : report.sector.trim();
    final surface = isDark ? const Color(0xFF1A1728) : Colors.white;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE7E1F4);

    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isOpen ? accent.withValues(alpha: 0.34) : border,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF1E163A).withValues(alpha: isOpen ? 0.06 : 0.03),
            blurRadius: isOpen ? 18 : 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 顶部板块标题栏（带左侧色条）
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                if (isOpen) {
                  _expanded.remove(index);
                } else {
                  _expanded.add(index);
                }
              });
            },
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(width: 4, color: accent),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '#${index + 1}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: accent,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  sectorTitle,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.06)
                                      : const Color(0xFFF4F1FA),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${report.periodStart} ~ ${report.periodEnd}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: sub,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              AnimatedRotation(
                                turns: isOpen ? 0.5 : 0,
                                duration: const Duration(milliseconds: 180),
                                child: Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                  color: sub,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: <Widget>[
                              for (final sec in nonEmptySections)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _sectionAccent(sec.key)
                                        .withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    sec.key,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: _sectionAccent(sec.key),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (!isOpen) ...[
                            const SizedBox(height: 8),
                            Text(
                              previewLine,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.5,
                                color: sub,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 展开后的精细排版正文
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: !isOpen
                ? const SizedBox.shrink()
                : Container(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: border)),
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.02)
                          : const Color(0xFFFCFBFF),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: SelectionArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          for (var s = 0; s < nonEmptySections.length; s++) ...[
                            if (s > 0) const SizedBox(height: 14),
                            _buildFormattedSection(
                              title: nonEmptySections[s].key,
                              content: nonEmptySections[s].value.trim(),
                              isDark: isDark,
                              ink: ink,
                              sub: sub,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormattedSection({
    required String title,
    required String content,
    required bool isDark,
    required Color ink,
    required Color sub,
  }) {
    final secColor = _sectionAccent(title);
    final lines = content
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList(growable: false);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: secColor.withValues(alpha: isDark ? 0.24 : 0.16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 4,
                height: 14,
                decoration: BoxDecoration(
                  color: secColor,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: secColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < lines.length; i++)
            _buildStyledLine(
              line: lines[i],
              isFirst: i == 0,
              accent: secColor,
              ink: ink,
              sub: sub,
            ),
        ],
      ),
    );
  }

  Widget _buildStyledLine({
    required String line,
    required bool isFirst,
    required Color accent,
    required Color ink,
    required Color sub,
  }) {
    // 1. 中文大标题（如：一、提案进度： / 二、标签一：产品）
    if (RegExp(r'^[一二三四五六七八九十]+[、.．]').hasMatch(line)) {
      return Padding(
        padding: EdgeInsets.only(top: isFirst ? 0 : 12, bottom: 5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            line,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: ink,
              height: 1.4,
            ),
          ),
        ),
      );
    }

    // 2. 数字二级标题（如：1、运营商点播 / 2. 重点项目）
    if (RegExp(r'^\d+[、.．]\s*').hasMatch(line)) {
      return Padding(
        padding: EdgeInsets.only(top: isFirst ? 2 : 9, bottom: 3),
        child: Text(
          line,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: ink,
            height: 1.5,
          ),
        ),
      );
    }

    // 3. 括号子条目（如：(1) ... / （1）... / - ... / • ...）
    if (RegExp(r'^([（(]\d+[）)]|[-•·])\s*').hasMatch(line)) {
      return Padding(
        padding: const EdgeInsets.only(left: 10, top: 3, bottom: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 5,
              height: 5,
              margin: const EdgeInsets.only(top: 8, right: 8),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.65),
                shape: BoxShape.circle,
              ),
            ),
            Expanded(
              child: Text(
                line,
                style: TextStyle(
                  fontSize: 12.8,
                  height: 1.65,
                  color: ink.withValues(alpha: 0.88),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // 4. 普通正文段落
    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 4),
      child: Text(
        line,
        style: TextStyle(
          fontSize: 12.8,
          height: 1.65,
          color: sub.withValues(alpha: 0.95),
        ),
      ),
    );
  }

  static Color _sectionAccent(String key) {
    if (key.contains('亮点')) return const Color(0xFF228B6B);
    if (key.contains('风险') || key.contains('问题')) {
      return const Color(0xFFC2453A);
    }
    if (key.contains('计划')) return const Color(0xFFB07A2B);
    return const Color(0xFF6B4FD1);
  }
}

/// 将文字周报列表序列化为 IM 卡片 payload 可携带的 JSON 列表。
List<Map<String, dynamic>> serializeWeeklyTextReports(
  List<WeeklyTextReportModel> reports,
) {
  return reports
      .map(
        (r) => <String, dynamic>{
          'sector': r.sector,
          'periodStart': r.periodStart,
          'periodEnd': r.periodEnd,
          'summary': r.sections['工作总结'] ?? '',
          'highlights': r.sections['亮点'] ?? '',
          'risks': r.sections['风险'] ?? '',
          'nextPlan': r.sections['下一步计划'] ?? '',
        },
      )
      .toList(growable: false);
}

/// 从 IM 卡片 payload 中反序列化文字周报列表。
List<WeeklyTextReportModel> parseWeeklyTextReportsFromPayload(
  Map<String, dynamic>? payload,
) {
  final raw = payload?['textReports'];
  if (raw is! List) return const <WeeklyTextReportModel>[];
  return raw
      .whereType<Map>()
      .map((e) => WeeklyTextReportModel.fromJson(Map<String, dynamic>.from(e)))
      .toList(growable: false);
}

/// 将文字周报拼接为可读 Markdown（确保转发到 IM 时纯文本与卡片阅读都有完整正文）。
String buildWeeklyTextReportsMarkdown(List<WeeklyTextReportModel> reports) {
  if (reports.isEmpty) return '';
  final buf = StringBuffer();
  for (final r in reports) {
    final sector = r.sector.trim().isEmpty ? '综合板块' : r.sector.trim();
    buf.writeln('## $sector（${r.periodStart} ~ ${r.periodEnd}）');
    for (final entry in r.sections.entries) {
      final text = entry.value.trim();
      if (text.isEmpty) continue;
      buf.writeln('### ${entry.key}');
      buf.writeln(text);
      buf.writeln();
    }
  }
  return buf.toString().trim();
}
