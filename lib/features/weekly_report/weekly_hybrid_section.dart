import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'weekly_overview.dart';
import 'weekly_report_models.dart';

bool _filled(String v) => v.trim().isNotEmpty && v.trim() != '本期未填报';

bool _hasContent(WeeklyHybridProjectModel p) =>
    p.receivableTotal > 0 ||
    p.hasConflict ||
    [
      p.marketProgress,
      p.techProgress,
      p.businessResult,
      p.risks,
      p.nextStep,
      ...p.coordinations,
      p.conflictNote,
    ].any(_filled);

Map<String, List<WeeklyHybridProjectModel>> departmentProjects(
  WeeklyHybridReportModel report,
) {
  final groups = <String, List<WeeklyHybridProjectModel>>{};
  for (final p in report.projects.where(_hasContent)) {
    final names =
        p.sources.map((s) => s.sector.trim()).where(_filled).toSet().toList()
          ..sort();
    final name = report.sector.trim().isNotEmpty
        ? report.sector.trim()
        : names.isEmpty
        ? '其他项目'
        : names.join(' · ');
    (groups[name] ??= []).add(p);
  }
  return groups;
}

List<String> reportLines(String text) => text
    .replaceAllMapped(
      RegExp(r'([。！？])(?=(?:本周)?(?:业务侧|科技侧|经营侧|需协调事项|业务方面|科技方面|经营方面))'),
      (m) => '${m[1]}\n',
    )
    .split(RegExp(r'[\r\n]+|(?<=[；。])'))
    .map((s) => s.trim().replaceFirst(RegExp(r'^[-•]\s*'), ''))
    .where(_filled)
    .toList();

class WeeklyHybridSection extends StatefulWidget {
  const WeeklyHybridSection({
    super.key,
    required this.report,
    this.readOnly = false,
    this.initiallyCollapseDepartments = false,
    this.busy = false,
    this.onRegenerate,
    this.onConfirm,
  });

  final WeeklyHybridReportModel report;
  final bool readOnly;
  final bool initiallyCollapseDepartments;
  final bool busy;
  final VoidCallback? onRegenerate;
  final ValueChanged<List<String>>? onConfirm;

  @override
  State<WeeklyHybridSection> createState() => WeeklyHybridSectionState();
}

class WeeklyHybridSectionState extends State<WeeklyHybridSection> {
  static const _purple = Color(0xFF4324C8);
  static const _purpleSoft = Color(0xFFF2EFFD);
  static const _teal = Color(0xFF0B7A6E);
  static const _tealBg = Color(0xFFE7F7F4);
  static const _amber = Color(0xFFB96B00);
  static const _amberBg = Color(0xFFFDF4E3);
  static const _rose = Color(0xFFC83E4D);
  static const _roseBg = Color(0xFFFDEEEF);

  String _filter = 'all';

  final _anchors = <String, GlobalKey>{};
  final _collapsed = <String>{};

  @override
  void initState() {
    super.initState();
    if (widget.readOnly && widget.initiallyCollapseDepartments) {
      _collapsed.addAll(departmentProjects(widget.report).keys);
    }
  }

  /// 供外层详情页的吸顶导航条调用：自动展开目标部门并平滑滚动至视野内。
  void jumpToDepartment(String area) => _jump(area);

  void _jump(String area) {
    setState(() => _collapsed.remove(area));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _anchors[area]?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.04,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _departmentCard(String area, List<WeeklyHybridProjectModel> entries) {
    final closed = _collapsed.contains(area);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = DunesColors.resolve(context, _purple);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFE3DDF2);
    final headerBg = isDark
        ? ink.withValues(alpha: 0.14)
        : const Color(0xFFF5F2FC);
    return Card(
      key: _anchors.putIfAbsent(area, () => GlobalKey()),
      margin: const EdgeInsets.only(top: 14),
      elevation: 0,
      color: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border, width: 0.9),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Ink(
            color: headerBg,
            child: InkWell(
              onTap: () => setState(() {
                if (closed) {
                  _collapsed.remove(area);
                } else {
                  _collapsed.add(area);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: isDark ? 0.28 : 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.apartment_rounded,
                        color: ink,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        area,
                        style: TextStyle(
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF231D38),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: isDark ? 0.24 : 0.10),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${entries.length} 项',
                        style: TextStyle(
                          color: ink,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: closed ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      child: Icon(
                        Icons.keyboard_arrow_up_rounded,
                        color: ink,
                        size: 21,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: closed
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Divider(height: 1, color: border),
                      for (final (i, p) in entries.indexed) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 14,
                            endIndent: 14,
                            color: border,
                          ),
                        _buildProjectCard(context, p),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  List<WeeklyHybridProjectModel> get _visibleProjects =>
      widget.report.projects.where(_hasContent).toList();

  List<WeeklyHybridProjectModel> get _filteredProjects {
    return _visibleProjects
        .where((p) {
          return switch (_filter) {
            'bound' => p.sourceType == 'proposal_bound',
            'matched' => p.sourceType == 'ai_matched',
            'pending' => p.sourceType == 'ai_pending',
            'conflict' => p.hasConflict,
            _ => true,
          };
        })
        .toList(growable: false);
  }

  void _showSourcesSheet(WeeklyHybridProjectModel p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.72,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.format_quote_rounded,
                        color: _purple,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${p.projectName} · 依据原文 (${p.sources.length})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  if (p.sources.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          '暂无关联的周报原文片段',
                          style: TextStyle(fontSize: 13, color: Colors.grey),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: p.sources.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) {
                          final s = p.sources[idx];
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: DunesColors.resolve(
                                ctx,
                                const Color(0xFFF8F7FC),
                                role: DunesColorRole.surface,
                              ),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE7E3F5),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    _pill(
                                      s.who.isEmpty ? '周报成员' : s.who,
                                      _purple,
                                      _purpleSoft,
                                    ),
                                    if (s.sector.isNotEmpty)
                                      _pill(s.sector, _teal, _tealBg),
                                    if (s.submittedAt.isNotEmpty)
                                      _pill(
                                        s.submittedAt,
                                        const Color(0xFF5D5D78),
                                        const Color(0xFFEEEEF5),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                SelectableText(
                                  s.text,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    final ov = r.overview;
    final projects = _filteredProjects;
    final groups = widget.readOnly ? departmentProjects(r) : null;
    final periodTag = switch (r.period.periodType) {
      'month' => '本月',
      'quarter' => '本季度',
      _ => '本周',
    };
    final allCollapsed =
        groups != null &&
        groups.isNotEmpty &&
        groups.keys.every(_collapsed.contains);
    final accent = DunesColors.resolve(context, _purple);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionCard(
          context,
          title: '$periodTag概览',
          icon: Icons.subject_rounded,
          headerAction: groups != null && groups.isNotEmpty
              ? TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() {
                    if (allCollapsed) {
                      _collapsed.clear();
                    } else {
                      _collapsed.addAll(groups.keys);
                    }
                  }),
                  icon: Icon(
                    allCollapsed
                        ? Icons.unfold_more_rounded
                        : Icons.unfold_less_rounded,
                    size: 16,
                  ),
                  label: Text(
                    allCollapsed ? '全部展开' : '全部收起',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_filled(ov.summaryText)) ...[
                WeeklyOverview(
                  text: ov.summaryText,
                  legacy: (_) => _formatted(ov.summaryText, overview: true),
                ),
                const SizedBox(height: 14),
              ],
              if (groups != null && groups.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in groups.entries)
                      Material(
                        color: isDark
                            ? accent.withValues(alpha: 0.14)
                            : const Color(0xFFF6F3FC),
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => _jump(entry.key),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: accent.withValues(
                                  alpha: isDark ? 0.30 : 0.16,
                                ),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.apartment_rounded,
                                  size: 14,
                                  color: accent,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  entry.key,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.90)
                                        : const Color(0xFF2B2540),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(
                                      alpha: isDark ? 0.28 : 0.12,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${entry.value.length}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    _metricChip(
                      '重点项目',
                      '${_visibleProjects.length} 个',
                      _purple,
                    ),
                    if (r.coordinations.isNotEmpty)
                      _metricChip('待协调', '${r.coordinations.length} 项', _amber),
                    if (ov.receivableTotal > 0)
                      _metricChip(
                        '预计应收',
                        '¥${ov.receivableTotal.toStringAsFixed(0)}',
                        _teal,
                      ),
                    if (ov.conflictCount > 0)
                      _metricChip('口径分歧', '${ov.conflictCount} 处', _rose),
                  ],
                ),
              if (ov.confirmedSectors.isNotEmpty ||
                  ov.omittedSectors.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (ov.confirmedSectors.isNotEmpty)
                      _pill(
                        '已确认部门：${ov.confirmedSectors.join("、")}',
                        _teal,
                        _tealBg,
                      ),
                    if (ov.omittedSectors.isNotEmpty)
                      _pill(
                        '未确认已略过：${ov.omittedSectors.join("、")}',
                        _amber,
                        _amberBg,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (groups != null)
          for (final group in groups.entries)
            _departmentCard(group.key, group.value)
        else ...[
          const SizedBox(height: 12),

          // 2. 重点项目
          _sectionCard(
            context,
            title: '重点项目 · ${projects.length}',
            icon: Icons.folder_special_rounded,
            trailing: widget.readOnly
                ? null
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterChip('all', '全部'),
                        _filterChip('bound', '系统绑定'),
                        _filterChip('matched', 'AI匹配'),
                        _filterChip('pending', '待确认'),
                        _filterChip('conflict', '有分歧'),
                      ],
                    ),
                  ),
            child: projects.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        '当前筛选条件下暂无重点项目',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < projects.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        _buildProjectCard(context, projects[i]),
                      ],
                    ],
                  ),
          ),
        ],
        if (r.coordinations.isNotEmpty) ...[
          const SizedBox(height: 12),
          _sectionCard(
            context,
            title: '待协调事项 · ${r.coordinations.length}',
            icon: Icons.handshake_outlined,
            child: Column(
              children: [
                for (final item in r.coordinations)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _buildCoordinationTile(context, item),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildProjectCard(BuildContext context, WeeklyHybridProjectModel p) {
    final (badgeText, badgeInk, badgeBg) = switch (p.sourceType) {
      'proposal_bound' => ('系统绑定（硬数据）', _teal, _tealBg),
      'ai_matched' => ('AI 自动匹配', _purple, _purpleSoft),
      _ => ('AI 新归集项目', _amber, _amberBg),
    };

    return Container(
      padding: widget.readOnly
          ? const EdgeInsets.fromLTRB(16, 14, 16, 14)
          : const EdgeInsets.all(12),
      decoration: widget.readOnly
          ? null
          : BoxDecoration(
              color: DunesColors.resolve(
                context,
                const Color(0xFFFAF9FE),
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: p.hasConflict
                    ? _rose.withValues(alpha: 0.45)
                    : const Color(0xFFE6E2F5),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.projectName,
            style: const TextStyle(
              fontSize: 16,
              height: 1.4,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (!widget.readOnly) ...[
            const SizedBox(height: 6),
            _pill(badgeText, badgeInk, badgeBg),
          ],
          if (p.progressPct != null ||
              p.dueLabel.isNotEmpty ||
              p.receivableTotal > 0) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (p.progressPct != null)
                  _pill('进度 ${p.progressPct}%', _teal, _tealBg),
                if (p.dueLabel.isNotEmpty)
                  _pill(p.dueLabel, _purple, _purpleSoft),
                if (p.receivableTotal > 0)
                  _pill(
                    '预计应收 ¥${p.receivableTotal.toStringAsFixed(0)}',
                    _teal,
                    _tealBg,
                  ),
              ],
            ),
          ],
          if (p.hasConflict) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _roseBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: _rose,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      p.conflictNote.isEmpty
                          ? '存在口径分歧，请负责人确认。'
                          : p.conflictNote,
                      style: const TextStyle(
                        fontSize: 12,
                        color: _rose,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          _fieldRow('业务进展', p.marketProgress),
          _fieldRow('科技进展', p.techProgress),
          _fieldRow('经营成果', p.businessResult),
          _fieldRow('风险卡点', p.risks),
          _fieldRow('下一步', p.nextStep),
          if (p.coordinations.isNotEmpty && !widget.readOnly)
            _fieldRow('待协调', p.coordinations.join('；')),
          if (widget.readOnly)
            _fieldRow(
              '待协调',
              p.coordinations
                  .where(
                    (v) => !widget.report.coordinations.any(
                      (c) =>
                          c.projectName.trim() == p.projectName.trim() &&
                          c.content.trim() == v.trim(),
                    ),
                  )
                  .join('；'),
            ),
          if (p.sources.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _showSourcesSheet(p),
                icon: const Icon(Icons.article_outlined, size: 15),
                label: Text('查看原文 (${p.sources.length})'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCoordinationTile(
    BuildContext context,
    WeeklyHybridCoordinationModel c,
  ) {
    final isHigh = c.urgency == 'high';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isHigh ? _roseBg : _amberBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _pill(
                isHigh ? '紧急协调' : '待协调',
                isHigh ? _rose : _amber,
                Colors.white.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  c.projectName,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '责任人：${c.owner}',
                style: TextStyle(
                  fontSize: 11.5,
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white70
                      : const Color(0xFF5A5570),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(c.content, style: const TextStyle(fontSize: 12.5, height: 1.4)),
        ],
      ),
    );
  }

  Widget _formatted(String text, {bool overview = false}) {
    final lines = reportLines(text);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = DunesColors.resolve(context, _purple);
    final amber = DunesColors.resolve(context, _amber);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, line) in lines.indexed)
          Builder(
            builder: (_) {
              final isCoord =
                  overview &&
                  (line.contains('需协调') || line.contains('待协调'));
              final badgeColor = isCoord ? amber : accent;
              return Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (overview || lines.length > 1) ...[
                      Padding(
                        padding: EdgeInsets.only(top: overview ? 2 : 5),
                        child: overview
                            ? Container(
                                width: 22,
                                height: 20,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(
                                    alpha: isDark ? 0.24 : 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  (i + 1).toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    color: badgeColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              )
                            : Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.7),
                                  shape: BoxShape.circle,
                                ),
                              ),
                      ),
                      const SizedBox(width: 9),
                    ],
                    Expanded(child: _paragraph(line, overview)),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _paragraph(String line, bool overview) {
    final style = TextStyle(fontSize: overview ? 15 : 14, height: 1.65);
    final lead = RegExp(
      r'^(?:[^，。；：\n]{1,22}：|(?:本周)?(?:业务侧|科技侧|经营侧|业务方面|科技方面|经营方面)|[一二三四五六七八九十]是)',
    ).firstMatch(line);
    final emphasis = RegExp(
      r'\d+(?:\.\d+)?(?:%|万元|亿元|元|万笔|笔|家|个|日|号|项|天|次)|\*\*[^*]+\*\*',
    );
    if (lead == null && !emphasis.hasMatch(line)) {
      return SelectableText(line, style: style);
    }
    final spans = <TextSpan>[];
    var offset = lead?.end ?? 0;
    if (lead != null) {
      spans.add(
        TextSpan(
          text: lead.group(0),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      );
    }
    for (final m in emphasis.allMatches(line, offset)) {
      spans.add(TextSpan(text: line.substring(offset, m.start)));
      spans.add(
        TextSpan(
          text: m.group(0)!.replaceAll('**', ''),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: DunesColors.resolve(context, _purple),
          ),
        ),
      );
      offset = m.end;
    }
    spans.add(TextSpan(text: line.substring(offset)));
    return SelectableText.rich(TextSpan(style: style, children: spans));
  }

  Widget _fieldRow(String label, String value) {
    if (!_filled(value)) return const SizedBox.shrink();
    final accent = switch (label) {
      '科技进展' => const Color(0xFF3475D1),
      '经营成果' => _teal,
      '风险卡点' => _rose,
      '待协调' => _amber,
      _ => _purple,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 12,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, accent),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _formatted(value),
        ],
      ),
    );
  }

  Widget _sectionCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    Widget? headerAction,
    Widget? trailing,
    required Widget child,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = DunesColors.resolve(context, _purple);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFE3DDF2);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border, width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.24 : 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 15, color: accent),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ?headerAction,
            ],
          ),
          if (trailing != null) ...[const SizedBox(height: 10), trailing],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _filterChip(String key, String label) {
    final selected = _filter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: () => setState(() => _filter = key),
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? _purple : const Color(0xFFF4F2FA),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? _purple : const Color(0xFFE4E0F3),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : const Color(0xFF5D5D78),
            ),
          ),
        ),
      ),
    );
  }

  Widget _metricChip(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '$label ',
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF5D5D78)),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color ink, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ink),
      ),
    );
  }
}
