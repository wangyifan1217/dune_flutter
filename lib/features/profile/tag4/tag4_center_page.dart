import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_island.dart';
import '../../../core/theme/dunes_theme.dart';
import '../../../core/widgets/dunes_month_picker.dart';
import '../../auth/auth_session.dart';
import '../../chat/user_avatar_widget.dart';
import '../../conversation/conversation_service.dart';
import '../../shell/dunes_toast.dart';
import 'tag4_models.dart';
import 'tag4_service.dart';
import 'tag4_visualizations.dart';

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
  late final Tag4Service _service;
  late final ConversationService _avatarService;
  Tag4Perspective _perspective = Tag4Perspective.personal;
  late String _monthKey;
  bool _masked = true;
  bool _loading = true;
  Tag4MonthSnapshot? _liveSnapshot;

  // 员工视角状态
  bool _salaryExpanded = true;
  int _rpFilter = 0; // 0=全部 1=奖励 2=惩戒
  final Set<String> _expandedRpIds = <String>{};

  // 主管视角状态
  int _teamFilter = 0; // 0=全部 1=高潜激励 2=需关注
  final Map<String, String> _decisionStates = <String, String>{};

  // 老板 / 主管通用搜索与聚焦状态
  String? _selectedDeptName;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _service = Tag4Service(widget.session);
    _avatarService = ConversationService(session: widget.session);
    final now = DateTime.now();
    _monthKey = _formatMonthKey(DateTime(now.year, now.month));
    _loadMonth(_monthKey);
  }

  static String _formatMonthKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}';

  DateTime _currentMonthDate() {
    final parts = _monthKey.split('-');
    if (parts.length == 2) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null && m >= 1 && m <= 12) {
        return DateTime(y, m);
      }
    }
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  bool get _canStepNextMonth {
    final cur = _currentMonthDate();
    final now = DateTime.now();
    return cur.year < now.year ||
        (cur.year == now.year && cur.month < now.month);
  }

  void _stepMonth(int delta) {
    final cur = _currentMonthDate();
    final next = DateTime(cur.year, cur.month + delta);
    final now = DateTime.now();
    final maxMonth = DateTime(now.year, now.month);
    final minMonth = DateTime(2023, 1);
    if (next.isAfter(maxMonth) || next.isBefore(minMonth)) return;
    HapticFeedback.selectionClick();
    _loadMonth(_formatMonthKey(next));
  }

  Future<void> _openMonthPicker() async {
    final now = DateTime.now();
    final picked = await showDunesMonthPicker(
      context: context,
      initialMonth: _currentMonthDate(),
      firstMonth: DateTime(2023, 1),
      lastMonth: DateTime(now.year, now.month),
      title: '选择标签四月份',
      accent: DunesColors.brandPurple,
    );
    if (picked == null || !mounted) return;
    final nextKey = _formatMonthKey(picked);
    if (nextKey == _monthKey) return;
    HapticFeedback.selectionClick();
    _loadMonth(nextKey);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMonth(String monthKey, {bool showToast = false}) async {
    setState(() {
      _monthKey = monthKey;
      _loading = true;
    });
    try {
      final snap = await _service.loadMonth(monthKey: monthKey);
      if (!mounted || _monthKey != monthKey) return;
      setState(() {
        _liveSnapshot = snap;
        _loading = false;
        if (!snap.access.allows(_perspective)) {
          _perspective = snap.access.allowedPerspectives.isNotEmpty
              ? snap.access.allowedPerspectives.first
              : Tag4Perspective.personal;
        }
      });
      if (showToast) {
        showDunesToast(context, '已刷新 ${snap.monthLabel} 实时数据');
      }
    } catch (_) {
      if (!mounted || _monthKey != monthKey) return;
      setState(() => _loading = false);
      if (showToast) {
        showDunesToast(context, '刷新失败，请稍后重试');
      }
    }
  }

  Tag4MonthSnapshot get _data =>
      _liveSnapshot ??
      Tag4MonthSnapshot(
        monthKey: _monthKey,
        monthLabel: _monthKey,
        totalDays: 30,
        todayDay: DateTime.now().day.clamp(1, 30),
        isLiveData: true,
        hasPayrollData: false,
        loadedSources: const <String>[],
        userName: (widget.session.displayName ?? '').trim().isNotEmpty
            ? widget.session.displayName!.trim()
            : widget.session.phone,
        userTitle: widget.session.departmentName.isNotEmpty
            ? widget.session.departmentName
            : '沙丘组织成员',
        grade: '待评',
        coefficient: 1.0,
        grossSalary: 0,
        netSalary: 0,
        rewardPenaltyNet: 0,
        payrollStatus: '正在同步沙丘实时数据...',
        taskOnTimeRate: 100,
        personalTags: const <String>['同步中'],
        dimensions: const <Tag4DimensionScore>[
          Tag4DimensionScore(
            name: '任务交付力',
            score: 80,
            hint: '正在拉取千机任务数据...',
            color: Color(0xFF7B5CD8),
          ),
          Tag4DimensionScore(
            name: '协同响应力',
            score: 80,
            hint: '正在拉取审批协同数据...',
            color: Color(0xFF3B6E96),
          ),
          Tag4DimensionScore(
            name: '知识沉淀力',
            score: 80,
            hint: '正在拉取知识库数据...',
            color: Color(0xFF2F8F7E),
          ),
          Tag4DimensionScore(
            name: 'AI 提效力',
            score: 80,
            hint: '正在拉取会议与 AI 数据...',
            color: Color(0xFFB07A2B),
          ),
        ],
        salaryItems: const <Tag4SalaryItem>[],
        rewardPenaltyRecords: const <Tag4RewardPenaltyRecord>[],
        personalGantt: const <Tag4GanttItem>[],
        teamName: '我的团队',
        teamBudgetUsage: 0,
        teamMembers: const <Tag4TeamMember>[],
        pendingDecisions: const <Tag4PendingDecision>[],
        teamGantt: const <Tag4GanttItem>[],
        companyTotalPayroll: 0,
        companyPayrollMom: 0,
        companyHeadcount: 0,
        companyRewardTotal: 0,
        companyPenaltyTotal: 0,
        companyEfficiencyRatio: '--',
        departments: const <Tag4DepartmentSummary>[],
        gradeDistribution: const <Tag4GradeBucket>[],
        companyAlerts: const <Tag4CompanyAlert>[],
        companyGantt: const <Tag4GanttItem>[],
        companyDirectory: const <Tag4TeamMember>[],
      );

  Tag4Access get _access =>
      _liveSnapshot?.access ?? Tag4Service.resolveSessionAccess(widget.session);

  void _toggleMask() {
    HapticFeedback.selectionClick();
    setState(() => _masked = !_masked);
  }

  void _selectPerspective(Tag4Perspective next) {
    if (_perspective == next || !_access.allows(next)) return;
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
      avatarService: _avatarService,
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
                        child: Text(
                          '标签四',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            height: 1.15,
                          ),
                        ),
                      ),
                      // 月份步进与原生年月选择器（对齐沙丘全局 DunesMonthPicker）
                      Container(
                        height: 32,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : DunesColors.brandPurpleSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            InkWell(
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(10),
                              ),
                              onTap: () => _stepMonth(-1),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 6,
                                ),
                                child: Icon(
                                  Icons.chevron_left_rounded,
                                  size: 16,
                                  color: isDark
                                      ? Colors.white70
                                      : DunesColors.brandPurple,
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: _openMonthPicker,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      Icons.calendar_today_rounded,
                                      size: 12.5,
                                      color: isDark
                                          ? const Color(0xFFD2C2FF)
                                          : DunesColors.brandPurple,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      _monthKey,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: isDark
                                            ? Colors.white
                                            : DunesColors.brandPurpleDeep,
                                        fontFeatures: _kTnum,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: const BorderRadius.horizontal(
                                right: Radius.circular(10),
                              ),
                              onTap: _canStepNextMonth
                                  ? () => _stepMonth(1)
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 6,
                                ),
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: _canStepNextMonth
                                      ? (isDark
                                            ? Colors.white70
                                            : DunesColors.brandPurple)
                                      : sub.withValues(alpha: 0.35),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: '刷新实时数据',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _loading
                              ? null
                              : () {
                                  HapticFeedback.selectionClick();
                                  _loadMonth(_monthKey, showToast: true);
                                },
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
                              Icons.refresh_rounded,
                              size: 16,
                              color: _loading ? sub : ink,
                            ),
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
                  if (_access.allowedPerspectives.length > 1) ...[
                    const SizedBox(height: 10),
                    // 按权限动态展示视角浮岛分段切换器（普通员工仅看本人时自动隐藏）
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: _PerspectiveSegmentedBar(
                          current: _perspective,
                          allowedPerspectives: _access.allowedPerspectives,
                          onSelect: _selectPerspective,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_loading)
              const LinearProgressIndicator(
                minHeight: 2,
                color: DunesColors.brandPurple,
                backgroundColor: Color(0xFFEDE7FA),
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
                              '${(_access.allows(_perspective) ? _perspective : Tag4Perspective.personal).name}-$_monthKey',
                            ),
                            child: switch (_access.allows(_perspective)
                                ? _perspective
                                : Tag4Perspective.personal) {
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
    final hero = _PersonalHeroCard(
      data: data,
      masked: _masked,
      session: widget.session,
      avatarService: _avatarService,
    );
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

    final gantt = Tag4GanttChart(
      title: '本月交付与奖惩甘特轴',
      subtitle: '结合沙丘任务周期与奖惩触发节点，点击任意甘特条查看关联依据',
      items: data.personalGantt,
      totalDays: data.totalDays,
      todayDay: data.todayDay,
      masked: _masked,
    );

    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Tag4StaggerReveal(index: 0, child: hero),
          const SizedBox(height: 14),
          Tag4StaggerReveal(index: 1, child: gantt),
          const SizedBox(height: 14),
          Tag4StaggerReveal(index: 2, child: dimensions),
          const SizedBox(height: 14),
          Tag4StaggerReveal(index: 3, child: salary),
          const SizedBox(height: 14),
          Tag4StaggerReveal(index: 4, child: rewards),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Tag4StaggerReveal(index: 0, child: hero),
        const SizedBox(height: 16),
        Tag4StaggerReveal(index: 1, child: gantt),
        const SizedBox(height: 16),
        Tag4StaggerReveal(
          index: 2,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(flex: 5, child: dimensions),
                const SizedBox(width: 16),
                Expanded(flex: 6, child: salary),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Tag4StaggerReveal(index: 3, child: rewards),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 视角二：主管团队视角
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildManagerView(Tag4MonthSnapshot data, {required bool isWide}) {
    final q = _searchQuery.trim().toLowerCase();
    final avgCoef = data.teamMembers.isEmpty
        ? 0.0
        : data.teamMembers.fold<double>(0, (s, m) => s + m.coefficient) /
              data.teamMembers.length;
    final teamRpNet = data.teamMembers.fold<double>(
      0,
      (s, m) => s + m.rewardPenaltyNet,
    );
    final filteredMembers = data.teamMembers.where((m) {
      if (_teamFilter == 1 && m.coefficient < 1.15) return false;
      if (_teamFilter == 2 && !m.needsAttention) return false;
      if (q.isNotEmpty) {
        final hay =
            '${m.name} ${m.role} ${m.department} ${m.grade} ${m.tags.join(' ')}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList(growable: false);
    final filteredGantt = q.isEmpty
        ? data.teamGantt
        : data.teamGantt.where((g) {
            final hay = '${g.title} ${g.ownerLabel} ${g.detail}'.toLowerCase();
            return hay.contains(q);
          }).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 高阶检索栏：按成员姓名 / 岗位 / 标签 / 部门即时定位
        Tag4StaggerReveal(
          index: 0,
          child: _Tag4SpotlightSearchBar(
            controller: _searchController,
            query: _searchQuery,
            placeholder: _access.canViewExecutive
                ? '搜索团队成员姓名、岗位、标签，或跨部门检索人员...'
                : '搜索团队成员姓名、岗位或标签...',
            departments: _access.canViewExecutive
                ? data.departments
                : const <Tag4DepartmentSummary>[],
            allMembers: _access.canViewExecutive
                ? data.companyDirectory
                : data.teamMembers,
            selectedDeptName: _selectedDeptName,
            masked: _masked,
            avatarService: _avatarService,
            showDepartmentChips: false,
            onQueryChanged: (v) => setState(() => _searchQuery = v),
            onSelectDept: (name) {
              if (!_access.canViewExecutive) return;
              setState(() {
                _selectedDeptName = name;
                _perspective = Tag4Perspective.executive;
              });
            },
            onSelectMember: _showMemberDetail,
          ),
        ),
        const SizedBox(height: 14),
        // 团队 KPI 四格
        Tag4StaggerReveal(
          index: 0,
          child: _KpiStrip(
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
        ),
        const SizedBox(height: 16),
        // 团队排期与负荷甘特图
        Tag4StaggerReveal(
          index: 1,
          child: Tag4GanttChart(
            title: q.isEmpty ? '团队排期与负荷甘特图' : '团队排期甘特图 · 已筛选 "${_searchQuery.trim()}"',
            subtitle: '按成员并行展示当月主线任务、负荷率与奖惩节点，便于及时平衡资源',
            items: filteredGantt.isEmpty ? data.teamGantt : filteredGantt,
            totalDays: data.totalDays,
            todayDay: data.todayDay,
            masked: _masked,
          ),
        ),
        const SizedBox(height: 16),
        // 待主管确认的奖惩提报
        Tag4StaggerReveal(
          index: 2,
          child: _SectionCard(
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
        ),
        const SizedBox(height: 16),
        // 团队成员标签与奖惩排行榜（分页紧凑网格 + 真实头像）
        Tag4StaggerReveal(
          index: 3,
          child: _SectionCard(
            title: '成员标签与奖惩画像',
            subtitle: '点击任意成员查看四维雷达、工资与奖惩详情',
            trailing: _FilterChipRow(
              labels: const <String>['全部', '高潜激励', '需关注'],
              selectedIndex: _teamFilter,
              onSelect: (v) => setState(() => _teamFilter = v),
            ),
            child: _PaginatedMemberDirectory(
              members: filteredMembers,
              masked: _masked,
              isWide: isWide,
              avatarService: _avatarService,
              emptyText: '暂无符合条件的团队成员',
              onTapMember: _showMemberDetail,
            ),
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
    final q = _searchQuery.trim().toLowerCase();
    final scopedMembers = data.companyDirectory.where((m) {
      if (selectedDept != null && m.department != selectedDept.name) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${m.name} ${m.role} ${m.department} ${m.grade} ${m.tags.join(' ')}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 老板 / HR 组织全局搜索与部门聚焦栏
        Tag4StaggerReveal(
          index: 0,
          child: _Tag4SpotlightSearchBar(
            controller: _searchController,
            query: _searchQuery,
            placeholder: '搜索任意部门或员工姓名、岗位、绩效档位...',
            departments: data.departments,
            allMembers: data.companyDirectory,
            selectedDeptName: _selectedDeptName,
            masked: _masked,
            avatarService: _avatarService,
            showDepartmentChips: true,
            onQueryChanged: (v) => setState(() => _searchQuery = v),
            onSelectDept: (name) => setState(() => _selectedDeptName = name),
            onSelectMember: _showMemberDetail,
          ),
        ),
        const SizedBox(height: 14),
        if (selectedDept != null) ...[
          _DepartmentFocusBanner(
            dept: selectedDept,
            masked: _masked,
            onClear: () => setState(() => _selectedDeptName = null),
          ),
          const SizedBox(height: 14),
        ],
        Tag4StaggerReveal(
          index: 1,
          child: _ExecutiveHeroCard(
            data: data,
            masked: _masked,
            onCopySummary: () => _copyExecutiveSummary(data),
          ),
        ),
        const SizedBox(height: 16),
        Tag4StaggerReveal(
          index: 2,
          child: Tag4GanttChart(
            title: selectedDept == null
                ? '全公司战略、部门交付与薪酬结算全景甘特图'
                : '${selectedDept.name} · 专项与交付甘特图',
            subtitle: '按「经营战略 / 部门交付 / 薪酬结算」多维泳道全景监控公司执行进度、奖惩节点与发薪节奏',
            items: data.companyGantt,
            totalDays: data.totalDays,
            todayDay: data.todayDay,
            masked: _masked,
            enableCategoryFilter: true,
            focusDepartment: _selectedDeptName,
          ),
        ),
        const SizedBox(height: 16),
        if (isWide)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
            ),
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
          title: selectedDept == null
              ? '组织成员标签与薪酬速查'
              : '${selectedDept.name} · 成员标签与薪酬明细',
          subtitle: '点击任意成员查看四维雷达画像、本月实发与奖惩明细',
          trailing: _CountBadge(count: scopedMembers.length, suffix: '人'),
          child: _PaginatedMemberDirectory(
            members: scopedMembers,
            masked: _masked,
            isWide: isWide,
            avatarService: _avatarService,
            emptyText: '未找到匹配的成员，请尝试更换部门或关键词',
            onTapMember: _showMemberDetail,
          ),
        ),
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
    required this.allowedPerspectives,
    required this.onSelect,
  });

  final Tag4Perspective current;
  final List<Tag4Perspective> allowedPerspectives;
  final ValueChanged<Tag4Perspective> onSelect;

  static const _tabs = <(Tag4Perspective, String, IconData)>[
    (Tag4Perspective.personal, '员工本人', Icons.person_outline_rounded),
    (Tag4Perspective.manager, '主管团队', Icons.groups_outlined),
    (Tag4Perspective.executive, '老板 / HR 全局', Icons.public_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visibleTabs = _tabs
        .where((t) => allowedPerspectives.contains(t.$1))
        .toList(growable: false);
    if (visibleTabs.length <= 1) return const SizedBox.shrink();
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
          for (final (tab, label, icon) in visibleTabs)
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
  const _PersonalHeroCard({
    required this.data,
    required this.masked,
    required this.session,
    required this.avatarService,
  });

  final Tag4MonthSnapshot data;
  final bool masked;
  final AuthSession session;
  final ConversationService avatarService;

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
              ImUserAvatar(
                initial: data.userName.characters.first,
                seed: session.userId,
                size: 42,
                avatarPreset: session.avatarPreset,
                avatarUrl: session.avatarUrl,
                avatarService: avatarService,
                fallbackBackground: Colors.white.withValues(alpha: 0.16),
                fallbackForeground: Colors.white,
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
                value: masked
                    ? '¥****'
                    : (data.hasPayrollData
                          ? formatTag4Currency(data.netSalary, masked: false)
                          : '待同步'),
                valueWidget: !masked && data.hasPayrollData
                    ? Tag4AnimatedCurrency(
                        value: data.netSalary,
                        masked: false,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.15,
                        ),
                      )
                    : null,
                large: true,
              ),
              _HeroStat(
                label: '奖惩净额',
                value: formatTag4Currency(
                  data.rewardPenaltyNet,
                  masked: masked,
                  showSign: true,
                ),
                valueWidget: Tag4AnimatedCurrency(
                  value: data.rewardPenaltyNet,
                  masked: masked,
                  showSign: true,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF7CE8AE),
                    height: 1.15,
                  ),
                ),
                valueColor: const Color(0xFF7CE8AE),
              ),
              _HeroStat(
                label: '任务按期率',
                value: '${data.taskOnTimeRate}%',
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
    this.valueWidget,
    this.large = false,
    this.valueColor = Colors.white,
  });

  final String label;
  final String value;
  final Widget? valueWidget;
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
        valueWidget ??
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
      subtitle: '动态雷达形变对比 · 点击顶点可高亮查看各维度依据',
      child: Column(
        children: <Widget>[
          Center(child: Tag4RadarChart(dimensions: dimensions, size: 196)),
          const SizedBox(height: 16),
          for (var i = 0; i < dimensions.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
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
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(
                      begin: 0,
                      end: (dimensions[i].score / 100).clamp(0.0, 1.0),
                    ),
                    duration: Duration(milliseconds: 480 + i * 70),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) {
                      return LinearProgressIndicator(
                        value: v,
                        minHeight: 7,
                        backgroundColor: dimensions[i].color.withValues(
                          alpha: isDark ? 0.18 : 0.12,
                        ),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          dimensions[i].color,
                        ),
                      );
                    },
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
      child: data.salaryItems.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  data.payrollStatus,
                  style: TextStyle(fontSize: 12.5, color: sub),
                ),
              ),
            )
          : Column(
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
    required this.avatarService,
    required this.onTap,
  });

  final Tag4TeamMember member;
  final bool masked;
  final ConversationService avatarService;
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
            ImUserAvatar(
              initial: member.name.characters.first,
              seed: member.userId != 0 ? member.userId : member.name.hashCode,
              size: 38,
              avatarPreset: member.avatarPreset,
              avatarObjectKey: member.avatarObjectKey,
              avatarUrl: member.avatarUrl,
              avatarService: avatarService,
              fallbackBackground: member.needsAttention
                  ? const Color(0xFFC2453A).withValues(alpha: 0.14)
                  : DunesColors.brandPurple.withValues(alpha: 0.14),
              fallbackForeground: member.needsAttention
                  ? const Color(0xFFC2453A)
                  : DunesColors.brandPurple,
            ),
            const SizedBox(width: 11),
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
                      Flexible(
                        child: Text(
                          member.role,
                          style: TextStyle(fontSize: 11.5, color: sub),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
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
    required this.avatarService,
    required this.onClose,
  });

  final Tag4TeamMember member;
  final bool masked;
  final String monthLabel;
  final ConversationService avatarService;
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
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ImUserAvatar(
                  initial: member.name.characters.first,
                  seed: member.userId != 0
                      ? member.userId
                      : member.name.hashCode,
                  size: 42,
                  avatarPreset: member.avatarPreset,
                  avatarObjectKey: member.avatarObjectKey,
                  avatarUrl: member.avatarUrl,
                  avatarService: avatarService,
                  fallbackBackground: DunesColors.brandPurple.withValues(
                    alpha: 0.16,
                  ),
                  fallbackForeground: DunesColors.brandPurple,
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
                        '${member.department} · $monthLabel 个人标签四详情',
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
            const SizedBox(height: 12),
            Center(
              child: Tag4RadarChart(
                size: 164,
                dimensions: <Tag4DimensionScore>[
                  Tag4DimensionScore(
                    name: '任务交付力',
                    score: member.onTimeRate.clamp(68, 99),
                    hint: '主任务按期完成率 ${member.onTimeRate}%',
                    color: const Color(0xFF7B5CD8),
                  ),
                  Tag4DimensionScore(
                    name: '协同响应力',
                    score: (member.onTimeRate - 2).clamp(72, 98),
                    hint: '审批响应与跨部门协同效率稳定',
                    color: const Color(0xFF3B6E96),
                  ),
                  Tag4DimensionScore(
                    name: '知识沉淀力',
                    score: ((member.coefficient * 76).round()).clamp(70, 96),
                    hint: '知识库文档贡献与会议复盘闭环',
                    color: const Color(0xFF2F8F7E),
                  ),
                  Tag4DimensionScore(
                    name: 'AI 提效力',
                    score: ((member.coefficient * 79).round()).clamp(72, 98),
                    hint: '结合沙丘 AI 工具提升日常产出效率',
                    color: const Color(0xFFB07A2B),
                  ),
                ],
              ),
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
                valueWidget: Tag4AnimatedCurrency(
                  value: data.companyTotalPayroll,
                  masked: masked,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.15,
                  ),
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

class _DepartmentPayrollCard extends StatefulWidget {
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
  State<_DepartmentPayrollCard> createState() => _DepartmentPayrollCardState();
}

class _DepartmentPayrollCardState extends State<_DepartmentPayrollCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final departments = widget.departments;
    final maxPayroll = widget.maxPayroll;
    final selectedName = widget.selectedName;
    final masked = widget.masked;
    final onSelect = widget.onSelect;
    final visible = _expanded || departments.length <= 5
        ? departments
        : departments.take(5).toList(growable: false);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF6B6680);

    return _SectionCard(
      title: '各部门薪酬与奖惩对比',
      subtitle: '点击部门可高亮查看右侧对应摘要',
      trailing: departments.length > 5
          ? TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              style: TextButton.styleFrom(
                foregroundColor: DunesColors.brandPurple,
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(
                _expanded ? '收起' : '全部 ${departments.length} 部门',
              ),
            )
          : null,
      child: Column(
        children: <Widget>[
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onSelect(visible[i].name),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: selectedName == visible[i].name
                      ? visible[i].color.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selectedName == visible[i].name
                        ? visible[i].color.withValues(alpha: 0.45)
                        : Colors.transparent,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          visible[i].name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${visible[i].headcount}人 · 均系 ${visible[i].avgCoefficient.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: sub,
                            fontFeatures: _kTnum,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          formatTag4Currency(
                            visible[i].totalPayroll,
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
                        value: (visible[i].totalPayroll / maxPayroll).clamp(
                          0.05,
                          1.0,
                        ),
                        minHeight: 7,
                        backgroundColor: visible[i].color.withValues(
                          alpha: 0.12,
                        ),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          visible[i].color,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          '标签：#${visible[i].topTag}',
                          style: TextStyle(fontSize: 11, color: sub),
                        ),
                        const Spacer(),
                        Text(
                          '奖惩净额 ${formatTag4Currency(visible[i].netRewardPenalty, masked: masked, showSign: true)}',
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
  const _CountBadge({required this.count, this.suffix = '项待处理'});

  final int count;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: DunesColors.brandPurpleSoft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '$count $suffix',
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

/// 高阶 Spotlight 风格部门 / 成员即时检索与范围切换栏。
class _Tag4SpotlightSearchBar extends StatelessWidget {
  const _Tag4SpotlightSearchBar({
    required this.controller,
    required this.query,
    required this.placeholder,
    required this.departments,
    required this.allMembers,
    required this.selectedDeptName,
    required this.masked,
    required this.avatarService,
    required this.showDepartmentChips,
    required this.onQueryChanged,
    required this.onSelectDept,
    required this.onSelectMember,
  });

  final TextEditingController controller;
  final String query;
  final String placeholder;
  final List<Tag4DepartmentSummary> departments;
  final List<Tag4TeamMember> allMembers;
  final String? selectedDeptName;
  final bool masked;
  final ConversationService avatarService;
  final bool showDepartmentChips;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String?> onSelectDept;
  final ValueChanged<Tag4TeamMember> onSelectMember;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF1A1728) : Colors.white;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);
    final q = query.trim().toLowerCase();

    final matchedDepts = q.isEmpty
        ? const <Tag4DepartmentSummary>[]
        : departments
              .where((d) => d.name.toLowerCase().contains(q))
              .toList(growable: false);
    final matchedMembers = q.isEmpty
        ? const <Tag4TeamMember>[]
        : allMembers
              .where((m) {
                final hay =
                    '${m.name} ${m.role} ${m.department} ${m.grade} ${m.tags.join(' ')}'
                        .toLowerCase();
                return hay.contains(q);
              })
              .take(6)
              .toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: q.isNotEmpty
              ? DunesColors.brandPurple.withValues(alpha: 0.42)
              : (isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFFEAE5F5)),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: DunesColors.brandPurple.withValues(
              alpha: q.isNotEmpty ? 0.12 : 0.04,
            ),
            blurRadius: q.isNotEmpty ? 20 : 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: <Color>[Color(0xFF7B5CD8), Color(0xFF5A458F)],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: controller,
                  onChanged: onQueryChanged,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: ink,
                  ),
                  decoration: InputDecoration(
                    hintText: placeholder,
                    hintStyle: TextStyle(fontSize: 13, color: sub),
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 6),
                  ),
                ),
              ),
              if (q.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.brandPurple.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '命中 ${matchedDepts.length + matchedMembers.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.brandPurple,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: () {
                    controller.clear();
                    onQueryChanged('');
                  },
                  icon: Icon(Icons.close_rounded, size: 17, color: sub),
                  visualDensity: VisualDensity.compact,
                  tooltip: '清空搜索',
                ),
              ],
            ],
          ),
          if (showDepartmentChips) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  _DeptFilterPill(
                    label: '全部部门',
                    selected: selectedDeptName == null,
                    onTap: () => onSelectDept(null),
                  ),
                  for (final dept in departments) ...[
                    const SizedBox(width: 7),
                    _DeptFilterPill(
                      label: '${dept.name} (${dept.headcount})',
                      selected: selectedDeptName == dept.name,
                      onTap: () => onSelectDept(
                        selectedDeptName == dept.name ? null : dept.name,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          // 即时匹配浮层（部门 + 人员）
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: q.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Divider(
                          height: 1,
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : const Color(0xFFEEEAF7),
                        ),
                        const SizedBox(height: 10),
                        if (matchedDepts.isEmpty && matchedMembers.isEmpty)
                          Text(
                            '未找到匹配「$query」的部门或成员，试试搜索“研发”、“增长”、“林知夏”或“S”。',
                            style: TextStyle(fontSize: 12, color: sub),
                          )
                        else ...[
                          if (matchedDepts.isNotEmpty) ...[
                            Text(
                              '匹配部门（点击聚焦全视角）',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: sub,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                for (final d in matchedDepts)
                                  ActionChip(
                                    avatar: const Icon(
                                      Icons.apartment_rounded,
                                      size: 15,
                                      color: DunesColors.brandPurple,
                                    ),
                                    label: Text(
                                      '${d.name} · ${d.headcount}人 · 均系 ${d.avgCoefficient.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    onPressed: () => onSelectDept(d.name),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (matchedMembers.isNotEmpty) ...[
                            Text(
                              '匹配成员（点击查看个人 360° 雷达与薪酬详情）',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: sub,
                              ),
                            ),
                            const SizedBox(height: 6),
                            for (var i = 0; i < matchedMembers.length; i++) ...[
                              if (i > 0) const SizedBox(height: 6),
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => onSelectMember(matchedMembers[i]),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : const Color(0xFFF8F6FD),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      ImUserAvatar(
                                        initial: matchedMembers[i]
                                            .name
                                            .characters
                                            .first,
                                        seed: matchedMembers[i].userId != 0
                                            ? matchedMembers[i].userId
                                            : matchedMembers[i].name.hashCode,
                                        size: 30,
                                        avatarPreset:
                                            matchedMembers[i].avatarPreset,
                                        avatarObjectKey:
                                            matchedMembers[i].avatarObjectKey,
                                        avatarUrl: matchedMembers[i].avatarUrl,
                                        avatarService: avatarService,
                                        fallbackBackground: DunesColors
                                            .brandPurple
                                            .withValues(alpha: 0.14),
                                        fallbackForeground:
                                            DunesColors.brandPurple,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Row(
                                              children: <Widget>[
                                                Text(
                                                  matchedMembers[i].name,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: ink,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 1,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: DunesColors
                                                        .brandPurple
                                                        .withValues(
                                                          alpha: 0.12,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    matchedMembers[i]
                                                        .department,
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: DunesColors
                                                          .brandPurple,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            Text(
                                              '${matchedMembers[i].role} · ${matchedMembers[i].grade}档 · ${matchedMembers[i].recentRecord}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: sub,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        formatTag4Currency(
                                          matchedMembers[i].netSalary,
                                          masked: masked,
                                        ),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: ink,
                                          fontFeatures: _kTnum,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 16,
                                        color: sub,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DeptFilterPill extends StatelessWidget {
  const _DeptFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          gradient: selected ? kDunesIslandPillGradient : null,
          color: selected
              ? null
              : (isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : const Color(0xFFF3EFFB)),
          borderRadius: BorderRadius.circular(999),
          boxShadow: selected ? kDunesIslandPillShadow : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected
                ? Colors.white
                : (isDark ? Colors.white70 : const Color(0xFF5A5272)),
          ),
        ),
      ),
    );
  }
}

class _DepartmentFocusBanner extends StatelessWidget {
  const _DepartmentFocusBanner({
    required this.dept,
    required this.masked,
    required this.onClear,
  });

  final Tag4DepartmentSummary dept;
  final bool masked;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            DunesColors.brandPurple.withValues(alpha: 0.14),
            const Color(0xFF3B6E96).withValues(alpha: 0.10),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DunesColors.brandPurple.withValues(alpha: 0.30),
        ),
      ),
      child: Row(
        children: <Widget>[
          const Icon(
            Icons.filter_center_focus_rounded,
            size: 18,
            color: DunesColors.brandPurple,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              '当前聚焦部门：${dept.name}（${dept.headcount}人 · 实发 ${formatTag4Currency(dept.totalPayroll, masked: masked)} · 平均系数 ${dept.avgCoefficient.toStringAsFixed(2)}）',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF2B204B),
              ),
            ),
          ),
          TextButton.icon(
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded, size: 15),
            label: const Text('返回全公司'),
            style: TextButton.styleFrom(
              foregroundColor: DunesColors.brandPurple,
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}


/// 分页紧凑成员名录：宽屏自动 2 列卡片网格（每页 8 人、仅 4 行高），窄屏每页 6 人，
/// 彻底避免数十人列表无限拉长页面，同时全部展示真实通讯录头像。
class _PaginatedMemberDirectory extends StatefulWidget {
  const _PaginatedMemberDirectory({
    required this.members,
    required this.masked,
    required this.isWide,
    required this.avatarService,
    required this.emptyText,
    required this.onTapMember,
  });

  final List<Tag4TeamMember> members;
  final bool masked;
  final bool isWide;
  final ConversationService avatarService;
  final String emptyText;
  final ValueChanged<Tag4TeamMember> onTapMember;

  @override
  State<_PaginatedMemberDirectory> createState() =>
      _PaginatedMemberDirectoryState();
}

class _PaginatedMemberDirectoryState extends State<_PaginatedMemberDirectory> {
  int _page = 0;

  int get _pageSize => widget.isWide ? 8 : 6;

  @override
  void didUpdateWidget(covariant _PaginatedMemberDirectory oldWidget) {
    super.didUpdateWidget(oldWidget);
    final totalPages = _totalPages;
    if (_page >= totalPages) {
      _page = totalPages > 0 ? totalPages - 1 : 0;
    }
  }

  int get _totalPages => widget.members.isEmpty
      ? 1
      : ((widget.members.length - 1) ~/ _pageSize) + 1;

  @override
  Widget build(BuildContext context) {
    if (widget.members.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            widget.emptyText,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B6680)),
          ),
        ),
      );
    }

    final totalPages = _totalPages;
    final safePage = _page.clamp(0, totalPages - 1);
    final start = safePage * _pageSize;
    final end = (start + _pageSize).clamp(0, widget.members.length);
    final slice = widget.members.sublist(start, end);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6B6680);

    Widget grid;
    if (widget.isWide && slice.length > 1) {
      final rows = <Widget>[];
      for (var i = 0; i < slice.length; i += 2) {
        if (i > 0) rows.add(const SizedBox(height: 10));
        final left = slice[i];
        final right = i + 1 < slice.length ? slice[i + 1] : null;
        rows.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: _TeamMemberRow(
                  member: left,
                  masked: widget.masked,
                  avatarService: widget.avatarService,
                  onTap: () => widget.onTapMember(left),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: right == null
                    ? const SizedBox.shrink()
                    : _TeamMemberRow(
                        member: right,
                        masked: widget.masked,
                        avatarService: widget.avatarService,
                        onTap: () => widget.onTapMember(right),
                      ),
              ),
            ],
          ),
        );
      }
      grid = Column(children: rows);
    } else {
      grid = Column(
        children: <Widget>[
          for (var i = 0; i < slice.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _TeamMemberRow(
              member: slice[i],
              masked: widget.masked,
              avatarService: widget.avatarService,
              onTap: () => widget.onTapMember(slice[i]),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: KeyedSubtree(
            key: ValueKey<String>('page-$safePage-${slice.length}'),
            child: grid,
          ),
        ),
        if (totalPages > 1) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : const Color(0xFFF6F3FC),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.isWide
                        ? '第 ${start + 1}–$end 人 · 共 ${widget.members.length} 人'
                        : '${start + 1}–$end / 共 ${widget.members.length} 人',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: sub,
                      fontFeatures: _kTnum,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                _PageNavButton(
                  icon: Icons.chevron_left_rounded,
                  label: widget.isWide ? '上一页' : '',
                  enabled: safePage > 0,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _page = safePage - 1);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    '${safePage + 1} / $totalPages',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: DunesColors.brandPurple,
                      fontFeatures: _kTnum,
                    ),
                  ),
                ),
                _PageNavButton(
                  icon: Icons.chevron_right_rounded,
                  label: widget.isWide ? '下一页' : '',
                  iconAfter: true,
                  enabled: safePage < totalPages - 1,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _page = safePage + 1);
                  },
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _PageNavButton extends StatelessWidget {
  const _PageNavButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.iconAfter = false,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final bool iconAfter;

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? DunesColors.brandPurple
        : const Color(0xFF6B6680).withValues(alpha: 0.38);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: enabled
              ? DunesColors.brandPurple.withValues(alpha: 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (!iconAfter) Icon(icon, size: 16, color: color),
            if (label.isNotEmpty)
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            if (iconAfter) Icon(icon, size: 16, color: color),
          ],
        ),
      ),
    );
  }
}
