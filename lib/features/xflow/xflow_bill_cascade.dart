String xflowBillFormatYmd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String xflowBillFormatYm(DateTime d) =>
    '${d.year} / ${d.month.toString().padLeft(2, '0')}';

({DateTime start, DateTime end}) xflowBillMonthBounds(DateTime month) {
  final start = DateTime(month.year, month.month, 1);
  final end = DateTime(month.year, month.month + 1, 0);
  return (start: start, end: end);
}

({DateTime start, DateTime end})? xflowBillNormalizePeriod({
  DateTime? start,
  DateTime? end,
}) {
  if (start == null || end == null) return null;
  if (end.isBefore(start)) return (start: end, end: start);
  return (start: start, end: end);
}

DateTime? xflowBillParseInstant(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final cleaned = s.contains('.') && RegExp(r'\d{2}:\d{2}:\d{2}\.').hasMatch(s)
      ? s.split('.').first
      : s;
  for (final fmt in [
    'yyyy-MM-dd HH:mm:ss',
    'yyyy-MM-ddTHH:mm:ss',
    'yyyy-MM-dd',
    'yyyy.MM.dd',
    'yyyy/MM/dd',
  ]) {
    try {
      return DateTime.parse(
        fmt == 'yyyy-MM-dd HH:mm:ss'
            ? cleaned.replaceFirst(' ', 'T')
            : fmt == 'yyyy.MM.dd'
            ? cleaned.replaceAll('.', '-')
            : fmt == 'yyyy/MM/dd'
            ? cleaned.replaceAll('/', '-')
            : cleaned,
      );
    } catch (_) {}
  }
  return DateTime.tryParse(cleaned);
}

String xflowBillCompactPeriod(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  const seps = [' 至 ', '至', ' 到 ', '到', ' ~ ', '~', ' — ', '—'];
  String? sep;
  for (final cand in seps) {
    if (s.contains(cand)) {
      sep = cand;
      break;
    }
  }
  if (sep == null) {
    if (s.contains(':')) {
      final t = xflowBillParseInstant(s);
      if (t != null) return xflowBillFormatYmd(t);
    }
    return s;
  }
  final parts = s.split(sep);
  if (parts.length < 2) return s;
  final start = xflowBillParseInstant(parts[0]);
  final end = xflowBillParseInstant(parts.sublist(1).join(sep));
  if (start == null || end == null) return s;
  var startD = DateTime(start.year, start.month, start.day);
  var endD = DateTime(end.year, end.month, end.day);
  if (endD.isBefore(startD)) {
    final tmp = startD;
    startD = endD;
    endD = tmp;
  }
  if (startD == endD) return xflowBillFormatYmd(startD);
  final last = DateTime(startD.year, startD.month + 1, 0);
  if (startD.day == 1 && endD == last) {
    return '${startD.year}.${startD.month.toString().padLeft(2, '0')}';
  }
  if (startD.year == endD.year) {
    String md(DateTime d) =>
        '${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
    return '${md(startD)}-${md(endD)}';
  }
  return '${xflowBillFormatYmd(startD)} 至 ${xflowBillFormatYmd(endD)}';
}

num? xflowBillNum(dynamic raw) {
  if (raw is num) return raw;
  if (raw == null) return null;
  return num.tryParse(raw.toString().trim());
}

int? xflowBillId(dynamic raw) {
  if (raw is Map) {
    return xflowBillId(raw['billId'] ?? raw['id']);
  }
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  return int.tryParse('${raw ?? ''}'.trim());
}

bool xflowBillHasId(Map row, int id) => xflowBillId(row) == id;

double xflowBillPrimaryRemaining(Map row, String remainingKind) {
  if (remainingKind.trim() == 'invoice') {
    return (xflowBillNum(row['remainingInvoiceable']) ??
            xflowBillNum(row['remainingInvoiceAmount']) ??
            0)
        .toDouble();
  }
  return (xflowBillNum(row['remainingPayable']) ??
          ((xflowBillNum(row['billAmount']) ?? 0) -
              (xflowBillNum(row['paidAmount']) ?? 0)))
      .toDouble()
      .clamp(0, double.infinity)
      .toDouble();
}

/// 汇总时保留负余额；单笔展示仍使用接口给出的非负剩余金额。
double xflowBillCalculationRemaining(Map row, String remainingKind) {
  if (remainingKind.trim() == 'invoice') {
    return xflowBillPrimaryRemaining(row, remainingKind);
  }
  final billAmount = xflowBillNum(row['billAmount']);
  if (billAmount != null) {
    final rawRemaining = billAmount - (xflowBillNum(row['paidAmount']) ?? 0);
    if (rawRemaining < 0) return rawRemaining.toDouble();
  }
  return (xflowBillNum(row['remainingPayable']) ??
          (billAmount == null
              ? 0
              : billAmount - (xflowBillNum(row['paidAmount']) ?? 0)))
      .toDouble();
}

List<String> xflowBillAmountLabels(
  String remainingKind, {
  String billDirection = '',
}) {
  if (remainingKind.trim() == 'invoice') {
    return const ['默认金额', '已开票', '剩余可开'];
  }
  if (billDirection.toUpperCase() == 'AR') {
    return const ['默认金额', '已收', '剩余应收'];
  }
  return const ['默认金额', '已付', '剩余应付'];
}

String xflowBillText(dynamic raw) {
  if (raw == null) return '';
  if (raw is List) {
    return raw.map(xflowBillText).where((e) => e.isNotEmpty).join('、');
  }
  if (raw is Map) {
    for (final key in const ['provinceName', 'name', 'label', 'province']) {
      final text = xflowBillText(raw[key]);
      if (text.isNotEmpty) return text;
    }
    return '';
  }
  final text = '$raw'.trim();
  if (text.isEmpty || text == 'null' || text == '<nil>') return '';
  return text;
}

/// 资管账单上的业务省份。同一渠道、同一个月会按省拆成多张账单。
String xflowBillProvinceOf(Map row) {
  const keys = [
    'provinceName',
    'province',
    'provinceNames',
    'areaName',
    'regionName',
    'bizProvince',
    'bizProvinceName',
    'coverageProvince',
  ];
  for (final key in keys) {
    final text = xflowBillText(row[key]);
    if (text.isNotEmpty && text.length <= 64) return text;
  }
  for (final entry in row.entries) {
    final key = entry.key.toString().toLowerCase();
    if (!key.contains('province')) continue;
    final text = xflowBillText(entry.value);
    if (text.isNotEmpty && text.length <= 64) return text;
  }
  return '';
}

String xflowBillTypeNameOf(Map row) {
  final name = '${row['billTypeName'] ?? ''}'.trim();
  if (name.isNotEmpty) return name;
  return '${row['billTypeCode'] ?? ''}'.trim();
}

String xflowBillProjectNameOf(Map row) => '${row['projectName'] ?? ''}'.trim();

String xflowBillTypeProjectLine(Map row) {
  return [
    xflowBillTypeNameOf(row),
    xflowBillProjectNameOf(row),
  ].where((e) => e.isNotEmpty).join(' · ');
}

String xflowBillLabelOf(Map row) {
  final period = xflowBillCompactPeriod('${row['billPeriod'] ?? ''}');
  final parts = [
    '${row['ourEntityName'] ?? ''}'.trim(),
    '${row['counterpartyName'] ?? ''}'.trim(),
    period,
  ].where((e) => e.isNotEmpty).toList();
  final province = xflowBillProvinceOf(row);
  var composed = parts.join(' - ');
  if (province.isNotEmpty && !parts.contains(province)) {
    composed = composed.isEmpty ? province : '$composed · $province';
  }
  if (composed.isNotEmpty) return composed;
  final label = '${row['label'] ?? ''}'.trim();
  if (label.isEmpty) return '';
  if (province.isEmpty || label.contains(province)) return label;
  return '$label · $province';
}

String xflowBillMoney(dynamic raw) {
  final n = xflowBillNum(raw);
  if (n == null) return '—';
  return '${n.toStringAsFixed(2)} 元';
}

/// 未对账时接口把对账金额记为 0。
double xflowBillReconcileAmount(Map row) =>
    (xflowBillNum(row['reconcileAmount']) ?? 0).toDouble();

double xflowBillPnlAmount(Map row) =>
    (xflowBillNum(row['pnlAmount']) ?? 0).toDouble();

/// 列表没有逐条差异原因，整单备注在 reconcileRemark。
String xflowBillReconcileRemark(Map row) =>
    xflowBillText(row['reconcileRemark']);

const xflowBillReconcileBlockedHint = '需要对账才能进行审批';

/// 空值按未对账。取值与资管 AmBillConstants.ReconcileStatus 一致。
String xflowBillReconcileStatus(Map row) {
  switch (xflowBillText(row['reconcileStatus']).toUpperCase()) {
    case 'PARTIAL':
      return 'PARTIAL';
    case 'RECONCILED':
      return 'RECONCILED';
    default:
      return 'UNRECONCILED';
  }
}

String xflowBillReconcileStatusLabel(Map row) {
  final label = xflowBillText(row['reconcileStatusLabel']);
  if (label.isNotEmpty) return label;
  switch (xflowBillReconcileStatus(row)) {
    case 'PARTIAL':
      return '部分对账';
    case 'RECONCILED':
      return '已对账';
    default:
      return '未对账';
  }
}

bool xflowBillReconcileSelectable(Map row) =>
    xflowBillReconcileStatus(row) != 'UNRECONCILED';

String? xflowUnreconciledBillProblem({
  required String label,
  required dynamic value,
}) {
  final blocked = xflowBillSelectedList(
    value,
  ).where((row) => !xflowBillReconcileSelectable(row)).length;
  if (blocked == 0) return null;
  final name = label.trim().isEmpty ? '关联账单' : label.trim();
  return '$name含未对账账单，需要对账才能进行审批';
}

List<String> xflowBillAmountValues(Map row, String remainingKind) {
  final mid = remainingKind.trim() == 'invoice'
      ? xflowBillMoney(row['invoiceAmount'])
      : xflowBillMoney(row['paidAmount']);
  return [
    xflowBillMoney(row['billAmount']),
    mid,
    xflowBillMoney(xflowBillPrimaryRemaining(row, remainingKind)),
  ];
}

String xflowBillAmountLine(
  Map row,
  String remainingKind, {
  String billDirection = '',
}) {
  final labels = xflowBillAmountLabels(
    remainingKind,
    billDirection: billDirection,
  );
  final values = xflowBillAmountValues(row, remainingKind);
  return '${labels[0]} ${values[0]}  ·  ${labels[1]} ${values[1]}  ·  ${labels[2]} ${values[2]}';
}

double xflowBillSelectedRemainingSum(
  List<Map<String, dynamic>> rows,
  String remainingKind,
) {
  var sum = 0.0;
  for (final row in rows) {
    sum += xflowBillCalculationRemaining(row, remainingKind);
  }
  return sum;
}

String xflowBillRemainingSummaryLabel(
  String remainingKind, {
  String billDirection = '',
}) {
  return '${xflowBillAmountLabels(remainingKind, billDirection: billDirection)[2]}合计';
}

String xflowBillPreviewLine(
  Map row,
  String remainingKind, {
  String billDirection = '',
}) {
  final label = xflowBillLabelOf(row);
  final kind = xflowBillAmountLabels(
    remainingKind,
    billDirection: billDirection,
  )[2];
  final left = xflowBillMoney(xflowBillPrimaryRemaining(row, remainingKind));
  if (label.isEmpty) return '$kind $left';
  return '$label（$kind $left）';
}

Map<String, dynamic> xflowBillSnapshot(
  Map row, {
  required String remainingKind,
  String billDirection = '',
}) {
  final src = Map<String, dynamic>.from(row);
  final id = xflowBillId(src);
  final payable =
      (xflowBillNum(src['remainingPayable']) ??
              xflowBillPrimaryRemaining(src, 'payable'))
          .toDouble();
  final invoiceable =
      (xflowBillNum(src['remainingInvoiceable']) ??
              xflowBillPrimaryRemaining(src, 'invoice'))
          .toDouble();
  final dir = '${src['billDirection'] ?? ''}'.trim();
  return {
    'billId': id,
    'billNo': '${src['billNo'] ?? ''}'.trim(),
    'billDirection': dir.isNotEmpty ? dir : billDirection.trim(),
    'ourEntityName': '${src['ourEntityName'] ?? ''}'.trim(),
    'counterpartyName': '${src['counterpartyName'] ?? ''}'.trim(),
    'billPeriod': xflowBillCompactPeriod('${src['billPeriod'] ?? ''}'.trim()),
    'billStartDate': '${src['billStartDate'] ?? ''}'.trim(),
    'billEndDate': '${src['billEndDate'] ?? ''}'.trim(),
    'projectName': '${src['projectName'] ?? ''}'.trim(),
    'provinceName': xflowBillProvinceOf(src),
    'billTypeCode': '${src['billTypeCode'] ?? ''}'.trim(),
    'billTypeName': '${src['billTypeName'] ?? ''}'.trim(),
    'billAmount': xflowBillNum(src['billAmount']) ?? 0,
    'paidAmount': xflowBillNum(src['paidAmount']) ?? 0,
    'invoiceAmount': xflowBillNum(src['invoiceAmount']) ?? 0,
    'remainingPayable': payable,
    'remainingInvoiceable': invoiceable,
    'remainingAmount': remainingKind.trim() == 'invoice'
        ? invoiceable
        : payable,
    'reconcileAmount': xflowBillReconcileAmount(src),
    'pnlAmount': xflowBillPnlAmount(src),
    'reconcileRemark': xflowBillReconcileRemark(src),
    'reconcileStatus': xflowBillReconcileStatus(src),
    'reconcileStatusLabel': xflowBillReconcileStatusLabel(src),
    'label': xflowBillLabelOf(src),
  };
}

List<Map<String, dynamic>> xflowBillSelectedList(dynamic raw) {
  if (raw is List) {
    return [
      for (final e in raw)
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }
  if (raw is Map) return [Map<String, dynamic>.from(raw)];
  return const [];
}

class XflowBillCascadeConfig {
  const XflowBillCascadeConfig({
    required this.billDirection,
    this.remainingKind = 'payable',
    this.allowUnreconciled = false,
  });

  final String billDirection;
  final String remainingKind;
  final bool allowUnreconciled;

  factory XflowBillCascadeConfig.fromField(Map<String, dynamic> raw) {
    final dir = '${raw['billDirection'] ?? ''}'.trim().toUpperCase();
    final kind = '${raw['remainingKind'] ?? ''}'.trim().toLowerCase();
    return XflowBillCascadeConfig(
      billDirection: dir == 'AR' || dir == 'AP' ? dir : 'AR',
      remainingKind: kind == 'invoice' ? 'invoice' : 'payable',
      allowUnreconciled: raw['allowUnreconciled'] == true,
    );
  }
}
