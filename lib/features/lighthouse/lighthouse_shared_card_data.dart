import 'dart:convert';

/// Scoped business data, never account credentials or a screenshot.
class LighthouseSharedCardData {
  LighthouseSharedCardData._(Map<String, dynamic> json)
    : _json = json,
      _signature = jsonEncode(json);
  final Map<String, dynamic> _json;
  final String _signature;
  @override
  bool operator ==(Object other) =>
      other is LighthouseSharedCardData && other._signature == _signature;
  @override
  int get hashCode => _signature.hashCode;
  static const maxBytes = 512 * 1024;
  static const _kinds = {'entity', 'hero', 'panel'};
  static const _periods = {'day', 'week', 'month', 'quarter', 'year'};

  factory LighthouseSharedCardData.create(Map<String, dynamic> data) {
    final encoded = jsonEncode({...data, 'version': 2});
    if (utf8.encode(encoded).length > maxBytes) {
      throw StateError('卡片数据过大，请缩小日期或细分范围后重试');
    }
    final json = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
    if (!_valid(json)) throw const FormatException('灯塔卡片数据格式错误');
    return LighthouseSharedCardData._(json);
  }

  static LighthouseSharedCardData? fromPayload(Map<String, dynamic>? payload) {
    final raw = payload?['lighthouseCard'];
    if (raw is! Map || raw['version'] != 2) return null;
    try {
      final encoded = jsonEncode(raw);
      if (utf8.encode(encoded).length > maxBytes) return null;
      final json = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
      return _valid(json) ? LighthouseSharedCardData._(json) : null;
    } catch (_) {
      return null;
    }
  }

  static bool _valid(Map<String, dynamic> json) =>
      (json['version'] == 2 && json['kind'] == 'pk' && _validPk(json)) ||
      (json['version'] == 2 && json['kind'] == 'zg' && _validZg(json)) ||
      (json['version'] == 2 && json['kind'] == 'biz' && _validBiz(json)) ||
      json['version'] == 2 &&
      _kinds.contains(json['kind']) &&
      _periods.contains(json['period']) &&
      json['title'] is String &&
      json['range'] is String &&
      _validRow(json['row']) &&
      _validRow(json['metrics']) &&
      json['totals'] is Map &&
      (json['totals'] as Map).values.every((v) => v is num && v.isFinite) &&
      const [
        'index',
        'offset',
        'pointIndex',
        'viewportCount',
        'historyCount',
        'viewEnd',
      ].every(
        (key) =>
            json[key] == null ||
            (json[key] is num && (json[key] as num).isFinite),
      ) &&
      (json['kind'] != 'panel' ||
          const {'scale', 'cost', 'profit', 'cash'}.contains(json['section']));

  static bool _validRow(dynamic raw, [int depth = 0]) {
    if (raw is! Map || depth > 8) return false;
    for (final key in const [
      'sales',
      'verifiedSales',
      'gmv',
      'profit',
      'netProfit',
      'revenue',
      'totalCost',
      'costTotal',
      'cost',
      'projectCost',
      'prepaid',
      'spread',
      'netTa',
      'grossMargin',
      'rate',
    ]) {
      if (raw[key] != null &&
          (raw[key] is! num || !(raw[key] as num).isFinite)) {
        return false;
      }
    }
    final trend = raw['trend'];
    if (trend != null) {
      if (trend is! Map) return false;
      for (final key in const ['keys', 'labels', 'xLabels']) {
        if (trend[key] != null && trend[key] is! List) return false;
      }
      for (final key in const [
        'profit',
        'sales',
        'verifiedSales',
        'gmv',
        'revenue',
        'totalCost',
        'cost',
        'projectCost',
        'netProfit',
        'prepaid',
        'spread',
        'netTa',
        'grossMargin',
        'rate',
        'points',
      ]) {
        if (trend[key] != null && !_validSeries(trend[key])) return false;
      }
    }
    // 不让损坏或旧格式的 IM 数据通过校验后在卡片渲染阶段抛类型异常。
    for (final entry in raw.entries) {
      if (entry.key is String &&
          (entry.key as String).endsWith('Series') &&
          entry.value != null &&
          !_validSeries(entry.value)) {
        return false;
      }
    }
    for (final key in const ['heroSeriesLabels', 'heroSeriesKeys']) {
      if (raw[key] != null && raw[key] is! List) return false;
    }
    final children = raw['children'];
    return children == null ||
        (children is List && children.every((c) => _validRow(c, depth + 1)));
  }

  static bool _validSeries(dynamic raw) => _numericSeries(raw);

  /// PK 综合表：参赛方名字、色号、表格行（全是字符串 / 小整数，不带原始金额）。
  /// 老版本不认识 kind 'pk'，校验不过就只显示 [fallbackText] 那段文字。
  static bool _validPk(Map<String, dynamic> j) {
    final names = j['names'];
    final colors = j['colors'];
    final rows = j['rows'];
    if (j['title'] is! String || j['range'] is! String) return false;
    if (names is! List ||
        names.isEmpty ||
        names.length > 60 ||
        !names.every((e) => e is String)) {
      return false;
    }
    if (colors is! List ||
        colors.length != names.length ||
        !colors.every((e) => e is num && e.isFinite)) {
      return false;
    }
    if (rows is! List || rows.length > 600) return false;
    for (final r in rows) {
      if (r is! Map) return false;
      for (final k in const ['h', 'l', 's', 'r']) {
        if (r[k] != null && r[k] is! String) return false;
      }
      final c = r['c'];
      if (c != null && (c is! List || !c.every((e) => e is String))) {
        return false;
      }
      if (r['w'] != null && (r['w'] is! num || !(r['w'] as num).isFinite)) {
        return false;
      }
      if (r['e'] != null && r['e'] is! bool) return false;
    }
    return true;
  }

  /// 资管卡片：主数 / 指标格 / 明细行全是字符串（转发时已格式化），不带原始金额。
  static bool _validZg(Map<String, dynamic> j) {
    bool strMap(dynamic m) =>
        m is Map && m.values.every((v) => v == null || v is String) && m['l'] is String && (m['v'] == null || m['v'] is String);
    if (j['title'] is! String || j['range'] is! String || j['module'] is! String) return false;
    if (!strMap(j['head'])) return false;
    for (final key in const ['cells', 'lines']) {
      final xs = j[key];
      if (xs == null) continue;
      if (xs is! List || xs.length > 12 || !xs.every(strMap)) return false;
    }
    for (final key in const ['note', 'linesTitle']) {
      if (j[key] != null && j[key] is! String) return false;
    }
    return true;
  }

  /// 业务脉搏卡片（kind = 'biz'，2026-12-08）：overview 是转发那一刻 Hero 用到的那几个字段，
  /// 接收端用首页同一个组件渲染（LhBizSharedCardView）。组件取值全部容错（_map / _list / _i），
  /// 这里只把结构卡住：顶层几个键是对象 / 数字 / 字符串，列表别太长。
  static bool _validBiz(Map<String, dynamic> j) {
    if (j['title'] is! String || j['range'] is! String || j['period'] is! String || j['card'] != 'pulse') return false;
    final o = j['overview'];
    if (o is! Map) return false;
    for (final key in const ['tierBoard', 'pulse', 'settleExpiry']) {
      if (o[key] != null && o[key] is! Map) return false;
    }
    for (final key in const ['todayPushes', 'todayPushFailed', 'todayReturnBatches', 'todayReturnAbnormal']) {
      if (o[key] != null && (o[key] is! num || !(o[key] as num).isFinite)) return false;
    }
    for (final key in const ['generatedAt', 'today']) {
      if (o[key] != null && o[key] is! String) return false;
    }
    final rules = o['tierBoard'] is Map ? (o['tierBoard'] as Map)['rules'] : null;
    if (rules != null && (rules is! List || rules.length > 500)) return false;
    final pulse = o['pulse'] is Map ? o['pulse'] as Map : null;
    final events = pulse?['events'];
    if (events != null && (events is! List || events.length > 2000)) return false;
    final pushes = pulse?['pushes'];
    if (pushes != null) {
      if (pushes is! List || pushes.length > 200) return false;
      var expanded = 0;
      for (final p in pushes) {
        if (p is! Map) return false;
        final c = p['count'];
        if (c != null) {
          if (c is! num || !c.isFinite || c < 0 || c > 2000) return false;
          expanded += c.toInt();
          if (expanded > 2000) return false;
        }
      }
    }
    final returns = pulse?['returns'];
    if (returns != null && (returns is! List || returns.length > 1000)) return false;
    final days = o['settleExpiry'] is Map ? (o['settleExpiry'] as Map)['days'] : null;
    if (days != null && (days is! List || days.length > 90)) return false;
    return true;
  }

  Map<String, dynamic> toJson() =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(_json)) as Map);
  String get kind => _json['kind'] as String;
  String get title => _json['title'] as String;
  String get range => _json['range'] as String;
  String get period => _json['period'] as String;
  String get tab => _json['tab']?.toString() ?? 'product';
  String? get section => _json['section']?.toString();
  int get index => (_json['index'] as num?)?.toInt() ?? 0;
  // Older v2 messages omitted the viewport and accidentally drew loaded history
  // all at once. Keep a seven-point window for those already-sent Hero cards.
  int get viewportCount =>
      (_json['viewportCount'] as num?)?.toInt().clamp(0, 366) ??
      (kind == 'hero' ? 7 : 0);
  int get historyCount =>
      (_json['historyCount'] as num?)?.toInt().clamp(0, 100000) ?? 0;
  double? get viewEnd =>
      (_json['viewEnd'] as num?)?.toDouble() ??
      ((_json['pointIndex'] as num?)?.toDouble() == null
          ? null
          : (_json['pointIndex'] as num).toDouble() + 2);
  DateTime? get capturedAt =>
      DateTime.tryParse(_json['capturedAt']?.toString() ?? '');
  Map<String, dynamic> get row =>
      Map<String, dynamic>.from(_json['row'] as Map);
  Map<String, dynamic> get metrics =>
      Map<String, dynamic>.from(_json['metrics'] as Map);
  Map<String, double> get totals => {
    for (final entry in (_json['totals'] as Map).entries)
      if (entry.key is String &&
          entry.value is num &&
          (entry.value as num).isFinite)
        entry.key as String: (entry.value as num).toDouble(),
  };
  bool get isPk => kind == 'pk';
  bool get isZg => kind == 'zg';
  bool get isBiz => kind == 'biz';
  Map<String, dynamic> get bizOverview =>
      _json['overview'] is Map ? Map<String, dynamic>.from(_json['overview'] as Map) : const {};
  String get zgModule => _json['module']?.toString() ?? '';
  Map<String, String> get zgHead => _strMap(_json['head']);
  List<Map<String, String>> get zgCells => [for (final e in (_json['cells'] as List? ?? const [])) _strMap(e)];
  List<Map<String, String>> get zgLines => [for (final e in (_json['lines'] as List? ?? const [])) _strMap(e)];
  String? get zgLinesTitle => _json['linesTitle']?.toString();
  String? get zgNote => _json['note']?.toString();
  static Map<String, String> _strMap(dynamic m) => m is Map
      ? {
          for (final e in m.entries)
            if (e.key is String && e.value is String) e.key as String: e.value as String,
        }
      : const {};
  List<String> get pkNames => [
    for (final e in (_json['names'] as List? ?? const [])) e.toString(),
  ];
  List<int> get pkColors => [
    for (final e in (_json['colors'] as List? ?? const []))
      if (e is num) e.toInt(),
  ];
  List<Map<String, dynamic>> get pkRows => [
    for (final e in (_json['rows'] as List? ?? const []))
      if (e is Map) Map<String, dynamic>.from(e),
  ];

  /// 'now' = 本期对比；'cross' = 日周月季年。
  String get pkMode => _json['mode']?.toString() ?? 'now';

  String get fallbackText => isPk
      ? '灯塔 · $title · $range\n${pkNames.join(' vs ')}'
      : isZg
      ? '资管 · $title · $range\n${zgHead['l'] ?? ''} ${zgHead['v'] ?? ''}${zgHead['u'] ?? ''}'
      : isBiz
      ? '业务 · $title · $range\n阶梯 · 推送 · 结算'
      : '灯塔 · $title · $range\n可展开指标、查看趋势与细分';
}

bool _numericSeries(dynamic raw) =>
    raw is List && raw.every((v) => v == null || (v is num && v.isFinite));

/// 只把数值走势拷成 `${key}Series`。`keys` / `labels` / `xLabels` 是日期和轴文案，
/// 拷进去会让整张卡片被校验判成格式错误。
Map<String, dynamic> lighthouseSeriesFieldsFromTrend(Map<dynamic, dynamic> trend) {
  final out = <String, dynamic>{};
  for (final entry in trend.entries) {
    final key = entry.key;
    if (key is! String ||
        key == 'labels' ||
        key == 'xLabels' ||
        key == 'keys') {
      continue;
    }
    if (_numericSeries(entry.value)) out['${key}Series'] = entry.value;
  }
  return out;
}
