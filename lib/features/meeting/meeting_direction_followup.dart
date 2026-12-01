import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import '../tasks/task_link_api.dart';
import 'meeting_direction_summary.dart';

/// 主持人视角的「方向汇总与处理情况」一体化卡片：
/// 把 AI 整理的方向摘要、处理状态标签、已填备注与纪要更新提醒合在一处，减少来回对照。
class MeetingDirectionFollowup extends StatefulWidget {
  const MeetingDirectionFollowup({
    super.key,
    required this.session,
    required this.meetingId,
    required this.summary,
  });

  final AuthSession session;
  final int meetingId;
  final String summary;

  @override
  State<MeetingDirectionFollowup> createState() =>
      _MeetingDirectionFollowupState();
}

class _MeetingDirectionFollowupState extends State<MeetingDirectionFollowup> {
  late final TaskLinkApi _api = TaskLinkApi(widget.session);
  Map<String, Map<String, dynamic>> _items = {};
  bool _loading = true;
  bool _saving = false;
  int _request = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant MeetingDirectionFollowup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.meetingId != widget.meetingId ||
        oldWidget.summary != widget.summary) {
      _load();
    }
  }

  Future<void> _load() async {
    final id = widget.meetingId;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _api.fetchMeetingDirectionFollowup(id);
      if (!mounted || widget.meetingId != id || request != _request) return;
      setState(
        () => _items = {for (final item in items) '${item['direction']}': item},
      );
    } catch (e) {
      if (mounted && widget.meetingId == id && request == _request) {
        setState(() => _error = friendlyErrorText(e, fallback: '加载处理情况失败'));
      }
    } finally {
      if (mounted && widget.meetingId == id && request == _request) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _edit(String direction, String summaryText) async {
    if (_saving) return;
    final item = _items[direction];
    final stale = item?['stale'] == true;
    String state = stale ? 'pending' : '${item?['state'] ?? 'pending'}';
    final note = TextEditingController(
      text: stale ? '' : '${item?['note'] ?? ''}',
    );
    final dirStyle = meetingDirectionStyle(context, direction);

    final options = <(String, String, String, IconData)>[
      ('pending', '待处理', '暂未安排后续动作', Icons.schedule_rounded),
      ('following', '已有后续跟进', '已创建任务、关联提案或已安排推进', Icons.check_circle_outline_rounded),
      ('no_followup', '无需后续跟进', '仅作同步记录，无需额外跟进', Icons.do_not_disturb_on_outlined),
    ];

    final result = await showDialog<({String state, String note})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final accent = DunesColors.resolve(ctx, DunesColors.brandPurple);
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolveNullable(
                      ctx,
                      dirStyle.color.withValues(alpha: 0.12),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(dirStyle.icon, size: 15, color: dirStyle.color),
                      const SizedBox(width: 4),
                      Text(
                        direction,
                        style: DunesTypography.sans(
                          context: ctx,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: dirStyle.color,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    '记录处理情况',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (stale) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: DunesColors.resolve(
                            ctx,
                            DunesColors.amberSoft,
                            role: DunesColorRole.surface,
                          ),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 15,
                              color: DunesColors.resolve(ctx, DunesColors.amber),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '纪要内容已更新，请结合最新摘要重新确认处理状态。',
                                style: DunesTypography.sans(
                                  context: ctx,
                                  fontSize: 12,
                                  color: DunesColors.resolve(
                                    ctx,
                                    DunesColors.amber,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          ctx,
                          DunesColors.bgSoft,
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        summaryText,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          context: ctx,
                          fontSize: 12.5,
                          height: 1.5,
                          color: DunesColors.resolve(ctx, DunesColors.text2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '处理状态',
                      style: DunesTypography.sans(
                        context: ctx,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(ctx, DunesColors.text2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final opt in options) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setDialogState(() => state = opt.$1),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: state == opt.$1
                                  ? DunesColors.resolve(
                                      ctx,
                                      DunesColors.brandPurpleSoft,
                                      role: DunesColorRole.surface,
                                    )
                                  : DunesColors.resolve(
                                      ctx,
                                      Colors.white,
                                      role: DunesColorRole.surface,
                                    ),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: state == opt.$1
                                    ? accent
                                    : DunesColors.resolve(
                                        ctx,
                                        DunesColors.borderSoft,
                                        role: DunesColorRole.border,
                                      ),
                                width: state == opt.$1 ? 1.3 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  opt.$4,
                                  size: 18,
                                  color: state == opt.$1
                                      ? accent
                                      : DunesColors.resolve(
                                          ctx,
                                          DunesColors.text3,
                                        ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        opt.$2,
                                        style: DunesTypography.sans(
                                          context: ctx,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: state == opt.$1
                                              ? accent
                                              : DunesColors.resolve(
                                                  ctx,
                                                  DunesColors.text,
                                                ),
                                        ),
                                      ),
                                      Text(
                                        opt.$3,
                                        style: DunesTypography.sans(
                                          context: ctx,
                                          fontSize: 11.5,
                                          color: DunesColors.resolve(
                                            ctx,
                                            DunesColors.text3,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (state == opt.$1)
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 18,
                                    color: accent,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    TextField(
                      controller: note,
                      maxLength: 500,
                      minLines: 2,
                      maxLines: 4,
                      style: DunesTypography.sans(
                        context: ctx,
                        fontSize: 13,
                        color: DunesColors.resolve(ctx, DunesColors.text),
                      ),
                      decoration: InputDecoration(
                        labelText: '处理说明（选填）',
                        hintText: '例如：已建任务交给张三跟进 / 无需单独建项',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx, (
                  state: state,
                  note: note.text.trim(),
                )),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => note.dispose());
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _api.saveMeetingDirectionFollowup(widget.meetingId, {
        'direction': direction,
        'state': result.state,
        'note': result.note,
        'version': item?['version'] ?? 0,
      });
      if (!mounted) return;
      showDunesToast(context, '已保存「$direction」处理情况');
      await _load();
    } catch (e) {
      if (!mounted) return;
      showDunesToast(context, friendlyErrorText(e, fallback: '保存失败，请稍后重试'));
      await _load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  ({String label, Color color, IconData icon}) _statusMeta(
    BuildContext context,
    Map<String, dynamic>? item,
  ) {
    if (item == null) {
      return (
        label: '待处理',
        color: DunesColors.resolve(context, DunesColors.text3),
        icon: Icons.schedule_rounded,
      );
    }
    if (item['stale'] == true) {
      return (
        label: '需重新确认',
        color: DunesColors.resolve(context, DunesColors.amber),
        icon: Icons.warning_amber_rounded,
      );
    }
    return switch (item['state']) {
      'following' => (
        label: '已有跟进',
        color: DunesColors.resolve(context, DunesColors.green),
        icon: Icons.check_circle_rounded,
      ),
      'no_followup' => (
        label: '无需跟进',
        color: DunesColors.resolve(context, DunesColors.text2),
        icon: Icons.do_not_disturb_on_outlined,
      ),
      _ => (
        label: '待处理',
        color: DunesColors.resolve(context, DunesColors.text3),
        icon: Icons.schedule_rounded,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final directions = parseMeetingDirectionSummary(widget.summary);
    if (directions.isEmpty) return const SizedBox.shrink();

    var confirmedCount = 0;
    var staleCount = 0;
    for (final dir in directions.keys) {
      final item = _items[dir];
      if (item == null) continue;
      if (item['stale'] == true) {
        staleCount++;
      } else if (item['state'] == 'following' ||
          item['state'] == 'no_followup') {
        confirmedCount++;
      }
    }

    final amber = DunesColors.resolve(context, DunesColors.amber);
    final green = DunesColors.resolve(context, DunesColors.green);
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.explore_outlined, size: 18, color: accent),
              const SizedBox(width: 8),
              Text(
                '方向汇总与跟进',
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, DunesColors.text),
                ),
              ),
              const SizedBox(width: 8),
              if (!_loading && _error == null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolveNullable(
                      context,
                      (staleCount > 0
                              ? amber
                              : confirmedCount == directions.length
                              ? green
                              : accent)
                          .withValues(alpha: 0.11),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    staleCount > 0
                        ? '$staleCount 项需重新确认'
                        : '已确认 $confirmedCount/${directions.length}',
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: staleCount > 0
                          ? amber
                          : confirmedCount == directions.length
                          ? green
                          : accent,
                    ),
                  ),
                ),
              const Spacer(),
              Text(
                '点击右侧状态标记',
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
            ],
          ),
          if (_loading) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: const LinearProgressIndicator(minHeight: 3),
            ),
          ] else if (_error != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _error!,
                    style: DunesTypography.sans(
                      context: context,
                      fontSize: 12,
                      color: DunesColors.resolve(context, DunesColors.coral),
                    ),
                  ),
                ),
                TextButton(onPressed: _load, child: const Text('重试')),
              ],
            ),
          ],
          const SizedBox(height: 12),
          for (var i = 0; i < directions.length; i++) ...[
            if (i > 0) const SizedBox(height: 9),
            _buildDirectionCard(
              context,
              direction: directions.entries.elementAt(i).key,
              summaryText: directions.entries.elementAt(i).value,
              item: _items[directions.entries.elementAt(i).key],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDirectionCard(
    BuildContext context, {
    required String direction,
    required String summaryText,
    required Map<String, dynamic>? item,
  }) {
    final dirStyle = meetingDirectionStyle(context, direction);
    final status = _statusMeta(context, item);
    final stale = item?['stale'] == true;
    final note = stale ? '' : '${item?['note'] ?? ''}'.trim();

    return Material(
      color: DunesColors.resolve(
        context,
        DunesColors.bgSoft,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _saving ? null : () => _edit(direction, summaryText),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: stale
                  ? DunesColors.resolve(context, DunesColors.amber)
                        .withValues(alpha: 0.45)
                  : DunesColors.resolve(
                      context,
                      DunesColors.borderSoft,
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
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolveNullable(
                        context,
                        dirStyle.color.withValues(alpha: 0.12),
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(dirStyle.icon, size: 13, color: dirStyle.color),
                        const SizedBox(width: 4),
                        Text(
                          direction,
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: dirStyle.color,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolveNullable(
                        context,
                        status.color.withValues(alpha: 0.12),
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(status.icon, size: 13, color: status.color),
                        const SizedBox(width: 4),
                        Text(
                          status.label,
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: status.color,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.edit_outlined,
                          size: 11.5,
                          color: status.color.withValues(alpha: 0.75),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                summaryText,
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 13,
                  height: 1.55,
                  color: DunesColors.resolve(context, DunesColors.text2),
                ),
              ),
              if (note.isNotEmpty) ...[
                const SizedBox(height: 7),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      Colors.white,
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.sticky_note_2_outlined,
                        size: 13.5,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          note,
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 12,
                            height: 1.45,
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
            ],
          ),
        ),
      ),
    );
  }
}
