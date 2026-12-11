import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../shell/dunes_toast.dart';
import '../tasks/native_task_home_pane.dart';
import '../xflow/approval_chat_share.dart';
import '../xflow/approval_detail_dialog.dart';
import '../xflow/xflow_models.dart';
import 'payment_invoice_catalog.dart';
import 'payment_invoice_preview.dart';
import 'payment_invoice_print.dart';
import 'payment_invoice_service.dart';

const _themePurple = Color(0xFF7B5CD8);
const _line = Color(0xFFE8EAED);
const _pageSize = 10;

class NativePaymentInvoicePage extends StatefulWidget {
  const NativePaymentInvoicePage({
    super.key,
    required this.session,
    this.service,
    this.staticPreview = kPaymentInvoiceStaticPreview,
    this.onChromeChanged,
  });

  final AuthSession session;
  final PaymentInvoiceService? service;
  final bool staticPreview;
  final ValueChanged<TaskShellChrome>? onChromeChanged;

  @override
  State<NativePaymentInvoicePage> createState() =>
      _NativePaymentInvoicePageState();
}

class _NativePaymentInvoicePageState extends State<NativePaymentInvoicePage> {
  late final PaymentInvoiceService _service;
  final _keywordCtrl = TextEditingController();
  final _idCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _initiatorCtrl = TextEditingController();
  final _accountCtrl = TextEditingController();
  final _counterpartyCtrl = TextEditingController();
  final _hScroll = ScrollController();
  final _vScroll = ScrollController();
  Timer? _debounce;
  int _tab = 0;
  bool _filtersExpanded = false;

  bool _loading = true;
  String? _error;
  String _hint = '';
  List<PaymentInvoiceRow> _rows = const [];
  String _status = '';
  String _payType = '';
  String _completed = '';
  String _issueStatus = '';
  int _requestVersion = 0;
  DateTime? _from;
  DateTime? _to;
  int _totalCount = 0;
  int _savingId = 0;
  int _page = 1;

  PaymentInvoiceKind get _kind =>
      _tab == 0 ? PaymentInvoiceKind.payment : PaymentInvoiceKind.invoice;

  bool get _canAccess =>
      widget.staticPreview || widget.session.effectivePaymentInvoiceAccess;

  int get _totalPages => math.max(1, (_totalCount / _pageSize).ceil());

  List<PaymentInvoiceRow> get _pagedRows => _rows;

  bool get _hasFilters =>
      _keywordCtrl.text.trim().isNotEmpty ||
      _idCtrl.text.trim().isNotEmpty ||
      _titleCtrl.text.trim().isNotEmpty ||
      _initiatorCtrl.text.trim().isNotEmpty ||
      _accountCtrl.text.trim().isNotEmpty ||
      _counterpartyCtrl.text.trim().isNotEmpty ||
      _payType.isNotEmpty ||
      _completed.isNotEmpty ||
      _status.isNotEmpty ||
      _from != null ||
      _to != null ||
      (_kind == PaymentInvoiceKind.invoice && _issueStatus.isNotEmpty);

  int get _activeFilterCount {
    var count = 0;
    if (_idCtrl.text.trim().isNotEmpty) count++;
    if (_titleCtrl.text.trim().isNotEmpty) count++;
    if (_initiatorCtrl.text.trim().isNotEmpty) count++;
    if (_accountCtrl.text.trim().isNotEmpty) count++;
    if (_counterpartyCtrl.text.trim().isNotEmpty) count++;
    if (_payType.isNotEmpty) count++;
    if (_completed.isNotEmpty) count++;
    if (_status.isNotEmpty) count++;
    if (_from != null || _to != null) count++;
    if (_kind == PaymentInvoiceKind.invoice && _issueStatus.isNotEmpty) count++;
    return count;
  }

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? PaymentInvoiceService(session: widget.session);
    _keywordCtrl.addListener(_scheduleLoad);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onChromeChanged?.call(const TaskShellChrome(lockPageSwipe: true));
    });
    if (_canAccess) unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _keywordCtrl.dispose();
    _idCtrl.dispose();
    _titleCtrl.dispose();
    _initiatorCtrl.dispose();
    _accountCtrl.dispose();
    _counterpartyCtrl.dispose();
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  void _scheduleLoad() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      unawaited(_load());
    });
  }

  void _selectTab(int index) {
    if (_tab == index) return;
    setState(() {
      _tab = index;
      if (_kind == PaymentInvoiceKind.payment) {
        _status = '';
        _issueStatus = '';
        _payType = '';
        _completed = '';
      } else {
        _status = '';
        _issueStatus = '';
      }
    });
    unawaited(_load());
  }

  PaymentInvoiceQuery _query() {
    return PaymentInvoiceQuery(
      kind: _kind,
      id: _idCtrl.text.trim(),
      title: _titleCtrl.text.trim(),
      initiator: _initiatorCtrl.text.trim(),
      account: _accountCtrl.text.trim(),
      counterparty: _counterpartyCtrl.text.trim(),
      payAccountType: _payType,
      status: _status,
      completed: _completed,
      issueStatus: _kind == PaymentInvoiceKind.invoice ? _issueStatus : '',
      q: _keywordCtrl.text.trim(),
      page: _page,
      pageSize: _pageSize,
      from: _from,
      to: _to,
    );
  }

  Future<void> _load({bool resetPage = true}) async {
    if (!_canAccess) return;
    final requestVersion = ++_requestVersion;
    if (resetPage) _page = 1;
    if (widget.staticPreview) {
      final all = paymentInvoicePreviewRows()
          .where((row) => matchesPaymentInvoiceQuery(row, _query()))
          .toList(growable: false);
      final start = (_page - 1) * _pageSize;
      setState(() {
        _loading = false;
        _error = null;
        _hint = '';
        _totalCount = all.length;
        _rows = start >= all.length
            ? const []
            : all.sublist(start, math.min(start + _pageSize, all.length));
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _service.fetchLedger(_query());
      if (!mounted || requestVersion != _requestVersion) return;
      setState(() {
        _rows = result.rows;
        _totalCount = result.total;
        _loading = false;
        _hint = result.usedMineFallback ? '当前仅展示我发起的单据' : '';
      });
    } catch (error) {
      if (!mounted || requestVersion != _requestVersion) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorText(error, fallback: '加载付款发票审批失败');
        _rows = const [];
        _totalCount = 0;
      });
    }
  }

  void _resetFilters() {
    _keywordCtrl.clear();
    _idCtrl.clear();
    _titleCtrl.clear();
    _initiatorCtrl.clear();
    _accountCtrl.clear();
    _counterpartyCtrl.clear();
    setState(() {
      _payType = '';
      _completed = '';
      _from = null;
      _to = null;
      _status = '';
      _issueStatus = '';
    });
    unawaited(_load());
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _from != null && _to != null
          ? DateTimeRange(start: _from!, end: _to!)
          : null,
      firstDate: DateTime(2018),
      lastDate: now.add(const Duration(days: 1)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _from = picked.start;
      _to = picked.end;
    });
    unawaited(_load());
  }

  Future<void> _openDetail(PaymentInvoiceRow row) {
    return showApprovalDetailOverlay(
      context: context,
      session: widget.session,
      share: ApprovalChatShare.fromListItem(
        XflowProposalItem(
          id: row.id,
          businessType: row.businessType,
          code: row.code,
          title: row.title,
          status: row.status,
          createdByName: row.createdByName,
          createdAt: row.createdAt,
          templateKey: row.templateKey.isEmpty ? null : row.templateKey,
        ),
      ),
    );
  }

  Future<void> _printRow(PaymentInvoiceRow row) async {
    try {
      await printPaymentInvoiceRow(row: row, kind: _kind);
    } catch (error) {
      if (!mounted) return;
      showDunesToast(
        context,
        friendlyErrorText(error, fallback: '打开打印失败'),
        kind: DunesToastKind.error,
      );
    }
  }

  Future<void> _copyText(String label, String value) async {
    final clean = value.trim();
    if (clean.isEmpty || clean == '—') return;
    await Clipboard.setData(ClipboardData(text: clean));
    if (!mounted) return;
    showDunesToast(context, '已复制$label：$clean');
  }

  Future<void> _editIssued(PaymentInvoiceRow row) async {
    final ctrl = TextEditingController(
      text: row.issuedAmount == 0 ? '' : row.issuedAmount.toString(),
    );
    final next = await showDialog<num>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('更新已开金额'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '申请金额：${formatPaymentInvoiceMoney(row.appliedAmount)} · 当前未开：${formatPaymentInvoiceMoney(row.unissuedAmount)}',
              style: TextStyle(
                fontSize: 12.5,
                color: DunesColors.resolve(ctx, DunesColors.text2),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                hintText: '输入本次累计已开金额',
                suffixIcon: TextButton(
                  onPressed: () {
                    ctrl.text = row.appliedAmount.toString();
                  },
                  child: const Text('全部已开'),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = parsePaymentInvoiceMoney(ctrl.text);
              Navigator.pop(ctx, parsed);
            },
            style: FilledButton.styleFrom(backgroundColor: _themePurple),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (next == null) return;
    await _persistProgress(row, issuedAmount: next, complete: false);
  }

  Future<void> _completeInvoice(PaymentInvoiceRow row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('完结开票'),
        content: const Text('确认这张发票申请已经开完？完结后默认列表不再显示。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: _themePurple),
            child: const Text('完结'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final issued =
        row.appliedAmount != null && row.appliedAmount! > row.issuedAmount
        ? row.appliedAmount!
        : row.issuedAmount;
    await _persistProgress(row, issuedAmount: issued, complete: true);
  }

  Future<void> _persistProgress(
    PaymentInvoiceRow row, {
    required num issuedAmount,
    required bool complete,
  }) async {
    setState(() => _savingId = row.id);
    try {
      final saved = await _service.saveInvoiceProgress(
        row: row,
        issuedAmount: issuedAmount,
        issueStatus: complete
            ? InvoiceIssueStatus.completed
            : parseInvoiceIssueStatus(
                applied: row.appliedAmount,
                issued: issuedAmount,
              ),
      );
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final item in _rows)
            if (item.id == row.id && item.businessType == row.businessType)
              saved
            else
              item,
        ];
        if (_issueStatus == 'open' ||
            _issueStatus == 'unissued' ||
            _issueStatus == 'partial') {
          _rows = _rows
              .where((item) => matchesPaymentInvoiceQuery(item, _query()))
              .toList();
        }
      });
      showDunesToast(context, complete ? '已完结' : '已开金额已保存');
    } on PaymentInvoiceProgressPendingException catch (error) {
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final item in _rows)
            if (item.id == row.id && item.businessType == row.businessType)
              applyInvoiceProgress(
                item,
                PaymentInvoiceProgress(
                  issuedAmount: issuedAmount,
                  issueStatus: complete
                      ? InvoiceIssueStatus.completed
                      : parseInvoiceIssueStatus(
                          applied: item.appliedAmount,
                          issued: issuedAmount,
                        ),
                ),
              )
            else
              item,
        ];
      });
      showDunesToast(context, error.toString());
    } catch (error) {
      if (!mounted) return;
      showDunesToast(
        context,
        friendlyErrorText(error, fallback: '保存开票进度失败'),
        kind: DunesToastKind.error,
      );
    } finally {
      if (mounted) setState(() => _savingId = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_canAccess) {
      return Center(
        child: Text(
          '暂无权限查看付款发票审批',
          style: TextStyle(
            color: DunesColors.resolve(context, DunesColors.text2),
          ),
        ),
      );
    }
    final pageAppliedTotal = _rows.fold<double>(
      0,
      (sum, r) => sum + (r.appliedAmount ?? 0).toDouble(),
    );
    final pageIssuedTotal = _rows.fold<double>(
      0,
      (sum, r) => sum + r.issuedAmount.toDouble(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 680;
              final tabSwitcher = _SegmentedKindBar(
                tab: _tab,
                onSelect: _selectTab,
              );
              final searchField = ValueListenableBuilder<TextEditingValue>(
                valueListenable: _keywordCtrl,
                builder: (context, value, _) => SizedBox(
                  height: 38,
                  child: TextField(
                    controller: _keywordCtrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => unawaited(_load()),
                    onTapOutside: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: _kind == PaymentInvoiceKind.payment
                          ? '快捷搜索：编号 / 名称 / 发起人 / 收款账户 / 推广商'
                          : '快捷搜索：编号 / 名称 / 发起人 / 客户',
                      hintStyle: TextStyle(
                        fontSize: 12.5,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                      isDense: true,
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      suffixIcon: value.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: _keywordCtrl.clear,
                              icon: const Icon(Icons.close_rounded, size: 16),
                            ),
                      filled: true,
                      fillColor: DunesColors.resolve(
                        context,
                        const Color(0xFFF6F5FB),
                        role: DunesColorRole.surface,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: DunesColors.resolve(
                            context,
                            _line,
                            role: DunesColorRole.border,
                          ),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: DunesColors.resolve(
                            context,
                            _line,
                            role: DunesColorRole.border,
                          ),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: _themePurple,
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
              );
              final filterCount = _activeFilterCount;
              final filterToggleBtn = OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _filtersExpanded = !_filtersExpanded),
                style: OutlinedButton.styleFrom(
                  foregroundColor: (_filtersExpanded || filterCount > 0)
                      ? _themePurple
                      : DunesColors.resolve(context, DunesColors.text2),
                  backgroundColor: (_filtersExpanded || filterCount > 0)
                      ? _themePurple.withValues(alpha: 0.06)
                      : Colors.transparent,
                  side: BorderSide(
                    color: (_filtersExpanded || filterCount > 0)
                        ? _themePurple.withValues(alpha: 0.35)
                        : DunesColors.resolve(
                            context,
                            _line,
                            role: DunesColorRole.border,
                          ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: Icon(
                  _filtersExpanded
                      ? Icons.filter_list_off_rounded
                      : Icons.tune_rounded,
                  size: 16,
                ),
                label: Text(
                  filterCount > 0 ? '筛选 · $filterCount' : '筛选',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
              final refreshBtn = IconButton(
                tooltip: '刷新列表',
                onPressed: _loading
                    ? null
                    : () => unawaited(_load(resetPage: false)),
                icon: const Icon(Icons.refresh_rounded, size: 20),
              );
              if (isNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: tabSwitcher),
                        const SizedBox(width: 6),
                        filterToggleBtn,
                        refreshBtn,
                      ],
                    ),
                    const SizedBox(height: 8),
                    searchField,
                  ],
                );
              }
              return Row(
                children: [
                  tabSwitcher,
                  const SizedBox(width: 12),
                  Expanded(child: searchField),
                  const SizedBox(width: 8),
                  filterToggleBtn,
                  const SizedBox(width: 2),
                  refreshBtn,
                ],
              );
            },
          ),
        ),
        if (_filtersExpanded) _buildAdvancedFilterCard(),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 14, 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '共 $_totalCount 条',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: DunesColors.resolve(context, DunesColors.text2),
                ),
              ),
              if (_rows.isNotEmpty)
                Text(
                  _kind == PaymentInvoiceKind.payment
                      ? '本页申请合计 ${formatPaymentInvoiceMoney(pageAppliedTotal)}'
                      : '本页申请 ${formatPaymentInvoiceMoney(pageAppliedTotal)} · 已开 ${formatPaymentInvoiceMoney(pageIssuedTotal)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              if (_hint.isNotEmpty)
                Text(
                  _hint,
                  style: TextStyle(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                ),
              if (_hasFilters)
                TextButton(
                  onPressed: _resetFilters,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: _themePurple,
                  ),
                  child: const Text('重置全部筛选', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildAdvancedFilterCard() {
    final isPay = _kind == PaymentInvoiceKind.payment;
    final screenH = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              _line,
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.min(240.0, screenH * 0.34),
          ),
          child: SingleChildScrollView(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 960
                    ? 4
                    : (constraints.maxWidth >= 520 ? 2 : 1);
                const spacing = 10.0;
                final itemWidth =
                    (constraints.maxWidth - spacing * (cols - 1)) / cols;

            final fields = <Widget>[
              _gridInputField(
                label: '审批 ID',
                controller: _idCtrl,
                hint: '输入编号或数字 ID',
                width: itemWidth,
              ),
              _gridDateField(width: itemWidth),
              _gridInputField(
                label: '审批名称',
                controller: _titleCtrl,
                hint: '例如：客诉赔付 / 退款',
                width: itemWidth,
              ),
              _gridInputField(
                label: '审批发起人',
                controller: _initiatorCtrl,
                hint: '输入发起人姓名',
                width: itemWidth,
              ),
              if (isPay)
                _gridInputField(
                  label: '收款账户',
                  controller: _accountCtrl,
                  hint: '收款户名或账号',
                  width: itemWidth,
                ),
              _gridDropdownField(
                label: isPay ? '付款状态' : '审批状态',
                value: _status,
                width: itemWidth,
                items: const [
                  ('', '全部状态'),
                  ('PENDING', '审批中'),
                  ('APPROVED', '已通过'),
                  ('REJECTED', '已驳回'),
                  ('WITHDRAWN', '已撤回'),
                  ('VOID', '已作废'),
                ],
                onChanged: (v) {
                  setState(() => _status = v ?? '');
                  unawaited(_load());
                },
              ),
              if (isPay) ...[
                _gridDropdownField(
                  label: '付款类型',
                  value: _payType,
                  width: itemWidth,
                  items: const [
                    ('', '全部类型'),
                    ('对公', '对公'),
                    ('对私', '对私'),
                  ],
                  onChanged: (v) {
                    setState(() => _payType = v ?? '');
                    unawaited(_load());
                  },
                ),
                _gridDropdownField(
                  label: '是否完结',
                  value: _completed,
                  width: itemWidth,
                  items: const [
                    ('', '全部'),
                    ('no', '未完结'),
                    ('yes', '已完结'),
                  ],
                  onChanged: (v) {
                    setState(() => _completed = v ?? '');
                    unawaited(_load());
                  },
                ),
                _gridInputField(
                  label: '推广商/客户',
                  controller: _counterpartyCtrl,
                  hint: '输入推广商或客户名称',
                  width: itemWidth,
                ),
              ] else ...[
                _gridInputField(
                  label: '客户/推广商',
                  controller: _counterpartyCtrl,
                  hint: '输入客户或推广商名称',
                  width: itemWidth,
                ),
                _gridDropdownField(
                  label: '开票状态',
                  value: _issueStatus,
                  width: itemWidth,
                  items: const [
                    ('', '全部状态'),
                    ('open', '未完结'),
                    ('unissued', '未开'),
                    ('partial', '部分开'),
                    ('completed', '已完结'),
                  ],
                  onChanged: (v) {
                    setState(() => _issueStatus = v ?? '');
                    unawaited(_load());
                  },
                ),
              ],
            ];

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(spacing: spacing, runSpacing: 8, children: fields),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: _resetFilters,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DunesColors.resolve(
                          context,
                          DunesColors.text2,
                        ),
                        side: BorderSide(
                          color: DunesColors.resolve(
                            context,
                            _line,
                            role: DunesColorRole.border,
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 32),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('重置', style: TextStyle(fontSize: 12.5)),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () => unawaited(_load()),
                      style: FilledButton.styleFrom(
                        backgroundColor: _themePurple,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 32),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: const Icon(Icons.search_rounded, size: 15),
                      label: const Text('查询', style: TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
          ),
        ),
      ),
    );
  }

  Widget _gridInputField({
    required String label,
    required TextEditingController controller,
    required String hint,
    required double width,
  }) {
    return SizedBox(
      width: width,
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 34,
              child: TextField(
                controller: controller,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => unawaited(_load()),
                style: const TextStyle(fontSize: 12.5),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text3),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  filled: true,
                  fillColor: DunesColors.resolve(
                    context,
                    const Color(0xFFFAFAFC),
                    role: DunesColorRole.surface,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: DunesColors.resolve(
                        context,
                        _line,
                        role: DunesColorRole.border,
                      ),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: DunesColors.resolve(
                        context,
                        _line,
                        role: DunesColorRole.border,
                      ),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(
                      color: _themePurple,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gridDropdownField({
    required String label,
    required String value,
    required double width,
    required List<(String, String)> items,
    required ValueChanged<String?> onChanged,
  }) {
    return SizedBox(
      width: width,
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  const Color(0xFFFAFAFC),
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    _line,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: items.any((e) => e.$1 == value) ? value : '',
                  isExpanded: true,
                  isDense: true,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: DunesColors.resolve(context, DunesColors.text),
                  ),
                  items: [
                    for (final item in items)
                      DropdownMenuItem<String>(
                        value: item.$1,
                        child: Text(item.$2),
                      ),
                  ],
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gridDateField({required double width}) {
    final hasDate = _from != null;
    final labelText = hasDate
        ? '${_dateLabel(_from)} ~ ${_dateLabel(_to)}'
        : '选择日期范围';
    return SizedBox(
      width: width,
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              '发起日期',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => unawaited(_pickDate()),
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    const Color(0xFFFAFAFC),
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: hasDate
                        ? _themePurple.withValues(alpha: 0.45)
                        : DunesColors.resolve(
                            context,
                            _line,
                            role: DunesColorRole.border,
                          ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.date_range_rounded,
                      size: 15,
                      color: hasDate
                          ? _themePurple
                          : DunesColors.resolve(context, DunesColors.text3),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        labelText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: hasDate
                              ? DunesColors.resolve(context, DunesColors.text)
                              : DunesColors.resolve(context, DunesColors.text3),
                        ),
                      ),
                    ),
                    if (hasDate)
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _from = null;
                            _to = null;
                          });
                          unawaited(_load());
                        },
                        child: Icon(
                          Icons.close_rounded,
                          size: 14,
                          color: DunesColors.resolve(context, DunesColors.text3),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const _actionWidth = 120.0;

  List<_LedgerCol> get _dataCols {
    if (_kind == PaymentInvoiceKind.payment) {
      return const [
        _LedgerCol('审批编号', width: 125),
        _LedgerCol('发起日期', width: 100),
        _LedgerCol('审批名称', flex: 14, maxLines: 2),
        _LedgerCol('发起人', width: 64),
        _LedgerCol('费用用途', flex: 26, maxLines: 2),
        _LedgerCol('收款账户', flex: 18, maxLines: 2),
        _LedgerCol('申请金额', width: 100),
        _LedgerCol('账户类型', width: 86),
        _LedgerCol('审批状态', width: 80),
        _LedgerCol('回票附件', width: 84),
      ];
    }
    return const [
      _LedgerCol('发起日期', width: 100),
      _LedgerCol('审批名称', flex: 12, maxLines: 2),
      _LedgerCol('发起人', width: 64),
      _LedgerCol('申请事由', flex: 18, maxLines: 2),
      _LedgerCol('客户/推广商', flex: 10, maxLines: 2),
      _LedgerCol('审批状态', width: 80),
      _LedgerCol('申请金额', width: 88),
      _LedgerCol('已开金额', width: 88),
      _LedgerCol('未开金额', width: 88),
      _LedgerCol('开票状态', width: 72),
    ];
  }

  double get _minTableWidth {
    var width = _actionWidth;
    for (final col in _dataCols) {
      width += col.width ?? 96;
    }
    return width;
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: _themePurple),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              style: TextStyle(
                color: DunesColors.resolve(context, DunesColors.text2),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => unawaited(_load()),
              style: FilledButton.styleFrom(backgroundColor: _themePurple),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_rows.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 36,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
            const SizedBox(height: 10),
            Text(
              '没有符合筛选条件的记录',
              style: TextStyle(
                color: DunesColors.resolve(context, DunesColors.text3),
                fontSize: 14,
              ),
            ),
            if (_hasFilters) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: _resetFilters,
                child: const Text('清除筛选'),
              ),
            ],
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            Colors.white,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              _line,
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Column(
            children: [
              Expanded(child: _buildLedger()),
              _buildPager(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLedger() {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 760) {
          return _buildMobileCards();
        }
        final tableWidth = math.max(constraints.maxWidth, _minTableWidth);
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.stylus,
            },
          ),
          child: Listener(
            onPointerSignal: (event) {
              if (event is! PointerScrollEvent || !_hScroll.hasClients) return;
              final horizontal =
                  event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs() ||
                  HardwareKeyboard.instance.isShiftPressed;
              if (!horizontal) return;
              final delta = event.scrollDelta.dx != 0
                  ? event.scrollDelta.dx
                  : event.scrollDelta.dy;
              _hScroll.jumpTo(
                (_hScroll.offset + delta).clamp(
                  0.0,
                  _hScroll.position.maxScrollExtent,
                ),
              );
            },
            child: Scrollbar(
              controller: _hScroll,
              thumbVisibility: true,
              scrollbarOrientation: ScrollbarOrientation.bottom,
              notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
              child: SingleChildScrollView(
                controller: _hScroll,
                scrollDirection: Axis.horizontal,
                primary: false,
                child: SizedBox(
                  width: tableWidth,
                  height: constraints.maxHeight,
                  child: Column(
                    children: [
                      _ledgerLine(
                        color: DunesColors.resolve(
                          context,
                          const Color(0xFFFAFAFA),
                        ),
                        minHeight: 40,
                        cells: [
                          for (final col in _dataCols)
                            Text(
                              col.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DunesTypography.sans(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text2,
                                ),
                                context: context,
                              ),
                            ),
                        ],
                        action: Text(
                          '操作',
                          style: DunesTypography.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                            context: context,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Scrollbar(
                          controller: _vScroll,
                          thumbVisibility: true,
                          child: ListView.builder(
                            controller: _vScroll,
                            primary: false,
                            itemCount: _pagedRows.length,
                            itemBuilder: (context, idx) =>
                                _dataRow(_pagedRows[idx], zebra: idx.isOdd),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMobileCards() {
    return ListView.separated(
      controller: _vScroll,
      padding: const EdgeInsets.all(12),
      itemCount: _pagedRows.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, idx) {
        final row = _pagedRows[idx];
        final isPay = _kind == PaymentInvoiceKind.payment;
        final secondaryBadge = isPay
            ? _payAccountBadge(row.payAccountType)
            : _invoiceIssueBadge(row.issueStatus);
        return Material(
          color: DunesColors.resolve(
            context,
            const Color(0xFFFBFBFE),
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => unawaited(_openDetail(row)),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    _line,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isPay)
                        InkWell(
                          onTap: () => _copyText('审批编号', row.displayId),
                          child: Text(
                            row.displayId,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _themePurple,
                            ),
                          ),
                        ),
                      if (isPay) const SizedBox(width: 8),
                      Text(
                        _dateLabel(row.createdAt),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: DunesColors.resolve(context, DunesColors.text3),
                        ),
                      ),
                      const Spacer(),
                      _approvalStatusBadge(row.status),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    row.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.text),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '发起人：${row.createdByName.isEmpty ? '—' : row.createdByName}',
                        style: TextStyle(
                          fontSize: 12,
                          color: DunesColors.resolve(context, DunesColors.text2),
                        ),
                      ),
                      secondaryBadge,
                      if (isPay) _returnedInvoiceBadge(row),
                    ],
                  ),
                  if (row.purpose.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      row.purpose.replaceAll('\n', ' '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text3),
                      ),
                    ),
                  ],
                  if (isPay && row.payeeAccount.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: () => _copyText('收款账户', row.payeeAccount),
                      child: Text(
                        '收款：${row.payeeAccount.replaceAll('\n', ' ')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: DunesColors.resolve(context, DunesColors.text2),
                        ),
                      ),
                    ),
                  ] else if (!isPay && row.counterparty.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '客户/推广商：${row.counterparty}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: DunesColors.resolve(context, DunesColors.text2),
                      ),
                    ),
                  ],
                  const Divider(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              formatPaymentInvoiceMoney(row.appliedAmount),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text,
                                ),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (!isPay)
                              InkWell(
                                onTap: _savingId == row.id
                                    ? null
                                    : () => unawaited(_editIssued(row)),
                                child: Text(
                                  '已开 ${formatPaymentInvoiceMoney(row.issuedAmount)} · 未开 ${formatPaymentInvoiceMoney(row.unissuedAmount)}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: _themePurple,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => unawaited(_openDetail(row)),
                        style: _actionButtonStyle(_themePurple),
                        child: const Text('查看'),
                      ),
                      TextButton(
                        onPressed: () => unawaited(_printRow(row)),
                        style: _actionButtonStyle(
                          DunesColors.resolve(context, DunesColors.text2),
                        ),
                        child: const Text('打印'),
                      ),
                      if (!isPay && row.invoiceOpen)
                        TextButton(
                          onPressed: _savingId == row.id
                              ? null
                              : () => unawaited(_completeInvoice(row)),
                          style: _actionButtonStyle(_themePurple),
                          child: Text(_savingId == row.id ? '保存中' : '完结'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _ledgerLine({
    required List<Widget> cells,
    required Widget action,
    Color? color,
    double minHeight = 52,
  }) {
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          color,
          role: DunesColorRole.surface,
        ),
        border: Border(
          bottom: BorderSide(
            color: DunesColors.resolve(
              context,
              _line,
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _dataCols.length; i++)
              _cellBox(_dataCols[i], cells[i]),
            SizedBox(
              width: _actionWidth,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
                child: Align(alignment: Alignment.topLeft, child: action),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cellBox(_LedgerCol col, Widget child) {
    final padded = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Align(alignment: Alignment.topLeft, child: child),
    );
    if (col.flex != null) {
      return Expanded(flex: col.flex!, child: padded);
    }
    return SizedBox(width: col.width, child: padded);
  }

  Widget _dataRow(PaymentInvoiceRow row, {bool zebra = false}) {
    final values = _kind == PaymentInvoiceKind.payment
        ? [
            row.displayId,
            _dateLabel(row.createdAt),
            row.title,
            row.createdByName.isEmpty ? '—' : row.createdByName,
            row.purpose.isEmpty ? '—' : row.purpose.replaceAll('\n', ' '),
            row.payeeAccount.isEmpty
                ? '—'
                : row.payeeAccount.replaceAll('\n', ' '),
            formatPaymentInvoiceMoney(row.appliedAmount),
            row.payAccountType.isEmpty ? '未标明' : row.payAccountType,
            paymentInvoiceStatusLabel(row.status),
            _returnedInvoiceLabel(row),
          ]
        : [
            _dateLabel(row.createdAt),
            row.title,
            row.createdByName.isEmpty ? '—' : row.createdByName,
            row.purpose.isEmpty ? '—' : row.purpose.replaceAll('\n', ' '),
            row.counterparty.isEmpty ? '—' : row.counterparty,
            paymentInvoiceStatusLabel(row.status),
            formatPaymentInvoiceMoney(row.appliedAmount),
            formatPaymentInvoiceMoney(row.issuedAmount),
            formatPaymentInvoiceMoney(row.unissuedAmount),
            invoiceIssueStatusLabel(row.issueStatus),
          ];

    Widget cellWidget(int i) {
      final colTitle = _dataCols[i].title;
      if (colTitle == '已开金额') {
        return InkWell(
          onTap: _savingId == row.id
              ? null
              : () => unawaited(_editIssued(row)),
          child: Text(
            values[i],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: DunesColors.resolveNullable(context, _themePurple),
              decoration: TextDecoration.underline,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );
      }
      if (colTitle == '审批状态') {
        return _approvalStatusBadge(row.status);
      }
      if (colTitle == '账户类型') {
        return _payAccountBadge(row.payAccountType);
      }
      if (colTitle == '回票附件') {
        return _returnedInvoiceBadge(row);
      }
      if (colTitle == '开票状态') {
        return _invoiceIssueBadge(row.issueStatus);
      }
      if (colTitle == '审批编号') {
        return InkWell(
          onTap: () => _copyText('审批编号', row.displayId),
          child: Text(
            values[i],
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: _themePurple,
            ),
          ),
        );
      }
      if (colTitle == '收款账户') {
        return InkWell(
          onTap: () => _copyText('收款账户', row.payeeAccount),
          child: Text(
            values[i],
            maxLines: _dataCols[i].maxLines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: DunesColors.resolve(context, DunesColors.text),
            ),
          ),
        );
      }
      final isMoney = colTitle == '申请金额' || colTitle == '未开金额';
      return Text(
        values[i],
        maxLines: _dataCols[i].maxLines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          height: 1.45,
          fontWeight: isMoney ? FontWeight.w700 : FontWeight.w400,
          color: DunesColors.resolve(context, DunesColors.text),
          fontFeatures: isMoney ? const [FontFeature.tabularFigures()] : null,
        ),
      );
    }

    return Material(
      color: zebra
          ? DunesColors.resolve(
              context,
              const Color(0xFFFAFAFD),
              role: DunesColorRole.surface,
            )
          : Colors.transparent,
      child: InkWell(
        hoverColor: _themePurple.withValues(alpha: 0.04),
        onTap: () => unawaited(_openDetail(row)),
        child: _ledgerLine(
          cells: [for (var i = 0; i < _dataCols.length; i++) cellWidget(i)],
          action: Wrap(
            spacing: 0,
            children: [
              TextButton(
                onPressed: () => unawaited(_openDetail(row)),
                style: _actionButtonStyle(
                  DunesColors.resolve(context, _themePurple),
                ),
                child: const Text('查看'),
              ),
              TextButton(
                onPressed: () => unawaited(_printRow(row)),
                style: _actionButtonStyle(
                  DunesColors.resolve(context, DunesColors.text2),
                ),
                child: const Text('打印'),
              ),
              if (_kind == PaymentInvoiceKind.invoice && row.invoiceOpen)
                TextButton(
                  onPressed: _savingId == row.id
                      ? null
                      : () => unawaited(_completeInvoice(row)),
                  style: _actionButtonStyle(
                    DunesColors.resolve(context, _themePurple),
                  ),
                  child: Text(_savingId == row.id ? '保存中' : '完结'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _approvalStatusBadge(String status) {
    final label = paymentInvoiceStatusLabel(status);
    final upper = status.toUpperCase();
    final color = switch (upper) {
      'APPROVED' || 'DONE' || 'COMPLETED' => const Color(0xFF1F9D68),
      'REJECTED' || 'VOID' || 'WITHDRAWN' => const Color(0xFFD14343),
      _ => _themePurple,
    };
    return _StatusPill(label: label, color: color);
  }

  Widget _payAccountBadge(String payType) {
    final clean = payType.trim().isEmpty ? '未标明' : payType.trim();
    final color = switch (clean) {
      '对公' => const Color(0xFF2B6CB0),
      '对私' => const Color(0xFFD9822B),
      _ => const Color(0xFF6B7280),
    };
    return _StatusPill(label: clean, color: color);
  }

  Widget _returnedInvoiceBadge(PaymentInvoiceRow row) {
    final label = _returnedInvoiceLabel(row);
    final color = switch (label) {
      '已上传回票' => const Color(0xFF1F9D68),
      '已有票据' => const Color(0xFF2B6CB0),
      _ => const Color(0xFF6B7280),
    };
    return _StatusPill(label: label, color: color);
  }

  Widget _invoiceIssueBadge(InvoiceIssueStatus issueStatus) {
    final label = invoiceIssueStatusLabel(issueStatus);
    final color = switch (issueStatus) {
      InvoiceIssueStatus.completed => const Color(0xFF1F9D68),
      InvoiceIssueStatus.partial => const Color(0xFFD9822B),
      InvoiceIssueStatus.unissued => const Color(0xFF6B7280),
    };
    return _StatusPill(label: label, color: color);
  }

  String _returnedInvoiceLabel(PaymentInvoiceRow row) {
    final returned = row.formValues['returnedInvoice'];
    final initial = row.formValues['invoiceOrReceipt'];
    bool hasFile(dynamic value) {
      if (value is List) return value.isNotEmpty;
      if (value is Map) return value.isNotEmpty;
      return value is String && value.trim().isNotEmpty;
    }

    if (hasFile(returned)) return '已上传回票';
    if (hasFile(initial)) return '已有票据';
    return '未记录';
  }

  ButtonStyle _actionButtonStyle(Color color) {
    return TextButton.styleFrom(
      foregroundColor: color,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  Widget _buildPager() {
    final page = _page.clamp(1, _totalPages);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: DunesColors.resolve(
              context,
              _line,
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: Row(
        children: [
          Text(
            '共 $_totalCount 条 · 每页 $_pageSize 条',
            style: TextStyle(
              fontSize: 12,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: page <= 1 ? null : () => _goPage(page - 1),
            child: const Text('上一页'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '$page / $_totalPages',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text),
              ),
            ),
          ),
          TextButton(
            onPressed: page >= _totalPages ? null : () => _goPage(page + 1),
            child: const Text('下一页'),
          ),
        ],
      ),
    );
  }

  void _goPage(int page) {
    if (page == _page) return;
    setState(() => _page = page);
    if (_vScroll.hasClients) _vScroll.jumpTo(0);
    unawaited(_load(resetPage: false));
  }

  String _dateLabel(DateTime? value) {
    if (value == null) return '—';
    final local = value.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}

class _LedgerCol {
  const _LedgerCol(this.title, {this.width, this.flex, this.maxLines = 1});
  final String title;
  final double? width;
  final int? flex;
  final int maxLines;
}

class _SegmentedKindBar extends StatelessWidget {
  const _SegmentedKindBar({required this.tab, required this.onSelect});

  final int tab;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final bg = DunesColors.resolve(
      context,
      const Color(0xFFEEEAF7),
      role: DunesColorRole.surface,
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            _line,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in const [(0, '付款审批'), (1, '发票审批')])
            GestureDetector(
              onTap: () => onSelect(entry.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: tab == entry.$1 ? _themePurple : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  entry.$2,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tab == entry.$1
                        ? Colors.white
                        : DunesColors.resolve(context, DunesColors.text2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
