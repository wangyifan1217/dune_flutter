import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../funding_proposal/funding_proposal_models.dart';
import '../funding_proposal/funding_proposal_overlay.dart';
import '../funding_proposal/funding_proposal_service.dart';
import '../proposal_intake/proposal_intake_change_page.dart';
import '../proposal_intake/proposal_intake_models.dart';
import '../proposal_intake/proposal_intake_service.dart';
import '../shell/dunes_toast.dart';

class TaskProposalChoice {
  const TaskProposalChoice({
    required this.id,
    required this.kind, // sales | purchase | funding
    required this.title,
    this.version = 1,
  });

  final int id;
  final String kind;
  final String title;
  final int version;

  String get kindLabel => switch (kind) {
    'purchase' => '采购提案',
    'funding' => '资金提案',
    _ => '销售提案',
  };
}

Future<({int? proposalId, String proposalKind})> fetchTaskProposalRef(
  AuthSession session,
  int taskId,
) async {
  final base = session.apiBase.replaceAll(RegExp(r'/+$'), '');
  final resp = await http.get(
    Uri.parse('$base/qianji/tasks/$taskId/proposal'),
    headers: {'Authorization': 'Bearer ${session.token}'},
  );
  if (resp.statusCode >= 400) return (proposalId: null, proposalKind: 'sales');
  final body = jsonDecode(utf8.decode(resp.bodyBytes));
  final data = body is Map ? body['data'] : null;
  final pid = data is Map ? (data['proposalId'] as num?)?.toInt() : null;
  final pkind = data is Map ? '${data['proposalKind'] ?? 'sales'}' : 'sales';
  return (
    proposalId: (pid != null && pid > 0) ? pid : null,
    proposalKind: pkind.isEmpty ? 'sales' : pkind,
  );
}

Future<void> bindTaskProposal(
  AuthSession session,
  int taskId,
  int? proposalId, {
  String proposalKind = 'sales',
}) async {
  final base = session.apiBase.replaceAll(RegExp(r'/+$'), '');
  final resp = await http.put(
    Uri.parse('$base/qianji/tasks/$taskId/proposal'),
    headers: {
      'Authorization': 'Bearer ${session.token}',
      'Content-Type': 'application/json',
    },
    body: jsonEncode({
      'proposalId': proposalId,
      'proposalKind': proposalKind,
    }),
  );
  if (resp.statusCode >= 400) {
    final body = jsonDecode(utf8.decode(resp.bodyBytes));
    throw Exception(body is Map ? '${body['message'] ?? '绑定提案失败'}' : '绑定提案失败');
  }
}

Future<TaskProposalChoice?> showTaskProposalPickerDialog(
  BuildContext context, {
  required AuthSession session,
}) {
  return showDialog<TaskProposalChoice>(
    context: context,
    builder: (_) => _TaskProposalPickerDialog(session: session),
  );
}

class TaskProposalBindSection extends StatefulWidget {
  const TaskProposalBindSection({
    super.key,
    required this.session,
    required this.taskId,
    required this.canEdit,
  });

  final AuthSession session;
  final int taskId;
  final bool canEdit;

  @override
  State<TaskProposalBindSection> createState() =>
      _TaskProposalBindSectionState();
}

class _TaskProposalBindSectionState extends State<TaskProposalBindSection> {
  static const _purple = Color(0xFF3B10B9);
  static const _purpleFill = Color(0xFFE7E1FB);
  static const _teal = Color(0xFF00685D);
  static const _tealFill = Color(0xFFDDF6F1);
  static const _gold = Color(0xFFDE8800);
  static const _goldFill = Color(0xFFFCF3E2);

  bool _loading = true;
  bool _saving = false;
  int? _proposalId;
  String _proposalKind = 'sales';
  String _proposalTitle = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant TaskProposalBindSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final ref = await fetchTaskProposalRef(widget.session, widget.taskId);
      String title = '';
      String kind = ref.proposalKind;
      if (ref.proposalId != null && ref.proposalId! > 0) {
        if (kind == 'funding') {
          try {
            final row = await FundingProposalService(
              session: widget.session,
            ).fetch(ref.proposalId!);
            title = row.title;
          } catch (_) {}
        } else {
          try {
            final row = await ProposalIntakeService(
              session: widget.session,
            ).fetchDetail(ref.proposalId!);
            title = row.title;
            kind = normalizeProposalIntakeKind(row.kind);
          } catch (_) {}
        }
      }
      if (!mounted) return;
      setState(() {
        _proposalId = ref.proposalId;
        _proposalKind = kind;
        _proposalTitle = title;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickAndBind() async {
    if (_saving) return;
    final picked = await showDialog<TaskProposalChoice>(
      context: context,
      builder: (_) => _TaskProposalPickerDialog(session: widget.session),
    );
    if (picked == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await bindTaskProposal(
        widget.session,
        widget.taskId,
        picked.id,
        proposalKind: picked.kind,
      );
      if (!mounted) return;
      setState(() {
        _proposalId = picked.id;
        _proposalKind = picked.kind;
        _proposalTitle = picked.title;
      });
      showDunesToast(context, '已绑定${picked.kindLabel}「${picked.title}」');
    } catch (e) {
      if (mounted) showDunesToast(context, friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _unbind() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await bindTaskProposal(widget.session, widget.taskId, null);
      if (!mounted) return;
      setState(() {
        _proposalId = null;
        _proposalKind = 'sales';
        _proposalTitle = '';
      });
      showDunesToast(context, '已解除提案绑定');
    } catch (e) {
      if (mounted) showDunesToast(context, friendlyErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  (String, Color, Color) _kindStyle(String kind) => switch (kind) {
    'purchase' => ('采购提案', _teal, _tealFill),
    'funding' => ('资金提案', _gold, _goldFill),
    _ => ('销售提案', _purple, _purpleFill),
  };

  @override
  Widget build(BuildContext context) {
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
    final (kLabel, kInk, kFill) = _kindStyle(_proposalKind);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 460;
          final headerRow = Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    _proposalId == null ? _purpleFill : kFill,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.description_outlined,
                  size: 16,
                  color: _proposalId == null ? _purple : kInk,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _loading
                    ? Text(
                        '正在读取关联提案…',
                        style: DunesTypography.sans(
                          context: context,
                          fontSize: 12,
                          color: DunesColors.resolve(context, DunesColors.text3),
                        ),
                      )
                    : _proposalId == null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '关联提案（销售 / 采购 / 资金）',
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '暂未绑定提案（绑定后可在对应提案详情中直接跟踪此任务进度）',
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
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: DunesColors.resolve(
                                    context,
                                    kFill,
                                    role: DunesColorRole.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  kLabel,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: kInk,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '#$_proposalId',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: kInk,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _proposalTitle.isNotEmpty
                                ? _proposalTitle
                                : '$kLabel #$_proposalId',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DunesTypography.sans(
                              context: context,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
              ),
              if (!isNarrow) ...[
                if (!_loading && _proposalId != null)
                  TextButton(
                    onPressed: () {
                      if (_proposalKind == 'funding') {
                        unawaited(
                          showFundingProposalOverlay(
                            context: context,
                            session: widget.session,
                            proposalId: _proposalId!,
                          ),
                        );
                      } else {
                        unawaited(
                          showProposalIntakeChange(
                            context: context,
                            session: widget.session,
                            proposalId: _proposalId!,
                          ),
                        );
                      }
                    },
                    child: Text(_proposalKind == 'funding' ? '查看提案' : '提案变更'),
                  ),
                if (!_loading && widget.canEdit) ...[
                  if (_proposalId != null)
                    IconButton(
                      tooltip: '解除绑定',
                      onPressed: _saving ? null : _unbind,
                      icon: const Icon(Icons.link_off_rounded, size: 17),
                    ),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickAndBind,
                    icon: const Icon(Icons.add_link_rounded, size: 15),
                    label: Text(_proposalId == null ? '绑定提案' : '更换'),
                  ),
                ],
              ],
            ],
          );
          if (!isNarrow) return headerRow;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              headerRow,
              if (!_loading && (_proposalId != null || widget.canEdit)) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_proposalId != null)
                      TextButton(
                        onPressed: () {
                          if (_proposalKind == 'funding') {
                            unawaited(
                              showFundingProposalOverlay(
                                context: context,
                                session: widget.session,
                                proposalId: _proposalId!,
                              ),
                            );
                          } else {
                            unawaited(
                              showProposalIntakeChange(
                                context: context,
                                session: widget.session,
                                proposalId: _proposalId!,
                              ),
                            );
                          }
                        },
                        child: Text(
                          _proposalKind == 'funding' ? '查看提案' : '提案变更',
                        ),
                      ),
                    if (widget.canEdit && _proposalId != null)
                      IconButton(
                        tooltip: '解除绑定',
                        onPressed: _saving ? null : _unbind,
                        icon: const Icon(Icons.link_off_rounded, size: 17),
                      ),
                    if (widget.canEdit)
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _pickAndBind,
                        icon: const Icon(Icons.add_link_rounded, size: 15),
                        label: Text(_proposalId == null ? '绑定提案' : '更换'),
                      ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _TaskProposalPickerDialog extends StatefulWidget {
  const _TaskProposalPickerDialog({required this.session});
  final AuthSession session;

  @override
  State<_TaskProposalPickerDialog> createState() =>
      _TaskProposalPickerDialogState();
}

class _TaskProposalPickerDialogState extends State<_TaskProposalPickerDialog> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  String _kindFilter = 'all'; // all | sales | purchase | funding
  List<TaskProposalChoice> _rows = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final kw = _searchCtrl.text.trim();
    try {
      final results = await Future.wait([
        ProposalIntakeService(session: widget.session)
            .fetchList(pageSize: 50, keyword: kw)
            .then((r) => r.items)
            .catchError((_) => const <ProposalIntakeRow>[]),
        FundingProposalService(session: widget.session)
            .fetchList(scope: 'all', pageSize: 50, keyword: kw)
            .then((r) => r.items)
            .catchError((_) => const <FundingProposal>[]),
      ]);
      final intakeRows = results[0] as List<ProposalIntakeRow>;
      final fundingRows = results[1] as List<FundingProposal>;
      final combined = <TaskProposalChoice>[
        for (final r in intakeRows)
          TaskProposalChoice(
            id: r.id,
            kind: normalizeProposalIntakeKind(r.kind),
            title: r.title.isEmpty ? '提案 #${r.id}' : r.title,
            version: r.version,
          ),
        for (final f in fundingRows)
          TaskProposalChoice(
            id: f.id,
            kind: 'funding',
            title: f.title.trim().isEmpty ? '资金提案 #${f.id}' : f.title,
            version: f.version,
          ),
      ];
      if (!mounted) return;
      setState(() {
        _rows = combined;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<TaskProposalChoice> get _filtered => _kindFilter == 'all'
      ? _rows
      : _rows.where((e) => e.kind == _kindFilter).toList(growable: false);

  int _countOf(String kind) => kind == 'all'
      ? _rows.length
      : _rows.where((e) => e.kind == kind).length;

  (Color, Color) _kindColors(String kind) => switch (kind) {
    'purchase' => (const Color(0xFF00685D), const Color(0xFFDDF6F1)),
    'funding' => (const Color(0xFFDE8800), const Color(0xFFFCF3E2)),
    _ => (const Color(0xFF3B10B9), const Color(0xFFE7E1FB)),
  };

  @override
  Widget build(BuildContext context) {
    final visible = _filtered;
    final purple = DunesColors.resolve(context, DunesColors.brandPurple);
    final border = DunesColors.resolve(
      context,
      const Color(0xFFE8E5EF),
      role: DunesColorRole.border,
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 580),
        child: Material(
          color: DunesColors.resolve(
            context,
            const Color(0xFFFCFBFE),
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFFECE6FB),
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.description_outlined,
                        size: 18,
                        color: purple,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '选择要绑定的提案',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                            ),
                          ),
                          Text(
                            '支持销售提案、采购提案与资金提案',
                            style: TextStyle(
                              fontSize: 11,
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
                      icon: const Icon(Icons.close_rounded, size: 19),
                    ),
                  ],
                ),
              ),
              // Segmented tabs
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFFF2F0F8),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      for (final entry in const [
                        ('all', '全部'),
                        ('sales', '销售提案'),
                        ('purchase', '采购提案'),
                        ('funding', '资金提案'),
                      ])
                        Expanded(
                          child: _kindTab(
                            label: entry.$2,
                            count: _loading ? null : _countOf(entry.$1),
                            selected: _kindFilter == entry.$1,
                            purple: purple,
                            onTap: () =>
                                setState(() => _kindFilter = entry.$1),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Search bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: _onSearchChanged,
                  onSubmitted: (_) => _load(),
                  style: const TextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: '搜索提案标题或编号…',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 18,
                      color: DunesColors.resolve(context, DunesColors.text3),
                    ),
                    suffixIcon: _searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              _onSearchChanged('');
                            },
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: DunesColors.resolve(
                      context,
                      const Color(0xFFF3F2F8),
                      role: DunesColorRole.surface,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              Divider(height: 1, color: border),
              // List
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
                                strokeWidth: 2.4,
                                color: purple,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '正在加载提案列表…',
                              style: TextStyle(
                                fontSize: 12,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : visible.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.inbox_outlined,
                              size: 32,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '暂无匹配的提案',
                              style: TextStyle(
                                fontSize: 13,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(14),
                        itemCount: visible.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final item = visible[i];
                          final (ink, fill) = _kindColors(item.kind);
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(13),
                              onTap: () => Navigator.pop(ctx, item),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: DunesColors.resolve(
                                    context,
                                    Colors.white,
                                    role: DunesColorRole.surface,
                                  ),
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(color: border),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 7,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: DunesColors.resolve(
                                                    context,
                                                    fill,
                                                    role:
                                                        DunesColorRole.surface,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  item.kindLabel,
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: ink,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 7),
                                              Text(
                                                '#${item.id} · v${item.version}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: DunesColors.resolve(
                                                    context,
                                                    DunesColors.text3,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            item.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: DunesColors.resolve(
                                                context,
                                                DunesColors.text,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: DunesColors.resolve(
                                        context,
                                        DunesColors.text3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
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

  Widget _kindTab({
    required String label,
    required int? count,
    required bool selected,
    required Color purple,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        decoration: BoxDecoration(
          color: selected
              ? DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                )
              : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x143B10B9),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          count == null ? label : '$label ($count)',
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? purple
                : DunesColors.resolve(context, DunesColors.text2),
          ),
        ),
      ),
    );
  }
}
