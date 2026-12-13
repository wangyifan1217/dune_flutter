import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../funding_proposal/funding_proposal_overlay.dart';
import '../proposal_intake/proposal_intake_overlay.dart';
import '../robots/robot_markdown.dart';
import '../tasks/native_task_detail_page.dart';
import 'native_weekly_report_page.dart';
import 'weekly_hybrid_section.dart';
import 'weekly_overview.dart';
import 'weekly_report_models.dart';
import 'weekly_text_report_section.dart';

bool isDualTreeWeeklyReportPayload(Map<String, dynamic>? payload) =>
    payload?['dualTreeWeeklyReport'] == true;

class _DualTreeBranchVm {
  const _DualTreeBranchVm({
    required this.techProductL1,
    required this.techCapabilityL2,
    required this.outcomes,
    required this.maxGrowth,
    required this.receivableTotal,
    required this.highlightedCount,
    required this.avgProgress,
    required this.startDate,
    required this.endDate,
    required this.dueStatus,
    required this.dueLabel,
    required this.items,
  });

  final String techProductL1;
  final String techCapabilityL2;
  final List<String> outcomes;
  final String maxGrowth;
  final double receivableTotal;
  final int highlightedCount;
  final int avgProgress;
  final String startDate;
  final String endDate;
  final String dueStatus;
  final String dueLabel;
  final List<Map<String, dynamic>> items;

  factory _DualTreeBranchVm.fromJson(Map<String, dynamic> j) =>
      _DualTreeBranchVm(
        techProductL1: '${j['techProductL1'] ?? '通用能力'}',
        techCapabilityL2: '${j['techCapabilityL2'] ?? ''}',
        outcomes: (j['outcomes'] as List? ?? const [])
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false),
        maxGrowth: '${j['maxGrowth'] ?? 'medium'}',
        receivableTotal: (j['receivableTotal'] as num?)?.toDouble() ?? 0,
        highlightedCount: (j['highlightedCount'] as num?)?.toInt() ?? 0,
        avgProgress: (j['avgProgress'] as num?)?.toInt() ?? 0,
        startDate: '${j['startDate'] ?? ''}',
        endDate: '${j['endDate'] ?? ''}',
        dueStatus: '${j['dueStatus'] ?? 'on_track'}',
        dueLabel: '${j['dueLabel'] ?? '按期'}',
        items: (j['items'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false),
      );
}

class _DualTreeGroupVm {
  const _DualTreeGroupVm({
    required this.marketSector,
    required this.marketTagL1,
    required this.channels,
    required this.receivableTotal,
    required this.avgProgress,
    required this.branches,
  });

  final String marketSector;
  final String marketTagL1;
  final List<String> channels;
  final double receivableTotal;
  final int avgProgress;
  final List<_DualTreeBranchVm> branches;

  factory _DualTreeGroupVm.fromJson(Map<String, dynamic> j) {
    final rawBranches = (j['techBranches'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => _DualTreeBranchVm.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
    final fallbackBranches = rawBranches.isNotEmpty
        ? rawBranches
        : <_DualTreeBranchVm>[
            _DualTreeBranchVm(
              techProductL1: ((j['techProducts'] as List?)?.isNotEmpty == true)
                  ? '${(j['techProducts'] as List).first}'
                  : '通用能力',
              techCapabilityL2:
                  ((j['techCapabilities'] as List?)?.isNotEmpty == true)
                  ? '${(j['techCapabilities'] as List).first}'
                  : '',
              outcomes: (j['outcomes'] as List? ?? const [])
                  .map((e) => '$e'.trim())
                  .where((e) => e.isNotEmpty)
                  .toList(growable: false),
              maxGrowth: '${j['maxGrowth'] ?? 'medium'}',
              receivableTotal: (j['receivableTotal'] as num?)?.toDouble() ?? 0,
              highlightedCount: (j['highlightedCount'] as num?)?.toInt() ?? 0,
              avgProgress: (j['avgProgress'] as num?)?.toInt() ?? 0,
              startDate: '${j['startDate'] ?? ''}',
              endDate: '${j['endDate'] ?? ''}',
              dueStatus: '${j['dueStatus'] ?? 'on_track'}',
              dueLabel: '${j['dueLabel'] ?? '按期'}',
              items: (j['items'] as List? ?? const [])
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList(growable: false),
            ),
          ];
    return _DualTreeGroupVm(
      marketSector: '${j['marketSector'] ?? '综合板块'}',
      marketTagL1: '${j['marketTagL1'] ?? '未归类'}',
      channels: (j['channels'] as List? ?? const [])
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false),
      receivableTotal: (j['receivableTotal'] as num?)?.toDouble() ?? 0,
      avgProgress: (j['avgProgress'] as num?)?.toInt() ?? 0,
      branches: fallbackBranches,
    );
  }
}

/// 高管精修版三列同屏双树周报卡片（1:1 对应 boss_im_app_dual_tree_preview.html）：
/// - 深靛紫渐变英雄顶栏 + 3 格玻璃 KPI（归集应收 / 高亮成果 / 时效健康）+ 简版/详版切换
/// - 板块筛选胶囊（全部 / 卫健 / 能源 / 研发）
/// - 真·三列同屏矩阵：左列市场标签一（跨行合并 + 3px 板块色条）→ 中列科技产品/能力（分叉连线 + 语义色标）→ 右列经营成果/成长/应收/起止时间/时效胶囊/进度条
/// - 点击任意市场节点或科技子分支，底部平滑滑出任务进度与评价 Sheet（支持点进 NativeTaskDetailView）
class DualTreeWeeklyReportCard extends StatefulWidget {
  const DualTreeWeeklyReportCard({
    super.key,
    required this.markdown,
    this.payload,
    this.session,
    this.deliveryLabel,
    this.onForward,
    this.forwardBusy = false,
  });

  const DualTreeWeeklyReportCard._reading({
    required this.markdown,
    this.payload,
    this.session,
  }) : deliveryLabel = null,
       onForward = null,
       forwardBusy = false;

  final String markdown;
  final Map<String, dynamic>? payload;
  final AuthSession? session;
  final String? deliveryLabel;
  final VoidCallback? onForward;
  final bool forwardBusy;

  @override
  State<DualTreeWeeklyReportCard> createState() =>
      _DualTreeWeeklyReportCardState();
}

class _DualTreeWeeklyReportCardState extends State<DualTreeWeeklyReportCard> {
  static const _ink = Color(0xFF141432);
  static const _ink2 = Color(0xFF4A4A68);
  static const _ink3 = Color(0xFF8585A2);
  static const _purple = Color(0xFF4324C8);
  static const _purpleSoft = Color(0xFFF2EFFD);
  static const _teal = Color(0xFF0B7A6E);
  static const _tealBg = Color(0xFFE7F7F4);
  static const _amber = Color(0xFFB96B00);
  static const _amberBg = Color(0xFFFDF4E3);
  static const _blue = Color(0xFF1D63D8);
  static const _blueBg = Color(0xFFEBF2FF);
  static const _rose = Color(0xFFC83E4D);
  static const _roseBg = Color(0xFFFDEEEF);

  bool _detailMode = false;
  String _sectorFilter = '';

  Map<String, dynamic>? get _structured {
    final raw = widget.payload?['dualTreeData'];
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  List<_DualTreeGroupVm> get _allGroups {
    final data = _structured;
    if (data == null) return const [];
    return (data['rows'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => _DualTreeGroupVm.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  String _growthLabel(String g) => switch (g) {
    'high' => '强成长',
    'low' => '底座支撑',
    _ => '中成长',
  };

  (Color, Color) _techStyle(String name) {
    if (name.contains('饕')) return (_amber, _amberBg);
    if (name.contains('知识') || name.contains('客服')) return (_blue, _blueBg);
    return (_purple, _purpleSoft);
  }

  (Color, Color) _dueStyle(String status) => switch (status) {
    'overdue' => (_rose, _roseBg),
    'due_soon' => (_amber, _amberBg),
    _ => (_teal, _tealBg),
  };

  Color _sectorSpineColor(String sector) {
    if (sector.contains('卫健')) return _teal;
    if (sector.contains('能源')) return const Color(0xFFD97706);
    return const Color(0xFF5B3DF5);
  }

  @override
  Widget build(BuildContext context) {
    final data = _structured;
    final lines = widget.markdown.trim().split('\n');
    final title = lines.isNotEmpty
        ? lines.first.replaceFirst(RegExp(r'^#\s+'), '').trim()
        : '市场+研发双树周报';
    final periodLine = lines.length > 1 && !lines[1].startsWith('#')
        ? lines[1].trim()
        : '${widget.payload?['startDate'] ?? ''} – ${widget.payload?['endDate'] ?? ''}';

    final submittedCount =
        (data?['submittedCount'] as num?)?.toInt() ??
        (widget.payload?['submittedCount'] as num?)?.toInt() ??
        0;
    final hl =
        (data?['highlighted'] as num?)?.toInt() ??
        (widget.payload?['highlighted'] as num?)?.toInt() ??
        0;
    final total =
        (data?['totalItems'] as num?)?.toInt() ??
        (widget.payload?['totalItems'] as num?)?.toInt() ??
        0;
    final overdue =
        (data?['overdueCount'] as num?)?.toInt() ??
        (widget.payload?['overdueCount'] as num?)?.toInt() ??
        0;
    final dueSoon =
        (data?['dueSoonCount'] as num?)?.toInt() ??
        (widget.payload?['dueSoonCount'] as num?)?.toInt() ??
        0;
    final onTrackPct =
        (data?['onTrackPct'] as num?)?.toInt() ??
        (widget.payload?['onTrackPct'] as num?)?.toInt() ??
        100;

    final allGroups = _allGroups;
    final sectors = <String>{for (final g in allGroups) g.marketSector};
    final visibleGroups = _sectorFilter.isEmpty
        ? allGroups
        : allGroups
              .where((g) => g.marketSector.contains(_sectorFilter))
              .toList(growable: false);

    final rawHybrid = widget.payload?['hybridSummary'];
    final WeeklyHybridReportModel? hybrid = rawHybrid is Map
        ? WeeklyHybridReportModel.fromJson(
            Map<String, dynamic>.from(rawHybrid),
          )
        : null;
    final textReports = parseWeeklyTextReportsFromPayload(widget.payload);
    final textSectors = textReports
        .map((r) => r.sector.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList(growable: false);
    final isTextOnly = total == 0 && textReports.isNotEmpty;
    final border = DunesColors.resolve(
      context,
      const Color(0xFFE4E0F4),
      role: DunesColorRole.border,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.deliveryLabel case final time? when time.isNotEmpty)
          Center(
            child: Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3.5),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  const Color(0xFFEAE5FA),
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                time,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, _ink2),
                ),
              ),
            ),
          ),
        Material(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Deep-Indigo Hero Header + Embedded Glass KPIs
              Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF1E134F),
                      Color(0xFF341D96),
                      Color(0xFF5437D6),
                    ],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title.isEmpty ? '市场+研发双树周报' : title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (periodLine.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    periodLine,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.75),
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _verPill('简版', !_detailMode, () {
                                setState(() => _detailMode = false);
                              }),
                              _verPill('详版', _detailMode, () {
                                setState(() => _detailMode = true);
                              }),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _heroKpi(
                            '已交周报',
                            '${submittedCount > 0 ? submittedCount : textReports.length} 份',
                            isTextOnly
                                ? '含 ${textReports.length} 份文字周报'
                                : '共 $total 项推进',
                            const Color(0xFF9CF2DF),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: isTextOnly
                              ? _heroKpi(
                                  '覆盖板块',
                                  '${textSectors.isEmpty ? 1 : textSectors.length} 个',
                                  textSectors.isEmpty
                                      ? '综合板块'
                                      : textSectors.take(2).join(' · '),
                                  const Color(0xFFFFD98A),
                                )
                              : _heroKpi(
                                  '高亮 / 成果',
                                  '$hl / $total',
                                  '★ 重点突破',
                                  const Color(0xFFFFD98A),
                                ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: isTextOnly
                              ? _heroKpi(
                                  '汇报形态',
                                  '文字周报',
                                  '支持全文展开阅读',
                                  const Color(0xFF9CF2DF),
                                )
                              : _heroKpi(
                                  '时效健康',
                                  '$onTrackPct%',
                                  overdue > 0 || dueSoon > 0
                                      ? '$overdue逾期 · $dueSoon临期'
                                      : '全部按期',
                                  overdue > 0
                                      ? const Color(0xFFFFB4BC)
                                      : const Color(0xFF9CF2DF),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // 2. Sector Filter Bar (when multiple sectors exist)
              if (sectors.length > 1)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFFFCFBFF),
                      role: DunesColorRole.surface,
                    ),
                    border: Border(bottom: BorderSide(color: border)),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _sectorChip('全部板块', _sectorFilter.isEmpty, () {
                          setState(() => _sectorFilter = '');
                        }),
                        for (final s in sectors)
                          Padding(
                            padding: const EdgeInsets.only(left: 5),
                            child: _sectorChip(s, _sectorFilter == s, () {
                              setState(() => _sectorFilter = s);
                            }),
                          ),
                      ],
                    ),
                  ),
                ),

              // 3. 优先只看 AI 混合汇总；原始文字周报默认折叠；无 AI 汇总时兜底展示原双树明细
              if (hybrid != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: WeeklyHybridSection(report: hybrid, readOnly: true),
                ),
                if (textReports.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: _CollapsibleRawTextReports(reports: textReports),
                  ),
              ] else if (visibleGroups.isNotEmpty)
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 560) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var gi = 0; gi < visibleGroups.length; gi++) ...[
                            if (gi > 0) Divider(height: 1, color: border),
                            _buildMobileGroupCard(
                              context,
                              visibleGroups[gi],
                              border,
                            ),
                          ],
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFFF7F5FD),
                            role: DunesColorRole.surface,
                          ),
                          child: Row(
                            children: [
                              _hdrCell('市场标签一', flex: 22),
                              _hdrCell('科技产品', flex: 24, leftBorder: border),
                              _hdrCell(
                                '经营成果 · 成长 · 时效',
                                flex: 54,
                                leftBorder: border,
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: border),
                        for (var gi = 0; gi < visibleGroups.length; gi++) ...[
                          if (gi > 0) Divider(height: 1, color: border),
                          _buildMarketGroupRow(
                            context,
                            visibleGroups[gi],
                            border,
                          ),
                        ],
                      ],
                    );
                  },
                )
              else if (textReports.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: WeeklyTextReportDeck(reports: textReports),
                )
              else
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: RobotMarkdown(markdown: widget.markdown),
                ),

              if (hybrid == null &&
                  visibleGroups.isNotEmpty &&
                  textReports.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  child: _CollapsibleRawTextReports(reports: textReports),
                ),

              if (widget.onForward != null)
                Container(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: border)),
                  ),
                  child: TextButton.icon(
                    onPressed: widget.forwardBusy ? null : widget.onForward,
                    icon: const Icon(
                      Icons.reply_rounded,
                      size: 18,
                      textDirection: TextDirection.rtl,
                    ),
                    label: const Text('转发讨论'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _verPill(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? const Color(0xFF24126A) : Colors.white.withValues(alpha: 0.85),
          ),
        ),
      ),
    );
  }

  Widget _heroKpi(String label, String val, String note, Color noteColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            val,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: noteColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectorChip(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? _purpleSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: active ? _purple.withValues(alpha: 0.22) : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? _purple : DunesColors.resolve(context, _ink2),
          ),
        ),
      ),
    );
  }

  Widget _hdrCell(String text, {required int flex, Color? leftBorder}) {
    return Expanded(
      flex: flex,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        decoration: leftBorder == null
            ? null
            : BoxDecoration(border: Border(left: BorderSide(color: leftBorder))),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: DunesColors.resolve(context, _ink3),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileGroupCard(
    BuildContext context,
    _DualTreeGroupVm group,
    Color border,
  ) {
    final spineColor = _sectorSpineColor(group.marketSector);
    final totalTasks = group.branches.fold<int>(
      0,
      (sum, b) => sum + b.items.length,
    );
    return Container(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: spineColor, width: 3.5)),
      ),
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _openBranchSheet(
              context,
              eyebrow: '${group.marketTagL1} · 全部科技分支',
              title: '均进度 ${group.avgProgress}% · 共 $totalTasks 项任务',
              items: [for (final b in group.branches) ...b.items],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.marketTagL1,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: DunesColors.resolve(context, _ink),
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        group.channels.isEmpty
                            ? group.marketSector
                            : '${group.marketSector} · ${group.channels.join(' · ')}',
                        style: TextStyle(
                          fontSize: 11,
                          color: DunesColors.resolve(context, _ink3),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _purpleSoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '均进度 ${group.avgProgress}%',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _purple,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (var bi = 0; bi < group.branches.length; bi++) ...[
            if (bi > 0) const SizedBox(height: 8),
            _buildMobileBranchTile(context, group, group.branches[bi], border),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileBranchTile(
    BuildContext context,
    _DualTreeGroupVm group,
    _DualTreeBranchVm b,
    Color border,
  ) {
    final (tInk, tBg) = _techStyle(b.techProductL1);
    final (dInk, dBg) = _dueStyle(b.dueStatus);
    final progColor = b.avgProgress >= 95 ? _teal : _purple;
    final outcomeText = b.outcomes.isEmpty
        ? '推进 ${b.items.length} 项（均进度 ${b.avgProgress}%）'
        : (_detailMode ? b.outcomes.join('；') : b.outcomes.first);

    return Material(
      color: b.highlightedCount > 0
          ? DunesColors.resolve(
              context,
              const Color(0xFFFFFCF3),
              role: DunesColorRole.surface,
            )
          : DunesColors.resolve(
              context,
              const Color(0xFFF9F8FD),
              role: DunesColorRole.surface,
            ),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _openBranchSheet(
          context,
          eyebrow: '${group.marketTagL1} ⇄ ${b.techProductL1}'
              '${b.techCapabilityL2.isNotEmpty ? '（${b.techCapabilityL2}）' : ''}',
          title: '进度 ${b.avgProgress}% · ${b.items.length} 项任务',
          items: b.items,
        ),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        tBg,
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      b.techProductL1,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tInk,
                      ),
                    ),
                  ),
                  if (b.techCapabilityL2.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        b.techCapabilityL2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, _ink2),
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  if (b.dueLabel.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          dBg,
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        b.dueLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: dInk,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                outcomeText,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: DunesColors.resolve(context, _ink),
                ),
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (b.avgProgress.clamp(0, 100)) / 100.0,
                        minHeight: 5,
                        backgroundColor: border,
                        valueColor: AlwaysStoppedAnimation<Color>(progColor),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${b.avgProgress}% · ${b.items.length}项',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: progColor,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMarketGroupRow(
    BuildContext context,
    _DualTreeGroupVm group,
    Color border,
  ) {
    final spineColor = _sectorSpineColor(group.marketSector);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Col 1: Merged Market Node
          Expanded(
            flex: 22,
            child: InkWell(
              onTap: () => _openBranchSheet(
                context,
                eyebrow: '${group.marketTagL1} · 全部科技分支',
                title:
                    '均进度 ${group.avgProgress}% · 共 ${group.branches.fold<int>(0, (s, b) => s + b.items.length)} 项任务',
                items: [for (final b in group.branches) ...b.items],
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFFCFBFF),
                    role: DunesColorRole.surface,
                  ),
                  border: Border(
                    left: BorderSide(color: spineColor, width: 3),
                    right: BorderSide(color: border),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 9),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.marketTagL1,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: DunesColors.resolve(context, _ink),
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      group.marketSector,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: DunesColors.resolve(context, _ink3),
                      ),
                    ),
                    if (group.channels.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        group.channels.join(' · '),
                        style: TextStyle(
                          fontSize: 10,
                          color: DunesColors.resolve(context, _ink3),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          // Col 2 + Col 3 stacked per Tech branch
          Expanded(
            flex: 78,
            child: Column(
              children: [
                for (var bi = 0; bi < group.branches.length; bi++) ...[
                  if (bi > 0) Divider(height: 1, color: border),
                  _buildTechBranchRow(context, group, group.branches[bi], border),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTechBranchRow(
    BuildContext context,
    _DualTreeGroupVm group,
    _DualTreeBranchVm b,
    Color border,
  ) {
    final (tInk, tBg) = _techStyle(b.techProductL1);
    final (dInk, dBg) = _dueStyle(b.dueStatus);
    final progColor = b.avgProgress >= 95 ? _teal : _purple;
    final hasHl = b.highlightedCount > 0;
    final outcomeText = b.outcomes.isEmpty
        ? '推进 ${b.items.length} 项（均进度 ${b.avgProgress}%）'
        : (_detailMode ? b.outcomes.join('；') : b.outcomes.first);

    return InkWell(
      onTap: () => _openBranchSheet(
        context,
        eyebrow: '${group.marketTagL1} ⇄ ${b.techProductL1}'
            '${b.techCapabilityL2.isNotEmpty ? '（${b.techCapabilityL2}）' : ''}',
        title: '进度 ${b.avgProgress}% · ${b.items.length} 项任务',
        items: b.items,
      ),
      child: Container(
        color: hasHl
            ? DunesColors.resolve(
                context,
                const Color(0xFFFFFCF3),
                role: DunesColorRole.surface,
              )
            : null,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Col 2: Tech Product & Capability with branch tick
              Expanded(
                flex: 24,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(right: BorderSide(color: border)),
                  ),
                  padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: DunesColors.resolve(
                            context,
                            tBg,
                            role: DunesColorRole.surface,
                          ),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          b.techProductL1,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tInk,
                          ),
                        ),
                      ),
                      if (b.techCapabilityL2.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          b.techCapabilityL2,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: DunesColors.resolve(context, _ink2),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // Col 3: Outcome + Growth + Receivable + Start-End Time + Progress
              Expanded(
                flex: 54,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            if (hasHl)
                              const TextSpan(
                                text: '★ ',
                                style: TextStyle(
                                  color: Color(0xFFD97706),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            TextSpan(text: outcomeText),
                          ],
                        ),
                        maxLines: _detailMode ? 4 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, _ink),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            _growthLabel(b.maxGrowth),
                            style: TextStyle(
                              fontSize: 9.5,
                              color: DunesColors.resolve(context, _ink3),
                            ),
                          ),
                        ],
                      ),
                      if (b.startDate.isNotEmpty || b.endDate.isNotEmpty || b.dueLabel.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (b.startDate.isNotEmpty || b.endDate.isNotEmpty)
                              Text(
                                '⏱ ${b.startDate.isEmpty ? '?' : b.startDate}–${b.endDate.isEmpty ? '?' : b.endDate}',
                                style: TextStyle(
                                  fontSize: 9,
                                  color: DunesColors.resolve(context, _ink3),
                                ),
                              ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: DunesColors.resolve(
                                  context,
                                  dBg,
                                  role: DunesColorRole.surface,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                b.dueLabel,
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  color: dInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: (b.avgProgress.clamp(0, 100)) / 100.0,
                                minHeight: 3.5,
                                backgroundColor: const Color(0xFFECEAF6),
                                valueColor: AlwaysStoppedAnimation<Color>(progColor),
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${b.avgProgress}%',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: progColor,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 14,
                            color: _purple.withValues(alpha: 0.55),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openBranchSheet(
    BuildContext context, {
    required String eyebrow,
    required String title,
    required List<Map<String, dynamic>> items,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.68,
        minChildSize: 0.42,
        maxChildSize: 0.92,
        expand: false,
        builder: (ctx, scrollCtrl) => Container(
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              ctx,
              const Color(0xFFFCFBFE),
              role: DunesColorRole.surface,
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFD4D0E6),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 10, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            eyebrow,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _purple,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: DunesColors.resolve(ctx, _ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, size: 19),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          '暂无关联任务明细',
                          style: TextStyle(
                            color: DunesColors.resolve(ctx, _ink3),
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 9),
                        itemBuilder: (ctx, i) {
                          final it = items[i];
                          final taskId = (it['taskId'] as num?)?.toInt() ?? 0;
                          final proposalId =
                              (it['proposalId'] as num?)?.toInt() ?? 0;
                          final proposalKind =
                              '${it['proposalKind'] ?? ''}'.trim();
                          final pct = (it['selfEvalProgress'] as num?)?.toInt() ?? 0;
                          final st = '${it['startDate'] ?? ''}';
                          final ed = '${it['endDate'] ?? ''}';
                          final dueStatus = '${it['dueStatus'] ?? 'on_track'}';
                          final dueLabel = '${it['dueLabel'] ?? '按期'}';
                          final (dInk, dBg) = _dueStyle(dueStatus);
                          final progColor = pct >= 100 ? _teal : _purple;
                          final outcome = '${it['businessOutcome'] ?? ''}'.trim();
                          final evalLevel =
                              '${it['latestEvalLevel'] ?? ''}'.trim();
                          final evalComment =
                              '${it['latestEvalComment'] ?? ''}'.trim();
                          final reviewComment =
                              '${it['reviewComment'] ?? ''}'.trim();
                          final reportStatus =
                              '${it['reportStatus'] ?? ''}'.trim();
                          final canOpenTask =
                              taskId > 0 && widget.session != null;
                          final canOpenProposal =
                              proposalId > 0 && widget.session != null;
                          return Material(
                            color: DunesColors.resolve(
                              ctx,
                              Colors.white,
                              role: DunesColorRole.surface,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: canOpenTask
                                  ? () => _openTaskDetail(ctx, taskId)
                                  : (canOpenProposal
                                        ? () => _openProposalDetail(
                                            ctx,
                                            proposalId,
                                            proposalKind: proposalKind,
                                          )
                                        : null),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFFE4E0F4),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (reportStatus == 'submitted') ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFCF3E2),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              '待复核',
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFFDE8800),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        Expanded(
                                          child: Text(
                                            '${it['taskTitle'] ?? '未命名任务'}',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: DunesColors.resolve(ctx, _ink),
                                            ),
                                          ),
                                        ),
                                        if (canOpenProposal)
                                          GestureDetector(
                                            onTap: () => _openProposalDetail(
                                              ctx,
                                              proposalId,
                                              proposalKind: proposalKind,
                                            ),
                                            child: const Padding(
                                              padding: EdgeInsets.only(right: 8),
                                              child: Text(
                                                '查看提案 ›',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: _teal,
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (canOpenTask)
                                          const Text(
                                            '进度与评价 ›',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: _purple,
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (outcome.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        outcome,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: DunesColors.resolve(ctx, _ink2),
                                        ),
                                      ),
                                    ],
                                    if (evalComment.isNotEmpty ||
                                        reviewComment.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF3F0FA),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (evalComment.isNotEmpty)
                                              Text(
                                                evalLevel.isNotEmpty
                                                    ? '任务评价（$evalLevel）：$evalComment'
                                                    : '任务评论：$evalComment',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: DunesColors.resolve(
                                                    ctx,
                                                    _ink2,
                                                  ),
                                                ),
                                              ),
                                            if (reviewComment.isNotEmpty)
                                              Text(
                                                '复核评语：$reviewComment',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: DunesColors.resolve(
                                                    ctx,
                                                    _ink2,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 7),
                                    Row(
                                      children: [
                                        if (st.isNotEmpty || ed.isNotEmpty)
                                          Text(
                                            '周期：$st → $ed',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: DunesColors.resolve(ctx, _ink3),
                                            ),
                                          ),
                                        const Spacer(),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: dBg,
                                            borderRadius: BorderRadius.circular(5),
                                          ),
                                          child: Text(
                                            dueLabel,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: dInk,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 7),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(99),
                                            child: LinearProgressIndicator(
                                              value: pct.clamp(0, 100) / 100.0,
                                              minHeight: 5,
                                              backgroundColor: const Color(0xFFECEAF6),
                                              valueColor: AlwaysStoppedAnimation<Color>(
                                                progColor,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '$pct%',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: progColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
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
  }

  Future<void> _openProposalDetail(
    BuildContext ctx,
    int proposalId, {
    String proposalKind = '',
  }) async {
    final s = widget.session;
    if (s == null || proposalId <= 0) return;
    if (proposalKind.trim().toLowerCase() == 'funding') {
      await showFundingProposalOverlay(
        context: ctx,
        session: s,
        proposalId: proposalId,
      );
      return;
    }
    await showProposalIntakeOverlay(
      context: ctx,
      session: s,
      proposalId: proposalId,
    );
  }

  Future<void> _openTaskDetail(BuildContext ctx, int taskId) async {
    final s = widget.session;
    if (s == null || taskId <= 0) return;
    if (isDesktopCommOnly) {
      await showDialog<void>(
        context: ctx,
        builder: (dCtx) {
          final size = MediaQuery.sizeOf(dCtx);
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 36, vertical: 24),
            backgroundColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 880,
                maxHeight: size.height * 0.9,
              ),
              child: Material(
                color: DunesColors.resolve(
                  dCtx,
                  DunesColors.bgApp,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: NativeTaskDetailView(
                  session: s,
                  taskId: taskId,
                  onBack: () => Navigator.of(dCtx).pop(),
                ),
              ),
            ),
          );
        },
      );
    } else {
      await Navigator.of(ctx).push(
        MaterialPageRoute<void>(
          builder: (pCtx) => Scaffold(
            body: SafeArea(
              child: NativeTaskDetailView(
                session: s,
                taskId: taskId,
                onBack: () => Navigator.of(pCtx).pop(),
              ),
            ),
          ),
        ),
      );
    }
  }
}

class DualTreeWeeklyReportShareTile extends StatelessWidget {
  const DualTreeWeeklyReportShareTile({
    super.key,
    required this.markdown,
    this.payload,
    this.session,
    this.onForward,
  });

  final String markdown;
  final Map<String, dynamic>? payload;
  final AuthSession? session;
  final VoidCallback? onForward;

  void _openDrilldown(BuildContext context) {
    final s = session;
    if (s == null) return;
    final periodType = '${payload?['periodType'] ?? 'week'}';
    final startRaw = '${payload?['startDate'] ?? ''}';
    final sector = '${payload?['sector'] ?? ''}';
    final initialDate = DateTime.tryParse(startRaw);
    Navigator.of(context, rootNavigator: true).push(
      CupertinoPageRoute<void>(
        builder: (ctx) => NativeWeeklyReportPage(
          session: s,
          initialTab: 1,
          initialPeriodType: periodType.isEmpty ? 'week' : periodType,
          initialDate: initialDate,
          initialDualView: 'detail',
          initialSector: sector,
          onBack: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = markdown.trim().split('\n');
    final heading = lines.first.replaceFirst(RegExp(r'^#+\s*'), '').trim();
    final hl = (payload?['highlighted'] as num?)?.toInt() ?? 0;
    final overdue = (payload?['overdueCount'] as num?)?.toInt() ?? 0;
    final textReports = parseWeeklyTextReportsFromPayload(payload);
    final textPreview = textReports
        .expand((r) => r.sections.values)
        .map((v) => v.trim().replaceAll(RegExp(r'\s+'), ' '))
        .firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final rawHybrid = payload?['hybridSummary'];
    final WeeklyHybridReportModel? hybrid = rawHybrid is Map
        ? WeeklyHybridReportModel.fromJson(Map<String, dynamic>.from(rawHybrid))
        : null;

    final kind = switch (hybrid?.period.periodType ?? payload?['periodType']) {
      'month' => '月报',
      'quarter' => '季报',
      _ => '周报',
    };
    final scope = (hybrid?.sector ?? payload?['sector']?.toString() ?? '')
        .trim();
    final title = hybrid == null && heading.isNotEmpty ? heading : '双树$kind';
    final range = hybrid?.period;
    final date =
        range != null && range.startDate.isNotEmpty && range.endDate.isNotEmpty
        ? '${range.startDate} 至 ${range.endDate}'
        : range != null && range.label.isNotEmpty
        ? range.label
        : lines.length > 1 && !lines[1].startsWith('#')
        ? lines[1].trim()
        : '';
    final period = [date, scope].where((v) => v.isNotEmpty).join(' · ');
    final summary = hybrid?.overview.summaryText.trim() ?? '';
    final preview = summary.isNotEmpty
        ? weeklyOverviewPreview(summary)
        : textPreview;
    final groups = hybrid == null ? null : departmentProjects(hybrid);
    final stats = [
      if (hybrid == null) ...[
        if (textReports.isNotEmpty) '文字周报 ${textReports.length} 份',
        if (hl > 0) '重点 $hl 项',
        if (overdue > 0) '逾期 $overdue 项',
      ],
    ];
    final accent = DunesColors.resolve(context, const Color(0xFF5139B8));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalProjects = groups == null
        ? 0
        : groups.values.fold<int>(0, (sum, list) => sum + list.length);
    final cardSurface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final cardBorder = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFE3DDF2);
    final softTint = isDark
        ? const Color(0xFF5941C5).withValues(alpha: 0.16)
        : const Color(0xFFF6F3FC);
    final subtleInk = isDark
        ? Colors.white.withValues(alpha: 0.65)
        : const Color(0xFF6B6580);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 348),
      child: Material(
        color: cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: cardBorder, width: 0.9),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => _DualTreeWeeklyReportDetailPage(
                title: title,
                period: period,
                markdown: markdown,
                payload: payload,
                hybrid: hybrid,
                groups: groups,
                textReports: textReports,
                session: session,
                onForward: onForward,
                onOpenDrilldown: _openDrilldown,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Ink(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? [
                            const Color(0xFF5941C5).withValues(alpha: 0.28),
                            const Color(0xFF5941C5).withValues(alpha: 0.08),
                          ]
                        : [
                            const Color(0xFFEDE8FC),
                            const Color(0xFFF7F4FE),
                          ],
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF6B50E0), Color(0xFF4B32B8)],
                        ),
                        borderRadius: BorderRadius.circular(11),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF5941C5)
                                .withValues(alpha: isDark ? 0.35 : 0.24),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.insert_chart_outlined_rounded,
                        size: 21,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                              if (totalProjects > 0) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cardSurface.withValues(
                                      alpha: isDark ? 0.22 : 0.85,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: accent.withValues(alpha: 0.18),
                                      width: 0.7,
                                    ),
                                  ),
                                  child: Text(
                                    '$totalProjects 项',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (period.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              period,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: subtleInk,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (preview.isNotEmpty ||
                  stats.isNotEmpty ||
                  groups?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (preview.isNotEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                          decoration: BoxDecoration(
                            color: softTint,
                            borderRadius: BorderRadius.circular(10),
                            border: Border(
                              left: BorderSide(
                                color: accent.withValues(alpha: 0.55),
                                width: 2.5,
                              ),
                            ),
                          ),
                          child: Text(
                            preview,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.88)
                                  : const Color(0xFF2D293E),
                            ),
                          ),
                        ),
                      if (groups != null && groups.isNotEmpty) ...[
                        if (preview.isNotEmpty) const SizedBox(height: 10),
                        for (final (idx, group) in groups.entries.indexed)
                          Padding(
                            padding: EdgeInsets.only(top: idx == 0 ? 0 : 6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.04)
                                    : const Color(0xFFFAF9FD),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: cardBorder.withValues(alpha: 0.7),
                                  width: 0.7,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.apartment_rounded,
                                    size: 15,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      group.key,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.8,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(
                                        alpha: isDark ? 0.22 : 0.10,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '${group.value.length} 项',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                      if (stats.isNotEmpty) ...[
                        if (preview.isNotEmpty) const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final stat in stats)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(
                                    alpha: isDark ? 0.20 : 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  stat,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: accent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              Divider(height: 1, color: cardBorder),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Text(
                      '查看详情',
                      style: TextStyle(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: accent,
                    ),
                    const Spacer(),
                    if (onForward != null)
                      Tooltip(
                        message: '转发',
                        child: Material(
                          color: softTint,
                          borderRadius: BorderRadius.circular(999),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: onForward,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.shortcut_rounded,
                                    size: 14,
                                    color: accent,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    '转发',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 双树周报详情页：
/// - 顶部吸顶部门导航条（App 端可横向滚动，点哪个自动展开并跳到哪个）；
/// - 所有部门默认收起，缩短首屏高度、快速定位目标板块；
/// - 底部固定轻操作栏（含 SafeArea 适配），随时一键跳转任务与评价。
class _DualTreeWeeklyReportDetailPage extends StatefulWidget {
  const _DualTreeWeeklyReportDetailPage({
    required this.title,
    required this.period,
    required this.markdown,
    required this.payload,
    required this.hybrid,
    required this.groups,
    required this.textReports,
    required this.session,
    required this.onForward,
    required this.onOpenDrilldown,
  });

  final String title;
  final String period;
  final String markdown;
  final Map<String, dynamic>? payload;
  final WeeklyHybridReportModel? hybrid;
  final Map<String, List<WeeklyHybridProjectModel>>? groups;
  final List<WeeklyTextReportModel> textReports;
  final AuthSession? session;
  final VoidCallback? onForward;
  final void Function(BuildContext context) onOpenDrilldown;

  @override
  State<_DualTreeWeeklyReportDetailPage> createState() =>
      _DualTreeWeeklyReportDetailPageState();
}

class _DualTreeWeeklyReportDetailPageState
    extends State<_DualTreeWeeklyReportDetailPage> {
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey<WeeklyHybridSectionState> _hybridKey =
      GlobalKey<WeeklyHybridSectionState>();
  final GlobalKey _rawReportsKey = GlobalKey();
  String _activeNav = 'overview';

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    setState(() => _activeNav = 'overview');
    if (!_scrollCtrl.hasClients) return;
    _scrollCtrl.animateTo(
      0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  void _jumpToDepartment(String area) {
    setState(() => _activeNav = area);
    _hybridKey.currentState?.jumpToDepartment(area);
  }

  void _jumpToRawReports() {
    setState(() => _activeNav = 'raw');
    final target = _rawReportsKey.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: 0.04,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    }
  }

  String _shortDeptLabel(String full) {
    final parts = full.split(RegExp(r'\s*[·・/]\s*'));
    if (parts.length >= 2 && parts.last.trim().isNotEmpty) {
      return parts.last.trim();
    }
    return full.trim();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = DunesColors.resolve(context, const Color(0xFF5139B8));
    final detailBg = isDark ? const Color(0xFF12101A) : const Color(0xFFF5F3FA);
    final cardSurface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final cardBorder = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFE3DDF2);
    final softTint = isDark
        ? const Color(0xFF5941C5).withValues(alpha: 0.16)
        : const Color(0xFFF6F3FC);
    final subtleInk = isDark
        ? Colors.white.withValues(alpha: 0.65)
        : const Color(0xFF6B6580);

    final groups = widget.groups;
    final hasDeptNav =
        widget.hybrid != null && groups != null && groups.isNotEmpty;
    final totalProjects = groups == null
        ? 0
        : groups.values.fold<int>(0, (sum, list) => sum + list.length);
    final isWide = MediaQuery.sizeOf(context).width >= 600;

    return Scaffold(
      backgroundColor: detailBg,
      appBar: AppBar(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: cardBorder),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
            if (widget.period.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                widget.period,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: subtleInk,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
        centerTitle: false,
        actions: [
          if (widget.onForward != null)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: TextButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onForward?.call();
                },
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  backgroundColor: softTint,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: const Icon(Icons.shortcut_rounded, size: 17),
                label: const Text(
                  '转发',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
        leading: IconButton(
          tooltip: '关闭周报',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded, size: 22),
        ),
      ),
      body: Column(
        children: [
          if (hasDeptNav)
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: cardSurface,
                border: Border(
                  bottom: BorderSide(color: cardBorder, width: 0.8),
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(
                      horizontal: isWide ? 16 : 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        _DetailNavChip(
                          label: '概览',
                          selected: _activeNav == 'overview',
                          accent: accent,
                          isDark: isDark,
                          onTap: _scrollToTop,
                        ),
                        for (final entry in groups.entries) ...[
                          const SizedBox(width: 8),
                          _DetailNavChip(
                            label: _shortDeptLabel(entry.key),
                            count: entry.value.length,
                            selected: _activeNav == entry.key,
                            accent: accent,
                            isDark: isDark,
                            onTap: () => _jumpToDepartment(entry.key),
                          ),
                        ],
                        if (widget.textReports.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          _DetailNavChip(
                            label: '原始周报',
                            count: widget.textReports.length,
                            selected: _activeNav == 'raw',
                            accent: accent,
                            isDark: isDark,
                            onTap: _jumpToRawReports,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              padding: EdgeInsets.fromLTRB(
                isWide ? 16 : 12,
                12,
                isWide ? 16 : 12,
                widget.session != null ? 20 : 28,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 780),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.hybrid != null) ...[
                        WeeklyHybridSection(
                          key: _hybridKey,
                          report: widget.hybrid!,
                          readOnly: true,
                          initiallyCollapseDepartments: true,
                        ),
                        if (widget.textReports.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          KeyedSubtree(
                            key: _rawReportsKey,
                            child: _CollapsibleRawTextReports(
                              reports: widget.textReports,
                            ),
                          ),
                        ],
                      ] else
                        DualTreeWeeklyReportCard._reading(
                          markdown: widget.markdown,
                          payload: widget.payload,
                          session: widget.session,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: widget.session == null
          ? null
          : Container(
              decoration: BoxDecoration(
                color: cardSurface,
                border: Border(
                  top: BorderSide(color: cardBorder, width: 0.8),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 780),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        isWide ? 16 : 12,
                        10,
                        isWide ? 16 : 12,
                        10,
                      ),
                      child: Row(
                        children: [
                          if (hasDeptNav) ...[
                            Expanded(
                              child: Text(
                                '${groups.length} 个部门 · $totalProjects 项',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: subtleInk,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                          ] else
                            const Spacer(),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF472EB3),
                              foregroundColor: Colors.white,
                              minimumSize: Size(isWide ? 180 : 148, 42),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => widget.onOpenDrilldown(context),
                            icon: const Icon(
                              Icons.analytics_outlined,
                              size: 17,
                            ),
                            label: Text(
                              isWide ? '查看全部任务与评价' : '任务与评价',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _DetailNavChip extends StatelessWidget {
  const _DetailNavChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.isDark,
    required this.onTap,
    this.count,
  });

  final String label;
  final int? count;
  final bool selected;
  final Color accent;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? accent
        : (isDark
              ? Colors.white.withValues(alpha: 0.06)
              : const Color(0xFFF5F2FC));
    final fg = selected
        ? Colors.white
        : (isDark ? Colors.white.withValues(alpha: 0.85) : const Color(0xFF332C4D));
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: fg,
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5.5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.24)
                        : accent.withValues(alpha: isDark ? 0.24 : 0.11),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : accent,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 默认折叠的原始文字周报收纳区：IM 汇报详情优先呈现 AI 汇总，按需一键展开核对全文。
class _CollapsibleRawTextReports extends StatefulWidget {
  const _CollapsibleRawTextReports({required this.reports});

  final List<WeeklyTextReportModel> reports;

  @override
  State<_CollapsibleRawTextReports> createState() =>
      _CollapsibleRawTextReportsState();
}

class _CollapsibleRawTextReportsState
    extends State<_CollapsibleRawTextReports> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF1B1926) : Colors.white;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE6E1F4);
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.60)
        : const Color(0xFF6B6680);

    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 0.85),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: DunesColors.brandPurple.withValues(
                        alpha: isDark ? 0.22 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.description_outlined,
                      size: 15,
                      color: DunesColors.brandPurple,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '原始文字周报（${widget.reports.length} 份）',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        Text(
                          _expanded ? '点击收起成员原始填报全文' : '默认折叠 · 点击展开核对各成员原话',
                          style: TextStyle(fontSize: 11, color: sub),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: sub,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(height: 1, color: border),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: WeeklyTextReportDeck(
                reports: widget.reports,
                initiallyExpandFirst: false,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
