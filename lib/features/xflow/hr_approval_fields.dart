import 'package:flutter/material.dart';

import 'xflow_models.dart';
import 'xflow_form_styles.dart';

const hrLaborChangeKey = 'hr-labor-relation-change';

String hrLaborChangeTitle(dynamic value) {
  final raw = (value ?? '').toString().trim();
  final date = DateTime.tryParse(raw);
  if (date == null || date.year < 1 || date.toIso8601String().split('T').first != raw) {
    return '劳动关系变更申请';
  }
  return '${date.year}年${date.month}月员工劳动关系变更申请';
}

bool validLaborChangeCount(dynamic value) {
  final count = int.tryParse((value ?? '').toString().trim(), radix: 10);
  return count != null && count > 0 && count <= 2147483647;
}

String formatLaborChangeEmployeeDepartments(dynamic employees) {
  final list = employees is List
      ? employees.whereType<Map>()
      : employees is Map
      ? [employees]
      : const <Map>[];
  final seen = <String>{};
  final out = <String>[];
  for (final item in list) {
    final dept = (item['dept'] ?? item['departmentName'] ?? '')
        .toString()
        .trim();
    if (dept.isNotEmpty && seen.add(dept)) {
      out.add(dept);
    }
  }
  return out.join('、');
}

/// Keep IDs for known departments, but allow a free-form name for new teams.
class HrSearchField extends StatefulWidget {
  const HrSearchField({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
  });
  final XflowField field;
  final dynamic value;
  final ValueChanged<dynamic> onChanged;
  @override
  State<HrSearchField> createState() => _HrSearchFieldState();
}

class _HrSearchFieldState extends State<HrSearchField> {
  final controller = TextEditingController();
  final focus = FocusNode();
  bool open = false;
  bool get multi => widget.field.type == 'multiSelect';
  List<String> get selected => widget.value is List
      ? (widget.value as List).map((e) => e.toString()).toList()
      : widget.value == null || widget.value == ''
      ? []
      : [widget.value.toString()];
  String label(String id) =>
      widget.field.options.where((o) => o.value == id).firstOrNull?.label ?? id;
  @override
  void initState() {
    super.initState();
    if (!multi && selected.isNotEmpty) controller.text = label(selected.first);
    focus.addListener(_focusChanged);
  }

  void _focusChanged() {
    if (!focus.hasFocus && multi && controller.text.trim().isNotEmpty) {
      commit(controller.text, refocus: false);
    }
    if (mounted) setState(() => open = focus.hasFocus);
  }

  @override
  void didUpdateWidget(HrSearchField old) {
    super.didUpdateWidget(old);
    if (!multi && !focus.hasFocus) {
      final next = selected.isEmpty ? '' : label(selected.first);
      if (controller.text != next) controller.text = next;
    }
  }

  @override
  void dispose() {
    focus.removeListener(_focusChanged);
    focus.dispose();
    controller.dispose();
    super.dispose();
  }

  String normalize(String input) =>
      widget.field.options
          .where((o) => o.label == input.trim())
          .firstOrNull
          ?.value ??
      input.trim();
  void commit(String text, {bool refocus = true}) {
    final v = normalize(text);
    if (v.isEmpty) return;
    if (multi) {
      controller.clear();
      widget.onChanged({...selected, v}.toList());
      if (refocus) focus.requestFocus();
    } else {
      controller.text = label(v);
      widget.onChanged(v);
      focus.unfocus();
    }
    setState(() => open = multi && refocus);
  }

  @override
  Widget build(BuildContext context) {
    final q = controller.text.trim().toLowerCase();
    final options = widget.field.options
        .where(
          (o) =>
              (!multi || !selected.contains(o.value)) &&
              (q.isEmpty ||
                  (!multi &&
                      selected.isNotEmpty &&
                      q == label(selected.first).toLowerCase()) ||
                  o.label.toLowerCase().contains(q)),
        )
        .toList();
    return TextFieldTapRegion(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (multi && selected.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final id in selected)
                  InputChip(
                    label: Text(label(id)),
                    onDeleted: () => widget.onChanged(selected..remove(id)),
                  ),
              ],
            ),
          TextField(
            controller: controller,
            focusNode: focus,
            style: xfInputTextStyle(context: context),
            decoration: InputDecoration(
              hintText: widget.field.placeholder.trim().isNotEmpty
                  ? widget.field.placeholder.trim()
                  : (multi ? '搜索主体或输入名称，回车添加' : '搜索或直接填写'),
              suffixIcon: IconButton(
                icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                onPressed: () {
                  if (open) {
                    focus.unfocus();
                  } else {
                    focus.requestFocus();
                    setState(() => open = true);
                  }
                },
              ),
            ),
            onTap: () {
              if (!multi && !open)
                controller.selection = TextSelection(
                  baseOffset: 0,
                  extentOffset: controller.text.length,
                );
              setState(() => open = true);
            },
            onEditingComplete: () {},
            onSubmitted: commit,
            onChanged: (text) {
              if (!multi) widget.onChanged(normalize(text));
              setState(() => open = true);
            },
          ),
          if (open)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 202),
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                  shrinkWrap: true,
                  primary: false,
                  padding: EdgeInsets.zero,
                  children: [
                    if (q.isNotEmpty &&
                        !options.any((o) => o.label == controller.text.trim()))
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.add),
                        title: Text('使用“${controller.text.trim()}”'),
                        onTap: () => commit(controller.text),
                      ),
                    for (final option in options)
                      ListTile(
                        dense: true,
                        title: Text(option.label),
                        onTap: () => commit(option.value),
                      ),
                    if (options.isEmpty && q.isEmpty)
                      const ListTile(dense: true, title: Text('可直接输入名称')),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const hrSalaryKeys = [
  'probationBaseSalary',
  'probationPerfSalary',
  'probationSocialSubsidy',
  'probationTotalSalary',
  'regularBaseSalary',
  'regularPerfSalary',
  'regularSocialSubsidy',
  'regularTotalSalary',
];
const _parts = ['BaseSalary', 'PerfSalary', 'SocialSubsidy', 'TotalSalary'];
const _names = ['基本工资', '绩效工资', '社保补贴', '合计'];

class HrSalary extends StatelessWidget {
  const HrSalary({
    super.key,
    required this.values,
    this.onChanged,
    this.range = false,
  });
  final Map<String, dynamic> values;
  final void Function(String, dynamic)? onChanged;
  final bool range;
  @override
  Widget build(BuildContext context) {
    Widget amount(String k, String hint, {bool total = false}) {
      final value = '${values[k] ?? ''}';
      if (onChanged == null || total)
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            value.isEmpty ? '—' : value,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: total ? FontWeight.bold : FontWeight.normal,
              color: total ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
        );
      return TextFormField(
        key: ValueKey(k),
        initialValue: value,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.center,
        style: xfInputTextStyle(context: context, mono: true),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          contentPadding: const EdgeInsets.symmetric(
            vertical: 12,
            horizontal: 3,
          ),
          border: const OutlineInputBorder(),
        ),
        onChanged: (v) => onChanged!(k, v),
      );
    }

    if (range)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('薪酬区间（元）', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          if (onChanged == null)
            Text(
              '${values["salaryMin"] ?? "—"} - ${values["salaryMax"] ?? "—"} 元',
            )
          else
            Row(
              children: [
                Expanded(child: amount('salaryMin', '下限')),
                const Text(' - '),
                Expanded(child: amount('salaryMax', '上限')),
              ],
            ),
        ],
      );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('薪资标准（元）', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        Table(
          columnWidths: const {0: FixedColumnWidth(68)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            const TableRow(
              children: [
                SizedBox(),
                Text(
                  '试用期薪资标准',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                Text(
                  '转正薪资标准',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            for (int i = 0; i < _parts.length; i++)
              TableRow(
                decoration: i == 3
                    ? BoxDecoration(
                        color: Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0.06),
                      )
                    : null,
                children: [
                  Text(_names[i], style: const TextStyle(fontSize: 13)),
                  for (final prefix in ['probation', 'regular'])
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: amount('$prefix${_parts[i]}', '0', total: i == 3),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class HrGoalOverview extends StatelessWidget {
  const HrGoalOverview({
    super.key,
    required this.goals,
    this.onRefresh,
    this.error = '',
    this.loading = false,
  });
  final List goals;
  final VoidCallback? onRefresh;
  final String error;
  final bool loading;
  static List<Map> rows(dynamic value) =>
      value is List ? value.whereType<Map>().toList() : [];
  static String pct(Map row) => '${row["progress"] ?? 0}%';
  static Widget line(String name, dynamic value) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 78,
          child: Text(
            name,
            style: const TextStyle(fontSize: 13, color: Colors.grey),
          ),
        ),
        Expanded(
          child: Text(
            value == null || value.toString().trim().isEmpty
                ? '—'
                : value.toString(),
          ),
        ),
      ],
    ),
  );
  void showStages(BuildContext context, Map goal) {
    final stages = rows(goal['stages']);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: .8,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
          children: [
            Text(
              '${goal["title"]} · ${pct(goal)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final item in [goal, ...stages]) ...[
              const Divider(height: 28),
              Text(
                identical(item, goal)
                    ? '目标进展'
                    : '${item["title"]} · ${pct(item)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              line('计划周期', '${item["start"] ?? "—"} 至 ${item["due"] ?? "—"}'),
              line('任务描述', item['description']),
              line('量化指标', item['metric']),
              if (rows(item['updates']).isEmpty) line('达成情况', pct(item)),
              for (final update in rows(item['updates']))
                line(pct(update), '${update["date"]}\n${update["note"] ?? ""}'),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = rows(goals);
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '试用期任务完成情况',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (onRefresh != null)
              TextButton.icon(
                onPressed: loading ? null : onRefresh,
                icon: const Icon(Icons.refresh, size: 16),
                label: Text(loading ? '同步中' : '刷新进度'),
              ),
          ],
        ),
        if (error.isNotEmpty)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          )
        else if (list.isEmpty)
          const Text('该试用期内暂无已关联的考核目标')
        else
          for (final goal in list)
            Card(
              elevation: 0,
              margin: const EdgeInsets.symmetric(vertical: 6),
              color: primary.withValues(alpha: .05),
              child: InkWell(
                onTap: () => showStages(context, goal),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '考核目标 ${list.indexOf(goal) + 1} · ${goal["title"]}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const Icon(Icons.chevron_right, size: 18),
                        ],
                      ),
                      line('目标描述', goal['description']),
                      line('量化指标', goal['metric']),
                      line('达成情况', pct(goal)),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value:
                            ((num.tryParse('${goal["progress"]}') ?? 0) / 100)
                                .clamp(0, 1)
                                .toDouble(),
                      ),
                      if (rows(goal['stages']).isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            children: [
                              for (final pair in rows(goal['stages']).indexed)
                                Text(
                                  '阶段 ${pair.$1 + 1}  ${pct(pair.$2)}',
                                  style: TextStyle(
                                    color: primary,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
