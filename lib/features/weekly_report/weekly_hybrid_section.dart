import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'weekly_report_models.dart';

bool _filled(String v) => v.trim().isNotEmpty && v.trim() != '本期未填报';

enum ReportArea {
  market('业务进展', Icons.business_center_outlined, Color(0xFF2367B7)),
  tech('科技进展', Icons.code_rounded, Color(0xFF6742C3)),
  results('经营成果', Icons.trending_up_rounded, Color(0xFF087964)),
  risks('风险与决策', Icons.flag_outlined, Color(0xFFAB5509));

  const ReportArea(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

typedef AreaEntry = ({
  String title,
  String body,
  WeeklyHybridProjectModel? project,
});

/// IM 预览与详情共享同一份分组，空字段不计数。
Map<ReportArea, List<AreaEntry>> reportAreas(WeeklyHybridReportModel report) {
  final groups = {for (final area in ReportArea.values) area: <AreaEntry>[]};
  final requests = {
    for (final c in report.coordinations)
      (c.projectName.trim(), c.content.trim()),
  };
  for (final p in report.projects) {
    final fields = <ReportArea, String>{
      if (_filled(p.marketProgress)) ReportArea.market: p.marketProgress.trim(),
      if (_filled(p.techProgress)) ReportArea.tech: p.techProgress.trim(),
      if (_filled(p.businessResult) || p.receivableTotal > 0)
        ReportArea.results: [
          if (_filled(p.businessResult)) p.businessResult.trim(),
          if (p.receivableTotal > 0 && !p.businessResult.contains('预计应收'))
            '预计应收 ¥${p.receivableTotal.toStringAsFixed(2)}',
        ].join('\n'),
    };
    final risk = [
      if (_filled(p.risks)) p.risks.trim(),
      if (p.hasConflict)
        _filled(p.conflictNote) ? '口径分歧：${p.conflictNote}' : '项目口径存在分歧，需确认',
      for (final c in p.coordinations.where(_filled).toSet())
        if (!requests.contains((p.projectName.trim(), c.trim()))) '待协调：$c',
    ];
    if (risk.isNotEmpty) fields[ReportArea.risks] = risk.join('\n');
    if (_filled(p.nextStep)) {
      final target = fields.containsKey(ReportArea.risks) || fields.isEmpty
          ? ReportArea.risks
          : fields.keys.first;
      fields[target] = [
        if (fields.containsKey(target)) fields[target]!,
        '下一步：${p.nextStep.trim()}',
      ].join('\n');
    }
    for (final field in fields.entries) {
      groups[field.key]!.add((
        title: p.projectName,
        body: field.value,
        project: p,
      ));
    }
  }
  for (final c in report.coordinations) {
    if (!_filled(c.content) ||
        !requests.remove((c.projectName.trim(), c.content.trim()))) {
      continue;
    }
    groups[ReportArea.risks]!.add((
      title: _filled(c.projectName) ? c.projectName : '待协调事项',
      body: [
        '${c.urgency == 'high' ? '紧急协调' : '待协调'}：${c.content}',
        if (_filled(c.owner)) '责任人：${c.owner}',
      ].join('\n'),
      project: null,
    ));
  }
  groups.removeWhere((_, items) => items.isEmpty);
  return groups;
}

class WeeklyHybridSection extends StatefulWidget {
  const WeeklyHybridSection({
    super.key,
    required this.report,
    this.readOnly = false,
    this.busy = false,
    this.onRegenerate,
    this.onConfirm,
  });

  final WeeklyHybridReportModel report;
  final bool readOnly;
  final bool busy;
  final VoidCallback? onRegenerate;
  final ValueChanged<List<String>>? onConfirm;

  @override
  State<WeeklyHybridSection> createState() => _WeeklyHybridSectionState();
}

class _WeeklyHybridSectionState extends State<WeeklyHybridSection> {
  static const _purple = Color(0xFF4324C8);
  static const _purpleSoft = Color(0xFFF2EFFD);
  static const _teal = Color(0xFF0B7A6E);
  static const _tealBg = Color(0xFFE7F7F4);
  static const _amber = Color(0xFFB96B00);
  static const _amberBg = Color(0xFFFDF4E3);
  static const _rose = Color(0xFFC83E4D);
  static const _roseBg = Color(0xFFFDEEEF);

  String _filter = 'all';

  final _anchors = {for (final a in ReportArea.values) a: GlobalKey()};
  final _collapsed = <ReportArea>{};

  void _jump(ReportArea area) {
    setState(() => _collapsed.remove(area));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _anchors[area]?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _areaCard(ReportArea area, List<AreaEntry> entries) {
    final closed = _collapsed.contains(area);
    final ink = DunesColors.resolve(context, area.color);
    return Card(
      key: _anchors[area],
      margin: const EdgeInsets.only(top: 12),
      elevation: 0,
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: ink.withValues(alpha: 0.17)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Ink(
            color: ink.withValues(alpha: 0.07),
            child: InkWell(
              onTap: () => setState(() {
                if (closed) {
                  _collapsed.remove(area);
                } else {
                  _collapsed.add(area);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(area.icon, color: ink, size: 21),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        area.label,
                        style: TextStyle(
                          color: ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${entries.length} 项',
                      style: TextStyle(color: ink, fontSize: 13),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      closed ? Icons.expand_more : Icons.expand_less,
                      color: ink,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!closed)
            for (final (index, entry) in entries.indexed) ...[
              if (index > 0)
                const Divider(height: 1, indent: 16, endIndent: 16),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      entry.body,
                      style: const TextStyle(fontSize: 14, height: 1.65),
                    ),
                    if (entry.project case final p?)
                      Wrap(
                        spacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (p.progressPct != null)
                            Text(
                              '进度 ${p.progressPct}%',
                              style: TextStyle(color: ink, fontSize: 12),
                            ),
                          if (_filled(p.dueLabel))
                            Text(
                              p.dueLabel,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          if (p.sources.isNotEmpty)
                            TextButton(
                              onPressed: () => _showSourcesSheet(p),
                              child: Text('查看原文 (${p.sources.length})'),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  List<WeeklyHybridProjectModel> get _visibleProjects => widget.report.projects
      .where(
        (p) => [
          p.marketProgress,
          p.techProgress,
          p.businessResult,
          p.risks,
          p.nextStep,
          ...p.coordinations,
          p.conflictNote,
        ].any(_filled),
      )
      .toList(growable: false);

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
    final groups = widget.readOnly ? reportAreas(r) : null;
    final periodTag = switch (r.period.periodType) {
      'month' => '本月',
      'quarter' => '本季度',
      _ => '本周',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionCard(
          context,
          title: '$periodTag概览',
          icon: Icons.subject_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_filled(ov.summaryText)) ...[
                SelectableText(
                  ov.summaryText.trim(),
                  style: const TextStyle(fontSize: 15, height: 1.7),
                ),
                const SizedBox(height: 14),
              ],
              if (groups != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final area in groups.keys)
                      ActionChip(
                        avatar: Icon(
                          area.icon,
                          size: 16,
                          color: DunesColors.resolve(context, area.color),
                        ),
                        label: Text(area.label),
                        onPressed: () => _jump(area),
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
          for (final group in groups.entries) _areaCard(group.key, group.value)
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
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
          if (p.coordinations.isNotEmpty)
            _fieldRow('待协调', p.coordinations.join('；')),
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
                style: const TextStyle(fontSize: 11.5, color: Colors.black54),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(c.content, style: const TextStyle(fontSize: 12.5, height: 1.4)),
        ],
      ),
    );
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
          SelectableText(
            value.trim(),
            style: const TextStyle(fontSize: 14, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE4E0F3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: _purple),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (trailing != null) ...[const SizedBox(height: 8), trailing],
          const SizedBox(height: 10),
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
