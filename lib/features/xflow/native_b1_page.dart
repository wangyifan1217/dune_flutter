import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/dunes_motion_kit.dart';
import '../auth/auth_session.dart';
import '../proposal_intake/proposal_intake_select.dart';
import '../shell/dunes_toast.dart';
import '../workbench/workbench_badge_notifier.dart';
import 'approval_list_cache.dart';
import 'approval_todo_export.dart';
import 'approval_list_digest.dart';
import 'approval_list_ui.dart';
import 'approval_todo_flow_guide.dart';
import 'task_todo_actions.dart';
import 'xflow_models.dart';
import 'xflow_service.dart';
import 'xflow_shared_widgets.dart';

class NativeB1Page extends StatelessWidget {
  const NativeB1Page({
    super.key,
    required this.session,
    required this.onOpenProposal,
    this.onBack,
    this.initialStatusFilter = 'MINE',
    this.workbenchRefresh,
  });

  final AuthSession session;
  final void Function(XflowProposalItem item) onOpenProposal;
  final VoidCallback? onBack;

  /// 默认「待我审批」；进页时优先于列表缓存里的旧筛选。
  final String? initialStatusFilter;
  final WorkbenchDataRefreshNotifier? workbenchRefresh;

  @override
  Widget build(BuildContext context) {
    return _NativeProposalListPage(
      session: session,
      onOpenProposal: onOpenProposal,
      onBack: onBack,
      type: _ListType.b1,
      initialStatusFilter: initialStatusFilter,
      workbenchRefresh: workbenchRefresh,
    );
  }
}

class NativeB14Page extends StatelessWidget {
  const NativeB14Page({
    super.key,
    required this.session,
    required this.onOpenProposal,
    this.onBack,
    this.initialStatusFilter,
    this.workbenchRefresh,
  });

  final AuthSession session;
  final void Function(XflowProposalItem item) onOpenProposal;
  final VoidCallback? onBack;
  final String? initialStatusFilter;
  final WorkbenchDataRefreshNotifier? workbenchRefresh;

  @override
  Widget build(BuildContext context) {
    return _NativeProposalListPage(
      session: session,
      onOpenProposal: onOpenProposal,
      onBack: onBack,
      type: _ListType.b14,
      initialStatusFilter: initialStatusFilter,
      workbenchRefresh: workbenchRefresh,
    );
  }
}

class NativeP1Page extends StatelessWidget {
  const NativeP1Page({
    super.key,
    required this.session,
    required this.onOpenProposal,
    this.onBack,
    this.workbenchRefresh,
  });

  final AuthSession session;
  final void Function(XflowProposalItem item) onOpenProposal;
  final VoidCallback? onBack;
  final WorkbenchDataRefreshNotifier? workbenchRefresh;

  @override
  Widget build(BuildContext context) {
    return _NativeProposalListPage(
      session: session,
      onOpenProposal: onOpenProposal,
      onBack: onBack,
      type: _ListType.p1,
      workbenchRefresh: workbenchRefresh,
    );
  }
}

class NativeB13Page extends StatelessWidget {
  const NativeB13Page({
    super.key,
    required this.session,
    required this.onOpenProposal,
    this.onBack,
    this.workbenchRefresh,
  });

  final AuthSession session;
  final void Function(XflowProposalItem item) onOpenProposal;
  final VoidCallback? onBack;
  final WorkbenchDataRefreshNotifier? workbenchRefresh;

  @override
  Widget build(BuildContext context) {
    return _NativeProposalListPage(
      session: session,
      onOpenProposal: onOpenProposal,
      onBack: onBack,
      type: _ListType.b13,
      initialStatusFilter: 'MINE',
      workbenchRefresh: workbenchRefresh,
    );
  }
}

enum _ListType { b1, b14, p1, b13 }

class _NativeProposalListPage extends StatefulWidget {
  const _NativeProposalListPage({
    required this.session,
    required this.onOpenProposal,
    this.onBack,
    required this.type,
    this.initialStatusFilter,
    this.workbenchRefresh,
  });

  final AuthSession session;
  final void Function(XflowProposalItem item) onOpenProposal;
  final VoidCallback? onBack;
  final _ListType type;
  final String? initialStatusFilter;
  final WorkbenchDataRefreshNotifier? workbenchRefresh;

  @override
  State<_NativeProposalListPage> createState() =>
      _NativeProposalListPageState();
}

class _NativeProposalListPageState extends State<_NativeProposalListPage> {
  late final XflowService _service;
  final TextEditingController _search = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _loading = true;

  /// 静默刷新中（切筛选/推送等）：保留当前列表，仅局部更新数据。
  bool _refreshing = false;
  String? _error;
  late String _statusFilter =
      widget.initialStatusFilter ??
      (widget.type == _ListType.b1 ? 'MINE' : 'ALL');
  String _templateFilter = 'ALL';
  String _dateFilter = 'ALL';
  String _invoiceFilter = 'ALL';
  DateTime? _customDateStart;
  DateTime? _customDateEnd;
  Map<String, String> _templateTitles = const <String, String>{};
  List<XflowProposalItem> _all = const <XflowProposalItem>[];
  int? _copyingId;
  bool _batchUrging = false;

  /// 快速切换筛选时丢弃过期响应，避免旧请求覆盖新数据。
  int _loadSeq = 0;
  Timer? _scrollRestoreRetry;
  Timer? _highlightTimer;
  bool _searchListenerReady = false;

  String get _cacheListType => widget.type.name;

  @override
  void initState() {
    super.initState();
    _service = XflowService(session: widget.session);
    _scrollController.addListener(_onScroll);
    widget.workbenchRefresh?.addListener(_onWorkbenchDataRefresh);
    final cached = ApprovalListCache.instance.peek(
      userId: widget.session.userId,
      listType: _cacheListType,
    );
    if (cached != null) {
      _rememberHighlights(cached.rows);
      _all = _withDigest(cached.rows);
      // 显式初始筛选（如 B1 默认「待我审批」）优先生效，避免被历史「全部」缓存盖住。
      if (widget.initialStatusFilter == null) {
        _statusFilter = cached.statusFilter;
      }
      _templateFilter = cached.templateFilter.isEmpty
          ? 'ALL'
          : cached.templateFilter;
      _dateFilter = cached.dateFilter.isEmpty ? 'ALL' : cached.dateFilter;
      _invoiceFilter = cached.invoiceFilter.isEmpty
          ? 'ALL'
          : cached.invoiceFilter;
      _customDateStart = cached.customDateStart;
      _customDateEnd = cached.customDateEnd;
      _search.text = cached.searchQuery;
      _loading = false;
      _searchListenerReady = true;
      _search.addListener(_onSearchChanged);
      _scheduleScrollRestore();
      unawaited(_load(silent: true));
    } else {
      _searchListenerReady = true;
      _search.addListener(_onSearchChanged);
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _persistScrollNow();
    _persistListSnapshot();
    _scrollRestoreRetry?.cancel();
    _highlightTimer?.cancel();
    widget.workbenchRefresh?.removeListener(_onWorkbenchDataRefresh);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    if (_searchListenerReady) {
      _search.removeListener(_onSearchChanged);
    }
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    setState(() {});
    _persistListSnapshot();
  }

  void _onScroll() {
    _persistScrollNow();
  }

  void _persistScrollNow() {
    if (!_scrollController.hasClients) return;
    ApprovalListCache.instance.saveScrollOffset(
      userId: widget.session.userId,
      listType: _cacheListType,
      offset: _scrollController.offset,
    );
  }

  void _persistListSnapshot() {
    final keepEmpty =
        _search.text.trim().isNotEmpty ||
        _templateFilter != 'ALL' ||
        _dateFilter != 'ALL' ||
        _invoiceFilter != 'ALL';
    if (_all.isEmpty && !keepEmpty) return;
    _rememberHighlights(_all);
    ApprovalListCache.instance.put(
      userId: widget.session.userId,
      listType: _cacheListType,
      rows: _all,
      statusFilter: _statusFilter,
      searchQuery: _search.text,
      templateFilter: _templateFilter,
      dateFilter: _dateFilter,
      invoiceFilter: _invoiceFilter,
      customDateStart: _customDateStart,
      customDateEnd: _customDateEnd,
    );
  }

  void _scheduleScrollRestore() {
    _scrollRestoreRetry?.cancel();
    void attempt() {
      if (!mounted) return;
      _applySavedScroll();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => attempt());
    _scrollRestoreRetry = Timer.periodic(const Duration(milliseconds: 48), (t) {
      if (!mounted || t.tick > 12) {
        t.cancel();
        return;
      }
      attempt();
    });
  }

  void _applySavedScroll() {
    if (!mounted) return;
    final target = ApprovalListCache.instance.peekScrollOffset(
      userId: widget.session.userId,
      listType: _cacheListType,
    );
    if (target <= 0 || !_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final next = target.clamp(0.0, max);
    if ((_scrollController.offset - next).abs() < 0.5) return;
    _scrollController.jumpTo(next);
  }

  void _openProposal(XflowProposalItem item) {
    _persistScrollNow();
    _persistListSnapshot();
    widget.onOpenProposal(item);
  }

  void _onWorkbenchDataRefresh() {
    if (!mounted) return;
    // 静默拉新并写回缓存；保留滚动，避免在列表页被推送刷回顶部。
    unawaited(_load(silent: true));
  }

  /// 状态芯片切换：先切本地筛选，再静默拉接口局部刷新。
  void _selectStatusFilter(String key) {
    if (_statusFilter == key) {
      unawaited(_load(silent: true));
      return;
    }
    setState(() => _statusFilter = key);
    _persistListSnapshot();
    unawaited(_load(silent: true));
  }

  Future<void> _load({bool silent = false}) async {
    final seq = ++_loadSeq;
    if (!silent) {
      ApprovalListDigestStore.clear();
    } else {
      ApprovalListDigestStore.invalidateDrafts();
    }
    final templateTitlesFuture = _fetchTemplateTitles();
    if (!silent) {
      setState(() {
        _loading = true;
        _refreshing = false;
        _error = null;
      });
      ApprovalListCache.instance.saveScrollOffset(
        userId: widget.session.userId,
        listType: _cacheListType,
        offset: 0,
      );
    } else if (!_loading && mounted) {
      setState(() => _refreshing = true);
    }
    try {
      final rows = switch (widget.type) {
        _ListType.b1 => await _service.fetchB1Approvals(
          templateKey: _templateFilter == 'ALL' ? '' : _templateFilter,
        ),
        _ListType.b13 => await _service.fetchB13Todos(
          templateKey: _templateFilter == 'ALL' ? '' : _templateFilter,
        ),
        _ListType.b14 => await _service.fetchB14Initiated(
          templateKey: _templateFilter == 'ALL' ? '' : _templateFilter,
        ),
        _ListType.p1 => await _service.fetchP1CcProposals(
          templateKey: _templateFilter == 'ALL' ? '' : _templateFilter,
        ),
      };
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _all = _withDigest(rows);
        _loading = false;
        _refreshing = false;
      });
      _persistListSnapshot();
      unawaited(_enrichHighlights(seq));
      unawaited(_enrichCurrentReviewers(seq));
      if (silent) _scheduleScrollRestore();
      final templateTitles = await templateTitlesFuture;
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _templateTitles = templateTitles;
        if (_templateFilter != 'ALL' &&
            !_templateOptions.contains(_templateFilter)) {
          _templateFilter = 'ALL';
        }
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      if (silent) {
        setState(() => _refreshing = false);
        return;
      }
      setState(() {
        _error = friendlyErrorText(e);
        _loading = false;
        _refreshing = false;
      });
    }
  }

  Future<Map<String, String>> _fetchTemplateTitles() async {
    final templates = <XflowTemplateCard>[
      ...XflowService.cachedTemplatesByCategory('biz'),
      ...XflowService.cachedTemplatesByCategory('adm'),
    ];
    try {
      final remote = await Future.wait([
        _service.fetchTemplatesByCategory('biz'),
        _service.fetchTemplatesByCategory('adm'),
      ]);
      templates.addAll(remote.expand((items) => items));
    } catch (_) {
      // 模板目录加载失败时，仍使用当前列表记录中的模板信息筛选。
    }
    return Map<String, String>.fromEntries(
      templates
          .where((item) => item.enabled && item.templateKey.trim().isNotEmpty)
          .map((item) => MapEntry(item.templateKey, item.title)),
    );
  }

  String get _title => switch (widget.type) {
    _ListType.b1 => '我审批的',
    _ListType.b14 => '我发起的',
    _ListType.p1 => '抄送我的提案',
    _ListType.b13 => '审批待办',
  };

  String get _searchHint => switch (widget.type) {
    _ListType.b1 => '搜索审批名称、单号、主体或发起人…',
    _ListType.b13 => '搜索单据名称、编号、办理动作…',
    _ListType.b14 => '搜索审批名称、单号或主体…',
    _ListType.p1 => '搜索抄送提案…',
  };

  XflowListCardMode get _cardMode => switch (widget.type) {
    _ListType.b1 => XflowListCardMode.b1,
    _ListType.b13 => XflowListCardMode.b1,
    _ListType.b14 => XflowListCardMode.b14,
    _ListType.p1 => XflowListCardMode.p1,
  };

  bool get _hasActiveFilter =>
      _search.text.trim().isNotEmpty ||
      _statusFilter != 'ALL' ||
      _templateFilter != 'ALL' ||
      _dateFilter != 'ALL' ||
      _invoiceFilter != 'ALL';

  List<XflowProposalItem> _filteredRows({required bool includeInvoice}) {
    final q = _search.text.trim().toLowerCase();
    final list = _all
        .where((it) {
          if (_statusFilter != 'ALL') {
            if (widget.type == _ListType.b13) {
              if (_statusFilter == 'MINE' && !_isMyOpenTodo(it)) return false;
              if (_statusFilter == 'DONE' &&
                  (it.todoHint?.status.toUpperCase() ?? '') != 'DONE') {
                return false;
              }
              if (_statusFilter != 'MINE' && _statusFilter != 'DONE') {
                return false;
              }
            } else if (_statusFilter == 'MINE') {
              if (!_isMyOpenTodo(it)) return false;
            } else if (_normalizeStatus(it.status) != _statusFilter) {
              return false;
            }
          }
          if (_templateFilter != 'ALL' &&
              _approvalTemplateKey(it) != _templateFilter) {
            return false;
          }
          if (widget.type == _ListType.b13 &&
              !approvalTodoMatchesDateFilter(
                it.createdAt,
                preset: _dateFilter,
                customStart: _customDateStart,
                customEnd: _customDateEnd,
              )) {
            return false;
          }
          if (includeInvoice &&
              widget.type == _ListType.b13 &&
              !approvalTodoMatchesInvoiceFilter(it, filter: _invoiceFilter)) {
            return false;
          }
          if (q.isEmpty) return true;
          final highlights = it.highlights
              .map((line) => '${line.label} ${line.value}')
              .join(' ');
          final text =
              '${it.code} ${it.title} ${it.createdByName} ${it.tag1 ?? ''} ${it.txType ?? ''} ${it.actionTitle ?? ''} ${it.primaryAction ?? ''} ${it.documentKind ?? ''} ${it.proposalType ?? ''} ${it.templateKey ?? ''} ${it.businessType} $highlights'
                  .toLowerCase();
          return text.contains(q);
        })
        .toList(growable: false);
    return list;
  }

  List<XflowProposalItem> get _visible => _filteredRows(includeInvoice: true);

  Future<void> _deleteDraft(XflowProposalItem item) async {
    final isDraft = _normalizeStatus(item.status) == 'DRAFT';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isDraft ? '删除草稿' : '删除单据'),
        content: Text(isDraft ? '确认删除此草稿？删除后不可恢复。' : '确认删除此已作废单据？删除后不可恢复。'),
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
        businessType: item.businessType,
        businessId: item.id,
      );
      if (!mounted) return;
      showDunesToast(context, '草稿已删除');
      ApprovalListCache.instance.invalidate(
        userId: widget.session.userId,
        listType: _cacheListType,
      );
      await _load(silent: true);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '删除失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    }
  }

  Future<void> _copyApproval(XflowProposalItem item) async {
    if (_copyingId != null) return;
    setState(() => _copyingId = item.id);
    try {
      final copied = await _service.copyApprovalAsDraft(item);
      if (!mounted) return;
      ApprovalListDigestStore.invalidateById(
        copied.id,
        businessType: copied.businessType,
      );
      ApprovalListCache.instance.invalidate(
        userId: widget.session.userId,
        listType: _cacheListType,
      );
      unawaited(_load(silent: true));
      showDunesToast(context, '已复制为新草稿，可继续填写');
      _openProposal(copied);
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        '复制失败：${friendlyErrorText(e)}',
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _copyingId = null);
    }
  }

  Future<void> _completeB13Task(
    XflowProposalItem item, {
    bool? verifyPassed,
  }) async {
    final ok = await confirmAndCompleteTaskTodo(
      context: context,
      service: _service,
      item: item,
      verifyPassed: verifyPassed,
    );
    if (!ok || !mounted) return;
    ApprovalListCache.instance.invalidate(
      userId: widget.session.userId,
      listType: _cacheListType,
    );
    await _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final counts = _statusCounts(_all);
    final visible = _visible;
    final mine = counts['MINE'] ?? 0;
    final pending = counts['PENDING'] ?? 0;
    final isB1 = widget.type == _ListType.b1;
    final isB13 = widget.type == _ListType.b13;
    return ColoredBox(
      color: DunesColors.resolve(
        context,
        const Color(0xFFF5F5F7),
        role: DunesColorRole.surface,
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(
              child: _loading
                  ? const DunesListSkeleton()
                  : _error != null
                  ? _buildError()
                  : RefreshIndicator(
                      onRefresh: () => _load(),
                      child: ListView(
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                        children: [
                          ApprovalListSummary(
                            kicker: isB1
                                ? '我的审批 · ${_all.length} 项'
                                : isB13
                                ? '审批待办 · ${_all.length} 项'
                                : widget.type == _ListType.b14
                                ? '我发起 · ${_all.length} 份'
                                : '抄送提案 · ${_all.length} 份',
                            badgeText: isB1 || isB13
                                ? (mine > 0
                                      ? (isB13 ? '$mine 待办理' : '$mine 待处理')
                                      : '无待办')
                                : (counts['REJECTED']! > 0 &&
                                      widget.type == _ListType.b14)
                                ? '${counts['REJECTED']} 已驳回'
                                : pending > 0
                                ? '$pending 审批中'
                                : '无待审',
                            badgeUrge: isB1 || isB13
                                ? mine > 0
                                : (pending > 0 ||
                                      (widget.type == _ListType.b14 &&
                                          (counts['REJECTED'] ?? 0) > 0)),
                            footItems: isB13
                                ? <(String, String, String?)>[
                                    ('待办理', '$mine', mine > 0 ? 'urge' : null),
                                    ('已办理', '${counts['DONE']}', 'pos'),
                                  ]
                                : isB1
                                ? <(String, String, String?)>[
                                    ('待审批', '$mine', mine > 0 ? 'urge' : null),
                                    ('审批中', '$pending', null),
                                    ('已通过', '${counts['APPROVED']}', 'pos'),
                                    ('已驳回', '${counts['REJECTED']}', 'neg'),
                                  ]
                                : widget.type == _ListType.b14
                                ? <(String, String, String?)>[
                                    (
                                      '审批中',
                                      '$pending',
                                      pending > 0 ? 'urge' : null,
                                    ),
                                    ('已通过', '${counts['APPROVED']}', 'pos'),
                                    (
                                      '已驳回',
                                      '${counts['REJECTED']}',
                                      (counts['REJECTED'] ?? 0) > 0
                                          ? 'neg'
                                          : null,
                                    ),
                                  ]
                                : <(String, String, String?)>[
                                    (
                                      '审批中',
                                      '$pending',
                                      pending > 0 ? 'urge' : null,
                                    ),
                                    ('已通过', '${counts['APPROVED']}', 'pos'),
                                    ('已上线', '${counts['LIVE']}', null),
                                  ],
                          ),
                          const SizedBox(height: 8),
                          ScrollConfiguration(
                            behavior: kApprovalHorizontalScrollBehavior,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(),
                              child: Row(
                                children: [
                                  ApprovalListFilterChip(
                                    label: '全部 ${counts['ALL'] ?? 0}',
                                    active: _statusFilter == 'ALL',
                                    showDot: true,
                                    onTap: () => _selectStatusFilter('ALL'),
                                  ),
                                  const SizedBox(width: 6),
                                  for (final key in _chipKeys) ...[
                                    ApprovalListFilterChip(
                                      label:
                                          '${_statusLabel(key)} ${counts[key] ?? 0}',
                                      active: _statusFilter == key,
                                      onTap: () => _selectStatusFilter(key),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final templateField = ProposalSelectField<String>(
                                value: _templateFilter == 'ALL'
                                    ? null
                                    : _templateFilter,
                                hint: '全部模板',
                                searchable: true,
                                options: _templateOptions
                                    .where((key) => key != 'ALL')
                                    .map(
                                      (key) => ProposalSelectOption(
                                        value: key,
                                        label: _templateLabel(key),
                                        meta: key,
                                      ),
                                    )
                                    .toList(growable: false),
                                onSelected: (key) =>
                                    _selectTemplateFilter(key ?? 'ALL'),
                              );
                                final search = XflowWfListSearch(
                                  controller: _search,
                                  hint: _searchHint,
                                );
                                final dateField = widget.type == _ListType.b13
                                    ? _buildDateFilterControl()
                                    : null;
                                final invoiceField =
                                    widget.type == _ListType.b13
                                    ? _buildInvoiceFilterControl()
                                    : null;
                                if (constraints.maxWidth >= 680) {
                                  return Row(
                                    children: [
                                      SizedBox(
                                        width: 200,
                                        child: templateField,
                                      ),
                                      if (dateField != null) ...[
                                        const SizedBox(width: 8),
                                        dateField,
                                      ],
                                      if (invoiceField != null) ...[
                                        const SizedBox(width: 8),
                                        invoiceField,
                                      ],
                                      const SizedBox(width: 10),
                                      Expanded(child: search),
                                    ],
                                  );
                                }
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(child: search),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 126,
                                          child: templateField,
                                        ),
                                      ],
                                    ),
                                    if (dateField != null ||
                                        invoiceField != null) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          ?dateField,
                                          ?invoiceField,
                                        ],
                                      ),
                                    ],
                                  ],
                                );
                            },
                          ),
                          const SizedBox(height: 8),
                          if (isB13 && _hasActiveFilter && visible.isNotEmpty) ...[
                            _buildBatchActionBar(visible),
                            const SizedBox(height: 8),
                          ],
                          XflowSectionLabel(
                            accent: widget.type == _ListType.p1 ? '抄送' : '审批',
                            title: '${visible.length} 项 · 最新发起优先',
                          ),
                          SizedBox(
                            height: 2,
                            child: _refreshing
                                ? const LinearProgressIndicator(
                                    minHeight: 2,
                                    color: DunesColors.brandPurple,
                                    backgroundColor: Color(0xFFEDE7FA),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 6),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.02),
                                  end: Offset.zero,
                                ).animate(anim),
                                child: child,
                              ),
                            ),
                            child: visible.isEmpty
                                ? ApprovalListEmpty(
                                    key: ValueKey<String>(
                                      'empty|$_statusFilter|$_templateFilter|$_dateFilter|$_invoiceFilter',
                                    ),
                                    filtered: _hasActiveFilter,
                                    onReset: () {
                                      _search.clear();
                                      setState(() {
                                        _statusFilter = 'ALL';
                                        _templateFilter = 'ALL';
                                        _dateFilter = 'ALL';
                                        _invoiceFilter = 'ALL';
                                        _customDateStart = null;
                                        _customDateEnd = null;
                                      });
                                      _persistListSnapshot();
                                      unawaited(_load(silent: true));
                                    },
                                  )
                                : Column(
                                    key: ValueKey<String>(
                                      'list|$_statusFilter|$_templateFilter|$_dateFilter|$_invoiceFilter|${visible.length}',
                                    ),
                                    children: [
                                      for (final item in visible)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 8,
                                          ),
                                          child: ApprovalListCardShell(
                                            status: item.status,
                                            child: XflowProposalListCard(
                                              item: item,
                                              mode: _cardMode,
                                              onTap: () => _openProposal(item),
                                              onPrimaryAction:
                                                  widget.type == _ListType.b13 &&
                                                      (_isMyOpenTodo(item) ||
                                                          _isCompletedIssueInvoice(
                                                            item,
                                                          ) ||
                                                          _isCompletedPromotionPayment(
                                                            item,
                                                          ))
                                                  ? () => _completeB13Task(
                                                      item,
                                                      verifyPassed:
                                                          (item.primaryAction ??
                                                                      '')
                                                                  .toUpperCase() ==
                                                              'VERIFY_INVOICE'
                                                          ? true
                                                          : null,
                                                    )
                                                  : null,
                                              primaryActionLabel:
                                                  _isCompletedIssueInvoice(item)
                                                  ? '发票红冲'
                                                  : _isCompletedPromotionPayment(
                                                      item,
                                                    )
                                                  ? '付款记录'
                                                  : (item.primaryAction ?? '')
                                                            .toUpperCase() ==
                                                        'VERIFY_INVOICE'
                                                  ? '核验通过'
                                                  : item.actionTitle,
                                              onDangerAction:
                                                  widget.type == _ListType.b13 &&
                                                      _isMyOpenTodo(item) &&
                                                      (item.primaryAction ?? '')
                                                              .toUpperCase() ==
                                                          'VERIFY_INVOICE'
                                                  ? () => _completeB13Task(
                                                      item,
                                                      verifyPassed: false,
                                                    )
                                                  : null,
                                              dangerActionLabel: '核验失败',
                                              onCopy:
                                                  widget.type == _ListType.b14
                                                  ? () => unawaited(
                                                      _copyApproval(item),
                                                    )
                                                  : null,
                                              copying:
                                                  widget.type == _ListType.b14 &&
                                                  _copyingId == item.id,
                                              onDeleteDraft:
                                                  widget.type == _ListType.b14 &&
                                                      (_normalizeStatus(
                                                                item.status,
                                                              ) ==
                                                              'DRAFT' ||
                                                          _normalizeStatus(
                                                                item.status,
                                                              ) ==
                                                              'VOIDED')
                                                  ? () => _deleteDraft(item)
                                                  : null,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<String> get _chipKeys {
    switch (widget.type) {
      case _ListType.p1:
        return const ['DRAFT', 'PENDING', 'APPROVED', 'LIVE'];
      case _ListType.b14:
        return const [
          'DRAFT',
          'PENDING_INITIATE',
          'PENDING',
          'APPROVED',
          'REJECTED',
          'VOIDED',
        ];
      case _ListType.b1:
        return const ['MINE', 'PENDING', 'APPROVED', 'REJECTED'];
      case _ListType.b13:
        return const ['MINE', 'DONE'];
    }
  }

  List<String> get _templateOptions {
    final keys = <String>{
      ..._templateTitles.keys,
      ..._all.map(_approvalTemplateKey).where((key) => key.isNotEmpty),
    }.toList()..sort((a, b) => _templateLabel(a).compareTo(_templateLabel(b)));
    return <String>['ALL', ...keys];
  }

  String _approvalTemplateKey(XflowProposalItem item) {
    final templateKey = item.templateKey?.trim() ?? '';
    if (templateKey.isNotEmpty) return templateKey;
    for (final value in [
      item.documentKind,
      item.proposalType,
      item.txType,
      item.businessType,
    ]) {
      final key = value?.trim() ?? '';
      if (key.isNotEmpty) return key;
    }
    return '';
  }

  String _templateLabel(String key) => _templateTitles[key] ?? key;

  void _selectTemplateFilter(String? value) {
    if (value == null || value == _templateFilter) return;
    setState(() => _templateFilter = value);
    _persistListSnapshot();
    unawaited(_load(silent: true));
  }

  Future<void> _selectDateFilter(String preset) async {
    if (preset == 'CUSTOM') {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020, 1, 1),
        lastDate: DateTime(now.year + 1, 12, 31),
        initialDateRange: _customDateStart != null && _customDateEnd != null
            ? DateTimeRange(start: _customDateStart!, end: _customDateEnd!)
            : DateTimeRange(
                start: now.subtract(const Duration(days: 6)),
                end: now,
              ),
        helpText: '选择待办创建时间范围',
      );
      if (picked == null || !mounted) return;
      setState(() {
        _dateFilter = 'CUSTOM';
        _customDateStart = picked.start;
        _customDateEnd = picked.end;
      });
      _persistListSnapshot();
      return;
    }
    setState(() {
      _dateFilter = preset;
      _customDateStart = null;
      _customDateEnd = null;
    });
    _persistListSnapshot();
  }

  Widget _buildDateFilterControl() {
    final active = _dateFilter != 'ALL';
    final label = approvalTodoDateFilterLabel(
      _dateFilter,
      customStart: _customDateStart,
      customEnd: _customDateEnd,
    );
    final purple = DunesColors.resolve(context, DunesColors.brandPurple);
    return PopupMenuButton<String>(
      key: const Key('approval-todo-date-filter'),
      tooltip: '按时间筛选',
      onSelected: (value) => unawaited(_selectDateFilter(value)),
      itemBuilder: (ctx) => const [
        PopupMenuItem(value: 'ALL', child: Text('全部时间')),
        PopupMenuItem(value: 'TODAY', child: Text('今天')),
        PopupMenuItem(value: 'LAST_7', child: Text('近7天')),
        PopupMenuItem(value: 'LAST_30', child: Text('近30天')),
        PopupMenuItem(value: 'THIS_MONTH', child: Text('本月')),
        PopupMenuItem(value: 'CUSTOM', child: Text('自定义日期范围…')),
      ],
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active
              ? purple.withValues(alpha: 0.10)
              : DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? purple.withValues(alpha: 0.45)
                : DunesColors.resolve(
                    context,
                    DunesColors.border,
                    role: DunesColorRole.border,
                  ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_today_outlined,
              size: 14,
              color: active
                  ? purple
                  : DunesColors.resolve(context, DunesColors.text2),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: DunesTypography.sans(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active
                    ? purple
                    : DunesColors.resolve(context, DunesColors.text2),
                context: context,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              size: 18,
              color: active
                  ? purple
                  : DunesColors.resolve(context, DunesColors.text3),
            ),
          ],
        ),
      ),
    );
  }

  void _selectInvoiceFilter(String value) {
    if (_invoiceFilter == value) return;
    setState(() => _invoiceFilter = value);
    _persistListSnapshot();
  }

  Widget _buildInvoiceFilterControl() {
    final active = _invoiceFilter != 'ALL';
    final label = approvalTodoInvoiceFilterLabel(_invoiceFilter);
    final baseRows = _filteredRows(includeInvoice: false);
    var needUrge = 0;
    var returned = 0;
    var notRequired = 0;
    for (final row in baseRows) {
      switch (approvalTodoInvoiceStatusKey(row)) {
        case 'NEED_URGE':
          needUrge++;
          break;
        case 'RETURNED':
          returned++;
          break;
        default:
          notRequired++;
          break;
      }
    }
    final purple = DunesColors.resolve(context, DunesColors.brandPurple);
    return PopupMenuButton<String>(
      key: const Key('approval-todo-invoice-filter'),
      tooltip: '按回票状态筛选',
      onSelected: _selectInvoiceFilter,
      itemBuilder: (ctx) => [
        PopupMenuItem(value: 'ALL', child: Text('全部 (${baseRows.length})')),
        PopupMenuItem(value: 'NEED_URGE', child: Text('需催办 ($needUrge)')),
        PopupMenuItem(value: 'RETURNED', child: Text('已回票 ($returned)')),
        PopupMenuItem(
          value: 'NOT_REQUIRED',
          child: Text('无需回票 ($notRequired)'),
        ),
      ],
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active
              ? purple.withValues(alpha: 0.10)
              : DunesColors.resolve(
                  context,
                  Colors.white,
                  role: DunesColorRole.surface,
                ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? purple.withValues(alpha: 0.45)
                : DunesColors.resolve(
                    context,
                    DunesColors.border,
                    role: DunesColorRole.border,
                  ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 14,
              color: active
                  ? purple
                  : DunesColors.resolve(context, DunesColors.text2),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: DunesTypography.sans(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active
                    ? purple
                    : DunesColors.resolve(context, DunesColors.text2),
                context: context,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              size: 18,
              color: active
                  ? purple
                  : DunesColors.resolve(context, DunesColors.text3),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchActionBar(List<XflowProposalItem> visible) {
    final urgeable = visible
        .where((it) => it.canUrgeInvoice && (it.todoHint?.id ?? 0) > 0)
        .toList(growable: false);
    final skippedNeedUrge = visible
        .where(
          (it) =>
              approvalTodoInvoiceStatusKey(it) == 'NEED_URGE' &&
              !it.canUrgeInvoice,
        )
        .length;
    final purple = DunesColors.resolve(context, DunesColors.brandPurple);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          key: const Key('approval-todo-batch-export'),
          onPressed: _exportVisibleTodos,
          style: OutlinedButton.styleFrom(
            foregroundColor: purple,
            side: BorderSide(color: purple.withValues(alpha: 0.45)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.file_download_outlined, size: 15),
          label: Text('批量导出 (${visible.length})'),
        ),
        FilledButton.icon(
          key: const Key('approval-todo-batch-urge'),
          onPressed: _batchUrging || urgeable.isEmpty
              ? null
              : () => unawaited(_batchUrgeVisibleTodos()),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.notifications_active_outlined, size: 15),
          label: Text(
            _batchUrging ? '催票中…' : '一键批量催票 (${urgeable.length})',
          ),
        ),
        if (skippedNeedUrge > 0)
          Text(
            '另 $skippedNeedUrge 项已回票待核验或本人待上传，将自动跳过',
            style: DunesTypography.sans(
              fontSize: 11.5,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
      ],
    );
  }

  Future<void> _batchUrgeVisibleTodos() async {
    if (_batchUrging) return;
    final rows = _visible;
    final urgeable = rows
        .where((it) => it.canUrgeInvoice && (it.todoHint?.id ?? 0) > 0)
        .toList(growable: false);
    if (urgeable.isEmpty) {
      showDunesToast(context, '当前列表没有可催办补票的单据');
      return;
    }
    final skippedNeedUrge = rows
        .where(
          (it) =>
              approvalTodoInvoiceStatusKey(it) == 'NEED_URGE' &&
              !it.canUrgeInvoice,
        )
        .length;
    final confirmText = skippedNeedUrge > 0
        ? '将向 ${urgeable.length} 条单据的申请人发送催办回票提醒（不办结当前待办，同一单据仅提醒一次）。\n另有 $skippedNeedUrge 条需催办单据（已回票待核验或本人待上传）将自动跳过。'
        : '将向 ${urgeable.length} 条单据的申请人发送催办回票提醒（不办结当前待办，同一单据仅提醒一次）。';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认一键批量催票？'),
        content: Text(confirmText),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('approval-todo-batch-urge-ok'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认催票'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final ids = [for (final it in urgeable) it.todoHint!.id];
    setState(() => _batchUrging = true);
    var reminded = 0;
    var skipped = 0;
    var failed = 0;
    try {
      for (var i = 0; i < ids.length; i += 200) {
        final end = i + 200 < ids.length ? i + 200 : ids.length;
        final resp = await _service.batchUrgeInvoiceTodos(
          todoIds: ids.sublist(i, end),
        );
        reminded += (resp['reminded'] as num?)?.toInt() ?? 0;
        skipped += (resp['skipped'] as num?)?.toInt() ?? 0;
        failed += (resp['failed'] as num?)?.toInt() ?? 0;
      }
      if (!mounted) return;
      final parts = <String>['已催办 $reminded 条'];
      if (skipped > 0) parts.add('跳过 $skipped 条');
      if (failed > 0) parts.add('失败 $failed 条');
      showDunesToast(
        context,
        parts.join('，'),
        kind: failed > 0 ? DunesToastKind.error : DunesToastKind.normal,
      );
      ApprovalListCache.instance.invalidate(
        userId: widget.session.userId,
        listType: _cacheListType,
      );
      await _load(silent: true);
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '批量催票失败：${friendlyErrorText(e)}',
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _batchUrging = false);
    }
  }

  List<XflowProposalItem> _withDigest(List<XflowProposalItem> rows) {
    return [for (final row in rows) _rowWithDigest(row)];
  }

  XflowProposalItem _rowWithDigest(XflowProposalItem row) {
    if (row.highlights.isNotEmpty) return row;
    final cached = ApprovalListDigestStore.peek(row);
    if (cached == null) return row;
    return row.copyWith(highlights: cached);
  }

  void _rememberHighlights(List<XflowProposalItem> rows) {
    for (final row in rows) {
      if (row.highlights.isEmpty) continue;
      ApprovalListDigestStore.put(row, row.highlights);
    }
  }

  Future<void> _enrichCurrentReviewers(int seq) async {
    final pending = _all.where((row) => row.isPending).toList();
    var cursor = 0;
    Future<void> worker() async {
      while (mounted && seq == _loadSeq) {
        final index = cursor++;
        if (index >= pending.length) return;
        final row = pending[index];
        String reviewer;
        try {
          reviewer = await _service.fetchCurrentApprovalReviewer(
            businessType: row.businessType,
            businessId: row.id,
          );
        } catch (_) {
          reviewer = '暂未获取';
        }
        if (!mounted || seq != _loadSeq) return;
        setState(
          () => _all = [
            for (final item in _all)
              if (item.businessType == row.businessType && item.id == row.id)
                item.copyWith(currentApprover: reviewer)
              else
                item,
          ],
        );
      }
    }

    await Future.wait([
      for (var n = 0; n < pending.length.clamp(0, 4); n++) worker(),
    ]);
    if (mounted && seq == _loadSeq) _persistListSnapshot();
  }

  Future<void> _enrichHighlights(int seq) async {
    final missing = <XflowProposalItem>[];
    final seen = <String>{};
    for (final row in _all) {
      if (row.highlights.isNotEmpty || ApprovalListDigestStore.has(row)) {
        continue;
      }
      if (row.id <= 0 || row.businessType.trim().isEmpty) continue;
      if (!seen.add(ApprovalListDigestStore.keyOf(row))) continue;
      missing.add(row);
    }
    if (missing.isEmpty || !mounted || seq != _loadSeq) return;

    final templateKeys = <String>{
      for (final row in missing)
        if ((row.templateKey ?? '').trim().isNotEmpty) row.templateKey!.trim(),
    };
    await Future.wait(
      templateKeys.map((key) async {
        if (ApprovalListDigestStore.hasFields(key)) return;
        try {
          final detail = await _service.fetchTemplateDetail(
            templateKey: key,
            includeDictEnrich: false,
          );
          ApprovalListDigestStore.putFields(key, detail.fields);
        } catch (_) {}
      }),
    );
    if (!mounted || seq != _loadSeq) return;

    var cursor = 0;
    Future<void> worker() async {
      while (mounted && seq == _loadSeq) {
        final index = cursor++;
        if (index >= missing.length) return;
        final row = missing[index];
        try {
          final form = await _formOf(row);
          if (!mounted || seq != _loadSeq) return;
          final lines = buildApprovalListHighlights(
            form: form,
            fields: ApprovalListDigestStore.fieldsOf(row.templateKey),
            title: row.title,
          );
          ApprovalListDigestStore.put(row, lines);
          _scheduleHighlightPatch();
        } catch (_) {}
      }
    }

    final pool = missing.length < 4 ? missing.length : 4;
    await Future.wait([for (var n = 0; n < pool; n++) worker()]);
  }

  Future<Map<String, dynamic>> _formOf(XflowProposalItem row) async {
    if (row.businessType.toUpperCase() == 'PROPOSAL') {
      final detail = await _service.fetchProposalDetail(row.id);
      return detail.formValues;
    }
    final detail = await _service.fetchSubmissionDetail(
      businessType: row.businessType,
      businessId: row.id,
    );
    return detail.formData;
  }

  void _scheduleHighlightPatch() {
    if (_highlightTimer != null) return;
    _highlightTimer = Timer(const Duration(milliseconds: 50), () {
      _highlightTimer = null;
      if (!mounted) return;
      final next = _withDigest(_all);
      if (_sameHighlights(next, _all)) return;
      setState(() => _all = next);
      _persistListSnapshot();
    });
  }

  bool _sameHighlights(
    List<XflowProposalItem> next,
    List<XflowProposalItem> current,
  ) {
    if (next.length != current.length) return false;
    for (var i = 0; i < next.length; i++) {
      final a = next[i].highlights;
      final b = current[i].highlights;
      if (a.length != b.length) return false;
      for (var j = 0; j < a.length; j++) {
        if (a[j].label != b[j].label || a[j].value != b[j].value) return false;
      }
    }
    return true;
  }

  String _statusLabel(String key) {
    switch (key) {
      case 'MINE':
        return widget.type == _ListType.b13 ? '待办理' : '待我审批';
      case 'DRAFT':
        return '草稿';
      case 'PENDING_INITIATE':
        return '待发起';
      case 'PENDING':
        return '审批中';
      case 'APPROVED':
        return '已通过';
      case 'REJECTED':
        return '已驳回';
      case 'LIVE':
        return '已上线';
      case 'VOIDED':
        return '已作废';
      case 'DONE':
        return '已办理';
      default:
        return key;
    }
  }

  Future<void> _exportVisibleTodos() async {
    final rows = _visible;
    if (rows.isEmpty) {
      showDunesToast(context, '当前没有可导出的待办');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认导出审批待办？'),
        content: Text('将导出当前列表 ${rows.length} 条（CSV）。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            key: const Key('approval-todo-export-ok'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认导出'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name =
        '审批待办-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}.csv';
    try {
      final location = await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: const [
          XTypeGroup(label: 'CSV', extensions: <String>['csv']),
        ],
      );
      if (location == null) return;
      final file = XFile.fromData(
        utf8.encode(approvalTodoCsv(rows)),
        mimeType: 'text/csv',
        name: name,
      );
      await file.saveTo(location.path);
      if (mounted) showDunesToast(context, '已导出 ${rows.length} 条');
    } catch (e) {
      if (mounted) {
        showDunesToast(
          context,
          '导出失败：${friendlyErrorText(e)}',
          kind: DunesToastKind.error,
        );
      }
    }
  }

  Widget _buildTopBar() {
    final purple = DunesColors.resolve(context, DunesColors.brandPurple);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              const Color(0xFFF5F5F7),
              role: DunesColorRole.surface,
            ).withValues(alpha: 0.90),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: widget.onBack != null
                    ? InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          widget.onBack!();
                        },
                        borderRadius: BorderRadius.circular(14),
                        hoverColor: Colors.transparent,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.arrow_back_ios_new_rounded,
                                size: 16,
                                color: purple,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '返回',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: purple,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              Text(
                _title,
                style: DunesTypography.sans(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFF1D1D1F),
                  ),
                  context: context,
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.type == _ListType.b13)
                      IconButton(
                        key: const Key('approval-todo-export'),
                        onPressed: _exportVisibleTodos,
                        icon: Icon(
                          Icons.file_download_outlined,
                          size: 20,
                          color: purple,
                        ),
                        tooltip: '导出',
                      ),
                    if (widget.type == _ListType.b13)
                      IconButton(
                        onPressed: () => showApprovalTodoFlowGuide(context),
                        icon: Icon(
                          Icons.help_outline_rounded,
                          size: 20,
                          color: purple,
                        ),
                        tooltip: '通过后待办流程',
                      ),
                    IconButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _load();
                      },
                      icon: Icon(
                        Icons.refresh_rounded,
                        size: 20,
                        color: purple,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}

String _normalizeStatus(String raw) {
  final status = raw.toUpperCase();
  if (status == 'OPEN' || status == 'PENDING') return 'PENDING';
  if (status == 'APPROVED') return 'APPROVED';
  // DONE 代表当前用户的待办已处理，不代表整单审批已通过。
  if (status == 'DONE') return 'PENDING';
  if (status == 'LIVE') return 'LIVE';
  if (status == 'REJECTED') return 'REJECTED';
  if (status == 'DRAFT') return 'DRAFT';
  if (status == 'PENDING_INITIATE') return 'PENDING_INITIATE';
  if (status == 'VOIDED' || status == 'WITHDRAWN' || status == 'CANCELLED') {
    return status;
  }
  if (status == 'SUPERSEDED') return 'SUPERSEDED';
  return 'OTHER';
}

bool _isCompletedIssueInvoice(XflowProposalItem row) =>
    row.todoHint?.status.toUpperCase() == 'DONE' &&
    row.primaryAction?.toUpperCase() == 'ISSUE_INVOICE';

bool _isCompletedPromotionPayment(XflowProposalItem row) =>
    row.todoHint?.status.toUpperCase() == 'DONE' && isPromotionPaidTodo(row);

bool _isMyOpenTodo(XflowProposalItem row) {
  final todoStatus = row.todoHint?.status.toUpperCase() ?? '';
  if (todoStatus == 'OPEN') return true;
  // 部分 inbox 行未带 status，但仍有有效 todo 且展示为待审批。
  if (todoStatus.isEmpty &&
      (row.todoHint?.id ?? 0) > 0 &&
      _normalizeStatus(row.status) == 'PENDING') {
    return true;
  }
  return false;
}

Map<String, int> _statusCounts(List<XflowProposalItem> rows) {
  var mine = 0;
  var draft = 0;
  var pendingInitiate = 0;
  var pending = 0;
  var approved = 0;
  var rejected = 0;
  var live = 0;
  var voided = 0;
  var done = 0;
  for (final row in rows) {
    if (_isMyOpenTodo(row)) mine++;
    if ((row.todoHint?.status.toUpperCase() ?? '') == 'DONE') done++;
    switch (_normalizeStatus(row.status)) {
      case 'DRAFT':
        draft++;
        break;
      case 'PENDING_INITIATE':
        pendingInitiate++;
        break;
      case 'PENDING':
        pending++;
        break;
      case 'APPROVED':
        approved++;
        break;
      case 'REJECTED':
        rejected++;
        break;
      case 'LIVE':
        live++;
        break;
      case 'VOIDED':
        voided++;
        break;
      default:
        break;
    }
  }
  return <String, int>{
    'ALL': rows.length,
    'MINE': mine,
    'DRAFT': draft,
    'PENDING_INITIATE': pendingInitiate,
    'PENDING': pending,
    'APPROVED': approved,
    'REJECTED': rejected,
    'LIVE': live,
    'VOIDED': voided,
    'DONE': done,
  };
}
