import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/navigation/navigation_controller.dart';
import '../../core/theme/dunes_page_transition.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../chat/assistant_ui_kit.dart';
import '../auth/auth_session.dart';
import '../chat/assistant_transcript_support.dart';
import '../chat/chat_widgets.dart';
import '../conversation/conversation_models.dart';
import '../conversation/conversation_realtime_hub.dart';
import '../conversation/conversation_realtime_service.dart';
import '../conversation/conversation_service.dart';
import '../conversation/inbox_format.dart';
import '../desktop/windows_desktop_tray.dart';
import '../shell/dunes_toast.dart';
import '../tasks/native_task_action_page.dart';
import '../tasks/native_task_daily_report_page.dart';
import '../weekly_report/native_weekly_report_page.dart';
import '../tasks/native_task_detail_page.dart';
import '../tasks/task_api.dart';
import '../tasks/task_first_use_guide.dart';
import '../tasks/task_link_models.dart';
import '../tasks/task_models.dart';
import '../tasks/task_widgets.dart';
import 'meeting_suggestion_im_card.dart';

/// 任务助手：通知流，并保留当前用户负责的进行中子目标入口。
class NativeTaskAssistantPage extends StatefulWidget {
  const NativeTaskAssistantPage({
    super.key,
    required this.session,
    required this.conversationHint,
    this.navigation,
    this.showBackButton = true,
    this.autoMarkRead = true,
    this.onBack,
    this.onConversationRead,
  });

  final AuthSession session;
  final NativeConversation conversationHint;
  final DunesNavigationController? navigation;
  final bool showBackButton;
  final bool autoMarkRead;
  final VoidCallback? onBack;
  final ValueChanged<int>? onConversationRead;

  @override
  State<NativeTaskAssistantPage> createState() =>
      _NativeTaskAssistantPageState();
}

class _NativeTaskAssistantPageState extends State<NativeTaskAssistantPage> {
  late final ConversationService _service = ConversationService(
    session: widget.session,
  );
  late final TaskApi _taskApi = TaskApi(widget.session);
  final List<NativeChatMessage> _messages = [];
  final Map<int, String> _parentTitleById = {};
  final ScrollController _scroll = ScrollController();
  List<TaskItem> _tasks = const [];
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasMore = false;
  bool _awayFromLatest = false;
  bool _userScrollActive = false;
  int _latestJumpGen = 0;
  DateTime? _userScrollHoldUntil;
  bool _showTasks = false;
  bool _clearing = false;
  int? _detailTaskId;
  int _detailReloadTick = 0;
  bool _showDailyReport = false;
  DateTime? _dailyReportDate;
  bool _dailyTeamCalendar = false;
  bool _dailyPending = false;
  bool _guideAutoStarted = false;
  bool _activeTasksGuideStarted = false;
  int _resolvedConvId = 0;
  String? _error;
  StreamSubscription<ConversationRealtimeEvent>? _rtSub;
  Timer? _rtDebounce;

  int get _convId => widget.conversationHint.id;

  @override
  void initState() {
    super.initState();
    _syncBackInterceptor();
    _scroll.addListener(_onScroll);
    _loadMessages();
    unawaited(_refreshDailyStatus());
    // 页面常驻（尤其 PC 双栏）时新通知实时进屏，不依赖重新打开
    final realtime = ConversationRealtimeHub.instance.of(widget.session);
    unawaited(realtime.connect());
    _rtSub = realtime.events.listen(_onRealtime);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_showGuide());
    });
  }

  Future<void> _showGuide({bool force = false}) async {
    if (!force && _guideAutoStarted) return;
    if (!force) _guideAutoStarted = true;
    await showTaskFirstUseGuide(
      context,
      userId: widget.session.userId,
      page: TaskGuidePage.assistant,
      force: force,
    );
  }

  Future<void> _showActiveTasksGuide({bool force = false}) async {
    if (!force && _activeTasksGuideStarted) return;
    if (!force) _activeTasksGuideStarted = true;
    await showTaskFirstUseGuide(
      context,
      userId: widget.session.userId,
      page: TaskGuidePage.assistantActiveTasks,
      force: force,
    );
  }

  @override
  void dispose() {
    _rtSub?.cancel();
    _rtDebounce?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _clearBackInterceptor();
    super.dispose();
  }

  @override
  void didUpdateWidget(NativeTaskAssistantPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.autoMarkRead && widget.autoMarkRead) {
      unawaited(_markReadIfViewing());
    }
  }

  void _onRealtime(ConversationRealtimeEvent event) {
    if (_resolvedConvId <= 0 || event.conversationId != _resolvedConvId) {
      return;
    }
    // 已读上报会回推 conversation_updated。若据此整页刷新+跳底，
    // 会和 mark-read 形成循环，上滑会被反复拽回底部。
    if (event.type != 'message') return;
    _rtDebounce?.cancel();
    _rtDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted && !_showTasks) unawaited(_loadMessages(silent: true));
    });
  }

  bool get _hasInternalBack =>
      _detailTaskId != null || _showDailyReport || _showTasks;

  void _installBackInterceptor() {
    final nav = widget.navigation;
    if (nav == null) return;
    nav.canBackInterceptor = _canHandleInternalBack;
    nav.backInterceptor = _handleInternalBack;
  }

  void _clearBackInterceptor() {
    final nav = widget.navigation;
    if (nav == null) return;
    if (nav.canBackInterceptor == _canHandleInternalBack) {
      nav.canBackInterceptor = null;
    }
    if (nav.backInterceptor == _handleInternalBack) {
      nav.backInterceptor = null;
    }
  }

  void _syncBackInterceptor() {
    if (_hasInternalBack) {
      _installBackInterceptor();
    } else {
      _clearBackInterceptor();
    }
  }

  bool _canHandleInternalBack() => _hasInternalBack;

  bool _handleInternalBack() {
    if (_showDailyReport) {
      _closeDailyReport();
      return true;
    }
    if (_detailTaskId != null) {
      _closeTaskDetail();
      return true;
    }
    if (_showTasks) {
      setState(() {
        _showTasks = false;
        _error = null;
        _loading = false;
      });
      _syncBackInterceptor();
      return true;
    }
    return false;
  }

  void _openTaskDetail(int taskId) {
    if (taskId <= 0) return;
    setState(() {
      _detailTaskId = taskId;
      _detailReloadTick++;
    });
    _syncBackInterceptor();
  }

  void _closeTaskDetail() {
    setState(() => _detailTaskId = null);
    _syncBackInterceptor();
  }

  Future<void> _refreshDailyStatus() async {
    try {
      final bundle = await _taskApi.getDailyReport();
      if (!mounted) return;
      setState(
        () => _dailyPending =
            bundle.canSubmit && bundle.report?.submitted != true,
      );
    } catch (_) {}
  }

  void _openDailyReport({String? reportDate, bool teamCalendar = false}) {
    DateTime? parsed;
    if (reportDate != null && reportDate.trim().isNotEmpty) {
      parsed = DateTime.tryParse(reportDate.trim());
    }
    setState(() {
      _showDailyReport = true;
      _dailyReportDate = parsed;
      _dailyTeamCalendar = teamCalendar;
    });
    _syncBackInterceptor();
  }

  Widget _compactHeaderAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? color,
    bool showDot = false,
    bool busy = false,
  }) {
    final tint = DunesColors.resolve(context, color ?? DunesColors.text2);
    return IconButton(
      tooltip: tooltip,
      onPressed: busy ? null : onPressed,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      icon: busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 20, color: tint),
                if (showDot)
                  Positioned(
                    right: -1,
                    top: -1,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: DunesColors.resolveNullable(
                          context,
                          const Color(0xFFE11D48),
                          role: DunesColorRole.surface,
                        ),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  void _closeDailyReport() {
    setState(() {
      _showDailyReport = false;
      _dailyReportDate = null;
      _dailyTeamCalendar = false;
    });
    _syncBackInterceptor();
    unawaited(_refreshDailyStatus());
    unawaited(_markReadIfViewing());
  }

  Future<void> _loadMessages({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      var id = _convId;
      if (id <= 0) {
        id = (await _service.ensureTaskAssistantSession()).id;
      }
      if (id <= 0) throw Exception('任务助手会话无效');
      _resolvedConvId = id;
      unawaited(
        ConversationRealtimeHub.instance
            .of(widget.session)
            .ensureConversationSubscription(id),
      );
      final messages = await _service.fetchMessagePage(id);
      await _markReadIfViewing();
      if (!mounted) return;
      final next = silent
          ? mergeLatestAssistantMessages(
              current: List<NativeChatMessage>.from(_messages),
              latest: messages.items,
            )
          : messages.items;
      if (silent && assistantTranscriptUnchanged(_messages, next)) {
        return;
      }
      setState(() {
        _messages
          ..clear()
          ..addAll(next);
        if (!silent) {
          _hasMore = messages.hasMore;
          _loading = false;
        }
      });
      if (!silent) {
        _scrollToLatestOnEnter();
      } else {
        _jumpBottomIfFollowingLatest();
      }
    } catch (e) {
      if (!silent && mounted) setState(() => _error = '$e');
    } finally {
      if (!silent && mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markReadIfViewing() async {
    if (!widget.autoMarkRead || windowsTrayIsWindowInactive()) return;
    if (_showTasks || _showDailyReport || _detailTaskId != null) return;
    if (_scroll.hasClients &&
        assistantIsAwayFromLatest(_scroll.position, reverse: true)) {
      return;
    }
    final id = _resolvedConvId > 0 ? _resolvedConvId : _convId;
    if (id <= 0) return;
    await _service.markConversationRead(id);
    widget.onConversationRead?.call(id);
  }

  bool get _holdingUserScroll {
    if (_userScrollActive) return true;
    final until = _userScrollHoldUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void _cancelPendingLatestJumps() {
    _latestJumpGen++;
  }

  void _noteUserMovedScroll({bool towardOlder = false}) {
    _userScrollActive = true;
    _userScrollHoldUntil = DateTime.now().add(
      const Duration(milliseconds: 800),
    );
    _cancelPendingLatestJumps();
    if (!_scroll.hasClients) return;
    // reverse 列表：pixels=0 是最新。刚离开底部就视为在看历史，禁止再贴底。
    if (_scroll.position.pixels <= 24 && !towardOlder) return;
    if (!_awayFromLatest && mounted) {
      setState(() => _awayFromLatest = true);
    } else {
      _awayFromLatest = true;
    }
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy.abs() <= 0.5) {
      return;
    }
    _userScrollActive = true;
    _userScrollHoldUntil = DateTime.now().add(
      const Duration(milliseconds: 800),
    );
    _cancelPendingLatestJumps();
    // 滚轮先到信号、后改 offset；下一帧再按真实位置判定是否离开最新。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncAwayFromLatest(rebuild: true);
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    _syncAwayFromLatest(rebuild: !_holdingUserScroll);
    if (assistantShouldLoadOlder(
      hasMore: _hasMore,
      loadingOlder: _loadingOlder,
      pos: pos,
      reverse: true,
    )) {
      unawaited(_loadOlder());
    }
  }

  bool _onScrollNotification(ScrollNotification n) {
    final dragging =
        (n is ScrollStartNotification && n.dragDetails != null) ||
        (n is ScrollUpdateNotification && n.dragDetails != null);
    final userWheel =
        n is UserScrollNotification && n.direction != ScrollDirection.idle;
    final towardOlder =
        n is ScrollUpdateNotification && (n.scrollDelta ?? 0) > 0;
    if (dragging || userWheel || towardOlder) {
      _noteUserMovedScroll(towardOlder: towardOlder);
    } else if (n is ScrollEndNotification) {
      _userScrollActive = false;
      if (n.depth == 0) _syncAwayFromLatest(rebuild: true);
    }
    return false;
  }

  void _syncAwayFromLatest({required bool rebuild}) {
    if (!_scroll.hasClients) return;
    final away = assistantIsAwayFromLatest(_scroll.position, reverse: true);
    if (away == _awayFromLatest) return;
    _awayFromLatest = away;
    if (rebuild && mounted) setState(() {});
  }

  void _scrollToLatestOnEnter() {
    _awayFromLatest = false;
    final gen = ++_latestJumpGen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || gen != _latestJumpGen || _holdingUserScroll) return;
      _jumpBottom();
    });
  }

  void _jumpBottomIfFollowingLatest() {
    if (_awayFromLatest || _holdingUserScroll) return;
    final gen = _latestJumpGen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          gen != _latestJumpGen ||
          _awayFromLatest ||
          _holdingUserScroll) {
        return;
      }
      _jumpBottom();
    });
  }

  void _jumpBottom({bool animate = false}) {
    if (!_scroll.hasClients) return;
    if (!animate && _holdingUserScroll) return;
    // reverse 列表：0 才是最新端。
    const target = 0.0;
    if (animate) {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    } else {
      _scroll.jumpTo(target);
    }
    if (_awayFromLatest && mounted) {
      setState(() => _awayFromLatest = false);
    } else {
      _awayFromLatest = false;
    }
  }

  int? _findMessageChildIndex(Key key) {
    if (key is ValueKey<String> && key.value == 'ta-load-older') {
      return _loadingOlder ? _messages.length : null;
    }
    if (key is! ValueKey<int>) return null;
    final i = _messages.indexWhere((m) => m.id == key.value);
    if (i < 0) return null;
    return _messages.length - 1 - i;
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasMore || _messages.isEmpty) return;
    final convId = _resolvedConvId > 0 ? _resolvedConvId : _convId;
    if (convId <= 0) return;
    setState(() => _loadingOlder = true);
    final firstId = _messages.first.id;
    try {
      final page = await _service.fetchMessagePage(convId, before: firstId);
      if (!mounted) return;
      final current = List<NativeChatMessage>.from(_messages);
      setState(() {
        _messages
          ..clear()
          ..addAll(
            mergeOlderAssistantMessages(current: current, older: page.items),
          );
        _hasMore = page.hasMore;
        _loadingOlder = false;
      });
      // reverse 列表插入更早消息不会挤走当前阅读位置，不必 jump 还原。
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  /// 右上角清空：仅清掉自己可见的通知历史，任务本身不受影响。
  Future<void> _clearHistory() async {
    if (_clearing) return;
    if (_resolvedConvId <= 0) {
      try {
        _resolvedConvId = (await _service.ensureTaskAssistantSession()).id;
      } catch (_) {}
      if (_resolvedConvId <= 0 || !mounted) {
        if (mounted) showDunesCenterToast(context, '会话未就绪，请稍后再试');
        return;
      }
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('清空通知记录'),
        content: const Text(
          '将清空任务助手里的历史通知（仅自己不可见），任务与进展数据不受影响。确定清空吗？',
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: DunesColors.resolve(
                ctx,
                const Color(0xFFE35D6A),
                role: DunesColorRole.surface,
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await _service.clearConversationHistory(_resolvedConvId);
      if (!mounted) return;
      setState(() => _messages.clear());
      showDunesCenterToast(context, '已清空通知记录');
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _openActiveTasks() async {
    setState(() {
      _showTasks = true;
      _loading = true;
      _error = null;
    });
    _syncBackInterceptor();
    try {
      final tasks = await _loadOwnedActiveSubtasks();
      if (mounted) setState(() => _tasks = tasks);
      if (mounted) unawaited(_showActiveTasksGuide());
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 优先走 `owned_subtasks`；旧后端会把它当 mine 返回主任务，再回退按详情拆子任务。
  Future<List<TaskItem>> _loadOwnedActiveSubtasks() async {
    final page = await _taskApi.listTasksPage(
      scope: 'owned_subtasks',
      page: 0,
      size: 100,
    );
    final items = page.items;
    final looksLikeLegacyMains =
        items.isNotEmpty && items.every((t) => t.isMain);
    if (items.isEmpty || looksLikeLegacyMains) {
      return _loadOwnedActiveSubtasksViaDetails(
        seedMains: looksLikeLegacyMains ? items : null,
      );
    }
    return items
        .where(
          (t) =>
              !t.isMain &&
              t.ownerUserId == widget.session.userId &&
              (t.status == 'active' || t.status == 'in_progress'),
        )
        .toList(growable: false);
  }

  Future<List<TaskItem>> _loadOwnedActiveSubtasksViaDetails({
    List<TaskItem>? seedMains,
  }) async {
    final mains =
        seedMains ??
        await _taskApi.listTasks(scope: 'mine', size: 100, maxPages: 3);
    final out = <TaskItem>[];
    final parentTitles = <int, String>{};
    for (final m in mains) {
      parentTitles[m.id] = m.title;
      if (m.subtaskCount <= 0) continue;
      final detail = await _taskApi.getDetail(m.id);
      for (final s in detail.subtasks) {
        if (s.ownerUserId == widget.session.userId &&
            (s.status == 'active' || s.status == 'in_progress')) {
          out.add(s);
        }
      }
    }
    _parentTitleById
      ..clear()
      ..addAll(parentTitles);
    return out;
  }

  List<TaskItem> get _activeSubtasks => _tasks
      .where(
        (t) =>
            !t.isMain &&
            t.ownerUserId == widget.session.userId &&
            (t.status == 'active' || t.status == 'in_progress'),
      )
      .toList(growable: false);

  String _parentTitle(TaskItem task) {
    final fromApi = task.parentTitle.trim();
    if (fromApi.isNotEmpty) return fromApi;
    final pid = task.parentId;
    if (pid == null) return '';
    final cached = _parentTitleById[pid];
    if (cached != null && cached.trim().isNotEmpty) return cached;
    for (final item in _tasks) {
      if (item.id == pid) return item.title;
    }
    return '主目标 #$pid';
  }

  Future<void> _openProgress(
    TaskItem task, {
    TaskActionMode mode = TaskActionMode.progress,
  }) async {
    final changed = await showTaskActionDialog(
      context,
      session: widget.session,
      task: task,
      mode: mode,
      accentColor: DunesColors.resolve(context, const Color(0xFF2F8F7E)),
    );
    if (!changed || !mounted) return;
    if (_detailTaskId != null) {
      setState(() => _detailReloadTick++);
    } else if (_showTasks) {
      unawaited(_openActiveTasks());
    }
  }

  void _backFromTasks() {
    setState(() {
      _showTasks = false;
      _error = null;
      _loading = false;
    });
    _syncBackInterceptor();
    unawaited(_markReadIfViewing());
  }

  @override
  Widget build(BuildContext context) {
    if (_showDailyReport) {
      return Scaffold(
        backgroundColor: DunesColors.resolve(
          context,
          DunesColors.imSurface,
          role: DunesColorRole.surface,
        ),
        body: SafeArea(
          bottom: false,
          child: NativeTaskDailyReportPage(
            session: widget.session,
            initialDate: _dailyReportDate,
            openTeamCalendar: _dailyTeamCalendar,
            onBack: _closeDailyReport,
          ),
        ),
      );
    }
    final detailTaskId = _detailTaskId;
    if (detailTaskId != null) {
      // 点通知卡片打开的内嵌任务详情（进度/评价复用上面的三级页）。
      return Scaffold(
        backgroundColor: DunesColors.resolve(
          context,
          DunesColors.imSurface,
          role: DunesColorRole.surface,
        ),
        body: SafeArea(
          bottom: false,
          child: NativeTaskDetailView(
            key: ValueKey('ta-task-$detailTaskId-$_detailReloadTick'),
            session: widget.session,
            taskId: detailTaskId,
            onBack: _closeTaskDetail,
            onOpenTask: _openTaskDetail,
            onOpenProgress: (t) => _openProgress(t),
            onOpenEvaluate: (t) =>
                _openProgress(t, mode: TaskActionMode.evaluate),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.imSurface,
        role: DunesColorRole.surface,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ChatConvHeader(
              title: _showTasks ? '进行中的任务' : '任务助手',
              subtitle: _loading ? '加载中…' : '',
              onBack: _showTasks
                  ? _backFromTasks
                  : (widget.onBack ?? () => Navigator.maybePop(context)),
              // 双栏主会话可隐藏返回；进入「进行中的任务」子页时必须能返回消息流。
              showBackButton: _showTasks || widget.showBackButton,
              leadingAvatar: const TaskAssistantAvatar(size: 32),
              actions: [
                if (!_showTasks)
                  _compactHeaderAction(
                    icon: Icons.task_alt_rounded,
                    tooltip: '进入任务',
                    onPressed: _openActiveTasks,
                  ),
                if (!_showTasks)
                  _compactHeaderAction(
                    icon: Icons.edit_calendar_rounded,
                    tooltip: _dailyPending ? '日报待填' : '日报',
                    color: _dailyPending ? const Color(0xFFE11D48) : null,
                    showDot: _dailyPending,
                    onPressed: () => _openDailyReport(),
                  ),
                if (!_showTasks)
                  _compactHeaderAction(
                    icon: Icons.account_tree_rounded,
                    tooltip: '双树周报',
                    onPressed: () => Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (ctx) => NativeWeeklyReportPage(
                          session: widget.session,
                          onBack: () => Navigator.of(ctx).pop(),
                        ),
                      ),
                    ),
                  ),
                if (!_showTasks)
                  _compactHeaderAction(
                    icon: Icons.delete_sweep_rounded,
                    tooltip: '清空',
                    onPressed: _clearing ? null : _clearHistory,
                    busy: _clearing,
                  ),
              ],
            ),
            Expanded(
              child: DunesBlurExpandSwitcher(
                isBack: !_showTasks,
                child: _showTasks
                    ? KeyedSubtree(
                        key: const ValueKey('ta-tasks'),
                        child: AssistantFeedFrame(child: _buildTasks()),
                      )
                    : KeyedSubtree(
                        key: const ValueKey('ta-messages'),
                        child: AssistantFeedFrame(child: _buildMessages()),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages() {
    if (_loading) return const DunesListSkeleton();
    if (_error != null) {
      return AssistantEmptyCard(
        icon: Icons.cloud_off_rounded,
        title: '任务通知加载失败',
        subtitle: _error!,
        accent: const Color(0xFFFF5B61),
        actionLabel: '重试',
        onAction: _loadMessages,
      );
    }
    if (_messages.isEmpty) {
      return const AssistantEmptyCard(
        icon: Icons.task_alt_rounded,
        title: '暂无任务通知',
        subtitle: '主目标拆解、待确认、逾期提醒和日报状态都会及时推送到这里',
        accent: Color(0xFF2F8F7E),
      );
    }
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: Listener(
            onPointerSignal: _onPointerSignal,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                  PointerDeviceKind.stylus,
                },
              ),
              child: ListView.builder(
                controller: _scroll,
                reverse: true,
                physics: const AlwaysScrollableScrollPhysics(),
                cacheExtent: MediaQuery.sizeOf(context).height,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: true,
                findChildIndexCallback: _findMessageChildIndex,
                padding: EdgeInsets.fromLTRB(
                  12,
                  28,
                  12,
                  18 + MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: _messages.length + (_loadingOlder ? 1 : 0),
                itemBuilder: (context, index) {
                  if (_loadingOlder && index == _messages.length) {
                    return const Padding(
                      key: ValueKey<String>('ta-load-older'),
                      padding: EdgeInsets.only(top: 8),
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    );
                  }
                  final m = _messages[_messages.length - 1 - index];
                  return _buildNoticeRow(m);
                },
              ),
            ),
          ),
        ),
        if (_awayFromLatest)
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: AssistantBackToLatestChip(
              onTap: () => _jumpBottom(animate: true),
            ),
          ),
      ],
    );
  }

  Widget _buildNoticeRow(NativeChatMessage m) {
    final payload = m.payload ?? const <String, dynamic>{};
    final noticeType = (payload['type'] ?? '').toString();
    final title = (payload['taskTitle'] ?? '').toString();
    final parent = (payload['parentTitle'] ?? '').toString();
    final taskId = (payload['taskId'] as num?)?.toInt() ?? 0;
    final isSug = noticeType == 'meetingTaskSuggestions';
    final isDaily = noticeType == 'taskDailyReport';
    final reportDate = (payload['reportDate'] ?? '').toString();
    final remindKind = (payload['remindKind'] ?? '').toString();
    final openTeamCalendar = remindKind == 'submit_digest';
    final pendingCount = (payload['pendingTaskCount'] as num?)?.toInt() ?? 0;
    final deadline = (payload['deadline'] ?? '').toString();
    final meetingId = isSug
        ? ((payload['meetingId'] as num?)?.toInt() ?? 0)
        : 0;
    List<MeetingTaskSuggestion> snapshot = const [];
    var meetingTitle = title;
    if (isSug && meetingId > 0) {
      meetingTitle = (payload['meetingTitle'] ?? title).toString();
      snapshot = (payload['suggestions'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => MeetingTaskSuggestion.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false);
    }
    return ChatMessageRow(
      key: ValueKey<int>(m.id),
      message: m,
      mine: false,
      showSenderMeta: true,
      readLabel: null,
      timeLabel: InboxFormat.formatTime(m.createdAt, withClock: true),
      avatar: const TaskAssistantAvatar(size: 36),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChatTextBubble(text: m.bodyText, mine: false, enableSelection: false),
          if (isSug && meetingId > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: MeetingSuggestionImCard(
                key: ValueKey<int>(meetingId),
                session: widget.session,
                meetingId: meetingId,
                meetingTitle: meetingTitle,
                snapshot: snapshot,
              ),
            )
          else if (isDaily)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _TaskAssignmentCard(
                title: reportDate.isEmpty ? '任务日报' : '$reportDate 日报',
                parentTitle: openTeamCalendar
                    ? '查看团队日报'
                    : [
                        if (pendingCount > 0) '待填 $pendingCount 项',
                        if (deadline.isNotEmpty) '截止 $deadline',
                      ].join(' · '),
                onTap: () => _openDailyReport(
                  reportDate: reportDate,
                  teamCalendar: openTeamCalendar,
                ),
              ),
            )
          else if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _TaskAssignmentCard(
                title: title,
                parentTitle: parent.trim().isEmpty ? '' : '主目标：$parent',
                onTap: taskId > 0 ? () => _openTaskDetail(taskId) : null,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTasks() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: TextButton(
          onPressed: _openActiveTasks,
          child: Text('重试：$_error'),
        ),
      );
    }
    final tasks = _activeSubtasks;
    if (tasks.isEmpty) {
      return Center(
        child: Text(
          '暂无你负责的进行中子目标',
          style: TextStyle(
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
        ),
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      itemCount: tasks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final task = tasks[index];
        return _ActiveSubtaskCard(
          task: task,
          parentTitle: _parentTitle(task),
          canUpdate: task.ownerUserId == widget.session.userId,
          onUpdate: () => _openProgress(task),
        );
      },
    );
  }
}

class TaskAssistantAvatar extends StatelessWidget {
  const TaskAssistantAvatar({super.key, this.size = 45});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            DunesColors.resolve(
              context,
              Color(0xFF2F8F7E),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFF5EAEDE),
              role: DunesColorRole.surface,
            ),
          ],
        ),
      ),
      child: Icon(
        Icons.assignment_turned_in_outlined,
        color: DunesColors.resolve(context, Colors.white),
        size: size * .42,
      ),
    );
  }
}

class _TaskAssignmentCard extends StatelessWidget {
  const _TaskAssignmentCard({
    required this.title,
    required this.parentTitle,
    this.onTap,
  });
  final String title;
  final String parentTitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: DunesColors.resolve(
                context,
                const Color(0xFFE8EAED),
                role: DunesColorRole.border,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (parentTitle.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        parentTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: DunesColors.resolveNullable(
                    context,
                    Color(0xFF2F8F7E),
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

class _ActiveSubtaskCard extends StatelessWidget {
  const _ActiveSubtaskCard({
    required this.task,
    required this.parentTitle,
    required this.canUpdate,
    required this.onUpdate,
  });
  final TaskItem task;
  final String parentTitle;
  final bool canUpdate;
  final VoidCallback onUpdate;

  String? get _dateRange {
    String fmt(DateTime d) {
      final local = d.toLocal();
      return '${local.month}/${local.day}';
    }

    if (task.startAt == null && task.dueAt == null) return null;
    if (task.startAt != null && task.dueAt != null) {
      return '${fmt(task.startAt!)} - ${fmt(task.dueAt!)}';
    }
    if (task.startAt != null) return '起 ${fmt(task.startAt!)}';
    return '止 ${fmt(task.dueAt!)}';
  }

  @override
  Widget build(BuildContext context) {
    final meta = <String>[
      '优先级 ${taskPriorityLabel(task.priority)}',
      taskStatusLabel(task.status),
      ?_dateRange,
      if (task.ownerName.isNotEmpty) '负责人 ${task.ownerName}',
      if (task.overdue) '已逾期',
    ];
    final desc = task.description.trim();

    return Material(
      color: DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              const Color(0xFFE8EAED),
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              task.title.trim().isEmpty ? '未命名子目标' : task.title.trim(),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            if (parentTitle.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '主目标：$parentTitle',
                style: TextStyle(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              meta.join(' · '),
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text2),
                height: 1.35,
              ),
            ),
            if (desc.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                desc,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 10),
            TaskProgressBar(
              progressPct: task.progressPct,
              overdue: task.overdue,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: canUpdate ? onUpdate : null,
                style: TextButton.styleFrom(
                  foregroundColor: DunesColors.resolve(
                    context,
                    const Color(0xFF2F8F7E),
                  ),
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('更新进度'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
