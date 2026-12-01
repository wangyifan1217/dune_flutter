import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../chat/im_celebration.dart';
import '../shell/dunes_toast.dart';
import 'task_ai_analysis.dart';
import 'task_api.dart';
import 'task_chat_forward.dart';
import 'task_inbox.dart';
import 'native_task_action_page.dart';
import 'task_approval_confirm.dart';
import 'task_assign_dialog.dart';
import 'task_attachment_tile.dart';
import 'task_avatar.dart';
import 'task_change_dialog.dart';
import 'task_first_use_guide.dart';
import 'task_helper_picker.dart';
import 'task_link_section.dart';
import 'task_proposal_bind_section.dart';
import 'task_models.dart';
import 'task_postpone_dialog.dart';
import 'task_widgets.dart';

const _themePurple = Color(0xFF7B5CD8);

/// 工作台内嵌任务详情。
class NativeTaskDetailView extends StatefulWidget {
  const NativeTaskDetailView({
    super.key,
    required this.session,
    required this.taskId,
    required this.onBack,
    this.reloadToken = 0,
    this.backLabel = '任务',
    this.viewerHint,
    this.onAddSubtask,
    this.onOpenTask,
    this.onOpenProgress,
    this.onOpenEvaluate,
    this.onTaskLoaded,
    this.sharedShareRef,
    this.forceReadOnly = false,
  });

  final AuthSession session;
  final int taskId;
  final int reloadToken;
  final VoidCallback onBack;

  /// 返回条文案，汇总入口用「任务汇总」。
  final String backLabel;

  /// 只读提示；为空时用默认句。
  final String? viewerHint;
  final VoidCallback? onAddSubtask;
  final ValueChanged<int>? onOpenTask;
  final ValueChanged<TaskItem>? onOpenProgress;
  final ValueChanged<TaskItem>? onOpenEvaluate;
  final ValueChanged<TaskItem>? onTaskLoaded;
  final String? sharedShareRef;
  final bool forceReadOnly;

  @override
  State<NativeTaskDetailView> createState() => _NativeTaskDetailViewState();
}

class _NativeTaskDetailViewState extends State<NativeTaskDetailView> {
  late final TaskApi _api = TaskApi(widget.session);
  TaskDetail? _detail;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  bool _analysisRunning = false;
  bool _guideAutoStarted = false;
  bool _canAssignTeam = false;
  bool _sharing = false;
  Timer? _analysisTimer;

  @override
  void initState() {
    super.initState();
    _reload();
    unawaited(_loadAssignAccess());
  }

  Future<void> _loadAssignAccess() async {
    try {
      final intake = await _api.rdIntake();
      if (!mounted) return;
      setState(() => _canAssignTeam = intake.canAssignTeam);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant NativeTaskDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId ||
        oldWidget.sharedShareRef != widget.sharedShareRef ||
        oldWidget.reloadToken != widget.reloadToken) {
      _reload();
    }
  }

  @override
  void dispose() {
    _analysisTimer?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shareRef = widget.sharedShareRef?.trim() ?? '';
      final d = shareRef.isNotEmpty
          ? await _api.getSharedDetail(shareRef, taskId: widget.taskId)
          : await _api.getDetail(widget.taskId);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _loading = false;
        _analysisRunning = d.task.aiState == 'analyzing';
      });
      _scheduleAnalysisPoll();
      widget.onTaskLoaded?.call(d.task);
      unawaited(_showGuide());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _showGuide({bool force = false}) async {
    if (!force && _guideAutoStarted) return;
    final task = _detail?.task;
    if (task == null) return;
    if (!force) _guideAutoStarted = true;
    await showTaskFirstUseGuide(
      context,
      userId: widget.session.userId,
      page: task.isMain ? TaskGuidePage.detailMain : TaskGuidePage.detailSub,
      force: force,
    );
  }

  /// 分析进行中时轻量轮询状态，结束后按钮恢复为「AI 分析」。
  void _scheduleAnalysisPoll() {
    _analysisTimer?.cancel();
    if (!_analysisRunning) return;
    _analysisTimer = Timer(const Duration(seconds: 5), _refreshAnalysisRunning);
  }

  Future<void> _refreshAnalysisRunning() async {
    final t = _detail?.task;
    if (!mounted || t == null || !t.isMain || t.isPending) return;
    try {
      final items = await TaskAnalysisApi(widget.session).list(t.id);
      if (!mounted) return;
      setState(() {
        _analysisRunning = items.any((e) => e.isRunning && !e.isStale);
      });
    } catch (_) {}
    _scheduleAnalysisPoll();
  }

  /// 负责人 / 创建人 / 协同 / 审核人；否则仅可浏览。
  bool get _isStakeholder {
    final t = _detail?.task;
    if (t == null) return false;
    final uid = widget.session.userId;
    return t.ownerUserId == uid ||
        t.creatorUserId == uid ||
        t.approverUserId == uid ||
        t.coOwnerUserIds.contains(uid) ||
        t.participantUserIds.contains(uid) ||
        _detail?.pendingChangeRequest?.approverUserId == uid;
  }

  bool get _isParticipantOnly {
    final t = _detail?.task;
    if (t == null) return false;
    final uid = widget.session.userId;
    return t.participantUserIds.contains(uid) &&
        t.ownerUserId != uid &&
        t.creatorUserId != uid &&
        !t.coOwnerUserIds.contains(uid);
  }

  bool get _viewOnly => widget.forceReadOnly || !_isStakeholder;

  bool get _canEditProgress {
    if (_viewOnly) return false;
    final t = _detail?.task;
    if (t == null) return false;
    final uid = widget.session.userId;
    return t.ownerUserId == uid || t.coOwnerUserIds.contains(uid);
  }

  bool get _pendingChangeLocked {
    final d = _detail;
    if (d == null) return false;
    return d.task.hasPendingChange || d.pendingChangeRequest != null;
  }

  bool get _canDelete {
    if (_viewOnly || _pendingChangeLocked) return false;
    final t = _detail?.task;
    if (t == null) return false;
    final uid = widget.session.userId;
    return t.creatorUserId == uid;
  }

  bool get _canAddSubtask {
    if (_viewOnly || _pendingChangeLocked) return false;
    final t = _detail?.task;
    if (t == null || !t.isMain) return false;
    if (t.status == 'completed' ||
        t.status == 'cancelled' ||
        t.status == 'pending_assignment' ||
        t.status == 'rejected') {
      return false;
    }
    final uid = widget.session.userId;
    return t.ownerUserId == uid ||
        t.creatorUserId == uid ||
        t.coOwnerUserIds.contains(uid) ||
        t.participantUserIds.contains(uid);
  }

  /// 关联的增删只放给能编辑任务的人（负责人/创建人/协同），与后端一致；审核人仅可查看。
  bool get _canEditLinks {
    if (_viewOnly) return false;
    final t = _detail?.task;
    if (t == null) return false;
    final uid = widget.session.userId;
    return t.ownerUserId == uid ||
        t.creatorUserId == uid ||
        t.coOwnerUserIds.contains(uid);
  }

  bool get _canEvaluate {
    if (widget.forceReadOnly ||
        widget.viewerHint != null ||
        _pendingChangeLocked) {
      return false;
    }
    final t = _detail?.task;
    if (t == null) return false;
    if (t.status != 'completed' && !t.hasEval) return false;
    if (t.status == 'cancelled' || t.status == 'rejected') return false;
    if (t.canEvaluate) return true;
    if (_viewOnly) return false;
    final uid = widget.session.userId;
    return t.creatorUserId == uid || t.approverUserId == uid;
  }

  Future<void> _openProgress() async {
    final task = _detail?.task;
    if (task == null) return;
    if (task.isMain && (_detail?.subtasks.isNotEmpty ?? false)) {
      showDunesCenterToast(context, '主目标进度由子目标自动汇总');
      return;
    }
    await _openProgressFor(task);
  }

  Future<void> _shareTask() async {
    final task = _detail?.task;
    if (task == null || _sharing) return;
    setState(() => _sharing = true);
    try {
      await forwardTaskToConversation(
        context: context,
        session: widget.session,
        task: task,
        sourceShareRef: widget.sharedShareRef,
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _openProgressFor(TaskItem task) async {
    final changed = await showTaskActionDialog(
      context,
      session: widget.session,
      task: task,
      mode: TaskActionMode.progress,
    );
    if (changed && mounted) await _reload();
  }

  Future<void> _approve({required bool pass}) async {
    final task = _detail?.task;
    if (task == null) return;
    final result = await confirmTaskApproval(context, pass: pass);
    if (!result.confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      if (pass) {
        await _api.approve(task.id, comment: result.comment);
      } else {
        await _api.reject(task.id, comment: result.comment);
      }
      widget.onBack();
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _respondAssignment({required bool accept}) async {
    final task = _detail?.task;
    if (task == null) return;
    final result = await confirmTaskApproval(context, pass: accept);
    if (!result.confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.respondAssignment(
        task.id,
        accept: accept,
        comment: result.comment,
      );
      widget.onBack();
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmWithdraw(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _themePurple),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('撤回'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _withdrawAssignment() async {
    final task = _detail?.task;
    if (task == null) return;
    final ok = await _confirmWithdraw('撤回指派', '撤回后对方不用再接收，这条子目标会取消。');
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.withdrawAssignment(task.id);
      if (mounted) showDunesCenterToast(context, '已撤回指派');
      widget.onBack();
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withdrawChange() async {
    final task = _detail?.task;
    if (task == null) return;
    final ok = await _confirmWithdraw('撤回变更', '撤回后审批人不用再处理，任务保持原来的内容。');
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.withdrawChange(task.id);
      await _reload();
      if (mounted) showDunesCenterToast(context, '已撤回，任务保持原样');
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markComplete() async {
    final task = _detail?.task;
    if (task == null) return;
    final blocked = taskCompleteBlockReason(task);
    if (blocked != null) {
      showDunesCenterToast(context, blocked);
      return;
    }
    final ok = await confirmTaskComplete(context, title: task.title);
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.patchTask(task.id, {
        'status': 'completed',
        'forceComplete': true,
      });
      if (!mounted) return;
      showDunesCenterToast(context, '已办结');
      maybeShowTaskCompletionEffect(context, widget.session.userId);
      await _reload();
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final task = _detail?.task;
    if (task == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('删除任务'),
        content: Text('确认删除「${task.title}」？删除后不可恢复。'),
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
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _api.deleteTask(task.id);
      if (!mounted) return;
      showDunesCenterToast(context, '已删除');
      widget.onBack();
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _canPostpone {
    if (_viewOnly || widget.viewerHint != null || _pendingChangeLocked) {
      return false;
    }
    final t = _detail?.task;
    if (t == null) return false;
    if (t.isPending ||
        t.status == 'completed' ||
        t.status == 'cancelled' ||
        t.status == 'rejected') {
      return false;
    }
    final uid = widget.session.userId;
    return t.ownerUserId == uid ||
        t.creatorUserId == uid ||
        t.coOwnerUserIds.contains(uid);
  }

  bool get _canChangeFields => _canPostpone;

  bool get _canAddParticipant {
    final task = _detail?.task;
    if (!_canPostpone || task == null || !task.isMain) return false;
    return task.ownerUserId == widget.session.userId ||
        task.creatorUserId == widget.session.userId;
  }

  bool get _canAssign => _canPostpone;

  bool get _canDecideChange {
    final req = _detail?.pendingChangeRequest;
    if (req == null || !req.isPending) return false;
    return req.approverUserId == widget.session.userId;
  }

  Future<void> _postpone() async {
    final task = _detail?.task;
    if (task == null || _busy) return;
    final draft = await showTaskPostponeDialog(context, task: task);
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final due = DateTime(
        draft.dueAt.year,
        draft.dueAt.month,
        draft.dueAt.day,
        23,
        59,
        59,
      );
      final updated = await _api.patchTask(task.id, {
        'dueAt': due.toUtc().toIso8601String(),
        if (draft.reason.isNotEmpty) 'progressNote': draft.reason,
      });
      await _reload();
      if (mounted) {
        showDunesCenterToast(
          context,
          updated.hasPendingChange ? '已提交延期，待任务流上级审批' : '已延期',
        );
      }
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitChange() async {
    final task = _detail?.task;
    if (task == null || _busy) return;
    final draft = await showTaskChangeDialog(context, task: task);
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await _api.patchTask(task.id, {
        if (draft.title != null) 'title': draft.title,
        if (draft.description != null) 'description': draft.description,
        if (draft.dueAt != null)
          'dueAt': DateTime(
            draft.dueAt!.year,
            draft.dueAt!.month,
            draft.dueAt!.day,
            23,
            59,
            59,
          ).toUtc().toIso8601String(),
      });
      await _reload();
      if (mounted) {
        showDunesCenterToast(
          context,
          updated.hasPendingChange ? '已提交修改，待任务流上级审批' : '已保存',
        );
      }
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assign() async {
    final task = _detail?.task;
    if (task == null || _busy) return;
    final draft = await showTaskAssignDialog(
      context,
      session: widget.session,
      task: task,
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await _api.assignTask(
        task.id,
        ownerUserId: draft.ownerUserId,
        comment: draft.comment,
      );
      await _reload();
      if (mounted) {
        showDunesCenterToast(
          context,
          updated.hasPendingChange ? '已提交指派，待任务流上级审批' : '已指派',
        );
      }
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assist() async {
    final task = _detail?.task;
    if (task == null || _busy) return;
    final picked = await showTaskHelperPicker(
      context,
      api: _api,
      title: '分派协助',
      selectedIds: task.coOwnerUserIds.toSet(),
      excludeUserId: task.ownerUserId,
    );
    if (picked == null || !mounted) return;
    final saved = picked.map((e) => e.id).toList();
    setState(() => _busy = true);
    try {
      await _api.patchTask(task.id, {
        'coOwnerUserIds': saved.where((id) => id != task.ownerUserId).toList(),
      });
      await _reload();
      if (mounted) showDunesCenterToast(context, '协助人已更新');
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addParticipants() async {
    final task = _detail?.task;
    if (task == null || _busy) return;
    final picked = await showTaskHelperPicker(
      context,
      api: _api,
      title: '添加主任务参与人',
      selectedIds: const {},
      excludeUserId: 0,
      scope: 'participants',
    );
    if (picked == null || !mounted) return;
    final ids = picked
        .map((p) => p.id)
        .where((id) => !task.participantUserIds.contains(id))
        .toList();
    if (ids.isEmpty) {
      showDunesCenterToast(context, '没有新增参与人');
      return;
    }
    setState(() => _busy = true);
    try {
      await _api.patchTask(task.id, {'addParticipantUserIds': ids});
      await _reload();
      if (mounted) showDunesCenterToast(context, '参与人已添加');
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decideChange({required bool pass}) async {
    final task = _detail?.task;
    if (task == null) return;
    final result = await confirmTaskApproval(
      context,
      pass: pass,
      title: pass ? '通过修改' : '驳回修改',
      hint: pass ? '意见（选填）' : '驳回原因（选填）',
    );
    if (!result.confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      if (pass) {
        await _api.approveChange(task.id, comment: result.comment);
      } else {
        await _api.rejectChange(task.id, comment: result.comment);
      }
      await _reload();
      if (mounted) {
        showDunesCenterToast(context, pass ? '修改已生效' : '已驳回，保留原内容');
      }
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openEvaluate() async {
    final task = _detail?.task;
    if (task == null) return;
    final changed = await showTaskActionDialog(
      context,
      session: widget.session,
      task: task,
      mode: TaskActionMode.evaluate,
    );
    if (changed && mounted) await _reload();
  }

  Future<void> _deleteProgressLog(TaskProgressLog log) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('删除进展记录'),
        content: const Text('确认删除这条进展记录？相关附件也会一并删除。'),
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
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.deleteProgressLog(widget.taskId, log.id);
      await _reload();
      if (mounted) showDunesCenterToast(context, '已删除');
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteEvalLog(TaskEvalLog log) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('删除评价记录'),
        content: const Text('确认删除这条评价记录？相关附件也会一并删除。'),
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
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.deleteEvalLog(widget.taskId, log.id);
      await _reload();
      if (mounted) showDunesCenterToast(context, '已删除');
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmtDateTime(DateTime d) {
    final local = d.toLocal();
    final m = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$m-$day $h:$min';
  }

  /// 主目标详情：主目标+子目标一起显示；子目标详情：只看自己。
  List<TaskProgressLog> _visibleProgressLogs(TaskDetail d) {
    if (d.task.isMain) return d.logs;
    return d.logs.where((l) => l.taskId == d.task.id).toList(growable: false);
  }

  List<TaskEvalLog> _visibleEvalLogs(TaskDetail d) {
    if (d.task.isMain) return d.evalLogs;
    return d.evalLogs
        .where((l) => l.taskId == d.task.id)
        .toList(growable: false);
  }

  String _shortDate(DateTime? value) {
    if (value == null) return '尚未更新';
    final local = value.toLocal();
    final m = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$m-$day';
  }

  Widget _subtaskOverviewRow(TaskItem task) {
    final due = task.dueAt == null ? '未设截止' : '截止 ${_shortDate(task.dueAt)}';
    final status = task.overdue ? '已逾期' : taskStatusLabel(task.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(12),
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              '${task.ownerName.trim().isEmpty ? '未指定' : task.ownerName.trim()} · $status · ${task.progressPct}% · $due',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!task.isPending)
                    TextButton(
                      onPressed: _busy ? null : () => _openProgressFor(task),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Text('更新进度'),
                    ),
                  TextButton(
                    onPressed: widget.onOpenTask == null
                        ? null
                        : () => widget.onOpenTask!(task.id),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 28),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('详情'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _subgoalProgressRow(TaskItem task) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(12),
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
              child: Text(
                task.title.trim().isEmpty ? '未命名子目标' : task.title.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _shortDate(task.latestProgressAt),
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${task.progressPct}%',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  String _activityKind(TaskDetail d, int logTaskId, bool isSubtask) {
    if (!d.task.isMain) return '子目标';
    if (isSubtask || logTaskId != d.task.id) return '子目标';
    return '主目标';
  }

  Widget _metaLine(String label, String value) {
    final icon = switch (label) {
      '负责人' => Icons.person_outline,
      '参与人' => Icons.groups_2_outlined,
      '任务周期' => Icons.event_outlined,
      '来源' => Icons.link_outlined,
      '填报进度' => Icons.donut_large_outlined,
      _ => Icons.info_outline,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFF7F8FA),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 16,
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
          const SizedBox(width: 7),
          Text(
            '$label：',
            style: TextStyle(
              fontSize: 12,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _participantLine(List<TaskAssignee> people) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFF7F8FA),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.groups_2_outlined,
            size: 16,
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
          const SizedBox(width: 7),
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              '参与人：',
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                for (final person in people)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      buildTaskUserAvatar(
                        session: widget.session,
                        name: person.displayName,
                        userId: person.id,
                        avatarPreset: person.avatarPreset,
                        avatarObjectKey: person.avatarObjectKey,
                        avatarUrl: person.avatarUrl,
                        size: 22,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        person.displayName,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, DunesColors.text),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatTaskRange(DateTime? start, DateTime? due) {
    String fmt(DateTime d) {
      final local = d.toLocal();
      final m = local.month.toString().padLeft(2, '0');
      final day = local.day.toString().padLeft(2, '0');
      return '${local.year}-$m-$day';
    }

    if (start != null && due != null) return '${fmt(start)} ~ ${fmt(due)}';
    if (start != null) return '开始 ${fmt(start)}';
    if (due != null) return '截止 ${fmt(due)}';
    return '';
  }

  Widget _pendingChangeBanner(TaskChangeRequest req) {
    final title = req.isAssignment ? '指派待审批' : '修改待审批';
    final who = req.approverName.trim().isEmpty ? '任务流上级' : req.approverName;
    final lines = <String>[
      '当前页面仍显示原内容，待 $who 审批后生效。',
      if (req.overdueAtSubmit) '本单提交时任务已逾期。',
      ...req.changes.map(_changeFieldLine),
      if (req.requesterComment.trim().isNotEmpty)
        '说明：${req.requesterComment.trim()}',
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFFFF6E8),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE8C48A),
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolveNullable(context, Color(0xFFB45309)),
            ),
          ),
          const SizedBox(height: 4),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                line,
                style: TextStyle(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _changeFieldLine(TaskChangeField field) {
    final label = taskChangeFieldLabel(field.field);
    final from = field.from.trim().isEmpty ? '空' : field.from.trim();
    final to = field.to.trim().isEmpty ? '空' : field.to.trim();
    return '$label：$from → $to';
  }

  Widget _buildChangeHistory(TaskDetail d) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '修改历史',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (final req in d.changeHistory)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFE3E5EA),
                    role: DunesColorRole.border,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        req.isAssignment ? '指派' : '修改',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      TaskMetaChip(
                        text: taskChangeStatusLabel(req.status),
                        color: req.status == 'approved'
                            ? DunesColors.resolve(
                                context,
                                const Color(0xFF1F9D76),
                              )
                            : req.status == 'rejected'
                            ? DunesColors.resolve(
                                context,
                                const Color(0xFFE35D6A),
                              )
                            : req.status == 'withdrawn'
                            ? DunesColors.resolve(context, DunesColors.text3)
                            : DunesColors.resolve(
                                context,
                                const Color(0xFFB45309),
                              ),
                      ),
                      if (req.overdueAtSubmit) ...[
                        const SizedBox(width: 6),
                        TaskMetaChip(
                          text: '逾期修改',
                          color: DunesColors.resolve(
                            context,
                            Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${req.requesterName.isEmpty ? '发起人' : req.requesterName} → ${req.approverName.isEmpty ? '任务流上级' : req.approverName}',
                    style: TextStyle(
                      fontSize: 12,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ),
                  for (final field in req.changes)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _changeFieldLine(field),
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                    ),
                  if (req.decisionComment.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '审批意见：${req.decisionComment.trim()}',
                        style: TextStyle(
                          fontSize: 12,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _stopMonthlyRepeat(int taskId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('停止每月重复'),
        content: const Text('停止后将保留已生成的任务。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('确认停止')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _api.stopMonthlyRepeat(taskId);
      if (mounted) await _reload();
    } catch (_) {
      if (mounted) showDunesCenterToast(context, '停止重复失败，请重试');
    }
  }

  Widget _buildActionPanel(TaskDetail d) {
    if (widget.forceReadOnly) return const SizedBox.shrink();
    final actions = <Widget>[];
    final userId = widget.session.userId;
    final canWithdrawAssignment = d.task.status == 'pending_assignment' &&
        d.task.creatorUserId == userId &&
        d.task.ownerUserId != userId;
    final canWithdrawTransfer =
        d.task.hasPendingTransfer && d.task.transferRequesterId == userId;
    if (canWithdrawAssignment || canWithdrawTransfer) {
      actions.add(
        OutlinedButton.icon(
          onPressed: _busy ? null : _withdrawAssignment,
          icon: const Icon(Icons.undo, size: 17),
          label: const Text('撤回指派'),
        ),
      );
    }
    final pendingChange = d.pendingChangeRequest;
    if (pendingChange != null &&
        pendingChange.isPending &&
        pendingChange.requesterUserId == widget.session.userId) {
      actions.add(
        OutlinedButton.icon(
          onPressed: _busy ? null : _withdrawChange,
          icon: const Icon(Icons.undo, size: 17),
          label: const Text('撤回变更'),
        ),
      );
    }
    final canAcceptAssignment =
        d.task.status == 'pending_assignment' && d.task.ownerUserId == userId;
    final canAcceptTransfer =
        d.task.hasPendingTransfer && d.task.transferAssigneeId == userId;
    if (canAcceptAssignment || canAcceptTransfer) {
      actions.add(
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _respondAssignment(accept: false),
          icon: const Icon(Icons.close, size: 17),
          label: const Text('拒绝接收'),
        ),
      );
      actions.add(
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _themePurple),
          onPressed: _busy ? null : () => _respondAssignment(accept: true),
          icon: const Icon(Icons.check, size: 17),
          label: const Text('接受任务'),
        ),
      );
    } else if (d.task.isPending &&
        d.task.approverUserId == widget.session.userId) {
      actions.add(
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _approve(pass: false),
          icon: const Icon(Icons.close, size: 17),
          label: const Text('驳回'),
        ),
      );
      actions.add(
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _themePurple),
          onPressed: _busy ? null : () => _approve(pass: true),
          icon: const Icon(Icons.check, size: 17),
          label: const Text('通过'),
        ),
      );
    } else {
      if (_canDecideChange) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _decideChange(pass: false),
            icon: const Icon(Icons.close, size: 17),
            label: const Text('驳回修改'),
          ),
        );
        actions.add(
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _themePurple),
            onPressed: _busy ? null : () => _decideChange(pass: true),
            icon: const Icon(Icons.check, size: 17),
            label: const Text('通过修改'),
          ),
        );
      }
      if (_canEditProgress &&
          !_pendingChangeLocked &&
          !(d.task.isMain && d.subtasks.isNotEmpty) &&
          d.task.status != 'completed' &&
          !taskStartsAfterToday(d.task, DateTime.now())) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _busy ? null : _openProgress,
            icon: const Icon(Icons.tune, size: 17),
            label: const Text('更新进度'),
          ),
        );
      }
      final completeBlock = taskCompleteBlockReason(d.task);
      if (d.task.status != 'completed' &&
          d.task.status != 'cancelled' &&
          _canEditProgress) {
        actions.add(
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _themePurple),
            onPressed: _busy || completeBlock != null ? null : _markComplete,
            icon: const Icon(Icons.check_circle_outline, size: 17),
            label: Text(d.task.itemsReadyToClose ? '确认办结主目标' : '标记完成'),
          ),
        );
        if (completeBlock != null) {
          actions.add(
            SizedBox(
              width: 220,
              child: Text(
                completeBlock,
                style: TextStyle(
                  fontSize: 12,
                  color: DunesColors.resolveNullable(
                    context,
                    Color(0xFFB45309),
                  ),
                ),
              ),
            ),
          );
        }
      }
      if (_canPostpone) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _busy ? null : _postpone,
            icon: const Icon(Icons.event_repeat, size: 17),
            label: const Text('延期'),
          ),
        );
      }
      if (_canChangeFields) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _busy ? null : _submitChange,
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('修改'),
          ),
        );
      }
      if (_canPostpone) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _busy ? null : _assist,
            icon: const Icon(Icons.group_add_outlined, size: 17),
            label: const Text('协助'),
          ),
        );
      }
      if (_canAddParticipant) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _busy ? null : _addParticipants,
            icon: const Icon(Icons.group_add_outlined, size: 17),
            label: const Text('添加参与人'),
          ),
        );
      }
      if (_canAssign && _canAssignTeam) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _busy ? null : _assign,
            icon: const Icon(Icons.person_add_alt_1_outlined, size: 17),
            label: const Text('指派'),
          ),
        );
      }
      if (_canEvaluate) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _busy ? null : _openEvaluate,
            icon: const Icon(Icons.rate_review_outlined, size: 17),
            label: Text(d.task.hasEval ? '修改评价' : '任务评价'),
          ),
        );
      }
      if (d.task.isMain && d.subtasks.isNotEmpty && !d.task.isPending) {
        actions.add(
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: _themePurple,
              side: BorderSide(
                color: DunesColors.resolve(
                  context,
                  _themePurple,
                  role: DunesColorRole.border,
                ).withValues(alpha: 0.45),
              ),
            ),
            onPressed: _busy
                ? null
                : () async {
                    await showTaskAiAnalysis(
                      context: context,
                      session: widget.session,
                      task: d.task,
                    );
                    unawaited(_refreshAnalysisRunning());
                  },
            icon: _analysisRunning
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _themePurple,
                    ),
                  )
                : const Icon(Icons.auto_awesome, size: 17),
            label: Text(_analysisRunning ? 'AI 分析中' : 'AI 分析'),
          ),
        );
      }
    }
    if (actions.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE3E5EA),
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '任务操作',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 8, children: actions),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return TaskTheme(
      child: ColoredBox(
        color: DunesColors.resolve(
          context,
          const Color(0xFFF5F5F7),
          role: DunesColorRole.surface,
        ),
        child: TaskCopyableScope(child: _buildContent(d)),
      ),
    );
  }

  Widget _buildContent(TaskDetail? d) {
    return _loading
        ? const Center(child: CircularProgressIndicator(color: _themePurple))
        : _error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!),
                TextButton(onPressed: widget.onBack, child: const Text('返回')),
              ],
            ),
          )
        : d == null
        ? const SizedBox.shrink()
        : RefreshIndicator(
            onRefresh: _reload,
            color: _themePurple,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final back = InkWell(
                      borderRadius: BorderRadius.circular(12),
                      hoverColor: Colors.transparent,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onBack();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 15,
                              color: DunesColors.resolve(context, _themePurple),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              widget.backLabel,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: DunesColors.resolve(
                                  context,
                                  _themePurple,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                    final title = Text(
                      '任务详情',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolveNullable(
                          context,
                          _themePurple,
                        ),
                      ),
                    );
                    final share = IconButton(
                      tooltip: '转发到 IM',
                      onPressed: _sharing
                          ? null
                          : () => unawaited(_shareTask()),
                      icon: _sharing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              Icons.ios_share_rounded,
                              size: 19,
                              color: DunesColors.resolveNullable(
                                context,
                                _themePurple,
                              ),
                            ),
                    );
                    final guide = IconButton(
                      tooltip: '使用指引',
                      onPressed: () => unawaited(_showGuide(force: true)),
                      icon: Icon(
                        Icons.help_outline,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                    );
                    final add = _canAddSubtask
                        ? IconButton(
                            tooltip: '添加子目标',
                            onPressed: _busy ? null : widget.onAddSubtask,
                            icon: Icon(
                              Icons.add_task_outlined,
                              color: DunesColors.resolveNullable(
                                context,
                                _themePurple,
                              ),
                            ),
                          )
                        : const SizedBox.shrink();
                    final delete = _canDelete
                        ? IconButton(
                            tooltip: '删除',
                            onPressed: _busy ? null : _delete,
                            icon: Icon(
                              Icons.delete_outline,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                            ),
                          )
                        : const SizedBox.shrink();
                    if (constraints.maxWidth < 560) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              back,
                              const SizedBox(width: 8),
                              Expanded(child: title),
                            ],
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (d.task.id > 0) share,
                                guide,
                                if (_canAddSubtask) add,
                                if (_canDelete) delete,
                              ],
                            ),
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        back,
                        const SizedBox(width: 8),
                        Expanded(child: title),
                        if (d.task.id > 0) share,
                        guide,
                        if (_canAddSubtask)
                          TextButton.icon(
                            onPressed: _busy ? null : widget.onAddSubtask,
                            icon: const Icon(Icons.add_task_outlined, size: 18),
                            label: const Text('添加子目标'),
                          ),
                        if (_canDelete) delete,
                      ],
                    );
                  },
                ),
                if (_viewOnly || _isParticipantOnly) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        _themePurple,
                        role: DunesColorRole.surface,
                      ).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      widget.viewerHint ??
                          (_isParticipantOnly
                              ? '你是主任务参与人，可以在此创建子任务；子任务需主任务负责人审核后生效。'
                              : _canEvaluate
                              ? '只读查看。任务完成后可以填写评价。'
                              : '只读：可查看任务信息，不可编辑或操作'),
                      style: TextStyle(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text2),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                if (d.pendingChangeRequest != null) ...[
                  const SizedBox(height: 8),
                  _pendingChangeBanner(d.pendingChangeRequest!),
                ],
                const SizedBox(height: 10),
                Builder(
                  builder: (_) {
                    final done = d.task.status == 'completed';
                    final overdueOpen = d.task.overdue && !done;
                    final overdueHint = taskUnfinishedOverdueHint(
                      overdue: d.task.overdue,
                      completed: done,
                      progressPct: d.task.progressPct,
                    );
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          Colors.white,
                          role: DunesColorRole.surface,
                        ),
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
                          Row(
                            children: [
                              buildTaskUserAvatar(
                                session: widget.session,
                                name: d.task.ownerName.isNotEmpty
                                    ? d.task.ownerName
                                    : d.task.title,
                                userId: d.task.ownerUserId,
                                avatarPreset: d.task.ownerAvatarPreset,
                                avatarObjectKey: d.task.ownerAvatarObjectKey,
                                avatarUrl: d.task.ownerAvatarUrl,
                                size: 40,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  d.task.title,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (!d.task.isMain &&
                              d.task.parentTitle.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: d.task.parentId == null
                                  ? null
                                  : () => widget.onOpenTask?.call(
                                      d.task.parentId!,
                                    ),
                              child: Text(
                                '属于 ${d.task.parentTitle}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: DunesColors.resolveNullable(
                                    context,
                                    _themePurple,
                                  ),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              TaskMetaChip(
                                text: d.task.isMain ? '主目标' : '子目标',
                                color: d.task.isMain
                                    ? DunesColors.resolve(context, _themePurple)
                                    : DunesColors.resolve(
                                        context,
                                        const Color(0xFF2D8A5E),
                                      ),
                              ),
                              TaskMetaChip(
                                text: overdueOpen
                                    ? '已逾期未办结'
                                    : taskStatusLabel(d.task.status),
                                color: overdueOpen
                                    ? DunesColors.resolve(
                                        context,
                                        const Color(0xFFB45309),
                                      )
                                    : (done
                                          ? DunesColors.resolve(
                                              context,
                                              const Color(0xFF1F9D76),
                                            )
                                          : DunesColors.resolve(
                                              context,
                                              _themePurple,
                                            )),
                              ),
                              if (d.task.hasPendingChange ||
                                  d.pendingChangeRequest != null)
                                TaskMetaChip(
                                  text: taskPendingChangeLabel(
                                    d.pendingChangeRequest?.kind ??
                                        d.task.pendingChangeKind,
                                  ),
                                  color: DunesColors.resolve(
                                    context,
                                    const Color(0xFFB45309),
                                  ),
                                ),
                              TaskMetaChip(
                                text:
                                    '优先级${taskPriorityLabel(d.task.priority)}',
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text2,
                                ),
                              ),
                            ],
                          ),
                          if (_pendingChangeLocked) ...[
                            const SizedBox(height: 8),
                            Text(
                              '有待审批的变更。通过或驳回之前，不能编辑、完成或删除。',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: DunesColors.resolveNullable(
                                  context,
                                  Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ],
                          if (d.task.isMain &&
                              d.task.status == 'completed' &&
                              !_viewOnly) ...[
                            const SizedBox(height: 8),
                            Text(
                              '主目标已完成，不能直接添加子目标。需要继续时，请先重新打开。',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text2,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          _metaLine(
                            '负责人',
                            d.task.ownerName.isEmpty ? '未指定' : d.task.ownerName,
                          ),
                          if (d.task.participants.isNotEmpty)
                            _participantLine(d.task.participants),
                          if (d.task.startAt != null || d.task.dueAt != null)
                            _metaLine(
                              '任务周期',
                              _formatTaskRange(d.task.startAt, d.task.dueAt),
                            ),
                          if (d.task.sourceMeetingTitle.trim().isNotEmpty)
                            _metaLine(
                              '来源',
                              '会议《${d.task.sourceMeetingTitle.trim()}》',
                            ),
                          _metaLine(
                            '填报进度',
                            '${d.task.progressPct}%${done ? ' · 已办结' : ''}',
                          ),
                          const SizedBox(height: 8),
                          TaskProgressBar(
                            progressPct: d.task.progressPct,
                            overdue: overdueOpen,
                            completed: done,
                            height: 10,
                            showLabel: false,
                          ),
                          if (overdueHint != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              overdueHint,
                              style: TextStyle(
                                fontSize: 12,
                                color: DunesColors.resolveNullable(
                                  context,
                                  Color(0xFFB45309),
                                ),
                                height: 1.35,
                              ),
                            ),
                          ],
                          if (taskDistinctDescription(d.task).isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Text(
                              taskDistinctDescription(d.task),
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.45,
                              ),
                            ),
                          ],
                          if (d.task.acceptanceCriteria.trim().isNotEmpty &&
                              !(d.task.isMain && d.subtasks.isNotEmpty)) ...[
                            const SizedBox(height: 14),
                            Text(
                              '验收标准',
                              style: TextStyle(
                                fontSize: 12,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              d.task.acceptanceCriteria.trim(),
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                _buildActionPanel(d),
                if (d.canStopMonthlyRepeat)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _stopMonthlyRepeat(d.task.id),
                      icon: const Icon(Icons.repeat_on_outlined),
                      label: const Text('停止每月重复'),
                    ),
                  ),
                if (d.task.isMain && d.subtasks.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text(
                    '子目标填报进度',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  TaskMemberProgressChart(
                    bars: buildTaskProgressBars(d),
                    onBarTap: (id) => widget.onOpenTask?.call(id),
                  ),
                ],
                if (d.attachments.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text(
                    '附件',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  for (final a in d.attachments)
                    TaskAttachmentTile(session: widget.session, attachment: a),
                ],
                if (d.changeHistory.isNotEmpty) _buildChangeHistory(d),
                if (!d.task.isPending) ...[
                  const SizedBox(height: 16),
                  TaskProposalBindSection(
                    session: widget.session,
                    taskId: d.task.id,
                    canEdit: _canEditLinks && !_busy,
                  ),
                ],
                if (d.task.isMain && !d.task.isPending) ...[
                  const SizedBox(height: 18),
                  TaskLinkSection(
                    session: widget.session,
                    task: d.task,
                    canEdit: _canEditLinks && !_busy,
                    onTaskChanged: _reload,
                  ),
                ],
                if (d.task.isMain) ...[
                  const SizedBox(height: 18),
                  const Text(
                    '子任务概览',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '这些子目标会独立考核，进度同时汇总到上面的主目标',
                    style: TextStyle(
                      fontSize: 12,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (d.subtasks.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          Colors.white,
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFFE8EAED),
                            role: DunesColorRole.border,
                          ),
                        ),
                      ),
                      child: Text(
                        _canAddSubtask ? '还没有子目标，可点右上角添加' : '还没有子目标',
                        style: TextStyle(
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                        ),
                      ),
                    )
                  else
                    ...d.subtasks.map(_subtaskOverviewRow),
                ],
                const SizedBox(height: 18),
                Text(
                  d.task.isMain ? '最近进展' : '最近进展',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                if (d.task.isMain && d.subtasks.isNotEmpty)
                  ...d.subtasks.map(_subgoalProgressRow)
                else if (_visibleProgressLogs(d).isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        Colors.white,
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFFE8EAED),
                          role: DunesColorRole.border,
                        ),
                      ),
                    ),
                    child: Text(
                      '暂无进展记录',
                      style: TextStyle(
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  )
                else
                  for (final log in _visibleProgressLogs(d))
                    _ActivityCard(
                      title:
                          '${log.progressPct}%'
                          '${log.note.isEmpty ? '' : ' · ${log.note}'}',
                      taskKind: _activityKind(d, log.taskId, log.isSubtask),
                      taskTitle: log.taskTitle.isNotEmpty
                          ? log.taskTitle
                          : (log.taskId == d.task.id ? d.task.title : '任务'),
                      userName: log.userName.isEmpty ? '未知用户' : log.userName,
                      timeText: _fmtDateTime(log.createdAt),
                      attachments: log.attachments,
                      session: widget.session,
                      canDelete: !_viewOnly && log.canDelete && !_busy,
                      onDelete: () => _deleteProgressLog(log),
                    ),
                const SizedBox(height: 18),
                Text(
                  d.task.isMain ? '评价' : '评价',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                if (_visibleEvalLogs(d).isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        Colors.white,
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFFE8EAED),
                          role: DunesColorRole.border,
                        ),
                      ),
                    ),
                    child: Text(
                      '暂无评价记录',
                      style: TextStyle(
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  )
                else
                  for (final log in _visibleEvalLogs(d))
                    _ActivityCard(
                      // 历史记录仍可能带 S/A/B/C 等级，保留展示
                      title:
                          '评价${log.level.trim().isEmpty ? '' : ' ${log.level}'}'
                          '${log.comment.isEmpty ? '' : '\n${log.comment}'}',
                      taskKind: _activityKind(d, log.taskId, log.isSubtask),
                      taskTitle: log.taskTitle.isNotEmpty
                          ? log.taskTitle
                          : (log.taskId == d.task.id ? d.task.title : '任务'),
                      userName: log.userName.isEmpty ? '未知用户' : log.userName,
                      timeText: _fmtDateTime(log.createdAt),
                      attachments: log.attachments,
                      session: widget.session,
                      canDelete: !_viewOnly && log.canDelete && !_busy,
                      onDelete: () => _deleteEvalLog(log),
                    ),
              ],
            ),
          );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.title,
    required this.taskKind,
    required this.taskTitle,
    required this.userName,
    required this.timeText,
    required this.attachments,
    required this.session,
    required this.canDelete,
    required this.onDelete,
  });

  final String title;
  final String taskKind;
  final String taskTitle;
  final String userName;
  final String timeText;
  final List<TaskAttachment> attachments;
  final AuthSession session;
  final bool canDelete;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final kindColor = taskKind == '子目标'
        ? DunesColors.resolve(context, const Color(0xFF2D8A5E))
        : DunesColors.resolve(context, _themePurple);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(12),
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
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolveNullable(
                      context,
                      kindColor.withValues(alpha: 0.12),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    taskKind,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolveNullable(context, kindColor),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    taskTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(context, DunesColors.text),
                    ),
                  ),
                ),
                if (canDelete)
                  IconButton(
                    tooltip: '删除',
                    visualDensity: VisualDensity.compact,
                    onPressed: onDelete,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                color: DunesColors.resolve(context, DunesColors.text),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$userName · $timeText',
              style: TextStyle(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
            ),
            if (attachments.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final a in attachments)
                TaskAttachmentTile(session: session, attachment: a),
            ],
          ],
        ),
      ),
    );
  }
}
