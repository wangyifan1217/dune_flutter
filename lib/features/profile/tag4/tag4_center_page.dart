import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_island.dart';
import '../../../core/theme/dunes_theme.dart';
import '../../auth/auth_session.dart';
import '../../shell/dunes_toast.dart';
import 'tag4_models.dart';

const List<FontFeature> _kTnum = <FontFeature>[FontFeature.tabularFigures()];

/// 标签四中心页：支持「员工本人 / 主管团队 / 老板·HR 全局」三个视角无缝切换，
/// 整合沙丘四维人才标签、月度工资结构明细、奖惩账本与组织效能看板。
class Tag4CenterPage extends StatefulWidget {
  const Tag4CenterPage({
    super.key,
    required this.session,
    required this.onBack,
  });

  final AuthSession session;
  final VoidCallback onBack;

  @override
  State<Tag4CenterPage> createState() => _Tag4CenterPageState();
}

class _Tag4CenterPageState extends State<Tag4CenterPage> {
  Tag4Perspective _perspective = Tag4Perspective.personal;
  String _monthKey = Tag4MockRepository.availableMonths.first;
  bool _masked = false;

  // 员工视角状态
  bool _salaryExpanded = true;
  int _rpFilter = 0; // 0=全部 1=奖励 2=惩戒
  final Set<String> _expandedRpIds = <String>{'rp-1'};

  // 主管视角状态
  int _teamFilter = 0; // 0=全部 1=高潜激励 2=需关注
  final Map<String, String> _decisionStates = <String, String>{};

  // 老板视角状态
  String? _selectedDeptName;

  Tag4MonthSnapshot get _data => Tag4MockRepository.load(
    monthKey: _monthKey,
    userName: widget.session.displayName ?? widget.session.phone,
  );

  void _toggleMask() {
    HapticFeedback.selectionClick();
    setState(() => _masked = !_masked);
  }

  void _selectPerspective(Tag4Perspective next) {
    if (_perspective == next) return;
    HapticFeedback.selectionClick();
    setState(() => _perspective = next);
  }

  Future<void> _copyExecutiveSummary(Tag4MonthSnapshot data) async {
    final text = StringBuffer()
      ..writeln('【沙丘 · 标签四月度汇报（${data.monthLabel}）】')
      ..writeln(
        '全员 ${data.companyHeadcount} 人 | 实发薪酬 ${formatTag4Currency(data.companyTotalPayroll, masked: false)}（环比 +${data.companyPayrollMom.toStringAsFixed(1)}%）| 人效产出比 ${data.companyEfficiencyRatio}',
      )
      ..writeln(
        '本月奖励总额 ${formatTag4Currency(data.companyRewardTotal, masked: false, showSign: true)} | 惩戒扣罚 ${formatTag4Currency(-data.companyPenaltyTotal, masked: false)}',
      )
      ..writeln('重点事项：');
    for (final alert in data.companyAlerts) {
      text.writeln('- [${alert.department}] ${alert.title}（${alert.amountLabel}）');
    }
    await Clipboard.setData(ClipboardData(text: text.toString()));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    showDunesToast(context, '已复制月度老板汇报摘要');
  }

  void _showMemberDetail(Tag4TeamMember member) {
    final isWide = MediaQuery.sizeOf(context).width >= 640;
    final content = _MemberDetailCard(
      member: member,
      masked: _masked,
      monthLabel: _data.monthLabel,
      onClose: () => Navigator.of(context).pop(),
    );
    if (isWide) {
      showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: content,
          ),
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => content,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pageBg = DunesColors.resolve(
      context,
      const Color(0xFFF5F3FA),
      role: DunesColorRole.surface,
    );
    final headerBg = DunesColors.resolve(
      context,
      const Color(0xFFFCFAFF),
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      const Color(0xFFE7E1F3),
      role: DunesColorRole.border,
    );
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);

    return ColoredBox(
      color: pageBg,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 顶部精细导航栏
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 14, 12),
              decoration: BoxDecoration(
                color: headerBg,
                border: Border(bottom: BorderSide(color: border, width: 0.8)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: '返回我的',
                        onPressed: widget.onBack,
                        icon: Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 18,
                          color: ink,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '标签四',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: ink,
                                height: 1.15,
                              ),
                            ),
                            Text(
                              '人才标签 · 工资核算 · 奖惩全景',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: sub,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // 月份切换胶囊
                      PopupMenuButton<String>(
                        tooltip: '切换月份',
                        onSelected: (m) {
                          HapticFeedback.selectionClick();
                          setState(() => _monthKey = m);
                        },
                        itemBuilder: (_) => <PopupMenuEntry<String>>[
                          for (final m in Tag4MockRepository.availableMonths)
                            PopupMenuItem<String>(
                              value: m,
                              child: Row(
                                children: [
                                  Text(m),
                                  if (m == _monthKey) ...[
                                    const Spacer(),
                                    const Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: DunesColors.brandPurple,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : DunesColors.brandPurpleSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.calendar_today_rounded,
                                size: 13,
                                color: isDark
                                    ? const Color(0xFFD2C2FF)
                                    : DunesColors.brandPurple,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _monthKey,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? Colors.white
                                      : DunesColors.brandPurpleDeep,
                                  fontFeatures: _kTnum,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: isDark
                                    ? Colors.white70
                                    : DunesColors.brandPurple,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: _masked ? '显示薪资金额' : '隐藏薪资金额',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _toggleMask,
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : const Color(0xFFF1EEF8),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              _masked
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 16,
                              color: ink,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // 三视角浮岛分段切换器
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: _PerspectiveSegmentedBar(
                        current: _perspective,
                        onSelect: _selectPerspective,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // 主内容滚动区
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 780;
                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      isWide ? 24 : 16,
                      16,
                      isWide ? 24 : 16,
                      36,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 960),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: KeyedSubtree(
                            key: ValueKey<String>(
                              '${_perspective.name}-$_monthKey',
                            ),
                            child: switch (_perspective) {
                              Tag4Perspective.personal => _buildPersonalView(
                                data,
                                isWide: isWide,
                              ),
                              Tag4Perspective.manager => _buildManagerView(
                                data,
                                isWide: isWide,
                              ),
                              Tag4Perspective.executive => _buildExecutiveView(
                                data,
                                isWide: isWide,
                              ),
                            },
                          ),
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
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 视角一：员工本人视角
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildPersonalView(Tag4MonthSnapshot data, {required bool isWide}) {
    final hero = _PersonalHeroCard(data: data, masked: _masked);
    final dimensions = _DimensionsCard(dimensions: data.dimensions);
    final salary = _SalaryBreakdownCard(
      data: data,
      masked: _masked,
      expanded: _salaryExpanded,
      onToggleExpanded: () =>
          setState(() => _salaryExpanded = !_salaryExpanded),
    );
    final rewards = _RewardPenaltyTimelineCard(
      records: data.rewardPenaltyRecords,
      masked: _masked,
      filter: _rpFilter,
      expandedIds: _expandedRpIds,
      onFilterChanged: (v) => setState(() => _rpFilter = v),
      onToggleRecord: (id) {
        setState(() {
          if (!_expandedRpIds.remove(id)) _expandedRpIds.add(id);
        });
      },
    );

    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          hero,
          const SizedBox(height: 14),
          dimensions,
          const SizedBox(height: 14),
          salary,
          const SizedBox(height: 14),
          rewards,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        hero,
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(flex: 5, child: dimensions),
            const SizedBox(width: 16),
            Expanded(flex: 6, child: salary),
          ],
        ),
        const SizedBox(height: 16),
        rewards,
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 视角二：主管团队视角
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildManagerView(Tag4MonthSnapshot data, {required bool isWide}) {
    final avgCoef = data.teamMembers.isEmpty
        ? 0.0
        : data.teamMembers.fold<double>(0, (s, m) => s + m.coefficient) /
              data.teamMembers.length;
    final teamRpNet = data.teamMembers.fold<double>(
      0,
      (s, m) => s + m.rewardPenaltyNet,
    );
    final filteredMembers = data.teamMembers.where((m) {
      if (_teamFilter == 1) return m.coefficient >= 1.15;
      if (_teamFilter == 2) return m.needsAttention;
      return true;
    }).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 团队 KPI 四格
        _KpiStrip(
          isWide: isWide,
          items: <_KpiTileData>[
            _KpiTileData(
              label: '团队人数',
              value: '${data.teamMembers.length} 人',
              sub: data.teamName,
              accent: DunesColors.brandPurple,
            ),
            _KpiTileData(
              label: '平均绩效系数',
              value: avgCoef.toStringAsFixed(2),
              sub: '高潜占比 50%',
              accent: const Color(0xFF3B6E96),
            ),
            _KpiTileData(
              label: '薪酬预算执行',
              value: '${(data.teamBudgetUsage * 100).toStringAsFixed(1)}%',
              sub: '处于健康区间',
              accent: const Color(0xFF2F8F7E),
            ),
            _KpiTileData(
              label: '团队奖惩净额',
              value: formatTag4Currency(
                teamRpNet,
                masked: _masked,
                showSign: true,
              ),
              sub: '激励占比 93%',
              accent: const Color(0xFFB07A2B),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // 待主管确认的奖惩提报
        _SectionCard(
          title: '待主管确认 · 奖惩提报',
          subtitle: '审批通过后自动计入当月标签四薪酬核算',
          trailing: _CountBadge(count: data.pendingDecisions.length),
          child: Column(
            children: <Widget>[
              for (var i = 0; i < data.pendingDecisions.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _PendingDecisionRow(
                  item: data.pendingDecisions[i],
                  masked: _masked,
                  decisionState: _decisionStates[data.pendingDecisions[i].id],
                  onApprove: () {
                    HapticFeedback.selectionClick();
                    setState(
                      () =>
                          _decisionStates[data.pendingDecisions[i].id] =
                              'approved',
                    );
                    showDunesToast(
                      context,
                      '已同意「${data.pendingDecisions[i].memberName}」的奖惩提报',
                    );
                  },
                  onReject: () {
                    HapticFeedback.selectionClick();
                    setState(
                      () =>
                          _decisionStates[data.pendingDecisions[i].id] =
                              'rejected',
                    );
                    showDunesToast(
                      context,
                      '已驳回「${data.pendingDecisions[i].memberName}」的提报',
                    );
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        // 团队成员标签与奖惩排行榜
        _SectionCard(
          title: '成员标签与奖惩画像',
          subtitle: '点击任意成员查看四维标签、工资与奖惩详情',
          trailing: _FilterChipRow(
            labels: const <String>['全部', '高潜激励', '需关注'],
            selectedIndex: _teamFilter,
            onSelect: (v) => setState(() => _teamFilter = v),
          ),
          child: Column(
            children: <Widget>[
              for (var i = 0; i < filteredMembers.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _TeamMemberRow(
                  member: filteredMembers[i],
                  masked: _masked,
                  onTap: () => _showMemberDetail(filteredMembers[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 视角三：老板 / HR 全局视角
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildExecutiveView(Tag4MonthSnapshot data, {required bool isWide}) {
    final maxDeptPayroll = data.departments.fold<double>(
      1,
      (m, d) => d.totalPayroll > m ? d.totalPayroll : m,
    );
    final selectedDept = _selectedDeptName == null
        ? null
        : data.departments
              .where((d) => d.name == _selectedDeptName)
              .firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _ExecutiveHeroCard(
          data: data,
          masked: _masked,
          onCopySummary: () => _copyExecutiveSummary(data),
        ),
        const SizedBox(height: 16),
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 6,
                child: _DepartmentPayrollCard(
                  departments: data.departments,
                  maxPayroll: maxDeptPayroll,
                  selectedName: _selectedDeptName,
                  masked: _masked,
                  onSelect: (name) => setState(
                    () =>
                        _selectedDeptName = _selectedDeptName == name
                            ? null
                            : name,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 5,
                child: _GradeDistributionCard(
                  buckets: data.gradeDistribution,
                  selectedDept: selectedDept,
                  masked: _masked,
                ),
              ),
            ],
          )
        else ...[
          _DepartmentPayrollCard(
            departments: data.departments,
            maxPayroll: maxDeptPayroll,
            selectedName: _selectedDeptName,
            masked: _masked,
            onSelect: (name) => setState(
              () =>
                  _selectedDeptName = _selectedDeptName == name ? null : name,
            ),
          ),
          const SizedBox(height: 14),
          _GradeDistributionCard(
            buckets: data.gradeDistribution,
            selectedDept: selectedDept,
            masked: _masked,
          ),
        ],
        const SizedBox(height: 16),
        _SectionCard(
          title: '公司级奖惩通报与风险预警',
          subtitle: '汇总本月重大现金嘉奖、流程红线扣罚与高潜调薪池',
          child: Column(
            children: <Widget>[
              for (var i = 0; i < data.companyAlerts.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _CompanyAlertRow(alert: data.companyAlerts[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 顶部三视角浮岛分段条
// ═════════════════════════════════════════════════════════════════════════════
class _PerspectiveSegmentedBar extends StatelessWidget {
  const _PerspectiveSegmentedBar({
    required this.current,
    required this.onSelect,
  });

  final Tag4Perspective current;
  final ValueChanged<Tag4Perspective> onSelect;

  static const _tabs = <(Tag4Perspective, String, IconData)>[
    (Tag4Perspective.personal, '员工本人', Icons.person_outline_rounded),
    (Tag4Perspective.manager, '主管团队', Icons.groups_outlined),
    (Tag4Perspective.executive, '老板 / HR 全局', Icons.public_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFEEEAF7),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: <Widget>[
          for (final (tab, label, icon) in _tabs)
            Expanded(
              child: GestureDetector(
                onTap: () => onSelect(tab),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    gradient: current == tab ? kDunesIslandPillGradient : null,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: current == tab ? kDunesIslandPillShadow : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 14.5,
                        color: current == tab
                            ? Colors.white
                            : (isDark
                                  ? Colors.white70
                                  : const Color(0xFF5D5674)),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: current == tab
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: current == tab
                                ? Colors.white
                                : (isDark
                                      ? Colors.white70
                                      : const Color(0xFF5D5674)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 员工视角组件
// ═════════════════════════════════════════════════════════════════════════════
class _PersonalHeroCard extends StatelessWidget {
  const _PersonalHeroCard({required this.data, required this.masked});

  final Tag4MonthSnapshot data;
  final bool masked;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF1D1732),
            Color(0xFF2D2156),
            Color(0xFF45327F),
          ],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: DunesColors.brandPurple.withValues(alpha: 0.24),
            blurRadius: 24,
            spreadRadius: -6,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                child: Text(
                  data.userName.characters.first,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.userName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.userTitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3C677).withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: const Color(0xFFF3C677).withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  '${data.grade} 档 · ${data.coefficient.toStringAsFixed(2)}x',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFF8DB9F),
                    fontFeatures: _kTnum,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: <Widget>[
              _HeroStat(
                label: '${data.monthLabel} 实发薪资',
                value: formatTag4Currency(data.netSalary, masked: masked),
                large: true,
              ),
              _HeroStat(
                label: '奖惩净额',
                value: formatTag4Currency(
                  data.rewardPenaltyNet,
                  masked: masked,
                  showSign: true,
                ),
                valueColor: const Color(0xFF7CE8AE),
              ),
              _HeroStat(
                label: '任务按期率',
                value: '${data.taskOnTimeRate}%',
              ),
              _HeroStat(
                label: '全勤出勤率',
                value: '${data.attendanceRate}%',
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final tag in data.personalTags)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '# $tag',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFE7DEFF),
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

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.label,
    required this.value,
    this.large = false,
    this.valueColor = Colors.white,
  });

  final String label;
  final String value;
  final bool large;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            color: Colors.white.withValues(alpha: 0.64),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: large ? 26 : 18,
            fontWeight: FontWeight.w700,
            color: valueColor,
            fontFeatures: _kTnum,
            height: 1.15,
          ),
        ),
      ],
    );
  }
}

class _DimensionsCard extends StatelessWidget {
  const _DimensionsCard({required this.dimensions});

  final List<Tag4DimensionScore> dimensions;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF6B6680);

    return _SectionCard(
      title: '沙丘四维标签画像',
      subtitle: '结合任务交付、协同审批、知识沉淀与 AI 提效自动聚合',
      child: Column(
        children: <Widget>[
          for (var i = 0; i < dimensions.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      dimensions[i].name,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${dimensions[i].score} 分',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: dimensions[i].color,
                        fontFeatures: _kTnum,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (dimensions[i].score / 100).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: dimensions[i].color.withValues(
                      alpha: isDark ? 0.18 : 0.12,
                    ),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      dimensions[i].color,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  dimensions[i].hint,
                  style: TextStyle(fontSize: 11.5, color: sub),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SalaryBreakdownCard extends StatelessWidget {
  const _SalaryBreakdownCard({
    required this.data,
    required this.masked,
    required this.expanded,
    required this.onToggleExpanded,
  });

  final Tag4MonthSnapshot data;
  final bool masked;
  final bool expanded;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF6B6680);
    final incomeItems = data.salaryItems
        .where((i) => !i.isDeduction)
        .toList(growable: false);
    final deductionItems = data.salaryItems
        .where((i) => i.isDeduction)
        .toList(growable: false);
    final totalIncome = incomeItems.fold<double>(0, (s, i) => s + i.amount);

    return _SectionCard(
      title: '本月工资明细',
      subtitle: data.payrollStatus,
      trailing: TextButton.icon(
        onPressed: onToggleExpanded,
        icon: Icon(
          expanded
              ? Icons.keyboard_arrow_up_rounded
              : Icons.keyboard_arrow_down_rounded,
          size: 16,
        ),
        label: Text(expanded ? '收起明细' : '展开明细'),
        style: TextButton.styleFrom(
          foregroundColor: DunesColors.brandPurple,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 堆叠结构比例条
          if (totalIncome > 0) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: SizedBox(
                height: 9,
                child: Row(
                  children: <Widget>[
                    for (final item in incomeItems)
                      Expanded(
                        flex: (item.amount / totalIncome * 1000)
                            .round()
                            .clamp(1, 1000),
                        child: Container(
                          color: item.accentColor ?? DunesColors.brandPurple,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (expanded) ...[
            for (final item in incomeItems)
              _SalaryLineRow(item: item, masked: masked, ink: ink, sub: sub),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Divider(
                height: 1,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFFEEE9F7),
              ),
            ),
            for (final item in deductionItems)
              _SalaryLineRow(item: item, masked: masked, ink: ink, sub: sub),
            const SizedBox(height: 10),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isDark
                  ? DunesColors.brandPurple.withValues(alpha: 0.16)
                  : const Color(0xFFF6F2FD),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Text(
                  '实发合计',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '应发 ${formatTag4Currency(data.grossSalary, masked: masked)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: sub,
                    fontFeatures: _kTnum,
                  ),
                ),
                const Spacer(),
                Text(
                  formatTag4Currency(data.netSalary, masked: masked),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: isDark
                        ? const Color(0xFFD6C4FF)
                        : DunesColors.brandPurpleDeep,
                    fontFeatures: _kTnum,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SalaryLineRow extends StatelessWidget {
  const _SalaryLineRow({
    required this.item,
    required this.masked,
    required this.ink,
    required this.sub,
  });

  final Tag4SalaryItem item;
  final bool masked;
  final Color ink;
  final Color sub;

  @override
  Widget build(BuildContext context) {
    final amountColor = item.isDeduction ? const Color(0xFFC2453A) : ink;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!item.isDeduction)
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(top: 5, right: 8),
              decoration: BoxDecoration(
                color: item.accentColor ?? DunesColors.brandPurple,
                shape: BoxShape.circle,
              ),
            )
          else
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(top: 5, right: 8),
              decoration: const BoxDecoration(
                color: Color(0xFFC2453A),
                shape: BoxShape.circle,
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: ink,
                  ),
                ),
                Text(
                  item.note,
                  style: TextStyle(fontSize: 11, color: sub),
                ),
              ],
            ),
          ),
          Text(
            formatTag4Currency(
              item.isDeduction ? -item.amount : item.amount,
              masked: masked,
              showSign: !item.isDeduction,
            ),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: amountColor,
              fontFeatures: _kTnum,
            ),
          ),
        ],
      ),
    );
  }
}

class _RewardPenaltyTimelineCard extends StatelessWidget {
  const _RewardPenaltyTimelineCard({
    required this.records,
    required this.masked,
    required this.filter,
    required this.expandedIds,
    required this.onFilterChanged,
    required this.onToggleRecord,
  });

  final List<Tag4RewardPenaltyRecord> records;
  final bool masked;
  final int filter;
  final Set<String> expandedIds;
  final ValueChanged<int> onFilterChanged;
  final ValueChanged<String> onToggleRecord;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF6B6680);
    final filtered = records.where((r) {
      if (filter == 1) return r.kind == RewardPenaltyKind.reward;
      if (filter == 2) return r.kind == RewardPenaltyKind.penalty;
      return true;
    }).toList(growable: false);

    return _SectionCard(
      title: '工资奖惩记录',
      subtitle: '与沙丘任务、知识库及审批单据自动关联，点击条目可查看详情',
      trailing: _FilterChipRow(
        labels: const <String>['全部', '奖励', '惩戒'],
        selectedIndex: filter,
        onSelect: onFilterChanged,
      ),
      child: filtered.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  '本月暂无该分类下的奖惩记录',
                  style: TextStyle(fontSize: 12.5, color: sub),
                ),
              ),
            )
          : Column(
              children: <Widget>[
                for (var i = 0; i < filtered.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _buildRecordTile(
                    context,
                    filtered[i],
                    expanded: expandedIds.contains(filtered[i].id),
                    isDark: isDark,
                    ink: ink,
                    sub: sub,
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildRecordTile(
    BuildContext context,
    Tag4RewardPenaltyRecord r, {
    required bool expanded,
    required bool isDark,
    required Color ink,
    required Color sub,
  }) {
    final isReward = r.kind == RewardPenaltyKind.reward;
    final accent = isReward ? const Color(0xFF22A06B) : const Color(0xFFC2453A);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => onToggleRecord(r.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.04)
              : const Color(0xFFFAF8FD),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: accent.withValues(alpha: expanded ? 0.32 : 0.16),
            width: 0.85,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    isReward
                        ? Icons.emoji_events_rounded
                        : Icons.gavel_rounded,
                    size: 16,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${r.date} · ${r.category} · ${r.refCode}',
                        style: TextStyle(
                          fontSize: 11,
                          color: sub,
                          fontFeatures: _kTnum,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatTag4Currency(
                    isReward ? r.amount : -r.amount,
                    masked: masked,
                    showSign: true,
                  ),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: accent,
                    fontFeatures: _kTnum,
                  ),
                ),
              ],
            ),
            if (expanded) ...[
              const SizedBox(height: 10),
              Text(
                r.detail,
                style: TextStyle(fontSize: 12, color: sub, height: 1.45),
              ),
              const SizedBox(height: 6),
              Text(
                '核定来源：${r.issuer}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: accent,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 主管视角组件
// ═════════════════════════════════════════════════════════════════════════════
class _PendingDecisionRow extends StatelessWidget {
  const _PendingDecisionRow({
    required this.item,
    required this.masked,
    required this.decisionState,
    required this.onApprove,
    required this.onReject,
  });

  final Tag4PendingDecision item;
  final bool masked;
  final String? decisionState;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);
    final isReward = item.kind == RewardPenaltyKind.reward;
    final accent = isReward ? const Color(0xFF22A06B) : const Color(0xFFC2453A);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : const Color(0xFFFAF8FD),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.20), width: 0.85),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  item.memberName,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
              ),
              Text(
                formatTag4Currency(
                  isReward ? item.amount : -item.amount,
                  masked: masked,
                  showSign: true,
                ),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: accent,
                  fontFeatures: _kTnum,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item.reason,
            style: TextStyle(fontSize: 12, color: sub, height: 1.4),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '提交时间：${item.submittedAt}',
                style: TextStyle(fontSize: 11, color: sub),
              ),
              const Spacer(),
              if (decisionState == 'approved')
                const _StatusPill(
                  label: '已同意提报',
                  color: Color(0xFF22A06B),
                )
              else if (decisionState == 'rejected')
                const _StatusPill(
                  label: '已驳回',
                  color: Color(0xFFC2453A),
                )
              else ...[
                OutlinedButton(
                  onPressed: onReject,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: sub,
                    side: BorderSide(color: sub.withValues(alpha: 0.3)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 30),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('驳回'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: onApprove,
                  style: FilledButton.styleFrom(
                    backgroundColor: DunesColors.brandPurple,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 30),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('同意提报'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _TeamMemberRow extends StatelessWidget {
  const _TeamMemberRow({
    required this.member,
    required this.masked,
    required this.onTap,
  });

  final Tag4TeamMember member;
  final bool masked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);
    final rpColor = member.rewardPenaltyNet > 0
        ? const Color(0xFF22A06B)
        : (member.rewardPenaltyNet < 0 ? const Color(0xFFC2453A) : sub);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.04)
              : const Color(0xFFFAF8FD),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: member.needsAttention
                ? const Color(0xFFC2453A).withValues(alpha: 0.28)
                : (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : const Color(0xFFEAE4F6)),
            width: 0.85,
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: member.needsAttention
                  ? const Color(0xFFC2453A).withValues(alpha: 0.14)
                  : DunesColors.brandPurple.withValues(alpha: 0.14),
              child: Text(
                member.name.characters.first,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: member.needsAttention
                      ? const Color(0xFFC2453A)
                      : DunesColors.brandPurple,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        member.name,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        member.role,
                        style: TextStyle(fontSize: 11.5, color: sub),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: <Widget>[
                      for (final tag in member.tags)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: member.needsAttention
                                ? const Color(0xFFC2453A).withValues(alpha: 0.1)
                                : DunesColors.brandPurple.withValues(
                                    alpha: 0.1,
                                  ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: member.needsAttention
                                  ? const Color(0xFFC2453A)
                                  : (isDark
                                        ? const Color(0xFFD2C2FF)
                                        : DunesColors.brandPurple),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${member.grade} · ${member.coefficient.toStringAsFixed(2)}x',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                    fontFeatures: _kTnum,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '奖惩 ${formatTag4Currency(member.rewardPenaltyNet, masked: masked, showSign: true)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: rpColor,
                    fontFeatures: _kTnum,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 18, color: sub),
          ],
        ),
      ),
    );
  }
}

class _MemberDetailCard extends StatelessWidget {
  const _MemberDetailCard({
    required this.member,
    required this.masked,
    required this.monthLabel,
    required this.onClose,
  });

  final Tag4TeamMember member;
  final bool masked;
  final String monthLabel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1A1728) : Colors.white;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: DunesColors.brandPurple.withValues(
                    alpha: 0.16,
                  ),
                  child: Text(
                    member.name.characters.first,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.brandPurple,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${member.name} · ${member.role}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                      Text(
                        '$monthLabel 个人标签四详情',
                        style: TextStyle(fontSize: 12, color: sub),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onClose,
                  icon: Icon(Icons.close_rounded, size: 19, color: sub),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _MiniBox(
                    label: '绩效等级',
                    value:
                        '${member.grade} (${member.coefficient.toStringAsFixed(2)}x)',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MiniBox(
                    label: '本月实发',
                    value: formatTag4Currency(
                      member.netSalary,
                      masked: masked,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MiniBox(
                    label: '按期率',
                    value: '${member.onTimeRate}%',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              '综合评价',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              member.highlight,
              style: TextStyle(fontSize: 12.5, color: sub, height: 1.45),
            ),
            const SizedBox(height: 10),
            Text(
              '近期奖惩：${member.recentRecord}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: DunesColors.brandPurple,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBox extends StatelessWidget {
  const _MiniBox({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFF6F3FC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isDark ? Colors.white60 : const Color(0xFF6B6680),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : const Color(0xFF1D1B29),
              fontFeatures: _kTnum,
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 老板 / HR 全局视角组件
// ═════════════════════════════════════════════════════════════════════════════
class _ExecutiveHeroCard extends StatelessWidget {
  const _ExecutiveHeroCard({
    required this.data,
    required this.masked,
    required this.onCopySummary,
  });

  final Tag4MonthSnapshot data;
  final bool masked;
  final VoidCallback onCopySummary;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF171427),
            Color(0xFF282048),
            Color(0xFF3A2C6B),
          ],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: DunesColors.brandPurple.withValues(alpha: 0.24),
            blurRadius: 24,
            spreadRadius: -6,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '全公司薪酬与奖惩全景',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '老板 / HR 全局视角 · 人效、薪酬盘子与组织奖惩分布',
                      style: TextStyle(fontSize: 12, color: Color(0xFFC5BFE0)),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: onCopySummary,
                icon: const Icon(Icons.copy_all_rounded, size: 15),
                label: const Text('复制汇报摘要'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.16),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: <Widget>[
              _HeroStat(
                label: '${data.monthLabel} 全员实发总额（${data.companyHeadcount}人）',
                value: formatTag4Currency(
                  data.companyTotalPayroll,
                  masked: masked,
                ),
                large: true,
              ),
              _HeroStat(
                label: '环比变动',
                value: '+${data.companyPayrollMom.toStringAsFixed(1)}%',
                valueColor: const Color(0xFFF6D596),
              ),
              _HeroStat(
                label: '人效产出比',
                value: data.companyEfficiencyRatio,
                valueColor: const Color(0xFFD6C4FF),
              ),
              _HeroStat(
                label: '本月总奖励 / 总扣罚',
                value:
                    '${formatTag4Currency(data.companyRewardTotal, masked: masked, showSign: true)} / ${formatTag4Currency(-data.companyPenaltyTotal, masked: masked)}',
                valueColor: const Color(0xFF7CE8AE),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DepartmentPayrollCard extends StatelessWidget {
  const _DepartmentPayrollCard({
    required this.departments,
    required this.maxPayroll,
    required this.selectedName,
    required this.masked,
    required this.onSelect,
  });

  final List<Tag4DepartmentSummary> departments;
  final double maxPayroll;
  final String? selectedName;
  final bool masked;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF6B6680);

    return _SectionCard(
      title: '各部门薪酬与奖惩对比',
      subtitle: '点击部门可高亮查看右侧对应摘要',
      child: Column(
        children: <Widget>[
          for (var i = 0; i < departments.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onSelect(departments[i].name),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: selectedName == departments[i].name
                      ? departments[i].color.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selectedName == departments[i].name
                        ? departments[i].color.withValues(alpha: 0.45)
                        : Colors.transparent,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          departments[i].name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${departments[i].headcount}人 · 均系 ${departments[i].avgCoefficient.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: sub,
                            fontFeatures: _kTnum,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          formatTag4Currency(
                            departments[i].totalPayroll,
                            masked: masked,
                          ),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            fontFeatures: _kTnum,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (departments[i].totalPayroll / maxPayroll).clamp(
                          0.05,
                          1.0,
                        ),
                        minHeight: 7,
                        backgroundColor: departments[i].color.withValues(
                          alpha: 0.12,
                        ),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          departments[i].color,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          '标签：#${departments[i].topTag}',
                          style: TextStyle(fontSize: 11, color: sub),
                        ),
                        const Spacer(),
                        Text(
                          '奖惩净额 ${formatTag4Currency(departments[i].netRewardPenalty, masked: masked, showSign: true)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF22A06B),
                            fontFeatures: _kTnum,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GradeDistributionCard extends StatelessWidget {
  const _GradeDistributionCard({
    required this.buckets,
    required this.selectedDept,
    required this.masked,
  });

  final List<Tag4GradeBucket> buckets;
  final Tag4DepartmentSummary? selectedDept;
  final bool masked;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF6B6680);

    return _SectionCard(
      title: selectedDept == null
          ? '全公司绩效档位分布'
          : '${selectedDept!.name} · 部门摘要',
      subtitle: selectedDept == null
          ? '按 S / A+ / A / B+ / B / C 统计人数占比'
          : '人数 ${selectedDept!.headcount} 人 · 均薪 ${formatTag4Currency(selectedDept!.totalPayroll / selectedDept!.headcount, masked: masked)}',
      child: Column(
        children: <Widget>[
          for (var i = 0; i < buckets.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 58,
                  child: Text(
                    buckets[i].grade,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: buckets[i].color,
                    ),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: buckets[i].ratio.clamp(0.02, 1.0),
                      minHeight: 8,
                      backgroundColor: buckets[i].color.withValues(alpha: 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        buckets[i].color,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 68,
                  child: Text(
                    '${buckets[i].count}人 (${(buckets[i].ratio * 100).round()}%)',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: sub,
                      fontFeatures: _kTnum,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (selectedDept != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: selectedDept!.color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${selectedDept!.name}本月奖励 ${formatTag4Currency(selectedDept!.rewardTotal, masked: masked, showSign: true)}，扣罚 ${formatTag4Currency(-selectedDept!.penaltyTotal, masked: masked)}，高频标签「${selectedDept!.topTag}」。',
                style: TextStyle(fontSize: 12, color: ink, height: 1.4),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CompanyAlertRow extends StatelessWidget {
  const _CompanyAlertRow({required this.alert});

  final Tag4CompanyAlert alert;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);
    final accent = alert.isPositive
        ? const Color(0xFF22A06B)
        : const Color(0xFFC2453A);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : const Color(0xFFFAF8FD),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.22), width: 0.85),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Icon(
              alert.isPositive
                  ? Icons.campaign_rounded
                  : Icons.warning_amber_rounded,
              size: 16,
              color: accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        alert.title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _StatusPill(label: alert.amountLabel, color: accent),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${alert.department} · ${alert.summary}',
                  style: TextStyle(fontSize: 12, color: sub, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// 通用精雕组件
// ═════════════════════════════════════════════════════════════════════════════
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1E1B2B) : Colors.white;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE9E3F5);
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF6B6680);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border, width: 0.85),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x0A1D1B29),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(fontSize: 11.5, color: sub),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _KpiTileData {
  const _KpiTileData({
    required this.label,
    required this.value,
    required this.sub,
    required this.accent,
  });

  final String label;
  final String value;
  final String sub;
  final Color accent;
}

class _KpiStrip extends StatelessWidget {
  const _KpiStrip({required this.items, required this.isWide});

  final List<_KpiTileData> items;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1E1B2B) : Colors.white;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE9E3F5);

    Widget tile(_KpiTileData d) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border, width: 0.85),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            d.label,
            style: TextStyle(
              fontSize: 11.5,
              color: isDark ? Colors.white60 : const Color(0xFF6B6680),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            d.value,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: d.accent,
              fontFeatures: _kTnum,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            d.sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: isDark ? Colors.white54 : const Color(0xFF8A849E),
            ),
          ),
        ],
      ),
    );

    if (isWide) {
      return Row(
        children: <Widget>[
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: tile(items[i])),
          ],
        ],
      );
    }
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: tile(items[0])),
            const SizedBox(width: 10),
            Expanded(child: tile(items[1])),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(child: tile(items[2])),
            const SizedBox(width: 10),
            Expanded(child: tile(items[3])),
          ],
        ),
      ],
    );
  }
}

class _FilterChipRow extends StatelessWidget {
  const _FilterChipRow({
    required this.labels,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Wrap(
      spacing: 6,
      children: <Widget>[
        for (var i = 0; i < labels.length; i++)
          GestureDetector(
            onTap: () => onSelect(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: selectedIndex == i
                    ? DunesColors.brandPurple
                    : (isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : const Color(0xFFF1EEF8)),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                labels[i],
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selectedIndex == i
                      ? Colors.white
                      : (isDark ? Colors.white70 : const Color(0xFF5D5674)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: DunesColors.brandPurpleSoft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '$count 项待处理',
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: DunesColors.brandPurple,
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: _kTnum,
        ),
      ),
    );
  }
}
