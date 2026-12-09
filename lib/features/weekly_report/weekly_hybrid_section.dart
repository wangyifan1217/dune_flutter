import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'weekly_report_models.dart';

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
  final Set<String> _resolvedKeys = <String>{};

  List<WeeklyHybridProjectModel> get _filteredProjects {
    return widget.report.projects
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
                                      _pill(
                                        s.sector,
                                        _teal,
                                        _tealBg,
                                      ),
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
    final effectiveReadOnly = widget.readOnly || !r.canConfirm;
    final isMultiPeriod =
        r.period.periodType == 'month' || r.period.periodType == 'quarter';
    final periodTag = r.period.periodType == 'month'
        ? '月度'
        : (r.period.periodType == 'quarter' ? '季度' : '本周');
    final statusBadge = switch (r.status) {
      'CONFIRMED' => (
        isMultiPeriod
            ? '$periodTag自动汇总 · 复用已确认周报（免二次确认）'
            : '已确认 · 周日20:00自动推给老板',
        _teal,
        _tealBg,
      ),
      'PUBLISHED' => ('已汇总发布', _purple, _purpleSoft),
      _ => ('AI 草稿 · 待部门负责人确认', _amber, _amberBg),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部状态与负责人确认栏
        Container(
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
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _pill(statusBadge.$1, statusBadge.$2, statusBadge.$3),
                  _pill(
                    r.generatedBy == 'ai' ? 'AI 结构化融合' : '规则兜底归集',
                    _purple,
                    _purpleSoft,
                  ),
                  if (r.sector.isNotEmpty)
                    _pill('部门：${r.sector}', _teal, _tealBg),
                ],
              ),
              if (!effectiveReadOnly) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _purple,
                        side: const BorderSide(color: Color(0xFFD5CCF5)),
                      ),
                      onPressed: widget.busy ? null : widget.onRegenerate,
                      icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                      label: Text(widget.busy ? '分析中...' : '重新 AI 分析'),
                    ),
                  if (!isMultiPeriod)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: _teal),
                      onPressed: widget.busy
                          ? null
                          : () => widget.onConfirm?.call(
                                _resolvedKeys.toList(growable: false),
                              ),
                      icon: const Icon(Icons.verified_rounded, size: 16),
                      label: Text(
                        r.status == 'CONFIRMED'
                            ? '重新确认本部门汇报'
                            : '确认本部门汇报',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 1. 本周概览
        _sectionCard(
          context,
          title: '一、本周概览',
          icon: Icons.summarize_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _metricChip('重点项目', '${ov.projectCount} 个', _purple),
                  _metricChip('系统绑定', '${ov.boundItemCount} 项', _teal),
                  _metricChip('周报原文', '${ov.textReportCount} 份', _purple),
                  _metricChip('待协调', '${ov.coordinationCount} 项', _amber),
                  if (ov.receivableTotal > 0)
                    _metricChip(
                      '预计应收',
                      '¥${ov.receivableTotal.toStringAsFixed(0)}',
                      _teal,
                    ),
                  if (ov.pendingConfirmCount > 0)
                    _metricChip('待确认项目', '${ov.pendingConfirmCount} 个', _amber),
                  if (ov.conflictCount > 0)
                    _metricChip('口径分歧', '${ov.conflictCount} 处', _rose),
                ],
              ),
              if (ov.summaryText.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  ov.summaryText,
                  style: const TextStyle(fontSize: 13, height: 1.5),
                ),
              ],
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
        const SizedBox(height: 12),

        // 2. 重点项目
        _sectionCard(
          context,
          title: '二、重点项目 (${projects.length})',
          icon: Icons.folder_special_rounded,
          trailing: SingleChildScrollView(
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
        const SizedBox(height: 12),

        // 3. 待协调事项
        _sectionCard(
          context,
          title: '三、待协调事项 (${r.coordinations.length})',
          icon: Icons.handshake_rounded,
          child: r.coordinations.isEmpty
              ? const Text(
                  '本期无待协调阻塞事项。',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey),
                )
              : Column(
                  children: [
                    for (var i = 0; i < r.coordinations.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _buildCoordinationTile(context, r.coordinations[i]),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildProjectCard(BuildContext context, WeeklyHybridProjectModel p) {
    final (badgeText, badgeInk, badgeBg) = switch (p.sourceType) {
      'proposal_bound' => ('系统绑定（硬数据）', _teal, _tealBg),
      'ai_matched' => ('AI 自动匹配', _purple, _purpleSoft),
      _ => ('待确认项目', _amber, _amberBg),
    };
    final resolved = _resolvedKeys.contains(p.projectKey);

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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  p.projectName,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _pill(badgeText, badgeInk, badgeBg),
            ],
          ),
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
          _fieldRow('市场进展', p.marketProgress),
          _fieldRow('科技进展', p.techProgress),
          _fieldRow('经营结果', p.businessResult),
          _fieldRow('风险卡点', p.risks),
          _fieldRow('下一步', p.nextStep),
          if (p.coordinations.isNotEmpty)
            _fieldRow('待协调', p.coordinations.join('；')),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => _showSourcesSheet(p),
                icon: const Icon(Icons.article_outlined, size: 15),
                label: Text('查看原文 (${p.sources.length})'),
              ),
              const Spacer(),
              if (!(widget.readOnly || !widget.report.canConfirm) &&
                  p.sourceType == 'ai_pending')
                FilterChip(
                  selected: resolved,
                  selectedColor: _purpleSoft,
                  checkmarkColor: _purple,
                  backgroundColor: const Color(0xFFF6F5FA),
                  side: BorderSide(
                    color: resolved ? _purple : const Color(0xFFE4E0F3),
                  ),
                  label: Text(
                    resolved ? '已确认项目归属' : '确认归属',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: resolved ? _purple : const Color(0xFF5D5D78),
                    ),
                  ),
                  onSelected: (v) {
                    setState(() {
                      if (v) {
                        _resolvedKeys.add(p.projectKey);
                      } else {
                        _resolvedKeys.remove(p.projectKey);
                      }
                    });
                  },
                ),
            ],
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
    final isMissing = value.trim().isEmpty || value.trim() == '本期未填报';
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 68,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF6B6A86),
              ),
            ),
          ),
          Expanded(
            child: Text(
              isMissing ? '本期未填报' : value,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: isMissing ? Colors.grey : null,
              ),
            ),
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
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          if (trailing != null) ...[
            const SizedBox(height: 8),
            trailing,
          ],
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
      child: Row(
        mainAxisSize: MainAxisSize.min,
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
