import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import 'dunes_weekly_report_models.dart';
import 'robot_markdown.dart';

typedef DunesWeeklyDetailOpener = Future<void> Function(
  BuildContext context, {
  int? taskId,
  int? proposalId,
  String proposalKind,
});

typedef DunesWeeklyRemindHandler = void Function(
  BuildContext context, {
  required String target,
  required String summary,
});

const _ink = Color(0xFF15153E);
const _inkMuted = Color(0xFF5D5B7A);
const _purple = Color(0xFF3B10B9);
const _purpleFill = Color(0xFFE7E1FB);
const _rule = Color(0xFFDED9F2);
const _tealInk = Color(0xFF00685D);
const _tealFill = Color(0xFFDDF6F1);
const _blueInk = Color(0xFF0067DF);
const _blueFill = Color(0xFFE2EEFF);
const _goldInk = Color(0xFFB96B00);
const _goldFill = Color(0xFFFCF3E2);
const _redInk = Color(0xFFD93838);
const _redFill = Color(0xFFFDE7E7);

/// 统一弹框容器：宽屏居中 Dialog，窄屏底部 BottomSheet。
Future<void> _showResponsiveReportModal(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 680) {
    return showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final size = MediaQuery.sizeOf(dialogCtx);
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 28,
            vertical: 24,
          ),
          backgroundColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 660,
              maxHeight: size.height * 0.86,
            ),
            child: Material(
              color: DunesColors.resolve(
                dialogCtx,
                const Color(0xFFFAF9FF),
                role: DunesColorRole.surface,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: DunesColors.resolve(
                    dialogCtx,
                    _rule,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: builder(dialogCtx),
            ),
          ),
        );
      },
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      final size = MediaQuery.sizeOf(sheetCtx);
      return Container(
        constraints: BoxConstraints(maxHeight: size.height * 0.88),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            sheetCtx,
            const Color(0xFFFAF9FF),
            role: DunesColorRole.surface,
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    sheetCtx,
                    _rule,
                    role: DunesColorRole.border,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Flexible(child: builder(sheetCtx)),
            ],
          ),
        ),
      );
    },
  );
}

/// 0. 子板块「？」口径与数据依据轻弹窗
Future<void> showSectionMethodologyDialog(
  BuildContext context, {
  required String title,
  required String sourceLabel,
  required String methodology,
  String periodLabel = '',
}) {
  final purple = DunesColors.resolve(context, _purple);
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titlePadding: const EdgeInsets.fromLTRB(18, 16, 12, 8),
      contentPadding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
      title: Row(
        children: [
          Icon(Icons.help_outline_rounded, size: 18, color: purple),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '$title · 数据依据与口径',
              style: TextStyle(
                color: DunesColors.resolve(dialogCtx, _ink),
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _InfoBanner(
              icon: Icons.storage_outlined,
              text: '数据来源：$sourceLabel',
            ),
            if (periodLabel.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '统计周期：$periodLabel',
                style: TextStyle(
                  color: DunesColors.resolve(dialogCtx, _inkMuted),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              '得出依据与计算口径',
              style: TextStyle(
                color: DunesColors.resolve(dialogCtx, _ink),
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              methodology,
              style: TextStyle(
                color: DunesColors.resolve(dialogCtx, _inkMuted),
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogCtx).pop(),
          child: const Text('知道了'),
        ),
      ],
    ),
  );
}

/// 0B. 右上角「i」全局数据明细与口径弹窗（双 Tab：分板块口径卡片 / 原始文本核对）
Future<void> showReportOverviewMethodologyModal(
  BuildContext context, {
  required String periodLabel,
  required List<({String title, String source, String formula})> entries,
  required String rawMarkdown,
}) {
  return _showResponsiveReportModal(
    context,
    builder: (ctx) => _ReportOverviewMethodologyBody(
      periodLabel: periodLabel,
      entries: entries,
      rawMarkdown: rawMarkdown,
    ),
  );
}

class _ReportOverviewMethodologyBody extends StatefulWidget {
  const _ReportOverviewMethodologyBody({
    required this.periodLabel,
    required this.entries,
    required this.rawMarkdown,
  });

  final String periodLabel;
  final List<({String title, String source, String formula})> entries;
  final String rawMarkdown;

  @override
  State<_ReportOverviewMethodologyBody> createState() =>
      _ReportOverviewMethodologyBodyState();
}

class _ReportOverviewMethodologyBodyState
    extends State<_ReportOverviewMethodologyBody> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    final bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final purple = DunesColors.resolve(context, _purple);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModalHeader(
          title: '数据明细与统计口径',
          subtitle: widget.periodLabel.isEmpty
              ? '各板块数据来源与计算规则说明'
              : widget.periodLabel,
          sourceLabel: '沙丘经营周报 · 全局口径说明',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            children: [
              _SegmentButton(
                label: '分板块口径（${widget.entries.length}）',
                selected: _tab == 0,
                onTap: () => setState(() => _tab = 0),
              ),
              const SizedBox(width: 8),
              _SegmentButton(
                label: '周报原文',
                selected: _tab == 1,
                onTap: () => setState(() => _tab = 1),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: _tab == 0
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final e in widget.entries) ...[
                        Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: line),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.verified_outlined,
                                    size: 14,
                                    color: purple,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    e.title,
                                    style: TextStyle(
                                      color: DunesColors.resolve(context, _ink),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: DunesColors.resolve(
                                    context,
                                    _purpleFill,
                                    role: DunesColorRole.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  '来源：${e.source}',
                                  style: TextStyle(
                                    color: purple,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                e.formula,
                                style: TextStyle(
                                  color: DunesColors.resolve(
                                    context,
                                    _inkMuted,
                                  ),
                                  fontSize: 11.5,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: purple,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: widget.rawMarkdown),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('已复制周报原文'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 14),
                          label: const Text(
                            '复制原文',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: line),
                        ),
                        child: RobotMarkdown(
                          markdown: widget.rawMarkdown,
                          selectable: true,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

/// 1. 业务模块明细弹框（灯塔资管 / 实际经营 / 提案进展 / 成本审批 / 会议纪要 / 差旅）
Future<void> showWeeklySectionDrilldownModal(
  BuildContext context, {
  required DunesReportSectionDrilldown section,
  DunesWeeklyDetailOpener? onOpenDetail,
  DunesWeeklyRemindHandler? onRemind,
  String? initialGroupKey,
}) {
  return _showResponsiveReportModal(
    context,
    builder: (ctx) => _SectionDrilldownBody(
      section: section,
      onOpenDetail: onOpenDetail,
      onRemind: onRemind,
      initialGroupKey: initialGroupKey,
    ),
  );
}

class _SectionDrilldownBody extends StatefulWidget {
  const _SectionDrilldownBody({
    required this.section,
    this.onOpenDetail,
    this.onRemind,
    this.initialGroupKey,
  });

  final DunesReportSectionDrilldown section;
  final DunesWeeklyDetailOpener? onOpenDetail;
  final DunesWeeklyRemindHandler? onRemind;
  final String? initialGroupKey;

  @override
  State<_SectionDrilldownBody> createState() => _SectionDrilldownBodyState();
}

class _SectionDrilldownBodyState extends State<_SectionDrilldownBody> {
  late String _selectedKey;
  final Set<String> _remindedKeys = <String>{};

  @override
  void initState() {
    super.initState();
    final groups = widget.section.groups;
    final initial = widget.initialGroupKey?.trim() ?? '';
    if (initial.isNotEmpty && groups.any((g) => g.key == initial)) {
      _selectedKey = initial;
    } else if (groups.isNotEmpty) {
      _selectedKey = groups.first.key;
    } else {
      _selectedKey = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.section;
    final activeGroup = s.groups
        .where((g) => g.key == _selectedKey)
        .firstOrNull;
    final countLabel = activeGroup != null
        ? '当前分组共 ${activeGroup.items.length} 条明细'
        : (s.metrics.isNotEmpty ? '共 ${s.metrics.length} 项指标明细' : '数据均可溯源');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModalHeader(
          title: '${s.title} · 明细',
          subtitle: s.subtitle,
          sourceLabel: s.sourceLabel,
        ),
        if (s.groups.length > 1)
          _ModalTabBar(
            tabs: [
              for (final g in s.groups)
                (key: g.key, label: g.label, badge: g.badge),
            ],
            selectedKey: _selectedKey,
            onSelected: (k) => setState(() => _selectedKey = k),
          ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (s.summaryKpis.isNotEmpty) ...[
                  _SummaryKpiRow(kpis: s.summaryKpis),
                  const SizedBox(height: 12),
                ],
                if (s.trendPoints.isNotEmpty) ...[
                  _TrendBarStrip(points: s.trendPoints),
                  const SizedBox(height: 12),
                ],
                if (s.metrics.isNotEmpty) ...[
                  _MetricCompareTable(rows: s.metrics),
                  const SizedBox(height: 12),
                ],
                if (activeGroup != null) ...[
                  if (activeGroup.items.isEmpty)
                    const _EmptyHint(text: '该分组暂无明细记录')
                  else
                    for (var i = 0; i < activeGroup.items.length; i++) ...[
                      _DrilldownItemCard(
                        item: activeGroup.items[i],
                        onOpenDetail: widget.onOpenDetail,
                        reminded: _remindedKeys.contains(
                          '${activeGroup.key}:$i',
                        ),
                        onRemind: widget.onRemind == null
                            ? null
                            : (ctx, {required target, required summary}) {
                                setState(
                                  () =>
                                      _remindedKeys.add('${activeGroup.key}:$i'),
                                );
                                widget.onRemind!(
                                  ctx,
                                  target: target,
                                  summary: summary,
                                );
                              },
                      ),
                      const SizedBox(height: 9),
                    ],
                ],
                if (s.formulaNote.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  _InfoBanner(
                    icon: Icons.rule_folder_outlined,
                    text: '口径说明：${s.formulaNote}',
                  ),
                ],
              ],
            ),
          ),
        ),
        _ModalFooter(hint: countLabel),
      ],
    );
  }
}

/// 2. 部门周报洞察弹框（双 Tab：AI 可溯源提炼 / 部门填报原文）
Future<void> showDepartmentAnalysisModal(
  BuildContext context, {
  required DunesDepartmentAnalysis analysis,
  DunesWeeklyDetailOpener? onOpenDetail,
  int initialTab = 0,
  String initialCategory = 'all',
}) {
  return _showResponsiveReportModal(
    context,
    builder: (ctx) => _DepartmentAnalysisBody(
      analysis: analysis,
      onOpenDetail: onOpenDetail,
      initialTab: initialTab,
      initialCategory: initialCategory,
    ),
  );
}

class _DepartmentAnalysisBody extends StatefulWidget {
  const _DepartmentAnalysisBody({
    required this.analysis,
    this.onOpenDetail,
    this.initialTab = 0,
    this.initialCategory = 'all',
  });

  final DunesDepartmentAnalysis analysis;
  final DunesWeeklyDetailOpener? onOpenDetail;
  final int initialTab;
  final String initialCategory;

  @override
  State<_DepartmentAnalysisBody> createState() =>
      _DepartmentAnalysisBodyState();
}

class _DepartmentAnalysisBodyState extends State<_DepartmentAnalysisBody> {
  late int _tabIndex;
  late String _category;
  String _selectedDepartment = '';

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 1);
    _category = widget.initialCategory;
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.analysis;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModalHeader(
          title: '部门周报洞察',
          subtitle: '本期已提交 ${a.submittedCount} 份周报',
          sourceLabel: a.sourceLabel,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            children: [
              _SegmentButton(
                label: 'AI 提炼（含原文证据）',
                selected: _tabIndex == 0,
                onTap: () => setState(() => _tabIndex = 0),
              ),
              const SizedBox(width: 8),
              _SegmentButton(
                label: '部门原始周报 (${a.rawReports.length})',
                selected: _tabIndex == 1,
                onTap: () => setState(() => _tabIndex = 1),
              ),
            ],
          ),
        ),
        if (a.submittedDepartments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: _InfoBanner(
              icon: Icons.check_circle_outline_rounded,
              tone: 'teal',
              text: '本期已提交：${a.submittedDepartments.join('、')}',
            ),
          ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: _tabIndex == 0 ? _buildInsightsTab(a) : _buildRawTab(a),
          ),
        ),
      ],
    );
  }

  Widget _buildInsightsTab(DunesDepartmentAnalysis a) {
    final entries = <(String, String, DunesEvidenceInsight)>[
      if (_category == 'all' || _category == 'highlights')
        for (final item in a.highlights) ('重点进展', 'teal', item),
      if (_category == 'all' || _category == 'risks')
        for (final item in a.risks) ('风险阻塞', 'red', item),
      if (_category == 'all' || _category == 'coordinations')
        for (final item in a.coordinations) ('待协同项', 'gold', item),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _FilterPill(
              label:
                  '全部 (${a.highlights.length + a.risks.length + a.coordinations.length})',
              selected: _category == 'all',
              onTap: () => setState(() => _category = 'all'),
            ),
            _FilterPill(
              label: '重点进展 (${a.highlights.length})',
              selected: _category == 'highlights',
              onTap: () => setState(() => _category = 'highlights'),
            ),
            _FilterPill(
              label: '风险阻塞 (${a.risks.length})',
              selected: _category == 'risks',
              onTap: () => setState(() => _category = 'risks'),
            ),
            _FilterPill(
              label: '待协同 (${a.coordinations.length})',
              selected: _category == 'coordinations',
              onTap: () => setState(() => _category = 'coordinations'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (entries.isEmpty)
          const _EmptyHint(text: '当前筛选下暂无周报提炼记录')
        else
          for (final entry in entries) ...[
            _EvidenceInsightCard(
              categoryLabel: entry.$1,
              tone: entry.$2,
              insight: entry.$3,
              onOpenDetail: widget.onOpenDetail,
              onViewRawDepartment:
                  entry.$3.department.isNotEmpty &&
                      a.rawReports.any(
                        (r) => r.department == entry.$3.department,
                      )
                  ? () => setState(() {
                      _selectedDepartment = entry.$3.department;
                      _tabIndex = 1;
                    })
                  : null,
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildRawTab(DunesDepartmentAnalysis a) {
    final depts = a.rawReports.map((r) => r.department).toSet().toList();
    final filtered = _selectedDepartment.isEmpty
        ? a.rawReports
        : a.rawReports
              .where((r) => r.department == _selectedDepartment)
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (depts.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _FilterPill(
                label: '全部部门',
                selected: _selectedDepartment.isEmpty,
                onTap: () => setState(() => _selectedDepartment = ''),
              ),
              for (final d in depts)
                _FilterPill(
                  label: d,
                  selected: _selectedDepartment == d,
                  onTap: () => setState(() => _selectedDepartment = d),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (filtered.isEmpty)
          const _EmptyHint(text: '本期暂无已提交的部门原始周报')
        else
          for (final r in filtered) ...[
            _RawReportCard(report: r),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

/// 3. 上周计划 vs 本周落地对比弹框
Future<void> showPlanComparisonModal(
  BuildContext context, {
  required DunesPlanComparison comparison,
  DunesWeeklyDetailOpener? onOpenDetail,
  String initialFilter = 'all',
  String initialDepartment = '',
}) {
  return _showResponsiveReportModal(
    context,
    builder: (ctx) => _PlanComparisonBody(
      comparison: comparison,
      onOpenDetail: onOpenDetail,
      initialFilter: initialFilter,
      initialDepartment: initialDepartment,
    ),
  );
}

class _PlanComparisonBody extends StatefulWidget {
  const _PlanComparisonBody({
    required this.comparison,
    this.onOpenDetail,
    this.initialFilter = 'all',
    this.initialDepartment = '',
  });

  final DunesPlanComparison comparison;
  final DunesWeeklyDetailOpener? onOpenDetail;
  final String initialFilter;
  final String initialDepartment;

  @override
  State<_PlanComparisonBody> createState() => _PlanComparisonBodyState();
}

class _PlanComparisonBodyState extends State<_PlanComparisonBody> {
  late String _statusFilter;
  late String _departmentFilter;

  @override
  void initState() {
    super.initState();
    _statusFilter = widget.initialFilter;
    _departmentFilter = widget.initialDepartment;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.comparison;
    final depts = c.items.map((e) => e.department).toSet().toList();
    final filtered = c.items
        .where((item) {
          if (_departmentFilter.isNotEmpty &&
              item.department != _departmentFilter) {
            return false;
          }
          return switch (_statusFilter) {
            'alert' => item.status.isAlert,
            'achieved' => item.status == DunesPlanCompareStatus.achieved,
            'in_progress' => item.status == DunesPlanCompareStatus.inProgress,
            _ => true,
          };
        })
        .toList(growable: false);

    final periodDesc =
        c.previousPeriodLabel.isNotEmpty && c.currentPeriodLabel.isNotEmpty
        ? '上周 ${c.previousPeriodLabel} 计划  →  本周 ${c.currentPeriodLabel} 落地'
        : '上周计划 ${c.totalCount} 项 · 达成率 ${c.achievementRatePercent}%';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModalHeader(
          title: '上周计划 vs 本周落地对比',
          subtitle: periodDesc,
          sourceLabel: c.sourceLabel,
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (c.missingLastWeekDepartments.isNotEmpty) ...[
                  _InfoBanner(
                    icon: Icons.info_outline_rounded,
                    text:
                        '上周未填报下周计划（不纳入比对）：${c.missingLastWeekDepartments.join('、')}',
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _FilterPill(
                      label: '全部 (${c.items.length})',
                      selected: _statusFilter == 'all',
                      onTap: () => setState(() => _statusFilter = 'all'),
                    ),
                    _FilterPill(
                      label: '滞后/未提及 (${c.alertCount})',
                      selected: _statusFilter == 'alert',
                      tone: 'red',
                      onTap: () => setState(() => _statusFilter = 'alert'),
                    ),
                    _FilterPill(
                      label: '已达成 (${c.achievedCount})',
                      selected: _statusFilter == 'achieved',
                      tone: 'teal',
                      onTap: () => setState(() => _statusFilter = 'achieved'),
                    ),
                    _FilterPill(
                      label: '推进中 (${c.inProgressCount})',
                      selected: _statusFilter == 'in_progress',
                      tone: 'blue',
                      onTap: () =>
                          setState(() => _statusFilter = 'in_progress'),
                    ),
                  ],
                ),
                if (depts.length > 1) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _FilterPill(
                        label: '全部部门',
                        selected: _departmentFilter.isEmpty,
                        onTap: () => setState(() => _departmentFilter = ''),
                      ),
                      for (final d in depts)
                        _FilterPill(
                          label: d,
                          selected: _departmentFilter == d,
                          onTap: () => setState(() => _departmentFilter = d),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                if (filtered.isEmpty)
                  const _EmptyHint(text: '当前筛选条件下暂无计划对比项')
                else
                  for (final item in filtered) ...[
                    _PlanCompareCard(
                      item: item,
                      onOpenDetail: widget.onOpenDetail,
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 4. 部门一览综合弹框（3 Tab：指标概览 / 上周计划对比 / 本周原文）
Future<void> showDepartmentCompositeModal(
  BuildContext context, {
  required String department,
  DunesDepartmentOverviewRow? row,
  DunesDepartmentAnalysis? analysis,
  DunesPlanComparison? comparison,
  DunesWeeklyDetailOpener? onOpenDetail,
}) {
  return _showResponsiveReportModal(
    context,
    builder: (ctx) => _DepartmentCompositeBody(
      department: department,
      row: row,
      analysis: analysis,
      comparison: comparison,
      onOpenDetail: onOpenDetail,
    ),
  );
}

class _DepartmentCompositeBody extends StatefulWidget {
  const _DepartmentCompositeBody({
    required this.department,
    this.row,
    this.analysis,
    this.comparison,
    this.onOpenDetail,
  });

  final String department;
  final DunesDepartmentOverviewRow? row;
  final DunesDepartmentAnalysis? analysis;
  final DunesPlanComparison? comparison;
  final DunesWeeklyDetailOpener? onOpenDetail;

  @override
  State<_DepartmentCompositeBody> createState() =>
      _DepartmentCompositeBodyState();
}

class _DepartmentCompositeBodyState extends State<_DepartmentCompositeBody> {
  String _tab = 'overview';

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final rawReports = (widget.analysis?.rawReports ?? const [])
        .where((r) => r.department == widget.department)
        .toList(growable: false);
    final planItems = (widget.comparison?.items ?? const [])
        .where((p) => p.department == widget.department)
        .toList(growable: false);

    final leaderTag = (row != null && row.leaderNames.isNotEmpty)
        ? '负责人：${row.leaderNames} · '
        : '';
    final subtitle = row == null
        ? '部门周报与计划落地核验'
        : row.isBusiness
        ? '$leaderTag提案完成 ${row.proposalDone} · 成本获批 ${row.costApproved}'
        : '$leaderTag主任务完成 ${row.taskDone.isEmpty ? '-' : '${row.taskDone} 项'} · 逾期 ${row.taskOverdueCount} 项';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ModalHeader(
          title: '${widget.department} · 综合档案',
          subtitle: subtitle,
          sourceLabel: row != null && !row.isBusiness
              ? '千机主任务 + 业务台账 + 填报周报'
              : '提案与业务台账 + 填报周报',
        ),
        _ModalTabBar(
          tabs: [
            (key: 'overview', label: '指标概览', badge: ''),
            (key: 'plan', label: '计划对比', badge: '${planItems.length}'),
            (key: 'raw', label: '本周原文', badge: '${rawReports.length}'),
          ],
          selectedKey: _tab,
          onSelected: (k) => setState(() => _tab = k),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: switch (_tab) {
              'plan' => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (planItems.isEmpty)
                    const _EmptyHint(text: '该部门上周未填报下周计划或暂无对比记录')
                  else
                    for (final item in planItems) ...[
                      _PlanCompareCard(
                        item: item,
                        onOpenDetail: widget.onOpenDetail,
                      ),
                      const SizedBox(height: 9),
                    ],
                ],
              ),
              'raw' => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rawReports.isEmpty)
                    const _EmptyHint(text: '该部门本周暂未提交填报周报')
                  else
                    for (final report in rawReports) ...[
                      _RawReportCard(report: report),
                      const SizedBox(height: 9),
                    ],
                ],
              ),
              _ => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (row != null) ...[
                    _SummaryKpiRow(
                      kpis: [
                        DunesSummaryKpi(
                          label: row.isBusiness ? '本周提案完成' : '主任务完成',
                          value: row.isBusiness
                              ? row.proposalDone
                              : '${row.taskDone.isEmpty ? '-' : row.taskDone} 项',
                          note: row.taskDetailNote,
                          tone: row.taskOverdueCount >= 10
                              ? 'red'
                              : (row.isBusiness ? 'teal' : 'blue'),
                        ),
                        DunesSummaryKpi(
                          label: '成本获批',
                          value: row.costApproved,
                          note: '差旅 ${row.travelAmount}',
                          tone: 'purple',
                        ),
                        DunesSummaryKpi(
                          label: '周报 / 计划',
                          value: row.resolvedWeeklyReportLabel,
                          note: row.planRateLabel.isEmpty ||
                                  row.planRateLabel == '-'
                              ? '会议纪要 ${row.minutesCount}'
                              : '计划达成 ${row.planRateLabel}',
                          tone: row.isPartiallyMissingReport
                              ? 'gold'
                              : (row.weeklyReportSubmitted ? 'teal' : 'red'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (row.subDepartments.isNotEmpty) ...[
                      const _SubSectionTitle(
                        icon: Icons.account_tree_outlined,
                        title: '归并子部门构成',
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final sub in row.subDepartments)
                            _StatusChip(
                              label: sub,
                              fg: _purple,
                              bg: _purpleFill,
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                  ],
                  if (planItems.isNotEmpty) ...[
                    _SubSectionTitle(
                      icon: Icons.track_changes_rounded,
                      title: '上周计划落地速览（${planItems.length} 项）',
                    ),
                    const SizedBox(height: 8),
                    _PlanCompareCard(
                      item: planItems.first,
                      onOpenDetail: widget.onOpenDetail,
                    ),
                    if (planItems.length > 1)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => setState(() => _tab = 'plan'),
                          child: Text('查看全部 ${planItems.length} 项计划对比 ›'),
                        ),
                      ),
                  ],
                ],
              ),
            },
          ),
        ),
        _ModalFooter(
          hint: '已归并 ${row?.subDepartments.length ?? 1} 个组织单元 · 原始周报 ${rawReports.length} 份',
        ),
      ],
    );
  }
}

// ─────────────────────────── 通用弹窗内部组件 ───────────────────────────

class _ModalHeader extends StatelessWidget {
  const _ModalHeader({
    required this.title,
    this.subtitle = '',
    this.sourceLabel = '',
  });

  final String title;
  final String subtitle;
  final String sourceLabel;

  @override
  Widget build(BuildContext context) {
    final purple = DunesColors.resolve(context, _purple);
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFF3F0FC),
          role: DunesColorRole.surface,
        ),
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: DunesColors.resolve(context, _ink),
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: DunesColors.resolve(context, _inkMuted),
                      fontSize: 11.5,
                    ),
                  ),
                ],
                if (sourceLabel.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        _purpleFill,
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '数据来源：$sourceLabel',
                      style: TextStyle(
                        color: purple,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.close_rounded, size: 20, color: purple),
          ),
        ],
      ),
    );
  }
}

class _SubSectionTitle extends StatelessWidget {
  const _SubSectionTitle({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final purple = DunesColors.resolve(context, _purple);
    return Row(
      children: [
        Icon(icon, size: 15, color: purple),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            color: DunesColors.resolve(context, _ink),
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({
    required this.icon,
    required this.text,
    this.tone = 'purple',
  });

  final IconData icon;
  final String text;
  final String tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = _toneColors(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, bg, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: DunesColors.resolve(context, fg)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: DunesColors.resolve(context, fg),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendBarStrip extends StatelessWidget {
  const _TrendBarStrip({required this.points});

  final List<DunesTrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final maxVal = points.fold<double>(
      0,
      (m, p) => p.value > m ? p.value : m,
    );
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    final bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final purple = DunesColors.resolve(context, _purple);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '近 ${points.length} 周真实走势',
            style: TextStyle(
              color: DunesColors.resolve(context, _ink),
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < points.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          points[i].displayValue,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: i == points.length - 1
                                ? purple
                                : DunesColors.resolve(context, _inkMuted),
                            fontSize: 10,
                            fontWeight: i == points.length - 1
                                ? FontWeight.w800
                                : FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          height: maxVal > 0
                              ? (36 * (points[i].value / maxVal))
                                  .clamp(6.0, 36.0)
                              : 6,
                          decoration: BoxDecoration(
                            color: i == points.length - 1
                                ? purple
                                : purple.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          points[i].label,
                          style: TextStyle(
                            color: DunesColors.resolve(context, _inkMuted),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (points[i].secondaryLabel.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            points[i].secondaryLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: DunesColors.resolve(context, _tealInk),
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricCompareTable extends StatelessWidget {
  const _MetricCompareTable({required this.rows});

  final List<DunesMetricCompareRow> rows;

  @override
  Widget build(BuildContext context) {
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    final headerBg = DunesColors.resolve(
      context,
      const Color(0xFFE5E0FA),
      role: DunesColorRole.surface,
    );
    final rowBg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Table(
        border: TableBorder.all(color: line),
        columnWidths: const {
          0: FlexColumnWidth(2.2),
          1: FlexColumnWidth(2),
          2: FlexColumnWidth(2),
          3: FlexColumnWidth(1.8),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(color: headerBg),
            children: [
              for (final h in const ['指标', '本周', '上周', '变化/说明'])
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: Text(
                    h,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: DunesColors.resolve(context, _ink),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          for (final r in rows)
            TableRow(
              decoration: BoxDecoration(color: rowBg),
              children: [
                _cell(context, r.label, bold: true),
                _cell(context, r.currentValue, bold: true),
                _cell(context, r.previousValue.isEmpty ? '-' : r.previousValue),
                _cell(
                  context,
                  r.deltaLabel.isNotEmpty
                      ? r.deltaLabel
                      : (r.note.isEmpty ? '-' : r.note),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, String text, {bool bold = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: DunesColors.resolve(context, _ink),
            fontSize: 11,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
}

class _ModalTabBar extends StatelessWidget {
  const _ModalTabBar({
    required this.tabs,
    required this.selectedKey,
    required this.onSelected,
  });

  final List<({String key, String label, String badge})> tabs;
  final String selectedKey;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    final purple = DunesColors.resolve(context, _purple);
    return Container(
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            for (final t in tabs)
              InkWell(
                onTap: () => onSelected(t.key),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: t.key == selectedKey
                            ? purple
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        t.label,
                        style: TextStyle(
                          color: t.key == selectedKey
                              ? purple
                              : DunesColors.resolve(context, _inkMuted),
                          fontSize: 12,
                          fontWeight: t.key == selectedKey
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                      if (t.badge.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5.5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: t.key == selectedKey
                                ? purple.withValues(alpha: 0.14)
                                : DunesColors.resolve(
                                    context,
                                    const Color(0xFFF0EEF8),
                                    role: DunesColorRole.surface,
                                  ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            t.badge,
                            style: TextStyle(
                              color: t.key == selectedKey
                                  ? purple
                                  : DunesColors.resolve(context, _inkMuted),
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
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
    );
  }
}

class _SummaryKpiRow extends StatelessWidget {
  const _SummaryKpiRow({required this.kpis});

  final List<DunesSummaryKpi> kpis;

  Widget _tile(BuildContext context, DunesSummaryKpi k) {
    final (fg, bg) = _toneColors(k.tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, bg, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            k.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: DunesColors.resolve(context, _inkMuted),
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              k.value,
              maxLines: 1,
              style: TextStyle(
                color: DunesColors.resolve(context, fg),
                fontSize: 16,
                fontWeight: FontWeight.w900,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (k.note.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              k.note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: DunesColors.resolve(context, _inkMuted),
                fontSize: 9.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kpis.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final shouldWrap =
            kpis.length >= 4 || (kpis.length == 3 && constraints.maxWidth < 310);
        if (!shouldWrap) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              for (final k in kpis) Expanded(child: _tile(context, k)),
            ],
          );
        }
        final tileWidth = (constraints.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final k in kpis)
              SizedBox(width: tileWidth, child: _tile(context, k)),
          ],
        );
      },
    );
  }
}

class _ModalFooter extends StatelessWidget {
  const _ModalFooter({required this.hint});

  final String hint;

  @override
  Widget build(BuildContext context) {
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFF6F4FC),
          role: DunesColorRole.surface,
        ),
        border: Border(top: BorderSide(color: line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              hint,
              style: TextStyle(
                color: DunesColors.resolve(context, _inkMuted),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(
              '关闭',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _DrilldownItemCard extends StatefulWidget {
  const _DrilldownItemCard({
    required this.item,
    this.onOpenDetail,
    this.onRemind,
    this.reminded = false,
  });

  final DunesDrilldownItem item;
  final DunesWeeklyDetailOpener? onOpenDetail;
  final DunesWeeklyRemindHandler? onRemind;
  final bool reminded;

  @override
  State<_DrilldownItemCard> createState() => _DrilldownItemCardState();
}

class _DrilldownItemCardState extends State<_DrilldownItemCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    final bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final (fg, chipBg) = _toneColors(item.statusTone);
    final canTap = widget.onOpenDetail != null && item.canOpenDetail;
    final showRemind =
        widget.onRemind != null &&
        (item.statusTone == 'red' || item.statusTone == 'gold');
    final meta = [
      if (item.department.isNotEmpty) item.department,
      if (item.owner.isNotEmpty) item.owner,
      if (item.sourceLabel.isNotEmpty) '来源：${item.sourceLabel}',
    ].join(' · ');

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(
          color: item.statusTone == 'red'
              ? DunesColors.resolve(context, _redInk).withValues(alpha: 0.3)
              : line,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: canTap
            ? () => widget.onOpenDetail!(
                context,
                taskId: item.taskId,
                proposalId: item.proposalId,
                proposalKind: item.proposalKind,
              )
            : (item.detailText.isNotEmpty
                  ? () => setState(() => _expanded = !_expanded)
                  : null),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      style: TextStyle(
                        color: DunesColors.resolve(context, _ink),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (item.value.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      item.value,
                      style: TextStyle(
                        color: DunesColors.resolve(context, _purple),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (item.status.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    _StatusChip(label: item.status, fg: fg, bg: chipBg),
                  ],
                ],
              ),
              if (item.facts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in item.facts)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFFF6F4FC),
                            role: DunesColorRole.surface,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${f.label}：',
                                style: TextStyle(
                                  color: DunesColors.resolve(
                                    context,
                                    _inkMuted,
                                  ),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              TextSpan(
                                text: f.value,
                                style: TextStyle(
                                  color: DunesColors.resolve(context, _ink),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (item.subtitle.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  item.subtitle,
                  style: TextStyle(
                    color: DunesColors.resolve(context, _inkMuted),
                    fontSize: 11.5,
                    height: 1.4,
                  ),
                ),
              ],
              if (item.detailText.isNotEmpty) ...[
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _expanded ? '收起详细拆解' : '展开详细拆解',
                          style: TextStyle(
                            color: DunesColors.resolve(context, _purple),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Icon(
                          _expanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 15,
                          color: DunesColors.resolve(context, _purple),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_expanded) ...[
                  const SizedBox(height: 5),
                  _QuoteBox(
                    label: '详细拆解与依据',
                    quote: item.detailText,
                    accentColor: _purple,
                  ),
                ],
              ],
              if (item.quote.isNotEmpty) ...[
                const SizedBox(height: 6),
                _QuoteBox(label: '原文摘录', quote: item.quote),
              ],
              if (meta.isNotEmpty || canTap || showRemind) ...[
                const SizedBox(height: 8),
                Divider(height: 1, color: line.withValues(alpha: 0.7)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        meta,
                        style: TextStyle(
                          color: DunesColors.resolve(context, _inkMuted),
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                    if (showRemind) ...[
                      widget.reminded
                          ? const _StatusChip(
                              label: '已提醒 ✓',
                              fg: _tealInk,
                              bg: _tealFill,
                            )
                          : TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: DunesColors.resolve(
                                  context,
                                  _redInk,
                                ),
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => widget.onRemind!(
                                context,
                                target: item.owner.isNotEmpty
                                    ? item.owner
                                    : (item.department.isNotEmpty
                                          ? item.department
                                          : '责任人'),
                                summary: item.title,
                              ),
                              icon: const Icon(
                                Icons.notifications_active_outlined,
                                size: 13,
                              ),
                              label: const Text(
                                '提醒一下',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                      const SizedBox(width: 4),
                    ],
                    if (canTap)
                      Text(
                        '查看原单 ›',
                        style: TextStyle(
                          color: DunesColors.resolve(context, _purple),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EvidenceInsightCard extends StatelessWidget {
  const _EvidenceInsightCard({
    required this.categoryLabel,
    required this.tone,
    required this.insight,
    this.onOpenDetail,
    this.onViewRawDepartment,
  });

  final String categoryLabel;
  final String tone;
  final DunesEvidenceInsight insight;
  final DunesWeeklyDetailOpener? onOpenDetail;
  final VoidCallback? onViewRawDepartment;

  @override
  Widget build(BuildContext context) {
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    final bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final (fg, chipBg) = _toneColors(tone);
    final canOpen =
        onOpenDetail != null &&
        ((insight.proposalId != null && insight.proposalId! > 0) ||
            (insight.taskId != null && insight.taskId! > 0));

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusChip(label: categoryLabel, fg: fg, bg: chipBg),
              if (insight.urgency == 'high') ...[
                const SizedBox(width: 6),
                const _StatusChip(label: '紧急', fg: _redInk, bg: _redFill),
              ],
              const Spacer(),
              if (insight.citationLabel.isNotEmpty)
                Flexible(
                  child: Text(
                    insight.citationLabel,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: DunesColors.resolve(context, _inkMuted),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            insight.summary,
            style: TextStyle(
              color: DunesColors.resolve(context, _ink),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              height: 1.4,
            ),
          ),
          if (insight.quote.isNotEmpty) ...[
            const SizedBox(height: 7),
            _QuoteBox(label: '周报原文依据', quote: insight.quote),
          ],
          if (canOpen || onViewRawDepartment != null) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (onViewRawDepartment != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: DunesColors.resolve(context, _purple),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: onViewRawDepartment,
                    icon: const Icon(Icons.article_outlined, size: 13),
                    label: const Text(
                      '查看该部门原文',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (canOpen)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: DunesColors.resolve(context, _purple),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => onOpenDetail!(
                      context,
                      taskId: insight.taskId,
                      proposalId: insight.proposalId,
                      proposalKind: insight.proposalKind,
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 13),
                    label: const Text(
                      '查看关联任务/提案',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RawReportCard extends StatelessWidget {
  const _RawReportCard({required this.report});

  final DunesRawDepartmentReport report;

  @override
  Widget build(BuildContext context) {
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    final bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final meta = [
      if (report.author.isNotEmpty) report.author,
      if (report.reportId > 0) '周报#${report.reportId}',
      if (report.submittedAt.isNotEmpty) report.submittedAt,
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                report.department,
                style: TextStyle(
                  color: DunesColors.resolve(context, _purple),
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  meta,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: DunesColors.resolve(context, _inkMuted),
                    fontSize: 10.5,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 14),
          if (report.summary.isNotEmpty)
            _rawBlock(context, '本周总结', report.summary),
          if (report.highlights.isNotEmpty)
            _rawBlock(context, '核心亮点', report.highlights),
          if (report.risks.isNotEmpty)
            _rawBlock(context, '风险与卡点', report.risks),
          if (report.nextPlan.isNotEmpty)
            _rawBlock(context, '下周计划', report.nextPlan),
        ],
      ),
    );
  }

  Widget _rawBlock(BuildContext context, String label, String content) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: DunesColors.resolve(context, _inkMuted),
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            SelectableText(
              content,
              style: TextStyle(
                color: DunesColors.resolve(context, _ink),
                fontSize: 12,
                height: 1.45,
              ),
            ),
          ],
        ),
      );
}

class _PlanCompareCard extends StatelessWidget {
  const _PlanCompareCard({required this.item, this.onOpenDetail});

  final DunesPlanCompareItem item;
  final DunesWeeklyDetailOpener? onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final line = DunesColors.resolve(context, _rule, role: DunesColorRole.border);
    final bg = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final (fg, chipBg) = switch (item.status) {
      DunesPlanCompareStatus.achieved => (_tealInk, _tealFill),
      DunesPlanCompareStatus.inProgress => (_blueInk, _blueFill),
      DunesPlanCompareStatus.delayed => (_goldInk, _goldFill),
      DunesPlanCompareStatus.unmentioned => (_redInk, _redFill),
    };
    final prevTag = item.previousReportId != null
        ? '上周计划原文（周报#${item.previousReportId}）'
        : '上周计划原文';
    final currTag = item.currentReportId != null
        ? '本周周报事实（周报#${item.currentReportId}）'
        : '本周周报事实';
    final canOpen =
        onOpenDetail != null &&
        ((item.proposalId != null && item.proposalId! > 0) ||
            (item.taskId != null && item.taskId! > 0));

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: item.status.isAlert
              ? DunesColors.resolve(context, _redInk).withValues(alpha: 0.35)
              : line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                item.department,
                style: TextStyle(
                  color: DunesColors.resolve(context, _ink),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (item.author.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  item.author,
                  style: TextStyle(
                    color: DunesColors.resolve(context, _inkMuted),
                    fontSize: 11,
                  ),
                ),
              ],
              const Spacer(),
              if (item.consecutiveDelayedWeeks >= 2) ...[
                _StatusChip(
                  label: '连续${item.consecutiveDelayedWeeks}周未闭环',
                  fg: _redInk,
                  bg: _redFill,
                ),
                const SizedBox(width: 6),
              ],
              _StatusChip(label: item.status.label, fg: fg, bg: chipBg),
            ],
          ),
          const SizedBox(height: 8),
          _QuoteBox(
            label: prevTag,
            quote: item.previousPlanQuote,
            accentColor: _purple,
          ),
          const SizedBox(height: 6),
          _QuoteBox(
            label: currTag,
            quote: item.currentEvidenceQuote.isNotEmpty
                ? item.currentEvidenceQuote
                : '本周周报未提及该计划项',
            accentColor: item.status.isAlert ? _redInk : _tealInk,
          ),
          if (item.systemEvidence.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.verified_outlined,
                  size: 13,
                  color: DunesColors.resolve(context, _blueInk),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '系统佐证：${item.systemEvidence}',
                    style: TextStyle(
                      color: DunesColors.resolve(context, _blueInk),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (item.comparisonReason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '判定依据：${item.comparisonReason}',
              style: TextStyle(
                color: DunesColors.resolve(context, _inkMuted),
                fontSize: 11.5,
                height: 1.35,
              ),
            ),
          ],
          if (canOpen) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: DunesColors.resolve(context, _purple),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => onOpenDetail!(
                  context,
                  taskId: item.taskId,
                  proposalId: item.proposalId,
                  proposalKind: item.proposalKind,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 13),
                label: const Text(
                  '查看关联任务/提案',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuoteBox extends StatelessWidget {
  const _QuoteBox({
    required this.label,
    required this.quote,
    this.accentColor = _purple,
  });

  final String label;
  final String quote;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final accent = DunesColors.resolve(context, accentColor);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFF6F4FC),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border(left: BorderSide(color: accent, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: accent,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            quote,
            style: TextStyle(
              color: DunesColors.resolve(context, _ink),
              fontSize: 11.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.fg, required this.bg});

  final String label;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: DunesColors.resolve(context, bg, role: DunesColorRole.surface),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: DunesColors.resolve(context, fg),
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final purple = DunesColors.resolve(context, _purple);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? purple
                : DunesColors.resolve(
                    context,
                    _purpleFill,
                    role: DunesColorRole.surface,
                  ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : purple,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.tone = 'purple',
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = _toneColors(tone);
    final resolvedFg = DunesColors.resolve(context, fg);
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? resolvedFg
              : DunesColors.resolve(context, bg, role: DunesColorRole.surface),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : resolvedFg,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Center(
      child: Text(
        text,
        style: TextStyle(
          color: DunesColors.resolve(context, _inkMuted),
          fontSize: 12,
        ),
      ),
    ),
  );
}

(Color, Color) _toneColors(String tone) => switch (tone.toLowerCase()) {
  'teal' || 'green' => (_tealInk, _tealFill),
  'blue' => (_blueInk, _blueFill),
  'gold' || 'amber' || 'orange' => (_goldInk, _goldFill),
  'red' || 'rose' => (_redInk, _redFill),
  _ => (_purple, _purpleFill),
};
