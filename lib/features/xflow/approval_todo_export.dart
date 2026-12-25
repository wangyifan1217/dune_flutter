import 'xflow_models.dart';

String approvalTodoCsvCell(String value) {
  final text = value
      .replaceAll('\r\n', ' ')
      .replaceAll('\n', ' ')
      .replaceAll('\r', ' ');
  if (text.contains(',') || text.contains('"')) {
    return '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

String approvalTodoStatusText(XflowProposalItem item) {
  final key = (item.todoHint?.status ?? item.status).toUpperCase();
  return switch (key) {
    'OPEN' => '待办理',
    'DONE' => '已办理',
    'PENDING' => '审批中',
    'APPROVED' => '已通过',
    'REJECTED' => '已驳回',
    'CANCELLED' => '已取消',
    _ => key,
  };
}

String _stamp(DateTime? time) {
  if (time == null) return '';
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

String approvalTodoDateFilterLabel(
  String preset, {
  DateTime? customStart,
  DateTime? customEnd,
}) {
  switch (preset) {
    case 'TODAY':
      return '今天';
    case 'LAST_7':
      return '近7天';
    case 'LAST_30':
      return '近30天';
    case 'THIS_MONTH':
      return '本月';
    case 'CUSTOM':
      if (customStart != null && customEnd != null) {
        String two(int n) => n.toString().padLeft(2, '0');
        final s = '${two(customStart.month)}-${two(customStart.day)}';
        final e = '${two(customEnd.month)}-${two(customEnd.day)}';
        return '$s~$e';
      }
      return '自定义';
    default:
      return '全部时间';
  }
}

bool approvalTodoMatchesDateFilter(
  DateTime? createdAt, {
  required String preset,
  DateTime? customStart,
  DateTime? customEnd,
  DateTime? now,
}) {
  if (preset == 'ALL' || preset.isEmpty) return true;
  if (createdAt == null) return false;
  final current = (now ?? DateTime.now()).toLocal();
  final today = DateTime(current.year, current.month, current.day);
  final local = createdAt.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  switch (preset) {
    case 'TODAY':
      return day == today;
    case 'LAST_7':
      final start = today.subtract(const Duration(days: 6));
      return !day.isBefore(start) && !day.isAfter(today);
    case 'LAST_30':
      final start = today.subtract(const Duration(days: 29));
      return !day.isBefore(start) && !day.isAfter(today);
    case 'THIS_MONTH':
      final start = DateTime(today.year, today.month, 1);
      final end = DateTime(today.year, today.month + 1, 0);
      return !day.isBefore(start) && !day.isAfter(end);
    case 'CUSTOM':
      if (customStart == null || customEnd == null) return true;
      final start = DateTime(
        customStart.year,
        customStart.month,
        customStart.day,
      );
      final end = DateTime(customEnd.year, customEnd.month, customEnd.day);
      return !day.isBefore(start) && !day.isAfter(end);
    default:
      return true;
  }
}

String approvalTodoInvoiceFilterLabel(String filter) {
  switch (filter.toUpperCase()) {
    case 'NEED_URGE':
      return '需催办';
    case 'RETURNED':
      return '已回票';
    case 'NOT_REQUIRED':
      return '无需回票';
    default:
      return '全部回票';
  }
}

bool _isInvoiceUrgeActionItem(XflowProposalItem item) {
  final action = (item.primaryAction ?? '').trim().toUpperCase();
  final title = (item.actionTitle ?? '').trim();
  if (title.contains('签回')) return false;
  if (title.contains('催办回票')) return true;
  return action == 'URGE' && title.contains('回票');
}

bool _isOpenTaskTodo(XflowProposalItem item) {
  final todoStatus = (item.todoHint?.status ?? '').trim().toUpperCase();
  if (todoStatus == 'OPEN') return true;
  if (todoStatus.isEmpty) {
    final status = item.status.trim().toUpperCase();
    return status == 'OPEN' ||
        ((item.todoHint?.id ?? 0) > 0 && status == 'PENDING');
  }
  return false;
}

String approvalTodoInvoiceStatusKey(XflowProposalItem item) {
  // 与列表上的紫色「催办回票」按钮保持一致：待办仍为 OPEN 且动作是催办回票时，
  // 即便后端暂未下发 invoiceReturnStatus 或误标为其它状态，也应计入「需催办」。
  if (_isOpenTaskTodo(item) && _isInvoiceUrgeActionItem(item)) {
    return 'NEED_URGE';
  }
  final raw = (item.invoiceReturnStatus ?? '').trim().toUpperCase();
  if (raw == 'NEED_URGE' || raw == 'RETURNED' || raw == 'NOT_REQUIRED') {
    return raw;
  }
  final sub = (item.tag1 ?? '').trim();
  if (sub == '已付待回票' || sub == '欠票待补传' || sub == '已上传待核验') {
    return 'NEED_URGE';
  }
  final action = (item.primaryAction ?? '').trim().toUpperCase();
  if (_isOpenTaskTodo(item) &&
      (action == 'UPLOAD_INVOICE' || action == 'VERIFY_INVOICE')) {
    return 'NEED_URGE';
  }
  return 'NOT_REQUIRED';
}

bool approvalTodoMatchesInvoiceFilter(
  XflowProposalItem item, {
  required String filter,
}) {
  final key = filter.trim().toUpperCase();
  if (key.isEmpty || key == 'ALL') return true;
  return approvalTodoInvoiceStatusKey(item) == key;
}

String approvalTodoInvoiceStatusText(XflowProposalItem item) {
  final key = approvalTodoInvoiceStatusKey(item);
  final detail = (item.invoiceReturnDetail ?? '').trim();
  if (detail.isNotEmpty && !(key == 'NEED_URGE' && detail == '无需回票')) {
    return detail;
  }
  return switch (key) {
    'NEED_URGE' => '需催办',
    'RETURNED' => '已回票',
    _ => '无需回票',
  };
}

/// 当前审批待办列表的 CSV。首行带 UTF-8 BOM，方便 Excel 打开中文。
String approvalTodoCsv(List<XflowProposalItem> items) {
  final lines = <String>[
    '编号,单据名称,提交人,办理动作,待办状态,模板,摘要,创建时间,回票状态',
  ];
  for (final item in items) {
    final summary = item.highlights
        .map((row) => '${row.label}:${row.value}')
        .join('；');
    lines.add(
      [
        item.code,
        item.title,
        item.createdByName,
        item.actionTitle ?? item.primaryAction ?? '',
        approvalTodoStatusText(item),
        item.templateKey ?? '',
        summary,
        _stamp(item.createdAt),
        approvalTodoInvoiceStatusText(item),
      ].map(approvalTodoCsvCell).join(','),
    );
  }
  return '\uFEFF${lines.join('\n')}\n';
}
