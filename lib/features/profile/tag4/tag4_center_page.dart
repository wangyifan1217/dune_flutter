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
import '../../payroll/payroll_report_service.dart';
import 'tag4_dimension_help.dart';
import 'tag4_dune_board.dart';
import 'tag4_dune_people.dart';
import 'tag4_local_ai_mcp_dialog.dart';
import 'tag4_models.dart';
import 'tag4_privacy_lock.dart';
import 'tag4_service.dart';
import 'tag4_view_as.dart';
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
  int _windowDays = 30; // 四维算法滚动窗口：30 / 60 / 90 天
  static const List<int> _kWindowOptions = <int>[30, 60, 90];
  static const List<String> _kWindowLabels = <String>[
    '近 30 天',
    '近 60 天',
    '近 90 天',
  ];
  final _salaryMasked = ValueNotifier<bool>(true);
  Timer? _salaryMaskTimer;
  bool get _masked =>
      _salaryMasked.value ||
      !Tag4PrivacyLockStore.isSessionUnlocked(widget.session.userId);
  bool _loading = true;
  int _snapshotVersion = 0;
  int _requestVersion = 0;
  Tag4Access? _resolvedAccess;
  final _deniedViews = <Tag4Perspective>{};
  Future<Map<String, dynamic>>? _payslipRequest;
  Tag4MonthSnapshot? _liveSnapshot;
  final ScrollController _scroll = ScrollController();

  /// 正在看谁的个人视角；null 是自己。只有后端授权的人能切换。
  Tag4Subject? _subject;
  bool _canViewAs = false;

  // 员工视角状态
  int _rpFilter = 0; // 0=全部 1=奖励 2=惩戒
  final Set<String> _expandedRpIds = <String>{};

  // 主管视角状态
  int _teamFilter = 0; // 0=全部 1=高潜激励 2=需关注

  // 老板 / 主管通用搜索与聚焦状态
  int? _executiveDepartmentId;
  int? _managerDepartmentId;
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
      _lockSalary();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _salaryMaskTimer?.cancel();
    _salaryMasked.dispose();
    _searchController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _selectWindowDays(int days) {
    if (_windowDays == days) return;
    HapticFeedback.selectionClick();
    _loadMonth(_monthKey, windowDays: days);
  }

  Widget _buildWindowChipRow() {
    final idx = _kWindowOptions.indexOf(_windowDays);
    return _FilterChipRow(
      labels: _kWindowLabels,
      selectedIndex: idx < 0 ? 0 : idx,
      onSelect: (i) => _selectWindowDays(_kWindowOptions[i]),
    );
  }

  Future<void> _loadMonth(
    String monthKey, {
    int? windowDays,
    Tag4Perspective? perspective,
    bool showToast = false,
    bool forceRefresh = false,
  }) async {
    final targetWindow = windowDays ?? _windowDays;
    final targetView = perspective ?? _perspective;
    final subject = targetView == Tag4Perspective.personal ? _subject : null;
    final version = ++_requestVersion;
    setState(() {
      if (_monthKey != monthKey || showToast || forceRefresh) {
        _deniedViews.clear();
        _payslipRequest = null;
      }
      if (_monthKey != monthKey || _perspective != targetView) {
        _liveSnapshot = null;
      }
      _monthKey = monthKey;
      _windowDays = targetWindow;
      _perspective = targetView;
      _loading = _access.allows(targetView);
    });
    if (!_loading) return;
    try {
      final snap = await _service.loadMonth(
        monthKey: monthKey,
        windowDays: targetWindow,
        perspective: targetView,
        viewAs: subject?.userId,
        forceRefresh: showToast || forceRefresh,
      );
      if (!mounted || version != _requestVersion) return;
      setState(() {
        if (targetView == Tag4Perspective.personal) {
          _resolvedAccess = snap.access;
          _canViewAs = snap.access.canViewAs;
        }
        if (!snap.access.allows(targetView)) _deniedViews.add(targetView);
        _liveSnapshot = snap.access.allows(targetView) ? snap : null;
        _snapshotVersion++;
        _loading = false;
      });
      if (!snap.access.allows(targetView)) {
        if (snap.access.canViewPersonal) {
          await _loadMonth(monthKey, perspective: Tag4Perspective.personal);
        }
        return;
      }
      if (showToast) {
        showDunesToast(
          context,
          '已刷新 ${snap.monthLabel} · ${snap.windowLabel} 实时数据',
        );
      }
    } catch (_) {
      if (!mounted || version != _requestVersion) return;
      if (subject != null) {
        // 打不开就回到自己，避免页面顶着别人的名字却显示旧数据。
        showDunesToast(context, '没能打开 ${subject.name} 的视角，已回到自己');
        _subject = null;
        _liveSnapshot = null;
        await _loadMonth(monthKey, perspective: Tag4Perspective.personal);
        return;
      }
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

  Tag4Access get _access {
    final access =
        _resolvedAccess ?? Tag4Service.resolveSessionAccess(widget.session);
    return Tag4Access(
      canViewPersonal: access.canViewPersonal,
      canViewManager:
          access.canViewManager &&
          !_deniedViews.contains(Tag4Perspective.manager),
      canViewExecutive:
          access.canViewExecutive &&
          !_deniedViews.contains(Tag4Perspective.executive),
      canViewPayrollReport: access.canViewPayrollReport,
    );
  }

  Future<Map<String, dynamic>> _loadUnlockedPayslip(String month) {
    if (_masked || month != _monthKey) {
      return Future.error(StateError('请先解锁当月工资条'));
    }
    final existing = _payslipRequest;
    if (existing != null) return existing;
    late final Future<Map<String, dynamic>> request;
    final viewAs = _subject?.userId;
    request =
        (viewAs == null
                ? PayslipService(widget.session).fetchMyPayslip(month)
                : _fetchSubjectPayslip(month, viewAs))
        .catchError((Object error, StackTrace stack) {
          if (identical(_payslipRequest, request)) _payslipRequest = null;
          Error.throwWithStackTrace(error, stack);
        });
    return _payslipRequest = request;
  }

  Future<Map<String, dynamic>> _fetchSubjectPayslip(
    String month,
    int viewAs,
  ) async {
    final payroll = await PayslipService(
      widget.session,
    ).personalPayroll(month, viewAs: viewAs);
    final amounts = payroll['amounts'];
    if (amounts is! Map) throw Exception('该月份暂无工资条');
    return Map<String, dynamic>.from(amounts);
  }

  Future<void> _toggleMask() async {
    HapticFeedback.selectionClick();
    if (!_masked) {
      _lockSalary();
      return;
    }
    final unlocked = await verifyOrSetupTag4PrivacyLock(
      context,
      session: widget.session,
    );
    if (!mounted || !unlocked) return;
    _showSalaryUntilLockExpires();
  }

  void _lockSalary() {
    _salaryMaskTimer?.cancel();
    _payslipRequest = null;
    Tag4PrivacyLockStore.lock(widget.session.userId);
    if (mounted && !_salaryMasked.value) {
      setState(() => _salaryMasked.value = true);
    }
  }

  void _showSalaryUntilLockExpires() {
    final remaining = Tag4PrivacyLockStore.remainingUnlockTime(
      widget.session.userId,
    );
    if (remaining == Duration.zero) return;
    _salaryMaskTimer?.cancel();
    _salaryMaskTimer = Timer(remaining, _lockSalary);
    setState(() => _salaryMasked.value = false);
  }

  Future<void> _managePrivacyLock() async {
    HapticFeedback.selectionClick();
    final updated = await verifyOrSetupTag4PrivacyLock(
      context,
      session: widget.session,
      forceManage: true,
    );
    if (!mounted || !updated) return;
    if (!_salaryMasked.value) _showSalaryUntilLockExpires();
    showDunesToast(context, '已更新薪酬安全锁');
  }

  void _selectPerspective(Tag4Perspective next) {
    if (_perspective == next || !_access.allows(next)) return;
    HapticFeedback.selectionClick();
    _scrollToTop();
    unawaited(_loadMonth(_monthKey, perspective: next));
  }

  /// 换视角、换员工时回到顶部，让沙丘重新堆的过程看得见。
  void _scrollToTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    unawaited(
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  /// 切换到某位员工的个人视角；传 null 回到自己。
  void _switchSubject(Tag4Subject? next) {
    final target = next?.userId == widget.session.userId ? null : next;
    if (target?.userId == _subject?.userId &&
        _perspective == Tag4Perspective.personal) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _subject = target;
      _payslipRequest = null;
      _liveSnapshot = null;
      _expandedRpIds.clear();
      _rpFilter = 0;
    });
    _scrollToTop();
    unawaited(_loadMonth(_monthKey, perspective: Tag4Perspective.personal));
  }

  Future<void> _pickSubject() async {
    final choice = await showTag4SubjectPicker(
      context,
      loadPeople: _service.loadSwitchablePeople,
      avatarService: _avatarService,
      selfUserId: widget.session.userId,
      selfName: (widget.session.displayName ?? '').trim().isEmpty
          ? '我'
          : widget.session.displayName!.trim(),
      currentUserId: _subject?.userId,
    );
    if (choice == null || !mounted) return;
    _switchSubject(choice.subject);
  }

  /// 三个视角共用的沙丘首屏。它始终排在第一位，原有模块都在它下面。
  Widget _buildDuneBoard() => Tag4DuneBoard(
    key: const ValueKey<String>('tag4-dune-board'),
    perspective: _perspective,
    data: _liveSnapshot,
    loading: _loading,
    masked: _masked,
    selfUserId: widget.session.userId,
    avatarService: _avatarService,
    loadCards: _service.loadPersonCards,
    loadHistory: _service.loadPersonHistory,
    loadYear: (perspective, onProgress) => _service.loadYear(
      year: _currentMonthDate().year,
      perspective: perspective,
      onProgress: onProgress,
    ),
    onOpenMember: (member, members) =>
        _showMemberDetail(member, members: members),
    onViewAs: _canViewAs
        ? (member) => _switchSubject(
            Tag4Subject(
              userId: member.userId,
              name: member.name,
              department: member.department,
              title: member.role,
              avatarPreset: member.avatarPreset,
              avatarObjectKey: member.avatarObjectKey,
              avatarUrl: member.avatarUrl,
            ),
          )
        : null,
    subjectBar: _canViewAs || _subject != null
        ? Tag4SubjectBar(
            subject: _subject,
            onPick: () => unawaited(_pickSubject()),
            onReset: () => _switchSubject(null),
          )
        : null,
  );

  Future<void> _copyExecutiveSummary(Tag4MonthSnapshot data) async {
    final userId = widget.session.userId;
    final version = _snapshotVersion;
    if (!_access.canViewExecutive || _loading) return;
    if (!Tag4PrivacyLockStore.isSessionUnlocked(userId)) {
      final unlocked = await verifyOrSetupTag4PrivacyLock(
        context,
        session: widget.session,
      );
      if (!unlocked || !mounted) return;
    }
    if (!mounted ||
        !_access.canViewExecutive ||
        _snapshotVersion != version ||
        _monthKey != data.monthKey ||
        _perspective != Tag4Perspective.executive ||
        !Tag4PrivacyLockStore.isSessionUnlocked(userId)) {
      return;
    }
    final text = StringBuffer()
      ..writeln('【沙丘 · 标签四月度汇报（${data.monthLabel}）】')
      ..writeln(
        '全员 ${data.companyHeadcount} 人 | 实发薪酬 ${formatTag4Currency(data.companyTotalPayroll, masked: false)} | 公司平均绩效系数 ${data.companyEfficiencyRatio}',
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

  void _showMemberDetail(
    Tag4TeamMember member, {
    List<Tag4TeamMember> members = const [],
  }) {
    final choices = members.any((item) => item.userId == member.userId)
        ? members
        : [member];
    var index = choices.indexWhere((item) => item.userId == member.userId);
    final monthLabel = _data.monthLabel;
    Widget detail(BuildContext context) => StatefulBuilder(
      builder: (context, update) => ValueListenableBuilder<bool>(
        valueListenable: _salaryMasked,
        builder: (context, masked, child) => _MemberDetailCard(
          member: choices[index],
          masked: _masked || !_access.canViewManager,
          monthLabel: monthLabel,
          avatarService: _avatarService,
          onClose: () => Navigator.of(context).pop(),
          memberPosition: choices.length > 1
              ? '${index + 1} / ${choices.length}'
              : '',
          onPrevious: index > 0 ? () => update(() => index--) : null,
          onNext: index + 1 < choices.length
              ? () => update(() => index++)
              : null,
        ),
      ),
    );
    if (MediaQuery.sizeOf(context).width >= 640) {
      showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        builder: (context) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: detail(context),
          ),
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: detail,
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

    final isCompactHeader = MediaQuery.sizeOf(context).width < 600;
    final turtleAskButton = TurtleAskButton(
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
    );
    final monthStepper = Container(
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
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Icon(
                Icons.chevron_left_rounded,
                size: 16,
                color: isDark ? Colors.white70 : DunesColors.brandPurple,
              ),
            ),
          ),
          InkWell(
            onTap: _openMonthPicker,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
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
            onTap: _canStepNextMonth ? () => _stepMonth(1) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: _canStepNextMonth
                    ? (isDark ? Colors.white70 : DunesColors.brandPurple)
                    : sub.withValues(alpha: 0.35),
              ),
            ),
          ),
        ],
      ),
    );
    final utilityButtons = <Widget>[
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
        message: _masked ? '验证显示薪资金额（长按可切换手势/安全码）' : '隐藏薪资金额（长按可切换手势/安全码）',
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
            child: Icon(Icons.lock_reset_rounded, size: 16, color: ink),
          ),
        ),
      ),
    ];

    return ColoredBox(
      color: pageBg,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 顶部精细导航栏
            Container(
              padding: EdgeInsets.fromLTRB(
                isCompactHeader ? 6 : 10,
                isCompactHeader ? 6 : 10,
                14,
                12,
              ),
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
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: ink,
                            height: 1.15,
                          ),
                        ),
                      ),
                      if (!isCompactHeader) ...[
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: turtleAskButton,
                        ),
                        monthStepper,
                        const SizedBox(width: 8),
                      ],
                      ...utilityButtons,
                    ],
                  ),
                  if (isCompactHeader) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Row(
                        children: [
                          monthStepper,
                          const Spacer(),
                          turtleAskButton,
                        ],
                      ),
                    ),
                  ],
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
                  final side = ((constraints.maxWidth - 1120) / 2).clamp(
                    isWide ? 24.0 : 16.0,
                    double.infinity,
                  );
                  final sections = !_access.canViewPersonal
                      ? <Widget>[const Center(child: Text('当前账号未开通标签四'))]
                      : _liveSnapshot == null
                      ? <Widget>[
                          _buildDuneBoard(),
                          if (!_loading)
                            Center(
                              child: TextButton(
                                onPressed: () =>
                                    _loadMonth(_monthKey, showToast: true),
                                child: const Text('加载失败，点击重试'),
                              ),
                            ),
                        ]
                      : <Widget>[
                          _buildDuneBoard(),
                          const SizedBox(height: 16),
                          ...switch (_perspective) {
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
                        ];
                  final slivers = <Widget>[];
                  var boxes = <Widget>[];
                  for (final section in sections) {
                    if (section is _Tag4SliverCard) {
                      if (boxes.isNotEmpty) {
                        slivers.add(SliverList.list(children: boxes));
                        boxes = [];
                      }
                      slivers.add(section);
                    } else {
                      boxes.add(section);
                    }
                  }
                  if (boxes.isNotEmpty) {
                    slivers.add(SliverList.list(children: boxes));
                  }
                  return RefreshIndicator(
                    color: DunesColors.brandPurple,
                    onRefresh: () => _loadMonth(_monthKey, showToast: true),
                    child: CustomScrollView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(side, 16, side, 36),
                          sliver: SliverMainAxisGroup(slivers: slivers),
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
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 视角一：员工本人视角
  // ═══════════════════════════════════════════════════════════════════════════
  List<Widget> _buildPersonalView(
    Tag4MonthSnapshot data, {
    required bool isWide,
  }) {
    final hero = _PersonalHeroCard(
      data: data,
      masked: _masked,
      session: widget.session,
      subject: _subject,
      avatarService: _avatarService,
      onToggleMask: () => unawaited(_toggleMask()),
    );
    final dimensions = _DimensionsCard(
      dimensions: data.dimensions,
      scoringProfile: data.scoringProfile,
      windowLabel: data.windowLabel,
      windowSelector: _buildWindowChipRow(),
      // 本地 AI 接入用的是登录人自己的凭证，看别人时不显示。
      session: _subject == null ? widget.session : null,
      onRefreshAfterMcp: () =>
          unawaited(_loadMonth(_monthKey, forceRefresh: true)),
    );
    final salary = PayslipCard(
      key: ValueKey('payslip-$_monthKey-$_snapshotVersion'),
      session: widget.session,
      month: _monthKey,
      masked: _masked,
      onRequestUnlock: () => unawaited(_toggleMask()),
      loadAmounts: _loadUnlockedPayslip,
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

    return <Widget>[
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
    ];
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 视角二：主管团队视角（老板权限下按部门分组展示，可下钻任意部门）
  // ═══════════════════════════════════════════════════════════════════════════
  List<Widget> _buildManagerView(
    Tag4MonthSnapshot data, {
    required bool isWide,
  }) {
    final scope = _Tag4DepartmentScope(data, data.teamMembers);
    final activeId = scope.resolve(_managerDepartmentId);
    final activeDept = scope.names[activeId];
    final scopedMembers = scope.membersAt(activeId);
    final scopedOwnerIds = scopedMembers.map((m) => m.userId).toSet();
    final q = _searchQuery.trim().toLowerCase();
    final avgCoef = scopedMembers.isEmpty
        ? 0.0
        : scopedMembers.fold<double>(0, (s, m) => s + m.coefficient) /
              scopedMembers.length;
    final paidMembers = scopedMembers
        .where((member) => member.hasPayroll)
        .toList();
    final payout = paidMembers.fold<double>(
      0,
      (sum, member) => sum + member.netSalary,
    );
    final teamRpNet = scopedMembers.fold<double>(
      0,
      (sum, member) => sum + member.rewardPenaltyNet,
    );
    final filteredMembers = scopedMembers
        .where((m) {
          if (_teamFilter == 1 && !tag4IsHighGrade(m.grade)) {
            return false;
          }
          if (_teamFilter == 2 && !m.needsAttention) return false;
          return _matchesMember(m, q);
        })
        .toList(growable: false);
    final filteredIds = filteredMembers.map((m) => m.userId).toSet();
    final filteredGantt = data.teamGantt
        .where(
          (item) =>
              scopedOwnerIds.contains(item.ownerUserId) &&
              (q.isEmpty ||
                  filteredIds.contains(item.ownerUserId) ||
                  '${item.title} ${item.detail}'.toLowerCase().contains(q)),
        )
        .toList(growable: false);
    final scopedPendingDecisions = data.pendingDecisions
        .where((decision) => scopedOwnerIds.contains(decision.userId))
        .toList(growable: false);

    return <Widget>[
      if (scope.names.isNotEmpty) ...[
        _OrganizationNavigator(
          scope: scope,
          activeId: activeId,
          onSelect: (id) => setState(() => _managerDepartmentId = id),
        ),
        const SizedBox(height: 14),
      ],
      Tag4StaggerReveal(
        index: 0,
        child: _Tag4SpotlightSearchBar(
          controller: _searchController,
          query: _searchQuery,
          placeholder: '搜索团队部门、成员、岗位或标签…',
          departments: scope.searchCategories,
          allMembers: scopedMembers,
          selectedDeptId: activeId,
          masked: _masked,
          avatarService: _avatarService,
          showDepartmentChips: false,
          onQueryChanged: (value) => setState(() => _searchQuery = value),
          onSelectDept: (id) => setState(() => _managerDepartmentId = id),
          onSelectMember: (member) =>
              _showMemberDetail(member, members: scopedMembers),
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
              value: '${scopedMembers.length} 人',
              sub: activeDept ?? data.teamName,
              accent: DunesColors.brandPurple,
            ),
            _KpiTileData(
              label: '平均绩效系数',
              value: avgCoef.toStringAsFixed(2),
              sub:
                  '高潜占比 ${scopedMembers.isEmpty ? 0 : ((scopedMembers.where((m) => tag4IsHighGrade(m.grade)).length * 100) / scopedMembers.length).round()}%',
              accent: const Color(0xFF3B6E96),
            ),
            _KpiTileData(
              label: '实发薪酬',
              value: paidMembers.isEmpty
                  ? '—'
                  : formatTag4Currency(payout, masked: _masked),
              sub: paidMembers.isEmpty
                  ? '暂无工资条'
                  : '已同步 ${paidMembers.length} 人工资条',
              accent: const Color(0xFF2F8F7E),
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
          subtitle: data.hasScopedTaskSource
              ? '按成员展示当月任务排期与实际进度，点击甘特条查看任务详情'
              : '千机任务源暂不可用',
          items: filteredGantt,
          limitInitialRows: true,
          totalDays: data.totalDays,
          todayDay: data.todayDay,
          masked: _masked,
        ),
      ),
      const SizedBox(height: 16),
      // 待主管确认的奖惩提报
      _Tag4SliverCard(
        title: activeDept != null ? '$activeDept · 待处理绩效提报' : '待处理绩效提报',
        subtitle: '本区同步 HR 绩效待处理提报，审批在绩效流程中完成',
        trailing: _CountBadge(count: scopedPendingDecisions.length),
        sliver: scopedPendingDecisions.isEmpty
            ? const SliverToBoxAdapter(
                child: _Tag4EmptyRows(text: '当前范围暂无待处理的绩效提报'),
              )
            : SliverList.builder(
                itemCount: scopedPendingDecisions.length,
                itemBuilder: (context, i) => Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                  child: _PendingDecisionRow(
                    item: scopedPendingDecisions[i],
                    masked: _masked,
                  ),
                ),
              ),
      ),
      const SizedBox(height: 16),
      _Tag4SliverCard(
        title: activeDept != null ? '$activeDept · 成员标签与奖惩画像' : '成员标签与奖惩画像',
        subtitle: '四维评分口径：${data.windowLabel} · 点击任意成员查看雷达、工资与奖惩详情',
        trailing: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _buildWindowChipRow(),
            _FilterChipRow(
              labels: const ['全部', '高潜激励', '需关注'],
              selectedIndex: _teamFilter,
              onSelect: (v) => setState(() => _teamFilter = v),
            ),
          ],
        ),
        sliver: _PaginatedMemberDirectory(
          key: ValueKey((activeId, _teamFilter, q)),
          members: filteredMembers,
          masked: _masked,
          isWide: isWide,
          avatarService: _avatarService,
          emptyText: '暂无符合条件的团队成员',
          onTapMember: (member) =>
              _showMemberDetail(member, members: filteredMembers),
        ),
      ),
    ];
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 视角三：老板 / HR 全局视角
  // ═══════════════════════════════════════════════════════════════════════════
  List<Widget> _buildExecutiveView(
    Tag4MonthSnapshot data, {
    required bool isWide,
  }) {
    final scope = _Tag4DepartmentScope(data, data.companyDirectory);
    final selectedId = scope.resolve(_executiveDepartmentId);
    final selectedDept = selectedId == null ? null : scope.summary(selectedId);
    final departmentCards = scope
        .children(selectedId)
        .map(scope.summary)
        .toList();
    if (departmentCards.isEmpty && selectedDept != null) {
      departmentCards.add(selectedDept);
    }
    final maxDeptPayroll = departmentCards.fold<double>(
      1,
      (max, department) =>
          department.totalPayroll > max ? department.totalPayroll : max,
    );
    final q = _searchQuery.trim().toLowerCase();
    final organizationMembers = scope.membersAt(selectedId);
    final organizationUserIds = organizationMembers
        .map((member) => member.userId)
        .toSet();
    final scopedMembers = organizationMembers
        .where((member) => _matchesMember(member, q))
        .toList(growable: false);
    final buckets = [
      for (final grade in data.gradeDistribution)
        Tag4GradeBucket(
          grade: grade.grade,
          count: organizationMembers
              .where((member) => member.grade == grade.grade)
              .length,
          ratio: organizationMembers.isEmpty
              ? 0
              : organizationMembers
                        .where((member) => member.grade == grade.grade)
                        .length /
                    organizationMembers.length,
          color: grade.color,
        ),
    ];
    final selectedDepartmentIds = scope.descendants(selectedId);
    final scopedGantt = [
      for (final item in data.companyGantt)
        if (selectedId == null ||
            organizationUserIds.contains(item.ownerUserId) ||
            (item.ownerUserId == null &&
                selectedDepartmentIds.contains(item.departmentId)))
          item,
    ];

    return <Widget>[
      if (scope.names.isNotEmpty) ...[
        _OrganizationNavigator(
          scope: scope,
          activeId: selectedId,
          onSelect: (id) => setState(() => _executiveDepartmentId = id),
        ),
        const SizedBox(height: 14),
      ],
      Tag4StaggerReveal(
        index: 0,
        child: _Tag4SpotlightSearchBar(
          controller: _searchController,
          query: _searchQuery,
          placeholder: '搜索任意部门或员工姓名、岗位、绩效档位...',
          departments: scope.searchCategories,
          allMembers: organizationMembers,
          selectedDeptId: selectedId,
          masked: _masked,
          avatarService: _avatarService,
          showDepartmentChips: false,
          onQueryChanged: (v) => setState(() => _searchQuery = v),
          onSelectDept: (id) => setState(() => _executiveDepartmentId = id),
          onSelectMember: (member) =>
              _showMemberDetail(member, members: organizationMembers),
        ),
      ),
      const SizedBox(height: 14),
      if (selectedDept != null) ...[
        _DepartmentFocusBanner(
          dept: selectedDept,
          masked: _masked,
          onClear: () => setState(() => _executiveDepartmentId = null),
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
                      (alert) => organizationUserIds.contains(alert.userId),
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
            subtitle: '查看当月绩效预警以及高绩效成员汇总',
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
      if (departmentCards.isNotEmpty) ...[
        _DepartmentEfficiencyMatrixCard(
          departments: departmentCards,
          selectedId: selectedId,
          masked: _masked,
          onSelect: (id) => setState(
            () => _executiveDepartmentId = selectedId == id ? null : id,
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
          subtitle: data.hasScopedTaskSource
              ? '按经营战略、部门交付与薪酬结算查看月度进度'
              : '千机任务源暂不可用 · 当前展示绩效与工资同步进度',
          items: scopedGantt,
          limitInitialRows: true,
          totalDays: data.totalDays,
          todayDay: data.todayDay,
          masked: _masked,
          enableCategoryFilter: true,
        ),
      ),
      const SizedBox(height: 16),
      if (isWide)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              flex: 6,
              child: _DepartmentPayrollCard(
                departments: departmentCards,
                maxPayroll: maxDeptPayroll,
                selectedId: selectedId,
                masked: _masked,
                onSelect: (id) => setState(
                  () => _executiveDepartmentId = selectedId == id ? null : id,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 5,
              child: _GradeDistributionCard(
                buckets: buckets,
                selectedDept: selectedDept,
                masked: _masked,
              ),
            ),
          ],
        )
      else ...[
        _DepartmentPayrollCard(
          departments: departmentCards,
          maxPayroll: maxDeptPayroll,
          selectedId: selectedId,
          masked: _masked,
          onSelect: (id) => setState(
            () => _executiveDepartmentId = selectedId == id ? null : id,
          ),
        ),
        const SizedBox(height: 14),
        _GradeDistributionCard(
          buckets: buckets,
          selectedDept: selectedDept,
          masked: _masked,
        ),
      ],
      const SizedBox(height: 16),
      _Tag4SliverCard(
        title: selectedDept == null
            ? '组织成员标签与薪酬速查'
            : '${selectedDept.name} · 成员标签与薪酬明细',
        subtitle: '四维评分口径：${data.windowLabel} · 点击任意成员查看四维雷达画像、本月实发与奖惩明细',
        trailing: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _buildWindowChipRow(),
            _CountBadge(count: scopedMembers.length, suffix: '人'),
          ],
        ),
        sliver: _PaginatedMemberDirectory(
          key: ValueKey((selectedId, q)),
          members: scopedMembers,
          masked: _masked,
          isWide: isWide,
          avatarService: _avatarService,
          emptyText: '未找到匹配的成员，请尝试更换部门或关键词',
          onTapMember: (member) =>
              _showMemberDetail(member, members: scopedMembers),
          departments: selectedId == null && q.isEmpty
              ? departmentCards
              : const [],
          departmentMembers: scope.membersAt,
          onFocusDepartment: (id) =>
              setState(() => _executiveDepartmentId = id),
        ),
      ),
    ];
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
    required this.subject,
    required this.avatarService,
    required this.onToggleMask,
  });

  final Tag4MonthSnapshot data;
  final bool masked;
  final AuthSession session;
  final Tag4Subject? subject;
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
                seed: subject?.userId ?? session.userId,
                size: 44,
                avatarPreset: subject == null
                    ? session.avatarPreset
                    : subject!.avatarPreset,
                avatarObjectKey: subject?.avatarObjectKey,
                avatarUrl: subject == null
                    ? session.avatarUrl
                    : subject!.avatarUrl,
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
                _HeroStat(
                  label: '任务按期率',
                  value: data.hasTaskOnTimeData
                      ? '${data.taskOnTimeRate}%'
                      : '—',
                ),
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

class _DimensionsCard extends StatefulWidget {
  const _DimensionsCard({
    required this.dimensions,
    required this.scoringProfile,
    this.windowLabel = '近 30 天',
    this.windowSelector,
    this.session,
    this.onRefreshAfterMcp,
  });

  final List<Tag4DimensionScore> dimensions;
  final String scoringProfile;
  final String windowLabel;
  final Widget? windowSelector;
  final AuthSession? session;
  final VoidCallback? onRefreshAfterMcp;

  @override
  State<_DimensionsCard> createState() => _DimensionsCardState();
}

class _DimensionsCardState extends State<_DimensionsCard> {
  int _selectedIndex = 0;

  @override
  void didUpdateWidget(covariant _DimensionsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex >= widget.dimensions.length) {
      _selectedIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final dims = widget.dimensions;
    final safeIdx = dims.isEmpty ? 0 : _selectedIndex.clamp(0, dims.length - 1);
    final selected = dims.isEmpty ? null : dims[safeIdx];

    return _SectionCard(
      title: '沙丘四维标签画像',
      subtitle: widget.scoringProfile.isEmpty
          ? '${widget.windowLabel} 滚动统计 · 点击雷达维度切换详情'
          : '${widget.windowLabel} 滚动统计 · 岗位口径 ${widget.scoringProfile}',
      trailing: widget.windowSelector,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Tag4RadarChart(
              dimensions: dims,
              size: 196,
              selectedIndex: safeIdx,
              showSelectedBanner: false,
              onSelectDimension: (i) => setState(() => _selectedIndex = i),
            ),
          ),
          if (selected != null) ...<Widget>[
            const SizedBox(height: 14),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: Container(
                key: ValueKey<String>(
                  'dim-$safeIdx-${selected.name}-${selected.score}-${selected.status}',
                ),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: selected.color.withValues(alpha: isDark ? 0.12 : 0.06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected.color.withValues(alpha: 0.24),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: selected.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            selected.name,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: ink,
                            ),
                          ),
                        ),
                        Text(
                          selected.hasData
                              ? '${selected.score} 分${selected.status == 'partial' ? ' · 部分数据' : ''}'
                              : selected.statusLabel,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: selected.color,
                            fontFeatures: _kTnum,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: 0,
                          end: selected.hasData
                              ? (selected.score / 100).clamp(0.0, 1.0)
                              : 0,
                        ),
                        duration: const Duration(milliseconds: 420),
                        curve: Curves.easeOutCubic,
                        builder: (context, v, _) {
                          return LinearProgressIndicator(
                            value: v,
                            minHeight: 7,
                            backgroundColor: selected.color.withValues(
                              alpha: isDark ? 0.22 : 0.14,
                            ),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              selected.color,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    _DimensionEvidenceTile(
                      dimension: selected,
                      showTitle: false,
                      extraAction:
                          selected.kind == Tag4DimensionKind.ai &&
                              widget.session != null
                          ? TextButton.icon(
                              onPressed: () => showTag4LocalAIMcpDialog(
                                context,
                                session: widget.session!,
                                onUpdated: widget.onRefreshAfterMcp,
                              ),
                              icon: const Icon(Icons.hub_rounded, size: 15),
                              label: const Text('接入本地 AI'),
                              style: TextButton.styleFrom(
                                foregroundColor: DunesColors.brandPurple,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            )
                          : null,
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
  const _PendingDecisionRow({required this.item, required this.masked});

  final Tag4PendingDecision item;
  final bool masked;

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
              if (item.hasAmount)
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
              const _StatusPill(label: '待处理', color: Color(0xFFB07A2B)),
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
    required this.memberPosition,
    this.onPrevious,
    this.onNext,
  });

  final Tag4TeamMember member;
  final bool masked;
  final String monthLabel;
  final ConversationService avatarService;
  final VoidCallback onClose;
  final String memberPosition;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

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
            if (memberPosition.isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: onPrevious,
                    tooltip: '上一位成员',
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    memberPosition,
                    style: const TextStyle(fontFeatures: _kTnum),
                  ),
                  IconButton(
                    onPressed: onNext,
                    tooltip: '下一位成员',
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            _MemberDimensionsSection(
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
              scoringProfile: member.scoringProfile,
              subColor: sub,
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
                    value: member.hasPayroll
                        ? formatTag4Currency(member.netSalary, masked: masked)
                        : '—',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MiniBox(
                    label: '按期率',
                    value: member.hasOnTimeData ? '${member.onTimeRate}%' : '—',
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

bool _matchesMember(Tag4TeamMember member, String query) =>
    query.isEmpty ||
    '${member.name} ${member.role} ${member.department} ${member.grade} ${member.tags.join(' ')}'
        .toLowerCase()
        .contains(query);

class _Tag4DepartmentScope {
  _Tag4DepartmentScope(Tag4MonthSnapshot data, this.members) {
    final parentsById = {
      for (final department in data.organization) department.id: department,
    };
    for (final member in members) {
      names.putIfAbsent(member.departmentId, () => member.department);
      final seen = <int>{};
      int? id = member.departmentId;
      while (id != null && seen.add(id)) {
        final department = parentsById[id];
        if (department == null) break;
        names[id] = department.name;
        parents[id] = department.parentId;
        id = department.parentId;
      }
    }
  }

  final List<Tag4TeamMember> members;
  final names = <int, String>{};
  final parents = <int, int?>{};

  int? resolve(int? id) => names.containsKey(id) ? id : null;

  List<int> path(int? id) {
    final path = <int>[];
    final seen = <int>{};
    while (id != null && names.containsKey(id) && seen.add(id)) {
      path.add(id);
      id = parents[id];
    }
    return path.reversed.toList(growable: false);
  }

  List<int> children(int? id) {
    final children = names.keys
        .where((child) => child != id && resolve(parents[child]) == id)
        .toList();
    return children..sort((a, b) => names[a]!.compareTo(names[b]!));
  }

  Set<int> descendants(int? id) {
    if (id == null) return names.keys.toSet();
    final included = <int>{id};
    final pending = <int>[id];
    while (pending.isNotEmpty) {
      final next = pending.removeLast();
      for (final child in children(next)) {
        if (included.add(child)) pending.add(child);
      }
    }
    return included;
  }

  List<Tag4TeamMember> membersAt(int? id) {
    if (id == null) return members;
    final departments = descendants(id);
    return members
        .where((member) => departments.contains(member.departmentId))
        .toList(growable: false);
  }

  List<Tag4DepartmentSummary> get searchCategories =>
      names.keys.map(summary).toList(growable: false);

  Tag4DepartmentSummary summary(int id) {
    final scoped = membersAt(id);
    const colors = [
      Color(0xFF7B5CD8),
      Color(0xFF3B6E96),
      Color(0xFF2F8F7E),
      Color(0xFFB07A2B),
      Color(0xFF5A458F),
    ];
    return Tag4DepartmentSummary(
      id: id,
      name: names[id] ?? '未分配部门',
      headcount: scoped.length,
      totalPayroll: scoped.fold(
        0.0,
        (total, member) => total + member.netSalary,
      ),
      avgCoefficient: scoped.isEmpty
          ? 0
          : scoped.fold<double>(
                  0,
                  (total, member) => total + member.coefficient,
                ) /
                scoped.length,
      rewardTotal: scoped.fold(
        0.0,
        (total, member) => total + member.rewardTotal,
      ),
      penaltyTotal: scoped.fold(
        0.0,
        (total, member) => total + member.penaltyTotal,
      ),
      topTag: scoped.expand((member) => member.tags).firstOrNull ?? '组织成员',
      color: colors[id % colors.length],
    );
  }
}

class _OrganizationNavigator extends StatelessWidget {
  const _OrganizationNavigator({
    required this.scope,
    required this.activeId,
    required this.onSelect,
  });

  final _Tag4DepartmentScope scope;
  final int? activeId;
  final ValueChanged<int?> onSelect;

  @override
  Widget build(BuildContext context) {
    final ancestors = scope.path(activeId);
    final children = scope.children(activeId);
    final ink = DunesColors.resolve(
      context,
      const Color(0xFF5A458F),
      role: DunesColorRole.foreground,
    );
    return _SectionCard(
      title: '组织架构',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 3,
            children: [
              TextButton(
                onPressed: activeId == null ? null : () => onSelect(null),
                child: const Text('全部部门'),
              ),
              for (final id in ancestors) ...[
                Icon(Icons.chevron_right_rounded, size: 18, color: ink),
                TextButton(
                  onPressed: id == activeId ? null : () => onSelect(id),
                  child: Text(scope.names[id]!),
                ),
              ],
            ],
          ),
          if (children.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final id in children)
                  ActionChip(
                    onPressed: () => onSelect(id),
                    avatar: const Icon(Icons.apartment_rounded, size: 15),
                    label: Text(
                      '${scope.names[id]} · ${scope.membersAt(id).length} 人',
                    ),
                    side: BorderSide(
                      color: DunesColors.brandPurple.withValues(alpha: 0.22),
                    ),
                    shape: const StadiumBorder(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _MemberDimensionsSection extends StatefulWidget {
  const _MemberDimensionsSection({
    required this.dimensions,
    required this.scoringProfile,
    required this.subColor,
  });

  final List<Tag4DimensionScore> dimensions;
  final String scoringProfile;
  final Color subColor;

  @override
  State<_MemberDimensionsSection> createState() =>
      _MemberDimensionsSectionState();
}

class _MemberDimensionsSectionState extends State<_MemberDimensionsSection> {
  int _selectedIndex = 0;

  @override
  void didUpdateWidget(covariant _MemberDimensionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex >= widget.dimensions.length) {
      _selectedIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dims = widget.dimensions;
    final safeIdx = dims.isEmpty ? 0 : _selectedIndex.clamp(0, dims.length - 1);
    final selected = dims.isEmpty ? null : dims[safeIdx];
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Tag4RadarChart(
            size: 164,
            dimensions: dims,
            selectedIndex: safeIdx,
            showSelectedBanner: false,
            onSelectDimension: (i) => setState(() => _selectedIndex = i),
          ),
        ),
        if (widget.scoringProfile.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '岗位口径 · ${widget.scoringProfile} · 点击上方维度切换明细',
            style: TextStyle(fontSize: 12, color: widget.subColor),
          ),
        ],
        if (selected != null) ...[
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Container(
              key: ValueKey<String>(
                'member-dim-$safeIdx-${selected.name}-${selected.score}',
              ),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: selected.color.withValues(alpha: isDark ? 0.12 : 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected.color.withValues(alpha: 0.22),
                ),
              ),
              child: _DimensionEvidenceTile(dimension: selected),
            ),
          ),
        ],
      ],
    );
  }
}

class _DimensionEvidenceTile extends StatelessWidget {
  const _DimensionEvidenceTile({
    required this.dimension,
    this.showTitle = true,
    this.extraAction,
  });

  final Tag4DimensionScore dimension;
  final bool showTitle;
  final Widget? extraAction;

  String _format(num? value) {
    if (value == null) return '—';
    return value == value.round()
        ? value.toInt().toString()
        : value.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final sub = Theme.of(context).colorScheme.onSurfaceVariant;
    final summary = dimension.hasData
        ? '${dimension.score} 分${dimension.status == 'partial' ? ' · 部分数据' : ''}'
        : dimension.statusLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle)
          Text(
            '${dimension.name} · $summary',
            style: TextStyle(
              color: dimension.color,
              fontWeight: FontWeight.w700,
              fontFeatures: _kTnum,
            ),
          ),
        if (dimension.hint.isNotEmpty)
          Text(dimension.hint, style: TextStyle(fontSize: 11.5, color: sub)),
        if (dimension.evidence.isNotEmpty ||
            dimension.kind != null ||
            extraAction != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildEvidence(sub)),
              ?extraAction,
              if (dimension.kind != null)
                Tag4DimensionHelpButton(dimension: dimension),
            ],
          ),
        if (showTitle) const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildEvidence(Color color) {
    if (dimension.evidence.isEmpty) return const SizedBox.shrink();
    return _Tag4EvidenceCollapsible(
      key: ValueKey<String>(
        'evidence-${dimension.name}-${dimension.evidence.length}',
      ),
      title: '查看计算依据 · ${dimension.evidence.length} 项',
      color: color,
      lines: [
        for (final evidence in dimension.evidence)
          '${evidence.source} · ${evidence.label}  ${_format(evidence.numerator)}'
              '${(evidence.denominator ?? 0) > 0 ? ' / ${_format(evidence.denominator)}' : ''}'
              '${(evidence.weight ?? 0) > 0 ? ' · 权重 ${evidence.weight}%' : ''}',
      ],
    );
  }
}

class _Tag4EvidenceCollapsible extends StatefulWidget {
  const _Tag4EvidenceCollapsible({
    super.key,
    required this.title,
    required this.color,
    required this.lines,
  });

  final String title;
  final Color color;
  final List<String> lines;

  @override
  State<_Tag4EvidenceCollapsible> createState() =>
      _Tag4EvidenceCollapsibleState();
}

class _Tag4EvidenceCollapsibleState extends State<_Tag4EvidenceCollapsible> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: widget.color,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in widget.lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      line,
                      style: TextStyle(
                        fontSize: 12,
                        color: widget.color,
                        fontFeatures: _kTnum,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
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
    final title = dept == null ? '全公司薪酬与奖惩全景' : '${dept.name} · 薪酬与奖惩全景';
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
                label: dept == null ? '公司平均绩效系数' : '部门平均绩效系数',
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
    required this.selectedId,
    required this.masked,
    required this.onSelect,
  });

  final List<Tag4DepartmentSummary> departments;
  final int? selectedId;
  final bool masked;
  final ValueChanged<int> onSelect;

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
                final isSelected = selectedId == d.id;
                final perCapita = d.headcount > 0
                    ? d.totalPayroll / d.headcount
                    : 0.0;
                return InkWell(
                  onTap: () => onSelect(d.id),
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
    required this.selectedId,
    required this.masked,
    required this.onSelect,
  });

  final List<Tag4DepartmentSummary> departments;
  final double maxPayroll;
  final int? selectedId;
  final bool masked;
  final ValueChanged<int> onSelect;

  @override
  State<_DepartmentPayrollCard> createState() => _DepartmentPayrollCardState();
}

class _DepartmentPayrollCardState extends State<_DepartmentPayrollCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final departments = widget.departments;
    final maxPayroll = widget.maxPayroll;
    final selectedId = widget.selectedId;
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
              onTap: () => onSelect(visible[i].id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: selectedId == visible[i].id
                      ? visible[i].color.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: selectedId == visible[i].id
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
                        value: masked
                            ? 0
                            : (visible[i].totalPayroll / maxPayroll).clamp(
                                0.0,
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

  static BoxDecoration decoration(bool isDark) {
    final bg = isDark ? const Color(0xFF1E1B2B) : Colors.white;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE9E3F5);
    return BoxDecoration(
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
    );
  }

  static Widget header(
    BuildContext context,
    String title,
    String? subtitle,
    Widget? trailing,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF1D1B29);
    final sub = isDark
        ? Colors.white.withValues(alpha: 0.6)
        : const Color(0xFF6B6680);
    return LayoutBuilder(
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
                          subtitle,
                          style: TextStyle(fontSize: 11.5, color: sub),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null && !stackTrailing) ...[
                  const SizedBox(width: 8),
                  Flexible(child: trailing),
                ],
              ],
            ),
            if (trailing != null && stackTrailing) ...[
              const SizedBox(height: 10),
              SizedBox(width: double.infinity, child: trailing),
            ],
            const SizedBox(height: 14),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: decoration(Theme.of(context).brightness == Brightness.dark),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header(context, title, subtitle, trailing), child],
    ),
  );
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
    required this.selectedDeptId,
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
  final int? selectedDeptId;
  final bool masked;
  final ConversationService avatarService;
  final bool showDepartmentChips;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<int?> onSelectDept;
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
                      selected: selectedDeptId == null,
                      onTap: () => onSelectDept(null),
                    ),
                    for (final dept in departments) ...[
                      const SizedBox(width: 7),
                      _DeptFilterPill(
                        label: '${dept.name} (${dept.headcount})',
                        selected: selectedDeptId == dept.id,
                        onTap: () => onSelectDept(
                          selectedDeptId == dept.id ? null : dept.id,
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
                                    onPressed: () => onSelectDept(d.id),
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
                                        matchedMembers[i].hasPayroll
                                            ? formatTag4Currency(
                                                matchedMembers[i].netSalary,
                                                masked: masked,
                                              )
                                            : '—',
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
class _Tag4SliverCard extends StatelessWidget {
  const _Tag4SliverCard({
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.sliver,
  });

  final String title;
  final String subtitle;
  final Widget trailing;
  final Widget sliver;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedSliver(
      decoration: _SectionCard.decoration(dark),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: _SectionCard.header(context, title, subtitle, trailing),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            sliver: sliver,
          ),
        ],
      ),
    );
  }
}

class _Tag4EmptyRows extends StatelessWidget {
  const _Tag4EmptyRows({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Center(
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    ),
  );
}

class _PaginatedMemberDirectory extends StatefulWidget {
  const _PaginatedMemberDirectory({
    super.key,
    required this.members,
    required this.masked,
    required this.isWide,
    required this.avatarService,
    required this.emptyText,
    required this.onTapMember,
    this.departments = const [],
    this.departmentMembers,
    this.onFocusDepartment,
  });

  final List<Tag4TeamMember> members;
  final bool masked;
  final bool isWide;
  final ConversationService avatarService;
  final String emptyText;
  final ValueChanged<Tag4TeamMember> onTapMember;
  final List<Tag4DepartmentSummary> departments;
  final List<Tag4TeamMember> Function(int id)? departmentMembers;
  final ValueChanged<int>? onFocusDepartment;

  @override
  State<_PaginatedMemberDirectory> createState() =>
      _PaginatedMemberDirectoryState();
}

class _PaginatedMemberDirectoryState extends State<_PaginatedMemberDirectory> {
  static const _batch = 12;
  int _limit = _batch;

  void _loadMore() => setState(() => _limit += _batch);

  @override
  Widget build(BuildContext context) {
    final total = widget.members.length;
    if (total == 0) {
      return SliverToBoxAdapter(child: _Tag4EmptyRows(text: widget.emptyText));
    }
    final shown = _limit.clamp(0, total);
    final columns = widget.isWide ? 2 : 1;
    final rows = <WidgetBuilder>[];
    var remaining = shown;
    final included = <int>{};
    void addRows(
      Iterable<Tag4TeamMember> members, [
      Tag4DepartmentSummary? dept,
    ]) {
      final batch = members
          .where((m) => included.add(m.userId))
          .take(remaining)
          .toList();
      if (batch.isEmpty) return;
      remaining -= batch.length;
      if (dept != null) {
        rows.add(
          (context) => Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(
                Icons.apartment_rounded,
                size: 16,
                color: DunesColors.brandPurple,
              ),
              Text(dept.name, style: Theme.of(context).textTheme.titleSmall),
              _CountBadge(count: dept.headcount),
              Text(
                '均系数 ${dept.avgCoefficient.toStringAsFixed(2)} · 奖惩 '
                '${formatTag4Currency(dept.netRewardPenalty, masked: widget.masked, showSign: true)}',
                style: const TextStyle(fontFeatures: _kTnum),
              ),
              TextButton.icon(
                onPressed: () => widget.onFocusDepartment?.call(dept.id),
                icon: const Icon(Icons.filter_center_focus_rounded, size: 15),
                label: const Text('聚焦该部门'),
              ),
            ],
          ),
        );
      }
      for (var i = 0; i < batch.length; i += columns) {
        final left = batch[i];
        final right = columns == 2 && i + 1 < batch.length
            ? batch[i + 1]
            : null;
        rows.add(
          (context) => columns == 1
              ? _member(left)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _member(left)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: right == null
                          ? const SizedBox.shrink()
                          : _member(right),
                    ),
                  ],
                ),
        );
      }
    }

    for (final dept in widget.departments) {
      if (remaining == 0) break;
      addRows(widget.departmentMembers!(dept.id), dept);
    }
    if (remaining > 0) addRows(widget.members);

    return SliverMainAxisGroup(
      slivers: [
        SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, index) => Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 10),
            child: rows[index](context),
          ),
        ),
        if (shown < total)
          SliverLayoutBuilder(
            builder: (context, constraints) {
              if (constraints.remainingPaintExtent > 0 &&
                  constraints.scrollOffset < 48) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _limit == shown) _loadMore();
                });
              }
              return SliverToBoxAdapter(
                child: TextButton(
                  onPressed: _loadMore,
                  child: Text(
                    '已展示 $shown / $total 人 · 点击或下滑继续加载',
                    style: const TextStyle(fontFeatures: _kTnum),
                  ),
                ),
              );
            },
          )
        else if (total > _batch)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Center(
                child: Text(
                  '已展示 $shown / $total 人',
                  style: const TextStyle(fontFeatures: _kTnum),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _member(Tag4TeamMember member) => _TeamMemberRow(
    member: member,
    masked: widget.masked,
    avatarService: widget.avatarService,
    onTap: () => widget.onTapMember(member),
  );
}
