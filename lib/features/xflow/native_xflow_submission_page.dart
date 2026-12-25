import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/navigation/navigation_controller.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../ai_workspace/turtle_bridge.dart';
import '../ai_workspace/turtle_nudge_strip.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import 'approval_chat_forward.dart';
import 'approval_chat_share.dart';
import 'approval_pending_nav.dart';
import 'approval_transfer_dialog.dart';
import 'native_b10_page.dart';
import 'task_todo_actions.dart';
import 'computer_subsidy.dart';
import 'hr_approval_fields.dart';
import 'xflow_detail_comments.dart';
import 'xflow_bill_refresh.dart';
import 'xflow_bill_cascade.dart';
import 'xflow_detail_logic.dart';
import 'xflow_detail_widgets.dart';
import 'xflow_form_styles.dart';
import 'xflow_models.dart';
import 'xflow_service.dart';
import 'xflow_shared_widgets.dart';
import 'package:dunes_app/core/theme/dunes_theme.dart';

/// Detail view for dynamic submissions (everything except PROPOSAL).
/// Supports both initiator actions and approver actions from inbox.
class NativeXflowSubmissionPage extends StatefulWidget {
  const NativeXflowSubmissionPage({
    super.key,
    required this.session,
    required this.navigation,
    required this.businessType,
    required this.businessId,
    required this.backScreen,
    required this.onEdit,
    this.todoHint,
    this.onApprovalCompleted,
    this.onOpenPendingItem,
  });

  final AuthSession session;
  final DunesNavigationController navigation;
  final String businessType;
  final int businessId;
  final String backScreen;
  final VoidCallback onEdit;
  final XflowTodoHint? todoHint;
  final VoidCallback? onApprovalCompleted;

  /// 打开下一条待审批（宿主导航 / 覆盖层切换）。
  final ValueChanged<XflowProposalItem>? onOpenPendingItem;

  @override
  State<NativeXflowSubmissionPage> createState() =>
      _NativeXflowSubmissionPageState();
}

class _NativeXflowSubmissionPageState extends State<NativeXflowSubmissionPage> {
  late final XflowService _service;
  XflowSubmissionDetail? _detail;
  XflowTemplateDetail? _template;
  XflowApprovalTrail? _trail;
  XflowTodoHint? _myTodo;
  XflowProposalItem? _myTask;
  bool _todoEnabled = false;
  Map<int, String> _assigneeNames = const {};
  String? _error;
  bool _loading = true;
  bool _forwarding = false;
  int _pendingTotal = 0;
  bool _pendingBusy = false;
  bool _taskBusy = false;
  Map<String, dynamic>? _liveBillForm;
  bool _billRefreshing = false;
  int _billTotal = 0, _billUpdated = 0;
  int _loadEpoch = 0, _billEpoch = 0;

  @override
  void initState() {
    super.initState();
    _service = XflowService(session: widget.session);
    _load();
  }

  @override
  void didUpdateWidget(covariant NativeXflowSubmissionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId ||
        oldWidget.businessType != widget.businessType) {
      _load();
    }
  }

  Future<void> _load() async {
    final epoch = ++_loadEpoch;
    _billEpoch++;
    setState(() {
      _liveBillForm = null;
      _billRefreshing = false;
      _billTotal = 0;
      _billUpdated = 0;
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _service.fetchSubmissionDetail(
        businessType: widget.businessType,
        businessId: widget.businessId,
      );
      final canonicalBt = detail.businessType.trim().isNotEmpty
          ? detail.businessType
          : widget.businessType;
      final results = await Future.wait([
        _service.fetchTemplateDetail(templateKey: detail.templateKey),
        _service.fetchSubmissionTrail(
          businessType: canonicalBt,
          businessId: detail.businessId,
        ),
        _service.findMyOpenTodo(
          businessType: canonicalBt,
          businessId: detail.businessId,
        ),
        () async {
          try {
            return await _service.findMyOpenTask(
              businessType: canonicalBt,
              businessId: detail.businessId,
            );
          } catch (_) {
            return null;
          }
        }(),
        _service.fetchPostApprovalTodoEnabled(),
      ]);
      final trail = results[1] as XflowApprovalTrail?;
      final assigneeNames = await _service.fetchSubmissionAssigneeNames(
        trail: trail,
        createdById: detail.createdById,
      );
      if (!mounted || epoch != _loadEpoch) return;
      final myTodo = results[2] as XflowTodoHint?;
      final myTask = results[3] as XflowProposalItem?;
      final todoEnabled = results[4] == true;
      setState(() {
        _detail = detail;
        _template = results[0] as XflowTemplateDetail;
        _trail = trail;
        _myTodo = myTodo;
        _myTask = todoEnabled ? myTask : null;
        _todoEnabled = todoEnabled;
        _assigneeNames = assigneeNames;
        _loading = false;
      });
      unawaited(_refreshBills());
      if (myTodo != null) {
        unawaited(_refreshPendingQueue());
      } else if (mounted) {
        setState(() => _pendingTotal = 0);
      }
    } catch (e) {
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _error = friendlyErrorText(e);
        _loading = false;
      });
    }
  }

  Future<void> _refreshBills() async {
    final detail = _detail, template = _template;
    if (detail == null || template == null) return;
    final count = template.fields
        .where((field) => field.type == 'billCascade')
        .fold<int>(
          0,
          (sum, field) =>
              sum + xflowBillSelectedList(detail.formData[field.key]).length,
        );
    if (count == 0) return;
    final epoch = ++_billEpoch;
    setState(() {
      _billRefreshing = true;
      _billTotal = count;
    });
    final result = await refreshXflowApprovalBills(
      form: detail.formData,
      fields: template.fields,
      createdAt: detail.createdAt,
      fetch:
          ({
            required billDirection,
            required billTypeCode,
            required dateStart,
            required dateEnd,
            required pageNum,
          }) => _service.fetchAssetBills(
            billDirection: billDirection,
            billTypeCode: billTypeCode,
            dateStart: dateStart,
            dateEnd: dateEnd,
            pageNum: pageNum,
          ),
    );
    if (!mounted || epoch != _billEpoch) return;
    setState(() {
      _liveBillForm = result.form;
      _billTotal = result.total;
      _billUpdated = result.updated;
      _billRefreshing = false;
    });
  }

  Future<MyOpenApprovalQueue?> _refreshPendingQueue() async {
    try {
      final queue = await loadMyOpenApprovalQueue(_service);
      if (!mounted) return null;
      setState(() => _pendingTotal = queue.total);
      return queue;
    } catch (_) {
      return null;
    }
  }

  Future<void> _goNextPending({required bool afterDecision}) async {
    if (_pendingBusy) return;
    setState(() => _pendingBusy = true);
    try {
      final queue = await loadMyOpenApprovalQueue(_service);
      if (!mounted) return;
      setState(() => _pendingTotal = queue.total);

      final XflowProposalItem? next = ApprovalSkipTail.pick(
        items: queue.items,
        businessType: widget.businessType,
        businessId: widget.businessId,
        afterDecision: afterDecision,
      );

      if (next == null) {
        showDunesToast(context, '没有未审批的内容了');
        if (afterDecision) await _load();
        return;
      }

      final open = widget.onOpenPendingItem;
      if (open == null) {
        if (afterDecision) await _load();
        return;
      }
      open(next);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        friendlyErrorText(e, fallback: '加载待审批失败'),
        kind: DunesToastKind.error,
      );
      if (afterDecision) await _load();
    } finally {
      if (mounted) setState(() => _pendingBusy = false);
    }
  }

  Future<void> _forwardApproval() async {
    final detail = _detail;
    final template = _template;
    if (detail == null || _forwarding) return;
    setState(() => _forwarding = true);
    try {
      final title = (template?.title.trim().isNotEmpty == true)
          ? template!.title.trim()
          : (detail.title.trim().isEmpty ? '审批单' : detail.title.trim());
      final share = ApprovalChatShare(
        businessType: detail.businessType,
        businessId: detail.businessId,
        title: title,
        status: _resolvedStatus,
        templateKey: detail.templateKey,
        code: detail.businessId > 0 ? '#${detail.businessId}' : '',
      );
      await forwardApprovalToConversation(
        context: context,
        session: widget.session,
        share: share,
      );
    } finally {
      if (mounted) setState(() => _forwarding = false);
    }
  }

  bool get _isApprover => _myTodo != null;

  bool get _canWithdraw {
    final detail = _detail;
    if (detail == null) return false;
    return canWithdrawXflowSubmission(
      userId: widget.session.userId,
      createdById: detail.createdById,
      initiatorId: _trail?.initiatorId ?? 0,
      status: detail.status,
      hasTrail: _trail != null,
      isApprover: _isApprover,
    );
  }

  bool get _withdrawHasReview {
    return _trail?.steps.any((step) => step.decision.trim().isNotEmpty) ??
        false;
  }

  /// 已作废：创建人可删除（与草稿一致）。
  bool get _canDeleteVoided {
    if (_isApprover) return false;
    final detail = _detail;
    if (detail == null || detail.createdById != widget.session.userId) {
      return false;
    }
    return _resolvedStatus.toUpperCase() == 'VOIDED';
  }

  Future<void> _deleteVoided() async {
    final detail = _detail;
    if (detail == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除单据'),
        content: const Text('确认删除此已作废单据？删除后不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deleteDraft(
        businessType: detail.businessType,
        businessId: detail.businessId,
      );
      if (!mounted) return;
      showDunesToast(context, '单据已删除');
      widget.navigation.popTo(widget.backScreen);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '删除失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    }
  }

  /// 与提案详情对齐：仅提交人本人可对「已驳回」单据重新填写 / 作废。
  bool get _canReedit {
    if (_isApprover) return false;
    final detail = _detail;
    if (detail == null) return false;
    final st = _resolvedStatus.toLowerCase();
    if (st != 'rejected') return false;
    final uid = widget.session.userId;
    if (uid <= 0) return false;
    final initiator = _trail?.initiatorId ?? 0;
    return detail.createdById == uid || (initiator > 0 && initiator == uid);
  }

  Future<void> _voidSubmission() async {
    final detail = _detail;
    if (detail == null || !_canReedit) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('作废审批单'),
        content: const Text('确认作废此审批单？作废后不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认作废'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.voidSubmission(
        businessType: detail.businessType,
        businessId: detail.businessId,
      );
      if (!mounted) return;
      showDunesToast(context, '审批单已作废');
      await _load();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        friendlyErrorText(e, fallback: '作废失败，请稍后重试'),
        kind: DunesToastKind.error,
      );
    }
  }

  Future<void> _withdraw() async {
    final detail = _detail;
    if (detail == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('撤回审批'),
        content: Text(
          _withdrawHasReview
              ? '确认撤回？已产生的审批意见会作废，待办会关闭。表单会保留为草稿，可修改后重新提交。'
              : '确认撤回？已填写的表单会保留为草稿，可修改后重新提交。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认撤回'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.withdrawSubmission(
        businessType: detail.businessType,
        businessId: detail.businessId,
      );
      if (!mounted) return;
      showDunesToast(context, '审批已撤回，已保存为草稿');
      await _load();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '撤回失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    }
  }

  Future<void> _approve(String comment) async {
    final todo = _myTodo;
    if (todo == null) return;
    if (todo.id <= 0) {
      showDunesToast(context, '预览模式：不会真正提交审批');
      return;
    }
    List<String>? checks;
    if (_detail?.businessType == 'HR_COMPUTER_SUBSIDY') {
      checks = await confirmComputerChecks(context, _service, todo.id);
      if (!mounted || checks == null) return;
    }
    await _service.completeTodo(
      computerChecks: checks,
      todoId: todo.id,
      approve: true,
      comment: comment,
    );
    if (!mounted) return;
    showDunesResultOverlay(context, message: '已通过审批', isSuccess: true);
    widget.onApprovalCompleted?.call();
    await _goNextPending(afterDecision: true);
  }

  bool get _canTransferMyTodo {
    final todo = _myTodo;
    final trail = _trail;
    if (todo == null ||
        todo.id <= 0 ||
        todo.sourceStepId == null ||
        trail == null ||
        widget.session.isExternalUser) {
      return false;
    }
    final targetStepId = todo.sourceStepId!;
    for (final step in trail.steps) {
      if (!step.allowTransfer) continue;
      final rawId = int.tryParse('${step.raw['id'] ?? ''}') ?? 0;
      if (rawId == targetStepId ||
          (rawId >= 1000000 && rawId ~/ 1000000 == targetStepId)) {
        return true;
      }
    }
    return false;
  }

  Future<void> _transfer() async {
    final todo = _myTodo;
    if (todo == null || !_canTransferMyTodo) return;
    final exclude = <int>{
      if (widget.session.userId > 0) widget.session.userId,
      if ((_trail?.initiatorId ?? 0) > 0) _trail!.initiatorId,
    };
    final choice = await showApprovalTransferDialog(
      context,
      service: _service,
      excludeUserIds: exclude,
    );
    if (!mounted || choice == null) return;
    await _service.transferTodo(
      todoId: todo.id,
      targetUserId: choice.userId,
      reason: choice.reason,
    );
    if (!mounted) return;
    showDunesResultOverlay(
      context,
      message: '已转签给 ${choice.userName}',
      isSuccess: true,
    );
    widget.onApprovalCompleted?.call();
    await _goNextPending(afterDecision: true);
  }

  Future<void> _reject(String comment) async {
    final todo = _myTodo;
    if (todo == null) return;
    if (todo.id <= 0) {
      showDunesToast(context, '预览模式：不会真正提交审批');
      return;
    }
    await _service.completeTodo(
      todoId: todo.id,
      approve: false,
      comment: comment,
    );
    if (!mounted) return;
    showDunesResultOverlay(context, message: '已驳回', isSuccess: false);
    widget.onApprovalCompleted?.call();
    await _goNextPending(afterDecision: true);
  }

  Future<void> _completeMyTask({bool? verifyPassed}) async {
    final item = _myTask;
    if (item == null || _taskBusy) return;
    setState(() => _taskBusy = true);
    try {
      final ok = await confirmAndCompleteTaskTodo(
        context: context,
        service: _service,
        item: item,
        verifyPassed: verifyPassed,
      );
      if (ok && mounted) await _load();
    } finally {
      if (mounted) setState(() => _taskBusy = false);
    }
  }

  String get _submitterName {
    final detail = _detail;
    if (detail != null) {
      final fromDetail = detail.createdByName.trim();
      if (fromDetail.isNotEmpty) return fromDetail;
      if (detail.createdById > 0) {
        final fromMap = _assigneeNames[detail.createdById]?.trim() ?? '';
        if (fromMap.isNotEmpty) return fromMap;
      }
    }
    final trail = _trail;
    if (trail != null) {
      final fromTrail = (trail.raw['initiatorName'] ?? '').toString().trim();
      if (fromTrail.isNotEmpty) return fromTrail;
      if (trail.initiatorId > 0) {
        return _assigneeNames[trail.initiatorId]?.trim() ?? '';
      }
    }
    return '';
  }

  XflowDetailBundle? get _detailBundle {
    final detail = _detail;
    final template = _template;
    if (detail == null || template == null) return null;
    final submitter = _submitterName;
    final proposalDetail = XflowProposalDetail(
      id: detail.businessId,
      code: '#${detail.businessId}',
      title: template.title,
      status: _resolvedStatus,
      summary: '',
      beaconId: '',
      ownerName: submitter,
      amountText: '',
      formValues: detail.formData,
      products: const [],
      slots: const [],
      createdById: detail.createdById,
      raw: <String, dynamic>{
        'createdAt': detail.createdAt?.toIso8601String(),
        'createdById': detail.createdById,
        'createdBy': submitter,
        'createdByName': submitter,
        'businessType': detail.businessType,
      },
    );
    return XflowDetailBundle(
      detail: proposalDetail,
      trail: _trail,
      fields: template.fields,
      detailConfig: const <String, dynamic>{'showApprovalFlow': true},
      stages: template.stages,
      myTodo: _myTodo,
      assigneeNames: _assigneeNames,
      layout: template.layout,
      canReedit: _canReedit,
    );
  }

  List<ApprovalStakeholderPerson> _fallbackStakeholders(
    XflowDetailBundle bundle,
  ) {
    final out = <ApprovalStakeholderPerson>[];
    final seen = <int>{};
    void add(int id, String name) {
      if (id <= 0 || seen.contains(id)) return;
      seen.add(id);
      out.add(
        ApprovalStakeholderPerson(
          id: id,
          displayName: name.trim().isEmpty ? '用户$id' : name.trim(),
        ),
      );
    }

    for (final e in bundle.assigneeNames.entries) {
      add(e.key, e.value);
    }
    final createdBy = bundle.detail.createdById;
    if (createdBy > 0) {
      add(createdBy, bundle.detail.ownerName);
    }
    return out;
  }

  String get _resolvedStatus {
    final detail = _detail;
    final trail = _trail;
    if (trail != null) {
      final ts = trail.status.toUpperCase();
      if (ts == 'APPROVED' ||
          ts == 'REJECTED' ||
          ts == 'CANCELLED' ||
          ts == 'VOIDED') {
        return ts;
      }
      if (trail.steps.isNotEmpty &&
          trail.steps.every((s) => s.decision.trim().isNotEmpty)) {
        final rejected = trail.steps.any(
          (s) => s.decision.trim().toUpperCase() == 'REJECTED',
        );
        return rejected ? 'REJECTED' : 'APPROVED';
      }
    }
    return (detail?.status ?? '').trim().isEmpty ? 'PENDING' : detail!.status;
  }

  XflowProposalDetail? get _heroDetail {
    final detail = _detail;
    final template = _template;
    if (detail == null) return null;
    final form = detail.formData;
    final formTitle = (template?.title.trim().isNotEmpty == true)
        ? template!.title.trim()
        : (detail.title.trim().isEmpty ? '审批详情' : detail.title.trim());
    final submitter = _submitterName.trim();
    final title = formTitle;
    final code = detail.businessId > 0
        ? 'S-${detail.businessId}'
        : (detail.templateKey.isEmpty ? '—' : detail.templateKey);
    // 仅展示表单里真实有的字段，不编造「C 级」等默认值。
    final tag1 =
        (form['tag1'] ?? form['businessSegment'] ?? form['proposalType'] ?? '')
            .toString()
            .trim();
    final taskLevel = (form['taskLevel'] ?? form['level'] ?? '')
        .toString()
        .trim();
    final coverage = form['provinces'] ?? form['coverage'] ?? form['region'];
    return XflowProposalDetail(
      id: detail.businessId,
      code: code,
      title: title,
      status: _resolvedStatus,
      summary: '',
      beaconId: '',
      ownerName: submitter,
      amountText: (form['totalAmount'] ?? form['amount'] ?? '').toString(),
      formValues: form,
      products: const [],
      slots: const [],
      createdById: detail.createdById,
      raw: <String, dynamic>{
        if (tag1.isNotEmpty) 'tag1': tag1,
        if (taskLevel.isNotEmpty) 'taskLevel': taskLevel,
        if (coverage != null) 'coverage': coverage,
        'createdAt': detail.createdAt?.toIso8601String(),
        'createdByName': submitter,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final bundle = _detailBundle;
    final hero = _heroDetail;
    final formTitle = _template?.title ?? detail?.title ?? '提交详情';
    final submitter = _submitterName.trim();
    final titledForm = submitter.isEmpty
        ? formTitle
        : '$submitter - $formTitle';
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: DunesColors.resolve(
        context,
        XfProposalUi.bg,
        role: DunesColorRole.surface,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            XflowDsBar(
              crumb: '动态审批 · 返回列表',
              title: formTitle,
              onBack: () => widget.navigation.popTo(widget.backScreen),
              extraAction: detail == null
                  ? null
                  : TurtleAskButton(
                      label: 'Turtle 辅审',
                      compact: true,
                      tooltip: '带入当前审批单详情交给 Turtle 辅助审查与风控提示',
                      onTap: () {
                        final buf = StringBuffer()
                          ..writeln('【沙丘审批单上下文】')
                          ..writeln('单据标题：$titledForm')
                          ..writeln('单据 ID：${detail.id}')
                          ..writeln('状态：${detail.status}');
                        if (detail.formData.isNotEmpty) {
                          buf.writeln('表单字段：');
                          var count = 0;
                          for (final e in detail.formData.entries) {
                            if (count >= 60) {buf.writeln('仅展示前 60 个非空字段，请注明资料不完整。');break;}
                            final val = '${e.value ?? ''}'.trim();
                            if (val.isEmpty) continue;
                            buf.writeln('- ${e.key}: ${val.length > 380 ? '${val.substring(0, 380)}…（节选）' : val}');
                            count++;
                          }
                        }
                        buf.writeln(
                          '\n请帮我做审批辅助核查：1）梳理核心金额、关键事实与合理性；2）指出潜在风险点或需要补充确认的问题；3）给出简要审批意见参考。',
                        );
                        TurtleBridge.instance.ask(
                          context,
                          TurtleContextRequest(
                            source: 'approval',objectKey:'${widget.businessId}:${detail.id}',autoSend:true,
                            title: '审批辅审 · $formTitle',
                            prompt: buf.toString(),
                          ),
                        );
                      },
                    ),
              onForward: detail == null
                  ? null
                  : () => unawaited(_forwardApproval()),
              forwarding: _forwarding,
            ),
            if (detail != null &&
                detail.status.toUpperCase() == 'PENDING' &&
                widget.session.effectiveTurtleAccess &&
                !widget.session.isExternalUser)
              Offstage(
                offstage: keyboardOpen,
                child: TurtleNudgeStrip(
                  message: '单据字段较多，先让 Turtle 划重点查风险？',
                  actionLabel: '帮我辅审',
                  onAction: () {
                    final buf = StringBuffer()
                      ..writeln('【沙丘待办审批上下文】')
                      ..writeln('单据标题：$titledForm')
                      ..writeln('单据 ID：${detail.id}')
                      ..writeln('状态：${detail.status}');
                    if (detail.formData.isNotEmpty) {
                      buf.writeln('表单字段：');
                      var count = 0;
                      for (final e in detail.formData.entries) {
                        if (count >= 60) {buf.writeln('仅展示前 60 个非空字段，请注明资料不完整。');break;}
                        final val = '${e.value ?? ''}'.trim();
                        if (val.isEmpty) continue;
                        buf.writeln(
                          '- ${e.key}: ${val.length > 380 ? '${val.substring(0, 380)}…（节选）' : val}',
                        );
                        count++;
                      }
                    }
                    buf.writeln(
                      '\n请帮我做审批辅助核查：1）梳理核心金额与事实；2）指出潜在风险点；3）给出简要审批意见参考。',
                    );
                    TurtleBridge.instance.ask(
                      context,
                      TurtleContextRequest(
                        source: 'approval',objectKey:'${widget.businessId}:${detail.id}',autoSend:true,
                        title: '审批辅审 · $formTitle',
                        prompt: buf.toString(),
                      ),
                    );
                  },
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _error != null
                  ? Center(child: Text(_error!))
                  : SelectionArea(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final isWide = constraints.maxWidth >= 960;
                            final heroCard = hero == null
                                ? null
                                : XfDetHero(
                                    detail: hero,
                                    queueBadge:
                                        _myTodo != null && _pendingTotal > 1
                                        ? '待审 $_pendingTotal 项'
                                        : null,
                                  );
                            final mainColumnChildren = <Widget>[
                              ?heroCard,
                              if (bundle != null) ...[
                                XfDetClosedBanner(detail: bundle.detail),
                                XfDetRejectBanner(
                                  detail: bundle.detail,
                                  info: lastRejectStep(
                                    bundle.trail,
                                    bundle.assigneeNames,
                                  ),
                                ),
                                if (_todoEnabled)
                                  XfDetTaskTodoBanner(
                                    subStatus: detail?.subStatus ?? '',
                                    myTask: _myTask,
                                  ),
                              ],
                              if (_billTotal > 0)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _billRefreshing
                                              ? '正在更新账单信息…'
                                              : _billUpdated == _billTotal
                                              ? '账单信息已更新 · 审批金额以提交时为准'
                                              : '账单更新 $_billUpdated / $_billTotal，未更新项显示提交时数据',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: DunesColors.resolve(
                                              context,
                                              DunesColors.text2,
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (!_billRefreshing)
                                        TextButton(
                                          onPressed: _refreshBills,
                                          child: Text(
                                            _billUpdated < _billTotal
                                                ? '重试'
                                                : '刷新账单',
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              XflowFormCard(
                                title: titledForm,
                                child: XfDetFormSections(
                                  sections: buildFieldSections(
                                    [
                                      for (final f in _template!.fields)
                                        if (f.key != 'probationSnapshot' &&
                                            f.key != 'computerCommitment')
                                          f,
                                    ],
                                    _liveBillForm ?? detail!.formData,
                                    bundle!.detail,
                                  ),
                                  service: _service,
                                  onOpenLinkedProposal:
                                      (proposalId, source, businessType) {
                                        openLinkedProposalDetail(
                                          context: context,
                                          session: widget.session,
                                          proposalId: proposalId,
                                          source: source,
                                          businessType: businessType,
                                        );
                                      },
                                ),
                              ),
                              if ((detail?.formData ?? const {})
                                  .containsKey('computerCommitment'))
                                XflowFormCard(
                                  title: '承诺书',
                                  child: ComputerCommitment(
                                    service: _service,
                                    value: detail!.formData['computerCommitment'],
                                  ),
                                ),
                              if (detail?.formData['probationSnapshot'] is List)
                                XflowFormCard(
                                  title: '转正考核',
                                  child: HrGoalOverview(
                                    goals:
                                        detail!.formData['probationSnapshot']
                                            as List,
                                  ),
                                ),
                              XfDetTaskCompletionCard(
                                form:
                                    detail?.formData ??
                                    const <String, dynamic>{},
                                service: _service,
                                fields: _template?.fields ?? const [],
                              ),
                            ];
                            final trackCard = XflowFormCard(
                              title: '审批进度',
                              tag: _trail == null ? '待同步' : '流程追踪',
                              child: XfDetTrackTimeline(bundle: bundle),
                            );
                            final commentsCard = XfDetCommentsSection(
                              service: _service,
                              businessType: widget.businessType,
                              businessId: widget.businessId,
                              fallbackPeople: _fallbackStakeholders(bundle),
                            );
                            final actionsCard = XfDetActions(
                              detail: bundle.detail,
                              canReedit: bundle.canReedit,
                              onReedit: widget.onEdit,
                              onVoid: _voidSubmission,
                            );

                            if (isWide) {
                              return RefreshIndicator(
                                color: DunesColors.brandPurple,
                                onRefresh: _load,
                                child: SingleChildScrollView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  keyboardDismissBehavior:
                                      ScrollViewKeyboardDismissBehavior.onDrag,
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    14,
                                    20,
                                    20,
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1180,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            flex: 13,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                ...mainColumnChildren,
                                                actionsCard,
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            flex: 8,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                trackCard,
                                                commentsCard,
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }

                            return RefreshIndicator(
                              color: DunesColors.brandPurple,
                              onRefresh: _load,
                              child: ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  12,
                                  16,
                                ),
                                children: [
                                  ...mainColumnChildren,
                                  commentsCard,
                                  trackCard,
                                  actionsCard,
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
            ),
            if (_myTodo != null) ...[
              XfDetApproveDock(
                key: const ValueKey('xf_det_approve_dock'),
                onApprove: _approve,
                onReject: _reject,
                onTransfer: _canTransferMyTodo ? _transfer : null,
                compact: keyboardOpen,
              ),
              if (!keyboardOpen)
                XfDetNextPendingFooter(
                  totalCount: _pendingTotal,
                  loading: _pendingBusy,
                  onPressed: _pendingBusy
                      ? null
                      : () => unawaited(_goNextPending(afterDecision: false)),
                ),
            ] else if (_todoEnabled && _myTask != null)
              XfDetTaskDock(
                item: _myTask!,
                busy: _taskBusy,
                onComplete: _completeMyTask,
              )
            else if (_canWithdraw ||
                (detail?.status.toUpperCase() == 'DRAFT' &&
                    widget.session.userId > 0 &&
                    detail?.createdById == widget.session.userId))
              XflowXfActionBar(
                label: detail?.status.toUpperCase() == 'DRAFT'
                    ? '编辑并重新提交'
                    : '撤回审批',
                loading: false,
                onPressed: detail?.status.toUpperCase() == 'DRAFT'
                    ? widget.onEdit
                    : _withdraw,
              )
            else if (_canDeleteVoided)
              XflowXfActionBar(
                label: '删除',
                icon: Icons.delete_outline,
                loading: false,
                onPressed: _deleteVoided,
              ),
          ],
        ),
      ),
    );
  }
}
