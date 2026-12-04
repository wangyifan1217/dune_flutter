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
import '../meeting/native_meeting_detail_page.dart';
import '../shell/dunes_toast.dart';
import '../tasks/native_task_detail_page.dart';
import '../weekly_report/native_weekly_report_page.dart';
import 'proposal_intake_change_models.dart';
import 'proposal_intake_service.dart';
import 'proposal_meeting_minutes.dart';

class _TopologyWeeklyEntry {
  const _TopologyWeeklyEntry({
    required this.itemId,
    required this.reportId,
    required this.periodType,
    required this.periodStart,
    required this.periodEnd,
    required this.status,
    required this.userId,
    required this.userName,
    required this.marketSector,
    required this.techProductL1,
    required this.taskTitle,
    required this.selfEvalProgress,
    required this.workDone,
    required this.businessOutcome,
  });

  final int itemId;
  final int reportId;
  final String periodType;
  final String periodStart;
  final String periodEnd;
  final String status;
  final int userId;
  final String userName;
  final String marketSector;
  final String techProductL1;
  final String taskTitle;
  final int selfEvalProgress;
  final String workDone;
  final String businessOutcome;

  String get periodLabel {
    final s = periodStart.length >= 10 ? periodStart.substring(5) : periodStart;
    final e = periodEnd.length >= 10 ? periodEnd.substring(5) : periodEnd;
    if (s.isNotEmpty && e.isNotEmpty) return '$s ~ $e';
    return s.isNotEmpty ? s : '双树周报';
  }

  String get summaryText {
    if (businessOutcome.trim().isNotEmpty) return businessOutcome.trim();
    if (workDone.trim().isNotEmpty) return workDone.trim();
    return taskTitle.trim().isNotEmpty ? taskTitle.trim() : '已填报周报进展';
  }

  factory _TopologyWeeklyEntry.fromJson(Map<String, dynamic> j) =>
      _TopologyWeeklyEntry(
        itemId: (j['itemId'] as num?)?.toInt() ?? 0,
        reportId: (j['reportId'] as num?)?.toInt() ?? 0,
        periodType: '${j['periodType'] ?? 'week'}',
        periodStart: '${j['periodStart'] ?? ''}',
        periodEnd: '${j['periodEnd'] ?? ''}',
        status: '${j['status'] ?? 'draft'}',
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        userName: '${j['userName'] ?? ''}',
        marketSector: '${j['marketSector'] ?? ''}',
        techProductL1: '${j['techProductL1'] ?? ''}',
        taskTitle: '${j['taskTitle'] ?? ''}',
        selfEvalProgress: (j['selfEvalProgress'] as num?)?.toInt() ?? 0,
        workDone: '${j['workDone'] ?? ''}',
        businessOutcome: '${j['businessOutcome'] ?? ''}',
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
  static const _teal = Color(0xFF00685D);
  static const _gold = Color(0xFFDE8800);
  static const _goldFill = Color(0xFFFCF3E2);

  bool _loading = true;
  bool _showAllCheckins = false;
  bool _showAllWeeklyReports = false;
  bool _showAllLinkedTasks = false;
  List<_TopologyWeeklyEntry> _weeklyReports = const [];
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
        _weeklyReports = (data['weeklyReports'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (e) =>
                  _TopologyWeeklyEntry.fromJson(Map<String, dynamic>.from(e)),
            )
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

  Future<void> _openDualTreeWeeklyReport({int initialTab = 0}) async {
    if (isDesktopCommOnly || MediaQuery.sizeOf(context).width >= 820) {
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          final size = MediaQuery.sizeOf(ctx);
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 20,
            ),
            backgroundColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 1080,
                maxHeight: size.height * 0.92,
                minWidth: 680,
                minHeight: 480,
              ),
              child: Material(
                color: DunesColors.resolve(
                  ctx,
                  DunesColors.bgApp,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: NativeWeeklyReportPage(
                  session: widget.session,
                  initialTab: initialTab,
                  prefillProposalId: widget.proposalId,
                  prefillProposalKind: widget.proposalType,
                  prefillProposalTitle: widget.proposalTitle,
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
          builder: (ctx) => NativeWeeklyReportPage(
            session: widget.session,
            initialTab: initialTab,
            prefillProposalId: widget.proposalId,
            prefillProposalKind: widget.proposalType,
            prefillProposalTitle: widget.proposalTitle,
            onBack: () => Navigator.of(ctx).pop(),
          ),
        ),
      );
    }
    if (mounted) unawaited(_load());
  }

  Future<void> _openMeeting(ProposalMeetingMinute minute) async {
    if (minute.meetingId <= 0) return;
    await showNativeMeetingDetail(
      context: context,
      session: widget.session,
      meetingId: minute.meetingId,
      asDialog: true,
    );
    if (mounted) unawaited(_load());
  }

  void _showTopologyHelpDialog() {
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final textColor = DunesColors.resolve(context, DunesColors.text);
    final text2Color = DunesColors.resolve(context, DunesColors.text2);
    final border = ImVisualTokens.hairlineBorder(context);

    Widget guideItem(IconData icon, String title, String desc) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: ImVisualTokens.accentSoftSurface(context),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 16, color: accentText),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 12,
                      height: 1.45,
                      color: text2Color,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    unawaited(
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: border, width: 0.8),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
          title: Row(
            children: [
              Icon(Icons.route_rounded, size: 19, color: accent),
              const SizedBox(width: 8),
              Text(
                '提案推进路线图说明',
                style: DunesTypography.sans(
                  context: ctx,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  guideItem(
                    Icons.flag_rounded,
                    '立项起点',
                    '展示当前提案的立项版本与名称，作为整个推进周期的起点。',
                  ),
                  guideItem(
                    Icons.groups_rounded,
                    '会议评审',
                    '自动同步下方已关联的评审会议纪要，点击卡片可直接打开最新会议详情。',
                  ),
                  guideItem(
                    Icons.task_alt_rounded,
                    '任务落地',
                    '自动汇总关联任务的完成数与平均进度，点击卡片可直接进入任务详情跟进。',
                  ),
                  guideItem(
                    Icons.edit_note_rounded,
                    '双树周报进展（统一填报口）',
                    '提案推进进度统一在「双树周报」中填报并自动回流至此，避免两头重复填写；点击右上角「去双树周报填报」即可自动带入本提案。',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('我知道了'),
            ),
          ],
        ),
      ),
    );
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
      '会议评审',
      '任务落地',
      '方案迭代',
      '验收复盘',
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

  (String, Color) _currentLifecycleBadge(BuildContext context) {
    final accentText = ImVisualTokens.accentText(context);
    if (_weeklyReports.isNotEmpty) {
      final latestPct = _weeklyReports.first.selfEvalProgress.clamp(0, 100);
      if (latestPct >= 100) {
        return ('周报进度 100%', _teal);
      }
      if (latestPct > 0) {
        return ('周报进度 $latestPct%', accentText);
      }
    }
    if (_linkedTasks.isNotEmpty) {
      final doneCount = _linkedTasks.where((t) => t.status == 'done').length;
      if (doneCount == _linkedTasks.length) {
        return ('任务全部完成', _teal);
      }
      return ('任务推进中 $doneCount/${_linkedTasks.length}', accentText);
    }
    if (widget.minutes.isNotEmpty) {
      return ('会议评审中', accentText);
    }
    if (_changes.isNotEmpty || _checkins.isNotEmpty) {
      return ('持续跟进中', accentText);
    }
    return ('已立项', accentText);
  }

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
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: ImVisualTokens.primaryGradient(context),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.24),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.route_rounded,
                      size: 17,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '提案推进路线图',
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: ImVisualTokens.accentSoftSurface(context),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'v${widget.proposalVersion}',
                              style: DunesTypography.mono(
                                context: context,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: accentText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Builder(
                            builder: (_) {
                              final (label, color) =
                                  _currentLifecycleBadge(context);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  label,
                                  style: DunesTypography.sans(
                                    context: context,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: color,
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 4),
                          Tooltip(
                            message: '查看推进路线图说明',
                            child: InkWell(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                _showTopologyHelpDialog();
                              },
                              borderRadius: BorderRadius.circular(999),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.help_outline_rounded,
                                  size: 15,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _summaryMetricChip(
                            context,
                            icon: Icons.groups_outlined,
                            label: '会议 ${widget.minutes.length}',
                            active: widget.minutes.isNotEmpty,
                          ),
                          _summaryMetricChip(
                            context,
                            icon: Icons.task_alt_rounded,
                            label: '任务 ${_linkedTasks.length}',
                            active: _linkedTasks.isNotEmpty,
                          ),
                          _summaryMetricChip(
                            context,
                            icon: Icons.compare_arrows_rounded,
                            label: '变更 ${_changes.length}',
                            active: _changes.isNotEmpty,
                            activeColor: _gold,
                          ),
                          _summaryMetricChip(
                            context,
                            icon: Icons.account_tree_outlined,
                            label: '周报 ${_weeklyReports.length}',
                            active: _weeklyReports.isNotEmpty,
                          ),
                        ],
                      ),
                    ],
                  )),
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
                    onTap: () => unawaited(_openDualTreeWeeklyReport()),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        gradient: ImVisualTokens.primaryGradient(context),
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.24),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.edit_calendar_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '去双树周报填报',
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
                        _topologyScroll.hasClients &&
                        _topologyScroll.position.hasContentDimensions) {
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
                      scrollbars: isDesktopCommOnly,
                      dragDevices: const {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                        PointerDeviceKind.stylus,
                      },
                    ),
                    child: Builder(
                      builder: (context) {
                        final scrollView = SingleChildScrollView(
                          controller: _topologyScroll,
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.only(
                            bottom: isDesktopCommOnly ? 12 : 2,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _originNode(context, border),
                              _meetingsStageNode(context, border),
                              _tasksStageNode(context, border),
                              _progressAndChangesNode(context, border),
                            ],
                          ),
                        );
                        if (!isDesktopCommOnly) return scrollView;
                        return Scrollbar(
                          controller: _topologyScroll,
                          thumbVisibility: false,
                          interactive: true,
                          thickness: 5,
                          radius: const Radius.circular(999),
                          child: scrollView,
                        );
                      },
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  child: AnimatedBuilder(
                    animation: _topologyScroll,
                    builder: (context, _) {
                      final canLeft =
                          _topologyScroll.hasClients &&
                          _topologyScroll.position.hasContentDimensions &&
                          _topologyScroll.position.pixels > 8;
                      if (!canLeft) return const SizedBox.shrink();
                      return _topologyScrollArrow(
                        icon: Icons.chevron_left_rounded,
                        tooltip: '向左滚动',
                        onTap: () => _scrollTopologyBy(-280),
                      );
                    },
                  ),
                ),
                Positioned(
                  right: 0,
                  child: AnimatedBuilder(
                    animation: _topologyScroll,
                    builder: (context, _) {
                      final canRight =
                          _topologyScroll.hasClients &&
                          _topologyScroll.position.hasContentDimensions &&
                          _topologyScroll.position.maxScrollExtent > 8 &&
                          _topologyScroll.position.pixels <
                              _topologyScroll.position.maxScrollExtent - 8;
                      if (!canRight) return const SizedBox.shrink();
                      return _topologyScrollArrow(
                        icon: Icons.chevron_right_rounded,
                        tooltip: '向右滚动',
                        onTap: () => _scrollTopologyBy(280),
                      );
                    },
                  ),
                ),
              ],
            ),
          if (!_loading && _linkedTasks.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 0.7, color: border),
            const SizedBox(height: 10),
            _buildLinkedTasksSection(context, border),
          ],
          if (!_loading && _weeklyReports.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(height: 1, thickness: 0.7, color: border),
            const SizedBox(height: 10),
            _buildWeeklyReportsSection(context, border),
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

  Widget _summaryMetricChip(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool active,
    Color? activeColor,
  }) {
    final accentText = activeColor ?? ImVisualTokens.accentText(context);
    final muted = DunesColors.resolve(context, DunesColors.text3);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: active
            ? accentText.withValues(alpha: 0.09)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 11.5,
            color: active ? accentText : muted.withValues(alpha: 0.75),
          ),
          const SizedBox(width: 3),
          Text(
            label,
            style: DunesTypography.sans(
              context: context,
              fontSize: 11,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? accentText : muted,
            ),
          ),
        ],
      ),
    );
  }

  static const double _railNodeWidth = 240;
  static const double _railCardHeight = 114;

  /// 路线图节点外框：顶部连续时间轴轨道（连接线 + 发光节点圆点）+ 下方统一尺寸卡片。
  Widget _railNodeFrame({
    double width = _railNodeWidth,
    required bool hasPrev,
    required bool hasNext,
    required Color prevLineColor,
    required Color nextLineColor,
    required Widget dot,
    required Widget card,
  }) {
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                Expanded(
                  child: hasPrev
                      ? Container(
                          height: 2,
                          decoration: BoxDecoration(
                            color: prevLineColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                dot,
                Expanded(
                  child: hasNext
                      ? Container(
                          height: 2,
                          decoration: BoxDecoration(
                            color: nextLineColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(height: _railCardHeight, child: card),
          ),
        ],
      ),
    );
  }

  Widget _stageStatusPill(
    BuildContext context, {
    required String label,
    required Color color,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: DunesTypography.sans(
          context: context,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _originNode(BuildContext context, Color border) {
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final dark = ImVisualTokens.isDark(context);
    final dot = Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        gradient: ImVisualTokens.primaryGradient(context),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.32),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: const Icon(Icons.flag_rounded, size: 13, color: Colors.white),
    );
    final card = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark
              ? [
                  accent.withValues(alpha: 0.22),
                  accent.withValues(alpha: 0.10),
                ]
              : const [Color(0xFFF3EEFF), Color(0xFFFAF8FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent.withValues(alpha: 0.30),
          width: 0.9,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 3,
            decoration: BoxDecoration(
              gradient: ImVisualTokens.primaryGradient(context),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '01 · 立项起点',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accentText,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'v${widget.proposalVersion}',
                        style: DunesTypography.mono(
                          context: context,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accentText.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.proposalTitle.isEmpty ? '当前提案' : widget.proposalTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 13,
                      height: 1.32,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.text),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '已发起立项',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 11,
                      color: DunesColors.resolve(context, DunesColors.text2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return _railNodeFrame(
      hasPrev: false,
      hasNext: true,
      prevLineColor: Colors.transparent,
      nextLineColor: widget.minutes.isNotEmpty
          ? accent.withValues(alpha: 0.45)
          : accent.withValues(alpha: 0.25),
      dot: dot,
      card: card,
    );
  }

  Widget _meetingsStageNode(BuildContext context, Color border) {
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final dark = ImVisualTokens.isDark(context);
    final hasMeetings = widget.minutes.isNotEmpty;
    final hasTasks = _linkedTasks.isNotEmpty;
    final latest = hasMeetings ? widget.minutes.first : null;
    final isDone = hasMeetings && hasTasks;
    final stageColor = isDone ? _teal : (hasMeetings ? accent : border);

    final dot = Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: isDone
            ? _teal
            : (hasMeetings ? accent : ImVisualTokens.cardSurface(context)),
        shape: BoxShape.circle,
        border: Border.all(
          color: stageColor,
          width: hasMeetings ? 1.8 : 1.4,
        ),
        boxShadow: hasMeetings && !isDone
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.30),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : const [],
      ),
      alignment: Alignment.center,
      child: isDone
          ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
          : (hasMeetings
                ? const Icon(Icons.groups_rounded, size: 13, color: Colors.white)
                : Text(
                    '2',
                    style: DunesTypography.mono(
                      context: context,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  )),
    );

    final innerCard = Container(
      decoration: BoxDecoration(
        color: hasMeetings
            ? ImVisualTokens.cardSurface(context)
            : (dark
                  ? Colors.white.withValues(alpha: 0.03)
                  : const Color(0xFFFAF9FD)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDone
              ? _teal.withValues(alpha: 0.32)
              : (hasMeetings ? accent.withValues(alpha: 0.42) : border),
          width: hasMeetings ? 1.0 : 0.8,
        ),
        boxShadow: hasMeetings && !isDone
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.10),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : const [],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 3,
            color: isDone
                ? _teal
                : (hasMeetings ? accent : border.withValues(alpha: 0.85)),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '02 · 会议评审',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isDone
                              ? _teal
                              : (hasMeetings
                                    ? accentText
                                    : DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      )),
                        ),
                      ),
                      const Spacer(),
                      _stageStatusPill(
                        context,
                        label: hasMeetings
                            ? '共 ${widget.minutes.length} 场'
                            : '待关联',
                        color: isDone
                            ? _teal
                            : (hasMeetings
                                  ? accentText
                                  : DunesColors.resolve(
                                      context,
                                      DunesColors.text3,
                                    )),
                        bg: isDone
                            ? _teal.withValues(alpha: 0.12)
                            : (hasMeetings
                                  ? accent.withValues(alpha: 0.12)
                                  : (dark
                                        ? Colors.white.withValues(alpha: 0.06)
                                        : const Color(0xFFF0EFF6))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (latest != null) ...[
                    Text(
                      latest.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolve(context, DunesColors.text),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      latest.meetingDate.isNotEmpty
                          ? '${latest.meetingDate} · 点击查看纪要'
                          : '点击查看评审纪要',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 10.5,
                        color: accentText,
                      ),
                    ),
                  ] else ...[
                    Text(
                      '暂无关联评审会议',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '在下方绑定评审会议纪要后将自动同步至此',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 10.5,
                        height: 1.38,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final card = latest != null
        ? ImTapScale(
            onTap: () => unawaited(_openMeeting(latest)),
            borderRadius: BorderRadius.circular(14),
            child: innerCard,
          )
        : innerCard;

    return _railNodeFrame(
      hasPrev: true,
      hasNext: true,
      prevLineColor: hasMeetings
          ? (isDone ? _teal.withValues(alpha: 0.5) : accent.withValues(alpha: 0.45))
          : border,
      nextLineColor: hasTasks
          ? (isDone ? _teal.withValues(alpha: 0.5) : accent.withValues(alpha: 0.45))
          : border,
      dot: dot,
      card: card,
    );
  }

  Widget _tasksStageNode(BuildContext context, Color border) {
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final dark = ImVisualTokens.isDark(context);
    final hasTasks = _linkedTasks.isNotEmpty;
    final doneCount = _linkedTasks.where((t) => t.status == 'done').length;
    final allDone = hasTasks && doneCount == _linkedTasks.length;
    final avgPct = hasTasks
        ? (_linkedTasks.fold<int>(0, (sum, t) => sum + t.progressPct) /
                  _linkedTasks.length)
              .round()
              .clamp(0, 100)
        : 0;
    final highlightTask = hasTasks
        ? _linkedTasks.firstWhere(
            (t) => t.status != 'done',
            orElse: () => _linkedTasks.first,
          )
        : null;
    final stageColor = allDone ? _teal : (hasTasks ? accent : border);

    final dot = Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: allDone
            ? _teal
            : (hasTasks ? accent : ImVisualTokens.cardSurface(context)),
        shape: BoxShape.circle,
        border: Border.all(
          color: stageColor,
          width: hasTasks ? 1.8 : 1.4,
        ),
        boxShadow: hasTasks && !allDone
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.30),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : const [],
      ),
      alignment: Alignment.center,
      child: allDone
          ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
          : (hasTasks
                ? const Icon(
                    Icons.task_alt_rounded,
                    size: 13,
                    color: Colors.white,
                  )
                : Text(
                    '3',
                    style: DunesTypography.mono(
                      context: context,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                  )),
    );

    final innerCard = Container(
      decoration: BoxDecoration(
        color: hasTasks
            ? ImVisualTokens.cardSurface(context)
            : (dark
                  ? Colors.white.withValues(alpha: 0.03)
                  : const Color(0xFFFAF9FD)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: allDone
              ? _teal.withValues(alpha: 0.32)
              : (hasTasks ? accent.withValues(alpha: 0.42) : border),
          width: hasTasks ? 1.0 : 0.8,
        ),
        boxShadow: hasTasks && !allDone
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.10),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : const [],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 3,
            color: allDone
                ? _teal
                : (hasTasks ? accent : border.withValues(alpha: 0.85)),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '03 · 任务落地',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: allDone
                              ? _teal
                              : (hasTasks
                                    ? accentText
                                    : DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      )),
                        ),
                      ),
                      const Spacer(),
                      _stageStatusPill(
                        context,
                        label: hasTasks
                            ? '$doneCount/${_linkedTasks.length} 完成'
                            : '待拆解',
                        color: allDone
                            ? _teal
                            : (hasTasks
                                  ? accentText
                                  : DunesColors.resolve(
                                      context,
                                      DunesColors.text3,
                                    )),
                        bg: allDone
                            ? _teal.withValues(alpha: 0.12)
                            : (hasTasks
                                  ? accent.withValues(alpha: 0.12)
                                  : (dark
                                        ? Colors.white.withValues(alpha: 0.06)
                                        : const Color(0xFFF0EFF6))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (highlightTask != null) ...[
                    Text(
                      highlightTask.title.isEmpty
                          ? '任务 #${highlightTask.taskId}'
                          : highlightTask.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolve(context, DunesColors.text),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: avgPct / 100.0,
                        minHeight: 5,
                        backgroundColor: dark
                            ? Colors.white.withValues(alpha: 0.08)
                            : const Color(0xFFECEAF5),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          allDone ? _teal : accent,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Text(
                          '平均进度 $avgPct%',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 10.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '查看详情 ›',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: allDone ? _teal : accentText,
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    Text(
                      '暂无关联落地任务',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '会议待办转任务或关联执行任务后将自动追踪',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 10.5,
                        height: 1.38,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final card = highlightTask != null
        ? ImTapScale(
            onTap: () => unawaited(_openTaskDetail(highlightTask.taskId)),
            borderRadius: BorderRadius.circular(14),
            child: innerCard,
          )
        : innerCard;

    return _railNodeFrame(
      hasPrev: true,
      hasNext: true,
      prevLineColor: hasTasks
          ? (allDone ? _teal.withValues(alpha: 0.5) : accent.withValues(alpha: 0.45))
          : border,
      nextLineColor: (_weeklyReports.isNotEmpty || _changes.isNotEmpty)
          ? (_weeklyReports.isNotEmpty
                ? accent.withValues(alpha: 0.45)
                : _gold.withValues(alpha: 0.45))
          : border,
      dot: dot,
      card: card,
    );
  }

  Widget _buildWeeklyReportsSection(BuildContext context, Color border) {
    final dark = ImVisualTokens.isDark(context);
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final visible = _showAllWeeklyReports
        ? _weeklyReports
        : _weeklyReports.take(3).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.account_tree_outlined, size: 15, color: accentText),
            const SizedBox(width: 5),
            Text(
              '双树周报进展回流 (${_weeklyReports.length})',
              style: DunesTypography.sans(
                context: context,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
            const Spacer(),
            if (_weeklyReports.length > 3)
              ImTapScale(
                onTap: () => setState(
                  () => _showAllWeeklyReports = !_showAllWeeklyReports,
                ),
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Text(
                    _showAllWeeklyReports
                        ? '收起'
                        : '查看全部 ${_weeklyReports.length} 条',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: accentText,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            ImTapScale(
              onTap: () => unawaited(_openDualTreeWeeklyReport(initialTab: 1)),
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(
                  '查看双树汇总 ›',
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
        for (var i = 0; i < visible.length; i++) ...[
          Builder(
            builder: (context) {
              final w = visible[i];
              final pct = w.selfEvalProgress.clamp(0, 100);
              final isDone = pct >= 100;
              final statusLabel = switch (w.status) {
                'approved' => '已审定',
                'submitted' || 'reviewing' => '已上报',
                _ => '草稿',
              };
              return Container(
                margin: EdgeInsets.only(
                  bottom: i == visible.length - 1 ? 0 : 8,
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
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            w.periodLabel,
                            style: DunesTypography.mono(
                              context: context,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: accentText,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (isDone ? _teal : accent)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '进度 $pct%',
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: isDone ? _teal : accentText,
                            ),
                          ),
                        ),
                        Text(
                          '${w.userName.isNotEmpty ? w.userName : '成员#${w.userId}'} · $statusLabel',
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
                    const SizedBox(height: 6),
                    Text(
                      w.summaryText,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12,
                        height: 1.45,
                        color: DunesColors.resolve(context, DunesColors.text),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _progressAndChangesNode(BuildContext context, Color border) {
    final accent = ImVisualTokens.accent(context);
    final accentText = ImVisualTokens.accentText(context);
    final dark = ImVisualTokens.isDark(context);
    final hasWeekly = _weeklyReports.isNotEmpty;
    final hasChanges = _changes.isNotEmpty;
    final hasAny = hasWeekly || hasChanges;
    final latestWeekly = hasWeekly ? _weeklyReports.first : null;
    final weeklyDone =
        latestWeekly != null && latestWeekly.selfEvalProgress >= 100;

    final Color nodeColor = hasWeekly
        ? (weeklyDone ? _teal : accent)
        : (hasChanges ? _gold : border);

    final dot = Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: hasAny ? nodeColor : ImVisualTokens.cardSurface(context),
        shape: BoxShape.circle,
        border: Border.all(
          color: nodeColor,
          width: hasAny ? 1.8 : 1.4,
        ),
        boxShadow: hasAny
            ? [
                BoxShadow(
                  color: nodeColor.withValues(alpha: 0.28),
                  blurRadius: 7,
                  offset: const Offset(0, 2),
                ),
              ]
            : const [],
      ),
      alignment: Alignment.center,
      child: weeklyDone
          ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
          : (hasWeekly
                ? const Icon(
                    Icons.account_tree_rounded,
                    size: 13,
                    color: Colors.white,
                  )
                : (hasChanges
                      ? const Icon(
                          Icons.compare_arrows_rounded,
                          size: 13,
                          color: Colors.white,
                        )
                      : Text(
                          '4',
                          style: DunesTypography.mono(
                            context: context,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        ))),
    );

    final innerCard = Container(
      decoration: BoxDecoration(
        color: !hasWeekly && hasChanges
            ? DunesColors.resolve(
                context,
                _goldFill,
                role: DunesColorRole.surface,
              )
            : (hasWeekly
                  ? ImVisualTokens.cardSurface(context)
                  : (dark
                        ? Colors.white.withValues(alpha: 0.03)
                        : const Color(0xFFFAF9FD))),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: hasWeekly
              ? (weeklyDone
                    ? _teal.withValues(alpha: 0.34)
                    : accent.withValues(alpha: 0.42))
              : (hasChanges ? _gold.withValues(alpha: 0.38) : border),
          width: hasAny ? 0.95 : 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 3,
            color: hasWeekly
                ? (weeklyDone ? _teal : accent)
                : (hasChanges ? _gold : border.withValues(alpha: 0.85)),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '04 · 双树周报进展',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: hasWeekly
                              ? (weeklyDone ? _teal : accentText)
                              : (hasChanges
                                    ? _gold
                                    : DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      )),
                        ),
                      ),
                      const Spacer(),
                      _stageStatusPill(
                        context,
                        label: latestWeekly != null
                            ? '${latestWeekly.selfEvalProgress.clamp(0, 100)}%'
                            : (hasChanges
                                  ? '变更 ${_changes.length} 轮'
                                  : '待填报'),
                        color: hasWeekly
                            ? (weeklyDone ? _teal : accentText)
                            : (hasChanges
                                  ? _gold
                                  : DunesColors.resolve(
                                      context,
                                      DunesColors.text3,
                                    )),
                        bg: hasWeekly
                            ? (weeklyDone ? _teal : accent)
                                  .withValues(alpha: 0.12)
                            : (hasChanges
                                  ? _gold.withValues(alpha: 0.14)
                                  : (dark
                                        ? Colors.white.withValues(alpha: 0.06)
                                        : const Color(0xFFF0EFF6))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (latestWeekly != null) ...[
                    Text(
                      latestWeekly.summaryText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 11.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(context, DunesColors.text),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${latestWeekly.userName.isNotEmpty ? latestWeekly.userName : '成员'} · ${latestWeekly.periodLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 10.5,
                        color: weeklyDone ? _teal : accentText,
                      ),
                    ),
                  ] else if (hasChanges) ...[
                    for (final ch in _changes.take(2))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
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
                    const Spacer(),
                    Text(
                      '点击前往双树周报填报 ›',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 10.5,
                        color: _gold,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ] else ...[
                    Text(
                      '暂无周报进展',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '点此前往双树周报填报进度，提交后自动回流至此',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 10.5,
                        height: 1.38,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final card = ImTapScale(
      onTap: () => unawaited(_openDualTreeWeeklyReport()),
      borderRadius: BorderRadius.circular(14),
      child: innerCard,
    );

    return _railNodeFrame(
      hasPrev: true,
      hasNext: false,
      prevLineColor: hasAny ? nodeColor.withValues(alpha: 0.45) : border,
      nextLineColor: Colors.transparent,
      dot: dot,
      card: card,
    );
  }
}
