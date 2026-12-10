import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/dunes_month_picker.dart';
import '../auth/auth_session.dart';
import 'payroll_report_service.dart';
import 'payroll_time.dart';
import 'payslip_amount_details.dart';

class EmployeePayrollPage extends StatefulWidget {
  const EmployeePayrollPage({super.key, required this.session});
  final AuthSession session;
  @override
  State<EmployeePayrollPage> createState() => _EmployeePayrollPageState();
}

class _EmployeePayrollPageState extends State<EmployeePayrollPage> {
  late final _service = PayslipService(widget.session);
  final _person = TextEditingController();
  final _scroll = ScrollController();
  bool _loadingMore = false;
  String? _moreError;
  final _department = TextEditingController();
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Timer? _debounce;
  Timer? _poll;
  int _tab = 0, _page = 1, _total = 0, _request = 0;
  bool _loading = true, _uploading = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_tab == 2 &&
          !_loading &&
          !_loadingMore &&
          _rows.any((row) => row['status'] == 'queued')) {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _debounce?.cancel();
    _scroll.dispose();
    _person.dispose();
    _department.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.hasClients &&
        _scroll.position.extentAfter < 240 &&
        !_loading &&
        !_loadingMore &&
        _moreError == null &&
        _rows.length < _total) {
      _load(append: true);
    }
  }

  Future<void> _load({bool silent = false, bool append = false}) async {
    if (append && (_loading || _loadingMore || _rows.length >= _total)) return;
    final request = ++_request;
    final lastPage = append
        ? _page + 1
        : silent
        ? _page
        : 1;
    setState(() {
      if (append) {
        _loadingMore = true;
      } else if (!silent) {
        _loading = true;
        _loadingMore = false;
      }
      _moreError = null;
      _error = null;
    });
    if (!append && !silent && _scroll.hasClients) _scroll.jumpTo(0);
    try {
      final fetched = <Map<String, dynamic>>[];
      var total = 0;
      for (var page = append ? lastPage : 1; page <= lastPage; page++) {
        final result = _tab == 2
            ? await _service.importJobs(page)
            : await _service.ledger(
                month:
                    '${_month.year}${_month.month.toString().padLeft(2, '0')}',
                kind: _tab == 0 ? 'salary' : 'reward',
                person: _person.text.trim(),
                department: _department.text.trim(),
                page: page,
              );
        if (!mounted || request != _request) return;
        fetched.addAll(
          (result['rows'] as List).map(
            (row) => Map<String, dynamic>.from(row as Map),
          ),
        );
        total = (result['total'] as num).toInt();
      }
      setState(() {
        _rows = append ? [..._rows, ...fetched] : fetched;
        _page = lastPage;
        _total = total;
        _loading = false;
        _loadingMore = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onScroll();
      });
    } catch (error) {
      if (mounted && request == _request) {
        setState(() {
          final message = error.toString().replaceFirst('Exception: ', '');
          if (append) {
            _moreError = message;
          } else {
            _error = message;
          }
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _search(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _page = 1;
      _load();
    });
  }

  Future<void> _import(String kind) async {
    if (_uploading) return;
    setState(() => _uploading = true);
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'Excel', extensions: ['xlsx']),
        ],
      );
      if (file == null || !mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(kind == 'salary' ? '导入工资' : '导入奖惩'),
          content: Text(
            kind == 'salary'
                ? '按文件中的发薪月份和员工匹配。相同员工、月份的工资将覆盖，并保留历史记录。校验有误时整批导入失败，可在导入记录查看原因。'
                : '按奖惩日期和员工匹配到月份。完全相同的奖惩记录会自动跳过。校验有误时整批导入失败，可在导入记录查看原因。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认上传'),
            ),
          ],
        ),
      );
      if (accepted != true) return;
      await _service.queueImport(await file.readAsBytes(), file.name, kind);
      if (mounted) {
        setState(() {
          _tab = 2;
          _page = 1;
        });
        await _load();
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickMonth() async {
    final selected = await showDunesMonthPicker(
      context: context,
      initialMonth: _month,
      firstMonth: DateTime(2000),
      lastMonth: DateTime(DateTime.now().year + 1, 12),
      title: '选择月份',
      accent: DunesColors.brandPurple,
    );
    if (selected != null && mounted) {
      setState(() {
        _month = selected;
        _page = 1;
      });
      _load();
    }
  }

  Widget _record(Map<String, dynamic> row) {
    if (_tab == 2) {
      final result = row['result'] is Map
          ? Map<String, dynamic>.from(row['result'] as Map)
          : <String, dynamic>{};
      final status = switch (row['status']) {
        'done' => '已完成',
        'failed' => '失败',
        _ => '排队／处理中',
      };
      return _recordSurface(
        child: ExpansionTile(
          key: ValueKey(
            '$_tab-${row['id'] ?? row['filename'] ?? row['name']}-${row['date'] ?? ''}',
          ),
          title: Text(
            '${row['kind'] == 'salary' ? '工资' : '奖惩'} · ${row['filename']}',
          ),
          subtitle: Text('$status · ${row['operator']} · ${payrollImportBeijingTime(row['created_at'])}'),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                row['status'] == 'queued'
                    ? '后台导入中，可离开页面后到导入记录查看结果。'
                    : result['error']?.toString() ??
                          '导入 ${result['count'] ?? 0} 条，覆盖 ${result['overwritten'] ?? 0} 条，重复跳过 ${result['duplicates'] ?? 0} 条',
              ),
            ),
          ],
        ),
      );
    }
    if (_tab == 1) {
      final sourceValue = row['amount_text']?.toString() ?? '';
      final amount = sourceValue.isNotEmpty
          ? sourceValue
          : row['amount']?.toString() ?? '—';
      final amountLabel = row['amount'] == null ? amount : '¥$amount';
      return _recordSurface(
        child: ExpansionTile(
          key: ValueKey(
            '$_tab-${row['id'] ?? row['filename'] ?? row['name']}-${row['date'] ?? ''}',
          ),
          title: Text('${row['name']} · ${row['item_name']}'),
          subtitle: Text(
            '${row['department']} · ${row['date']} · ${row['kind']} $amountLabel',
          ),
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText('${row['reason']}'),
            ),
          ],
        ),
      );
    }
    final amounts = Map<String, dynamic>.from(row['amounts'] as Map? ?? {});
    return _recordSurface(
      child: ExpansionTile(
        key: ValueKey('salary-${row['id'] ?? row['name']}-${row['yearmo']}'),
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text('${row['name']}')),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                '实发 ¥${amounts['实发金额'] ?? '—'}',
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: _color(DunesColors.brandPurpleDeep),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text('${row['department']} · ${row['yearmo']}'),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: PayslipAmountDetails(amounts: amounts),
          ),
        ],
      ),
    );
  }

  Color _color(
    Color color, {
    DunesColorRole role = DunesColorRole.foreground,
  }) => DunesColors.resolve(context, color, role: role);

  Widget _recordSurface({required Widget child}) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: _color(Colors.white, role: DunesColorRole.surface),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: _color(const Color(0xFFE6DCF0), role: DunesColorRole.border),
      ),
    ),
    child: Theme(
      data: Theme.of(context).copyWith(
        dividerColor: Colors.transparent,
        expansionTileTheme: ExpansionTileThemeData(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          iconColor: _color(DunesColors.brandPurple),
          collapsedIconColor: _color(const Color(0xFF9A7FB8)),
          textColor: _color(DunesColors.text),
          collapsedTextColor: _color(DunesColors.text),
        ),
        textTheme: Theme.of(context).textTheme.copyWith(
          titleMedium: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
          bodyMedium: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontSize: 12, color: _color(DunesColors.text2)),
        ),
      ),
      child: child,
    ),
  );

  Widget _searchField(
    TextEditingController controller,
    String hint,
    IconData icon,
  ) => TextField(
    controller: controller,
    onChanged: (value) {
      setState(() {});
      _search(value);
    },
    style: const TextStyle(fontSize: 13),
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: _color(const Color(0xFF9D91AD)),
        fontSize: 13,
      ),
      prefixIcon: Icon(icon, size: 18, color: _color(const Color(0xFF9A7FB8))),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: '清空',
              icon: const Icon(Icons.close_rounded, size: 16),
              onPressed: () {
                controller.clear();
                setState(() {});
                _search('');
              },
            ),
      filled: true,
      fillColor: _color(Colors.white, role: DunesColorRole.surface),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: _color(DunesColors.brandPurpleLine)),
      ),
    ),
  );

  Widget _tabs() => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: _color(const Color(0xFFEFE8F5), role: DunesColorRole.surface),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final tab in [(0, '工资'), (1, '奖惩记录'), (2, '导入记录')])
          Flexible(
            child: Material(
              color: _tab == tab.$1
                  ? _color(Colors.white, role: DunesColorRole.surface)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  _debounce?.cancel();
                  setState(() {
                    _tab = tab.$1;
                    _page = 1;
                  });
                  _load();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Text(
                    tab.$2,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: _tab == tab.$1
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: _color(
                        _tab == tab.$1
                            ? DunesColors.brandPurpleDeep
                            : DunesColors.text2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _toolbar(bool compact) {
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: _uploading ? null : () => _import('salary'),
          icon: const Icon(Icons.upload_file_rounded, size: 17),
          label: const Text('导入工资'),
        ),
        OutlinedButton.icon(
          onPressed: _uploading ? null : () => _import('reward'),
          icon: const Icon(Icons.upload_file_rounded, size: 17),
          label: const Text('导入奖惩'),
        ),
        IconButton(
          onPressed: _loading ? null : () => _load(),
          tooltip: '刷新',
          icon: const Icon(Icons.refresh_rounded, size: 20),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _color(const Color(0xFFF6F0FC), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _color(const Color(0xFFE6DCF0), role: DunesColorRole.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (compact) ...[
            _tabs(),
            const SizedBox(height: 10),
            actions,
          ] else
            Row(children: [_tabs(), const Spacer(), actions]),
          ...[
            const SizedBox(height: 12),
            if (_tab == 2)
              SizedBox(
                height: compact ? 104 : 48,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '查看工资与奖惩的导入进度、处理结果和失败原因。\n处理中会自动更新，离开页面不影响导入。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.7,
                      color: _color(DunesColors.text2),
                    ),
                  ),
                ),
              )
            else if (compact) ...[
              _searchField(_person, '搜索姓名或员工编号', Icons.search_rounded),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _searchField(
                      _department,
                      '搜索部门',
                      Icons.apartment_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _monthButton(),
                ],
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _searchField(
                      _person,
                      '搜索姓名或员工编号',
                      Icons.search_rounded,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _searchField(
                      _department,
                      '搜索部门',
                      Icons.apartment_rounded,
                    ),
                  ),
                  const SizedBox(width: 10),
                  _monthButton(),
                ],
              ),
          ],
        ],
      ),
    );
  }

  Widget _monthButton() => TextButton.icon(
    style: TextButton.styleFrom(
      backgroundColor: _color(Colors.white, role: DunesColorRole.surface),
      foregroundColor: _color(DunesColors.brandPurpleDeep),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onPressed: _pickMonth,
    icon: const Icon(Icons.calendar_month_rounded, size: 17),
    label: Text(
      '${_month.year}年${_month.month}月',
      style: const TextStyle(fontSize: 13),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 700;
      final inset = compact ? 12.0 : 20.0;
      return OutlinedButtonTheme(
        data: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: _color(DunesColors.brandPurpleDeep),
            backgroundColor: _color(Colors.white, role: DunesColorRole.surface),
            side: BorderSide(
              color: _color(
                const Color(0xFFE6DCF0),
                role: DunesColorRole.border,
              ),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          ),
        ),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
              child: _toolbar(compact),
            ),
            if (_error != null)
              Padding(
                padding: EdgeInsets.fromLTRB(inset, 10, inset, 0),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(inset + 2, 14, inset + 2, 10),
              child: Row(
                children: [
                  Text(
                    ['工资', '奖惩记录', '导入记录'][_tab],
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: _color(DunesColors.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '共 $_total 条',
                    style: TextStyle(
                      fontSize: 12,
                      color: _color(DunesColors.text3),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '点击展开详情',
                    style: TextStyle(
                      fontSize: 12,
                      color: _color(DunesColors.text3),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _rows.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.receipt_long_outlined,
                            size: 40,
                            color: _color(const Color(0xFFC2AEE7)),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '暂无记录',
                            style: TextStyle(
                              fontSize: 14,
                              color: _color(DunesColors.text2),
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      controller: _scroll,
                      padding: EdgeInsets.fromLTRB(inset, 0, inset, 12),
                      itemCount: _rows.length + 1,
                      separatorBuilder: (_, index) => const SizedBox(height: 8),
                      itemBuilder: (_, index) {
                        if (index < _rows.length) return _record(_rows[index]);
                        return SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Center(
                              child: _moreError != null
                                  ? Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _moreError!,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .error,
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () => _load(append: true),
                                          child: const Text('重试加载'),
                                        ),
                                      ],
                                    )
                                  : _loadingMore
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      _rows.length >= _total
                                          ? '已显示全部记录'
                                          : '下滑加载更多',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: _color(DunesColors.text3),
                                      ),
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      );
    },
  );
}
