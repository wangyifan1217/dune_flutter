import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../meeting/meeting_direction_summary.dart';
import '../meeting/meeting_task_create_dialog.dart';
import '../meeting/native_meeting_detail_page.dart';
import '../shell/dunes_toast.dart';
import '../tasks/task_link_api.dart';
import '../tasks/task_link_models.dart';
import '../tasks/task_proposal_bind_section.dart';
import 'meeting_suggestion_snooze.dart';

/// 任务助手里的会议任务建议包：创建 / 稍后提醒 / 不相关，并可打开会议纪要。
class MeetingSuggestionImCard extends StatefulWidget {
  const MeetingSuggestionImCard({
    super.key,
    required this.session,
    required this.meetingId,
    required this.meetingTitle,
    this.snapshot = const [],
    this.onOpenMeeting,
  });

  final AuthSession session;
  final int meetingId;
  final String meetingTitle;
  final List<MeetingTaskSuggestion> snapshot;
  final Future<void> Function()? onOpenMeeting;

  @override
  State<MeetingSuggestionImCard> createState() =>
      _MeetingSuggestionImCardState();
}

class _MeetingSuggestionImCardState extends State<MeetingSuggestionImCard> {
  late final TaskLinkApi _api = TaskLinkApi(widget.session);
  List<MeetingTaskSuggestion> _items = const [];
  final Map<int, DateTime> _snoozedUntil = {};
  bool _busy = false;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _items = widget.snapshot;
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    try {
      final data = await _api.fetchMeetingSuggestions(widget.meetingId);
      if (!mounted) return;
      setState(() => _items = data.suggestions);
    } catch (_) {}
  }

  Future<void> _openMinutes() async {
    if (widget.onOpenMeeting != null) {
      await widget.onOpenMeeting!();
    } else {
      await showNativeMeetingDetail(
        context: context,
        session: widget.session,
        meetingId: widget.meetingId,
      );
    }
    if (mounted) unawaited(_refresh());
  }

  Future<void> _accept(MeetingTaskSuggestion s) async {
    final draft = await showMeetingTaskCreateDialog(
      context,
      session: widget.session,
      title: s.suggestedTitle,
      description: s.suggestedDescription,
      acceptanceCriteria: s.decisionExcerpt,
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final task = await _api.acceptSuggestion(
        widget.meetingId,
        s.id,
        title: draft.title,
        description: draft.description,
        acceptanceCriteria: draft.acceptanceCriteria,
        ownerUserId: draft.ownerUserId,
        priority: draft.priority,
        startAt: draft.startAt,
        dueAt: draft.dueAt,
        parentTaskId: draft.parentTaskId,
      );
      if (task.id > 0 && draft.proposalId != null && draft.proposalId! > 0) {
        try {
          await bindTaskProposal(
            widget.session,
            task.id,
            draft.proposalId,
            proposalKind: draft.proposalKind,
          );
        } catch (_) {}
      }
      if (!mounted) return;
      showDunesCenterToast(context, '已创建「${task.title}」');
      await _refresh();
    } catch (e) {
      if (mounted) {
        showDunesCenterToast(context, friendlyErrorText(e, fallback: '创建失败'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dismiss(MeetingTaskSuggestion s) async {
    setState(() => _busy = true);
    try {
      await _api.dismissSuggestion(widget.meetingId, s.id);
      if (!mounted) return;
      showDunesCenterToast(context, '已标记不相关');
      await _refresh();
    } catch (e) {
      if (mounted) {
        showDunesCenterToast(context, friendlyErrorText(e, fallback: '操作失败'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _acceptAll() async {
    final draft = await showMeetingTaskCreateDialog(
      context,
      session: widget.session,
      title: '全部创建任务',
      batchCount: _items.length,
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      for (final s in List<MeetingTaskSuggestion>.from(_items)) {
        final task = await _api.acceptSuggestion(
          widget.meetingId,
          s.id,
          ownerUserId: draft.ownerUserId,
          priority: draft.priority,
          startAt: draft.startAt,
          dueAt: draft.dueAt,
          parentTaskId: draft.parentTaskId,
        );
        if (task.id > 0 && draft.proposalId != null && draft.proposalId! > 0) {
          try {
            await bindTaskProposal(
              widget.session,
              task.id,
              draft.proposalId,
              proposalKind: draft.proposalKind,
            );
          } catch (_) {}
        }
      }
      if (!mounted) return;
      showDunesCenterToast(context, '已全部创建');
      await _refresh();
    } catch (e) {
      if (mounted) {
        showDunesCenterToast(context, friendlyErrorText(e, fallback: '全部创建失败'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<(String, DateTime)?> _pickSnooze() {
    return showModalBottomSheet<(String, DateTime)>(
      context: context,
      backgroundColor: DunesColors.resolve(
        context,
        DunesColors.bgApp,
        role: DunesColorRole.surface,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        final accent = DunesColors.resolve(ctx, DunesColors.brandPurple);
        final border = DunesColors.resolve(
          ctx,
          DunesColors.borderSoft,
          role: DunesColorRole.border,
        );
        const presetIcons = <String, IconData>{
          '2h': Icons.schedule_rounded,
          'tomorrow9': Icons.wb_sunny_outlined,
          '3d9': Icons.calendar_today_outlined,
        };
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Icon(Icons.notifications_paused_outlined,
                        size: 19, color: accent),
                    const SizedBox(width: 8),
                    const Text(
                      '延迟通知',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '到点后任务助手会再提醒一次，建议仍保留在待处理列表。',
                  style: DunesTypography.sans(
                    context: ctx,
                    fontSize: 12,
                    color: DunesColors.resolve(ctx, DunesColors.text3),
                  ),
                ),
                const SizedBox(height: 12),
                for (final preset in const ['2h', 'tomorrow9', '3d9']) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: DunesColors.resolve(
                        ctx,
                        Colors.white,
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(11),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: () {
                          Navigator.pop(ctx, (
                            preset,
                            meetingSuggestionRemindAt(preset),
                          ));
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: border),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                presetIcons[preset] ?? Icons.schedule_rounded,
                                size: 17,
                                color: accent,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  meetingSnoozePresetLabel(preset),
                                  style: DunesTypography.sans(
                                    context: ctx,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: DunesColors.resolve(
                                      ctx,
                                      DunesColors.text,
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                formatMeetingSnoozeAt(
                                  meetingSuggestionRemindAt(preset),
                                ),
                                style: DunesTypography.mono(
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
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: DateTime.now().add(const Duration(days: 1)),
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 30)),
                    );
                    if (picked == null || !ctx.mounted) return;
                    Navigator.pop(ctx, (
                      'custom',
                      DateTime(picked.year, picked.month, picked.day, 9),
                    ));
                  },
                  icon: const Icon(Icons.date_range_rounded, size: 16),
                  label: const Text('自定义日期（当天 9:00）'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _snoozeOne(MeetingTaskSuggestion s) async {
    final picked = await _pickSnooze();
    if (picked == null || !mounted) return;
    await _snoozeItems([s], picked.$1, picked.$2);
  }

  Future<void> _snoozeAll() async {
    if (_items.isEmpty) return;
    final picked = await _pickSnooze();
    if (picked == null || !mounted) return;
    await _snoozeItems(_items, picked.$1, picked.$2);
  }

  Future<void> _snoozeItems(
    List<MeetingTaskSuggestion> items,
    String preset,
    DateTime remindAt,
  ) async {
    setState(() => _busy = true);
    try {
      for (final s in List<MeetingTaskSuggestion>.from(items)) {
        await _api.snoozeSuggestion(
          widget.meetingId,
          s.id,
          remindAt: remindAt,
          preset: preset,
        );
        _snoozedUntil[s.id] = remindAt;
      }
      if (!mounted) return;
      showDunesCenterToast(
        context,
        '将在 ${formatMeetingSnoozeAt(remindAt)} 再提醒',
      );
      setState(() {
        final ids = items.map((e) => e.id).toSet();
        _items = _items.where((e) => !ids.contains(e.id)).toList();
      });
      await _refresh();
    } catch (e) {
      if (mounted) {
        showDunesCenterToast(context, friendlyErrorText(e, fallback: '延迟通知失败'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vis = _expanded ? _items : _items.take(3).toList(growable: false);
    final extra = _items.length - vis.length;
    final green = DunesColors.resolve(context, DunesColors.green);
    final body = <Widget>[
      _headerRow(),
      const SizedBox(height: 8),
      _meetingLink(),
      if (_items.isNotEmpty) ...[
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: DunesColors.resolveNullable(
              context,
              DunesColors.brandPurple.withValues(alpha: 0.07),
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 14,
                  color: DunesColors.resolve(
                    context,
                    DunesColors.brandPurpleDeep,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '创建任务必要性：转为任务后可绑定提案、追踪进展，并自动汇入双树周报/月报/季报，避免会议结论遗漏落地。',
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 11.5,
                    height: 1.38,
                    color: DunesColors.resolve(context, DunesColors.text2),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 10),
      if (_items.isEmpty)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: DunesColors.resolveNullable(
              context,
              green.withValues(alpha: 0.09),
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(Icons.check_circle_rounded, size: 15, color: green),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '本场会议待办已全部处理',
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: green,
                  ),
                ),
              ),
            ],
          ),
        )
      else ...[
        for (final s in vis) _itemCard(s),
        if (extra > 0)
          Center(
            child: TextButton(
              onPressed: () => setState(() => _expanded = true),
              style: TextButton.styleFrom(
                foregroundColor: DunesColors.resolve(
                  context,
                  DunesColors.brandPurpleDeep,
                ),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text('还有 $extra 条，查看全部'),
            ),
          )
        else if (_expanded && _items.length > 3)
          Center(
            child: TextButton(
              onPressed: () => setState(() => _expanded = false),
              style: TextButton.styleFrom(
                foregroundColor: DunesColors.resolve(
                  context,
                  DunesColors.text2,
                ),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: const Text('收起'),
            ),
          ),
      ],
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Container(
        width: 344,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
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
              DunesColors.borderSoft,
              role: DunesColorRole.border,
            ),
          ),
        ),
        // 展开后不要内嵌 ListView：内外层抢滚动会让任务助手上滑卡住并闪。
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: body,
        ),
      ),
    );
  }

  Widget _headerRow() {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentSoft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final green = DunesColors.resolve(context, DunesColors.green);
    return Row(
      children: [
        Icon(Icons.task_alt_outlined, size: 16, color: accent),
        const SizedBox(width: 6),
        Text(
          '任务建议',
          style: DunesTypography.sans(
            context: context,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: DunesColors.resolve(context, DunesColors.text),
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
          decoration: BoxDecoration(
            color: _items.isEmpty
                ? DunesColors.resolveNullable(
                    context,
                    green.withValues(alpha: 0.12),
                    role: DunesColorRole.surface,
                  )
                : accentSoft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            _items.isEmpty ? '已处理' : '待处理 ${_items.length}',
            style: DunesTypography.sans(
              context: context,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: _items.isEmpty ? green : accent,
            ),
          ),
        ),
        const Spacer(),
        if (_items.isNotEmpty)
          TextButton(
            onPressed: _busy ? null : _snoozeAll,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 26),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: DunesColors.resolve(context, DunesColors.text2),
            ),
            child: const Text('稍后提醒', style: TextStyle(fontSize: 11.5)),
          ),
        if (_items.length > 1)
          TextButton(
            onPressed: _busy ? null : _acceptAll,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 26),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: accent,
            ),
            child: const Text(
              '全部创建',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }

  Widget _meetingLink() {
    final accent = DunesColors.resolve(context, DunesColors.brandPurpleDeep);
    return Material(
      color: DunesColors.resolve(
        context,
        DunesColors.bgSoft,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: _busy ? null : () => unawaited(_openMinutes()),
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Icon(
                Icons.event_note_outlined,
                size: 14.5,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.meetingTitle.isEmpty ? '未命名会议' : widget.meetingTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: DunesColors.resolve(context, DunesColors.text2),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '会议纪要',
                style: DunesTypography.sans(
                  context: context,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 16, color: accent),
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemCard(MeetingTaskSuggestion s) {
    final snoozed = _snoozedUntil[s.id];
    final dir = s.effectiveDirection;
    final dirStyle = meetingDirectionStyle(context, dir);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 3, color: dirStyle.color.withValues(alpha: 0.78)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              s.suggestedTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: DunesColors.resolveNullable(
                                context,
                                dirStyle.color.withValues(alpha: 0.12),
                                role: DunesColorRole.surface,
                              ),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              dir,
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: dirStyle.color,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (s.decisionExcerpt.trim().isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: DunesColors.resolve(
                              context,
                              Colors.white,
                              role: DunesColorRole.surface,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '来源：${s.decisionExcerpt}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 11,
                              height: 1.4,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      if (snoozed != null)
                        Row(
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 13,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.amber,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '将在 ${formatMeetingSnoozeAt(snoozed)} 再提醒',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 11.5,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text2,
                                ),
                              ),
                            ),
                          ],
                        )
                      else
                        Row(
                          children: [
                            _suggestionPill(
                              '创建',
                              _busy ? null : () => _accept(s),
                              primary: true,
                            ),
                            _suggestionPill(
                              '稍后',
                              _busy ? null : () => _snoozeOne(s),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: _busy ? null : () => _dismiss(s),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 26),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                                foregroundColor: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                              child: const Text(
                                '不相关',
                                style: TextStyle(fontSize: 11.5),
                              ),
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

  Widget _suggestionPill(
    String label,
    VoidCallback? onPressed, {
    bool primary = false,
  }) {
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: SizedBox(
        height: 27,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 27),
            padding: const EdgeInsets.symmetric(horizontal: 11),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            foregroundColor: primary
                ? Colors.white
                : DunesColors.resolve(context, DunesColors.text2),
            backgroundColor: primary
                ? accent
                : DunesColors.resolve(
                    context,
                    Colors.white,
                    role: DunesColorRole.surface,
                  ),
            side: primary
                ? null
                : BorderSide(
                    color: DunesColors.resolve(
                      context,
                      DunesColors.borderSoft,
                      role: DunesColorRole.border,
                    ),
                  ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
