import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_island.dart';
import '../../../core/theme/dunes_theme.dart';
import '../../ai_workspace/turtle_bridge.dart';
import '../../../core/widgets/dunes_month_picker.dart';
import '../../auth/auth_session.dart';
import '../../chat/user_avatar_widget.dart';
import '../../conversation/conversation_service.dart';
import '../../shell/dunes_toast.dart';
import '../../payroll/payslip_card.dart';
import 'tag4_models.dart';
import 'tag4_privacy_lock.dart';
import 'tag4_service.dart';
import 'tag4_visualizations.dart';

const List<FontFeature> _kTnum = <FontFeature>[FontFeature.tabularFigures()];

class _Tag4HorizontalScrollBehavior extends MaterialScrollBehavior {
  const _Tag4HorizontalScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.unknown,
  };
}

const _kTag4HorizontalScrollBehavior = _Tag4HorizontalScrollBehavior();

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

class _Tag4CenterPageState extends State<Tag4CenterPage>
    with WidgetsBindingObserver {
  late final Tag4Service _service;
  late final ConversationService _avatarService;
  Tag4Perspective _perspective = Tag4Perspective.personal;
  late String _monthKey;
  bool _masked = true;
  bool _loading = true;
  int _snapshotVersion = 0;
  Tag4MonthSnapshot? _liveSnapshot;

  // 员工视角状态
  int _rpFilter = 0; // 0=全部 1=奖励 2=惩戒
  final Set<String> _expandedRpIds = <String>{};

  // 主管视角状态
  int _teamFilter = 0; // 0=全部 1=高潜激励 2=需关注
  final Map<String, String> _decisionStates = <String, String>{};

  // 老板 / 主管通用搜索与聚焦状态
  String? _selectedDeptName;
  String? _managerDeptName;
  bool _expandExecutiveAlerts = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service = Tag4Service(widget.session);
    _avatarService = ConversationService(session: widget.session);
    final now = DateTime.now();
    // 默认展示上一个月（工资与绩效已归档）
    _monthKey = _formatMonthKey(DateTime(now.year, now.month - 1));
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      Tag4PrivacyLockStore.lock(widget.session.userId);
      if (mounted && !_masked) {
        setState(() => _masked = true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadMonth(String monthKey, {bool showToast = false}) async {
    final cached = showToast ? null : _service.peekCachedMonth(monthKey);
    if (cached != null) {
      setState(() {
        _monthKey = monthKey;
        _liveSnapshot = cached;
        _snapshotVersion++;
        _loading = false;
        if (!cached.access.allows(_perspective)) {
          _perspective = cached.access.allowedPerspectives.isNotEmpty
              ? cached.access.allowedPerspectives.first
              : Tag4Perspective.personal;
        }
      });
      return;
    }
    setState(() {
      _monthKey = monthKey;
      _loading = true;
    });
    try {
      final snap = await _service.loadMonth(
        monthKey: monthKey,
        forceRefresh: showToast,
      );
      if (!mounted || _monthKey != monthKey) return;
      setState(() {
        _liveSnapshot = snap;
        _snapshotVersion++;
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
        hasRewardSource: false,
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

  Future<void> _toggleMask() async {
    HapticFeedback.selectionClick();
    if (!_masked) {
      setState(() => _masked = true);
      return;
    }
    final unlocked = await verifyOrSetupTag4PrivacyLock(
      context,
      session: widget.session,
    );
    if (!mounted || !unlocked) return;
    setState(() => _masked = false);
  }

  Future<void> _managePrivacyLock() async {
    HapticFeedback.selectionClick();
    final updated = await verifyOrSetupTag4PrivacyLock(
      context,
      session: widget.session,
      forceManage: true,
    );
    if (!mounted || !updated) return;
    showDunesToast(context, '已更新薪酬安全锁');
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
      text.writeln(
        '- [${alert.department}] ${alert.title}（${alert.amountLabel}）',
      );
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
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: TurtleAskButton(
                          label: 'Turtle 诊断',
                          compact: true,
                          tooltip: '结合当前月份与筛选视角交给 Turtle 诊断分析',
                          onTap: () {
                            TurtleBridge.instance.ask(
                              context,
                              TurtleContextRequest(
                                source: 'tag4',
                                title: '标签四诊断 · $_monthKey',
                                prompt:
                                    '【沙丘标签四上下文】\n月份：$_monthKey\n\n请帮我结合人效、考勤、薪资与奖惩维度梳理分析框架，指出最值得关注的异常指标或管理跟进重点；如有需要跟进的事项，可调用 dunes_task_create_draft 生成「创建千机任务」确认卡片。',
                              ),
                            );
                          },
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
                        message: _masked
                            ? '验证显示薪资金额（长按可切换手势/安全码）'
                            : '隐藏薪资金额（长按可切换手势/安全码）',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => unawaited(_toggleMask()),
                          onLongPress: () => unawaited(_managePrivacyLock()),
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
                      const SizedBox(width: 8),
                      Tooltip(
                        message: '重置手势 / 安全码',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => unawaited(_managePrivacyLock()),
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
                              Icons.lock_reset_rounded,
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
            // 主内容滚动区（支持下拉刷新）
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 780;
                  return RefreshIndicator(
                    color: DunesColors.brandPurple,
                    onRefresh: () => _loadMonth(_monthKey, showToast: true),
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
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
                                Tag4Perspective.executive =>
                                  _buildExecutiveView(data, isWide: isWide),
                              },
                            ),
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
      onToggleMask: () => unawaited(_toggleMask()),
    );
    final dimensions = _DimensionsCard(dimensions: data.dimensions);
    final salary = PayslipCard(
      key: ValueKey('payslip-$_monthKey-$_snapshotVersion'),
      session: widget.session,
      month: _monthKey,
      masked: _masked,
      onRequestUnlock: () => unawaited(_toggleMask()),
    );
    final rewards = _RewardPenaltyTimelineCard(
      records: data.rewardPenaltyRecords,
      available: data.hasRewardSource,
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Tag4StaggerReveal(index: 0, child: hero),
        const SizedBox(height: 14),
        Tag4StaggerReveal(index: 1, child: salary),
        const SizedBox(height: 14),
        Tag4StaggerReveal(index: 2, child: gantt),
        const SizedBox(height: 14),
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: Tag4StaggerReveal(index: 3, child: dimensions)),
              const SizedBox(width: 14),
              Expanded(child: Tag4StaggerReveal(index: 4, child: rewards)),
            ],
          )
        else ...<Widget>[
          Tag4StaggerReveal(index: 3, child: dimensions),
          const SizedBox(height: 14),
          Tag4StaggerReveal(index: 4, child: rewards),
        ],
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 视角二：主管团队视角（老板权限下按部门分组展示，可下钻任意部门）
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildManagerView(Tag4MonthSnapshot data, {required bool isWide}) {
    final isBossScope = _access.canViewExecutive;
    final allBaseMembers = isBossScope && data.companyDirectory.isNotEmpty
        ? data.companyDirectory
        : data.teamMembers;
    final activeDept = isBossScope ? _managerDeptName : null;

    final scopedMembers = activeDept == null
        ? allBaseMembers
        : allBaseMembers
              .where(
                (m) =>
                    (m.department.trim().isEmpty ? '未分配部门' : m.department.trim()) ==
                    activeDept,
              )
              .toList(growable: false);
    final scopedOwnerNames = scopedMembers.map((m) => m.name).toSet();

    final q = _searchQuery.trim().toLowerCase();
    final avgCoef = scopedMembers.isEmpty
        ? 0.0
        : scopedMembers.fold<double>(0, (s, m) => s + m.coefficient) /
              scopedMembers.length;
    final teamRpNet = scopedMembers.fold<double>(
      0,
      (s, m) => s + m.rewardPenaltyNet,
    );
    final filteredMembers = scopedMembers
        .where((m) {
          if (_teamFilter == 1 && m.coefficient < 1.15) return false;
          if (_teamFilter == 2 && !m.needsAttention) return false;
          if (q.isNotEmpty) {
            final hay =
                '${m.name} ${m.role} ${m.department} ${m.grade} ${m.tags.join(' ')}'
                    .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        })
        .toList(growable: false);

    final deptGantt = activeDept == null
        ? data.teamGantt
        : data.teamGantt
              .where(
                (g) =>
                    g.department == activeDept ||
                    scopedOwnerNames.contains(g.ownerLabel),
              )
              .toList(growable: false);
    final filteredGantt = q.isEmpty
        ? deptGantt
        : deptGantt
              .where((g) {
                final hay = '${g.title} ${g.ownerLabel} ${g.detail}'
                    .toLowerCase();
                return hay.contains(q);
              })
              .toList(growable: false);

    final scopedPendingDecisions = activeDept == null
        ? data.pendingDecisions
        : data.pendingDecisions
              .where((d) => scopedOwnerNames.contains(d.memberName))
              .toList(growable: false);

    // 按部门分组（仅老板视角且未选中单部门时展示）
    final groupedByDept = <String, List<Tag4TeamMember>>{};
    if (isBossScope && activeDept == null) {
      for (final d in data.departments) {
        groupedByDept[d.name] = <Tag4TeamMember>[];
      }
      for (final m in filteredMembers) {
        final deptName = m.department.trim().isEmpty
            ? '未分配部门'
            : m.department.trim();
        groupedByDept.putIfAbsent(deptName, () => <Tag4TeamMember>[]).add(m);
      }
      groupedByDept.removeWhere((_, list) => list.isEmpty);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 高阶检索栏：老板视角支持直接按部门胶囊筛选，留在主管团队内下钻
        Tag4StaggerReveal(
          index: 0,
          child: _Tag4SpotlightSearchBar(
            controller: _searchController,
            query: _searchQuery,
            placeholder: isBossScope
                ? '搜索部门、成员姓名、岗位或标签，点击部门胶囊切换条线...'
                : '搜索团队成员姓名、岗位或标签...',
            departments: isBossScope
                ? data.departments
                : const <Tag4DepartmentSummary>[],
            allMembers: allBaseMembers,
            selectedDeptName: activeDept,
            masked: _masked,
            avatarService: _avatarService,
            showDepartmentChips: isBossScope,
            onQueryChanged: (v) => setState(() => _searchQuery = v),
            onSelectDept: (name) {
              if (!isBossScope) return;
              setState(() => _managerDeptName = name);
            },
            onSelectMember: _showMemberDetail,
          ),
        ),
        const SizedBox(height: 14),
        if (isBossScope && activeDept != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: DunesColors.brandPurple.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: DunesColors.brandPurple.withValues(alpha: 0.22),
              ),
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.apartment_rounded,
                  size: 18,
                  color: DunesColors.brandPurple,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '当前部门：$activeDept（${scopedMembers.length} 人）',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: DunesColors.brandPurple,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _managerDeptName = null),
                  icon: const Icon(Icons.layers_outlined, size: 16),
                  label: const Text('返回全部部门'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        // 团队 KPI 四格
        Tag4StaggerReveal(
          index: 0,
          child: _KpiStrip(
            isWide: isWide,
            items: <_KpiTileData>[
              _KpiTileData(
                label: activeDept == null && isBossScope ? '覆盖人数' : '团队人数',
                value: '${scopedMembers.length} 人',
                sub: activeDept ??
                    (isBossScope
                        ? '共 ${groupedByDept.length} 个部门'
                        : data.teamName),
                accent: DunesColors.brandPurple,
              ),
              _KpiTileData(
                label: '平均绩效系数',
                value: avgCoef.toStringAsFixed(2),
                sub: '高潜占比 ${scopedMembers.isEmpty ? 0 : ((scopedMembers.where((m) => m.coefficient >= 1.15).length * 100) / scopedMembers.length).round()}%',
                accent: const Color(0xFF3B6E96),
              ),
              _KpiTileData(
                label: '薪酬预算执行',
                value: '${(data.teamBudgetUsage * 100).toStringAsFixed(1)}%',
                sub: data.teamBudgetUsage <= 1.0
                    ? '余 ${(100 - data.teamBudgetUsage * 100).clamp(0, 100).toStringAsFixed(0)}% 可调配'
                    : '超预算 ${(data.teamBudgetUsage * 100 - 100).toStringAsFixed(1)}%',
                accent: data.teamBudgetUsage <= 1.0
                    ? const Color(0xFF2F8F7E)
                    : const Color(0xFFC2453A),
              ),
              _KpiTileData(
                label: '团队奖惩净额',
                value: formatTag4Currency(
                  teamRpNet,
                  masked: _masked,
                  showSign: true,
                ),
                sub:
                    '正向 ${scopedMembers.where((m) => m.rewardPenaltyNet > 0).length} 人 · 涉及 ${scopedMembers.where((m) => m.rewardPenaltyNet != 0).length} 人',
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
            title: activeDept != null
                ? '$activeDept · 排期与负荷甘特图'
                : (q.isEmpty
                      ? '团队排期与负荷甘特图'
                      : '团队排期甘特图 · 已筛选 "${_searchQuery.trim()}"'),
            subtitle: '按成员并行展示当月主线任务、负荷率与奖惩节点，点击甘特条弹窗查看详情',
            items: filteredGantt.isEmpty && activeDept == null
                ? data.teamGantt
                : filteredGantt,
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
            title: activeDept != null
                ? '$activeDept · 待主管确认奖惩'
                : '待主管确认 · 奖惩提报',
            subtitle: '审批通过后自动计入当月标签四薪酬核算',
            trailing: _CountBadge(count: scopedPendingDecisions.length),
            child: scopedPendingDecisions.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        '当前范围暂无待确认的奖惩提报',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey),
                      ),
                    ),
                  )
                : Column(
                    children: <Widget>[
                      for (var i = 0;
                          i < scopedPendingDecisions.length;
                          i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        _PendingDecisionRow(
                          item: scopedPendingDecisions[i],
                          masked: _masked,
                          decisionState:
                              _decisionStates[scopedPendingDecisions[i].id],
                          onApprove: () {
                            HapticFeedback.selectionClick();
                            setState(
                              () =>
                                  _decisionStates[scopedPendingDecisions[i].id] =
                                      'approved',
                            );
                            showDunesToast(
                              context,
                              '已同意「${scopedPendingDecisions[i].memberName}」的奖惩提报',
                            );
                          },
                          onReject: () {
                            HapticFeedback.selectionClick();
                            setState(
                              () =>
                                  _decisionStates[scopedPendingDecisions[i].id] =
                                      'rejected',
                            );
                            showDunesToast(
                              context,
                              '已驳回「${scopedPendingDecisions[i].memberName}」的提报',
                            );
                          },
                        ),
                      ],
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 16),
        // 成员标签与奖惩画像（老板全部部门模式下按部门分组展示）
        if (isBossScope && activeDept == null)
          Tag4StaggerReveal(
            index: 3,
            child: _SectionCard(
              title: '各部门团队画像（按部门分组）',
              subtitle: '点击部门右侧「聚焦部门」下钻该部门甘特图与明细，或点击成员查看详情',
              trailing: _FilterChipRow(
                labels: const <String>['全部', '高潜激励', '需关注'],
                selectedIndex: _teamFilter,
                onSelect: (v) => setState(() => _teamFilter = v),
              ),
              child: groupedByDept.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          '暂无符合条件的部门或成员',
                          style: TextStyle(fontSize: 12.5, color: Colors.grey),
                        ),
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        for (final entry in groupedByDept.entries) ...[
                          _buildManagerDepartmentBlock(
                            deptName: entry.key,
                            members: entry.value,
                            isWide: isWide,
                          ),
                          const SizedBox(height: 14),
                        ],
                      ],
                    ),
            ),
          )
        else
          Tag4StaggerReveal(
            index: 3,
            child: _SectionCard(
              title: activeDept != null
                  ? '$activeDept · 成员标签与奖惩画像'
                  : '成员标签与奖惩画像',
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

  Widget _buildManagerDepartmentBlock({
    required String deptName,
    required List<Tag4TeamMember> members,
    required bool isWide,
    VoidCallback? onFocusDept,
  }) {
    final deptAvgCoef = members.isEmpty
        ? 0.0
        : members.fold<double>(0, (s, m) => s + m.coefficient) / members.length;
    final deptRpNet = members.fold<double>(0, (s, m) => s + m.rewardPenaltyNet);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF9FD),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DunesColors.brandPurple.withValues(alpha: 0.14),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  const Icon(
                    Icons.apartment_rounded,
                    size: 16,
                    color: DunesColors.brandPurple,
                  ),
                  Text(
                    deptName,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  _CountBadge(count: members.length),
                  Text(
                    '均系数 ${deptAvgCoef.toStringAsFixed(2)} · 奖惩 ${formatTag4Currency(deptRpNet, masked: _masked, showSign: true)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF666480),
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed:
                    onFocusDept ??
                    () => setState(() => _managerDeptName = deptName),
                icon: const Icon(Icons.filter_center_focus_rounded, size: 15),
                label: const Text('聚焦该部门'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _PaginatedMemberDirectory(
            members: members,
            masked: _masked,
            isWide: isWide,
            avatarService: _avatarService,
            emptyText: '暂无成员',
            onTapMember: _showMemberDetail,
          ),
        ],
      ),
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
    final scopedMembers = data.companyDirectory
        .where((m) {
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
        })
        .toList(growable: false);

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
            selectedDept: selectedDept,
            masked: _masked,
            onCopySummary: () => _copyExecutiveSummary(data),
          ),
        ),
        const SizedBox(height: 16),
        // 公司级奖惩通报与风险预警（置顶展示并支持按部门过滤）
        Builder(
          builder: (context) {
            final scopedAlerts = selectedDept == null
                ? data.companyAlerts
                : data.companyAlerts
                      .where(
                        (a) =>
                            a.department == selectedDept.name ||
                            a.department == '全公司',
                      )
                      .toList(growable: false);
            final visibleAlerts =
                _expandExecutiveAlerts || scopedAlerts.length <= 3
                ? scopedAlerts
                : scopedAlerts.take(3).toList(growable: false);
            return _SectionCard(
              title: selectedDept == null
                  ? '奖惩通报与风险预警'
                  : '${selectedDept.name} · 奖惩通报与预警',
              subtitle: '汇总本月重大现金嘉奖、流程红线扣罚与高潜调薪池',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _CountBadge(count: scopedAlerts.length),
                  if (scopedAlerts.length > 3) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () => setState(
                        () => _expandExecutiveAlerts = !_expandExecutiveAlerts,
                      ),
                      child: Text(
                        _expandExecutiveAlerts
                            ? '收起'
                            : '展开全部 (${scopedAlerts.length})',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
              child: scopedAlerts.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: Text(
                          '当前范围暂无异常预警或奖惩通报',
                          style: TextStyle(fontSize: 12.5, color: Colors.grey),
                        ),
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        for (var i = 0; i < visibleAlerts.length; i++) ...[
                          if (i > 0) const SizedBox(height: 10),
                          _CompanyAlertRow(alert: visibleAlerts[i]),
                        ],
                      ],
                    ),
            );
          },
        ),
        const SizedBox(height: 16),
        if (data.departments.isNotEmpty) ...[
          _DepartmentEfficiencyMatrixCard(
            departments: data.departments,
            selectedName: _selectedDeptName,
            masked: _masked,
            onSelect: (name) => setState(
              () => _selectedDeptName = _selectedDeptName == name ? null : name,
            ),
          ),
          const SizedBox(height: 16),
        ],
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
                      () => _selectedDeptName = _selectedDeptName == name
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
              () => _selectedDeptName = _selectedDeptName == name ? null : name,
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
        if (selectedDept == null && q.isEmpty && data.departments.isNotEmpty)
          _SectionCard(
            title: '组织成员标签与薪酬速查（按部门分组）',
            subtitle: '点击部门右侧「聚焦该部门」查看专项明细，或点击成员查看个人档案',
            trailing: _CountBadge(count: scopedMembers.length, suffix: '人'),
            child: Column(
              children: <Widget>[
                for (final dept in data.departments) ...[
                  Builder(
                    builder: (context) {
                      final deptMembers = scopedMembers
                          .where(
                            (m) =>
                                (m.department.trim().isEmpty
                                    ? '未分配部门'
                                    : m.department.trim()) ==
                                dept.name,
                          )
                          .toList(growable: false);
                      if (deptMembers.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _buildManagerDepartmentBlock(
                          deptName: dept.name,
                          members: deptMembers,
                          isWide: isWide,
                          onFocusDept: () =>
                              setState(() => _selectedDeptName = dept.name),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          )
        else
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
    (Tag4Perspective.executive, '公司视角', Icons.public_rounded),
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
    required this.onToggleMask,
  });

  final Tag4MonthSnapshot data;
  final bool masked;
  final AuthSession session;
  final ConversationService avatarService;
  final VoidCallback onToggleMask;

  @override
  Widget build(BuildContext context) {
    final rpColor = data.rewardPenaltyNet > 0
        ? const Color(0xFF7CE8AE)
        : (data.rewardPenaltyNet < 0
              ? const Color(0xFFFFA3A3)
              : Colors.white.withValues(alpha: 0.85));

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF1B1530),
            Color(0xFF2E2258),
            Color(0xFF473385),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.10),
          width: 0.9,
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
                size: 44,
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
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.userTitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.70),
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
          const SizedBox(height: 16),
          // 玻璃态三指标概览条
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.12),
                width: 0.8,
              ),
            ),
            child: Wrap(
              spacing: 24,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                _HeroStat(
                  label: '${data.monthLabel} 实发薪资',
                  value: masked
                      ? '¥****'
                      : (data.hasPayrollData
                            ? formatTag4Currency(data.netSalary, masked: false)
                            : '待导入'),
                  valueWidget: !masked && data.hasPayrollData
                      ? Tag4AnimatedCurrency(
                          value: data.netSalary,
                          masked: false,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.15,
                          ),
                        )
                      : null,
                ),
                _HeroStat(
                  label: '奖惩净额',
                  value: data.hasRewardSource
                      ? formatTag4Currency(
                          data.rewardPenaltyNet,
                          masked: masked,
                          showSign: true,
                        )
                      : (masked ? '¥****' : '待导入'),
                  valueWidget: !data.hasRewardSource
                      ? null
                      : Tag4AnimatedCurrency(
                          value: data.rewardPenaltyNet,
                          masked: masked,
                          showSign: true,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: rpColor,
                            height: 1.15,
                          ),
                        ),
                  valueColor: rpColor,
                ),
                _HeroStat(label: '任务按期率', value: '${data.taskOnTimeRate}%'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Wrap(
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
              ),
              const SizedBox(width: 8),
              Material(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(99),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onToggleMask,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          masked
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 13.5,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          masked ? '点击解锁金额' : '隐藏金额',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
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
                fontSize: large ? 22 : 20,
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
      subtitle: '按业务记录计算的参考指标 · 无数据不评分',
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
                      dimensions[i].hasData
                          ? '${dimensions[i].score} 分'
                          : '暂无数据',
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
                      end: dimensions[i].hasData
                          ? (dimensions[i].score / 100).clamp(0.0, 1.0)
                          : 0,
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

class _RewardPenaltyTimelineCard extends StatelessWidget {
  const _RewardPenaltyTimelineCard({
    required this.records,
    this.available = true,
    required this.masked,
    required this.filter,
    required this.expandedIds,
    required this.onFilterChanged,
    required this.onToggleRecord,
  });

  final List<Tag4RewardPenaltyRecord> records;
  final bool available;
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
    final filtered = records
        .where((r) {
          if (filter == 1) return r.kind == RewardPenaltyKind.reward;
          if (filter == 2) return r.kind == RewardPenaltyKind.penalty;
          return true;
        })
        .toList(growable: false);

    return _SectionCard(
      title: '工资奖惩记录',
      subtitle: available
          ? '现金奖惩、绩效加扣分与文字奖惩分别展示，点击查看详情'
          : '导入奖惩暂未同步，当前仅展示可读取的绩效记录',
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
                  available ? '本月暂无该分类下的奖惩记录' : '奖惩数据暂未同步，请稍后刷新',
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
                    isReward ? Icons.emoji_events_rounded : Icons.gavel_rounded,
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
                Flexible(
                  child: Text(
                    r.displayValue(masked: masked),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: accent,
                      fontFeatures: _kTnum,
                    ),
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
                const _StatusPill(label: '已同意提报', color: Color(0xFF22A06B))
              else if (decisionState == 'rejected')
                const _StatusPill(label: '已驳回', color: Color(0xFFC2453A))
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
                dimensions: member.dimensions.isNotEmpty
                    ? member.dimensions
                    : [
                        for (final dimension in [
                          '任务交付力',
                          '协同响应力',
                          '知识沉淀力',
                          'AI 提效力',
                        ])
                          Tag4DimensionScore(
                            name: dimension,
                            score: 0,
                            hasData: false,
                            hint: '暂无数据',
                            color: DunesColors.brandPurple,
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
                    value: formatTag4Currency(member.netSalary, masked: masked),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MiniBox(label: '按期率', value: '${member.onTimeRate}%'),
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
    this.selectedDept,
    required this.masked,
    required this.onCopySummary,
  });

  final Tag4MonthSnapshot data;
  final Tag4DepartmentSummary? selectedDept;
  final bool masked;
  final VoidCallback onCopySummary;

  @override
  Widget build(BuildContext context) {
    final dept = selectedDept;
    final headcount = dept?.headcount ?? data.companyHeadcount;
    final totalPayroll = dept?.totalPayroll ?? data.companyTotalPayroll;
    final avgPayroll = headcount > 0 ? totalPayroll / headcount : 0.0;
    final title = dept == null
        ? '全公司薪酬与奖惩全景'
        : '${dept.name} · 薪酬与奖惩全景';
    final subtitle = dept == null
        ? '公司视角 · 人效、薪酬盘子与组织奖惩分布'
        : '部门视角 · 已同步切换为 ${dept.name} 口径数据';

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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFC5BFE0),
                      ),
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
                label:
                    '${data.monthLabel} ${dept == null ? '全员' : dept.name}实发总额（$headcount人）',
                value: formatTag4Currency(totalPayroll, masked: masked),
                valueWidget: Tag4AnimatedCurrency(
                  value: totalPayroll,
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
                label: '人均实发',
                value: formatTag4Currency(avgPayroll, masked: masked),
                valueColor: const Color(0xFFF6D596),
              ),
              _HeroStat(
                label: dept == null ? '人效产出比' : '部门平均系数',
                value: dept == null
                    ? data.companyEfficiencyRatio
                    : dept.avgCoefficient.toStringAsFixed(2),
                valueColor: const Color(0xFFD6C4FF),
              ),
              _HeroStat(
                label: dept == null ? '本月总奖励 / 总扣罚' : '部门奖惩净额',
                value: dept == null
                    ? '${formatTag4Currency(data.companyRewardTotal, masked: masked, showSign: true)} / ${formatTag4Currency(-data.companyPenaltyTotal, masked: masked)}'
                    : formatTag4Currency(
                        dept.rewardTotal - dept.penaltyTotal,
                        masked: masked,
                        showSign: true,
                      ),
                valueColor: const Color(0xFF7CE8AE),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DepartmentEfficiencyMatrixCard extends StatelessWidget {
  const _DepartmentEfficiencyMatrixCard({
    required this.departments,
    required this.selectedName,
    required this.masked,
    required this.onSelect,
  });

  final List<Tag4DepartmentSummary> departments;
  final String? selectedName;
  final bool masked;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      title: '部门经营人效对比一览',
      subtitle: '横比各部门人数、平均绩效系数、薪酬盘子、人均实发与奖惩净额，点击行可聚焦该部门',
      trailing: _CountBadge(count: departments.length, suffix: '个部门'),
      child: Column(
        children: <Widget>[
          for (var i = 0; i < departments.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final d = departments[i];
                final isSelected = selectedName == d.name;
                final perCapita =
                    d.headcount > 0 ? d.totalPayroll / d.headcount : 0.0;
                return InkWell(
                  onTap: () => onSelect(d.name),
                  borderRadius: BorderRadius.circular(12),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? DunesColors.brandPurple.withValues(alpha: 0.08)
                          : const Color(0xFFFAF9FD),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? DunesColors.brandPurple
                            : const Color(0xFFE9E6F4),
                      ),
                    ),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        SizedBox(
                          width: 130,
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.apartment_rounded,
                                size: 15,
                                color: isSelected
                                    ? DunesColors.brandPurple
                                    : const Color(0xFF7D7B95),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  d.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: isSelected
                                        ? DunesColors.brandPurple
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _matrixStat('人数', '${d.headcount}人'),
                        _matrixStat(
                          '均系数',
                          d.avgCoefficient.toStringAsFixed(2),
                          color: d.avgCoefficient >= 1.1
                              ? const Color(0xFF2F8F7E)
                              : null,
                        ),
                        _matrixStat(
                          '薪酬总额',
                          formatTag4Currency(d.totalPayroll, masked: masked),
                        ),
                        _matrixStat(
                          '人均实发',
                          formatTag4Currency(perCapita, masked: masked),
                        ),
                        _matrixStat(
                          '奖惩净额',
                          formatTag4Currency(
                            d.rewardTotal - d.penaltyTotal,
                            masked: masked,
                            showSign: true,
                          ),
                          color: (d.rewardTotal - d.penaltyTotal) >= 0
                              ? const Color(0xFF2F8F7E)
                              : const Color(0xFFC2453A),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _matrixStat(String label, String value, {Color? color}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          '$label ',
          style: const TextStyle(fontSize: 11.5, color: Color(0xFF7D7B95)),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: color ?? const Color(0xFF25233A),
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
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
              child: Text(_expanded ? '收起' : '全部 ${departments.length} 部门'),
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
        boxShadow: isDark
            ? null
            : const <BoxShadow>[
                BoxShadow(
                  color: Color(0x0A1D1B29),
                  blurRadius: 16,
                  offset: Offset(0, 6),
                ),
              ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stackTrailing =
              trailing is _FilterChipRow && constraints.maxWidth < 540;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 3.5,
                    height: 16,
                    margin: const EdgeInsets.only(top: 2, right: 8),
                    decoration: BoxDecoration(
                      color: DunesColors.brandPurple,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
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
                  if (trailing != null && !stackTrailing) ...[
                    const SizedBox(width: 8),
                    Flexible(child: trailing!),
                  ],
                ],
              ),
              if (trailing != null && stackTrailing) ...[
                const SizedBox(height: 10),
                SizedBox(width: double.infinity, child: trailing!),
              ],
              const SizedBox(height: 14),
              child,
            ],
          );
        },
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
        boxShadow: isDark
            ? null
            : const <BoxShadow>[
                BoxShadow(
                  color: Color(0x071D1B29),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: d.accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  d.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white70 : const Color(0xFF6B6680),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            d.value,
            style: TextStyle(
              fontSize: 19.5,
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
    return ScrollConfiguration(
      behavior: _kTag4HorizontalScrollBehavior,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              GestureDetector(
                onTap: () => onSelect(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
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
          ],
        ),
      ),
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
            ScrollConfiguration(
              behavior: _kTag4HorizontalScrollBehavior,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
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
