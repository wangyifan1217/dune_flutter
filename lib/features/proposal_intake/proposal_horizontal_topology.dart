import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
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
  });

  final int id;
  final int userId;
  final String userName;
  final String stageTitle;
  final String checkinType;
  final String content;
  final String createdAt;

  factory _TopologyCheckin.fromJson(Map<String, dynamic> j) => _TopologyCheckin(
    id: (j['id'] as num?)?.toInt() ?? 0,
    userId: (j['userId'] as num?)?.toInt() ?? 0,
    userName: '${j['userName'] ?? ''}',
    stageTitle: '${j['stageTitle'] ?? ''}',
    checkinType: '${j['checkinType'] ?? 'progress'}',
    content: '${j['content'] ?? ''}',
    createdAt: '${j['createdAt'] ?? ''}',
  );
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
  });

  final AuthSession session;
  final int proposalId;
  final String proposalTitle;
  final String proposalStatus;
  final int proposalVersion;
  final String proposalType;
  final List<ProposalMeetingMinute> minutes;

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
  List<_TopologyMilestone> _milestones = const [];
  List<_TopologyCheckin> _checkins = const [];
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
  void didUpdateWidget(covariant ProposalHorizontalTopologySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.proposalId != widget.proposalId && widget.proposalId > 0) {
      unawaited(_load());
    }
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
      ]);
      final resp = results[0] as http.Response;
      final changes = results[1] as ProposalIntakeChangeList;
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

  Future<void> _openCheckinDialog() async {
    final stageCtrl = TextEditingController(
      text: _milestones.isNotEmpty ? _milestones.first.stageTitle : '方案迭代',
    );
    final contentCtrl = TextEditingController();
    String checkinType = 'progress';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('提案过程打卡'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: stageCtrl,
                  decoration: const InputDecoration(
                    labelText: '所属阶段',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: checkinType,
                  decoration: const InputDecoration(
                    labelText: '记录类型',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'progress', child: Text('过程打卡 / 进展')),
                    DropdownMenuItem(value: 'meeting_sync', child: Text('会议讨论同步')),
                    DropdownMenuItem(value: 'revision_needed', child: Text('识别需修正项')),
                  ],
                  onChanged: (v) => setDlg(() => checkinType = v ?? 'progress'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: contentCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '打卡内容（留存可追溯记录）',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('提交打卡'),
            ),
          ],
        ),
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

  @override
  Widget build(BuildContext context) {
    if (widget.proposalId <= 0) return const SizedBox.shrink();
    final border = DunesColors.resolve(
      context,
      const Color(0xFFDED9F2),
      role: DunesColorRole.border,
    );
    final surface = DunesColors.resolve(
      context,
      const Color(0xFFFAF9FF),
      role: DunesColorRole.surface,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.hub_outlined, size: 18, color: _purple),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '提案内容横向拓扑图 & 迭代追溯',
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'v${widget.proposalVersion} · 关联会议 ${widget.minutes.length} 场 · 变更轮次 ${_changes.length} 轮 · 打卡 ${_checkins.length} 条',
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 11,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _generating ? null : _generateAiSchedule,
                icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                label: Text(_generating ? '生成中...' : 'AI 时间分布'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _openCheckinDialog,
                icon: const Icon(Icons.fact_check_outlined, size: 15),
                label: const Text('过程打卡'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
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
          if (_checkins.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: border),
            const SizedBox(height: 8),
            Text(
              '过程打卡与修改留痕（最近 ${_checkins.length > 5 ? 5 : _checkins.length} 条）',
              style: DunesTypography.sans(
                context: context,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
            const SizedBox(height: 6),
            for (final c in _checkins.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 5),
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: c.checkinType == 'revision_needed'
                            ? _gold
                            : _purple,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_shortTime(c.createdAt)} · ${c.userName.isEmpty ? '成员#${c.userId}' : c.userName}'
                        '${c.stageTitle.isNotEmpty ? ' [${c.stageTitle}]' : ''}：${c.content}',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 11.5,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _arrow() => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 34),
    child: Icon(Icons.arrow_forward_rounded, size: 18, color: Color(0xFFB4B0CC)),
  );

  Widget _originNode(BuildContext context, Color border) {
    return Container(
      width: 196,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, _purpleFill, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _purple.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '提案起点 · 初级版本',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _purple),
          ),
          const SizedBox(height: 5),
          Text(
            widget.proposalTitle.isEmpty ? '当前提案' : widget.proposalTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DunesTypography.sans(
              context: context,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '版本 v${widget.proposalVersion} · 会议 ${widget.minutes.length} 场',
            style: DunesTypography.sans(
              context: context,
              fontSize: 10.5,
              color: DunesColors.resolve(context, DunesColors.text2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyScheduleNode(BuildContext context, Color border) {
    return Container(
      width: 220,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, Colors.white, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '尚未生成时间分布',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '点击上方「AI 时间分布」自动拆解横向阶段与起止时间',
            style: DunesTypography.sans(
              context: context,
              fontSize: 11,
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
    final stColor = _statusColor(m.status);
    final stFill = _statusFill(m.status);
    return Container(
      width: 210,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, Colors.white, role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: m.status == 'in_progress' ? _purple.withValues(alpha: 0.5) : border,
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
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => _cycleMilestoneStatus(m),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(context, stFill, role: DunesColorRole.surface),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    _statusLabel(m.status),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: stColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (m.plannedStart.isNotEmpty || m.plannedEnd.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              '📅 ${m.plannedStart} – ${m.plannedEnd} · ${m.ownerHint}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DunesTypography.sans(
                context: context,
                fontSize: 10.5,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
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
