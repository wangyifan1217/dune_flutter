import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../proposal_intake/proposal_intake_models.dart';
import '../proposal_intake/proposal_intake_service.dart';
import '../proposal_intake/proposal_meeting_minutes.dart';
import '../shell/dunes_toast.dart';
import '../tasks/task_link_api.dart';
import 'native_meeting_models.dart';

/// 打开「关联已有提案」弹窗（支持搜索、AI 推荐与一键关联），关联成功返回 true。
Future<bool> showMeetingProposalPicker(
  BuildContext context, {
  required AuthSession session,
  required NativeMeetingDetail meeting,
}) async {
  final linked = await showDialog<bool>(
    context: context,
    builder: (_) => _ProposalPicker(session: session, meeting: meeting),
  );
  return linked == true;
}

/// Reuses the proposal's existing versioned meeting-minutes binding.
class MeetingProposalLink extends StatelessWidget {
  const MeetingProposalLink({
    super.key,
    required this.session,
    required this.meeting,
  });

  final AuthSession session;
  final NativeMeetingDetail meeting;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton.icon(
      onPressed: () => showMeetingProposalPicker(
        context,
        session: session,
        meeting: meeting,
      ),
      icon: const Icon(Icons.description_outlined, size: 16),
      label: const Text('关联已有提案'),
    ),
  );
}

class _ProposalPicker extends StatefulWidget {
  const _ProposalPicker({required this.session, required this.meeting});

  final AuthSession session;
  final NativeMeetingDetail meeting;

  @override
  State<_ProposalPicker> createState() => _ProposalPickerState();
}

class _ProposalPickerState extends State<_ProposalPicker> {
  late final ProposalIntakeService _service = ProposalIntakeService(
    session: widget.session,
  );
  final _search = TextEditingController();
  Timer? _debounce;
  List<ProposalIntakeRow> _items = [];
  int _page = 0, _total = 0, _request = 0;
  bool _loading = false, _saving = false;
  String? _error;
  Map<int, String>? _reasons;
  int _candidateTotal = 0;
  static const _size = 20;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _load();
    });
  }

  Future<void> _load({int page = 0}) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _reasons = null;
    });
    try {
      final result = await _service.fetchList(
        page: page,
        pageSize: _size,
        keyword: _search.text.trim(),
      );
      if (!mounted || request != _request) return;
      setState(() {
        _items = result.items;
        _total = result.total;
        _page = page;
      });
    } catch (e) {
      if (mounted && request == _request) {
        setState(() => _error = friendlyErrorText(e, fallback: '加载提案列表失败'));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _recommend() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _reasons = null;
    });
    try {
      final candidates = await _service.fetchList(
        pageSize: 100,
        keyword: _search.text.trim(),
      );
      final suggestions = await TaskLinkApi(widget.session)
          .recommendMeetingProposals(widget.meeting.meetingId, [
            for (final item in candidates.items)
              {'id': item.id, 'title': item.title, 'code': item.code},
          ]);
      if (!mounted || request != _request) return;
      final reasons = <int, String>{};
      for (final suggestion in suggestions) {
        final id = (suggestion['id'] as num?)?.toInt();
        if (id != null) reasons[id] = '${suggestion['reason'] ?? ''}'.trim();
      }
      setState(() {
        _reasons = reasons;
        _candidateTotal = candidates.total;
        _items = candidates.items
            .where((item) => reasons.containsKey(item.id))
            .toList();
      });
    } catch (e) {
      if (mounted && request == _request) {
        setState(() => _error = friendlyErrorText(e, fallback: 'AI 推荐失败'));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _link(ProposalIntakeRow item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('确认关联提案'),
        content: Text('将本次会议纪要关联到「${item.title}」？关联后可在提案详情中查看本次纪要。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: DunesColors.resolve(
                ctx,
                DunesColors.brandPurple,
                role: DunesColorRole.surface,
              ),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认关联'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final fresh = await _service.fetchDetail(item.id);
      final minutes = proposalMeetingMinutesOf(fresh.form);
      if (!minutes.any((m) => m.meetingId == widget.meeting.meetingId)) {
        await _service.saveMeetingMinutes(
          item.id,
          fresh.version,
          proposalMeetingMinutesToJson([
            ...minutes,
            ProposalMeetingMinute(
              meetingId: widget.meeting.meetingId,
              title: widget.meeting.title,
              meetingDate: widget.meeting.displayTime,
            ),
          ]),
        );
      }
      if (!mounted) return;
      Navigator.pop(context, true);
      showDunesToast(context, '已关联提案「${item.title}」');
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyErrorText(e, fallback: '关联失败'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    final isAiMode = _reasons != null;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 620,
          maxHeight: (MediaQuery.sizeOf(context).height * 0.78).clamp(
            340.0,
            640.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.description_outlined, size: 20, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '关联已有提案',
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
                          '将本次会议纪要挂载到存量提案，方便在提案中回溯会议结论',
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
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        controller: _search,
                        onChanged: _onSearchChanged,
                        onSubmitted: (_) => _load(),
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 13,
                          color: DunesColors.resolve(context, DunesColors.text),
                        ),
                        decoration: InputDecoration(
                          hintText: '搜索提案名称或编号…',
                          hintStyle: DunesTypography.sans(
                            context: context,
                            fontSize: 12.5,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                  ),
                                  onPressed: () {
                                    _search.clear();
                                    _onSearchChanged('');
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
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _modePill(
                    label: '全部提案',
                    selected: !isAiMode,
                    onTap: _loading ? null : () => _load(),
                  ),
                  const SizedBox(width: 6),
                  _modePill(
                    label: 'AI 推荐',
                    icon: Icons.auto_awesome_rounded,
                    selected: isAiMode,
                    onTap: _loading ? null : _recommend,
                  ),
                ],
              ),
              if (isAiMode) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: accentSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 14, color: accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '已基于当前筛选范围前 100 条提案（共 $_candidateTotal 条）匹配相关提案，请核对后关联',
                          style: DunesTypography.sans(
                            context: context,
                            fontSize: 11.5,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: DunesTypography.sans(
                    context: context,
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.coral),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: _loading
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: accent,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              isAiMode ? 'AI 正在匹配相关提案…' : '加载中…',
                              style: DunesTypography.sans(
                                context: context,
                                fontSize: 12.5,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : _items.isEmpty
                    ? Center(
                        child: Text(
                          isAiMode ? '未找到明确相关提案，可切换「全部提案」手动搜索' : '没有找到可查看的提案',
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
                        itemCount: _items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final reason = (_reasons?[item.id] ?? '').trim();
                          return Container(
                            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                            decoration: BoxDecoration(
                              color: DunesColors.resolve(
                                context,
                                Colors.white,
                                role: DunesColorRole.surface,
                              ),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: reason.isNotEmpty
                                    ? accent.withValues(alpha: 0.30)
                                    : border,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title.isEmpty
                                            ? '未命名提案'
                                            : item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: DunesTypography.sans(
                                          context: context,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: DunesColors.resolve(
                                            context,
                                            DunesColors.text,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        item.code,
                                        style: DunesTypography.mono(
                                          context: context,
                                          fontSize: 11,
                                          color: DunesColors.resolve(
                                            context,
                                            DunesColors.text3,
                                          ),
                                        ),
                                      ),
                                      if (reason.isNotEmpty) ...[
                                        const SizedBox(height: 5),
                                        Text(
                                          '推荐理由：$reason',
                                          style: DunesTypography.sans(
                                            context: context,
                                            fontSize: 11.5,
                                            height: 1.4,
                                            color: accent,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FilledButton.tonal(
                                  onPressed: _saving ? null : () => _link(item),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: accentSoft,
                                    foregroundColor: accent,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text('关联'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              if (!isAiMode && _total > 0) ...[
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      '共 $_total 条',
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _loading || _page <= 0
                          ? null
                          : () => _load(page: _page - 1),
                      icon: const Icon(Icons.chevron_left_rounded, size: 20),
                    ),
                    Text(
                      '第 ${_page + 1} 页',
                      style: DunesTypography.sans(
                        context: context,
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _loading || (_page + 1) * _size >= _total
                          ? null
                          : () => _load(page: _page + 1),
                      icon: const Icon(Icons.chevron_right_rounded, size: 20),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _modePill({
    required String label,
    IconData? icon,
    required bool selected,
    required VoidCallback? onTap,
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
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: selected
              ? accentSoft
              : DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.45) : border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: selected
                    ? accent
                    : DunesColors.resolve(context, DunesColors.text2),
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: DunesTypography.sans(
                context: context,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? accent
                    : DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
