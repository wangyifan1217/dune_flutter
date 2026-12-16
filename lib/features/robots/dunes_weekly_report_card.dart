import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'dunes_weekly_report_dialogs.dart';
import 'dunes_weekly_report_models.dart';
import 'robot_markdown.dart';
import 'robot_models.dart';

typedef _Kpi = ({
  String label,
  String value,
  String note,
  Color ink,
  Color fill,
  IconData? icon,
});
typedef _ChartRow = ({String label, double value, String detail});

class DunesWeeklyReportCard extends StatelessWidget {
  const DunesWeeklyReportCard({
    super.key,
    required this.markdown,
    this.payload,
    this.onOpenDetail,
    this.onRemind,
    this.onForward,
    this.forwardBusy = false,
    this.deliveryLabel,
    this.scheduledDelivery = false,
  }) : _readingMode = false;

  const DunesWeeklyReportCard._reading({
    required this.markdown,
    this.payload,
    this.onOpenDetail,
  }) : _readingMode = true,
       onRemind = null,
       onForward = null,
       forwardBusy = false,
       deliveryLabel = null,
       scheduledDelivery = false;

  final String markdown;
  final Map<String, dynamic>? payload;
  final DunesWeeklyDetailOpener? onOpenDetail;
  final DunesWeeklyRemindHandler? onRemind;
  final VoidCallback? onForward;
  final bool forwardBusy;
  final String? deliveryLabel;
  final bool scheduledDelivery;
  final bool _readingMode;

  static const _ink = Color(0xFF15153E);
  static const _purple = Color(0xFF3B10B9);
  static const _rule = Color(0xFFDED9F2);
  static const _track = Color(0xFFE3E3F2);
  static const _palette = [
    Color(0xFF00B59E),
    Color(0xFF3594FB),
    Color(0xFF6958DC),
    Color(0xFFFFB60B),
  ];
  static const _coral = Color(0xFFFF726D);
  static const _tealInk = Color(0xFF00685D);
  static const _redInk = Color(0xFFF14545);
  static const _blueInk = Color(0xFF0067DF);
  static const _goldInk = Color(0xFFDE8800);
  static const _tealFill = Color(0xFFDDF6F1);
  static const _redFill = Color(0xFFFDE7E7);
  static const _blueFill = Color(0xFFE2EEFF);
  static const _goldFill = Color(0xFFFCF3E2);
  static const _purpleFill = Color(0xFFE7E1FB);

  Color _surface(BuildContext context, Color color) =>
      DunesColors.resolve(context, color, role: DunesColorRole.surface);

  Color _line(BuildContext context) =>
      DunesColors.resolve(context, _rule, role: DunesColorRole.border);

  TextStyle _style(
    BuildContext context,
    double size, {
    Color color = _ink,
    FontWeight weight = FontWeight.w500,
  }) => TextStyle(
    color: DunesColors.resolve(context, color),
    fontSize: _readingMode && size <= 13 ? size + 2 : size,
    fontWeight: weight,
    height: 1.15,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  static final _amount = RegExp(r'^([+-]?)([0-9]+)(?:\.([0-9]+))? 万元$');
  String _money(String text, {bool positiveSign = false}) {
    final match = _amount.firstMatch(text.trim());
    if (match == null) return text;
    final numeric = double.tryParse(
      '${match.group(2)!}${match.group(3) != null ? '.${match.group(3)}' : ''}',
    );
    final sign = match.group(1)!;
    if (numeric != null && numeric >= 100000) {
      final yi = (numeric / 10000).toStringAsFixed(2).replaceFirst(
        RegExp(r'\.?0+$'),
        '',
      );
      final plus = positiveSign && sign.isEmpty && numeric > 0;
      return '${plus ? '+' : sign}$yi亿';
    }
    final whole = match.group(2)!;
    final fraction = (match.group(3) ?? '').replaceFirst(RegExp(r'0+$'), '');
    final digits = whole.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]},',
    );
    final plus =
        positiveSign &&
        sign.isEmpty &&
        (int.tryParse(whole) != 0 || fraction.isNotEmpty);
    return '${plus ? '+' : sign}$digits${fraction.isEmpty ? '' : '.$fraction'}万';
  }

  static final _heading = RegExp(r'\n\s*## ');
  static final _finance = RegExp(
    r'^流入 \*\*([^*]+)\*\*\s+流出 \*\*([^*]+)\*\*\s+净流入 \*\*([^*]+)\*\*',
  );
  static final _province = RegExp(r'^- (.+) \*\*(-?\d+(?:\.\d+)?) 万元\*\*$');
  static final _product = RegExp(
    r'^- (.+) (\d+) 笔 · \*\*(\d+(?:\.\d+)?) 万元\*\*$',
  );
  static final _operation = RegExp(r'^- (销售额|核销额|利润) \*\*([^*]+)\*\*(.*)$');
  static final _plan = RegExp(r'^- (回款|付款) \*\*([^*]+)\*\* · (-?\d+)%$');
  static final _cost = RegExp(
    r'^\|\s*([^|]+?)\s*\|\s*(\d+)\s*\|\s*(\d+(?:\.\d+)?) 万元\s*\|$',
  );

  static const _icons = {
    '灯塔资管': Icons.storage_rounded,
    '实际经营': Icons.bar_chart_rounded,
    '提案进展': Icons.description_outlined,
    '对账进展': Icons.fact_check_outlined,
    '成本审批': Icons.account_balance_wallet_outlined,
    '部门一览': Icons.groups_outlined,
    '会议纪要': Icons.calendar_today_outlined,
    '知识库': Icons.menu_book_outlined,
    '知识库（非会议纪要）': Icons.menu_book_outlined,
    '消息履约': Icons.mark_chat_unread_outlined,
    '差旅': Icons.flight_takeoff_rounded,
  };
  static final _proposalTotals = RegExp(
    r'^新建 \*\*([^*]+)\*\*\s+通过／完成 \*\*([^*]+)\*\*\s+当前审批中 \*\*([^*]+)\*\*$',
  );
  static final _annualScale = RegExp(r'^预计年化总规模 \*\*([^*]+)\*\* · (.+)$');

  @override
  Widget build(BuildContext context) {
    final executive = DunesExecutiveWeeklyReport.fromPayload(payload);
    final sections = markdown.trim().split(_heading);
    final header = sections.first.split('\n');
    final purple = DunesColors.resolve(context, _purple);
    final surface = _surface(context, const Color(0xFFFAF9FF));
    final line = _line(context);
    final allMarkdownSections = sections.skip(1).toList(growable: false);
    final nonDeptSections = allMarkdownSections
        .where((s) => s.split('\n').first.trim() != '部门一览')
        .toList(growable: false);
    final deptOverviewMarkdownSection = allMarkdownSections
        .where((s) => s.split('\n').first.trim() == '部门一览')
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (deliveryLabel case final time? when time.isNotEmpty)
          Center(
            child: Tooltip(
              message: scheduledDelivery
                  ? '北京时间每${RobotCatalog.weeklyReportSchedule} 自动投递 · 实际收到 $time'
                  : '实际收到 $time',
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _surface(context, const Color(0xFFDEDAF6)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  scheduledDelivery ? RobotCatalog.weeklyReportSchedule : time,
                  style: _style(context, 11),
                ),
              ),
            ),
          ),
        Material(
          color: surface,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: line),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 6, 10, _readingMode ? 10 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.bar_chart_rounded,
                        color: purple,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            header.first.trim().isEmpty
                                ? '沙丘经营周报'
                                : header.first.replaceFirst(
                                    RegExp(r'^#\s+'),
                                    '',
                                  ),
                            style: _style(context, 18, weight: FontWeight.w900),
                          ),
                          if (header.length > 1 ||
                              (executive != null &&
                                  (executive.periodLabel.isNotEmpty ||
                                      executive.scopeBadge.isNotEmpty)))
                            Wrap(
                              spacing: 6,
                              runSpacing: 3,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (header.length > 1)
                                  Text(
                                    _reportPeriod(
                                      header.skip(1).join(' ').trim(),
                                    ),
                                    style: _style(context, 10),
                                  )
                                else if (executive != null &&
                                    executive.periodLabel.isNotEmpty)
                                  Text(
                                    executive.periodLabel,
                                    style: _style(context, 10),
                                  ),
                                if (executive != null &&
                                    executive.scopeBadge.isNotEmpty)
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: _surface(
                                        context,
                                        executive.viewScope == 'leader'
                                            ? _blueFill
                                            : _purpleFill,
                                      ),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      child: Text(
                                        executive.scopeBadge,
                                        style: _style(
                                          context,
                                          9,
                                          color: executive.viewScope == 'leader'
                                              ? _blueInk
                                              : _purple,
                                          weight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '数据明细与口径',
                      onPressed: () => _showDetails(context),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: purple.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
                if (executive != null &&
                    executive.viewScope != 'leader' &&
                    executive.departmentRows.length > 1)
                  _BossDepartmentFilterHost(
                    filterBarBuilder: (ctx, selected, onSelect, scrollCtrl) =>
                        _bossDepartmentFilterBar(
                          ctx,
                          executive,
                          selected,
                          onSelect,
                          scrollCtrl,
                        ),
                    contentBuilder: (ctx, selected) {
                      if (selected == null) {
                        return _buildFullReportBody(
                          ctx,
                          line: line,
                          executive: executive,
                          nonDeptSections: nonDeptSections,
                          deptOverviewMarkdownSection:
                              deptOverviewMarkdownSection,
                        );
                      }
                      return _buildDepartmentFocusedBody(
                        ctx,
                        line: line,
                        executive: executive,
                        department: selected,
                      );
                    },
                  )
                else
                  _buildFullReportBody(
                    context,
                    line: line,
                    executive: executive,
                    nonDeptSections: nonDeptSections,
                    deptOverviewMarkdownSection: deptOverviewMarkdownSection,
                  ),
                if (onForward != null) ...[
                  const SizedBox(height: 10),
                  Divider(height: 1, color: line),
                  Center(
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: purple,
                        minimumSize: const Size(74, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: forwardBusy
                          ? null
                          : () {
                              if (executive != null &&
                                  executive.viewScope == 'executive') {
                                showDialog<void>(
                                  context: context,
                                  builder: (dCtx) => AlertDialog(
                                    title: const Text('确认转发高管全局版周报？'),
                                    content: const Text(
                                      '当前为高管全局版，包含公司总利润、全局资金池及各部门横向数据。确认要转发给其他会话吗？',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.of(dCtx).pop(),
                                        child: const Text('取消'),
                                      ),
                                      FilledButton(
                                        onPressed: () {
                                          Navigator.of(dCtx).pop();
                                          onForward!();
                                        },
                                        child: const Text('确认转发'),
                                      ),
                                    ],
                                  ),
                                );
                              } else {
                                onForward!();
                              }
                            },
                      icon: const Icon(
                        Icons.reply_rounded,
                        size: 20,
                        textDirection: TextDirection.rtl,
                      ),
                      label: const Text(
                        '转发',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMarkdownSectionBlock(
    BuildContext context,
    String section,
    DunesExecutiveWeeklyReport? executive,
  ) {
    final title = section.split('\n').first.trim();
    final drilldown = executive?.sectionFor(title);
    final hasDrilldown = drilldown != null && drilldown.hasDetails;
    final useInteractiveDeptTable =
        title == '部门一览' &&
        executive != null &&
        executive.departmentRows.isNotEmpty;

    final useCompactSummaryStrip =
        hasDrilldown &&
        const {'会议纪要', '知识库', '知识库（非会议纪要）', '消息履约', '差旅'}.contains(title);

    if (useCompactSummaryStrip) {
      final firstLine = section
          .split('\n')
          .skip(1)
          .map((l) => l.trim())
          .firstWhere(
            (l) => l.isNotEmpty && !l.startsWith('数据来源：'),
            orElse: () => drilldown.subtitle,
          )
          .replaceAll('**', '')
          .replaceAll('　', ' · ');
      return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showWeeklySectionDrilldownModal(
            context,
            section: drilldown,
            onOpenDetail: onOpenDetail,
            onRemind: onRemind,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Icon(
                  _icons[title] ?? Icons.insights_outlined,
                  size: 16,
                  color: DunesColors.resolve(context, _purple),
                ),
                const SizedBox(width: 7),
                Text(title, style: _style(context, 12, weight: FontWeight.w800)),
                _helpIconButton(
                  context,
                  title: title,
                  sourceLabel: drilldown.sourceLabel,
                  formulaNote: drilldown.formulaNote,
                  periodLabel: executive?.periodLabel ?? '',
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    firstLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _style(context, 10.5),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '明细',
                  style: _style(
                    context,
                    10,
                    color: _purple,
                    weight: FontWeight.w700,
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: DunesColors.resolve(context, _purple),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final header = _sectionHeader(
      context,
      icon: _icons[title] ?? Icons.insights_outlined,
      title: title,
      badge: section.startsWith('实际经营\n') && section.contains('销售额 **')
          ? '实际周度经营数据'
          : null,
      trailingHint: useInteractiveDeptTable
          ? '点部门看档案'
          : (hasDrilldown ? '明细' : null),
      onHelpTap: () => _openMethodology(
        context,
        title: title,
        sourceLabel: drilldown?.sourceLabel ?? '',
        formulaNote: drilldown?.formulaNote ?? '',
        periodLabel: executive?.periodLabel ?? '',
      ),
      onTap: hasDrilldown
          ? () => showWeeklySectionDrilldownModal(
              context,
              section: drilldown,
              onOpenDetail: onOpenDetail,
            )
          : null,
    );

    final body = useInteractiveDeptTable
        ? _interactiveDepartmentTable(context, executive)
        : _sectionBody(context, section, drilldown: drilldown);

    if (!hasDrilldown || useInteractiveDeptTable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, const SizedBox(height: 4), body],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: 4),
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showWeeklySectionDrilldownModal(
              context,
              section: drilldown,
              onOpenDetail: onOpenDetail,
            ),
            child: body,
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? badge,
    String? trailingHint,
    VoidCallback? onHelpTap,
    VoidCallback? onTap,
  }) {
    final purple = DunesColors.resolve(context, _purple);
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: purple),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _style(context, 13, weight: FontWeight.w800),
                ),
              ),
              if (onHelpTap != null)
                Tooltip(
                  message: '查看「$title」数据依据与计算口径',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onHelpTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      child: Icon(
                        Icons.help_outline_rounded,
                        size: 13.5,
                        color: purple.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (badge != null && badge.isNotEmpty) ...[
          const SizedBox(width: 6),
          DecoratedBox(
            decoration: BoxDecoration(
              color: _surface(context, _purpleFill),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                badge,
                textAlign: TextAlign.center,
                style: _style(context, 9),
              ),
            ),
          ),
        ],
        if (trailingHint != null && trailingHint.isNotEmpty) ...[
          const SizedBox(width: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                trailingHint,
                maxLines: 1,
                softWrap: false,
                style: _style(
                  context,
                  10,
                  color: _purple,
                  weight: FontWeight.w700,
                ).copyWith(height: 1.1),
              ),
              Icon(Icons.chevron_right_rounded, size: 14, color: purple),
            ],
          ),
        ],
      ],
    );
    if (onTap == null) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: row,
      ),
    );
  }

  Widget _helpIconButton(
    BuildContext context, {
    required String title,
    String sourceLabel = '',
    String formulaNote = '',
    String periodLabel = '',
  }) {
    final purple = DunesColors.resolve(context, _purple);
    return Tooltip(
      message: '查看「$title」数据依据与计算口径',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _openMethodology(
          context,
          title: title,
          sourceLabel: sourceLabel,
          formulaNote: formulaNote,
          periodLabel: periodLabel,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Icon(
            Icons.help_outline_rounded,
            size: 13,
            color: purple.withValues(alpha: 0.55),
          ),
        ),
      ),
    );
  }

  void _openMethodology(
    BuildContext context, {
    required String title,
    String sourceLabel = '',
    String formulaNote = '',
    String periodLabel = '',
  }) {
    final (defaultSource, defaultFormula) = _defaultMethodology(title);
    showSectionMethodologyDialog(
      context,
      title: title,
      sourceLabel: sourceLabel.isNotEmpty ? sourceLabel : defaultSource,
      methodology: formulaNote.isNotEmpty ? formulaNote : defaultFormula,
      periodLabel: periodLabel,
    );
  }

  static (String, String) _defaultMethodology(String title) => switch (title) {
    '灯塔资管' => (
      '灯塔资管 · 资金流水、渠道应收台账、资金计划',
      '• 资金流水覆盖天数：按统计周期内已录入银行流水的自然日计数。\n'
          '• 逾期占比 = 渠道逾期金额 ÷ 渠道应收总额。\n'
          '• 资金池变动与待追回返利摘录自运营中心本周填报周报。',
    ),
    '实际经营' => (
      '灯塔 · 经营账本',
      '• 销售额、核销额、利润取自灯塔经营账本自然周实际发生额。\n'
          '• 周环比 = (本周实际 − 上周实际) ÷ 上周实际。\n'
          '• 核销率 = 核销额 ÷ 销售额；利润率 = 利润 ÷ 销售额。',
    ),
    '提案进展' => (
      '提案审批系统、提案时效监控、合同归集',
      '• 新建/通过/在审笔数按本周提案创建与审批完成时间归集。\n'
          '• 销售提案年化规模按已完成提案的预计年化金额汇总，超 10 亿自动按「亿」展示。\n'
          '• 超时提案取自当前停留在复核节点且超过规定时限的在审单。',
    ),
    '成本审批' => (
      '费用审批与成本归集台账（按审批通过时间）',
      '• 仅统计本周期内已审批通过的费用单，按项目、业务、税务、经营四类归集金额与笔数。',
    ),
    '会议纪要' => (
      '会议纪要台账（按会议日期及组织者所属大口归并）',
      '• 统计本周已录入会议场数及已生成纪要份数，子部门自动向上归入对应一级大口。',
    ),
    '知识库' || '知识库（非会议纪要）' => (
      '知识库文档台账（已过滤会议纪要）',
      '• 统计本周新增上传的业务、技术、方案与规范类文档，已自动排除系统同步及手动上传的会议纪要。',
    ),
    '差旅' => (
      '差旅管理 · 携程已入库订单与用车核查',
      '• 按本周已入库订单汇总机票、酒店、火车与用车费用，按出行人省份统计分布。',
    ),
    '消息履约' => (
      '消息回复履约台账（本周必回消息统计）',
      '• 统计本周产生回复义务的必回消息总数、已回复数、待回复数及触发短信催办次数。\n'
          '• 回复率 = 已回复条数 ÷ 本周必回总条数。',
    ),
    '计划兑现' => (
      '双周填报周报逐条比对（上周下周计划 vs 本周实际进展）',
      '• 仅纳入连续两周均提交周报的部门；上周未填报下周计划的部门如实标注、不纳入达成率分母。\n'
          '• 达成率 = 已达成项数 ÷ 上周计划总项数；每条判定均绑定上周与本周周报原文依据。',
    ),
    '部门周报' => (
      '千机填报周报（本周各部门已提交记录）',
      '• 对比 7 个考核大口清单统计已交/未交部门；\n'
          '• 进展、风险、协同均由本周已提交周报原文提炼，每条强制绑定周报编号与原文摘录。',
    ),
    '部门一览' => (
      '各业务台账 + 千机主任务 + 填报周报（按方案 B 归并）',
      '• 业务部门（通信板块、能源板块）统计本周完成提案笔数；\n'
          '• 非业务部门统计千机主任务（不含子任务）本周完成数及当前逾期数；\n'
          '• 含多个子组的大口若存在局部未交周报，按「已交组数/总组数」标橙提醒。',
    ),
    _ => ('沙丘经营周报汇总台账', '按当前周报统计周期自动汇总生成。'),
  };

  Widget _topAlertStrip(
    BuildContext context,
    DunesExecutiveWeeklyReport executive,
  ) {
    final pills = <Widget>[];
    final proposalSection = executive.sectionFor('提案进展');
    final overdueGroup = proposalSection?.groups
        .where((g) => g.key == 'overdue')
        .firstOrNull;
    if (overdueGroup != null &&
        (overdueGroup.badge.isNotEmpty || overdueGroup.items.isNotEmpty)) {
      final count = overdueGroup.badge.isNotEmpty
          ? overdueGroup.badge
          : '${overdueGroup.items.length}';
      pills.add(
        InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => showWeeklySectionDrilldownModal(
            context,
            section: proposalSection!,
            onOpenDetail: onOpenDetail,
            onRemind: onRemind,
            initialGroupKey: 'overdue',
          ),
          child: _labelChip(context, '超时提案', count, _redFill),
        ),
      );
    }
    final financeSection = executive.sectionFor('灯塔资管');
    final missingCashflow = financeSection?.groups
        .where((g) => g.key == 'missing_cashflow')
        .firstOrNull;
    if (missingCashflow != null &&
        (missingCashflow.badge.isNotEmpty || missingCashflow.items.isNotEmpty)) {
      pills.add(
        InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => showWeeklySectionDrilldownModal(
            context,
            section: financeSection!,
            onOpenDetail: onOpenDetail,
            initialGroupKey: 'missing_cashflow',
          ),
          child: _labelChip(
            context,
            '流水待补',
            missingCashflow.badge.isNotEmpty
                ? missingCashflow.badge
                : '${missingCashflow.items.length}',
            _goldFill,
          ),
        ),
      );
    }
    final comparison = executive.planComparison;
    if (comparison != null && comparison.alertCount > 0) {
      pills.add(
        InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => showPlanComparisonModal(
            context,
            comparison: comparison,
            onOpenDetail: onOpenDetail,
            initialFilter: 'alert',
          ),
          child: _labelChip(
            context,
            '计划滞后/未提',
            '${comparison.alertCount}',
            _redFill,
          ),
        ),
      );
    }
    final overdueTasksSection = executive.sectionFor('逾期任务');
    if (overdueTasksSection != null && overdueTasksSection.hasDetails) {
      final badge = overdueTasksSection.groups.isNotEmpty &&
              overdueTasksSection.groups.first.badge.isNotEmpty
          ? overdueTasksSection.groups.first.badge
          : '${overdueTasksSection.groups.fold<int>(0, (s, g) => s + g.items.length)}';
      pills.add(
        InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => showWeeklySectionDrilldownModal(
            context,
            section: overdueTasksSection,
            onOpenDetail: onOpenDetail,
            onRemind: onRemind,
          ),
          child: _labelChip(context, '逾期主任务', badge, _redFill),
        ),
      );
    }
    if (pills.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 5, bottom: 2),
      child: Wrap(spacing: 6, runSpacing: 4, children: pills),
    );
  }

  Widget _departmentAnalysisSection(
    BuildContext context,
    DunesDepartmentAnalysis analysis,
  ) {
    final topHighlight = analysis.highlights.isEmpty
        ? '暂无重点进展提炼'
        : analysis.highlights.first.summary;
    final topRisk = analysis.risks.isEmpty
        ? '本期无上报风险阻塞'
        : analysis.risks.first.summary;
    final topCoord = analysis.coordinations.isEmpty
        ? '本期无跨部门待协同项'
        : analysis.coordinations.first.summary;

    return _stack([
      _sectionHeader(
        context,
        icon: Icons.assignment_turned_in_outlined,
        title: '部门周报',
        badge: '已交 ${analysis.submittedCount} 份',
        trailingHint: '详情与原文',
        onHelpTap: () => _openMethodology(
          context,
          title: '部门周报',
          sourceLabel: analysis.sourceLabel,
        ),
        onTap: () => showDepartmentAnalysisModal(
          context,
          analysis: analysis,
          onOpenDetail: onOpenDetail,
        ),
      ),
      if (analysis.submittedDepartments.isNotEmpty)
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            _labelChip(
              context,
              '已提交',
              analysis.submittedDepartments.join('、'),
              _tealFill,
            ),
          ],
        ),
      _clickableInsightRow(
        context,
        label: '进展 ${analysis.highlights.length}',
        icon: Icons.check_circle_outline_rounded,
        fill: _tealFill,
        text: topHighlight,
        onTap: () => showDepartmentAnalysisModal(
          context,
          analysis: analysis,
          onOpenDetail: onOpenDetail,
          initialCategory: 'highlights',
        ),
      ),
      _clickableInsightRow(
        context,
        label: '风险 ${analysis.risks.length}',
        icon: Icons.warning_amber_rounded,
        fill: _redFill,
        text: topRisk,
        onTap: () => showDepartmentAnalysisModal(
          context,
          analysis: analysis,
          onOpenDetail: onOpenDetail,
          initialCategory: 'risks',
        ),
      ),
      _clickableInsightRow(
        context,
        label: '协同 ${analysis.coordinations.length}',
        icon: Icons.handshake_outlined,
        fill: _goldFill,
        text: topCoord,
        onTap: () => showDepartmentAnalysisModal(
          context,
          analysis: analysis,
          onOpenDetail: onOpenDetail,
          initialCategory: 'coordinations',
        ),
      ),
    ]);
  }

  Widget _clickableInsightRow(
    BuildContext context, {
    required String label,
    required IconData icon,
    required Color fill,
    required String text,
    required VoidCallback onTap,
  }) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(6),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: _surface(context, fill),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 12,
                      color: DunesColors.resolve(
                        context,
                        fill == _redFill
                            ? _redInk
                            : fill == _tealFill
                            ? _tealInk
                            : _goldInk,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: _style(context, 10, weight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _style(context, 10.5),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 14,
              color: DunesColors.resolve(context, _purple).withValues(alpha: 0.6),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _planComparisonSection(
    BuildContext context,
    DunesPlanComparison comparison,
  ) {
    final segments = <(int count, Color color, String label)>[
      (comparison.achievedCount, _palette[0], '已达成 ${comparison.achievedCount}'),
      (
        comparison.inProgressCount,
        _palette[1],
        '推进中 ${comparison.inProgressCount}',
      ),
      (comparison.alertCount, _coral, '滞后/未提 ${comparison.alertCount}'),
    ];
    final alerts = comparison.alertItems.take(2).toList(growable: false);

    return _stack([
      _sectionHeader(
        context,
        icon: Icons.track_changes_rounded,
        title: '计划兑现',
        badge: '达成率 ${comparison.achievementRatePercent}%',
        trailingHint: '双周对比',
        onHelpTap: () => _openMethodology(
          context,
          title: '计划兑现',
          sourceLabel: comparison.sourceLabel,
        ),
        onTap: () => showPlanComparisonModal(
          context,
          comparison: comparison,
          onOpenDetail: onOpenDetail,
        ),
      ),
      Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showPlanComparisonModal(
            context,
            comparison: comparison,
            onOpenDetail: onOpenDetail,
          ),
          child: _stack([
            _metricsText(context, [
              '上周计划 ',
              '${comparison.totalCount}',
              '项  ·  已达成 ',
              '${comparison.achievedCount}',
              '项  ·  滞后/未提 ',
              '${comparison.alertCount}',
              '项',
            ], align: TextAlign.left),
            if (comparison.totalCount > 0)
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 11,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final seg in segments)
                        if (seg.$1 > 0)
                          Expanded(
                            flex: seg.$1,
                            child: ColoredBox(color: seg.$2),
                          ),
                    ],
                  ),
                ),
              ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 9,
              runSpacing: 4,
              children: [
                for (final seg in segments)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 7, color: seg.$2),
                      const SizedBox(width: 4),
                      Text(seg.$3, style: _style(context, 10)),
                    ],
                  ),
              ],
            ),
          ]),
        ),
      ),
      if (alerts.isNotEmpty)
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final alert in alerts)
              InkWell(
                borderRadius: BorderRadius.circular(5),
                onTap: () => showPlanComparisonModal(
                  context,
                  comparison: comparison,
                  onOpenDetail: onOpenDetail,
                  initialFilter: 'alert',
                ),
                child: _labelChip(
                  context,
                  '${alert.department} · ${alert.status.label}',
                  alert.previousPlanQuote.length > 14
                      ? '${alert.previousPlanQuote.substring(0, 14)}…'
                      : alert.previousPlanQuote,
                  _redFill,
                ),
              ),
          ],
        ),
    ]);
  }

  Widget _interactiveDepartmentTable(
    BuildContext context,
    DunesExecutiveWeeklyReport executive,
  ) {
    final rows = executive.departmentRows;
    final headerBg = _surface(context, const Color(0xFFE2DDF8));
    final bodyBg = _surface(context, const Color(0xFFF6F4FC));
    final line = _line(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: line),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: headerBg,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: [
                  _deptCell(context, '部门', flex: 3, header: true, alignLeft: true),
                  _deptCell(context, '提案/主任务', flex: 3, header: true),
                  _deptCell(context, '成本', flex: 2, header: true),
                  _deptCell(context, '周报', flex: 2, header: true),
                  _deptCell(context, '计划达成', flex: 2, header: true),
                ],
              ),
            ),
            for (final row in rows)
              Material(
                color: bodyBg,
                child: InkWell(
                  onTap: () => showDepartmentCompositeModal(
                    context,
                    department: row.department,
                    row: row,
                    analysis: executive.departmentAnalysis,
                    comparison: executive.planComparison,
                    onOpenDetail: onOpenDetail,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: line)),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 5,
                    ),
                    child: Row(
                      children: [
                        _deptCell(
                          context,
                          row.department,
                          flex: 3,
                          alignLeft: true,
                          color: _purple,
                        ),
                        _deptCell(
                          context,
                          row.primaryWorkLabel,
                          flex: 3,
                          color: row.taskOverdueCount >= 10
                              ? _redInk
                              : (row.isBusiness ? _ink : _blueInk),
                        ),
                        _deptCell(context, row.costApproved, flex: 2),
                        _deptCell(
                          context,
                          row.resolvedWeeklyReportLabel,
                          flex: 2,
                          color: row.isPartiallyMissingReport
                              ? _goldInk
                              : (row.weeklyReportSubmitted
                                    ? _tealInk
                                    : _redInk),
                        ),
                        _deptCell(
                          context,
                          row.planRateLabel.isEmpty ? '-' : row.planRateLabel,
                          flex: 2,
                          color: _planRateColor(row.planRateLabel),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Color _planRateColor(String label) {
    final frac = RegExp(r'(\d+)\s*/\s*(\d+)').firstMatch(label);
    if (frac != null) {
      final done = int.tryParse(frac.group(1)!) ?? 0;
      final total = int.tryParse(frac.group(2)!) ?? 0;
      if (total <= 0) return _ink;
      final pct = (done * 100) ~/ total;
      if (pct >= 80) return _tealInk;
      if (pct > 0) return _goldInk;
      return _redInk;
    }
    final m = RegExp(r'(\d+)%').firstMatch(label);
    if (m == null) return _ink;
    final pct = int.tryParse(m.group(1)!) ?? 0;
    if (pct >= 80) return _tealInk;
    if (pct > 0) return _goldInk;
    return _redInk;
  }

  Widget _deptCell(
    BuildContext context,
    String text, {
    required int flex,
    bool header = false,
    bool alignLeft = false,
    Color color = _ink,
  }) => Expanded(
    flex: flex,
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: alignLeft ? TextAlign.left : TextAlign.center,
      style: _style(
        context,
        9.5,
        color: color,
        weight: header ? FontWeight.w800 : FontWeight.w600,
      ),
    ),
  );

  static String _reportPeriod(String period) => period.replaceFirstMapped(
    RegExp(r'^(\d{4})\.(\d{2})\.(\d{2})\s*–\s*(?:(\d{4})\.)?(\d{2})\.(\d{2})'),
    (date) {
      final firstMonth = int.parse(date[2]!);
      final lastMonth = int.parse(date[5]!);
      final firstDay = int.parse(date[3]!);
      final lastDay = int.parse(date[6]!);
      final crossYear =
          lastMonth < firstMonth || date[4] != null && date[4] != date[1];
      return '${crossYear ? '${date[1]}年' : ''}$firstMonth月$firstDay日–'
          '${crossYear ? '${date[4] ?? (int.parse(date[1]!) + 1)}年' : ''}'
          '${firstMonth == lastMonth && !crossYear ? '' : '$lastMonth月'}$lastDay日';
    },
  );

  void _showDetails(BuildContext context) {
    final executive = DunesExecutiveWeeklyReport.fromPayload(payload);
    final sections = markdown.trim().split(_heading);
    final header = sections.first.split('\n');
    final period = header.length > 1
        ? _reportPeriod(header.skip(1).join(' ').trim())
        : (executive?.periodLabel ?? '');

    final titles = <String>[
      for (final s in sections.skip(1))
        if (s.split('\n').first.trim().isNotEmpty) s.split('\n').first.trim(),
      if (executive?.planComparison != null) '计划兑现',
      if (executive?.departmentAnalysis != null) '部门周报',
      if (executive != null &&
          executive.departmentRows.isNotEmpty &&
          !sections.skip(1).any((s) => s.split('\n').first.trim() == '部门一览'))
        '部门一览',
    ];
    final seen = <String>{};
    final entries = <({String title, String source, String formula})>[];
    for (final title in titles) {
      if (!seen.add(title)) continue;
      final drill = executive?.sectionFor(title);
      final (defSource, defFormula) = _defaultMethodology(title);
      final src = title == '部门周报'
          ? (executive?.departmentAnalysis?.sourceLabel ?? defSource)
          : title == '计划兑现'
          ? (executive?.planComparison?.sourceLabel ?? defSource)
          : (drill?.sourceLabel.isNotEmpty == true
                ? drill!.sourceLabel
                : defSource);
      final formula = drill?.formulaNote.isNotEmpty == true
          ? drill!.formulaNote
          : defFormula;
      entries.add((title: title, source: src, formula: formula));
    }

    showReportOverviewMethodologyModal(
      context,
      periodLabel: period,
      entries: entries,
      rawMarkdown: markdown,
    );
  }

  Widget _sectionBody(
    BuildContext context,
    String section, {
    DunesReportSectionDrilldown? drilldown,
  }) {
    final divider = section.indexOf('\n');
    if (divider < 0) return const SizedBox.shrink();
    final title = section.substring(0, divider).trim();
    final lines = section.substring(divider + 1).trim().split('\n');
    final displayed = lines.where((line) => !line.startsWith('数据来源：')).toList();
    return switch (title) {
      '灯塔资管' => _financeSection(context, displayed),
      '实际经营' => _operationsSection(context, displayed),
      '提案进展' => _proposalsSection(context, displayed, drilldown: drilldown),
      '成本审批' => _costSection(context, displayed, drilldown: drilldown),
      '会议纪要' => _meetingsSection(context, displayed),
      '差旅' => _travelSection(context, displayed),
      '部门一览' => _markdown(
        context,
        displayed.where((line) => !line.startsWith('提案按主责人')).join('\n'),
        compact: true,
      ),
      _ => _markdown(context, displayed.join('\n')),
    };
  }

  static final _receivables = RegExp(
    r'^渠道应收 \*\*([^*]+)\*\*，其中逾期 \*\*([^*]+)／(\d+) 张\*\*',
  );
  static final _delta = RegExp(r'周环比 ([+-]?\d+(?:\.\d+)?)%');
  static final _reviewTitle = RegExp(r'^\*\*待复核节点\*\* · 超时提案 (\d+) 笔$');
  static final _count = RegExp(r'^- (.+) (\d+) 笔$');
  static final _costTotal = RegExp(
    r'^通过 \*\*(\d+) 笔\*\*\s+归集获批金额 \*\*([^*]+)\*\*',
  );
  static final _meetingTotal = RegExp(
    r'^录入 \*\*(\d+) 场\*\*\s+已生成 \*\*(\d+) 份\*\*',
  );
  static final _meetingCoverage = RegExp(r'^纪要覆盖率 \*\*(\d+%)\*\*');
  static final _travelTotal = RegExp(
    r'^已入库费用 \*\*([^*]+)\*\*\s+\*\*(\d+) 人\*\*\s+\*\*(\d+) 个省级地区\*\*',
  );

  String _planAmounts(String value) {
    final amounts = value.replaceFirst(RegExp(r' 万元$'), '').split('／');
    if (amounts.length != 2) return value;
    final actual = _money('${amounts[0]} 万元').replaceFirst(RegExp(r'万$'), '');
    return '$actual / ${_money('${amounts[1]} 万元')}';
  }

  Widget _financeSection(BuildContext context, List<String> lines) {
    final cash = lines.isEmpty ? null : _finance.firstMatch(lines.first);
    final receivables = lines
        .map(_receivables.firstMatch)
        .whereType<RegExpMatch>()
        .firstOrNull;
    final plan = lines.map(_plan.firstMatch).whereType<RegExpMatch>().toList();
    return _stack([
      if (cash != null)
        _tiles(context, [
          _tile(
            '流入',
            _money(cash.group(1)!),
            _tealInk,
            _tealFill,
            icon: Icons.arrow_downward_rounded,
          ),
          _tile(
            '流出',
            _money(cash.group(2)!),
            _redInk,
            _redFill,
            icon: Icons.arrow_upward_rounded,
          ),
          _tile(
            '净流入',
            _money(cash.group(3)!, positiveSign: true),
            _purple,
            _purpleFill,
            icon: Icons.balance_rounded,
          ),
        ]),
      if (receivables != null)
        Text(
          _formatReceivablesLine(receivables),
          style: _style(context, 10.5),
        ),
      _markdown(
        context,
        (cash == null ? lines : lines.skip(1))
            .where(
              (line) =>
                  !_receivables.hasMatch(line) &&
                  !(cash != null &&
                      line.startsWith('- ') &&
                      line.contains('净额 ')) &&
                  (plan.isEmpty ||
                      (!_plan.hasMatch(line) && line != '**资金计划执行**')),
            )
            .join('\n'),
      ),
      if (plan.isNotEmpty) ...[
        Divider(height: 1, color: _line(context)),
        Text('资金计划执行', style: _style(context, 11.5, weight: FontWeight.w800)),
        _bars(
          context,
          [
            for (final row in plan)
              (
                label: '${row[1]}  ${_planAmounts(row[2]!)}',
                value: double.parse(row[3]!),
                detail: '${row[3]}%',
              ),
          ],
          ceiling: 100,
          labelFlex: 5,
          trackFlex: 10,
        ),
      ],
    ]);
  }

  String _formatReceivablesLine(RegExpMatch receivables) {
    final totalStr = receivables.group(1)!;
    final overdueStr = receivables.group(2)!;
    final countStr = receivables.group(3)!;
    final total = _parseWan(totalStr);
    final overdue = _parseWan(overdueStr);
    final ratio = (total != null && overdue != null && total > 0)
        ? '（${(overdue * 100 / total).toStringAsFixed(1)}%）'
        : '';
    return '渠道应收 ${_money(totalStr)} · 逾期 ${_money(overdueStr)}$ratio／$countStr张';
  }

  double? _parseWan(String raw) {
    final m = _amount.firstMatch(raw.trim());
    if (m == null) return null;
    final numStr =
        '${m.group(1) ?? ''}${m.group(2)!}${m.group(3) != null ? '.${m.group(3)}' : ''}';
    return double.tryParse(numStr);
  }

  Widget _operationsSection(BuildContext context, List<String> lines) {
    final rows = lines
        .map(_operation.firstMatch)
        .whereType<RegExpMatch>()
        .toList();
    double? salesWan;
    for (final row in rows) {
      if (row[1] == '销售额') salesWan = _parseWan(row[2]!);
    }
    const tones = [
      (_tealInk, _tealFill),
      (_blueInk, _blueFill),
      (_goldInk, _goldFill),
    ];
    return _stack([
      if (rows.isNotEmpty)
        _tiles(context, [
          for (final row in rows)
            _tile(
              row[1]!,
              _money(row[2]!),
              tones[const ['销售额', '核销额', '利润'].indexOf(row[1]!)].$1,
              tones[const ['销售额', '核销额', '利润'].indexOf(row[1]!)].$2,
              note: _operationNote(row[1]!, row[2]!, row[3]!, salesWan),
            ),
        ]),
      _markdown(
        context,
        lines.where((line) => !_operation.hasMatch(line)).join('\n'),
      ),
    ]);
  }

  String _operationNote(
    String label,
    String rawAmount,
    String rawNote,
    double? salesWan,
  ) {
    final base = rawNote.replaceFirst(' · ', '').trim();
    final val = _parseWan(rawAmount);
    if (salesWan == null || salesWan <= 0 || val == null) return base;
    if (label == '核销额') {
      final rate = (val * 100 / salesWan).toStringAsFixed(1);
      return base.isEmpty ? '核销率 $rate%' : '$base · 核销率 $rate%';
    }
    if (label == '利润') {
      final margin = (val * 100 / salesWan).toStringAsFixed(2);
      return base.isEmpty ? '利润率 $margin%' : '$base · 利润率 $margin%';
    }
    return base;
  }

  Widget _proposalsSection(
    BuildContext context,
    List<String> lines, {
    DunesReportSectionDrilldown? drilldown,
  }) {
    final totals = lines.isEmpty
        ? null
        : _proposalTotals.firstMatch(lines.first);
    final scaleIndex = lines.indexWhere(_annualScale.hasMatch);
    final scale = scaleIndex < 0
        ? null
        : _annualScale.firstMatch(lines[scaleIndex]);
    final saleIndex = lines.indexWhere((line) => line.startsWith('**销售提案'));
    final reviewIndex = lines.indexWhere(_reviewTitle.hasMatch);
    final extrasStart = scaleIndex >= 0 ? scaleIndex + 1 : saleIndex + 1;
    final mainEnd = saleIndex >= 0
        ? saleIndex
        : scaleIndex >= 0
        ? scaleIndex
        : reviewIndex >= 0
        ? reviewIndex
        : lines.length;
    final hasSales = saleIndex >= 0 || scale != null;
    final summaryStart = totals == null ? 0 : 1;
    return _stack([
      if (totals != null)
        _tiles(context, [
          _tile(
            '新建',
            totals[1]!.replaceFirst(' 笔', ''),
            _tealInk,
            _tealFill,
            icon: Icons.list_alt_outlined,
          ),
          _tile(
            '通过／完成',
            totals[2]!.replaceFirst(' 笔', ''),
            _blueInk,
            _blueFill,
            icon: Icons.check_rounded,
          ),
          _tile(
            '在审',
            totals[3]!.replaceFirst(' 笔', ''),
            _goldInk,
            _goldFill,
            icon: Icons.access_time_rounded,
          ),
        ]),
      _markdown(
        context,
        lines
            .skip(summaryStart)
            .take((mainEnd - summaryStart).clamp(0, lines.length))
            .join('\n'),
      ),
      if (hasSales)
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: (drilldown != null && drilldown.hasDetails)
                ? () => showWeeklySectionDrilldownModal(
                    context,
                    section: drilldown,
                    onOpenDetail: onOpenDetail,
                    initialGroupKey: 'sales',
                  )
                : null,
            child: _salesPanel(
              context,
              saleIndex >= 0 ? lines[saleIndex].replaceAll('**', '') : '销售提案',
              scale,
              lines
                  .skip(extrasStart)
                  .map(_product.firstMatch)
                  .whereType<RegExpMatch>()
                  .toList(),
            ),
          ),
        ),
      if (hasSales || reviewIndex >= 0)
        _proposalDetails(
          context,
          lines
              .skip(hasSales ? extrasStart : reviewIndex)
              .where((line) => !_product.hasMatch(line))
              .toList(),
          drilldown: drilldown,
        ),
    ]);
  }

  Widget _salesPanel(
    BuildContext context,
    String heading,
    RegExpMatch? scale,
    List<RegExpMatch> products,
  ) => Container(
    decoration: BoxDecoration(
      color: _surface(context, const Color(0xFFF4F1FC)),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: _line(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: _surface(context, _purpleFill),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                Icon(
                  Icons.sell_outlined,
                  size: 16,
                  color: DunesColors.resolve(context, _purple),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    heading,
                    style: _style(context, 13.5, weight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (scale != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 6),
            child: _stack([
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '预计年化总规模',
                      textAlign: TextAlign.center,
                      style: _style(context, 10),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: _valueText(
                      context,
                      _money(scale[1]!),
                      18,
                      color: _purple,
                      weight: FontWeight.w900,
                      alignment: Alignment.center,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      scale[2]!.replaceFirst('覆盖 ', '规模覆盖\n'),
                      textAlign: TextAlign.center,
                      style: _style(context, 9.5),
                    ),
                  ),
                ],
              ),
              if (products.isNotEmpty)
                _bars(
                  context,
                  [
                    for (final row in products)
                      (
                        label:
                            '${row[1]}  ${row[2]}笔 · ${_money('${row[3]} 万元')}',
                        value: double.parse(row[3]!),
                        detail: '',
                      ),
                  ],
                  labelFlex: 7,
                  trackFlex: 10,
                ),
            ]),
          ),
      ],
    ),
  );

  Widget _proposalDetails(
    BuildContext context,
    List<String> lines, {
    DunesReportSectionDrilldown? drilldown,
  }) {
    final reviewIndex = lines.indexWhere(_reviewTitle.hasMatch);
    final beforeReview = reviewIndex < 0 ? lines : lines.take(reviewIndex);
    final notes = beforeReview.where((line) => line.trim().isNotEmpty).toList();
    final funding = notes
        .where(
          (line) => line.startsWith('能源资金提案') || line.startsWith('运营商资金提案'),
        )
        .toList();
    final purchaseIndex = notes.indexWhere((line) => line.startsWith('**采购完成'));
    final purchase = purchaseIndex < 0
        ? <String>[]
        : notes
              .skip(purchaseIndex + 1)
              .takeWhile(
                (line) => line.startsWith('涉及 ') || _count.hasMatch(line),
              )
              .toList();
    final review = reviewIndex < 0
        ? null
        : _reviewTitle.firstMatch(lines[reviewIndex]);
    final stages = reviewIndex < 0
        ? <RegExpMatch>[]
        : lines
              .skip(reviewIndex + 1)
              .takeWhile((line) => _count.hasMatch(line))
              .map((line) => _count.firstMatch(line)!)
              .toList();
    return _stack([
      if (funding.isNotEmpty)
        _detailRow(
          context,
          '资金',
          Icons.savings_outlined,
          _tealFill,
          funding.map(_fundingSummary).join(' · '),
        ),
      if (purchase.isNotEmpty)
        _detailRow(
          context,
          '采购',
          Icons.inventory_2_outlined,
          _purpleFill,
          purchase
              .map(
                (line) =>
                    line.replaceFirst(RegExp(r'^- '), '').replaceAll('**', ''),
              )
              .join(' · '),
        ),
      if (review != null) ...[
        Text('待复核节点', style: _style(context, 11.5, weight: FontWeight.w800)),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 6,
          runSpacing: 4,
          children: [
            for (var i = 0; i < stages.length; i++)
              _labelChip(
                context,
                stages[i][1]!,
                stages[i][2]!,
                [_tealFill, _blueFill, _purpleFill][i % 3],
              ),
            if (drilldown != null && drilldown.hasDetails)
              InkWell(
                borderRadius: BorderRadius.circular(5),
                onTap: () => showWeeklySectionDrilldownModal(
                  context,
                  section: drilldown,
                  onOpenDetail: onOpenDetail,
                  onRemind: onRemind,
                  initialGroupKey: 'overdue',
                ),
                child: _labelChip(context, '其中超时', review[1]!, _redFill),
              )
            else
              _labelChip(context, '其中超时', review[1]!, _redFill),
          ],
        ),
      ],
    ]);
  }

  String _fundingSummary(String line) => line
      .split(' · 覆盖 ')
      .first
      .replaceFirst('资金提案 · ', '')
      .replaceFirstMapped(
        RegExp(r'\*\*([^*]+)\*\*'),
        (match) => _money(match[1]!),
      );

  Widget _detailRow(
    BuildContext context,
    String label,
    IconData icon,
    Color fill,
    String text,
  ) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: _surface(context, fill),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13,
                color: DunesColors.resolve(context, _purple),
              ),
              const SizedBox(width: 4),
              Text(label, style: _style(context, 10, weight: FontWeight.w800)),
            ],
          ),
        ),
      ),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: _style(context, 10))),
    ],
  );

  Widget _labelChip(
    BuildContext context,
    String label,
    String count,
    Color fill,
  ) => DecoratedBox(
    decoration: BoxDecoration(
      color: _surface(context, fill),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label  '),
            TextSpan(
              text: count,
              style: _style(
                context,
                12,
                color: fill == _redFill ? _redInk : _purple,
                weight: FontWeight.w800,
              ),
            ),
          ],
        ),
        style: _style(context, 10),
      ),
    ),
  );

  Widget _costSection(
    BuildContext context,
    List<String> lines, {
    DunesReportSectionDrilldown? drilldown,
  }) {
    final total = lines.isEmpty ? null : _costTotal.firstMatch(lines.first);
    final rows = lines.map(_cost.firstMatch).whereType<RegExpMatch>().toList();
    if (total == null || rows.isEmpty) {
      return _markdown(context, lines.join('\n'));
    }
    final values = rows.map((row) => double.parse(row[3]!)).toList();
    final colors = [_palette[0], _palette[1], const Color(0xFFFFC550), _coral];
    return _stack([
      _metricsText(context, [
        '通过 ',
        total[1]!,
        '笔  ·  获批 ',
        _money(total[2]!),
      ], align: TextAlign.left),
      if (values.any((v) => v > 0))
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 11,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rows.length; i++)
                  if (values[i] > 0)
                    Expanded(
                      flex: (values[i] * 100).round().clamp(1, 100000000),
                      child: ColoredBox(color: colors[i % colors.length]),
                    ),
              ],
            ),
          ),
        ),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 9,
        runSpacing: 4,
        children: [
          for (var i = 0; i < rows.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: (drilldown != null && drilldown.hasDetails)
                  ? () => showWeeklySectionDrilldownModal(
                      context,
                      section: drilldown,
                      onOpenDetail: onOpenDetail,
                      initialGroupKey: rows[i][1]!,
                    )
                  : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 7, color: colors[i % colors.length]),
                  const SizedBox(width: 4),
                  Text(
                    '${rows[i][1]} ${_money('${rows[i][3]} 万元')}',
                    style: _style(context, 10),
                  ),
                ],
              ),
            ),
        ],
      ),
    ]);
  }

  Widget _meetingsSection(BuildContext context, List<String> lines) {
    final total = lines.isEmpty ? null : _meetingTotal.firstMatch(lines.first);
    if (total == null) return _markdown(context, lines.join('\n'));
    final coverage = lines
        .map(_meetingCoverage.firstMatch)
        .whereType<RegExpMatch>()
        .firstOrNull;
    return _stack([
      _band(
        context,
        _metricsText(context, [
          '',
          total[1]!,
          '场  ·  ',
          total[2]!,
          coverage == null ? '份' : '份  ·  覆盖率 ',
          if (coverage != null) coverage[1]!,
        ]),
      ),
      _markdown(
        context,
        lines
            .skip(1)
            .where((line) => !_meetingCoverage.hasMatch(line))
            .join('\n'),
        withCoverage: true,
      ),
    ]);
  }

  Widget _travelSection(BuildContext context, List<String> lines) {
    final total = lines.isEmpty ? null : _travelTotal.firstMatch(lines.first);
    final rows = [
      for (final row
          in lines.map(_province.firstMatch).whereType<RegExpMatch>())
        (
          label: row[1]!,
          value: double.parse(row[2]!),
          detail: _money('${row[2]} 万元'),
        ),
    ];
    return _stack([
      if (total != null)
        _band(
          context,
          _metricsText(context, [
            '',
            _money(total[1]!),
            '  ·  ',
            total[2]!,
            '人  ·  ',
            total[3]!,
            '个省级地区',
          ], align: TextAlign.left),
        )
      else if (lines.isNotEmpty)
        _band(context, _markdown(context, lines.first)),
      if (rows.isNotEmpty) _bars(context, rows, labelFlex: 2, trackFlex: 11),
    ]);
  }

  Widget _metricsText(
    BuildContext context,
    List<String> parts, {
    TextAlign align = TextAlign.center,
  }) => Text.rich(
    TextSpan(
      children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(
            text: parts[i],
            style: i.isOdd
                ? _style(context, 14, color: _purple, weight: FontWeight.w900)
                : null,
          ),
      ],
    ),
    style: _style(context, 10.5, weight: FontWeight.w600),
    textAlign: align,
  );

  Widget _band(BuildContext context, Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      color: _surface(context, const Color(0xFFEFEBFC)),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: child,
    ),
  );

  Widget _markdown(
    BuildContext context,
    String text, {
    bool withCoverage = false,
    bool compact = false,
  }) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    final lines = text.trim().split('\n');
    final start = lines.indexWhere((line) => line.startsWith('|'));
    if (start < 0 || start + 2 >= lines.length) {
      return RobotMarkdown(
        markdown: text.trim(),
        selectable: false,
        compact: !_readingMode,
      );
    }
    final table = lines
        .skip(start)
        .takeWhile((line) => line.startsWith('|'))
        .toList();
    if (table.any((row) => !row.endsWith('|')) ||
        table.length < 3 ||
        !RegExp(r'^\|[ |:-]+\|$').hasMatch(table[1])) {
      return RobotMarkdown(
        markdown: text.trim(),
        selectable: false,
        compact: !_readingMode,
      );
    }
    List<String> cells(String line) {
      final parts = line.split('|');
      return parts
          .sublist(1, parts.length - 1)
          .map((cell) => cell.trim())
          .toList();
    }

    final rows = [
      cells(table.first),
      for (final row in table.skip(2)) cells(row),
    ];
    if (rows.first.isEmpty ||
        rows.any((row) => row.length != rows.first.length)) {
      return RobotMarkdown(
        markdown: text.trim(),
        selectable: false,
        compact: !_readingMode,
      );
    }
    final before = lines.take(start).join('\n').trim();
    final after = lines.skip(start + table.length).join('\n').trim();
    return _stack([
      if (before.isNotEmpty)
        RobotMarkdown(
          markdown: before,
          selectable: false,
          compact: !_readingMode,
        ),
      _reportTable(
        context,
        rows.first.length,
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Table(
            border: TableBorder.all(color: _line(context)),
            columnWidths: withCoverage ? const {3: FlexColumnWidth(2)} : null,
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              for (var i = 0; i < rows.length; i++)
                TableRow(
                  decoration: BoxDecoration(
                    color: _surface(
                      context,
                      i == 0
                          ? const Color(0xFFE2DDF8)
                          : const Color(0xFFF6F4FC),
                    ),
                  ),
                  children: [
                    for (var j = 0; j < rows[i].length; j++)
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: compact ? 0.75 : 1.5,
                        ),
                        child:
                            withCoverage &&
                                i > 0 &&
                                j == 3 &&
                                rows[i][j].endsWith('%')
                            ? Row(
                                children: [
                                  SizedBox(
                                    width: _readingMode
                                        ? MediaQuery.textScalerOf(
                                            context,
                                          ).scale(38)
                                        : 30,
                                    child: Text(
                                      rows[i][j],
                                      textAlign: TextAlign.right,
                                      style: _style(
                                        context,
                                        10,
                                        weight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: _progress(
                                      context,
                                      (double.tryParse(
                                                rows[i][j].replaceFirst(
                                                  '%',
                                                  '',
                                                ),
                                              ) ??
                                              0) /
                                          100,
                                      _palette[0],
                                      height: 6,
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                (i > 0
                                        ? _money(rows[i][j])
                                        : rows[i][j].replaceFirst(
                                            '当前审批中',
                                            '在审',
                                          ))
                                    .replaceAll('**', ''),
                                textAlign: TextAlign.center,
                                style: _style(
                                  context,
                                  compact ? 9 : 9.5,
                                  weight: i == 0
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
      if (after.isNotEmpty)
        RobotMarkdown(
          markdown: after,
          selectable: false,
          compact: !_readingMode,
        ),
    ]);
  }

  Widget _reportTable(BuildContext context, int columns, Widget table) {
    if (!_readingMode) return table;
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final minimum = columns * 76 * textScale;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= minimum) return table;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: minimum, child: table),
        );
      },
    );
  }

  Widget _stack(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [
      for (final child in children)
        if (child is! SizedBox || child.height != 0 || child.width != 0) child,
    ],
  );

  _Kpi _tile(
    String label,
    String value,
    Color ink,
    Color fill, {
    String note = '',
    IconData? icon,
  }) => (
    label: label,
    value: value,
    note: note,
    ink: ink,
    fill: fill,
    icon: icon,
  );

  Widget _valueText(
    BuildContext context,
    String value,
    double size, {
    Color color = _ink,
    FontWeight weight = FontWeight.w500,
    Alignment alignment = Alignment.centerLeft,
  }) => Align(
    alignment: alignment,
    child: Text(
      value,
      textAlign: alignment == Alignment.center
          ? TextAlign.center
          : TextAlign.start,
      style: _style(context, size, color: color, weight: weight),
    ),
  );

  Widget _tiles(BuildContext context, List<_Kpi> tiles) {
    const spacing = 6.0;
    final cards = [
      for (final tile in tiles)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: _surface(context, tile.fill),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (tile.icon case final icon?) ...[
                          Icon(
                            icon,
                            size: 12,
                            color: DunesColors.resolve(context, tile.ink),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: _valueText(
                            context,
                            tile.label,
                            10,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    _valueText(
                      context,
                      tile.value,
                      16,
                      color: tile.ink,
                      weight: FontWeight.w900,
                    ),
                  ],
                ),
              ),
            ),
            if (tile.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 3, 8, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    Text(tile.note, style: _style(context, 10)),
                    if (_delta.firstMatch(tile.note) case final delta?)
                      _progress(
                        context,
                        double.parse(delta[1]!).abs() / 10,
                        delta[1]!.startsWith('-') ? _coral : _palette[0],
                        height: 5,
                      ),
                  ],
                ),
              ),
          ],
        ),
    ];
    if (!_readingMode || cards.length < 2) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: spacing,
        children: [for (final card in cards) Expanded(child: card)],
      );
    }

    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    var minimum = 112.0;
    for (final tile in tiles) {
      painter.text = TextSpan(
        text: tile.value,
        style: DefaultTextStyle.of(context).style.merge(
          _style(context, 16, color: tile.ink, weight: FontWeight.w900),
        ),
      );
      painter.layout();
      minimum = math.max(minimum, painter.width.ceilToDouble() + 18);
    }
    painter.dispose();

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        final columns = ((available + spacing) / (minimum + spacing))
            .floor()
            .clamp(1, cards.length);
        final width = (available - (columns - 1) * spacing) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
    );
  }

  Widget _progress(
    BuildContext context,
    double ratio,
    Color color, {
    double height = 7,
  }) => LinearProgressIndicator(
    value: ratio.clamp(0.0, 1.0).toDouble(),
    minHeight: height,
    borderRadius: BorderRadius.circular(5),
    backgroundColor: _surface(context, _track),
    color: color,
  );

  Widget _bars(
    BuildContext context,
    List<_ChartRow> rows, {
    double? ceiling,
    int labelFlex = 3,
    int trackFlex = 9,
  }) {
    final max =
        ceiling ??
        rows.fold<double>(0, (max, row) => row.value > max ? row.value : max);
    final showDetail = rows.any((row) => row.detail.isNotEmpty);
    return Column(
      spacing: 4,
      children: [
        for (var i = 0; i < rows.length; i++)
          Row(
            spacing: 6,
            children: [
              Expanded(
                flex: labelFlex,
                child: Text(
                  rows[i].label,
                  style: _style(context, 10, weight: FontWeight.w600),
                ),
              ),
              Expanded(
                flex: trackFlex,
                child: _progress(
                  context,
                  max > 0 ? rows[i].value / max : 0,
                  _palette[i % _palette.length],
                ),
              ),
              if (showDetail)
                Flexible(
                  flex: 2,
                  child: Text(
                    rows[i].detail,
                    textAlign: TextAlign.end,
                    style: _style(context, 10),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildFullReportBody(
    BuildContext context, {
    required Color line,
    required DunesExecutiveWeeklyReport? executive,
    required List<String> nonDeptSections,
    required String? deptOverviewMarkdownSection,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (executive != null) _topAlertStrip(context, executive),
        for (final section in nonDeptSections) ...[
          const SizedBox(height: 5),
          Divider(height: 1, color: line),
          const SizedBox(height: 4),
          _buildMarkdownSectionBlock(context, section, executive),
        ],
        if (executive?.planComparison case final comparison?) ...[
          const SizedBox(height: 5),
          Divider(height: 1, color: line),
          const SizedBox(height: 4),
          _planComparisonSection(context, comparison),
        ],
        if (executive?.departmentAnalysis case final analysis?) ...[
          const SizedBox(height: 5),
          Divider(height: 1, color: line),
          const SizedBox(height: 4),
          _departmentAnalysisSection(context, analysis),
        ],
        if (executive != null && executive.departmentRows.isNotEmpty) ...[
          const SizedBox(height: 5),
          Divider(height: 1, color: line),
          const SizedBox(height: 4),
          _sectionHeader(
            context,
            icon: Icons.groups_outlined,
            title: executive.overviewTableTitle,
            trailingHint: executive.viewScope == 'leader' ? '点行看详情' : '点部门看档案',
            onHelpTap: () => _openMethodology(
              context,
              title: '部门一览',
              periodLabel: executive.periodLabel,
            ),
          ),
          const SizedBox(height: 4),
          _interactiveDepartmentTable(context, executive),
        ] else if (deptOverviewMarkdownSection != null) ...[
          const SizedBox(height: 5),
          Divider(height: 1, color: line),
          const SizedBox(height: 4),
          _buildMarkdownSectionBlock(
            context,
            deptOverviewMarkdownSection,
            executive,
          ),
        ],
      ],
    );
  }

  /// 老板全局版顶部部门切换胶囊栏（全公司 + 各核心板块/中心，统一轨道 + 渐变选中态 + 边缘渐隐悬浮箭头）。
  Widget _bossDepartmentFilterBar(
    BuildContext context,
    DunesExecutiveWeeklyReport executive,
    String? selected,
    ValueChanged<String?> onSelect,
    ScrollController scrollCtrl,
  ) {
    final purple = DunesColors.resolve(context, _purple);
    final trackBg = _surface(context, const Color(0xFFF0ECFA));
    final arrowBg = _surface(context, Colors.white);
    final line = _line(context);
    final options = <({String? value, String label})>[
      (value: null, label: '全公司'),
      for (final row in executive.departmentRows)
        (value: row.department, label: row.department),
    ];

    void nudge(double delta) {
      if (!scrollCtrl.hasClients) return;
      final target = (scrollCtrl.offset + delta).clamp(
        0.0,
        scrollCtrl.position.maxScrollExtent,
      );
      scrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }

    Widget edgeArrow({
      required bool isLeft,
      required VoidCallback onTap,
    }) {
      return Positioned(
        left: isLeft ? 0 : null,
        right: isLeft ? null : 0,
        top: 0,
        bottom: 0,
        child: IgnorePointer(
          ignoring: false,
          child: Container(
            width: 34,
            alignment: isLeft ? Alignment.centerLeft : Alignment.centerRight,
            padding: EdgeInsets.only(left: isLeft ? 3 : 0, right: isLeft ? 0 : 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.horizontal(
                left: isLeft ? const Radius.circular(11) : Radius.zero,
                right: isLeft ? Radius.zero : const Radius.circular(11),
              ),
              gradient: LinearGradient(
                begin: isLeft ? Alignment.centerLeft : Alignment.centerRight,
                end: isLeft ? Alignment.centerRight : Alignment.centerLeft,
                colors: [
                  trackBg,
                  trackBg.withValues(alpha: 0.92),
                  trackBg.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.55, 1.0],
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: arrowBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: line.withValues(alpha: 0.9), width: 0.8),
                  boxShadow: [
                    BoxShadow(
                      color: purple.withValues(alpha: 0.12),
                      blurRadius: 6,
                      offset: const Offset(0, 1.5),
                    ),
                  ],
                ),
                child: Icon(
                  isLeft
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  size: 15,
                  color: purple,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 7, bottom: 3),
      child: AnimatedBuilder(
        animation: scrollCtrl,
        builder: (ctx, _) {
          final hasClients = scrollCtrl.hasClients;
          final maxExtent = hasClients ? scrollCtrl.position.maxScrollExtent : 0.0;
          final offset = hasClients ? scrollCtrl.offset : 0.0;
          final canLeft = maxExtent > 2 && offset > 4;
          final canRight = maxExtent > 2 && offset < maxExtent - 4;

          return Container(
            height: 32,
            decoration: BoxDecoration(
              color: trackBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: line.withValues(alpha: 0.75), width: 0.8),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent && scrollCtrl.hasClients) {
                      final delta = event.scrollDelta.dx != 0
                          ? event.scrollDelta.dx
                          : event.scrollDelta.dy;
                      if (delta != 0 && scrollCtrl.position.maxScrollExtent > 0) {
                        scrollCtrl.jumpTo(
                          (scrollCtrl.offset + delta).clamp(
                            0.0,
                            scrollCtrl.position.maxScrollExtent,
                          ),
                        );
                      }
                    }
                  },
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(ctx).copyWith(
                      scrollbars: false,
                      dragDevices: const {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                        PointerDeviceKind.stylus,
                      },
                    ),
                    child: SingleChildScrollView(
                      controller: scrollCtrl,
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Row(
                        children: [
                          for (var i = 0; i < options.length; i++) ...[
                            if (i > 0) const SizedBox(width: 2),
                            Builder(
                              builder: (_) {
                                final opt = options[i];
                                final active = selected == opt.value;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(9),
                                  onTap: () => onSelect(opt.value),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOutCubic,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      gradient: active
                                          ? const LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                Color(0xFF5628E0),
                                                Color(0xFF3B10B9),
                                              ],
                                            )
                                          : null,
                                      borderRadius: BorderRadius.circular(9),
                                      boxShadow: active
                                          ? [
                                              BoxShadow(
                                                color: purple.withValues(
                                                  alpha: 0.28,
                                                ),
                                                blurRadius: 7,
                                                offset: const Offset(0, 2),
                                              ),
                                            ]
                                          : null,
                                    ),
                                    child: Text(
                                      opt.label,
                                      style: TextStyle(
                                        fontSize: 11,
                                        height: 1.1,
                                        fontWeight: active
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                        color: active
                                            ? Colors.white
                                            : DunesColors.resolve(ctx, _ink)
                                                .withValues(alpha: 0.78),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (canLeft) edgeArrow(isLeft: true, onTap: () => nudge(-130)),
                if (canRight) edgeArrow(isLeft: false, onTap: () => nudge(130)),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 老板选中单个核心部门后的聚焦视图（基于同一份 executiveReport 真实数据实时过滤）。
  Widget _buildDepartmentFocusedBody(
    BuildContext context, {
    required Color line,
    required DunesExecutiveWeeklyReport executive,
    required String department,
  }) {
    final row = executive.departmentRows.firstWhere(
      (r) => r.department == department,
      orElse: () => DunesDepartmentOverviewRow(department: department),
    );
    final matchNames = <String>{
      row.department,
      ...row.subDepartments,
    }.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();

    bool matchesDept(String rawDept) {
      final d = rawDept.trim();
      if (d.isEmpty) return false;
      if (matchNames.contains(d)) return true;
      for (final name in matchNames) {
        if (d.contains(name) || name.contains(d)) return true;
      }
      return false;
    }

    // 1. 过滤该部门的板块经营数据（如有，如 能源板块 / 通信板块）
    final opsSection = executive.sectionFor('实际经营');
    final matchedOpsItems = <DunesDrilldownItem>[];
    if (opsSection != null) {
      for (final g in opsSection.groups) {
        for (final item in g.items) {
          if (matchesDept(item.title) || matchesDept(g.label)) {
            matchedOpsItems.add(item);
          }
        }
      }
    }

    // 2. 过滤该部门的双周计划对比
    DunesPlanComparison? filteredPlan;
    if (executive.planComparison case final plan?) {
      final items = plan.items
          .where((e) => matchesDept(e.department))
          .toList(growable: false);
      if (items.isNotEmpty) {
        final achieved = items
            .where((e) => e.status == DunesPlanCompareStatus.achieved)
            .length;
        final inProgress = items
            .where((e) => e.status == DunesPlanCompareStatus.inProgress)
            .length;
        final delayed = items
            .where((e) => e.status == DunesPlanCompareStatus.delayed)
            .length;
        final unmentioned = items
            .where((e) => e.status == DunesPlanCompareStatus.unmentioned)
            .length;
        filteredPlan = DunesPlanComparison(
          sourceLabel: plan.sourceLabel,
          previousPeriodLabel: plan.previousPeriodLabel,
          currentPeriodLabel: plan.currentPeriodLabel,
          totalCount: items.length,
          achievedCount: achieved,
          inProgressCount: inProgress,
          delayedCount: delayed,
          unmentionedCount: unmentioned,
          items: items,
        );
      }
    }

    // 3. 过滤该部门的周报提炼与原文
    DunesDepartmentAnalysis? filteredAnalysis;
    if (executive.departmentAnalysis case final analysis?) {
      final highlights = analysis.highlights
          .where((e) => matchesDept(e.department))
          .toList(growable: false);
      final risks = analysis.risks
          .where((e) => matchesDept(e.department))
          .toList(growable: false);
      final coordinations = analysis.coordinations
          .where((e) => matchesDept(e.department))
          .toList(growable: false);
      final rawReports = analysis.rawReports
          .where((e) => matchesDept(e.department))
          .toList(growable: false);
      if (highlights.isNotEmpty ||
          risks.isNotEmpty ||
          coordinations.isNotEmpty ||
          rawReports.isNotEmpty) {
        filteredAnalysis = DunesDepartmentAnalysis(
          sourceLabel: analysis.sourceLabel,
          submittedCount: rawReports.length,
          expectedCount: rawReports.length,
          submittedDepartments: [row.department],
          highlights: highlights,
          risks: risks,
          coordinations: coordinations,
          rawReports: rawReports,
        );
      }
    }

    final purple = DunesColors.resolve(context, _purple);
    final cardFill = _surface(context, const Color(0xFFF3F0FC));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 5),
        Divider(height: 1, color: line),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: cardFill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.department,
                          style: _style(
                            context,
                            13.5,
                            color: purple,
                            weight: FontWeight.w800,
                          ),
                        ),
                        if (row.leaderNames.isNotEmpty)
                          Text(
                            '负责人：${row.leaderNames}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _style(
                              context,
                              10,
                              color: _ink.withValues(alpha: 0.72),
                            ),
                          ),
                      ],
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => showDepartmentCompositeModal(
                      context,
                      department: row.department,
                      row: row,
                      analysis: executive.departmentAnalysis,
                      comparison: executive.planComparison,
                      onOpenDetail: onOpenDetail,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      child: Text(
                        '完整档案 >',
                        style: _style(
                          context,
                          10.5,
                          color: purple,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  _focusedKpiBox(
                    context,
                    row.isBusiness ? '提案完成' : '主任务',
                    row.primaryWorkLabel,
                    _blueInk,
                    _blueFill,
                  ),
                  const SizedBox(width: 5),
                  _focusedKpiBox(
                    context,
                    '成本获批',
                    row.costApproved,
                    _goldInk,
                    _goldFill,
                  ),
                  const SizedBox(width: 5),
                  _focusedKpiBox(
                    context,
                    '周报状态',
                    row.resolvedWeeklyReportLabel,
                    row.weeklyReportSubmitted ? _tealInk : _redInk,
                    row.weeklyReportSubmitted ? _tealFill : _redFill,
                  ),
                  const SizedBox(width: 5),
                  _focusedKpiBox(
                    context,
                    '计划达成',
                    row.planRateLabel.isEmpty ? '-' : row.planRateLabel,
                    _purple,
                    _purpleFill,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (matchedOpsItems.isNotEmpty) ...[
          const SizedBox(height: 6),
          Divider(height: 1, color: line),
          const SizedBox(height: 5),
          _sectionHeader(
            context,
            icon: Icons.bar_chart_rounded,
            title: '${row.department} · 实际经营',
            trailingHint: '点看明细',
            onTap: opsSection != null
                ? () => showWeeklySectionDrilldownModal(
                    context,
                    section: opsSection,
                    onOpenDetail: onOpenDetail,
                  )
                : null,
          ),
          const SizedBox(height: 4),
          for (final item in matchedOpsItems)
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: _surface(context, _tealFill.withValues(alpha: 0.6)),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: _style(context, 11.5, weight: FontWeight.w800),
                        ),
                        if (item.subtitle.isNotEmpty)
                          Text(
                            item.subtitle,
                            style: _style(
                              context,
                              10,
                              color: _ink.withValues(alpha: 0.72),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (item.value.isNotEmpty)
                    Text(
                      item.value,
                      style: _style(
                        context,
                        12,
                        color: _tealInk,
                        weight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
            ),
        ],
        if (filteredPlan != null) ...[
          const SizedBox(height: 5),
          Divider(height: 1, color: line),
          const SizedBox(height: 4),
          _planComparisonSection(context, filteredPlan),
        ],
        if (filteredAnalysis != null) ...[
          const SizedBox(height: 5),
          Divider(height: 1, color: line),
          const SizedBox(height: 4),
          _departmentAnalysisSection(context, filteredAnalysis),
        ],
        if (filteredPlan == null &&
            filteredAnalysis == null &&
            matchedOpsItems.isEmpty) ...[
          const SizedBox(height: 8),
          Center(
            child: Text(
              '该部门本期暂无周报提炼与计划对比，可点右上角「完整档案」查看详情',
              textAlign: TextAlign.center,
              style: _style(
                context,
                10.5,
                color: _ink.withValues(alpha: 0.6),
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _focusedKpiBox(
    BuildContext context,
    String label,
    String value,
    Color ink,
    Color fill,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        decoration: BoxDecoration(
          color: _surface(context, fill),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: _style(context, 9, color: ink),
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: _style(
                  context,
                  11,
                  color: ink,
                  weight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool isForwardedDunesWeeklyReport(Map<String, dynamic>? payload) =>
    payload?['robotKey'] == RobotCatalog.weeklyReportKey &&
    payload?['robotMarkdown'] == true &&
    payload?['forwardedFromRobot'] == true;

class DunesWeeklyReportShareTile extends StatelessWidget {
  const DunesWeeklyReportShareTile({
    super.key,
    required this.markdown,
    this.payload,
    this.onOpenDetail,
    this.onForward,
  });

  final String markdown;
  final Map<String, dynamic>? payload;
  final DunesWeeklyDetailOpener? onOpenDetail;
  final VoidCallback? onForward;

  @override
  Widget build(BuildContext context) {
    final executive = DunesExecutiveWeeklyReport.fromPayload(payload);
    final lines = markdown.trim().split('\n');
    final period = lines.length > 1 && !lines[1].startsWith('#')
        ? DunesWeeklyReportCard._reportPeriod(lines[1].trim())
        : (executive?.periodLabel ?? '');
    final subtitleParts = <String>[
      if (period.isNotEmpty) period,
      if (executive?.planComparison != null)
        '计划达成 ${executive!.planComparison!.achievementRatePercent}%',
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.bar_chart_rounded),
          title: const Text('沙丘经营周报'),
          subtitle: Text(
            subtitleParts.isEmpty ? '查看周报' : subtitleParts.join(' · '),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (context) => Scaffold(
                appBar: AppBar(
                  leading: IconButton(
                    tooltip: '关闭周报',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                  actions: [
                    if (onForward != null)
                      IconButton(
                        tooltip: '转发周报',
                        onPressed: onForward,
                        icon: const Icon(
                          Icons.reply_rounded,
                          textDirection: TextDirection.rtl,
                        ),
                      ),
                  ],
                ),
                body: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: DunesWeeklyReportCard._reading(
                          markdown: markdown,
                          payload: payload,
                          onOpenDetail: onOpenDetail,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BossDepartmentFilterHost extends StatefulWidget {
  const _BossDepartmentFilterHost({
    required this.filterBarBuilder,
    required this.contentBuilder,
  });

  final Widget Function(
    BuildContext context,
    String? selected,
    ValueChanged<String?> onSelect,
    ScrollController scrollController,
  )
  filterBarBuilder;
  final Widget Function(BuildContext context, String? selected) contentBuilder;

  @override
  State<_BossDepartmentFilterHost> createState() =>
      _BossDepartmentFilterHostState();
}

class _BossDepartmentFilterHostState extends State<_BossDepartmentFilterHost> {
  String? _selected;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    // 首次布局完成后触发一次重建，让右侧渐隐悬浮箭头立即感知 maxScrollExtent。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.filterBarBuilder(
          context,
          _selected,
          (next) => setState(() => _selected = next),
          _scrollController,
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: KeyedSubtree(
            key: ValueKey(_selected ?? '__all__'),
            child: widget.contentBuilder(context, _selected),
          ),
        ),
      ],
    );
  }
}
