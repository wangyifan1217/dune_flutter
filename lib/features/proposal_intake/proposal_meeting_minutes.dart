import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/platform/desktop_features.dart';
import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../meeting/native_meeting_detail_page.dart';
import '../meeting/native_meeting_models.dart';
import '../meeting/native_meeting_service.dart';
import '../tasks/native_task_detail_page.dart';
import '../tasks/task_link_api.dart';
import '../tasks/task_link_models.dart';

const kProposalMeetingMinutesKey = 'meetingMinutes';

class ProposalMeetingMinute {
  const ProposalMeetingMinute({
    required this.meetingId,
    required this.title,
    this.meetingDate = '',
    this.organizer = '',
  });

  final int meetingId;
  final String title;
  final String meetingDate;
  final String organizer;

  String get label => title.trim().isEmpty ? '会议纪要 $meetingId' : title.trim();

  factory ProposalMeetingMinute.fromJson(Map<String, dynamic> json) {
    final raw = json['meetingId'] ?? json['id'];
    final id = raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
    return ProposalMeetingMinute(
      meetingId: id,
      title: '${json['title'] ?? ''}'.trim(),
      meetingDate: '${json['meetingDate'] ?? ''}'.trim(),
      organizer: '${json['organizer'] ?? ''}'.trim(),
    );
  }

  factory ProposalMeetingMinute.fromSummary(NativeMeetingSummary meeting) {
    return ProposalMeetingMinute(
      meetingId: meeting.meetingId,
      title: meeting.title.trim(),
      meetingDate: meeting.displayTime,
      organizer: meeting.organizerLabel,
    );
  }

  Map<String, dynamic> toJson() => {
    'meetingId': meetingId,
    'title': title,
    if (meetingDate.isNotEmpty) 'meetingDate': meetingDate,
    if (organizer.isNotEmpty) 'organizer': organizer,
  };
}

List<ProposalMeetingMinute> proposalMeetingMinutesOf(
  Map<String, dynamic> form,
) {
  final raw = form[kProposalMeetingMinutesKey];
  if (raw is! List) return const [];
  final out = <ProposalMeetingMinute>[];
  final seen = <int>{};
  for (final item in raw) {
    if (item is! Map) continue;
    final minute = ProposalMeetingMinute.fromJson(
      Map<String, dynamic>.from(item),
    );
    if (minute.meetingId <= 0 || !seen.add(minute.meetingId)) continue;
    out.add(minute);
  }
  return out;
}

List<Map<String, dynamic>> proposalMeetingMinutesToJson(
  List<ProposalMeetingMinute> minutes,
) {
  return [for (final item in minutes) item.toJson()];
}

/// 销售提案「项目概况」里的会议纪要及关联会议跟进任务。
class ProposalMeetingMinutesBind extends StatefulWidget {
  const ProposalMeetingMinutesBind({
    super.key,
    required this.session,
    this.proposalId = 0,
    this.proposalKind = 'sales',
    required this.minutes,
    required this.canEdit,
    required this.onChanged,
  });

  final AuthSession session;
  final int proposalId;
  final String proposalKind;
  final List<ProposalMeetingMinute> minutes;
  final bool canEdit;
  final ValueChanged<List<ProposalMeetingMinute>> onChanged;

  @override
  State<ProposalMeetingMinutesBind> createState() =>
      _ProposalMeetingMinutesBindState();
}

class _ProposalMeetingMinutesBindState
    extends State<ProposalMeetingMinutesBind> {
  late final TaskLinkApi _taskLinkApi = TaskLinkApi(widget.session);
  List<MeetingSyncedTask> _linkedTasks = const [];
  String _loadedKey = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadTasks());
  }

  @override
  void didUpdateWidget(covariant ProposalMeetingMinutesBind oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextKey = _idsKey(widget.minutes);
    if (nextKey != _loadedKey) {
      unawaited(_loadTasks());
    }
  }

  String _idsKey(List<ProposalMeetingMinute> list) =>
      'p${widget.proposalKind}:${widget.proposalId}:${list.map((m) => m.meetingId).where((id) => id > 0).join(',')}';

  Future<List<MeetingSyncedTask>> _fetchDirectProposalTasks() async {
    if (widget.proposalId <= 0) return const [];
    final base = widget.session.apiBase.replaceAll(RegExp(r'/+$'), '');
    final resp = await http.get(
      Uri.parse(
        '$base/qianji/proposals/${widget.proposalId}/linked-tasks',
      ).replace(queryParameters: {'kind': widget.proposalKind}),
      headers: {'Authorization': 'Bearer ${widget.session.token}'},
    );
    if (resp.statusCode >= 400) return const [];
    final body = jsonDecode(utf8.decode(resp.bodyBytes));
    final items = body is Map && body['data'] is Map
        ? (body['data']['items'] as List? ?? const [])
        : const [];
    return items
        .whereType<Map>()
        .map((e) => MeetingSyncedTask.fromJson(Map<String, dynamic>.from(e)))
        .where((t) => t.taskId > 0)
        .toList(growable: false);
  }

  Future<void> _loadTasks({bool force = false}) async {
    final ids = widget.minutes
        .map((m) => m.meetingId)
        .where((id) => id > 0)
        .toList(growable: false);
    final key = _idsKey(widget.minutes);
    if (!force && key == _loadedKey) return;
    _loadedKey = key;
    if (ids.isEmpty && widget.proposalId <= 0) {
      if (mounted && _linkedTasks.isNotEmpty) {
        setState(() => _linkedTasks = const []);
      }
      return;
    }
    try {
      final results = await Future.wait([
        ids.isEmpty
            ? Future.value(const <MeetingSyncedTask>[])
            : _taskLinkApi.fetchLinkedTasksForMeetings(ids),
        _fetchDirectProposalTasks(),
      ]);
      if (!mounted || _idsKey(widget.minutes) != key) return;
      final seen = <int>{};
      final merged = <MeetingSyncedTask>[];
      for (final list in results) {
        for (final t in list) {
          if (t.taskId > 0 && seen.add(t.taskId)) {
            merged.add(t);
          }
        }
      }
      setState(() => _linkedTasks = merged);
    } catch (_) {}
  }

  Future<void> _open(BuildContext context, ProposalMeetingMinute minute) async {
    await showNativeMeetingDetail(
      context: context,
      session: widget.session,
      meetingId: minute.meetingId,
      asDialog: true,
    );
    if (mounted) unawaited(_loadTasks(force: true));
  }

  Future<void> _openTask(BuildContext context, MeetingSyncedTask task) async {
    if (isDesktopCommOnly) {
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
                maxWidth: 840,
                maxHeight: size.height * 0.90,
                minWidth: 520,
                minHeight: 420,
              ),
              child: Material(
                color: DunesColors.resolve(
                  ctx,
                  DunesColors.bgApp,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: NativeTaskDetailView(
                  session: widget.session,
                  taskId: task.taskId,
                  backLabel: '提案',
                  onBack: () => Navigator.of(ctx).maybePop(),
                ),
              ),
            ),
          );
        },
      );
    } else {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (ctx) => Scaffold(
            body: SafeArea(
              child: NativeTaskDetailView(
                session: widget.session,
                taskId: task.taskId,
                backLabel: '提案',
                onBack: () => Navigator.of(ctx).pop(),
              ),
            ),
          ),
        ),
      );
    }
    if (mounted) unawaited(_loadTasks(force: true));
  }

  Future<void> _pick(BuildContext context) async {
    final next = await showDialog<List<ProposalMeetingMinute>>(
      context: context,
      builder: (ctx) => _ProposalMeetingPicker(
        session: widget.session,
        selected: widget.minutes,
      ),
    );
    if (next == null) return;
    widget.onChanged(next);
  }

  String _taskStatusLabel(MeetingSyncedTask t) {
    if (t.progressPct >= 100 || t.taskStatus == 'done') return '已完成';
    return switch (t.taskStatus) {
      'in_progress' => '进行中',
      'pending' || 'todo' => '待开始',
      'blocked' => '已阻塞',
      'cancelled' => '已取消',
      _ => t.progressPct > 0 ? '进行中' : '待跟进',
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = DunesColors.resolve(context, DunesColors.text);
    final muted = DunesColors.resolve(context, DunesColors.text3);
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final green = DunesColors.resolve(context, DunesColors.green);
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '会议纪要',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: text,
                ),
              ),
              const Spacer(),
              if (widget.canEdit)
                TextButton.icon(
                  onPressed: () => _pick(context),
                  icon: const Icon(Icons.add_link, size: 16),
                  label: Text(widget.minutes.isEmpty ? '绑定会议纪要' : '调整绑定'),
                ),
            ],
          ),
          if (widget.minutes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                widget.canEdit ? '可绑定你主持的会议纪要，点开查看明细' : '未绑定',
                style: TextStyle(fontSize: 12.5, color: muted),
              ),
            )
          else
            for (final minute in widget.minutes)
              _MinuteRow(
                minute: minute,
                canEdit: widget.canEdit,
                onOpen: () => _open(context, minute),
                onRemove: () => widget.onChanged([
                  for (final item in widget.minutes)
                    if (item.meetingId != minute.meetingId) item,
                ]),
              ),
          if (_linkedTasks.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  DunesColors.bgSoft,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.task_alt_outlined, size: 15, color: accent),
                      const SizedBox(width: 6),
                      Text(
                        '关联会议跟进任务 (${_linkedTasks.length})',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: text,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '点击查看 / 更新进度',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 11,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final t in _linkedTasks)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => unawaited(_openTask(context, t)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              t.progressPct >= 100 || t.taskStatus == 'done'
                                  ? Icons.check_circle_rounded
                                  : Icons.timelapse_rounded,
                              size: 15,
                              color:
                                  t.progressPct >= 100 || t.taskStatus == 'done'
                                  ? green
                                  : accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                t.taskTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DunesTypography.sans(
                                  context: context,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: text,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _taskStatusLabel(t),
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 11,
                                color: muted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 44,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: (t.progressPct.clamp(0, 100)) / 100,
                                  minHeight: 4,
                                  backgroundColor: border,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    t.progressPct >= 100 ||
                                            t.taskStatus == 'done'
                                        ? green
                                        : accent,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${t.progressPct}%',
                              style: DunesTypography.mono(
                                context: context,
                                fontSize: 11,
                                color: muted,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: muted,
                            ),
                          ],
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
}

class _MinuteRow extends StatelessWidget {
  const _MinuteRow({
    required this.minute,
    required this.canEdit,
    required this.onOpen,
    required this.onRemove,
  });

  final ProposalMeetingMinute minute;
  final bool canEdit;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (minute.meetingDate.isNotEmpty) minute.meetingDate,
      if (minute.organizer.isNotEmpty) minute.organizer,
    ].join(' · ');
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              Icons.event_note_outlined,
              size: 18,
              color: DunesColors.resolve(context, const Color(0xFF3D6FD8)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    minute.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: DunesColors.resolve(context, DunesColors.text),
                    ),
                  ),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                ],
              ),
            ),
            if (canEdit)
              IconButton(
                tooltip: '解除绑定',
                visualDensity: VisualDensity.compact,
                onPressed: onRemove,
                icon: Icon(
                  Icons.close,
                  size: 16,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              )
            else
              Icon(
                Icons.chevron_right,
                size: 18,
                color: DunesColors.resolve(context, DunesColors.text3),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProposalMeetingPicker extends StatefulWidget {
  const _ProposalMeetingPicker({required this.session, required this.selected});

  final AuthSession session;
  final List<ProposalMeetingMinute> selected;

  @override
  State<_ProposalMeetingPicker> createState() => _ProposalMeetingPickerState();
}

class _ProposalMeetingPickerState extends State<_ProposalMeetingPicker> {
  late final NativeMeetingService _service = NativeMeetingService(
    session: widget.session,
  );
  late List<ProposalMeetingMinute> _selected = [...widget.selected];
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  List<NativeMeetingSummary> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _service.fetchListPage(
        page: 0,
        size: 40,
        keyword: _query.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(error, fallback: '会议纪要加载失败');
        _loading = false;
      });
    }
  }

  void _onQuery(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  bool _picked(int meetingId) =>
      _selected.any((item) => item.meetingId == meetingId);

  void _toggle(NativeMeetingSummary meeting) {
    setState(() {
      if (_picked(meeting.meetingId)) {
        _selected = [
          for (final item in _selected)
            if (item.meetingId != meeting.meetingId) item,
        ];
      } else {
        _selected = [..._selected, ProposalMeetingMinute.fromSummary(meeting)];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: size.height * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '绑定会议纪要',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              Text(
                '选择你主持的会议纪要，可多选',
                style: TextStyle(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _query,
                onChanged: _onQuery,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: '搜索会议名称',
                  prefixIcon: Icon(Icons.search, size: 18),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(child: _body()),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _selected),
                    child: Text('确定（${_selected.length}）'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(child: Text('没有可绑定的会议纪要'));
    }
    return ListView.builder(
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final meeting = _items[index];
        final picked = _picked(meeting.meetingId);
        final summary = (meeting.summary ?? '').trim();
        return CheckboxListTile(
          value: picked,
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          onChanged: (_) => _toggle(meeting),
          title: Text(
            meeting.title.trim().isEmpty
                ? '会议 ${meeting.meetingId}'
                : meeting.title.trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [
              if (meeting.displayTime.isNotEmpty) meeting.displayTime,
              if (summary.isNotEmpty) summary,
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        );
      },
    );
  }
}
