import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/dunes_month_picker.dart';
import '../auth/auth_session.dart';
import '../conversation/conversation_picker_sheet.dart';
import '../conversation/conversation_service.dart';
import '../profile/work_profile_controls.dart';
import '../shell/dunes_toast.dart';
import 'payroll_report_service.dart';
import 'payroll_report_share_card.dart';

const _payrollAccent = Color(0xFF7B5CD8);
const _identityTokens = [
  '姓名',
  '人员',
  '员工',
  '工号',
  '电话',
  '手机',
  '部门',
  '中心',
  '组织',
  '团队',
  '岗位',
  '职级',
  '身份证',
  '证件',
  '银行',
  '账号',
  '卡号',
  '账户',
  '邮箱',
  '地址',
  '序号',
  '日期',
  '入职',
  '离职',
];
const _costTokens = [
  '人工成本',
  '人力成本',
  '总成本',
  '成本项',
  '成本',
  '工资',
  '薪资',
  '薪酬',
  '实发',
  '应发',
  '社保',
  '公积金',
  '奖金',
  '补贴',
  '津贴',
];

class _PayrollPersonCost {
  const _PayrollPersonCost({
    required this.name,
    required this.department,
    required this.primaryLabel,
    required this.primaryAmount,
    required this.context,
    required this.costItems,
  });

  final String name;
  final String department;
  final String primaryLabel;
  final num? primaryAmount;
  final List<String> context;
  final List<({String label, String value})> costItems;

  String get departmentLabel => department.isEmpty ? '未分配部门' : department;
}

bool _matchesAny(String value, List<String> tokens) =>
    tokens.any((token) => value.contains(token));

bool _isSummaryLabel(String value) {
  final text = value.trim().toLowerCase().replaceAll(
    RegExp(r'[\s\[\]【】()（）<>《》·.\-_/\\:：]+'),
    '',
  );
  if (text.isEmpty) return false;
  const tokens = ['合计', '总计', '小计', '汇总', 'total', 'sum', 'grandtotal'];
  return tokens.any((token) => text == token || text.contains(token));
}

bool _isSummaryRow(PayrollReportTable table, Map<String, dynamic> row) {
  final nameColumn = _firstOrNull(
    table.columns.where(
      (column) => _matchesAny(column.name, ['姓名', '人员', '员工']),
    ),
  );
  final keys = <String>[
    if (nameColumn != null) nameColumn.key,
    if (table.columns.isNotEmpty) table.columns.first.key,
  ];
  return keys.any((key) => _isSummaryLabel('${row[key] ?? ''}'));
}

List<_PayrollPersonCost> _visiblePeople(PayrollReportTable table) {
  return [
    for (var index = 0; index < table.rows.length; index++)
      if (!_isSummaryRow(table, table.rows[index]))
        _toPersonCost(table, table.rows[index], index),
  ].where((person) => !_isSummaryLabel(person.name)).toList(growable: false);
}

void _sortPeople(List<_PayrollPersonCost> people, {required bool descending}) {
  people.sort((a, b) {
    final cmp = (b.primaryAmount ?? 0).compareTo(a.primaryAmount ?? 0);
    if (cmp != 0) return descending ? cmp : -cmp;
    return a.name.compareTo(b.name);
  });
}

T? _firstOrNull<T>(Iterable<T> values) => values.isEmpty ? null : values.first;

bool _looksLikeIdentifier(String raw) =>
    RegExp(r'^\d{11,}$').hasMatch(raw.replaceAll(RegExp(r'[Xx]$'), ''));

num? _asAmount(dynamic value) {
  if (value is num) {
    if (value.abs() >= 10000000000) return null;
    return value;
  }
  final raw = '${value ?? ''}'
      .replaceAll(',', '')
      .replaceAll('¥', '')
      .replaceAll('￥', '')
      .trim();
  if (raw.isEmpty || _looksLikeIdentifier(raw)) return null;
  return num.tryParse(raw);
}

bool _isCostColumn(String name) =>
    _matchesAny(name, _costTokens) && !_matchesAny(name, _identityTokens);

int _primaryRank(String name, num? amount) {
  if (name.contains('人工成本') || name.contains('人力成本')) return 0;
  if (name.contains('总成本')) return 1;
  if (name.contains('实发')) return 2;
  if (name.contains('应发')) return 3;
  if (name.contains('成本项合计') || name.contains('成本合计')) {
    return amount == null || amount == 0 ? 80 : 4;
  }
  if (name.contains('工资') || name.contains('薪资') || name.contains('薪酬')) {
    return 5;
  }
  if (name.contains('成本')) return 6;
  return 10;
}

String _formatAmount(num? amount) {
  if (amount == null) return '—';
  final text = amount.toStringAsFixed(2);
  final parts = text.split('.');
  final whole = parts.first;
  final negative = whole.startsWith('-');
  final digits = negative ? whole.substring(1) : whole;
  final grouped = digits.replaceAllMapped(
    RegExp(r'(?<!^)(?=(\d{3})+$)'),
    (_) => ',',
  );
  return '${negative ? '-' : ''}¥$grouped.${parts.last}';
}

_PayrollPersonCost _toPersonCost(
  PayrollReportTable table,
  Map<String, dynamic> row,
  int index,
) {
  final columns = table.columns;
  final nameColumn = _firstOrNull(
    columns.where((column) => _matchesAny(column.name, ['姓名', '人员', '员工'])),
  );
  final name = '${nameColumn == null ? '' : row[nameColumn.key] ?? ''}'.trim();
  final costColumns = columns
      .where((column) => _isCostColumn(column.name))
      .toList(growable: false);
  PayrollReportColumn? primaryColumn;
  if (costColumns.isNotEmpty) {
    final ranked = [...costColumns]
      ..sort((a, b) {
        final rankA = _primaryRank(a.name, _asAmount(row[a.key]));
        final rankB = _primaryRank(b.name, _asAmount(row[b.key]));
        return rankA.compareTo(rankB);
      });
    primaryColumn = ranked.first;
  }
  final deptColumn = _firstOrNull(
    columns.where((column) => column.name.contains('部门')),
  );
  final department = '${deptColumn == null ? '' : row[deptColumn.key] ?? ''}'
      .trim();
  final context = columns
      .where(
        (column) => _matchesAny(column.name, ['部门', '中心', '组织', '团队', '岗位']),
      )
      .map((column) => '${row[column.key] ?? ''}'.trim())
      .where((value) => value.isNotEmpty)
      .take(2)
      .toList(growable: false);
  return _PayrollPersonCost(
    name: name.isEmpty ? '员工 ${index + 1}' : name,
    department: department,
    primaryLabel: primaryColumn?.name ?? '人工成本',
    primaryAmount: primaryColumn == null
        ? null
        : _asAmount(row[primaryColumn.key]),
    context: context,
    costItems: costColumns
        .where((column) => column != primaryColumn)
        .map((column) {
          final amount = _asAmount(row[column.key]);
          return (
            label: column.name,
            value: _formatAmount(amount),
            amount: amount,
          );
        })
        .where((item) => item.amount != null && item.amount != 0)
        .take(3)
        .map((item) => (label: item.label, value: item.value))
        .toList(growable: false),
  );
}

class NativePayrollReportPage extends StatefulWidget {
  const NativePayrollReportPage({
    super.key,
    required this.session,
    this.service,
    this.saveExport,
    this.now,
  });
  final AuthSession session;
  final PayrollReportService? service;
  final Future<void> Function(Uint8List bytes, String name)? saveExport;
  final DateTime? now;

  @override
  State<NativePayrollReportPage> createState() =>
      _NativePayrollReportPageState();
}

class _NativePayrollReportPageState extends State<NativePayrollReportPage> {
  late final PayrollReportService _service;
  final _keyword = TextEditingController();
  Timer? _debounce;
  late DateTime _month;
  bool _loadingSheets = true;
  bool _loadingRows = false;
  bool _busy = false;
  String? _error;
  List<PayrollReportSheet> _sheets = const [];
  PayrollReportSheet? _selected;
  PayrollReportTable? _table;
  bool _listView = false;
  bool _groupByDept = true;
  bool _masked = false;

  String _displayAmount(num? amount) => _masked ? '¥****' : _formatAmount(amount);
  bool _sortDesc = true;
  String? _departmentFilter;

  String get _yearmo =>
      '${_month.year.toString().padLeft(4, '0')}${_month.month.toString().padLeft(2, '0')}';
  String get _monthLabel => '${_month.year}年${_month.month}月';

  DateTime get _firstMonth {
    final now = widget.now ?? DateTime.now();
    return DateTime(now.year - 5, 1);
  }

  DateTime get _lastMonth {
    final now = widget.now ?? DateTime.now();
    return DateTime(now.year, now.month);
  }

  bool get _monthLocked => _busy || _loadingSheets;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? PayrollReportService(session: widget.session);
    final now = widget.now ?? DateTime.now();
    _month = DateTime(now.year, now.month - 1);
    _keyword.addListener(_onKeywordChanged);
    unawaited(_loadSheets());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _keyword.dispose();
    super.dispose();
  }

  void _onKeywordChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      if (_selected != null) unawaited(_loadRows());
    });
  }

  Future<void> _loadSheets() async {
    setState(() {
      _loadingSheets = true;
      _error = null;
      _table = null;
    });
    try {
      final sheets = await _service.listSheets(_yearmo);
      if (!mounted) return;
      PayrollReportSheet? preferred;
      for (final sheet in sheets) {
        if (sheet.name.contains('工资报表')) {
          preferred = sheet;
          break;
        }
      }
      setState(() {
        _sheets = sheets;
        _selected = preferred ?? (sheets.isEmpty ? null : sheets.first);
        _loadingSheets = false;
      });
      if (_selected != null) await _loadRows();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(error, fallback: '加载用工成本失败');
        _loadingSheets = false;
      });
    }
  }

  Future<void> _loadRows() async {
    final sheet = _selected;
    if (sheet == null) return;
    setState(() {
      _loadingRows = true;
      _error = null;
    });
    try {
      final table = await _service.fetchRows(
        yearmo: _yearmo,
        sheet: sheet,
        q: _keyword.text,
      );
      if (!mounted || sheet != _selected) return;
      setState(() {
        _table = table;
        _loadingRows = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorText(error, fallback: '加载工资明细失败');
        _loadingRows = false;
      });
    }
  }

  Future<void> _pickMonth() async {
    final picked = await showDunesMonthPicker(
      context: context,
      initialMonth: _month,
      firstMonth: _firstMonth,
      lastMonth: _lastMonth,
      title: '选择工资月份',
      accent: _payrollAccent,
    );
    if (picked == null || !mounted) return;
    setState(() => _month = DateTime(picked.year, picked.month));
    await _loadSheets();
  }

  Future<void> _shiftMonth(int delta) async {
    if (_monthLocked) return;
    final next = DateTime(_month.year, _month.month + delta);
    if (next.isBefore(_firstMonth) || next.isAfter(_lastMonth)) return;
    setState(() => _month = DateTime(next.year, next.month));
    await _loadSheets();
  }

  Future<bool> _confirm({
    required String title,
    required String content,
    required String confirmLabel,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('payroll-confirm-ok'),
            style: FilledButton.styleFrom(backgroundColor: _payrollAccent),
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _sync() async {
    final confirmed = await _confirm(
      title: '确认同步用工成本？',
      content: '将同步$_monthLabel的最新用工成本数据。',
      confirmLabel: '确认同步',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.sync(_yearmo);
      if (!mounted) return;
      showDunesToast(context, '$_monthLabel 用工成本已同步');
      await _loadSheets();
    } catch (error) {
      if (mounted) {
        showDunesToast(
          context,
          friendlyErrorText(error, fallback: '同步失败'),
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    final sheet = _selected;
    if (sheet == null) return;
    final confirmed = await _confirm(
      title: '确认导出用工成本？',
      content: '将导出$_monthLabel「${sheet.name}」的当前查询结果（Excel）。',
      confirmLabel: '确认导出',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final bytes = await _service.export(
        yearmo: _yearmo,
        sheet: sheet,
        q: _keyword.text,
      );
      final name = '用工成本-$_yearmo-${sheet.name}.xlsx';
      if (widget.saveExport != null) {
        await widget.saveExport!(bytes, name);
      } else {
        final location = await getSaveLocation(
          suggestedName: name,
          acceptedTypeGroups: const [
            XTypeGroup(label: 'Excel', extensions: ['xlsx']),
          ],
        );
        if (location == null) return;
        await XFile.fromData(
          bytes,
          name: name,
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ).saveTo(location.path);
      }
      if (mounted) showDunesToast(context, '已导出 ${sheet.name}');
    } catch (error) {
      if (mounted) {
        showDunesToast(
          context,
          friendlyErrorText(error, fallback: '导出失败'),
          kind: DunesToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: DunesColors.resolve(
        context,
        const Color(0xFFF8F5FC),
        role: DunesColorRole.surface,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                WorkProfileMonthBar(
                  label: _monthLabel,
                  canPrev:
                      DateTime(
                        _month.year,
                        _month.month - 1,
                      ).compareTo(_firstMonth) >=
                      0,
                  canNext:
                      DateTime(
                        _month.year,
                        _month.month + 1,
                      ).compareTo(_lastMonth) <=
                      0,
                  onPrev: () => unawaited(_shiftMonth(-1)),
                  onNext: () => unawaited(_shiftMonth(1)),
                  onPick: _monthLocked ? () {} : _pickMonth,
                  loading: _busy,
                  monthKey: const Key('payroll-month'),
                  prevKey: const Key('payroll-month-prev'),
                  nextKey: const Key('payroll-month-next'),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _PayrollToolbarChip(
                      key: const Key('payroll-sync'),
                      icon: Icons.sync_rounded,
                      label: '同步',
                      filled: true,
                      onPressed: _busy ? null : () => unawaited(_sync()),
                    ),
                    _PayrollToolbarChip(
                      key: const Key('payroll-export'),
                      icon: Icons.download_outlined,
                      label: '导出',
                      onPressed: _busy || _selected == null
                          ? null
                          : () => unawaited(_export()),
                    ),
                    _PayrollToolbarChip(
                      key: const Key('payroll-group-dept'),
                      label: '按部门',
                      selected: _groupByDept,
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _groupByDept = !_groupByDept;
                              if (!_groupByDept) _departmentFilter = null;
                            }),
                    ),
                    _PayrollToolbarChip(
                      key: const Key('payroll-view-list'),
                      label: '列表',
                      selected: _listView,
                      onPressed: _busy
                          ? null
                          : () => setState(() => _listView = !_listView),
                    ),
                    _PayrollToolbarChip(
                      key: const Key('payroll-sort'),
                      icon: _sortDesc
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                      label: _sortDesc ? '成本高→低' : '成本低→高',
                      onPressed: _busy
                          ? null
                          : () => setState(() => _sortDesc = !_sortDesc),
                    ),
                    if (_busy)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                if (_table != null) ...[
                  const SizedBox(height: 8),
                  _departmentChipBar(_visiblePeople(_table!)),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _keyword,
                  decoration: InputDecoration(
                    hintText: '搜索人员或成本项目',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _keyword.text.trim().isNotEmpty
                        ? IconButton(
                            tooltip: '清空搜索',
                            onPressed: () {
                              _keyword.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: DunesColors.resolve(
                      context,
                      Colors.white,
                      role: DunesColorRole.surface,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: DunesColors.resolve(
                          context,
                          Color(0xFFE6DCF0),
                          role: DunesColorRole.border,
                        ),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: DunesColors.resolve(
                          context,
                          Color(0xFFE6DCF0),
                          role: DunesColorRole.border,
                        ),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: DunesColors.resolve(
                          context,
                          Color(0xFFC2AEE7),
                          role: DunesColorRole.border,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_sheets.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final sheet in _sheets)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _PayrollToolbarChip(
                              label: sheet.name,
                              selected: sheet == _selected,
                              onPressed: _busy
                                  ? null
                                  : () {
                                      setState(() => _selected = sheet);
                                      unawaited(_loadRows());
                                    },
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loadingSheets || _loadingRows) {
      return const Center(child: CircularProgressIndicator());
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
            TextButton(
              onPressed: () => unawaited(_loadSheets()),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_sheets.isEmpty) {
      return Center(
        child: Text(
          '该月暂无用工成本',
          style: TextStyle(
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
        ),
      );
    }
    final table = _table;
    if (table == null || table.rows.isEmpty) {
      return Center(
        child: Text(
          '暂无匹配的工资明细',
          style: TextStyle(
            color: DunesColors.resolve(context, DunesColors.text3),
          ),
        ),
      );
    }
    final people = _visiblePeople(table)
        .where(
          (person) =>
              _departmentFilter == null ||
              person.departmentLabel == _departmentFilter,
        )
        .toList();
    _sortPeople(people, descending: _sortDesc);
    final total = people.fold<num>(
      0,
      (sum, person) => sum + (person.primaryAmount ?? 0),
    );
    final groups = _groupByDept
        ? _departmentGroups(people)
        : <({String title, List<_PayrollPersonCost> people})>[
            (title: '', people: people),
          ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                child: _costSummary(
                  count: people.length,
                  total: total,
                  label: people.isEmpty ? '人工成本' : people.first.primaryLabel,
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              sliver: SliverToBoxAdapter(
                child: LayoutBuilder(
                  builder: (context, inner) {
                    const gap = 12.0;
                    final cols = _listView
                        ? 1
                        : wide
                        ? (inner.maxWidth >= 900 ? 3 : 2)
                        : 1;
                    final cardWidth =
                        (inner.maxWidth - gap * (cols - 1)) / cols;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final group in groups) ...[
                          if (group.title.isNotEmpty)
                            _departmentHeader(group.people),
                          if (_listView)
                            Column(
                              children: [
                                for (final person in group.people)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: _personCostRow(person),
                                  ),
                              ],
                            )
                          else
                            Wrap(
                              spacing: gap,
                              runSpacing: gap,
                              children: [
                                for (final person in group.people)
                                  SizedBox(
                                    width: cardWidth,
                                    child: _personCostCard(person),
                                  ),
                              ],
                            ),
                          if (group.title.isNotEmpty)
                            const SizedBox(height: 16),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _departmentChipBar(List<_PayrollPersonCost> people) {
    final counts = <String, int>{};
    for (final p in people) {
      counts[p.departmentLabel] = (counts[p.departmentLabel] ?? 0) + 1;
    }
    final departments = counts.keys.toList()..sort();
    if (_departmentFilter != null && !departments.contains(_departmentFilter)) {
      _departmentFilter = null;
    }
    if (departments.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _deptFilterChip(
            label: '全部部门 (${people.length})',
            selected: _departmentFilter == null,
            onTap: () => setState(() => _departmentFilter = null),
          ),
          for (final dept in departments) ...[
            const SizedBox(width: 6),
            _deptFilterChip(
              label: '$dept (${counts[dept]})',
              selected: _departmentFilter == dept,
              onTap: () => setState(
                () => _departmentFilter = _departmentFilter == dept ? null : dept,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _deptFilterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      selected: selected,
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selectedColor: _payrollAccent.withValues(alpha: 0.16),
      onSelected: (_) => onTap(),
    );
  }

  // ignore: unused_element
  Widget _departmentPicker(List<_PayrollPersonCost> people) {
    final departments =
        people.map((person) => person.departmentLabel).toSet().toList()..sort();
    if (_departmentFilter != null && !departments.contains(_departmentFilter)) {
      _departmentFilter = null;
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 220, maxWidth: 360),
        child: DropdownButtonFormField<String?>(
          value: _departmentFilter,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: '部门筛选',
            isDense: true,
            filled: true,
            fillColor: DunesColors.resolve(
              context,
              Colors.white,
              role: DunesColorRole.surface,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: DunesColors.resolve(
                  context,
                  Color(0xFFE6DCF0),
                  role: DunesColorRole.border,
                ),
              ),
            ),
          ),
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('全部部门')),
            for (final department in departments)
              DropdownMenuItem<String?>(
                value: department,
                child: Text(department, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) => setState(() => _departmentFilter = value),
        ),
      ),
    );
  }

  List<({String title, List<_PayrollPersonCost> people})> _departmentGroups(
    List<_PayrollPersonCost> people,
  ) {
    final map = <String, List<_PayrollPersonCost>>{};
    for (final person in people) {
      map.putIfAbsent(person.departmentLabel, () => []).add(person);
    }
    final groups = [
      for (final entry in map.entries) (title: entry.key, people: entry.value),
    ];
    groups.sort((a, b) {
      final totalA = a.people.fold<num>(
        0,
        (sum, person) => sum + (person.primaryAmount ?? 0),
      );
      final totalB = b.people.fold<num>(
        0,
        (sum, person) => sum + (person.primaryAmount ?? 0),
      );
      final cmp = totalB.compareTo(totalA);
      if (cmp != 0) return _sortDesc ? cmp : -cmp;
      return a.title.compareTo(b.title);
    });
    return groups;
  }

  Widget _departmentHeader(List<_PayrollPersonCost> people) {
    final total = people.fold<num>(
      0,
      (sum, person) => sum + (person.primaryAmount ?? 0),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              people.first.departmentLabel,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            '${people.length} 人 · ${_displayAmount(total)}',
            style: TextStyle(
              color: DunesColors.resolve(context, DunesColors.text2),
              fontSize: 12,
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: '转发部门报表',
            visualDensity: VisualDensity.compact,
            onPressed: _busy
                ? null
                : () => unawaited(
                    _forwardPayrollShare(
                      kind: 'department',
                      department: people.first.departmentLabel,
                    ),
                  ),
            icon: Icon(
              Icons.forward_to_inbox_outlined,
              size: 19,
              color: DunesColors.resolveNullable(context, _payrollAccent),
            ),
          ),
        ],
      ),
    );
  }

  Widget _personCostRow(_PayrollPersonCost person) {
    return InkWell(
      onTap: () => _showPersonCostDialog(person),
      borderRadius: BorderRadius.circular(12),
      child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
            const Color(0xFFE6DCF0),
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (person.departmentLabel.isNotEmpty)
                  Text(
                    person.departmentLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: DunesColors.resolve(context, DunesColors.text3),
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _displayAmount(person.primaryAmount),
                style: TextStyle(
                  color: DunesColors.resolveNullable(context, _payrollAccent),
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                person.primaryLabel,
                style: TextStyle(
                  color: DunesColors.resolve(context, DunesColors.text3),
                  fontSize: 11,
                ),
              ),
            ],
          ),
          IconButton(
            tooltip: '转发个人报表',
            visualDensity: VisualDensity.compact,
            onPressed: _busy
                ? null
                : () => unawaited(
                    _forwardPayrollShare(
                      kind: 'person',
                      department: person.departmentLabel,
                      personName: person.name,
                    ),
                  ),
            icon: Icon(
              Icons.forward_to_inbox_outlined,
              size: 19,
              color: DunesColors.resolveNullable(context, _payrollAccent),
            ),
          ),
        ],
      ),
      ),
    );
  }

  void _showPersonCostDialog(_PayrollPersonCost person) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            person.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${person.departmentLabel} · ${person.primaryLabel}',
                            style: TextStyle(
                              fontSize: 12,
                              color: DunesColors.resolve(
                                dialogCtx,
                                DunesColors.text3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _displayAmount(person.primaryAmount),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _payrollAccent,
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                if (person.context.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final ctxText in person.context)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _payrollAccent.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            ctxText,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: _payrollAccent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const Divider(height: 20),
                if (person.costItems.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        '暂无细分成本项',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: person.costItems.length,
                      separatorBuilder: (_, _) => const Divider(height: 12),
                      itemBuilder: (_, idx) {
                        final item = person.costItems[idx];
                        return Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.label,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Text(
                              _masked ? '****' : item.value,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () {
                              Navigator.of(dialogCtx).pop();
                              unawaited(
                                _forwardPayrollShare(
                                  kind: 'person',
                                  personName: person.name,
                                  department: person.departmentLabel,
                                ),
                              );
                            },
                      icon: const Icon(
                        Icons.forward_to_inbox_outlined,
                        size: 16,
                      ),
                      label: const Text('转发个人报表'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _payrollAccent,
                      ),
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _costSummary({
    required int count,
    required num total,
    required String label,
  }) {
    final avg = count > 0 ? total / count : 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF282048), Color(0xFF5D46A8)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.groups_2_outlined,
            color: Colors.white,
            size: 26,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _departmentFilter == null
                      ? '本月人力成本总览'
                      : '${_departmentFilter!} · 人力成本',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _displayAmount(total),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$count 人 · 人均 ${_displayAmount(avg)} · $label',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.82),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _masked ? '显示金额' : '脱敏隐藏金额',
            onPressed: () => setState(() => _masked = !_masked),
            icon: Icon(
              _masked ? Icons.visibility_off_outlined : Icons.visibility_outlined,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _personCostCard(_PayrollPersonCost person) {
    return InkWell(
      onTap: () => _showPersonCostDialog(person),
      borderRadius: BorderRadius.circular(16),
      child: Container(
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
            const Color(0xFFE6DCF0),
            role: DunesColorRole.border,
          ),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D6B5882),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: DunesColors.resolve(
                  context,
                  _payrollAccent,
                  role: DunesColorRole.surface,
                ).withValues(alpha: 0.12),
                foregroundColor: _payrollAccent,
                child: Text(
                  person.name.substring(0, 1),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (person.context.isNotEmpty)
                      Text(
                        person.context.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '转发个人报表',
                visualDensity: VisualDensity.compact,
                onPressed: _busy
                    ? null
                    : () => unawaited(
                        _forwardPayrollShare(
                          kind: 'person',
                          department: person.departmentLabel,
                          personName: person.name,
                        ),
                      ),
                icon: Icon(
                  Icons.forward_to_inbox_outlined,
                  size: 19,
                  color: DunesColors.resolveNullable(context, _payrollAccent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            person.primaryLabel,
            style: TextStyle(
              color: DunesColors.resolve(context, DunesColors.text3),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            _displayAmount(person.primaryAmount),
            style: TextStyle(
              color: DunesColors.resolveNullable(context, _payrollAccent),
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (person.costItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(
              height: 1,
              color: DunesColors.resolve(
                context,
                Color(0xFFEAF0F1),
                role: DunesColorRole.border,
              ),
            ),
            const SizedBox(height: 10),
            for (final item in person.costItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${item.label} ${_masked ? '****' : item.value}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: DunesColors.resolve(context, DunesColors.text2),
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ],
      ),
      ),
    );
  }

  Future<void> _forwardPayrollShare({
    required String kind,
    required String department,
    String personName = '',
  }) async {
    final sheet = _selected;
    if (sheet == null) return;
    final conversations = ConversationService(session: widget.session);
    final conversationId = await showConversationPickerSheet(
      context: context,
      service: conversations,
      title: kind == 'person' ? '转发个人用工成本' : '转发部门用工成本',
    );
    if (conversationId == null || conversationId <= 0 || !mounted) return;

    setState(() => _busy = true);
    String? shareRef;
    Object? failure;
    try {
      final normalizedDepartment = department == '未分配部门' ? '' : department;
      final metadata = await _service.createShare(
        yearmo: _yearmo,
        sheet: sheet,
        kind: kind,
        department: normalizedDepartment,
        personName: personName,
      );
      shareRef = '${metadata['shareRef'] ?? ''}';
      if (shareRef.isEmpty) throw Exception('工资名片创建失败');
      final card = PayrollReportShareCardData(
        shareRef: shareRef,
        yearmo: _yearmo,
        kind: kind,
        department: normalizedDepartment,
        personName: personName,
        sheetName: '${metadata['sheetName'] ?? sheet.name}',
        rowCount: int.tryParse('${metadata['rowCount'] ?? 0}') ?? 0,
      );
      final scope = kind == 'person' ? '$department $personName' : department;
      final sent = await conversations.sendText(
        conversationId,
        '[用工成本名片] $_monthLabel $scope',
        payload: card.toPayload(),
      );
      if (sent == null || sent.id <= 0) throw Exception('IM 没有返回消息记录');
    } catch (error) {
      failure = error;
      if (shareRef != null) {
        try {
          await _service.revokeShare(shareRef);
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (failure == null) {
      showDunesToast(context, '用工成本名片已转发；完整金额仅对有工资报表权限的人开放');
    } else {
      showDunesToast(
        context,
        '转发失败：${friendlyErrorText(failure, fallback: '请稍后重试')}',
        kind: DunesToastKind.error,
      );
    }
  }
}

class _PayrollToolbarChip extends StatelessWidget {
  const _PayrollToolbarChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.filled = false,
    required this.onPressed,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final bool filled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final Color background;
    final Color foreground;
    final Color border;
    if (filled) {
      background = enabled
          ? DunesColors.resolve(
              context,
              _payrollAccent,
              role: DunesColorRole.surface,
            )
          : DunesColors.resolve(
              context,
              _payrollAccent,
              role: DunesColorRole.surface,
            ).withValues(alpha: 0.4);
      foreground = DunesColors.resolve(context, Colors.white);
      border = background;
    } else if (selected) {
      background = DunesColors.resolve(
        context,
        const Color(0xFFF6F0FC),
        role: DunesColorRole.surface,
      );
      foreground = DunesColors.resolve(context, const Color(0xFF6B46A8));
      border = DunesColors.resolve(
        context,
        const Color(0xFFD2BBE8),
        role: DunesColorRole.border,
      );
    } else {
      background = DunesColors.resolve(
        context,
        Colors.white,
        role: DunesColorRole.surface,
      );
      foreground = DunesColors.resolve(context, const Color(0xFF5D536B));
      border = DunesColors.resolve(
        context,
        const Color(0xFFE6DCF0),
        role: DunesColorRole.border,
      );
    }
    return Material(
      color: DunesColors.resolveNullable(
        context,
        background,
        role: DunesColorRole.surface,
      ),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onPressed,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color: DunesColors.resolveNullable(context, foreground),
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected || filled
                      ? FontWeight.w700
                      : FontWeight.w600,
                  color: DunesColors.resolveNullable(context, foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
