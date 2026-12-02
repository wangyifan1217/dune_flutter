import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../kb/kb_document_coordinator.dart';
import '../proposal_intake/proposal_intake_change_page.dart';
import '../proposal_intake/proposal_intake_models.dart';
import '../proposal_intake/proposal_intake_service.dart';
import '../proposal_intake/proposal_meeting_minutes.dart';
import '../shell/dunes_toast.dart';
import '../tasks/task_api.dart';
import '../tasks/task_link_api.dart';
import '../tasks/task_link_models.dart';
import '../tasks/task_models.dart';
import '../tasks/task_proposal_bind_section.dart';
import 'meeting_direction_summary.dart';
import 'meeting_proposal_link.dart';
import 'meeting_task_create_dialog.dart';
import 'native_meeting_models.dart';

/// 会议详情的「任务建议与联动」区块：AI 分析状态、已同步任务、创建任务建议卡、关联已有任务与提案。
/// 数据按组织者过滤，非组织者拿到空数据时整块不渲染，零打扰。
class MeetingTaskSuggestionsSection extends StatefulWidget {
  const MeetingTaskSuggestionsSection({
    super.key,
    required this.session,
    required this.meetingId,
    this.canLinkTasks = false,
    this.meeting,
  });

  final AuthSession session;
  final int meetingId;
  final bool canLinkTasks;
  final NativeMeetingDetail? meeting;

  @override
  State<MeetingTaskSuggestionsSection> createState() =>
      _MeetingTaskSuggestionsSectionState();
}

class _MeetingTaskSuggestionsSectionState
    extends State<MeetingTaskSuggestionsSection> {
  late final TaskLinkApi _api = TaskLinkApi(widget.session);
  late final ProposalIntakeService _proposalService = ProposalIntakeService(
    session: widget.session,
  );
  MeetingTaskBindData _data = const MeetingTaskBindData();
  List<ProposalIntakeRow> _linkedProposals = const [];
  bool _loaded = false;
  bool _busy = false;
  bool _recommending = false;
  String? _selectedDirection;
  List<Map<String, dynamic>> _recommendations = const [];
  Timer? _poll;
  final List<Timer> _delayed = [];

  @override
  void initState() {
    super.initState();
    _load();
    unawaited(_loadLinkedProposals());
    // 纪要入库知识库后 AI 分析随即开始，延迟补拉两次接住新状态。
    KbDocumentCoordinator.instance.addListener(_onKbChanged);
  }

  @override
  void didUpdateWidget(covariant MeetingTaskSuggestionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.meetingId != widget.meetingId) {
      _data = const MeetingTaskBindData();
      _linkedProposals = const [];
      _recommendations = const [];
      _recommending = false;
      _loaded = false;
      _load();
      unawaited(_loadLinkedProposals());
    }
  }

  @override
  void dispose() {
    KbDocumentCoordinator.instance.removeListener(_onKbChanged);
    _poll?.cancel();
    for (final t in _delayed) {
      t.cancel();
    }
    super.dispose();
  }

  void _onKbChanged() {
    for (final delay in const [Duration(seconds: 3), Duration(seconds: 10)]) {
      _delayed.add(
        Timer(delay, () {
          if (mounted) _load();
        }),
      );
    }
  }

  Future<void> _loadLinkedProposals() async {
    final meetingId = widget.meetingId;
    if (widget.meeting == null || meetingId <= 0) return;
    try {
      final result = await _proposalService.fetchList(page: 0, pageSize: 200);
      if (!mounted || widget.meetingId != meetingId) return;
      final matched = result.items
          .where(
            (row) => proposalMeetingMinutesOf(
              row.form,
            ).any((m) => m.meetingId == meetingId),
          )
          .toList(growable: false);
      setState(() => _linkedProposals = matched);
    } catch (_) {}
  }

  Future<void> _openLinkedProposalChange(ProposalIntakeRow row) async {
    await showProposalIntakeChange(
      context: context,
      session: widget.session,
      proposalId: row.id,
      service: _proposalService,
      proposal: row,
    );
    if (mounted) unawaited(_loadLinkedProposals());
  }

  Future<void> _linkProposal() async {
    final meeting = widget.meeting;
    if (meeting == null || _busy) return;
    final linked = await showMeetingProposalPicker(
      context,
      session: widget.session,
      meeting: meeting,
    );
    if (linked && mounted) {
      await _loadLinkedProposals();
    }
  }

  Future<void> _load() async {
    final meetingId = widget.meetingId;
    try {
      final data = await _api.fetchMeetingSuggestions(meetingId);
      if (!mounted || widget.meetingId != meetingId) return;
      setState(() {
        _data = data;
        _loaded = true;
      });
      _managePolling();
    } catch (_) {
      if (!mounted || widget.meetingId != meetingId) return;
      setState(() => _loaded = true);
    }
  }

  void _managePolling() {
    final running = _data.bindRun?.isRunningFresh == true;
    if (running && _poll == null) {
      _poll = Timer.periodic(const Duration(seconds: 5), (_) => _load());
    } else if (!running && _poll != null) {
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> _regenerate() async {
    final meetingId = widget.meetingId;
    final confirmed = await _confirmTaskAction(
      title: '重新生成会议任务',
      content: '将根据最新会议纪要重新生成待处理的任务建议，现有待处理建议（含稍后提醒）会被替换；已创建和已关联的任务不受影响。是否继续？',
      confirmLabel: '重新生成',
    );
    if (!confirmed || !mounted || _busy || widget.meetingId != meetingId) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _api.regenerateMeetingTasks(meetingId);
      if (mounted && widget.meetingId == meetingId) {
        await _load();
        if (mounted) showDunesCenterToast(context, '正在根据会议纪要生成任务建议');
      }
    } catch (error) {
      if (mounted && widget.meetingId == meetingId) {
        showDunesCenterToast(context, '$error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _linkExistingTask() async {
    if (_busy) return;
    final meetingId = widget.meetingId;
    final task = await showDialog<TaskItem>(
      context: context,
      builder: (_) => _MeetingTaskPicker(
        api: TaskApi(widget.session),
        linkedIds: _data.syncedTasks.map((task) => task.taskId).toSet(),
      ),
    );
    if (task == null || !mounted || widget.meetingId != meetingId || _busy) {
      return;
    }
    final confirmed = await _confirmTaskAction(
      title: '确认关联任务',
      content: '将本次会议纪要关联到「${task.title}」。确认后可在任务详情查看会议记录。',
      confirmLabel: '确认关联',
    );
    if (!confirmed || !mounted || widget.meetingId != meetingId || _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _api.addLink(task.id, {'kind': 'meeting', 'meetingId': meetingId});
      if (!mounted || widget.meetingId != meetingId) return;
      showDunesCenterToast(context, '已关联任务「${task.title}」');
      await _load();
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recommendTasks() async {
    if (_recommending) return;
    final meetingId = widget.meetingId;
    setState(() => _recommending = true);
    try {
      final items = await _api.recommendMeetingTasks(meetingId);
      if (!mounted || widget.meetingId != meetingId) return;
      final linked = _data.syncedTasks.map((task) => task.taskId).toSet();
      setState(
        () => _recommendations = items
            .where(
              (item) => !linked.contains((item['taskId'] as num?)?.toInt()),
            )
            .toList(),
      );
      if (_recommendations.isEmpty) {
        showDunesCenterToast(context, '未找到相关任务，可手动关联');
      }
    } catch (error) {
      if (mounted && widget.meetingId == meetingId) {
        showDunesCenterToast(context, '$error');
      }
    } finally {
      if (mounted && widget.meetingId == meetingId) {
        setState(() => _recommending = false);
      }
    }
  }

  Future<void> _linkRecommended(Map<String, dynamic> item) async {
    if (_busy) return;
    final meetingId = widget.meetingId;
    final taskId = (item['taskId'] as num?)?.toInt() ?? 0;
    final title = '${item['title'] ?? ''}';
    if (taskId <= 0) return;
    final confirmed = await _confirmTaskAction(
      title: '确认关联任务',
      content: '将本次会议纪要关联到「$title」。确认后可在任务详情查看会议记录。',
      confirmLabel: '确认关联',
    );
    if (!confirmed || !mounted || widget.meetingId != meetingId || _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await _api.addLink(taskId, {'kind': 'meeting', 'meetingId': meetingId});
      if (!mounted || widget.meetingId != meetingId) return;
      setState(
        () =>
            _recommendations.removeWhere((entry) => entry['taskId'] == taskId),
      );
      await _load();
      if (mounted) showDunesCenterToast(context, '已关联任务「$title」');
    } catch (error) {
      if (mounted) showDunesCenterToast(context, '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  TaskProposalChoice? get _defaultLinkedProposal => _linkedProposals.isEmpty
      ? null
      : TaskProposalChoice(
          id: _linkedProposals.first.id,
          kind: normalizeProposalIntakeKind(_linkedProposals.first.kind),
          title: _linkedProposals.first.title.isEmpty
              ? '提案 #${_linkedProposals.first.id}'
              : _linkedProposals.first.title,
          version: _linkedProposals.first.version,
        );

  Future<void> _accept(
    MeetingTaskSuggestion sug, {
    String? title,
    String? description,
    String? acceptanceCriteria,
    int? ownerUserId,
    String? priority,
    required DateTime startAt,
    required DateTime dueAt,
    int? parentTaskId,
    int? proposalId,
    String proposalKind = 'sales',
    bool silent = false,
  }) async {
    try {
      final task = await _api.acceptSuggestion(
        widget.meetingId,
        sug.id,
        title: title,
        description: description,
        acceptanceCriteria: acceptanceCriteria,
        ownerUserId: ownerUserId,
        priority: priority,
        startAt: startAt,
        dueAt: dueAt,
        parentTaskId: parentTaskId,
      );
      if (task.id > 0 && proposalId != null && proposalId > 0) {
        try {
          await bindTaskProposal(
            widget.session,
            task.id,
            proposalId,
            proposalKind: proposalKind,
          );
        } catch (_) {}
      }
      if (!mounted) return;
      if (!silent) {
        showDunesCenterToast(context, '已创建任务「${task.title}」');
      }
      await _load();
    } catch (e) {
      if (mounted && !silent) showDunesCenterToast(context, '$e');
    }
  }

  Future<void> _acceptAll() async {
    if (_busy) return;
    final all = List<MeetingTaskSuggestion>.from(_data.suggestions);
    final draft = await showMeetingTaskCreateDialog(
      context,
      session: widget.session,
      title: '全部创建任务',
      batchCount: all.length,
      initialProposal: _defaultLinkedProposal,
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      for (final sug in all) {
        await _accept(
          sug,
          ownerUserId: draft.ownerUserId,
          priority: draft.priority,
          startAt: draft.startAt,
          dueAt: draft.dueAt,
          parentTaskId: draft.parentTaskId,
          proposalId: draft.proposalId,
          proposalKind: draft.proposalKind,
          silent: true,
        );
      }
      if (mounted) {
        showDunesCenterToast(context, '已创建 ${all.length} 个任务');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dismiss(MeetingTaskSuggestion sug) async {
    if (_busy) return;
    final confirmed = await _confirmTaskAction(
      title: '确认忽略任务建议',
      content: '“${sug.suggestedTitle}”将不再出现在本次会议的任务建议中。',
      confirmLabel: '确认忽略',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.dismissSuggestion(widget.meetingId, sug.id);
      if (!mounted) return;
      setState(() {
        _data = MeetingTaskBindData(
          suggestions: _data.suggestions
              .where((s) => s.id != sug.id)
              .toList(growable: false),
          syncedTasks: _data.syncedTasks,
          bindRun: _data.bindRun,
          canRegenerate: _data.canRegenerate,
        );
      });
      showDunesCenterToast(context, '已忽略，之后不再提示');
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createFromSuggestion(MeetingTaskSuggestion sug) async {
    final draft = await showMeetingTaskCreateDialog(
      context,
      session: widget.session,
      title: sug.suggestedTitle,
      description: sug.suggestedDescription,
      acceptanceCriteria: sug.decisionExcerpt,
      initialProposal: _defaultLinkedProposal,
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _accept(
        sug,
        title: draft.title,
        description: draft.description,
        acceptanceCriteria: draft.acceptanceCriteria,
        ownerUserId: draft.ownerUserId,
        priority: draft.priority,
        startAt: draft.startAt,
        dueAt: draft.dueAt,
        parentTaskId: draft.parentTaskId,
        proposalId: draft.proposalId,
        proposalKind: draft.proposalKind,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncSuggestionToProposal(MeetingTaskSuggestion sug) async {
    if (_busy) return;
    var target = _defaultLinkedProposal;
    if (target == null) {
      target = await showTaskProposalPickerDialog(
        context,
        session: widget.session,
      );
      if (target == null || !mounted) return;
    }

    setState(() => _busy = true);
    try {
      final base = widget.session.apiBase.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse(
        '$base/qianji/proposals/${target.id}/topology/checkins',
      ).replace(queryParameters: {'kind': target.kind});
      final detail = sug.suggestedDescription.trim().isNotEmpty
          ? sug.suggestedDescription.trim()
          : sug.decisionExcerpt.trim();
      final content = detail.isEmpty
          ? sug.suggestedTitle.trim()
          : '${sug.suggestedTitle.trim()}：$detail';
      final resp = await http.post(
        uri,
        headers: {
          'Authorization': 'Bearer ${widget.session.token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'stageTitle': '会议纪要同步',
          'checkinType': 'meeting_sync',
          'content': content,
          'meetingId': widget.meetingId,
          'progressPct': 0,
        }),
      );
      if (resp.statusCode >= 400) {
        throw Exception('同步到提案失败');
      }
      try {
        await _api.dismissSuggestion(widget.meetingId, sug.id);
      } catch (_) {}
      if (!mounted) return;
      showDunesCenterToast(
        context,
        '已同步到提案「${target.title}」（未创建任务）',
      );
      await _load();
    } catch (e) {
      if (mounted) showDunesCenterToast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmTaskAction({
    required String title,
    required String content,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(title),
            content: Text(content),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: destructive
                      ? DunesColors.resolve(
                          ctx,
                          DunesColors.coral,
                          role: DunesColorRole.surface,
                        )
                      : DunesColors.resolve(
                          ctx,
                          DunesColors.brandPurple,
                          role: DunesColorRole.surface,
                        ),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(confirmLabel),
              ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final running = _data.bindRun?.isRunningFresh == true;
    if (!_loaded ||
        (!widget.canLinkTasks &&
            _data.suggestions.isEmpty &&
            _data.syncedTasks.isEmpty &&
            _linkedProposals.isEmpty &&
            !running)) {
      return const SizedBox.shrink();
    }
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentSoft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final green = DunesColors.resolve(context, DunesColors.green);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.task_alt_outlined, size: 18, color: accent),
              const SizedBox(width: 8),
              Text(
                '会议任务与联动',
                style: DunesTypography.sans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, DunesColors.text),
                  context: context,
                ),
              ),
              if (_data.suggestions.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accentSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '待处理 ${_data.suggestions.length}',
                    style: DunesTypography.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: accent,
                      context: context,
                    ),
                  ),
                ),
              ],
              if (_linkedProposals.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accentSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '提案 ${_linkedProposals.length}',
                    style: DunesTypography.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: accent,
                      context: context,
                    ),
                  ),
                ),
              ],
              if (_data.syncedTasks.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolveNullable(
                      context,
                      green.withValues(alpha: 0.11),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '已关联 ${_data.syncedTasks.length}',
                    style: DunesTypography.sans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: green,
                      context: context,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (widget.canLinkTasks && _data.canRegenerate)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: DunesColors.resolve(
                      context,
                      DunesColors.text2,
                    ),
                  ),
                  onPressed: _busy || running ? null : _regenerate,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: Text(
                    '重新生成',
                    style: DunesTypography.sans(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      context: context,
                    ),
                  ),
                ),
            ],
          ),
          if (widget.canLinkTasks || _data.suggestions.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.canLinkTasks)
                  _actionPill(
                    icon: Icons.auto_awesome_rounded,
                    label: _recommending ? 'AI 分析中…' : 'AI 推荐任务',
                    highlighted: true,
                    onTap: _busy || _recommending ? null : _recommendTasks,
                  ),
                if (widget.canLinkTasks)
                  _actionPill(
                    icon: Icons.add_link_rounded,
                    label: '关联已有任务',
                    onTap: _busy ? null : _linkExistingTask,
                  ),
                if (widget.canLinkTasks && widget.meeting != null)
                  _actionPill(
                    icon: Icons.description_outlined,
                    label: '关联已有提案',
                    onTap: _busy ? null : _linkProposal,
                  ),
                if (_data.suggestions.length > 1)
                  _actionPill(
                    icon: Icons.playlist_add_check_rounded,
                    label: '全部创建 (${_data.suggestions.length})',
                    primary: true,
                    onTap: _busy ? null : _acceptAll,
                  ),
              ],
            ),
          ],
          if (_data.suggestions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '任务建议也会同步到任务助手，可直接创建或关联已有工作项。',
              style: DunesTypography.sans(
                fontSize: 11.5,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ],
          if (_data.bindRun?.status == 'failed') ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: DunesColors.resolveNullable(
                  context,
                  DunesColors.resolve(context, DunesColors.coral)
                      .withValues(alpha: 0.08),
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                _data.bindRun!.detail.isEmpty
                    ? '生成失败，原有待处理建议已保留，请稍后重试'
                    : _data.bindRun!.detail,
                style: DunesTypography.sans(
                  color: DunesColors.resolve(context, DunesColors.coral),
                  fontSize: 12,
                  context: context,
                ),
              ),
            ),
          ],
          if (_recommendations.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: accentSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accent.withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 15, color: accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'AI 推荐关联的已有任务',
                          style: DunesTypography.sans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: accent,
                            context: context,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => setState(() => _recommendations = []),
                        child: const Text('收起'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (var i = 0; i < _recommendations.length; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          Colors.white,
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${_recommendations[i]['title'] ?? ''}',
                                  style: DunesTypography.sans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: DunesColors.resolve(
                                      context,
                                      DunesColors.text,
                                    ),
                                    context: context,
                                  ),
                                ),
                                if ('${_recommendations[i]['reason'] ?? ''}'
                                    .trim()
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_recommendations[i]['reason']}',
                                    style: DunesTypography.sans(
                                      fontSize: 11.5,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text2,
                                      ),
                                      context: context,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              backgroundColor: accentSoft,
                              foregroundColor: accent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _busy
                                ? null
                                : () => _linkRecommended(_recommendations[i]),
                            child: const Text('关联'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (running) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: accentSoft,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'AI 正在分析最新纪要，识别待办与相关任务…',
                    style: DunesTypography.sans(
                      fontSize: 12,
                      color: DunesColors.resolve(
                        context,
                        DunesColors.brandPurpleDeep,
                      ),
                      context: context,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_linkedProposals.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '已关联提案 (${_linkedProposals.length})',
              style: DunesTypography.sans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
            const SizedBox(height: 6),
            for (final row in _linkedProposals)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.bgSoft,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.description_outlined,
                      size: 16,
                      color: accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.title.isEmpty ? '未命名提案' : row.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                              context: context,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Text(
                                row.code,
                                style: DunesTypography.mono(
                                  fontSize: 11,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                  context: context,
                                ),
                              ),
                              if (row.change != null) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DunesColors.resolveNullable(
                                      context,
                                      DunesColors.resolve(
                                        context,
                                        DunesColors.amber,
                                      ).withValues(alpha: 0.14),
                                      role: DunesColorRole.surface,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '变更中',
                                    style: DunesTypography.sans(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.amber,
                                      ),
                                      context: context,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: accentSoft,
                        foregroundColor: accent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () =>
                          unawaited(_openLinkedProposalChange(row)),
                      icon: const Icon(Icons.edit_note_rounded, size: 15),
                      label: Text(
                        row.change != null ? '查看变更' : '提案变更',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (_data.syncedTasks.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '已关联任务',
              style: DunesTypography.sans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
            const SizedBox(height: 6),
            for (final t in _data.syncedTasks)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.bgSoft,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 15,
                      color: green,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.taskTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text,
                          ),
                          context: context,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 48,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: (t.progressPct.clamp(0, 100)) / 100,
                          minHeight: 4,
                          backgroundColor: border,
                          valueColor: AlwaysStoppedAnimation<Color>(green),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${t.progressPct}%',
                      style: DunesTypography.mono(
                        fontSize: 11,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        context: context,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (_data.suggestions.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildDirectionGroupedSuggestions(),
          ],
        ],
      ),
    );
  }

  Widget _buildDirectionGroupedSuggestions() {
    final grouped = <String, List<MeetingTaskSuggestion>>{};
    for (final dir in kMeetingTaskDirections) {
      grouped[dir] = <MeetingTaskSuggestion>[];
    }
    for (final sug in _data.suggestions) {
      final dir = sug.effectiveDirection;
      grouped.putIfAbsent(dir, () => <MeetingTaskSuggestion>[]).add(sug);
    }
    final activeDirections = kMeetingTaskDirections
        .where((d) => (grouped[d] ?? const []).isNotEmpty)
        .toList(growable: false);
    final selected =
        _selectedDirection != null &&
            activeDirections.contains(_selectedDirection)
        ? _selectedDirection
        : null;
    final visibleDirections = selected != null
        ? <String>[selected]
        : activeDirections;
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentSoft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );

    Widget dirFilterChip({
      required String label,
      required bool isSelected,
      required Color color,
      required VoidCallback onTap,
    }) {
      return InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
          decoration: BoxDecoration(
            color: isSelected
                ? DunesColors.resolveNullable(
                    context,
                    color.withValues(alpha: 0.13),
                    role: DunesColorRole.surface,
                  )
                : DunesColors.resolve(
                    context,
                    Colors.white,
                    role: DunesColorRole.surface,
                  ),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isSelected ? color.withValues(alpha: 0.45) : border,
            ),
          ),
          child: Text(
            label,
            style: DunesTypography.sans(
              fontSize: 11.5,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected
                  ? color
                  : DunesColors.resolve(context, DunesColors.text2),
              context: context,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (activeDirections.length > 1) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              dirFilterChip(
                label: '全部 (${_data.suggestions.length})',
                isSelected: selected == null,
                color: accent,
                onTap: () => setState(() => _selectedDirection = null),
              ),
              for (final dir in activeDirections)
                dirFilterChip(
                  label: '$dir (${grouped[dir]!.length})',
                  isSelected: selected == dir,
                  color: meetingDirectionStyle(context, dir).color,
                  onTap: () => setState(() => _selectedDirection = dir),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        for (var i = 0; i < visibleDirections.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _buildDirectionGroupBlock(
            direction: visibleDirections[i],
            items: grouped[visibleDirections[i]]!,
            accentSoft: accentSoft,
          ),
        ],
      ],
    );
  }

  Widget _buildDirectionGroupBlock({
    required String direction,
    required List<MeetingTaskSuggestion> items,
    required Color accentSoft,
  }) {
    final style = meetingDirectionStyle(context, direction);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: DunesColors.resolveNullable(
                    context,
                    style.color.withValues(alpha: 0.12),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(style.icon, size: 13, color: style.color),
                    const SizedBox(width: 4),
                    Text(
                      direction,
                      style: DunesTypography.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: style.color,
                        context: context,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${items.length} 条建议',
                style: DunesTypography.sans(
                  fontSize: 11.5,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ],
          ),
        ),
        for (final sug in items)
          _buildSuggestionCard(sug, accentOverride: style.color),
      ],
    );
  }

  Widget _actionPill({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool highlighted = false,
    bool primary = false,
  }) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentSoft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final bg = primary
        ? accent
        : highlighted
        ? accentSoft
        : DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          );
    final fg = primary
        ? Colors.white
        : highlighted
        ? accent
        : DunesColors.resolve(context, DunesColors.text2);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: primary
                ? null
                : Border.all(
                    color: highlighted ? accent.withValues(alpha: 0.30) : border,
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14.5, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: DunesTypography.sans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                  context: context,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSuggestionCard(
    MeetingTaskSuggestion sug, {
    Color? accentOverride,
  }) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final barColor = accentOverride ?? accent;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 3.5, color: barColor.withValues(alpha: 0.78)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sug.suggestedTitle,
                        style: DunesTypography.sans(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(context, DunesColors.text),
                          context: context,
                        ),
                      ),
                      if (sug.suggestedDescription.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          sug.suggestedDescription,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: DunesTypography.sans(
                            fontSize: 12.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                            height: 1.45,
                            context: context,
                          ),
                        ),
                      ],
                      if (sug.decisionExcerpt.trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: DunesColors.resolve(
                              context,
                              Colors.white,
                              role: DunesColorRole.surface,
                            ),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            '原文依据：${sug.decisionExcerpt}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              fontSize: 11.5,
                              height: 1.4,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              context: context,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: _busy
                                ? null
                                : () => _createFromSuggestion(sug),
                            icon: const Icon(Icons.add_task_rounded, size: 15),
                            label: const Text('创建任务'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: accent,
                              side: BorderSide(
                                color: accent.withValues(alpha: 0.4),
                              ),
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: _busy
                                ? null
                                : () => _syncSuggestionToProposal(sug),
                            icon: const Icon(Icons.hub_outlined, size: 14),
                            label: const Text('同步到提案'),
                          ),
                          const Spacer(),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: _busy ? null : () => _dismiss(sug),
                            child: const Text('忽略'),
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
}

class _MeetingTaskPicker extends StatefulWidget {
  const _MeetingTaskPicker({required this.api, required this.linkedIds});

  final TaskApi api;
  final Set<int> linkedIds;

  @override
  State<_MeetingTaskPicker> createState() => _MeetingTaskPickerState();
}

class _MeetingTaskPickerState extends State<_MeetingTaskPicker> {
  final _search = TextEditingController();
  int _page = 0;
  Timer? _debounce;
  late Future<TaskListPage> _results = _fetch();

  Future<TaskListPage> _fetch() => widget.api.listTasksPage(
    scope: 'editable_main',
    q: _search.text,
    page: _page,
  );

  void _loadPage(int page) {
    _debounce?.cancel();
    setState(() {
      _page = page;
      _results = _fetch();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentSoft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final green = DunesColors.resolve(context, DunesColors.green);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: (MediaQuery.sizeOf(context).height * 0.72).clamp(
            320.0,
            560.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.add_link_rounded, size: 20, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '关联已有任务',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                          ),
                        ),
                        Text(
                          '选择要挂载本次会议纪要的主任务',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 11.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 40,
                child: TextField(
                  controller: _search,
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 13,
                    color: DunesColors.resolve(context, DunesColors.text),
                  ),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    hintText: '搜索任务标题…',
                    hintStyle: DunesTypography.sans(
                      context: context,
                      fontSize: 12.5,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: () {
                              _search.clear();
                              _loadPage(0);
                            },
                          ),
                    filled: true,
                    fillColor: DunesColors.resolve(
                      context,
                      DunesColors.bgSoft,
                      role: DunesColorRole.surface,
                    ),
                    contentPadding: EdgeInsets.zero,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: border),
                    ),
                  ),
                  onChanged: (_) {
                    setState(() {});
                    _debounce?.cancel();
                    _debounce = Timer(
                      const Duration(milliseconds: 300),
                      () => _loadPage(0),
                    );
                  },
                  onSubmitted: (_) => _loadPage(0),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: FutureBuilder<TaskListPage>(
                  future: _results,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      );
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: TextButton(
                          onPressed: () => _loadPage(_page),
                          child: const Text('加载失败，点击重试'),
                        ),
                      );
                    }
                    final results = snapshot.requireData;
                    return Column(
                      children: [
                        Expanded(
                          child: results.items.isEmpty
                              ? Center(
                                  child: Text(
                                    '暂无可关联任务',
                                    style: DunesTypography.sans(
                                      context: context,
                                      fontSize: 13,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  key: ValueKey(_results),
                                  itemCount: results.items.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 8),
                                  itemBuilder: (context, index) {
                                    final task = results.items[index];
                                    final linked = widget.linkedIds.contains(
                                      task.id,
                                    );
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(11),
                                      onTap: linked
                                          ? null
                                          : () => Navigator.pop(context, task),
                                      child: Container(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          10,
                                          10,
                                          10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: DunesColors.resolve(
                                            context,
                                            Colors.white,
                                            role: DunesColorRole.surface,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                          border: Border.all(color: border),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                task.title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: DunesTypography.sans(
                                                  context: context,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: linked
                                                      ? DunesColors.resolve(
                                                          context,
                                                          DunesColors.text3,
                                                        )
                                                      : DunesColors.resolve(
                                                          context,
                                                          DunesColors.text,
                                                        ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            if (linked)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      DunesColors.resolveNullable(
                                                        context,
                                                        green.withValues(
                                                          alpha: 0.12,
                                                        ),
                                                        role: DunesColorRole
                                                            .surface,
                                                      ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        999,
                                                      ),
                                                ),
                                                child: Text(
                                                  '已关联',
                                                  style: DunesTypography.sans(
                                                    context: context,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: green,
                                                  ),
                                                ),
                                              )
                                            else
                                              FilledButton.tonal(
                                                style: FilledButton.styleFrom(
                                                  backgroundColor: accentSoft,
                                                  foregroundColor: accent,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 11,
                                                        vertical: 5,
                                                      ),
                                                  minimumSize: Size.zero,
                                                  tapTargetSize:
                                                      MaterialTapTargetSize
                                                          .shrinkWrap,
                                                ),
                                                onPressed: () => Navigator.pop(
                                                  context,
                                                  task,
                                                ),
                                                child: const Text('关联'),
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                        if (_page > 0 || results.hasMore) ...[
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: _page > 0
                                    ? () => _loadPage(_page - 1)
                                    : null,
                                child: const Text('上一页'),
                              ),
                              Text(
                                '第 ${_page + 1} 页',
                                style: DunesTypography.sans(
                                  context: context,
                                  fontSize: 12,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text2,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: results.hasMore
                                    ? () => _loadPage(_page + 1)
                                    : null,
                                child: const Text('下一页'),
                              ),
                            ],
                          ),
                        ],
                      ],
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
}
