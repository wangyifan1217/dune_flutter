import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../chat/im_ui_kit.dart';
import '../shell/dunes_toast.dart';
import '../tasks/native_task_detail_page.dart';
import 'proposal_intake_change_models.dart';
import 'proposal_intake_change_page.dart';
import 'proposal_intake_service.dart';
import 'proposal_meeting_minutes.dart';

class _TopologyMilestone {
  const _TopologyMilestone({
    required this.id,
    required this.stageOrder,
    required this.stageTitle,
    required this.ownerHint,
    required this.plannedStart,
    required this.plannedEnd,
    required this.deliverable,
    required this.status,
  });

  final int id;
  final int stageOrder;
  final String stageTitle;
  final String ownerHint;
  final String plannedStart;
  final String plannedEnd;
  final String deliverable;
  final String status; // pending | in_progress | done

  factory _TopologyMilestone.fromJson(Map<String, dynamic> j) =>
      _TopologyMilestone(
        id: (j['id'] as num?)?.toInt() ?? 0,
        stageOrder: (j['stageOrder'] as num?)?.toInt() ?? 0,
        stageTitle: '${j['stageTitle'] ?? ''}',
        ownerHint: '${j['ownerHint'] ?? ''}',
        plannedStart: '${j['plannedStart'] ?? ''}',
        plannedEnd: '${j['plannedEnd'] ?? ''}',
        deliverable: '${j['deliverable'] ?? ''}',
        status: '${j['status'] ?? 'pending'}',
      );
}

class _TopologyCheckin {
  const _TopologyCheckin({
    required this.id,
    required this.userId,
    required this.userName,
    required this.stageTitle,
    required this.checkinType,
    required this.content,
    required this.createdAt,
    this.progressPct,
  });

  final int id;
  final int userId;
  final String userName;
  final String stageTitle;
  final String checkinType;
  final String content;
  final String createdAt;
  final int? progressPct;

  factory _TopologyCheckin.fromJson(Map<String, dynamic> j) => _TopologyCheckin(
    id: (j['id'] as num?)?.toInt() ?? 0,
    userId: (j['userId'] as num?)?.toInt() ?? 0,
    userName: '${j['userName'] ?? ''}',
    stageTitle: '${j['stageTitle'] ?? ''}',
    checkinType: '${j['checkinType'] ?? 'progress'}',
    content: '${j['content'] ?? ''}',
    createdAt: '${j['createdAt'] ?? ''}',
    progressPct: (j['progressPct'] as num?)?.toInt(),
  );
}

class _TopologyLinkedTask {
  const _TopologyLinkedTask({
    required this.taskId,
    required this.title,
    required this.status,
    required this.progressPct,
    required this.ownerUserId,
    required this.ownerName,
    required this.dueAt,
  });

  final int taskId;
  final String title;
  final String status;
  final int progressPct;
  final int ownerUserId;
  final String ownerName;
  final String dueAt;

  factory _TopologyLinkedTask.fromJson(Map<String, dynamic> j) {
    return _TopologyLinkedTask(
      taskId: (j['taskId'] as num?)?.toInt() ?? 0,
      title: '${j['title'] ?? ''}',
      status: '${j['status'] ?? 'todo'}',
      progressPct: (j['progressPct'] as num?)?.toInt() ?? 0,
      ownerUserId: (j['ownerUserId'] as num?)?.toInt() ?? 0,
      ownerName: '${j['ownerName'] ?? ''}',
      dueAt: '${j['dueAt'] ?? ''}',
    );
  }
}

/// 提案内容横向拓扑图（需求 4、5、6）：
/// - 纵向树改为横向展示：初级版本 → AI 时间分布里程碑 → 会议修正与变更审批追溯
/// - 支持过程打卡留痕（记录人员 ID 与时间）与里程碑状态推进
class ProposalHorizontalTopologySection extends StatefulWidget {
  const ProposalHorizontalTopologySection({
    super.key,
    required this.session,
    required this.proposalId,
    required this.proposalTitle,
    required this.proposalStatus,
    required this.proposalVersion,
    required this.proposalType,
    required this.minutes,
    this.onOpenChange,
  });

  final AuthSession session;
  final int proposalId;
  final String proposalTitle;
  final String proposalStatus;
  final int proposalVersion;
  final String proposalType;
  final List<ProposalMeetingMinute> minutes;
  final VoidCallback? onOpenChange;

  @override
  State<ProposalHorizontalTopologySection> createState() =>
      _ProposalHorizontalTopologySectionState();
}

class _ProposalHorizontalTopologySectionState
    extends State<ProposalHorizontalTopologySection> {
  static const _purple = Color(0xFF3B10B9);
  static const _purpleFill = Color(0xFFE7E1FB);
  static const _teal = Color(0xFF00685D);
  static const _tealFill = Color(0xFFDDF6F1);
  static const _gold = Color(0xFFDE8800);
  static const _goldFill = Color(0xFFFCF3E2);

  bool _loading = true;
  bool _generating = false;
  bool _showAllCheckins = false;
  bool _showAllLinkedTasks = false;
  List<_TopologyMilestone> _milestones = const [];
  List<_TopologyCheckin> _checkins = const [];
  List<_TopologyLinkedTask> _linkedTasks = const [];
  List<ProposalIntakeChange> _changes = const [];

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${widget.session.token}',
    'Content-Type': 'application/json',
  };

  Uri _uri(String suffix) {
    final base = widget.session.apiBase.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse(
      '$base/qianji/proposals/${widget.proposalId}/topology$suffix',
    ).replace(queryParameters: {'kind': widget.proposalType});
  }

  final _topologyScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.proposalId > 0) {
      unawaited(_load());
    } else {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _topologyScroll.dispose();
    super.dispose();
  }

  void _scrollTopologyBy(double delta) {
    if (!_topologyScroll.hasClients) return;
    final pos = _topologyScroll.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    unawaited(
      _topologyScroll.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Widget _topologyScrollArrow({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final accent = ImVisualTokens.accent(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: ImVisualTokens.cardSurface(context).withValues(alpha: 0.94),
        shape: CircleBorder(
          side: BorderSide(color: accent.withValues(alpha: 0.28), width: 0.9),
        ),
        elevation: 4,
        shadowColor: accent.withValues(alpha: 0.22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(icon, size: 20, color: accent),
          ),
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant ProposalHorizontalTopologySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.proposalId != widget.proposalId && widget.proposalId > 0) {
      unawaited(_load());
    }
  }

  Uri _linkedTasksUri() {
    final base = widget.session.apiBase.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse(
      '$base/qianji/proposals/${widget.proposalId}/linked-tasks',
    ).replace(queryParameters: {'kind': widget.proposalType});
  }

  Future<List<_TopologyLinkedTask>> _fetchLinkedTasks() async {
    try {
      final resp = await http.get(_linkedTasksUri(), headers: _headers);
      if (resp.statusCode >= 400) return const [];
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      final items = body is Map && body['data'] is Map
          ? (body['data']['items'] as List? ?? const [])
          : const [];
      return items
          .whereType<Map>()
          .map((e) => _TopologyLinkedTask.fromJson(Map<String, dynamic>.from(e)))
          .where((t) => t.taskId > 0)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _openTaskDetail(int taskId) async {
    if (taskId <= 0) return;
    if (isDesktopCommOnly || MediaQuery.sizeOf(context).width >= 760) {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          final size = MediaQuery.sizeOf(ctx);
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 36,
              vertical: 24,
            ),
            backgroundColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 880,
                maxHeight: size.height * 0.9,
                minWidth: 520,
                minHeight: 420,
              ),
              child: Material(
                color: DunesColors.resolve(
                  ctx,
                  DunesColors.bgApp,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: NativeTaskDetailView(
                  session: widget.session,
                  taskId: taskId,
                  onBack: () => Navigator.of(ctx).pop(),
                ),
              ),
            ),
          );
        },
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (ctx) => Scaffold(
            body: SafeArea(
              child: NativeTaskDetailView(
                session: widget.session,
                taskId: taskId,
                onBack: () => Navigator.of(ctx).pop(),
              ),
            ),
          ),
        ),
      );
    }
    if (mounted) unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        http.get(_uri(''), headers: _headers),
        widget.proposalType == 'funding'
            ? Future.value(
                const ProposalIntakeChangeList(
                  items: <ProposalIntakeChange>[],
                ),
              )
            : ProposalIntakeService(session: widget.session)
                .fetchChanges(widget.proposalId)
                .catchError(
                  (_) => const ProposalIntakeChangeList(
                    items: <ProposalIntakeChange>[],
                  ),
                ),
        _fetchLinkedTasks(),
      ]);
      final resp = results[0] as http.Response;
      final changes = results[1] as ProposalIntakeChangeList;
      final tasks = results[2] as List<_TopologyLinkedTask>;
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      final data = body is Map && body['data'] is Map
          ? Map<String, dynamic>.from(body['data'] as Map)
          : const <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _milestones = (data['milestones'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => _TopologyMilestone.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false);
        _checkins = (data['checkins'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => _TopologyCheckin.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false);
        _linkedTasks = tasks;
        _changes = changes.items;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _generateAiSchedule() async {
    if (_generating || widget.proposalId <= 0) return;
    setState(() => _generating = true);
    try {
      final resp = await http.post(
        _uri('/ai-schedule'),
        headers: _headers,
        body: jsonEncode({
          'title': widget.proposalTitle,
          'proposalType': widget.proposalType,
          'meetingCount': widget.minutes.length,
        }),
      );
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      if (resp.statusCode >= 400 || (body is Map && body['success'] == false)) {
        throw Exception(body is Map ? '${body['message'] ?? '生成失败'}' : '生成失败');
      }
      if (mounted) showDunesToast(context, '已生成横向时间分布');
      await _load();
    } catch (e) {
      if (mounted) showDunesToast(context, friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _cycleMilestoneStatus(_TopologyMilestone m) async {
    final next = switch (m.status) {
      'pending' => 'in_progress',
      'in_progress' => 'done',
      _ => 'pending',
    };
    try {
      final resp = await http.patch(
        _uri('/milestones/${m.id}'),
        headers: _headers,
        body: jsonEncode({'status': next}),
      );
      if (resp.statusCode >= 400) throw Exception('更新失败');
      await _load();
    } catch (e) {
      if (mounted) showDunesToast(context, friendlyErrorText(e));
    }
  }

  InputDecoration _checkinInputDeco(BuildContext ctx, String label, {String? hint}) {
    final dark = ImVisualTokens.isDark(ctx);
    final accent = ImVisualTokens.accent(ctx);
    final border = ImVisualTokens.hairlineBorder(ctx);
    final fill = dark
        ? Colors.white.withValues(alpha: 0.05)
        : const Color(0xFFF6F4FB);
    final baseBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: border, width: 0.8),
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: baseBorder,
      enabledBorder: baseBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: accent, width: 1.3),
      ),
    );
  }

  Future<void> _openCheckinDialog({
    String? initialStage,
    String? initialType,
    int? initialProgress,
  }) async {
    final stageOptions = <String>{
      if ((initialStage ?? '').trim().isNotEmpty) initialStage!.trim(),
      for (final m in _milestones)
        if (m.stageTitle.trim().isNotEmpty) m.stageTitle.trim(),
      '方案迭代',
    }.toList();
    final stageCtrl = TextEditingController(
      text: (initialStage ?? '').trim().isNotEmpty
          ? initialStage!.trim()
          : stageOptions.first,
    );
    final contentCtrl = TextEditingController();
    String checkinType = (initialType ?? '').trim().isNotEmpty
        ? initialType!.trim()
        : 'progress';
    bool trackProgress = true;
    int progressPct = (initialProgress ?? 50).clamp(0, 100);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final dark = ImVisualTokens.isDark(ctx);
          final accent = ImVisualTokens.accent(ctx);
          final accentText = ImVisualTokens.accentText(ctx);
          final border = ImVisualTokens.hairlineBorder(ctx);
          final slotBg = dark
              ? Colors.white.withValues(alpha: 0.06)
              : const Color(0xFFE7E2F3);

          Widget typePill(String code, String label) {
            final active = checkinType == code;
            return Expanded(
              child: ImTapScale(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setDlg(() => checkinType = code);
                },
                borderRadius: BorderRadius.circular(9),
                pressedScale: 0.96,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: active
                        ? ImVisualTokens.cardSurface(ctx)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: active
                        ? ImVisualTokens.softCardShadow(ctx)
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    label,
                    style: DunesTypography.sans(
                      context: ctx,
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active
                          ? accentText
                          : DunesColors.resolve(ctx, DunesColors.text2),
                    ),
                  ),
                ),
              ),
            );
          }

          return Dialog(
            backgroundColor: ImVisualTokens.cardSurface(ctx),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: ImVisualTokens.accentSoftSurface(ctx),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.fact_check_outlined,
                            size: 17,
                            color: accentText,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '提案过程打卡',
                            style: DunesTypography.sans(
                              context: ctx,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: DunesColors.resolve(ctx, DunesColors.text),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (stageOptions.length > 1) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final st in stageOptions)
                            ImTapScale(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setDlg(() => stageCtrl.text = st);
                              },
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4.5,
                                ),
                                decoration: BoxDecoration(
                                  color: stageCtrl.text.trim() == st
                                      ? ImVisualTokens.accentSoftSurface(ctx)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: stageCtrl.text.trim() == st
                                        ? accent.withValues(alpha: 0.45)
                                        : border,
                                  ),
                                ),
                                child: Text(
                                  st,
                                  style: DunesTypography.sans(
                                    context: ctx,
                                    fontSize: 11.5,
                                    fontWeight: stageCtrl.text.trim() == st
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: stageCtrl.text.trim() == st
                                        ? accentText
                                        : DunesColors.resolve(
                                            ctx,
                                            DunesColors.text2,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: stageCtrl,
                      decoration: _checkinInputDeco(ctx, '所属阶段'),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: slotBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          typePill('progress', '过程进展'),
                          typePill('meeting_sync', '会议同步'),
                          typePill('revision_needed', '需修正项'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: contentCtrl,
                      minLines: 3,
                      maxLines: 6,
                      decoration: _checkinInputDeco(
                        ctx,
                        '打卡内容（留存可追溯记录）',
                        hint: '记录当前阶段推进结论、会议决议或需要修正的点…',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        ImTapScale(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setDlg(() => trackProgress = !trackProgress);
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: trackProgress
                                  ? ImVisualTokens.accentSoftSurface(ctx)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: trackProgress
                                    ? accent.withValues(alpha: 0.45)
                                    : border,
                              ),
                            ),
                            child: Text(
                              trackProgress
                                  ? '推进进度 $progressPct%'
                                  : '+ 附带进度%',
                              style: DunesTypography.mono(
                                context: ctx,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: trackProgress
                                    ? accentText
                                    : DunesColors.resolve(
                                        ctx,
                                        DunesColors.text2,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        if (trackProgress)
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(ctx).copyWith(
                                activeTrackColor: accent,
                                thumbColor: accent,
                                inactiveTrackColor: border,
                              ),
                              child: Slider(
                                value: progressPct.toDouble(),
                                min: 0,
                                max: 100,
                                divisions: 20,
                                onChanged: (v) =>
                                    setDlg(() => progressPct = v.round()),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('取消'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 10,
                            ),
                          ),
                          child: const Text('提交打卡'),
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
    );
    if (ok != true || contentCtrl.text.trim().isEmpty) return;
    try {
      final resp = await http.post(
        _uri('/checkins'),
        headers: _headers,
        body: jsonEncode({
          'stageTitle': stageCtrl.text.trim(),
          'checkinType': checkinType,
          'content': contentCtrl.text.trim(),
          if (trackProgress) 'progressPct': progressPct,
        }),
      );
      if (resp.statusCode >= 400) throw Exception('打卡失败');
      if (mounted) showDunesToast(context, '过程打卡已记录');
      await _load();
    } catch (e) {
      if (mounted) showDunesToast(context, friendlyErrorText(e));
    }
  }

  String _statusLabel(String s) => switch (s) {
    'done' => '已完成',
    'in_progress' => '进行中',
    _ => '待开始',
  };

  Color _statusColor(String s) => switch (s) {
    'done' => _teal,
    'in_progress' => _purple,
    _ => const Color(0xFF646482),
  };

  Color _statusFill(String s) => switch (s) {
    'done' => _tealFill,
    'in_progress' => _purpleFill,
    _ => const Color(0xFFF0EFF6),
  };

  String _shortTime(String raw) {
    if (raw.length >= 16) return raw.substring(5, 16).replaceAll('T', ' ');
    return raw;
  }

  (String, Color) _checkinTypeMeta(BuildContext context, String type) {
    final accentText = ImVisualTokens.accentText(context);
    return switch (type) {
      'revision_needed' => ('需修正项', _gold),
      'meeting_sync' => ('会议同步', const Color(0xFF2563EB)),
      _ => ('过程进展', accentText),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (widget.proposalId <= 0) return const SizedBox.shrink();
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final border = ImVisualTokens.hairlineBorder(context);
    final visibleCheckins = _showAllCheckins
        ? _checkins
        : _checkins.take(3).toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: ImVisualTokens.cardSurface(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border, width: 0.75),
        boxShadow: ImVisualTokens.softCardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 3.5,
                    height: 15,
                    decoration: BoxDecoration(
                      gradient: ImVisualTokens.primaryGradient(context),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '提案内容横向拓扑图 & 迭代追溯',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                      Text(
                        'v${widget.proposalVersion} · 会议 ${widget.minutes.length} 场 · 任务 ${_linkedTasks.length} 项 · 变更 ${_changes.length} 轮 · 打卡 ${_checkins.length} 条',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 11,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_changes.isNotEmpty && widget.onOpenChange != null) ...[
                    ImTapScale(
                      onTap: widget.onOpenChange,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _goldFill,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _gold.withValues(alpha: 0.35),
                            width: 0.85,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.compare_arrows_rounded,
                              size: 14,
                              color: _gold,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '变更明细 (${_changes.length})',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _gold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  ImTapScale(
                    onTap: _generating ? null : _generateAiSchedule,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: ImVisualTokens.accentSoftSurface(context),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.25),
                          width: 0.7,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: accentText,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _generating ? '生成中...' : 'AI 时间分布',
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: accentText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ImTapScale(
                    onTap: _openCheckinDialog,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        gradient: ImVisualTokens.primaryGradient(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.fact_check_outlined,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '过程打卡',
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: accent,
                ),
              ),
            )
          else
            Stack(
              alignment: Alignment.center,
              children: [
                Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent &&
                        _topologyScroll.hasClients) {
                      final pos = _topologyScroll.position;
                      if (pos.maxScrollExtent <= 0) return;
                      final delta = event.scrollDelta.dx.abs() > 0.1
                          ? event.scrollDelta.dx
                          : event.scrollDelta.dy;
                      final next = (pos.pixels + delta).clamp(
                        0.0,
                        pos.maxScrollExtent,
                      );
                      if (next != pos.pixels) {
                        _topologyScroll.jumpTo(next);
                      }
                    }
                  },
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      dragDevices: const {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                        PointerDeviceKind.stylus,
                      },
                    ),
                    child: Scrollbar(
                      controller: _topologyScroll,
                      thumbVisibility: true,
                      interactive: true,
                      thickness: 5,
                      radius: const Radius.circular(999),
                      child: SingleChildScrollView(
                        controller: _topologyScroll,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _originNode(context, border),
                            if (_milestones.isEmpty) ...[
                              _arrow(),
                              _emptyScheduleNode(context, border),
                            ] else
                              for (final m in _milestones) ...[
                                _arrow(),
                                _milestoneNode(context, m, border),
                              ],
                            if (_changes.isNotEmpty) ...[
                              _arrow(),
                              _changesNode(context, border),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                AnimatedBuilder(
                  animation: _topologyScroll,
                  builder: (context, _) {
                    final hasClients = _topologyScroll.hasClients;
                    final canLeft =
                        hasClients && _topologyScroll.position.pixels > 8;
                    final canRight =
                        hasClients &&
                        _topologyScroll.position.maxScrollExtent > 8 &&
                        _topologyScroll.position.pixels <
                            _topologyScroll.position.maxScrollExtent - 8;
                    if (!canLeft && !canRight) return const SizedBox.shrink();
                    return Positioned.fill(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (canLeft)
                            _topologyScrollArrow(
                              icon: Icons.chevron_left_rounded,
                              tooltip: '向左滚动',
                              onTap: () => _scrollTopologyBy(-280),
                            )
                          else
                            const SizedBox.shrink(),
                          if (canRight)
                            _topologyScrollArrow(
                              icon: Icons.chevron_right_rounded,
                              tooltip: '向右滚动',
                              onTap: () => _scrollTopologyBy(280),
                            )
                          else
                            const SizedBox.shrink(),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          if (!_loading && _linkedTasks.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 0.7, color: border),
            const SizedBox(height: 10),
            _buildLinkedTasksSection(context, border),
          ],
          if (_checkins.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 0.7, color: border),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '过程打卡与修改留痕 (${_checkins.length})',
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, DunesColors.text2),
                  ),
                ),
                const Spacer(),
                if (_checkins.length > 3)
                  ImTapScale(
                    onTap: () =>
                        setState(() => _showAllCheckins = !_showAllCheckins),
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      child: Text(
                        _showAllCheckins ? '收起' : '查看全部 ${_checkins.length} 条',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: accentText,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < visibleCheckins.length; i++) ...[
              Builder(
                builder: (context) {
                  final c = visibleCheckins[i];
                  final (typeLabel, typeColor) = _checkinTypeMeta(
                    context,
                    c.checkinType,
                  );
                  return Container(
                    margin: EdgeInsets.only(
                      bottom: i == visibleCheckins.length - 1 ? 0 : 8,
                    ),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.04)
                          : const Color(0xFFF6F4FB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: border, width: 0.6),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: typeColor.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                typeLabel,
                                style: DunesTypography.sans(
                                  context: context,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: typeColor,
                                ),
                              ),
                            ),
                            if (c.stageTitle.trim().isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: ImVisualTokens.accentSoftSurface(
                                    context,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  c.stageTitle.trim(),
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: accentText,
                                  ),
                                ),
                              ),
                            if (c.progressPct != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _teal.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '进度 ${c.progressPct}%',
                                  style: DunesTypography.mono(
                                    context: context,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: _teal,
                                  ),
                                ),
                              ),
                            Text(
                              c.userName.isEmpty
                                  ? '成员#${c.userId}'
                                  : c.userName,
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                              ),
                            ),
                            Text(
                              _shortTime(c.createdAt),
                              style: DunesTypography.mono(
                                context: context,
                                fontSize: 10.5,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                            ImTapScale(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                unawaited(
                                  _openCheckinDialog(
                                    initialStage: c.stageTitle,
                                    initialType: c.checkinType,
                                    initialProgress: c.progressPct ?? 50,
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: ImVisualTokens.accentSoftSurface(
                                    context,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.trending_up_rounded,
                                      size: 11,
                                      color: accentText,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '更新进度',
                                      style: DunesTypography.sans(
                                        context: context,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: accentText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          c.content,
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 12.5,
                            height: 1.45,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildLinkedTasksSection(BuildContext context, Color border) {
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final visible = _showAllLinkedTasks
        ? _linkedTasks
        : _linkedTasks.take(4).toList(growable: false);
    final avgPct = _linkedTasks.isEmpty
        ? 0
        : (_linkedTasks.fold<int>(0, (s, t) => s + t.progressPct) /
                  _linkedTasks.length)
              .round();

    (String, Color) taskStatusMeta(String s, int pct) {
      if (pct >= 100 || s == 'done') return ('已完成', _teal);
      return switch (s) {
        'in_progress' || 'doing' => ('进行中', accentText),
        'pending_review' || 'pending_confirm' => ('待确认', _gold),
        'rejected' => ('已驳回', DunesColors.resolve(context, DunesColors.coral)),
        _ => ('待开始', DunesColors.resolve(context, DunesColors.text3)),
      };
    }

    Widget taskCard(_TopologyLinkedTask t) {
      final (stLabel, stColor) = taskStatusMeta(t.status, t.progressPct);
      final pct = t.progressPct.clamp(0, 100);
      final ownerLabel = t.ownerName.trim().isNotEmpty
          ? t.ownerName.trim()
          : (t.ownerUserId > 0 ? '成员#${t.ownerUserId}' : '未指派');
      final dueLabel = t.dueAt.length >= 10 ? t.dueAt.substring(5, 10) : '';

      return ImTapScale(
        onTap: () {
          HapticFeedback.selectionClick();
          unawaited(_openTaskDetail(t.taskId));
        },
        borderRadius: BorderRadius.circular(13),
        pressedScale: 0.98,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.04)
                : const Color(0xFFF6F4FB),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: border, width: 0.65),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t.title.trim().isEmpty ? '任务 #${t.taskId}' : t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolve(context, DunesColors.text),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: stColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      stLabel,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: stColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.person_outline_rounded,
                    size: 13,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    ownerLabel,
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 11,
                      color: DunesColors.resolve(context, DunesColors.text2),
                    ),
                  ),
                  if (dueLabel.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.schedule_rounded,
                      size: 12,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      dueLabel,
                      style: DunesTypography.mono(
                        context: context,
                        fontSize: 10.5,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ],
                  const Spacer(),
                  SizedBox(
                    width: 64,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: pct / 100.0,
                        minHeight: 5,
                        backgroundColor: border,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          pct >= 100 ? _teal : accent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$pct%',
                    style: DunesTypography.mono(
                      context: context,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: pct >= 100 ? _teal : accentText,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 15,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '关联落地任务 (${_linkedTasks.length})',
              style: DunesTypography.sans(
                context: context,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: ImVisualTokens.accentSoftSurface(context),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '均进度 $avgPct%',
                style: DunesTypography.mono(
                  context: context,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: accentText,
                ),
              ),
            ),
            const Spacer(),
            if (_linkedTasks.length > 4)
              ImTapScale(
                onTap: () =>
                    setState(() => _showAllLinkedTasks = !_showAllLinkedTasks),
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    _showAllLinkedTasks
                        ? '收起'
                        : '查看全部 ${_linkedTasks.length} 项',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: accentText,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 680;
            const gap = 10.0;
            final itemWidth = isWide
                ? ((constraints.maxWidth - gap) / 2).floorToDouble()
                : constraints.maxWidth;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final t in visible)
                  SizedBox(width: itemWidth, child: taskCard(t)),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _arrow() => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 34),
    child: Icon(Icons.arrow_forward_rounded, size: 18, color: Color(0xFFB4B0CC)),
  );

  Widget _originNode(BuildContext context, Color border) {
    final accentText = ImVisualTokens.accentText(context);
    return Container(
      width: 196,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ImVisualTokens.accentSoftSurface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: ImVisualTokens.accent(context).withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '提案起点 · 初级版本',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: accentText,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            widget.proposalTitle.isEmpty ? '当前提案' : widget.proposalTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DunesTypography.sans(
              context: context,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '版本 v${widget.proposalVersion} · 会议 ${widget.minutes.length} 场',
            style: DunesTypography.sans(
              context: context,
              fontSize: 11,
              color: DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyScheduleNode(BuildContext context, Color border) {
    final dark = ImVisualTokens.isDark(context);
    return Container(
      width: 224,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.04)
            : const Color(0xFFF6F4FB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '尚未生成时间分布',
            style: DunesTypography.sans(
              context: context,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, DunesColors.text),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '点击上方「AI 时间分布」自动拆解横向阶段与起止时间',
            style: DunesTypography.sans(
              context: context,
              fontSize: 11,
              height: 1.4,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
        ],
      ),
    );
  }

  Widget _milestoneNode(
    BuildContext context,
    _TopologyMilestone m,
    Color border,
  ) {
    final dark = ImVisualTokens.isDark(context);
    final stColor = _statusColor(m.status);
    final stFill = _statusFill(m.status);
    return Container(
      width: 214,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.04)
            : const Color(0xFFF6F4FB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: m.status == 'in_progress'
              ? _purple.withValues(alpha: 0.45)
              : border,
          width: m.status == 'in_progress' ? 1.1 : 0.75,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  m.stageTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ImTapScale(
                borderRadius: BorderRadius.circular(99),
                onTap: () => _cycleMilestoneStatus(m),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      stFill,
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    _statusLabel(m.status),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: stColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (m.plannedStart.isNotEmpty || m.plannedEnd.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_rounded,
                  size: 11,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${m.plannedStart} – ${m.plannedEnd} · ${m.ownerHint}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 10.5,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (m.deliverable.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              m.deliverable,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: DunesTypography.sans(
                context: context,
                fontSize: 11,
                height: 1.35,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _changesNode(BuildContext context, Color border) {
    return Container(
      width: 230,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, _goldFill, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _gold.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '提案更正追溯（${_changes.length} 轮）',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: _gold,
            ),
          ),
          const SizedBox(height: 6),
          for (final ch in _changes.take(3))
            InkWell(
              onTap: () => unawaited(
                showProposalIntakeChange(
                  context: context,
                  session: widget.session,
                  proposalId: widget.proposalId,
                  changeId: ch.id,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• #${ch.id} ${proposalIntakeChangeStatusLabel(ch.status)} · ${_shortTime(ch.submittedAt.isNotEmpty ? ch.submittedAt : ch.createdAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
