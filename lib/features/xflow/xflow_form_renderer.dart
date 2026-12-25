import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/dunes_text_selection_toolbar.dart';
import '../chat/user_avatar_widget.dart';
import '../shell/dunes_toast.dart';
import 'xflow_bill_cascade_field.dart';
import 'xflow_detail_logic.dart';
import 'xflow_form_styles.dart';
import 'xflow_models.dart';
import 'computer_subsidy.dart';
import 'hr_approval_fields.dart';
import 'xflow_service.dart';
import 'xflow_upload_field.dart';
import 'electronic_reimbursement_form.dart';

typedef XflowFieldChanged = void Function(String key, dynamic value);
typedef XflowFormAction = Future<void> Function(String actionKind);
typedef XflowFieldOverride = Widget? Function(XflowField field);

String xflowLaborContractEndDate(String startValue, String yearsValue) {
  final start = DateTime.tryParse(startValue);
  final years = int.tryParse(yearsValue);
  if (start == null || years == null || years < 1 || years > 10) return '';
  final lastDay = DateTime.utc(start.year + years, start.month + 1, 0).day;
  final end = DateTime.utc(
    start.year + years,
    start.month,
    start.day > lastDay ? lastDay : start.day,
  ).subtract(const Duration(days: 1));
  return '${end.year.toString().padLeft(4, '0')}-'
      '${end.month.toString().padLeft(2, '0')}-'
      '${end.day.toString().padLeft(2, '0')}';
}

class XflowFormRenderer extends StatefulWidget {
  const XflowFormRenderer({
    super.key,
    required this.fields,
    required this.values,
    required this.onChanged,
    required this.layout,
    this.service,
    this.onAction,
    this.embedded = true,
    this.allowedActionKinds,
    this.showProgressCard = true,
    this.showActionBar = true,
    this.fieldOverride,
  });

  final List<XflowField> fields;
  final Map<String, dynamic> values;
  final XflowFieldChanged onChanged;
  final Map<String, dynamic> layout;
  final XflowService? service;
  final XflowFormAction? onAction;
  final bool embedded;
  final Set<String>? allowedActionKinds;
  final bool showProgressCard;
  final bool showActionBar;
  final XflowFieldOverride? fieldOverride;

  @override
  State<XflowFormRenderer> createState() => _XflowFormRendererState();
}

class _XflowFormRendererState extends State<XflowFormRenderer> {
  final Set<String> _cardMinPadScheduled = <String>{};
  bool _importingPayment = false;

  Future<void> _importShengpay() async {
    if (_importingPayment || widget.service == null) return;
    setState(() => _importingPayment = true);
    try {
      const type = XTypeGroup(
        label: '盛付通付款表',
        extensions: ['xlsx'],
        uniformTypeIdentifiers: ['org.openxmlformats.spreadsheetml.sheet'],
      );
      XFile? file;
      try {
        file = await openFile(acceptedTypeGroups: [type]);
      } catch (_) {
        file = await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(label: 'Excel', extensions: ['xlsx']),
          ],
        );
      }
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final result = await widget.service!.previewShengpayImport(
        bytes: bytes,
        fileName: file.name,
      );
      final raw = result['items'];
      if (raw is! List || raw.isEmpty) throw Exception('未发现付款明细');
      final items = raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (items.length != raw.length) throw Exception('导入结果不完整');
      final totalCents = items.fold<int>(0, (sum, item) {
        final parts = '${item['paymentAmount']}'.split('.');
        return sum +
            int.parse(parts.first) * 100 +
            int.parse(
              parts.length > 1 ? '${parts[1]}00'.substring(0, 2) : '0',
            );
      });
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('确认导入付款明细'),
          content: SizedBox(
            width: 480,
            height: 340,
            child: Column(
              children: [
                Text(
                  '批次 ${result['batchNo']}，共 ${items.length} 条，合计 ¥${(totalCents ~/ 100)}.${(totalCents % 100).toString().padLeft(2, '0')}。导入会替换当前付款明细，提交时将校验付款白名单。',
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final account = '${item['payeeAccount'] ?? ''}';
                      final suffix = account.length > 4
                          ? account.substring(account.length - 4)
                          : account;
                      return ListTile(
                        dense: true,
                        title: Text('${index + 1}. ${item['payeeName']}'),
                        subtitle: Text('${item['payeeBank']} · 尾号 $suffix'),
                        trailing: Text('¥${item['paymentAmount']}'),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认导入'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final uploaded = await widget.service!.uploadProposalFile(
        bytes: bytes,
        fileName: file.name,
      );
      final objectKey = '${uploaded['objectKey'] ?? uploaded['url'] ?? ''}'
          .trim();
      if (objectKey.isEmpty) throw Exception('付款表保存失败，请重试');
      if (!mounted) return;
      widget.onChanged('paymentItems', items);
      widget.onChanged('shengpayBatchNo', result['batchNo']);
      widget.onChanged('shengpayImportFile', [
        {
          'fileName': file.name,
          'name': file.name,
          'objectKey': objectKey,
          'url': uploaded['url'] ?? '',
          'status': 'done',
          'size': bytes.length,
        },
      ]);
      setState(() {});
    } catch (e) {
      if (mounted) showDunesToast(context, '$e', kind: DunesToastKind.error);
    } finally {
      if (mounted) setState(() => _importingPayment = false);
    }
  }

  void _dismissKeyboardOnTapOutside(PointerDownEvent _) {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final hiddenKeys = <String>{};
    final actionKeys = <String>{};
    if (widget.layout['hrForm'] == 'hr-onboarding')
      hiddenKeys.addAll(hrSalaryKeys.skip(1));
    if (widget.layout['hrForm'] == 'hr-recruitment')
      hiddenKeys.add('salaryMax');
    for (final field in widget.fields) {
      if (field.type == 'row') hiddenKeys.addAll(field.children);
      if (field.type == 'action' &&
          field.raw['actionKind'] != 'excel-import' &&
          field.raw['actionKind'] != 'ai-policy' &&
          field.raw['actionKind'] != 'ai-summary') {
        actionKeys.add(field.key);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showProgressCard) _progressCard(),
        if (widget.showActionBar) _actionBar(actionKeys),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          decoration: BoxDecoration(
            color: DunesColors.resolve(
              context,
              XfProposalUi.card,
              role: DunesColorRole.surface,
            ),
            borderRadius: BorderRadius.circular(21),
            border: Border.all(
              color: DunesColors.resolve(
                context,
                XfProposalUi.lineSoft,
                role: DunesColorRole.border,
              ),
            ),
          ),
          child: Column(
            children: [
              for (final field in widget.fields)
                if (!hiddenKeys.contains(field.key) &&
                    !actionKeys.contains(field.key) &&
                    _isVisible(field))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 15),
                    child: _fieldWidget(field),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  bool _isVisible(XflowField field) => field.visibleIn(widget.values);

  ({int pct, int bizDone, int bizTotal, int finDone, int finTotal})
  _progress() {
    final prog = widget.layout['progress'];
    final biz = _keyList(prog is Map ? prog['biz'] : null);
    final fin = _keyList(prog is Map ? prog['fin'] : null);
    var bizDone = 0;
    var finDone = 0;
    for (final k in biz) {
      if (_hasValue(widget.values[k])) bizDone++;
    }
    for (final k in fin) {
      if (_hasValue(widget.values[k])) finDone++;
    }
    final total = biz.length + fin.length;
    final done = bizDone + finDone;
    final pct = total == 0 ? 0 : ((done / total) * 100).round();
    return (
      pct: pct,
      bizDone: bizDone,
      bizTotal: biz.length,
      finDone: finDone,
      finTotal: fin.length,
    );
  }

  List<String> _keyList(dynamic raw) {
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).toList(growable: false);
  }

  Widget _progressCard() {
    final p = _progress();
    if (p.bizTotal + p.finTotal == 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          XfProposalUi.cardAlt,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            XfProposalUi.line,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                '提案完整度',
                style: DunesTypography.sans(fontSize: 11, context: context),
              ),
              const Spacer(),
              Text(
                '${p.pct}%',
                style: DunesTypography.sans(fontSize: 11, context: context),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: p.pct / 100,
              minHeight: 4,
              backgroundColor: DunesColors.resolve(
                context,
                Colors.black,
                role: DunesColorRole.surface,
              ).withValues(alpha: 0.06),
              color: DunesColors.resolve(context, XfProposalUi.coral),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  '业务 ${p.bizDone} / ${p.bizTotal}',
                  style: DunesTypography.sans(
                    fontSize: 10,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  '财务 ${p.finDone} / ${p.finTotal}',
                  style: DunesTypography.sans(
                    fontSize: 10,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    context: context,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionBar(Set<String> actionKeys) {
    final actions = widget.fields
        .where((f) => actionKeys.contains(f.key))
        .where((f) {
          final kind = (f.raw['actionKind'] ?? f.key).toString();
          final allowed = widget.allowedActionKinds;
          return allowed == null || allowed.contains(kind);
        })
        .toList(growable: false);
    if (actions.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          XfProposalUi.cardAlt,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            XfProposalUi.line,
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final field in actions)
            XfActionButton(
              label: field.label.isEmpty ? '操作' : field.label,
              actionKind: (field.raw['actionKind'] ?? 'custom').toString(),
              onTap: widget.onAction == null
                  ? null
                  : () => widget.onAction!(
                      (field.raw['actionKind'] ?? 'custom').toString(),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _fieldWidget(XflowField field, {bool inRow = false}) {
    final override = widget.fieldOverride?.call(field);
    if (override != null) return override;
    if (widget.layout['hrForm'] == 'hr-onboarding' &&
        field.key == hrSalaryKeys.first)
      return HrSalary(values: widget.values, onChanged: widget.onChanged);
    if (widget.layout['hrForm'] == 'hr-recruitment' && field.key == 'salaryMin')
      return HrSalary(
        values: widget.values,
        onChanged: widget.onChanged,
        range: true,
      );
    if (field.raw['hrSearch'] == true && !field.readonly) {
      return _fieldWrap(
        field,
        HrSearchField(
          key: ValueKey(field.key),
          field: field,
          value: widget.values[field.key],
          onChanged: (v) => widget.onChanged(field.key, v),
        ),
        inRow: inRow,
      );
    }
    if (field.type == 'row') return _rowField(field);
    if (_isUserField(field)) return _userField(field, inRow: inRow);
    if (field.type == 'proposal') return _proposalField(field, inRow: inRow);
    if (_isRemoteSearchField(field)) {
      return _remoteSearchField(field, inRow: inRow);
    }
    if (field.type == 'billCascade') {
      return _fieldWrap(
        field,
        XflowBillCascadeField(
          field: field,
          value: widget.values[field.key],
          service: widget.service,
          readonly: field.readonly,
          onChanged: (v) => widget.onChanged(field.key, v),
        ),
        inRow: inRow,
      );
    }
    switch (field.type) {
      case 'computerCommitment':
        return ComputerCommitment(
          service: widget.service!,
          value: widget.values[field.key],
          onChanged: (v) => widget.onChanged(field.key, v),
        );
      case 'section':
        return _sectionField(field);
      case 'pill':
        return _pillField(field, false, inRow: inRow);
      case 'multiSelect':
        return _pillField(field, true, inRow: inRow);
      case 'select':
        return _selectField(field, inRow: inRow);
      case 'computed':
        return _computedField(field, inRow: inRow);
      case 'level':
        return _levelField(field, inRow: inRow);
      case 'user':
      case 'userSelect':
        return _userField(field, inRow: inRow);
      case 'date':
        return _dateField(field, inRow: inRow);
      case 'datetime':
        return _dateField(field, inRow: inRow, withTime: true);
      case 'dynamicList':
        return _dynamicListField(field);
      case 'structuredTable':
        return _structuredTableField(field);
      case 'matrix':
        return _matrixField(field);
      case 'upload':
        if (widget.service == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: XflowUploadField(
            field: field,
            service: widget.service!,
            items: normalizeUploadItems(widget.values[field.key]),
            onChanged: (items) => widget.onChanged(field.key, items),
          ),
        );
      case 'info':
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: DunesColors.brandPurple.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: DunesColors.brandPurple.withValues(alpha: 0.22),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: DunesColors.brandPurple,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      field.label,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if ('${field.raw['hint'] ?? ''}'.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${field.raw['hint'] ?? ''}'.trim(),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      case 'action':
        return const SizedBox.shrink();
      default:
        return _basicField(field, inRow: inRow);
    }
  }

  Widget _rowField(XflowField field) {
    final children = <XflowField>[];
    for (final key in field.children) {
      final child = widget.fields.where((f) => f.key == key).firstOrNull;
      if (child != null && _isVisible(child)) children.add(child);
    }
    if (children.isEmpty) return const SizedBox.shrink();

    final connector = (field.raw['connector'] ?? '').toString().trim();
    final maxPerRow = _rowMaxColumns(field, children);

    if (children.length <= maxPerRow) {
      return _rowChunk(children, connector: connector);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var start = 0; start < children.length; start += maxPerRow)
          Padding(
            padding: EdgeInsets.only(
              bottom: start + maxPerRow < children.length ? 8 : 0,
            ),
            child: _rowChunk(
              children.sublist(
                start,
                start + maxPerRow > children.length
                    ? children.length
                    : start + maxPerRow,
              ),
              connector: connector.isNotEmpty && start == 0 ? connector : '',
            ),
          ),
      ],
    );
  }

  int _rowMaxColumns(XflowField field, List<XflowField> children) {
    final fromRaw = field.raw['maxPerRow'] ?? field.raw['columns'];
    if (fromRaw is num && fromRaw.toInt() > 0) return fromRaw.toInt();
    if (fromRaw is String) {
      final parsed = int.tryParse(fromRaw);
      if (parsed != null && parsed > 0) return parsed;
    }
    if (children.isNotEmpty &&
        children.every((c) => c.type == 'date') &&
        children.length > 2) {
      return 2;
    }
    return children.length;
  }

  Widget _rowChunk(List<XflowField> children, {required String connector}) {
    if (children.length == 1) {
      return _fieldWidget(children.first, inRow: false);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack = _shouldStackCells(constraints.maxWidth, children.length);
        if (!stack) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                Expanded(child: _fieldWidget(children[i], inRow: true)),
                if (connector.isNotEmpty && i < children.length - 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                    child: Text(
                      connector,
                      style: DunesTypography.mono(
                        fontSize: 11,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        fontWeight: FontWeight.w600,
                        context: context,
                      ),
                    ),
                  )
                else if (i != children.length - 1)
                  const SizedBox(width: 8),
              ],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              if (i > 0 && connector.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    connector,
                    textAlign: TextAlign.center,
                    style: DunesTypography.mono(
                      fontSize: 11,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      fontWeight: FontWeight.w600,
                      context: context,
                    ),
                  ),
                ),
              _fieldWidget(children[i], inRow: false),
            ],
          ],
        );
      },
    );
  }

  Widget _sectionField(XflowField field) {
    final tone = (field.raw['tone'] ?? field.raw['sectionStyle'] ?? '')
        .toString();
    Color borderColor = DunesColors.resolve(context, XfProposalUi.coral);
    if (tone == 'green' || tone == 'fin')
      borderColor = DunesColors.resolve(context, DunesColors.green);
    if (tone == 'amber')
      borderColor = DunesColors.resolve(context, DunesColors.amber);
    if (tone == 'blue') {
      borderColor = DunesColors.resolve(context, DunesColors.blue);
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            DunesColors.resolve(
              context,
              DunesColors.bgSoft,
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              DunesColors.bgSoft,
              role: DunesColorRole.surface,
            ).withValues(alpha: 0),
          ],
          stops: const [0, 0.8],
        ),
        border: Border(
          left: BorderSide(
            color: DunesColors.resolve(
              context,
              borderColor,
              role: DunesColorRole.border,
            ),
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            field.label.isEmpty ? '分组' : field.label,
            style: DunesTypography.sans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              context: context,
            ),
          ),
          if ((field.raw['hint'] ?? '').toString().trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                (field.raw['hint'] ?? '').toString().trim(),
                style: DunesTypography.sans(
                  fontSize: 11,
                  height: 1.45,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({
    String? hint,
    bool readonly = false,
    bool mono = false,
  }) {
    return xfInputDecoration(
      context: context,
      hint: hint,
      readonly: readonly,
      mono: mono,
    );
  }

  Widget _selectField(XflowField field, {bool inRow = false}) {
    final current = widget.values[field.key]?.toString() ?? '';
    return _fieldWrap(
      field,
      _XflowSelectPicker(
        options: field.options,
        value: current,
        placeholder: field.placeholder.isEmpty ? '请选择' : field.placeholder,
        readonly: field.readonly,
        onChanged: (v) => widget.onChanged(field.key, v),
      ),
      inRow: inRow,
    );
  }

  Widget _levelField(XflowField field, {bool inRow = false}) {
    final current = widget.values[field.key]?.toString() ?? '';
    final levels = field.options.isNotEmpty
        ? field.options.map((o) => o.value).toList()
        : const ['S', 'A', 'B', 'C'];
    Color onColor(String lv) {
      switch (lv) {
        case 'S':
          return DunesColors.resolve(context, const Color(0xFFE85D4C));
        case 'A':
          return DunesColors.resolve(context, const Color(0xFFD4A017));
        case 'B':
          return DunesColors.resolve(context, const Color(0xFF3B6FD4));
        default:
          return DunesColors.resolve(context, const Color(0xFF2D8A5E));
      }
    }

    return _fieldWrap(
      field,
      Row(
        children: [
          for (final lv in levels)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: lv == levels.last ? 0 : 3),
                child: InkWell(
                  onTap: field.readonly
                      ? null
                      : () => widget.onChanged(field.key, lv),
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: current == lv
                          ? onColor(lv)
                          : DunesColors.resolve(
                              context,
                              DunesColors.bgSoft,
                              role: DunesColorRole.surface,
                            ),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: current == lv
                            ? onColor(lv)
                            : DunesColors.resolve(
                                context,
                                DunesColors.border,
                                role: DunesColorRole.border,
                              ),
                      ),
                    ),
                    child: Text(
                      lv,
                      style: DunesTypography.sans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: current == lv
                            ? DunesColors.resolve(context, Colors.white)
                            : DunesColors.resolve(context, DunesColors.text2),
                        context: context,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      inRow: inRow,
    );
  }

  bool _lockedFromProposal(XflowField field) {
    final meta = field.raw['meta'];
    if (meta is! Map) return false;
    if ('${meta['fillFromLinkedProposal'] ?? ''}'.trim().isEmpty) return false;
    return linkedProposalProjectName(widget.values['linkedProposal'])
        .isNotEmpty;
  }

  Widget _basicField(XflowField field, {bool inRow = false}) {
    final value = widget.values[field.key];
    final readonly = field.readonly || _lockedFromProposal(field);
    final keyboardType = switch (field.type) {
      'number' ||
      'money' => const TextInputType.numberWithOptions(decimal: true),
      _ => TextInputType.text,
    };
    final maxLines = field.type == 'textarea' ? null : 1;
    return _fieldWrap(
      field,
      _XflowTextField(
        // 稳定 key：仅随字段标识变化，绝不随输入值变化，
        // 否则每输入一个字符都会重建输入框、丢失焦点（iOS 表现为键盘/输入框关闭）。
        key: ValueKey('field_${field.key}'),
        value: value?.toString() ?? '',
        keyboardType: keyboardType,
        minLines: 1,
        maxLines: maxLines,
        readOnly: readonly,
        style: field.type == 'money' || field.type == 'number'
            ? xfInputTextStyle(context: context, mono: true)
            : xfInputTextStyle(context: context),
        decoration: _inputDecoration(
          hint: field.placeholder,
          readonly: readonly,
        ),
        onChanged: (text) => widget.onChanged(field.key, text),
      ),
      inRow: inRow,
    );
  }

  Widget _dateField(
    XflowField field, {
    bool inRow = false,
    bool withTime = false,
  }) {
    final raw = widget.values[field.key]?.toString() ?? '';
    DateTime? date;
    if (raw.isNotEmpty) {
      date = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    }
    final readonly = field.readonly;
    final autoHint = (field.raw['hint'] ?? '').toString().trim();
    final label = date == null
        ? (readonly
              ? '待流程写入'
              : (field.placeholder.isEmpty
                    ? (withTime ? '年 / 月 / 日  时:分' : '年 / 月 / 日')
                    : field.placeholder))
        : withTime
        ? '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}'
        : '${date.year} / ${date.month.toString().padLeft(2, '0')} / ${date.day.toString().padLeft(2, '0')}';
    final decoration = _inputDecoration(
      hint: readonly ? null : field.placeholder,
      readonly: readonly,
    );
    final control = xfFixedHeightControl(
      child: InputDecorator(
        decoration: decoration,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: xfInputTextStyle(context: context).copyWith(
                  color: date == null
                      ? DunesColors.resolve(context, DunesColors.text3)
                      : (readonly
                            ? DunesColors.resolve(context, DunesColors.text2)
                            : DunesColors.resolve(context, DunesColors.text)),
                ),
              ),
            ),
            Icon(
              readonly
                  ? Icons.lock_clock_outlined
                  : Icons.calendar_today_outlined,
              size: 14,
              color: readonly
                  ? DunesColors.resolve(
                      context,
                      DunesColors.text3,
                    ).withValues(alpha: 0.65)
                  : DunesColors.resolve(context, DunesColors.text3),
            ),
          ],
        ),
      ),
    );
    return _fieldWrap(
      field,
      readonly
          ? control
          : InkWell(
              onTap: () async {
                final now = DateTime.now();
                final picked = await showDatePicker(
                  context: context,
                  initialDate: date ?? now,
                  firstDate: DateTime(now.year - 5),
                  lastDate: DateTime(now.year + 10),
                );
                if (picked == null || !mounted) return;
                var hour = date?.hour ?? 9;
                var minute = date?.minute ?? 0;
                if (withTime) {
                  final time = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: hour, minute: minute),
                  );
                  if (!mounted) return;
                  if (time != null) {
                    hour = time.hour;
                    minute = time.minute;
                  }
                }
                final day =
                    '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                widget.onChanged(
                  field.key,
                  withTime
                      ? '$day ${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}'
                      : day,
                );
              },
              borderRadius: BorderRadius.circular(9),
              child: control,
            ),
      inRow: inRow,
      hint: readonly && autoHint.isNotEmpty ? autoHint : null,
    );
  }

  Widget _computedField(XflowField field, {bool inRow = false}) {
    final text = widget.values[field.key]?.toString() ?? '';
    final hint = (field.raw['hint'] ?? '').toString().trim();
    return _fieldWrap(
      field,
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            DunesColors.bgSoft,
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              const Color(0xFFE4DEF5),
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: Text(
          text.isEmpty ? '—' : text,
          style: DunesTypography.mono(
            fontSize: 13,
            color: DunesColors.resolve(context, DunesColors.text2),
            context: context,
          ),
        ),
      ),
      inRow: inRow,
      hint: hint.isEmpty ? null : hint,
    );
  }

  bool _isUserField(XflowField field) {
    if (field.type == 'user' || field.type == 'userSelect') return true;
    return field.raw['dataSource']?.toString() == 'org_user';
  }

  bool _isRemoteSearchField(XflowField field) => field.remoteSearch != null;

  Map<String, String> _rawFill(XflowField field) {
    final nested = field.raw['remoteSearch'];
    final raw = nested is Map ? nested['fill'] : field.raw['fill'];
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if ('${entry.key}'.trim().isNotEmpty &&
            '${entry.value}'.trim().isNotEmpty)
          '${entry.key}': '${entry.value}',
    };
  }

  String _entityScope(XflowField field) {
    final meta = field.raw['meta'];
    if (meta is! Map) return '';
    final key = '${meta['entityField'] ?? ''}'.trim();
    if (key.isEmpty) return '';
    final value = widget.values[key];
    if (value is Map) {
      return '${value['name'] ?? value['label'] ?? value['title'] ?? ''}'
          .trim();
    }
    final text = '${value ?? ''}'.trim();
    return text == 'null' ? '' : text;
  }

  String? _userRoleFilter(XflowField field) {
    final raw = field.raw;
    for (final key in ['roleCode', 'allowedRole', 'userRoleCode']) {
      final v = (raw[key] ?? '').toString().trim();
      if (v.isNotEmpty) return v;
    }
    // 技术负责人：仅可选 TECH 审批角色
    if (field.key == 'respTech') return 'TECH';
    return null;
  }

  Widget _proposalField(XflowField field, {bool inRow = false}) {
    final hint = field.placeholder.isEmpty
        ? (field.raw['dataSource']?.toString() == kApprovedMineDataSource
              ? '选择自己已通过的单据'
              : '搜索已完成的销售或采购提案')
        : field.placeholder;
    final meta = field.raw['meta'];
    return _fieldWrap(
      field,
      _XflowProposalPicker(
        service: widget.service,
        value: widget.values[field.key],
        placeholder: hint,
        readonly: field.readonly,
        multiple: field.raw['multiple'] == true,
        includeFunding:
            field.key == 'linkedProposal' ||
            field.raw['includeFunding'] == true,
        mineApproved:
            field.raw['dataSource']?.toString() == kApprovedMineDataSource,
        meta: meta is Map ? Map<String, dynamic>.from(meta) : null,
        fill: {...?field.remoteSearch?.fill, ..._rawFill(field)},
        currentEntity: _entityScope(field),
        currentAmount: '${widget.values['reimbursementAmount'] ?? ''}',
        onChanged: (v) => widget.onChanged(field.key, v),
        onPatch: (patch) => patch.forEach(widget.onChanged),
      ),
      inRow: inRow,
    );
  }

  Widget _remoteSearchField(XflowField field, {bool inRow = false}) {
    final cfg = field.remoteSearch!;
    final hint = field.placeholder.isEmpty ? '输入关键词搜索' : field.placeholder;
    return _fieldWrap(
      field,
      _XflowRemoteSearchPicker(
        service: widget.service,
        config: cfg,
        fieldKey: field.key,
        value: widget.values[field.key],
        placeholder: hint,
        readonly: field.readonly,
        onFieldChanged: widget.onChanged,
      ),
      inRow: inRow,
    );
  }

  Widget _userField(XflowField field, {bool inRow = false}) {
    final roleCode = _userRoleFilter(field);
    final locked =
        field.readonly ||
        field.raw['defaultFrom']?.toString() == 'current_user';
    final isMultiple =
        field.raw['multiple'] == true || field.raw['multi'] == true;
    final hint = field.placeholder.isEmpty
        ? (roleCode == 'TECH'
              ? '搜索技术审批人'
              : (isMultiple ? '搜索姓名/部门（可多选）' : '搜索姓名/部门'))
        : field.placeholder;
    return _fieldWrap(
      field,
      _XflowUserPicker(
        key: ValueKey('xflow-user-${field.key}'),
        service: widget.service,
        value: widget.values[field.key],
        placeholder: hint,
        readonly: locked,
        roleCode: roleCode,
        multiple: isMultiple,
        onChanged: (v) => widget.onChanged(field.key, v),
      ),
      inRow: inRow,
    );
  }

  List<Map<String, dynamic>> _listValue(String key) {
    final raw = widget.values[key];
    if (raw is List) {
      return raw
          .map(
            (e) => e is Map<String, dynamic>
                ? e
                : Map<String, dynamic>.from(e as Map),
          )
          .toList(growable: true);
    }
    if (raw is Map) return [Map<String, dynamic>.from(raw)];
    return <Map<String, dynamic>>[];
  }

  List<Map<String, dynamic>> _columns(XflowField field) {
    final raw = field.raw['columns'];
    if (raw is! List || raw.isEmpty) {
      return [
        {'key': 'col1', 'label': '列1', 'type': 'text'},
      ];
    }
    return raw
        .whereType<Map>()
        .map((c) => Map<String, dynamic>.from(c))
        .toList(growable: false);
  }

  Widget _dynamicListField(XflowField field) {
    if (field.isCardDynamicList) {
      return _repeatableGroupField(field);
    }
    final rows = _listValue(field.key);
    final cols = _columns(field);
    return _fieldWrap(
      field,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isNotEmpty)
            Column(
              children: [
                for (var ri = 0; ri < rows.length; ri++)
                  _dynRow(
                    field.key,
                    cols,
                    rows,
                    ri,
                    onRemove: () {
                      rows.removeAt(ri);
                      widget.onChanged(field.key, rows);
                      setState(() {});
                    },
                  ),
              ],
            ),
          _addRowButton('+ 添加一行', () {
            rows.add(_emptyRow(cols));
            widget.onChanged(field.key, rows);
            setState(() {});
          }),
        ],
      ),
    );
  }

  Widget _structuredTableField(XflowField field) {
    final rows = _listValue(field.key);
    final cols = _columns(field);
    final nestedKey = (field.raw['nestedKey'] ?? 'items').toString();
    final nestedCols = _nestedColumns(field);
    return _fieldWrap(
      field,
      Column(
        children: [
          for (var ri = 0; ri < rows.length; ri++)
            _structRow(field, cols, nestedKey, nestedCols, rows, ri),
          _addRowButton('+ 添加供货商', () {
            rows.add(_emptyRow(cols));
            widget.onChanged(field.key, rows);
            setState(() {});
          }),
        ],
      ),
    );
  }

  Widget _structRow(
    XflowField field,
    List<Map<String, dynamic>> cols,
    String nestedKey,
    List<Map<String, dynamic>> nestedCols,
    List<Map<String, dynamic>> rows,
    int ri,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(8),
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
          _dynCellsBar(
            field.key,
            cols,
            rows,
            ri,
            onRemove: () {
              rows.removeAt(ri);
              widget.onChanged(field.key, rows);
              setState(() {});
            },
          ),
          if (nestedCols.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '达量阶梯 · 机构保费',
              style: DunesTypography.sans(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
            const SizedBox(height: 4),
            ..._nestedRows(field.key, nestedKey, nestedCols, rows, ri),
            XfAddRowButton(
              label: '+ 添加档位',
              onTap: () {
                final tiers = rows[ri].putIfAbsent(
                  nestedKey,
                  () => <dynamic>[],
                );
                if (tiers is List) {
                  tiers.add(_emptyRow(nestedCols));
                  widget.onChanged(field.key, rows);
                  setState(() {});
                }
              },
            ),
          ],
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _nestedColumns(XflowField field) {
    final raw = field.raw['nestedColumns'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((c) => Map<String, dynamic>.from(c))
        .toList(growable: false);
  }

  List<Widget> _nestedRows(
    String fieldKey,
    String nestedKey,
    List<Map<String, dynamic>> nestedCols,
    List<Map<String, dynamic>> rows,
    int ri,
  ) {
    final tiersRaw = rows[ri][nestedKey];
    final tiers = tiersRaw is List
        ? tiersRaw
              .map(
                (e) => e is Map<String, dynamic>
                    ? e
                    : Map<String, dynamic>.from(e as Map),
              )
              .toList()
        : <Map<String, dynamic>>[];
    return [
      for (var ti = 0; ti < tiers.length; ti++)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: _dynCellsBar(
            fieldKey,
            nestedCols,
            tiers,
            ti,
            nestedKey: nestedKey,
            parentRi: ri,
            onRemove: () {
              tiers.removeAt(ti);
              rows[ri][nestedKey] = tiers;
              widget.onChanged(fieldKey, rows);
              setState(() {});
            },
          ),
        ),
    ];
  }

  Widget _matrixField(XflowField field) {
    final rows = _listValue(field.key);
    final cols = _columns(field);
    return _fieldWrap(
      field,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.borderSoft,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
              child: Table(
                border: TableBorder.all(
                  color: DunesColors.resolve(context, DunesColors.borderSoft),
                  width: 1,
                ),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                columnWidths: {
                  for (var i = 0; i < cols.length; i++)
                    i: const FlexColumnWidth(1),
                  cols.length: const FixedColumnWidth(36),
                },
                children: [
                  TableRow(
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        DunesColors.bgSoft,
                        role: DunesColorRole.surface,
                      ),
                    ),
                    children: [
                      for (final col in cols)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                          child: Text(
                            (col['label'] ?? col['key'] ?? '').toString(),
                            style: DunesTypography.sans(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text,
                              ),
                              context: context,
                            ),
                          ),
                        ),
                      const SizedBox.shrink(),
                    ],
                  ),
                  for (var ri = 0; ri < rows.length; ri++)
                    TableRow(
                      children: [
                        for (final col in cols)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                            child: _matrixCellInput(field.key, col, rows, ri),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Center(
                            child: XfRemoveButton(
                              size: 28,
                              onTap: () {
                                rows.removeAt(ri);
                                widget.onChanged(field.key, rows);
                                setState(() {});
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          _addRowButton('+ 添加一行', () {
            rows.add(_emptyRow(cols));
            widget.onChanged(field.key, rows);
            setState(() {});
          }),
        ],
      ),
    );
  }

  Widget _matrixCellInput(
    String fieldKey,
    Map<String, dynamic> col,
    List<Map<String, dynamic>> rows,
    int ri,
  ) {
    final colKey = (col['key'] ?? '').toString();
    final value = rows[ri][colKey]?.toString() ?? '';
    return TextFormField(
      key: ValueKey('matrix_${fieldKey}_${ri}_$colKey'),
      initialValue: value,
      style: DunesTypography.sans(
        fontSize: 11,
        color: DunesColors.resolve(context, DunesColors.text),
        context: context,
      ),
      decoration: xfMatrixCellDecoration(
        context: context,
        hint: col['placeholder']?.toString(),
      ),
      onTapOutside: _dismissKeyboardOnTapOutside,
      onChanged: (v) {
        rows[ri][colKey] = v;
        widget.onChanged(fieldKey, rows);
      },
    );
  }

  Map<String, dynamic> _emptyRow(List<Map<String, dynamic>> cols) {
    final row = <String, dynamic>{};
    for (final col in cols) {
      row[(col['key'] ?? '').toString()] = '';
    }
    return row;
  }

  void _scheduleCardMinItems(
    String fieldKey,
    List<Map<String, dynamic>> groups,
  ) {
    if (_cardMinPadScheduled.contains(fieldKey)) return;
    _cardMinPadScheduled.add(fieldKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cardMinPadScheduled.remove(fieldKey);
      if (!mounted) return;
      widget.onChanged(fieldKey, groups);
    });
  }

  Widget _repeatableGroupField(XflowField field) {
    final min = field.minItems;
    var groups = _listValue(field.key);
    if (groups.length < min) {
      groups = [
        ...groups.map(Map<String, dynamic>.from),
        ...List.generate(min - groups.length, (_) => <String, dynamic>{}),
      ];
      _scheduleCardMinItems(field.key, groups);
    }
    final canRemove = groups.length > min;
    return _fieldWrap(
      field,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (field.key == 'paymentItems' &&
              widget.service?.templateKey == 'finance-promotion-payment' &&
              widget.values['businessCategory'] == '易推宝返佣')
            TextButton.icon(
              onPressed: _importingPayment ? null : _importShengpay,
              icon: const Icon(Icons.upload_file),
              label: Text(_importingPayment ? '正在解析…' : '导入盛付通付款表'),
            ),
          for (var i = 0; i < groups.length; i++)
            _repeatableGroupCard(field, groups, i, canRemove: canRemove),
          _addRowButton('+ ${field.addText}', () {
            widget.onChanged(field.key, [
              ...groups.map(Map<String, dynamic>.from),
              <String, dynamic>{},
            ]);
            setState(() {});
          }),
        ],
      ),
    );
  }

  Widget _repeatableGroupCard(
    XflowField field,
    List<Map<String, dynamic>> groups,
    int index, {
    required bool canRemove,
  }) {
    final cols = field.columnsAsFields;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(8),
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
              Expanded(
                child: Text(
                  '${field.itemTitle}${index + 1}',
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
              ),
              if (canRemove)
                XfRemoveButton(
                  onTap: () {
                    final next = [
                      for (var i = 0; i < groups.length; i++)
                        if (i != index) Map<String, dynamic>.from(groups[i]),
                    ];
                    widget.onChanged(field.key, next);
                    setState(() {});
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final col in cols)
            if (col.visibleInGroup(widget.values, groups[index]))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _groupColumnField(field, col, groups, index),
              ),
        ],
      ),
    );
  }

  Widget _groupColumnField(
    XflowField listField,
    XflowField col,
    List<Map<String, dynamic>> groups,
    int index,
  ) {
    void patch(Map<String, dynamic> updates) {
      if (listField.key == 'laborContractParties' &&
          (updates.containsKey('contractStartDate') ||
              updates.containsKey('contractDurationYears'))) {
        final row = {...groups[index], ...updates};
        updates['contractEndDate'] = xflowLaborContractEndDate(
          '${row['contractStartDate'] ?? ''}',
          '${row['contractDurationYears'] ?? ''}',
        );
      }
      if (listField.key == 'changeDetails' &&
          updates.containsKey('employees')) {
        updates['employeeDepartment'] = formatLaborChangeEmployeeDepartments(
          updates['employees'],
        );
      }
      final next = [
        for (var i = 0; i < groups.length; i++)
          i == index
              ? <String, dynamic>{...groups[i], ...updates}
              : Map<String, dynamic>.from(groups[i]),
      ];
      widget.onChanged(listField.key, next);
      setState(() {});
    }

    final group = index < groups.length ? groups[index] : <String, dynamic>{};
    if (col.raw['hrSearch'] == true && !col.readonly) {
      return _fieldWrap(
        col,
        HrSearchField(
          key: ValueKey('group-hr-search-${listField.key}-$index-${col.key}'),
          field: col,
          value: group[col.key],
          onChanged: (value) => patch({col.key: value}),
        ),
      );
    }
    if (_isUserField(col)) {
      return _fieldWrap(
        col,
        _XflowUserPicker(
          key: ValueKey('group-user-${listField.key}-$index-${col.key}'),
          service: widget.service,
          value: group[col.key],
          placeholder: col.placeholder.isEmpty ? '搜索姓名/部门' : col.placeholder,
          readonly: col.readonly,
          roleCode: _userRoleFilter(col),
          multiple: col.raw['multiple'] == true,
          onChanged: (value) => patch({col.key: value}),
        ),
      );
    }
    if (col.remoteSearch != null) {
      final cfg = col.remoteSearch!;
      final hint = col.placeholder.isEmpty ? '输入关键词搜索' : col.placeholder;
      return _fieldWrap(
        col,
        _XflowRemoteSearchPicker(
          service: widget.service,
          config: cfg,
          fieldKey: col.key,
          value: group[col.key],
          placeholder: hint,
          readonly: col.readonly,
          scopeValues: group,
          onPatch: patch,
          onFieldChanged: (key, value) => patch({key: value}),
        ),
      );
    }
    if (col.type == 'upload') {
      if (widget.service == null) return const SizedBox.shrink();
      return XflowUploadField(
        field: col,
        service: widget.service!,
        items: normalizeUploadItems(group[col.key]),
        onChanged: (items) {
          final updates = <String, dynamic>{col.key: items};
          if (xflowIsInvoiceField(col)) {
            final columnKeys = listField.columnsAsFields
                .map((item) => item.key)
                .toSet();
            for (final entry in xflowInvoiceFormFill(items).entries) {
              if (columnKeys.contains(entry.key))
                updates[entry.key] = entry.value;
            }
          }
          patch(updates);
        },
      );
    }
    if (col.type == 'select') {
      return _fieldWrap(
        col,
        _XflowSelectPicker(
          options: col.options,
          value: group[col.key] is List
              ? (group[col.key] as List).join('、')
              : group[col.key]?.toString() ?? '',
          placeholder: col.placeholder.isEmpty ? '请选择' : col.placeholder,
          readonly: col.readonly,
          onChanged: (v) => patch({col.key: v}),
        ),
      );
    }
    if (col.type == 'date') {
      final locked =
          col.readonly ||
          (listField.key == 'laborContractParties' &&
              col.key == 'contractEndDate');
      return _fieldWrap(
        col,
        _dynamicDatePicker(
          key: ValueKey('group_${listField.key}_${index}_${col.key}'),
          value: group[col.key]?.toString() ?? '',
          readonly: locked,
          decoration: _inputDecoration(hint: col.placeholder, readonly: locked),
          style: xfInputTextStyle(context: context),
          onChanged: (value) => patch({col.key: value}),
        ),
      );
    }
    final keyboardType = switch (col.type) {
      'number' ||
      'money' => const TextInputType.numberWithOptions(decimal: true),
      _ => TextInputType.text,
    };
    return _fieldWrap(
      col,
      _XflowTextField(
        key: ValueKey('group_${listField.key}_${index}_${col.key}'),
        value: group[col.key]?.toString() ?? '',
        keyboardType: keyboardType,
        minLines: 1,
        maxLines: col.type == 'textarea' ? null : 1,
        readOnly: col.readonly,
        style: col.type == 'money' || col.type == 'number'
            ? xfInputTextStyle(context: context, mono: true)
            : xfInputTextStyle(context: context),
        decoration: _inputDecoration(
          hint: col.placeholder,
          readonly: col.readonly,
        ),
        onChanged: (text) => patch({col.key: text}),
      ),
    );
  }

  /// 手机上并排选择框会被挤窄，宽度不够时改为竖排铺满。
  static const double _dynComfortableCellWidth = 168;

  bool _shouldStackCells(double maxWidth, int colCount, {double extra = 0}) {
    if (colCount <= 1) return false;
    if (!maxWidth.isFinite) return false;
    const gap = 8.0;
    final needed =
        colCount * _dynComfortableCellWidth + (colCount - 1) * gap + extra;
    return maxWidth < needed;
  }

  bool _shouldStackDynCells(double maxWidth, int colCount) {
    return _shouldStackCells(maxWidth, colCount, extra: 28);
  }

  Widget _dynRow(
    String fieldKey,
    List<Map<String, dynamic>> cols,
    List<Map<String, dynamic>> rows,
    int ri, {
    required VoidCallback onRemove,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.bgSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ).withValues(alpha: 0.6),
        ),
      ),
      child: _dynCellsBar(fieldKey, cols, rows, ri, onRemove: onRemove),
    );
  }

  Widget _dynCellsBar(
    String fieldKey,
    List<Map<String, dynamic>> cols,
    List<Map<String, dynamic>> rows,
    int ri, {
    required VoidCallback onRemove,
    String? nestedKey,
    int parentRi = -1,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack = _shouldStackDynCells(constraints.maxWidth, cols.length);
        final cells = [
          for (final col in cols)
            _dynCell(
              fieldKey,
              col,
              rows,
              ri,
              nestedKey,
              parentRi,
              comfortable: stack,
            ),
        ];
        if (!stack) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (final cell in cells)
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 60),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: cell,
                    ),
                  ),
                ),
              XfRemoveButton(onTap: onRemove),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cells.length; i++)
              Padding(
                padding: EdgeInsets.only(
                  bottom: i == cells.length - 1 ? 0 : 10,
                ),
                child: i == 0
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: cells[i]),
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: XfRemoveButton(onTap: onRemove),
                          ),
                        ],
                      )
                    : cells[i],
              ),
          ],
        );
      },
    );
  }

  Widget _dynCell(
    String fieldKey,
    Map<String, dynamic> col,
    List<Map<String, dynamic>> rows,
    int ri,
    String? nestedKey,
    int parentRi, {
    bool matrix = false,
    bool comfortable = false,
  }) {
    final colKey = (col['key'] ?? '').toString();
    final label = (col['label'] ?? colKey).toString();
    final colField = XflowField.fromJson(Map<String, dynamic>.from(col));
    void setVal(String v) {
      rows[ri][colKey] = v;
      if (nestedKey != null && parentRi >= 0) {
        final parent = _listValue(fieldKey);
        if (parentRi < parent.length) {
          parent[parentRi][nestedKey] = rows;
          widget.onChanged(fieldKey, parent);
        }
      } else {
        widget.onChanged(fieldKey, rows);
      }
      setState(() {});
    }

    void patchRow(Map<String, dynamic> updates) {
      rows[ri] = <String, dynamic>{...rows[ri], ...updates};
      if (nestedKey != null && parentRi >= 0) {
        final parent = _listValue(fieldKey);
        if (parentRi < parent.length) {
          parent[parentRi][nestedKey] = rows;
          widget.onChanged(fieldKey, parent);
        }
      } else {
        widget.onChanged(fieldKey, rows);
      }
      setState(() {});
    }

    if (colField.remoteSearch != null) {
      final cfg = colField.remoteSearch!;
      final hint = colField.placeholder.isEmpty ? '搜索城市' : colField.placeholder;
      final picker = _XflowRemoteSearchPicker(
        service: widget.service,
        config: cfg,
        fieldKey: colKey,
        value: rows[ri][colKey],
        placeholder: hint,
        readonly: colField.readonly,
        scopeValues: rows[ri],
        onPatch: patchRow,
        onFieldChanged: (key, value) => patchRow({key: value}),
      );
      if (matrix) return picker;
      return XfDynCell(label: label, comfortable: comfortable, child: picker);
    }

    final value = rows[ri][colKey]?.toString() ?? '';
    final decoration = matrix
        ? xfMatrixCellDecoration(
            context: context,
            hint: col['placeholder']?.toString(),
          )
        : xfDynCellDecoration(
            context: context,
            hint: col['placeholder']?.toString(),
          );

    if (colField.type == 'date') {
      final picker = _dynamicDatePicker(
        key: ValueKey('dyn_${fieldKey}_${ri}_$colKey'),
        value: value,
        readonly: colField.readonly,
        decoration: decoration,
        style: matrix
            ? DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text),
                context: context,
              )
            : xfDynInputTextStyle(context: context),
        onChanged: setVal,
      );
      if (matrix) return picker;
      return XfDynCell(label: label, comfortable: comfortable, child: picker);
    }

    final input = colField.type == 'select'
        ? _XflowSelectPicker(
            options: _colOptions(col),
            value: value,
            placeholder: col['placeholder']?.toString().isNotEmpty == true
                ? col['placeholder'].toString()
                : '请选择',
            readonly: colField.readonly,
            onChanged: setVal,
          )
        : TextFormField(
            key: ValueKey('dyn_${fieldKey}_${ri}_$colKey'),
            initialValue: value,
            decoration: decoration,
            style: matrix
                ? DunesTypography.sans(
                    fontSize: 11,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  )
                : xfDynInputTextStyle(context: context),
            onTapOutside: _dismissKeyboardOnTapOutside,
            onChanged: setVal,
          );

    if (matrix) return input;

    return XfDynCell(label: label, comfortable: comfortable, child: input);
  }

  Widget _dynamicDatePicker({
    required Key key,
    required String value,
    required bool readonly,
    required InputDecoration decoration,
    required TextStyle style,
    required ValueChanged<String> onChanged,
  }) {
    final date = DateTime.tryParse(value);
    final label = date == null
        ? '请选择日期'
        : '${date.year} / ${date.month.toString().padLeft(2, '0')} / ${date.day.toString().padLeft(2, '0')}';
    final control = xfFixedHeightControl(
      child: InputDecorator(
        decoration: decoration,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(
                  color: date == null
                      ? DunesColors.resolve(context, DunesColors.text3)
                      : (readonly
                            ? DunesColors.resolve(context, DunesColors.text2)
                            : DunesColors.resolve(context, DunesColors.text)),
                ),
              ),
            ),
            Icon(
              readonly
                  ? Icons.lock_clock_outlined
                  : Icons.calendar_today_outlined,
              size: 14,
              color: DunesColors.resolve(context, DunesColors.text3),
            ),
          ],
        ),
      ),
    );
    if (readonly) return control;
    return InkWell(
      key: key,
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: date ?? now,
          firstDate: DateTime(now.year - 5),
          lastDate: DateTime(now.year + 10),
        );
        if (picked != null) {
          onChanged(
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}',
          );
        }
      },
      borderRadius: BorderRadius.circular(9),
      child: control,
    );
  }

  List<XflowFieldOption> _colOptions(Map<String, dynamic> col) {
    final raw = col['options'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((o) => XflowFieldOption.fromJson(Map<String, dynamic>.from(o)))
        .toList(growable: false);
  }

  Widget _addRowButton(String label, VoidCallback onTap) {
    return XfAddRowButton(label: label, onTap: onTap);
  }

  Widget _pillField(XflowField field, bool multi, {bool inRow = false}) {
    if (multi && (field.raw['allowCustom'] == true || field.options.isEmpty)) {
      return _customTagsField(field, inRow: inRow);
    }
    final current = widget.values[field.key];
    final selected = <String>{};
    if (current is List) {
      for (final e in current) {
        selected.add(e.toString());
      }
    } else if (current != null && current.toString().isNotEmpty) {
      selected.add(current.toString());
    }
    final isProvinceGrid =
        field.raw['layout']?.toString() == 'provinceGrid' ||
        field.raw['dictKey']?.toString() == 'provinces';
    return _fieldWrap(
      field,
      isProvinceGrid
          ? GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              childAspectRatio: 2.4,
              children: [
                for (final option in field.options)
                  _pill(
                    text: option.label,
                    selected: selected.contains(option.value),
                    compact: true,
                    onTap: () =>
                        _togglePill(field.key, option.value, multi, selected),
                  ),
              ],
            )
          : Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final option in field.options)
                  _pill(
                    text: option.label,
                    selected: selected.contains(option.value),
                    onTap: () =>
                        _togglePill(field.key, option.value, multi, selected),
                  ),
              ],
            ),
      inRow: inRow,
    );
  }

  Widget _customTagsField(XflowField field, {bool inRow = false}) {
    final raw = widget.values[field.key];
    final tags = <String>[];
    if (raw is List) {
      for (final item in raw) {
        final text = item.toString().trim();
        if (text.isNotEmpty) tags.add(text);
      }
    } else if (raw != null && raw.toString().trim().isNotEmpty) {
      tags.add(raw.toString().trim());
    }

    void addTag(String text) {
      final next = text.trim();
      if (next.isEmpty || tags.contains(next)) return;
      final updated = [...tags, next];
      widget.onChanged(field.key, updated);
      setState(() {});
    }

    void removeTag(String text) {
      final updated = tags.where((tag) => tag != text).toList(growable: false);
      widget.onChanged(field.key, updated);
      setState(() {});
    }

    return _fieldWrap(
      field,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in tags)
                    InputChip(
                      label: Text(
                        tag,
                        style: DunesTypography.sans(
                          fontSize: 11,
                          color: DunesColors.resolve(
                            context,
                            XfProposalUi.coral,
                          ),
                          context: context,
                        ),
                      ),
                      deleteIcon: field.readonly
                          ? null
                          : Icon(
                              Icons.close,
                              size: 14,
                              color: DunesColors.resolve(
                                context,
                                DunesColors.text3,
                              ),
                            ),
                      onDeleted: field.readonly ? null : () => removeTag(tag),
                      backgroundColor: DunesColors.resolve(
                        context,
                        XfProposalUi.coralSoft,
                        role: DunesColorRole.surface,
                      ),
                      side: BorderSide(
                        color: DunesColors.resolve(
                          context,
                          Color(0xFFE4DEF5),
                          role: DunesColorRole.border,
                        ),
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
          if (!field.readonly)
            _XflowTagInput(
              key: ValueKey('tags_input_${field.key}'),
              hint: field.placeholder.isEmpty
                  ? '输入关键词后按回车添加'
                  : field.placeholder,
              onSubmit: addTag,
            )
          else if (tags.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: DunesColors.resolve(
                  context,
                  DunesColors.bgSoft,
                  role: DunesColorRole.surface,
                ),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.border,
                    role: DunesColorRole.border,
                  ),
                ),
              ),
              child: Text(
                field.placeholder.isEmpty ? '—' : field.placeholder,
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
            ),
        ],
      ),
      inRow: inRow,
    );
  }

  void _togglePill(String key, String value, bool multi, Set<String> selected) {
    final next = <String>{...selected};
    if (multi) {
      if (next.contains(value)) {
        next.remove(value);
      } else {
        next.add(value);
      }
      widget.onChanged(key, next.toList(growable: false));
    } else {
      if (next.contains(value)) {
        widget.onChanged(key, '');
      } else {
        widget.onChanged(key, value);
      }
    }
    setState(() {});
  }

  Widget _pill({
    required String text,
    required bool selected,
    required VoidCallback onTap,
    bool compact = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 4 : 10,
          vertical: compact ? 5 : 5,
        ),
        decoration: BoxDecoration(
          color: selected
              ? DunesColors.resolve(
                  context,
                  XfProposalUi.coralSoft,
                  role: DunesColorRole.surface,
                )
              : DunesColors.resolve(
                  context,
                  DunesColors.bgSoft,
                  role: DunesColorRole.surface,
                ),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: selected
                ? DunesColors.resolve(
                    context,
                    XfProposalUi.coral,
                    role: DunesColorRole.border,
                  )
                : DunesColors.resolve(
                    context,
                    DunesColors.border,
                    role: DunesColorRole.border,
                  ),
          ),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: DunesTypography.sans(
            fontSize: compact ? 10 : 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected
                ? DunesColors.resolve(context, XfProposalUi.coral)
                : DunesColors.resolve(context, DunesColors.text2),
            context: context,
          ),
        ),
      ),
    );
  }

  Widget _fieldWrap(
    XflowField field,
    Widget child, {
    bool inRow = false,
    String? hint,
  }) {
    final label = field.label.isEmpty ? field.key : field.label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        XfFieldLabel(
          label: label,
          required: field.requiredIn(widget.values),
          compact: inRow,
        ),
        child,
        if (field.raw['guide'] is String)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              field.raw['guide'] as String,
              style: DunesTypography.sans(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text3),
                height: 1.4,
                context: context,
              ),
            ),
          ),
        if (hint != null && hint.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              hint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: DunesTypography.sans(
                fontSize: 9.5,
                color: DunesColors.resolve(context, DunesColors.text3),
                height: 1.3,
                context: context,
              ),
            ),
          ),
      ],
    );
  }

  bool _hasValue(dynamic v) {
    if (v == null) return false;
    if (v is Map &&
        (v['userId'] != null || v['id'] != null || v['name'] != null)) {
      return true;
    }
    if (v is String) return v.trim().isNotEmpty;
    if (v is List) return v.isNotEmpty;
    if (v is Map) return v.isNotEmpty;
    return true;
  }
}

class _XflowUserPicker extends StatefulWidget {
  const _XflowUserPicker({
    super.key,
    required this.service,
    required this.value,
    required this.placeholder,
    required this.readonly,
    required this.onChanged,
    this.roleCode,
    this.multiple = false,
  });

  final XflowService? service;
  final dynamic value;
  final String placeholder;
  final bool readonly;
  final String? roleCode;
  final bool multiple;
  final void Function(dynamic value) onChanged;

  @override
  State<_XflowUserPicker> createState() => _XflowUserPickerState();
}

class _XflowSelectPicker extends StatefulWidget {
  const _XflowSelectPicker({
    required this.options,
    required this.value,
    required this.placeholder,
    required this.readonly,
    required this.onChanged,
  });

  final List<XflowFieldOption> options;
  final String value;
  final String placeholder;
  final bool readonly;
  final ValueChanged<String> onChanged;

  @override
  State<_XflowSelectPicker> createState() => _XflowSelectPickerState();
}

class _XflowSelectPickerState extends State<_XflowSelectPicker> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  List<XflowFieldOption> _filtered = const [];
  bool _touched = false;
  bool _expanded = false;
  String _committedLabel = '';

  @override
  void initState() {
    super.initState();
    _committedLabel = _labelForValue(widget.value);
    _controller.text = _committedLabel;
    _focus.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _XflowSelectPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value ||
        oldWidget.options != widget.options) {
      final next = _labelForValue(widget.value);
      _committedLabel = next;
      if (!_focus.hasFocus && _controller.text != next) {
        _controller.text = next;
      }
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (_focus.hasFocus) return;
    // 软键盘收起只失焦，不关名单；点输入框外再收。
    if (!_expanded && _controller.text.trim() != _committedLabel) {
      _controller.text = _committedLabel;
    }
  }

  String _labelForValue(String value) {
    if (value.trim().isEmpty) return '';
    for (final option in widget.options) {
      if (option.value == value) return option.label;
    }
    return value;
  }

  void _applyFilter(String query, {bool markTouched = true}) {
    final q = query.trim().toLowerCase();
    final out = q.isEmpty
        ? widget.options
        : widget.options
              .where((o) {
                final label = o.label.toLowerCase();
                final value = o.value.toLowerCase();
                return label.contains(q) || value.contains(q);
              })
              .toList(growable: false);
    setState(() {
      _filtered = out;
      if (markTouched) _touched = true;
    });
  }

  void _select(XflowFieldOption option) {
    final label = option.label.trim().isNotEmpty ? option.label : option.value;
    widget.onChanged(option.value);
    _committedLabel = label;
    setState(() {
      _controller.text = label;
      _filtered = const [];
      _touched = false;
      _expanded = false;
    });
    _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  void _openMenu({String? query}) {
    final q = query ?? _controller.text;
    final selected = _committedLabel.trim();
    final filterQuery = (selected.isNotEmpty && q.trim() == selected) ? '' : q;
    setState(() => _expanded = true);
    _applyFilter(filterQuery, markTouched: false);
  }

  void _clear() {
    widget.onChanged('');
    setState(() {
      _controller.clear();
      _committedLabel = '';
      _filtered = widget.options;
      _touched = false;
      _expanded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _controller.text.trim().isNotEmpty;
    final showMenu = !widget.readonly && _expanded && _filtered.isNotEmpty;
    final selectedIndex = _filtered.indexWhere((o) => o.value == widget.value);
    return TapRegion(
      onTapOutside: (_) {
        if (_expanded) setState(() => _expanded = false);
        if (_controller.text.trim() != _committedLabel) {
          _controller.text = _committedLabel;
        }
        _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            focusNode: _focus,
            readOnly: widget.readonly,
            minLines: 1,
            maxLines: _expanded ? 1 : 4,
            enableInteractiveSelection: !widget.readonly,
            style: xfInputTextStyle(context: context),
            onTap: widget.readonly ? null : () => _openMenu(),
            onChanged: widget.readonly
                ? null
                : (q) {
                    _openMenu(query: q);
                  },
            decoration:
                xfInputDecoration(
                  context: context,
                  hint: widget.placeholder,
                  readonly: widget.readonly,
                ).copyWith(
                  isDense: true,
                  contentPadding: const EdgeInsets.fromLTRB(11, 9, 4, 9),
                  suffixIconConstraints: BoxConstraints(
                    minWidth: hasText && !widget.readonly ? 56 : 32,
                    minHeight: 32,
                  ),
                  suffixIcon: widget.readonly
                      ? Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text3,
                            ),
                          ),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (hasText)
                              IconButton(
                                tooltip: '清除',
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                constraints: xfCompactSuffixConstraints,
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: DunesColors.resolve(
                                    context,
                                    DunesColors.text3,
                                  ),
                                ),
                                onPressed: _clear,
                              ),
                            IconButton(
                              tooltip: _expanded ? '收起' : '展开',
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                              constraints: xfCompactSuffixConstraints,
                              icon: Icon(
                                _expanded
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: DunesColors.resolve(
                                  context,
                                  DunesColors.text3,
                                ),
                              ),
                              onPressed: () {
                                if (_expanded) {
                                  setState(() => _expanded = false);
                                } else {
                                  _openMenu(query: '');
                                }
                              },
                            ),
                          ],
                        ),
                ),
          ),
          if (showMenu) ...[
            const SizedBox(height: 6),
            XfPickerSuggestionList(
              itemCount: _filtered.length,
              selectedIndex: selectedIndex < 0 ? null : selectedIndex,
              labelOf: (i) => _filtered[i].label.isNotEmpty
                  ? _filtered[i].label
                  : _filtered[i].value,
              onSelect: (i) => _select(_filtered[i]),
            ),
          ] else if (!widget.readonly &&
              _touched &&
              _expanded &&
              _controller.text.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '未找到匹配选项，请换个关键词',
              style: DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _XflowUserPickerState extends State<_XflowUserPicker> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  List<Map<String, dynamic>> _results = const [];
  bool _loading = false;
  bool _searched = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    if (!widget.multiple) _controller.text = _displayName(widget.value);
    _focus.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) return;
    if (widget.readonly) return;
    final role = widget.roleCode?.trim() ?? '';
    if (role.isEmpty) return;
    if (_controller.text.trim().isNotEmpty) return;
    if (_results.isNotEmpty || _loading) return;
    _search('');
  }

  void _dismissSuggestions() {
    if (_results.isEmpty && !_searched && !_loading) return;
    setState(() {
      _results = const [];
      _searched = false;
      _loading = false;
    });
  }

  @override
  void didUpdateWidget(covariant _XflowUserPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.multiple && oldWidget.value != widget.value) {
      final next = _displayName(widget.value);
      // 聚焦时不回写，避免选人后重搜/改人被草稿刷新盖掉。
      if (!_focus.hasFocus && _controller.text != next) {
        _controller.text = next;
      }
    }
  }

  void _releaseFocus() {
    // scope 会让整页 FocusScope 吃掉后续点击，表现为「选完人进不了输入框」。
    _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  String _displayName(dynamic val) {
    if (val is Map) {
      final name = (val['name'] ?? val['displayName'] ?? '').toString().trim();
      final dept = (val['dept'] ?? val['departmentName'] ?? '')
          .toString()
          .trim();
      final title = (val['title'] ?? '').toString().trim();
      return [name, dept, title].where((e) => e.isNotEmpty).join(' · ');
    }
    return val?.toString() ?? '';
  }

  void _clearSelection() {
    _debounce?.cancel();
    setState(() {
      _controller.clear();
      _results = const [];
      _searched = false;
      _loading = false;
    });
    if (widget.multiple) return;
    widget.onChanged(null);
  }

  List<Map<String, dynamic>> _selectedUsers() {
    final raw = widget.value;
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    }
    if (raw is Map) return [Map<String, dynamic>.from(raw)];
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) return const [];
    return [
      {'name': text},
    ];
  }

  Map<String, dynamic> _userPayload(Map<String, dynamic> u) {
    final name = (u['displayName'] ?? u['name'] ?? '').toString().trim();
    return {
      'userId': u['userId'] ?? u['id'],
      'name': name,
      'dept': u['departmentName'] ?? u['dept'] ?? '',
      'title': u['title'] ?? u['positionName'] ?? '',
      'avatarUrl': u['avatarUrl'] ?? '',
      'avatarPreset': u['avatarPreset'] ?? '',
      'avatarObjectKey': u['avatarObjectKey'] ?? '',
    };
  }

  int _userSeed(Map<String, dynamic> u) {
    final raw = u['userId'] ?? u['id'];
    if (raw is num) return raw.toInt();
    return int.tryParse('$raw') ?? (u['name'] ?? '').hashCode;
  }

  String _userInitial(String name) {
    final text = name.trim();
    if (text.isEmpty) return '?';
    return String.fromCharCode(text.runes.first);
  }

  Widget _companionChip(Map<String, dynamic> user, int index) {
    final name = (user['name'] ?? user['displayName'] ?? '').toString().trim();
    final title = (user['title'] ?? '').toString().trim();
    final label = [name, title].where((e) => e.isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, const Color(0xFFF4F0FB)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _userAvatar(user, 22),
          const SizedBox(width: 6),
          Text(
            label.isEmpty ? '未命名' : label,
            style: DunesTypography.sans(
              fontSize: 12,
              color: DunesColors.resolve(context, DunesColors.text),
              context: context,
            ),
          ),
          if (!widget.readonly)
            GestureDetector(
              onTap: () => _removeUser(index),
              child: Padding(
                padding: const EdgeInsets.only(left: 4, right: 2),
                child: Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _userAvatar(Map<String, dynamic> u, double size) {
    final name = (u['displayName'] ?? u['name'] ?? '').toString();
    return ImUserAvatar(
      initial: _userInitial(name),
      seed: _userSeed(u),
      size: size,
      avatarUrl: '${u['avatarUrl'] ?? ''}',
      avatarPreset: '${u['avatarPreset'] ?? ''}',
      avatarObjectKey: '${u['avatarObjectKey'] ?? ''}',
    );
  }

  void _removeUser(int index) {
    final next = _selectedUsers();
    if (index < 0 || index >= next.length) return;
    next.removeAt(index);
    widget.onChanged(next);
  }

  void _selectUser(Map<String, dynamic> u) {
    final name = (u['displayName'] ?? u['name'] ?? '').toString().trim();
    if (name.isEmpty) return;
    _debounce?.cancel();
    if (widget.multiple) {
      final next = _selectedUsers()
          .where((row) => row['userId'] != null)
          .toList();
      final payload = _userPayload(u);
      final id = '${payload['userId'] ?? ''}';
      final exists = next.any(
        (row) => '${row['userId'] ?? ''}' == id && id.isNotEmpty,
      );
      if (!exists) next.add(payload);
      widget.onChanged(next);
      setState(() {
        _controller.clear();
        _results = const [];
        _searched = false;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _releaseFocus();
      });
      return;
    }
    final display = [
      name,
      (u['departmentName'] ?? u['dept'] ?? '').toString().trim(),
      (u['title'] ?? '').toString().trim(),
    ].where((e) => e.isNotEmpty).join(' · ');
    _controller.value = TextEditingValue(
      text: display,
      selection: TextSelection.collapsed(offset: display.length),
    );
    widget.onChanged(_userPayload(u));
    setState(() {
      _results = const [];
      _searched = false;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _releaseFocus();
    });
  }

  Future<void> _search(String q) async {
    final query = q.trim();
    final role = widget.roleCode?.trim() ?? '';
    if (widget.service == null || (query.isEmpty && role.isEmpty)) {
      setState(() {
        _results = const [];
        _searched = false;
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final rows = await widget.service!.searchOrgUsers(
        query,
        roleCode: widget.roleCode,
      );
      if (!mounted || _controller.text.trim() != query) {
        return;
      }
      setState(() {
        _results = rows;
        _searched = true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _searched = true;
        _results = const [];
      });
      showDunesToast(context, '人员搜索失败', kind: DunesToastKind.error);
    }
  }

  void _onQueryChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      if (_controller.text.trim() == q.trim()) _search(q);
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _controller.text.trim().isNotEmpty;
    return TapRegion(
      onTapOutside: (_) {
        _dismissSuggestions();
        _releaseFocus();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.multiple && _selectedUsers().isNotEmpty) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _selectedUsers().length; i++)
                  _companionChip(_selectedUsers()[i], i),
              ],
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: _controller,
            focusNode: _focus,
            readOnly: widget.readonly,
            enableInteractiveSelection: true,
            contextMenuBuilder: (context, editableTextState) {
              return DunesTextSelectionToolbar.editableText(
                editableTextState: editableTextState,
              );
            },
            decoration: xfSearchPickerDecoration(
              context: context,
              hint: widget.placeholder,
              readonly: widget.readonly,
              suffixIcon: widget.readonly
                  ? null
                  : xfSearchSuffixIcon(
                      context: context,
                      loading: _loading,
                      hasText: hasText,
                      readonly: widget.readonly,
                      onClear: _clearSelection,
                    ),
            ),
            minLines: 1,
            maxLines: _results.isEmpty ? 4 : 1,
            style: xfInputTextStyle(context: context),
            onTap: widget.readonly
                ? null
                : () {
                    if (!_focus.hasFocus) _focus.requestFocus();
                  },
            onChanged: widget.readonly ? null : _onQueryChanged,
          ),
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 6),
            XfPickerSuggestionList(
              itemCount: _results.length,
              labelOf: (i) {
                final u = _results[i];
                final name = (u['displayName'] ?? u['name'] ?? '')
                    .toString()
                    .trim();
                final dept = (u['departmentName'] ?? u['dept'] ?? '')
                    .toString()
                    .trim();
                final title = (u['title'] ?? '').toString().trim();
                return [
                  name,
                  dept,
                  title,
                ].where((e) => e.isNotEmpty).join(' · ');
              },
              onSelect: (i) => _selectUser(_results[i]),
              leadingOf: (i) => _userAvatar(_results[i], 28),
            ),
          ] else if (_searched && !_loading && hasText) ...[
            const SizedBox(height: 6),
            Text(
              '未找到匹配人员，请换个关键词',
              style: DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 受控文本输入：内部持有 controller，避免父级在每次 onChanged 后重建
/// 导致输入框丢焦点。仅当外部 value 与当前输入不一致（如导入/AI 填充）时同步。
class _XflowTextField extends StatefulWidget {
  const _XflowTextField({
    super.key,
    required this.value,
    required this.keyboardType,
    required this.minLines,
    required this.maxLines,
    required this.readOnly,
    required this.style,
    required this.decoration,
    required this.onChanged,
  });

  final String value;
  final TextInputType keyboardType;
  final int minLines;
  final int? maxLines;
  final bool readOnly;
  final TextStyle style;
  final InputDecoration decoration;
  final ValueChanged<String> onChanged;

  @override
  State<_XflowTextField> createState() => _XflowTextFieldState();
}

class _XflowTextFieldState extends State<_XflowTextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(covariant _XflowTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部值变化（导入 / AI 填充 / 重置）时同步到输入框；
    // 用户自己输入时 value 已与 controller 一致，不会触发，故不会打断输入。
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: _controller,
      keyboardType: widget.maxLines == null
          ? TextInputType.multiline
          : widget.keyboardType,
      textInputAction: widget.maxLines == null ? TextInputAction.newline : null,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      readOnly: widget.readOnly,
      enableInteractiveSelection: true,
      contextMenuBuilder: (context, editableTextState) {
        return DunesTextSelectionToolbar.editableText(
          editableTextState: editableTextState,
        );
      },
      style: widget.style,
      decoration: widget.decoration,
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      onChanged: widget.onChanged,
    );
  }
}

class _XflowProposalPicker extends StatefulWidget {
  const _XflowProposalPicker({
    required this.service,
    required this.value,
    required this.placeholder,
    required this.readonly,
    required this.onChanged,
    this.multiple = false,
    this.includeFunding = false,
    this.mineApproved = false,
    this.meta,
    this.fill = const {},
    this.currentEntity = '',
    this.currentAmount = '',
    this.onPatch,
  });

  final XflowService? service;
  final dynamic value;
  final String placeholder;
  final bool readonly;
  final void Function(dynamic value) onChanged;
  final bool multiple;
  final bool includeFunding;
  final bool mineApproved;
  final Map<String, dynamic>? meta;
  final Map<String, String> fill;
  final String currentEntity;
  final String currentAmount;
  final void Function(Map<String, dynamic> patch)? onPatch;

  @override
  State<_XflowProposalPicker> createState() => _XflowProposalPickerState();
}

class _XflowProposalPickerState extends State<_XflowProposalPicker> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  List<Map<String, dynamic>> _results = const [];
  bool _loading = false;
  bool _searched = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller.text = widget.multiple ? '' : _displayText(widget.value);
    _focus.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) return;
    if (widget.readonly) return;
    if (_controller.text.trim().isNotEmpty) return;
    if (_results.isNotEmpty || _loading) return;
    _search('');
  }

  void _dismissSuggestions() {
    if (_results.isEmpty && !_searched && !_loading) return;
    setState(() {
      _results = const [];
      _searched = false;
      _loading = false;
    });
  }

  void _releaseFocus() {
    _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  void _setControllerText(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void didUpdateWidget(covariant _XflowProposalPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.multiple) return;
    if (oldWidget.value != widget.value) {
      final next = _displayText(widget.value);
      if (!_focus.hasFocus && _controller.text != next) {
        _controller.text = next;
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  String _displayText(dynamic val) {
    if (val is Map) {
      final code = (val['code'] ?? val['proposalCode'] ?? '').toString().trim();
      final title = (val['title'] ?? val['name'] ?? '').toString().trim();
      if (code.isNotEmpty && title.isNotEmpty) return '$code · $title';
      if (code.isNotEmpty) return code;
      if (title.isNotEmpty) return title;
    }
    return val?.toString() ?? '';
  }

  void _clearSelection() {
    _debounce?.cancel();
    setState(() {
      _controller.clear();
      _results = const [];
      _searched = false;
      _loading = false;
    });
    if (widget.multiple) return;
    if (widget.mineApproved &&
        widget.onPatch != null &&
        widget.fill.isNotEmpty) {
      widget.onPatch!({for (final key in widget.fill.keys) key: ''});
    }
    widget.onChanged(null);
  }

  void _selectProposal(Map<String, dynamic> row) {
    final id = _int(row['proposalId'] ?? row['id'] ?? row['businessId']);
    final code = (row['code'] ?? '').toString().trim();
    final title = (row['title'] ?? row['name'] ?? '').toString().trim();
    if (widget.mineApproved) {
      unawaited(_selectApprovedMine(row, id: id, code: code, title: title));
      return;
    }
    final payload =
        row['source'] == linkedProposalSourceFunding || row['kind'] == 'funding'
        ? linkedProposalFundingPayload(
            id: id,
            code: code,
            title: title,
            projectName: linkedProposalProjectName(row),
          )
        : linkedProposalIntakePayload(
            id: id,
            code: code,
            title: title,
            kind: '${row['kind'] ?? ''}',
            projectName: linkedProposalProjectName(row),
          );
    if (widget.multiple) {
      _commitMultiple(payload);
      return;
    }
    widget.onChanged(payload);
    final label = code.isNotEmpty && title.isNotEmpty
        ? '$code · $title'
        : (code.isNotEmpty ? code : title);
    _debounce?.cancel();
    _setControllerText(label);
    setState(() {
      _results = const [];
      _searched = false;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _releaseFocus();
    });
  }

  Future<void> _selectApprovedMine(
    Map<String, dynamic> row, {
    required int id,
    required String code,
    required String title,
  }) async {
    Map<String, dynamic>? formData;
    final businessType = (row['businessType'] ?? '').toString().trim();
    if (widget.service != null && id > 0 && businessType.isNotEmpty) {
      try {
        final detail = await widget.service!.fetchSubmissionDetail(
          businessType: businessType,
          businessId: id,
        );
        formData = detail.formData;
      } catch (_) {
        try {
          final detail = await widget.service!.fetchProposalDetail(id);
          formData = detail.formValues;
        } catch (_) {}
      }
    }
    final source = flattenApprovedDocSource(row, formData);
    if (widget.meta?['entityField'] != null) {
      if (widget.service == null ||
          widget.currentEntity.trim().isEmpty ||
          widget.currentAmount.trim().isEmpty) {
        if (mounted)
          showDunesToast(context, '请先填写报销主体和报销金额', kind: DunesToastKind.error);
        return;
      }
      try {
        source.addAll(
          await widget.service!.previewReimbursementAdvance(
            loanId: id,
            entity: widget.currentEntity.trim(),
            amount: widget.currentAmount.trim(),
          ),
        );
      } catch (error) {
        if (mounted)
          showDunesToast(context, '$error', kind: DunesToastKind.error);
        return;
      }
    }
    final pickedEntity = advanceEntityText(source);
    final current = widget.currentEntity.trim();
    if (current.isNotEmpty &&
        pickedEntity.isNotEmpty &&
        current != pickedEntity) {
      if (!mounted) return;
      showDunesToast(
        context,
        '这张借支属于$pickedEntity，只能冲抵$current的报销',
        kind: DunesToastKind.error,
      );
      setState(() {
        _results = const [];
        _loading = false;
      });
      return;
    }
    final payload = <String, dynamic>{
      'proposalId': id,
      'businessId': id,
      'code': code.isNotEmpty ? code : '${source['code'] ?? ''}'.trim(),
      'title': title.isNotEmpty ? title : '${source['title'] ?? ''}'.trim(),
      'businessType': businessType,
      'templateKey': '${row['templateKey'] ?? ''}',
      'source': 'approved_mine',
    };
    if (widget.multiple) {
      _commitMultiple(payload);
      return;
    }
    final patch = <String, dynamic>{
      ...fillFromApprovedDoc(widget.fill, source),
    };
    if (widget.onPatch != null) {
      widget.onPatch!({...patch});
      widget.onChanged(payload);
    } else {
      widget.onChanged(payload);
    }
    final label = _displayText(payload);
    _debounce?.cancel();
    _setControllerText(label);
    setState(() {
      _results = const [];
      _searched = false;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _releaseFocus();
    });
  }

  int _int(dynamic v) {
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  void _commitMultiple(Map<String, dynamic> payload) {
    widget.onChanged(appendProposalSelection(widget.value, payload));
    _debounce?.cancel();
    setState(() {
      _controller.clear();
      _results = const [];
      _searched = false;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _releaseFocus();
    });
  }

  void _removeProposal(int index) {
    final next = proposalSelectionList(widget.value);
    if (index < 0 || index >= next.length) return;
    next.removeAt(index);
    widget.onChanged(next.isEmpty ? null : next);
  }

  Widget _proposalChip(Map<String, dynamic> item, int index) {
    final label = formatProposalDisplay(item);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(
        color: DunesColors.resolve(context, const Color(0xFFF4F0FB)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              label.isEmpty ? '已选单据' : label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: DunesTypography.sans(
                fontSize: 12,
                color: DunesColors.resolve(context, DunesColors.text),
                context: context,
              ),
            ),
          ),
          if (!widget.readonly)
            GestureDetector(
              onTap: () => _removeProposal(index),
              child: Padding(
                padding: const EdgeInsets.only(left: 4, right: 2),
                child: Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _search(String q) async {
    if (widget.service == null) {
      setState(() {
        _results = const [];
        _searched = false;
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final rows = <Map<String, dynamic>>[
        ...(widget.mineApproved
            ? await widget.service!.searchMyApprovedDocs(
                query: q,
                meta: widget.meta,
              )
            : await widget.service!.searchCompletedProposalIntakes(q)),
      ];
      if (widget.includeFunding && !widget.mineApproved) {
        try {
          final funding = await widget.service!.fetchApprovedFundingProposals(
            query: q,
            pageSize: 100,
          );
          final items = funding['items'];
          if (items is List) {
            rows.addAll(items.whereType<Map>().map(Map<String, dynamic>.from));
          }
        } catch (_) {
          if (mounted && _controller.text.trim() == q.trim()) {
            showDunesToast(context, '资金提案加载失败，请重试', kind: DunesToastKind.error);
          }
        }
      }
      if (!mounted || _controller.text.trim() != q.trim()) {
        return;
      }
      setState(() {
        _results = rows;
        _searched = true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _searched = true;
        _results = const [];
      });
      showDunesToast(context, '提案搜索失败', kind: DunesToastKind.error);
    }
  }

  void _onQueryChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      if (_controller.text.trim() == q.trim()) _search(q);
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _controller.text.trim().isNotEmpty;
    final selected = widget.multiple
        ? proposalSelectionList(widget.value)
        : const <Map<String, dynamic>>[];
    return TapRegion(
      onTapOutside: (_) {
        _dismissSuggestions();
        _releaseFocus();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (selected.isNotEmpty) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < selected.length; i++)
                  _proposalChip(selected[i], i),
              ],
            ),
            if (!widget.readonly) const SizedBox(height: 8),
          ],
          if (!widget.readonly || selected.isEmpty)
            TextField(
              controller: _controller,
              focusNode: _focus,
              readOnly: widget.readonly,
              decoration: xfSearchPickerDecoration(
                context: context,
                hint: selected.isEmpty ? widget.placeholder : '继续添加',
                suffixIcon: xfSearchSuffixIcon(
                  context: context,
                  loading: _loading,
                  hasText: hasText,
                  readonly: widget.readonly,
                  onClear: _clearSelection,
                ),
              ),
              minLines: 1,
              maxLines: _results.isEmpty ? 4 : 1,
              style: xfInputTextStyle(context: context),
              onTap: widget.readonly
                  ? null
                  : () {
                      if (!_focus.hasFocus) _focus.requestFocus();
                    },
              onChanged: widget.readonly ? null : _onQueryChanged,
            ),
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 6),
            XfPickerSuggestionList(
              itemCount: _results.length,
              labelOf: (i) {
                final row = _results[i];
                final code = (row['code'] ?? '').toString().trim();
                final title = (row['title'] ?? row['name'] ?? '')
                    .toString()
                    .trim();
                if (code.isNotEmpty && title.isNotEmpty) {
                  final kind = row['kind'] == 'funding'
                      ? '资金'
                      : row['kind'] == 'purchase'
                      ? '采购'
                      : '销售';
                  return '${widget.mineApproved ? '' : '[$kind] '}$code · $title';
                }
                return code.isNotEmpty ? code : title;
              },
              onSelect: (i) => _selectProposal(_results[i]),
            ),
          ] else if (_searched && !_loading && hasText) ...[
            const SizedBox(height: 6),
            Text(
              '无匹配提案',
              style: DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 通用远程搜索：行为完全由 [XflowRemoteSearchConfig] 驱动，无业务硬编码。
class _XflowRemoteSearchPicker extends StatefulWidget {
  const _XflowRemoteSearchPicker({
    required this.service,
    required this.config,
    required this.fieldKey,
    required this.value,
    required this.placeholder,
    required this.readonly,
    required this.onFieldChanged,
    this.scopeValues,
    this.onPatch,
  });

  final XflowService? service;
  final XflowRemoteSearchConfig config;
  final String fieldKey;
  final dynamic value;
  final String placeholder;
  final bool readonly;
  final XflowFieldChanged onFieldChanged;

  /// 分组作用域：fill 展示与回填都读/写这张 map，不写顶层 form。
  final Map<String, dynamic>? scopeValues;
  final void Function(Map<String, dynamic> patch)? onPatch;

  @override
  State<_XflowRemoteSearchPicker> createState() =>
      _XflowRemoteSearchPickerState();
}

class _XflowRemoteSearchPickerState extends State<_XflowRemoteSearchPicker> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  List<Map<String, dynamic>> _results = const [];
  bool _loading = false;
  bool _searched = false;
  Timer? _debounce;
  bool _fromFill = false;
  String _selectedFullLabel = '';

  XflowRemoteSearchConfig get _cfg => widget.config;

  bool get _useFillDisplay =>
      widget.scopeValues != null && _cfg.fill.length > 1;

  @override
  void initState() {
    super.initState();
    _fromFill =
        _useFillDisplay && _cfg.fillDisplayOf(widget.scopeValues).isNotEmpty;
    _selectedFullLabel = _resolvedDisplay();
    _controller.text = _selectedFullLabel;
  }

  @override
  void didUpdateWidget(covariant _XflowRemoteSearchPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_useFillDisplay) {
      final next = _keepSelectedDisplay(_resolvedDisplay());
      if (!_focus.hasFocus && _controller.text != next) {
        _controller.text = next;
      }
      return;
    }
    if (oldWidget.value != widget.value) {
      final next = _keepSelectedDisplay(_displayText(widget.value));
      // 仅在外部写入（回填/导入）且输入框未聚焦时同步，避免打断手输。
      if (!_focus.hasFocus && _controller.text != next) {
        _controller.text = next;
      }
    }
  }

  String _keepSelectedDisplay(String incoming) {
    final selected = _selectedFullLabel.trim();
    final next = incoming.trim();
    if (selected.isEmpty) return incoming;
    if (next.isEmpty) {
      _selectedFullLabel = '';
      return incoming;
    }
    if (selected == next ||
        selected.contains(next) ||
        next.contains(selected)) {
      return selected;
    }
    _selectedFullLabel = incoming;
    return incoming;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _dismissSuggestions() {
    if (_results.isEmpty && !_searched && !_loading) return;
    setState(() {
      _results = const [];
      _searched = false;
      _loading = false;
    });
  }

  void _releaseFocus() {
    // 默认 unfocus 会让整页 FocusScope 吃掉后续点击，表现为「选完进不了输入框」。
    _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  void _setControllerText(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  String _resolvedDisplay() {
    if (_useFillDisplay && _fromFill) {
      final joined = _cfg.fillDisplayOf(widget.scopeValues);
      if (joined.isNotEmpty) return joined;
    }
    return _displayText(widget.value);
  }

  String _displayText(dynamic val) {
    if (val == null) return '';
    if (val is Map) {
      for (final key in ['label', 'cityName', 'name', 'value']) {
        final text = '${val[key] ?? ''}'.trim();
        if (text.isNotEmpty) return text;
      }
    }
    return val.toString();
  }

  String _errorMessage(Object e) {
    final raw = e.toString();
    if (raw.startsWith('Exception: ')) {
      return raw.substring('Exception: '.length).trim();
    }
    return raw.trim().isEmpty ? '搜索失败' : raw.trim();
  }

  void _writeMany(Map<String, dynamic> patch) {
    final onPatch = widget.onPatch;
    if (onPatch != null) {
      onPatch(patch);
      return;
    }
    for (final entry in patch.entries) {
      widget.onFieldChanged(entry.key, entry.value);
    }
  }

  void _clearSelection() {
    _debounce?.cancel();
    setState(() {
      _controller.clear();
      _results = const [];
      _searched = false;
      _loading = false;
      _fromFill = false;
      _selectedFullLabel = '';
    });
    if (widget.onPatch != null) {
      final patch = <String, dynamic>{widget.fieldKey: ''};
      for (final key in _cfg.fill.keys) {
        patch[key] = '';
      }
      widget.onPatch!(patch);
      return;
    }
    widget.onFieldChanged(widget.fieldKey, '');
  }

  bool get _canUseTyped {
    if (!_cfg.allowManual || widget.readonly) return false;
    final typed = _controller.text.trim();
    if (typed.isEmpty || !_searched || _loading) return false;
    for (final row in _results) {
      final label = _cfg.labelOf(row).trim();
      final name = '${row['cityName'] ?? row['name'] ?? ''}'.trim();
      if (label == typed || name == typed) return false;
    }
    return true;
  }

  void _useTypedCity(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    _debounce?.cancel();
    if (widget.onPatch != null) {
      widget.onPatch!({widget.fieldKey: text});
    } else {
      widget.onFieldChanged(widget.fieldKey, text);
    }
    _setControllerText(text);
    setState(() {
      _results = const [];
      _searched = false;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _releaseFocus();
    });
  }

  void _selectRow(Map<String, dynamic> row) {
    final patch = <String, dynamic>{};
    final value = _cfg.valueOf(row);
    if (_cfg.storeObject) {
      final obj = <String, dynamic>{'label': _cfg.labelOf(row)};
      if (value != null) obj['value'] = value;
      for (final key in <String>[
        ..._cfg.valueFields,
        ..._cfg.labelFields,
        'cityId',
        'cityName',
        'provinceName',
      ]) {
        final raw = row[key];
        if (raw == null) continue;
        final text = '$raw'.trim();
        if (text.isNotEmpty) obj[key] = raw is num ? raw : text;
      }
      patch[widget.fieldKey] = obj;
    } else if (value != null) {
      patch[widget.fieldKey] = value;
    }
    patch.addAll(_cfg.fillPatches(row));
    _fromFill = _useFillDisplay;
    final fallback = _fromFill
        ? _cfg.fillDisplayOf(<String, dynamic>{
            ...?widget.scopeValues,
            ...patch,
          })
        : (_cfg.storeObject
              ? _displayText(patch[widget.fieldKey])
              : (patch.containsKey(widget.fieldKey)
                    ? '${patch[widget.fieldKey]}'
                    : _controller.text));
    final display = _cfg.selectedDisplayOf(row, fallback: fallback);
    _selectedFullLabel = display;
    if (_cfg.storeObject && patch[widget.fieldKey] is Map) {
      (patch[widget.fieldKey] as Map)['label'] = display;
    }
    _debounce?.cancel();
    _setControllerText(display);
    _writeMany(patch);
    setState(() {
      _results = const [];
      _searched = false;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _releaseFocus();
    });
  }

  Future<void> _search(String q) async {
    final query = q.trim();
    if (widget.service == null || query.length < _cfg.minChars) {
      setState(() {
        _results = const [];
        _searched = false;
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final rows = await widget.service!.searchRemote(
        path: _cfg.path,
        queryParam: _cfg.queryParam,
        query: query,
      );
      if (!mounted || _controller.text.trim() != query) {
        return;
      }
      setState(() {
        _results = _dedupeRows(rows);
        _searched = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _searched = true;
        _results = const [];
      });
      showDunesToast(context, _errorMessage(e), kind: DunesToastKind.error);
    }
  }

  /// 同一公司有多个账户时白名单会返回多行；显示和回填完全相同的只留一条。
  List<Map<String, dynamic>> _dedupeRows(List<Map<String, dynamic>> rows) {
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final row in rows) {
      final key = [
        _cfg.labelOf(row),
        _cfg.valueOf(row) ?? '',
        for (final source in _cfg.fill.values) '${row[source] ?? ''}'.trim(),
      ].join('\u0001');
      if (seen.add(key)) out.add(row);
    }
    return out;
  }

  void _onQueryChanged(String q) {
    _selectedFullLabel = '';
    _fromFill = false;
    if (!widget.readonly && _cfg.allowManual) {
      if (widget.onPatch != null) {
        widget.onPatch!({widget.fieldKey: q});
      } else {
        widget.onFieldChanged(widget.fieldKey, q);
      }
    }
    _debounce?.cancel();
    final wait = Duration(milliseconds: _cfg.debounceMs);
    _debounce = Timer(wait, () {
      if (!mounted) return;
      if (_controller.text.trim() == q.trim()) _search(q);
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _controller.text.trim().isNotEmpty;
    return TapRegion(
      onTapOutside: (_) {
        _dismissSuggestions();
        _releaseFocus();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            focusNode: _focus,
            readOnly: widget.readonly,
            enableInteractiveSelection: true,
            contextMenuBuilder: (context, editableTextState) {
              return DunesTextSelectionToolbar.editableText(
                editableTextState: editableTextState,
              );
            },
            decoration: xfSearchPickerDecoration(
              context: context,
              hint: widget.placeholder,
              suffixIcon: xfSearchSuffixIcon(
                context: context,
                loading: _loading,
                hasText: hasText,
                readonly: widget.readonly,
                onClear: _clearSelection,
              ),
            ),
            minLines: 1,
            maxLines: _results.isEmpty ? 4 : 1,
            style: xfInputTextStyle(context: context),
            onTap: widget.readonly
                ? null
                : () {
                    if (!_focus.hasFocus) _focus.requestFocus();
                  },
            onChanged: widget.readonly ? null : _onQueryChanged,
          ),
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 6),
            XfPickerSuggestionList(
              itemCount: _results.length + (_canUseTyped ? 1 : 0),
              labelOf: (i) {
                if (i >= _results.length)
                  return '使用「${_controller.text.trim()}」';
                return _cfg.labelOf(_results[i]);
              },
              onSelect: (i) {
                if (i >= _results.length) {
                  _useTypedCity(_controller.text);
                  return;
                }
                _selectRow(_results[i]);
              },
            ),
          ] else if (_searched && !_loading && hasText) ...[
            const SizedBox(height: 6),
            if (_cfg.allowManual)
              XfPickerSuggestionList(
                itemCount: 1,
                labelOf: (_) => '使用「${_controller.text.trim()}」',
                onSelect: (_) => _useTypedCity(_controller.text),
              )
            else
              Text(
                '无匹配结果',
                style: DunesTypography.sans(
                  fontSize: 11,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  context: context,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

extension on Iterable<XflowField> {
  XflowField? get firstOrNull {
    if (isEmpty) return null;
    return first;
  }
}

class _XflowTagInput extends StatefulWidget {
  const _XflowTagInput({super.key, required this.hint, required this.onSubmit});

  final String hint;
  final ValueChanged<String> onSubmit;

  @override
  State<_XflowTagInput> createState() => _XflowTagInputState();
}

class _XflowTagInputState extends State<_XflowTagInput> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit([String? raw]) {
    final text = (raw ?? _controller.text).trim();
    if (text.isEmpty) return;
    widget.onSubmit(text);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      style: xfInputTextStyle(context: context),
      textInputAction: TextInputAction.done,
      decoration: xfInputDecoration(context: context, hint: widget.hint),
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      onSubmitted: _submit,
      onChanged: (text) {
        if (text.contains(',') || text.contains('，')) {
          final parts = text.split(RegExp('[,，]'));
          for (var i = 0; i < parts.length - 1; i++) {
            _submit(parts[i]);
          }
          _controller.text = parts.last;
          _controller.selection = TextSelection.collapsed(
            offset: _controller.text.length,
          );
        }
      },
    );
  }
}
