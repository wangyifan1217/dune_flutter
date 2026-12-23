import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'lighthouse_hero_chart.dart' show LighthouseChartSemantics;
import 'lighthouse_press.dart';
import 'lighthouse_theme.dart';

// ════════════════════════════════════════════════════════════════════════
// 灯塔 · 今日盈利大数卡（分时 / 近7天）（2026-11-23，原型 docs/lighthouse_7day_trend_prototype.html）
//
//   「日 · 近 7 天内 · 一级产品 / 供给 / 渠道 · 全部（没筛分类）」时替换原来的「左大数 + 右日走势」：
//     · 上面：今日盈利 +「截至 15:12 · 进行中」、大数、比昨天同一时刻；
//     · 分时 | 近7天 切换：
//         分时  = 当天累计（实线 + 渐隐面积）对前一天累计（虚线），「现在」红点 + 标签，没到的时段浅底；
//         近7天 = 每天的数连成平滑折线，今天单独一列「进行中」（空心红点，不和完整日连成往下掉的线），
//                 前 6 日日均虚线、最高点标签、点任意一天出浮层；
//     · 底下「选择日期查看分时」：单击 = 只换这张卡（大数 + 分时换成那天），
//       双击 = 整页切到那天（和走势图双击同一套，见 native_lighthouse_page 的 _commitIntradayDay）。
//   底下七格点哪个指标（核销额 / 销售额 / 收入 / GMV / 成本合计…），这张卡就换成哪个指标的分时和近 7 天。
//
//   数据：后端 /lighthouse/intraday?date=（lighthouse-go internal/lighthouse/intraday.go），
//   按经营日表 update_time 采样全公司合计（利润、净利、销售、核销、GMV、收入、成本合计），不做节奏推算：
//     · 只画真实快照（阶梯累计线 + 底部半小时增量柱），没有快照显示「暂无分时数据」；
//     · 距上次快照 ≥30 分钟未更新时，从最后一个点横拉虚线至当前时间并标出「已停更」；
//     · 受数据范围限制的账号（restricted=true）直接收起分时，只看近 7 天；
//     · 前一天没有快照 → 「比昨天同一时刻」退成「已达昨日全天 x%」；再没有 → 退成原来的环比。
//   快照是账本口径（不含资管损益），大数是主 Hero 口径（可能含损益），所以比较只拿快照比快照。
//
//   2026-12-10 · 时间窗口（30分钟 / 1 / 3 / 6 / 12 / 24小时）：只画最近这么久（‹ › 往前翻），
//   小窗口纵轴按窗口里的高低放大；柱宽 10 / 30 分钟或 1 小时（见 kLhIntradayWindows）。
//   点任意一根柱，图下面展开「时段解读」：一句话讲清这段赚了多少、比上一时段 / 前一日同时段 /
//   前一日同刻累计多少，再列三行对比和利润从哪来（产品 · 子项目 · 省份 · 渠道，前 3 + 其他，
//   后端 /lighthouse/intraday/breakdown，见 lighthouse-go intraday_breakdown.go）。
// ════════════════════════════════════════════════════════════════════════

/// 快照里有的指标（和后端 IntradayMetrics 的 json 名一致）。
const kLhIntradayMetricKeys = <String>[
  'profit',
  'netProfit',
  'sales',
  'verifiedSales',
  'gmv',
  'revenue',
  'totalCost',
];

/// 页面指标键 → 快照里的键。
String lhIntradaySnapshotKey(String metric) => switch (metric) {
  'costTotal' => 'totalCost',
  _ => metric,
};

/// 这个指标有没有分时快照。
bool lhIntradayHasSnapshot(String metric) =>
    kLhIntradayMetricKeys.contains(lhIntradaySnapshotKey(metric));

/// 超过这么多分钟没有新快照，视作数据停更。
const kLhIntradayStaleMinutes = 30;

/// 底部增量柱的时间桶宽度（分钟）。
const kLhIntradayBucketMinutes = 30;

/// 一个时间桶里的增量；[delta] 为 null 表示该时段完全没有快照（留空打灰点，区别于同步后增量为 0）。
/// [gapCarry] 为 true 表示该桶首条快照前存在跨长断档（如半路上线或停更 ≥60 分钟后恢复），
/// 其增量包含多段累计，定标时不计入常规半小时最大值，避免把其余真实半小时柱压扁。
typedef LhIntradayBucket = ({int startMinute, int endMinute, double? delta, bool gapCarry});

/// 2026-12-10 · 分时图的时间窗口：看多长（span）、一根柱多宽（bar）、横轴刻度隔多久（tick），单位分钟。
/// 30 分钟 / 1 小时窗口只能 10 分钟一根柱（快照约 10 分钟一次）。
typedef LhIntradayWindow = ({String label, int span, int bar, int tick});

const kLhIntradayWindows = <LhIntradayWindow>[
  (label: '30分钟', span: 30, bar: 10, tick: 10),
  (label: '1小时', span: 60, bar: 10, tick: 20),
  (label: '3小时', span: 180, bar: 30, tick: 60),
  (label: '6小时', span: 360, bar: 30, tick: 60),
  (label: '12小时', span: 720, bar: 60, tick: 120),
  (label: '24小时', span: 1440, bar: 60, tick: 240),
];

/// 默认看全天（[kLhIntradayWindows] 的下标）。
const kLhIntradayDefaultWindow = 5;

/// 图例「每10分钟增量」里的那段：10分钟 / 30分钟 / 小时。
String lhIntradayBarLabel(int bar) => bar >= 60 ? '小时' : '$bar分钟';

/// 窗口起止（当天第几分钟）。[latest] = 最新快照那一分钟（往前的日子传 1439）；
/// 最近一个窗口的结尾对齐到柱宽（13:40 → 13:50 / 14:00）。[page] = 0 是最近一段，-1 往前一段……
({int start, int end}) lhIntradayWindowRange(LhIntradayWindow w, {required int latest, int page = 0}) {
  if (w.span >= 1440) return (start: 0, end: 1440);
  final latestEnd = math.min(1440, ((latest.clamp(0, 1439) + 1) / w.bar).ceil() * w.bar);
  final end = math.max(w.span, latestEnd + page * w.span);
  return (start: end - w.span, end: end);
}

/// 横轴刻度：窗口里每隔 [tick] 分钟一个（对齐整点 / 整十分）。
List<int> lhIntradayWindowTicks(int start, int end, int tick) => [
  for (var m = ((start + tick - 1) ~/ tick) * tick; m <= end; m += tick) m,
];

/// 时段利润构成里的一条（产品 · 子项目 · 省份 · 渠道）。[profit] 带符号（元），[share] 0–1。
class LhIntradayBreakdownItem {
  LhIntradayBreakdownItem.fromJson(Map<String, dynamic> j)
    : product = '${j['product'] ?? ''}',
      project = '${j['project'] ?? ''}',
      province = '${j['province'] ?? ''}',
      channel = '${j['channel'] ?? ''}',
      profit = (j['profit'] as num?)?.toDouble() ?? 0,
      share = (j['share'] as num?)?.toDouble() ?? 0;

  const LhIntradayBreakdownItem({
    required this.product,
    this.project = '',
    this.province = '',
    this.channel = '',
    required this.profit,
    required this.share,
  });

  final String product;
  final String project;
  final String province;
  final String channel;
  final double profit;
  final double share;

  /// 「特惠二 · 重庆 · 渠道A」；没挂项目写「无子项目」。
  String get meta => [
    project.isEmpty || project == '(无项目名称)' ? '无子项目' : project,
    if (province.isNotEmpty) province,
    if (channel.isNotEmpty) channel,
  ].join(' · ');
}

/// 一段时间 [start, end)（当天第几分钟）的利润构成。后端只给能看全公司数的人。
class LhIntradayBreakdown {
  LhIntradayBreakdown.fromJson(Map<String, dynamic> j)
    : available = j['available'] == true,
      restricted = j['restricted'] == true,
      failed = false,
      start = (j['start'] as num?)?.toInt() ?? 0,
      end = (j['end'] as num?)?.toInt() ?? 0,
      startAt = '${j['startAt'] ?? ''}',
      endAt = '${j['endAt'] ?? ''}',
      partial = j['partial'] == true,
      total = (j['total'] as num?)?.toDouble() ?? 0,
      items = [
        if (j['items'] is List)
          for (final e in j['items'] as List)
            if (e is Map) LhIntradayBreakdownItem.fromJson(Map<String, dynamic>.from(e)),
      ],
      other = j['other'] is Map
          ? (
              profit: ((j['other'] as Map)['profit'] as num?)?.toDouble() ?? 0,
              share: ((j['other'] as Map)['share'] as num?)?.toDouble() ?? 0,
              count: ((j['other'] as Map)['count'] as num?)?.toInt() ?? 0,
            )
          : null;

  /// 前端取数失败（不是后端说没有）。
  LhIntradayBreakdown.failed({required this.start, required this.end})
    : available = false,
      restricted = false,
      failed = true,
      startAt = '',
      endAt = '',
      partial = false,
      total = 0,
      items = const [],
      other = null;

  final bool available;
  final bool restricted;
  final bool failed;
  final int start;
  final int end;

  /// 实际相减的两次快照（HH:MM）；[startAt] 为空 = 从 0 起算，[endAt] 为空 = 时段结束前还没有快照。
  final String startAt;
  final String endAt;

  /// 那天半路才开始记构成，时段起点前没有快照：构成里含开始记录前的累计。
  final bool partial;
  final double total;
  final List<LhIntradayBreakdownItem> items;
  final ({double profit, double share, int count})? other;
}

/// 判断是否停更：返回距上次快照经过的分钟数，未达到阈值或缺少时间返回 null。
int? lhIntradayStaleFor({
  required int? lastMinute,
  required int? clockMinute,
  int threshold = kLhIntradayStaleMinutes,
}) {
  if (lastMinute == null || clockMinute == null) return null;
  final gap = clockMinute - lastMinute;
  return gap >= threshold ? gap : null;
}

/// 根据点击横坐标（相对图宽）命中最近的分时快照下标；超出有效范围返回 null。
int? lhNearestIntradayIndex(
  List<LhIntradayPoint> points, {
  required double dx,
  required double plotLeft,
  required double plotRight,
  double maxDistance = 36,
}) {
  final span = plotRight - plotLeft;
  if (points.isEmpty || span <= 0) return null;
  double xOf(int minute) => plotLeft + span * minute.clamp(0, 1440) / 1440;
  int? best;
  var bestDist = double.infinity;
  for (var i = 0; i < points.length; i++) {
    final dist = (xOf(points[i].minute) - dx).abs();
    if (dist < bestDist) {
      bestDist = dist;
      best = i;
    }
  }
  if (best == null || bestDist > maxDistance) return null;
  return best;
}

/// 时长短写：30分钟 / 2小时 / 2小时30分。
String lhDurationText(int minutes) {
  if (minutes <= 0) return '0分钟';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m分钟';
  if (m == 0) return '$h小时';
  return '$h小时$m分';
}

/// 按每 [bucketMinutes] 分钟统计时段增量（桶内最后一次快照 − 上一个有快照的值，首桶从 0 起算）。
/// 桶内完全没有快照时 `delta` 为 null，不画成 0。
List<LhIntradayBucket> lhHalfHourIncrements(
  List<LhIntradayPoint> points,
  String metric, {
  int bucketMinutes = kLhIntradayBucketMinutes,
}) => _halfHourIncrementsFromPts(
  _snapPoints(points, metric),
  bucketMinutes: bucketMinutes,
);

List<LhIntradayBucket> _halfHourIncrementsFromPts(
  List<_Pt> pts, {
  int bucketMinutes = kLhIntradayBucketMinutes,
}) {
  final count = 1440 ~/ bucketMinutes;
  final sorted = [...pts]..sort((a, b) => a.minute.compareTo(b.minute));
  final out = <LhIntradayBucket>[];
  var idx = 0;
  var prevVal = 0.0;
  int? prevMinute;
  for (var b = 0; b < count; b++) {
    final start = b * bucketMinutes;
    final end = start + bucketMinutes;
    final isLast = b == count - 1;
    int? firstInBucketMinute;
    int? lastInBucketMinute;
    double? lastInBucket;
    while (idx < sorted.length) {
      final m = sorted[idx].minute;
      if (m < start) {
        prevVal = sorted[idx].v;
        prevMinute = m;
        idx++;
        continue;
      }
      if (m < end || (isLast && m <= 1440)) {
        firstInBucketMinute ??= m;
        lastInBucketMinute = m;
        lastInBucket = sorted[idx].v;
        idx++;
        continue;
      }
      break;
    }
    if (lastInBucket == null) {
      out.add((startMinute: start, endMinute: end, delta: null, gapCarry: false));
    } else {
      // 断档门槛至少 60 分钟：快照本来就十几到几十分钟一次，10 分钟一根柱时不能隔 20 分钟就算断档。
      final gapMin = math.max(bucketMinutes * 2, 60);
      final priorGap = prevMinute == null
          ? firstInBucketMinute! >= gapMin
          : (firstInBucketMinute! - prevMinute) >= gapMin;
      out.add((
        startMinute: start,
        endMinute: end,
        delta: lastInBucket - prevVal,
        gapCarry: priorGap,
      ));
      prevVal = lastInBucket;
      prevMinute = lastInBucketMinute;
    }
  }
  return out;
}

class LhIntradayPoint {
  LhIntradayPoint.fromJson(Map<String, dynamic> j)
    : at = '${j['at'] ?? ''}',
      minute = (j['minute'] as num?)?.toInt() ?? 0,
      late = j['late'] == true,
      values = {
        for (final k in kLhIntradayMetricKeys)
          if (j[k] is num) k: (j[k] as num).toDouble(),
      };

  const LhIntradayPoint(this.at, this.minute, this.values, {this.late = false});

  final String at;
  final int minute;
  final Map<String, double> values;

  /// 2026-12-15 · 过了 0 点才补录进这一天的快照（后端归到 23:59，[at] 是次日钟点）。
  final bool late;

  double get profit => values['profit'] ?? 0;

  double? valueOf(String metric) => values[lhIntradaySnapshotKey(metric)];
}

class LhIntradayData {
  LhIntradayData.fromJson(Map<String, dynamic> j)
    : available = j['available'] == true,
      restricted = j['restricted'] == true,
      failed = j['failed'] == true,
      date = '${j['date'] ?? ''}',
      since = '${j['since'] ?? ''}',
      today = _points(j['today']),
      prev = _points(j['prev']),
      prev2 = _points(j['prev2']),
      history = [
        if (j['history'] is List)
          for (final e in j['history'] as List)
            if (e is Map) _points(e['points']),
      ];

  final bool available;
  final bool restricted;

  /// 前端取数失败（不是后端说没有）。
  final bool failed;

  /// 这份分时是哪一天的（YYYY-MM-DD）；[today] 是这一天，[prev] 是它前一天。
  final String date;
  final String since;
  final List<LhIntradayPoint> today;
  final List<LhIntradayPoint> prev;

  /// 2026-12-15 · 再往前一天（分时第三条线「前天」）。
  final List<LhIntradayPoint> prev2;

  /// 2026-12-15 · 往前 1–6 天各一条：history[i] = 往前 i+1 天。
  final List<List<LhIntradayPoint>> history;

  /// 分时图上往前那几天的线：有 history 用 history，老后端没有就用 prev / prev2 顶上。
  List<List<LhIntradayPoint>> get backDays => history.isNotEmpty ? history : [prev, if (prev2.isNotEmpty) prev2];

  static List<LhIntradayPoint> _points(Object? v) => [
    if (v is List)
      for (final e in v)
        if (e is Map) LhIntradayPoint.fromJson(Map<String, dynamic>.from(e)),
  ];

  LhIntradayPoint? get last => today.isEmpty ? null : today.last;

  /// 2026-12-15 · 转发卡用：结构同 [LhIntradayData.fromJson]，每个点只留 [metric] 一个指标（体积小）。
  Map<String, dynamic> toShareJson(String metric) {
    final k = lhIntradaySnapshotKey(metric);
    List<Map<String, dynamic>> pts(List<LhIntradayPoint> ps) => [
      for (final p in ps)
        if (p.values[k] != null)
          {
            'at': p.at,
            'minute': p.minute,
            if (p.late) 'late': true,
            k: p.values[k],
          },
    ];
    return {
      'available': available,
      'restricted': restricted,
      'date': date,
      'since': since,
      'today': pts(today),
      'prev': pts(prev),
      'prev2': pts(prev2),
      'history': [
        for (final day in history) {'points': pts(day)},
      ],
    };
  }

  /// 前一天在 [minute] 时（含）最近的一次快照。
  LhIntradayPoint? prevAt(int minute) {
    LhIntradayPoint? hit;
    for (final p in prev) {
      if (p.minute > minute) break;
      hit = p;
    }
    return hit;
  }
}

/// 日期条 / 近7天里的一天。[value] 是那天的合计（元，比率指标是百分数）；没有就 null。
class LhIntradayDay {
  const LhIntradayDay({
    required this.date,
    required this.offset,
    this.value,
    this.mom,
    this.momTag,
  });

  final DateTime date;

  /// 0 = 今天，-1 = 昨天…
  final int offset;
  final double? value;

  /// 2026-12-01 · 这一天的环比（日 = vs 上月同日，月 = vs 上月）。带符号；
  /// 比率指标是 pp，其余是 %。没有对照（历史没拉到 / 对照是 0）就是 null，不拿前一天顶。
  final double? mom;

  /// 2026-12-15 · 百分比没意义时（对照 ≤0、正负翻转）写成字：转盈 / 转亏 / 少亏 / 多亏 / 持平。
  /// 和 [mom] 不会同时有。见 [lhDayMom]。
  final String? momTag;

  bool get isToday => offset == 0;

  bool get hasMom => mom != null || momTag != null;

  /// 涨（红）/ 跌（绿）/ null（没有或持平，灰）。
  bool? get momUp {
    final m = mom;
    if (m != null) return m >= 0;
    return switch (momTag) {
      '转盈' || '少亏' => true,
      '转亏' || '多亏' => false,
      _ => null,
    };
  }

  /// 图上 / 数字条 / 浮层里写的那几个字；没有返回 null。
  String? momText({bool pp = false, int? digits}) {
    final m = mom;
    if (m != null) return lhMomText(m, pp: pp, digits: digits);
    return momTag;
  }
}

/// 2026-12-15 · 一天对它的对照（上月同日 / 前一天）的环比。
/// 对照 ≤0 或正负翻转时百分比没意义（−0.77 万 → −3.42 万 会写成 ▼323%），改写成字：
///   对照 > 0：今天 ≥ 0 → 百分比；今天 < 0 → 「转亏」
///   对照 < 0：今天 > 0 → 「转盈」；都亏 → 「少亏 / 多亏 / 持平」
/// 对照绝对值不足 [minBase] 两个都给 null。比率指标直接给 pp。
({double? pct, String? tag}) lhDayMom(
  double v,
  double base, {
  bool isRate = false,
  double minBase = 0,
}) {
  if (!v.isFinite || !base.isFinite) return (pct: null, tag: null);
  if (isRate) return (pct: v - base, tag: null);
  if (base.abs() < math.max(minBase, 1e-9)) return (pct: null, tag: null);
  if (base > 0) {
    return v >= 0 ? (pct: (v - base) / base * 100, tag: null) : (pct: null, tag: '转亏');
  }
  if (v > 0) return (pct: null, tag: '转盈');
  if ((v - base).abs() < 0.5) return (pct: null, tag: '持平');
  return (pct: null, tag: v > base ? '少亏' : '多亏');
}

/// 环比短写：▲12% / ▼5.3% / ▲1.2pp。≥10 不留小数（和走势图例同规则），≥1000% 写 >999%。
String lhMomText(double v, {bool pp = false, int? digits}) {
  final a = v.abs();
  final arrow = v >= 0 ? '▲' : '▼';
  if (!pp && a >= 1000) return '$arrow>999%';
  final d = digits ?? (a >= 10 ? 0 : 1);
  return '$arrow${a.toStringAsFixed(d)}${pp ? 'pp' : '%'}';
}

/// 最低点的数值优先放下方；靠近横轴时放到点上方，避免压住日期。
double lhWeekValueLabelTop({required double pointY, required double labelHeight, required double plotBottom, required bool isMin}) {
  final below = pointY + 6;
  if (isMin && below + labelHeight <= plotBottom) return below;
  return pointY - 9 - labelHeight;
}

/// 画图用的一个点：当天第几分钟 + 数。
class _Pt {
  const _Pt(this.minute, this.v, [this.at = '', this.late = false]);

  final int minute;
  final double v;
  final String at;

  /// 0 点后补录（见 [LhIntradayPoint.late]）。
  final bool late;
}

/// 2026-12-09 · 今天全天大概多少（今日异动还没出来时，小卡先放这个）。
/// 只基于昨天的真实快照推算：今天现在 × 昨天全天 ÷ 昨天同一时刻；
/// 没有昨日完整真快照、昨天同期占比不足 15%、或今天尚未盈利 → null，不硬推。
({double full, bool fromSnapshot})? lhProjectFullDay({
  required double value,
  required int asOfMinute,
  LhIntradayData? data,
  String metric = 'profit',
}) {
  if (!value.isFinite || value <= 0 || asOfMinute <= 0) return null;
  if (data == null || data.prev.isEmpty) return null;
  final last = data.prev.last;
  final prevFull = last.valueOf(metric);
  final at = data.last?.minute ?? asOfMinute;
  final prevSame = data.prevAt(at)?.valueOf(metric);
  if (last.minute >= 1380 &&
      prevFull != null &&
      prevSame != null &&
      prevFull > 0 &&
      prevSame > 0 &&
      prevSame / prevFull >= 0.15) {
    final ratio = prevFull / prevSame;
    if (ratio >= 1 && ratio <= 8) {
      return (full: value * ratio, fromSnapshot: true);
    }
  }
  return null;
}

String _hhmm(int m) =>
    '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

List<_Pt> _snapPoints(List<LhIntradayPoint> ps, String metric) => [
  for (final p in ps)
    if (p.valueOf(metric) != null) _Pt(p.minute, p.valueOf(metric)!, p.at, p.late),
];

/// 不含 0 点后补录的快照（增量柱、时段解读只看当天的时段）。补录都排在最后，下标和原列表一致。
List<_Pt> _onTime(List<_Pt> ps) => [for (final p in ps) if (!p.late) p];

/// [minute] 时（含）最后一次快照的值；那之前一条快照都没有就是 null —— 没数据不当 0。
double? _valueAt(List<_Pt> ps, int minute) {
  double? v;
  for (final p in ps) {
    if (p.minute > minute) break;
    v = p.v;
  }
  return v;
}

/// 卡里的红（大数、曲线、现在标签、今天那一列）。
const _kIntradayRed = Color(0xFFD1493F);

/// 近7天折线 / 分时昨天虚线的紫。
const _kLinePurple = Color(0xFF7B5CD8);
const _kLinePurpleDeep = Color(0xFF6B4BD4);
const _kLinePurpleLight = Color(0xFFA48CF0);
const _kPrevDash = Color(0xFF8E72E0);

/// 分时「前天」那条线（比昨天再淡一档的灰紫点线）。
const _kPrev2Dash = Color(0xFFB4ABCB);

/// 分时更早几天（往前 3–6 天）的细线。
const _kOlderLine = Color(0xFFD3CDE2);

/// 分时图上往前某一天的一条线。[on] > 0 画虚线（段长 [on]、空 [off]），否则实线。
class _BackLine {
  const _BackLine(this.pts, this.name, this.color, {this.on = 0, this.off = 0, this.width = 1.0, this.strong = false});

  final List<_Pt> pts;
  final String name;
  final Color color;
  final double on;
  final double off;
  final double width;

  /// 昨天 / 前天：点位卡里数字用线的颜色；更早的几天用灰字。
  final bool strong;
}

/// 时段卡片里利润构成的分段色（前 N 条）和「其他」。
const _kCompColors = <Color>[
  Color(0xFF5B3FC4),
  Color(0xFF8E72E0),
  Color(0xFFB7A5F0),
  Color(0xFF7A6CC4),
  Color(0xFFCFC3F5),
];
const _kCompOther = Color(0xFFDCD7E6);

/// 粒度切换条的高度和它与图之间的空隙（卡片按这个往下错开）。
const double _kGranBarH = 30;

/// 前一日同一时段的增量：[upTo] 不为空时只算到那一分钟（今天这段还没走完）。
/// 取点规则同增量柱：截至时刻（含）最后一次快照 − 时段开始前最后一次快照；前一日这段没快照返回 [fallback]。
double? _prevSameDelta(List<_Pt> prev, LhIntradayBucket bucket, {double? fallback, int? upTo}) {
  if (upTo == null) return fallback;
  double base = 0;
  double? end;
  for (final p in prev) {
    if (p.minute < bucket.startMinute) {
      base = p.v;
      continue;
    }
    if (p.minute > upTo) break;
    end = p.v;
  }
  return end == null ? null : end - base;
}

/// [minute] 之前（不含）最后一次快照的值；之前没有快照为 0（当天从 0 起算）。
double _valueBefore(List<_Pt> ps, int minute) {
  var v = 0.0;
  for (final p in ps) {
    if (p.minute >= minute) break;
    v = p.v;
  }
  return v;
}

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';


String _lhWan(double yuan, {int digits = 2}) {
  final fixed = (yuan.abs() / 10000).toStringAsFixed(digits);
  final parts = fixed.split('.');
  final head = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
  final s = parts.length > 1 ? '$head.${parts[1]}' : head;
  final zero = s.replaceAll(RegExp(r'[0.,]'), '').isEmpty;
  return yuan < 0 && !zero ? '−$s' : s;
}

String _md(DateTime d) => '${d.month}/${d.day}';

const _kWeekdays = ['一', '二', '三', '四', '五', '六', '日'];
String _weekday(DateTime d) => _kWeekdays[(d.weekday - 1).clamp(0, 6)];

/// 「较 x」里的 ±。
String _signed(String s, double v) => v >= 0 ? '+$s' : '−$s';

double _nice(double x) {
  if (x <= 0 || x.isNaN || x.isInfinite) return 1;
  final p = math.pow(10, (math.log(x) / math.ln10).floor()).toDouble();
  final m = x / p;
  final k = m <= 1 ? 1.0 : (m <= 2 ? 2.0 : (m <= 2.5 ? 2.5 : (m <= 5 ? 5.0 : 10.0)));
  return k * p;
}

/// 平滑曲线（Catmull-Rom → 贝塞尔），控制点的 y 夹在相邻两点之间，不冲过头。
Path _smooth(List<Offset> pts) {
  final path = Path();
  if (pts.isEmpty) return path;
  path.moveTo(pts.first.dx, pts.first.dy);
  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = i > 0 ? pts[i - 1] : pts[i];
    final p1 = pts[i];
    final p2 = pts[i + 1];
    final p3 = i + 2 < pts.length ? pts[i + 2] : p2;
    final lo = math.min(p1.dy, p2.dy);
    final hi = math.max(p1.dy, p2.dy);
    final c1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, (p1.dy + (p2.dy - p0.dy) / 6).clamp(lo, hi).toDouble());
    final c2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, (p2.dy - (p3.dy - p1.dy) / 6).clamp(lo, hi).toDouble());
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return path;
}

/// 只画路径的前 [t]（0–1），画「从左往右描出来」的入场动画。
Path _partial(Path path, double t) {
  if (t >= 1) return path;
  final out = Path();
  final metrics = path.computeMetrics().toList();
  final total = metrics.fold<double>(0, (a, m) => a + m.length);
  var left = total * t.clamp(0.0, 1.0);
  for (final m in metrics) {
    if (left <= 0) break;
    out.addPath(m.extractPath(0, math.min(left, m.length)), Offset.zero);
    left -= m.length;
  }
  return out;
}

void _dashed(Canvas canvas, Path path, Paint paint, double on, double off) {
  for (final m in path.computeMetrics()) {
    for (var d = 0.0; d < m.length; d += on + off) {
      canvas.drawPath(m.extractPath(d, math.min(d + on, m.length)), paint);
    }
  }
}

void _dashedLine(Canvas canvas, Offset a, Offset b, Paint paint, double on, double off) {
  _dashed(canvas, Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(b.dx, b.dy), paint, on, off);
}

/// 正常范围：此刻的上下限（元）+ 全天每 20 分钟一格的上下限。
class LhIntradayNormal {
  const LhIntradayNormal({
    required this.lo,
    required this.hi,
    this.minutes = const <int>[],
    this.low = const <double>[],
    this.high = const <double>[],
    this.flatSince,
  });

  final double lo;
  final double hi;
  final List<int> minutes;
  final List<double> low;
  final List<double> high;

  /// 整体低于正常、而且从第几分钟起变平；没有就是 null。
  final int? flatSince;

  bool get hasBand => minutes.length >= 2 && low.length == minutes.length && high.length == minutes.length;
}

class LighthouseIntradayHero extends StatefulWidget {
  const LighthouseIntradayHero({
    super.key,
    required this.metricKey,
    required this.metricLabel,
    required this.days,
    required this.selectedOffset,
    required this.committedOffset,
    required this.value,
    required this.data,
    required this.view,
    required this.onViewChanged,
    required this.onDayTap,
    required this.onDayCommit,
    this.todayData,
    this.isRate = false,
    this.fallbackDelta,
    this.fallbackVs = 'vs 上月同日',
    this.toggle,
    this.footer,
    this.forecastPanel,
    this.summaryTrailing,
    this.summaryBelow,
    this.asOfMinute,
    this.clockMinute,
    this.monthly = false,
    this.monthAsOf,
    this.beforePnl = false,
    this.pnlAfter,
    this.onOpenPnl,
    this.forecastValue,
    this.onOpenForecast,
    this.fetchBreakdown,
    this.longDays,
    this.normal,
  });

  /// 2026-12-22 · 今天的「正常范围」（今日异动算好的）：大数下面写一行，分时图上画一条紫带。
  /// 只在看今天、看利润时给；老后端没有就是 null。
  final LhIntradayNormal? normal;

  /// 2026-12-15 · 近 14 天（旧 → 新，最后一个是今天）。给了就在「近N天」小标题旁画「7天 | 14天」，
  /// 默认看 7 天（取最后 7 个），点「14天」看全部。只给按日。
  /// 页面同时把 [days] 也给成这 14 天，双击 14 天里较早的一天切过去时能对上。
  final List<LhIntradayDay>? longDays;

  /// 当前指标（利润 / 核销额 / 成本合计…，跟着底下七格走）。
  final String metricKey;

  /// 指标中文名（「利润」显示成「盈利」由卡自己处理）。
  final String metricLabel;

  /// 比率类指标（ROI、毛利率）：大数写 %，没有分时累计。
  final bool isRate;

  /// 近 7 天，旧 → 新，最后一个是今天。
  final List<LhIntradayDay> days;

  /// 卡上正在看的那一天（单击日期条预览出来的，或者就是整页那天）。
  final int selectedOffset;

  /// 整页现在是哪一天（右上角那天，双击切过去的）。
  final int committedOffset;

  /// 正在看的那天的大数（元 / 百分数）。
  final double value;

  /// 正在看的那天的分时（today = 那天，prev = 前一天）。null = 还在加载。
  final LhIntradayData? data;

  /// 今天的分时（近7天里今天那一列画「昨日同时」用）。
  final LhIntradayData? todayData;

  /// 'min' = 分时，'week' = 近7天。
  final String view;
  final ValueChanged<String> onViewChanged;

  /// 单击日期（预览：只换这张卡）。
  final ValueChanged<int> onDayTap;

  /// 双击日期（整页切到那天）。
  final ValueChanged<int> onDayCommit;

  /// 原来的环比，最后的兜底（只在看的就是整页那天时有意义）。
  final ({double pct, bool isUp})? fallbackDelta;
  final String fallbackVs;

  /// 顶上「利润 | 资金」切换条；没有就不放。
  final Widget? toggle;

  /// 底下「数据分析」入口。
  final Widget? footer;

  /// 本月预测，放在实际汇总旁，与走势共用 Hero 外框。
  final Widget? forecastPanel;

  /// 2026-11-25 · 大数那一行最右边（「今日异动」小卡）；窄屏落到对比下面。
  final Widget? summaryTrailing;

  /// 大数下面就地展开的一块（「今日异动」面板）；由外面管开关和动效。
  final Widget? summaryBelow;

  /// 今天的大数对应的同步时刻（当天第几分钟，上海时间）。
  final int? asOfMinute;

  /// 当前墙上时间（当天第几分钟，上海时间）；用于判断「尚未发生」边界与是否停更。
  final int? clockMinute;

  /// 同一张卡可用月度桶展示近 7 个月，月视图不展示日内分时。
  final bool monthly;
  final DateTime? monthAsOf;

  /// 2026-11-24 · 利润是账面口径（不含资管损益）：标题写「利润」、走势标「（账面）」。
  final bool beforePnl;

  /// 含资管损益的利润（账面 + 资管损益）。有值时月度大数换成「本月利润 账面 | 含资管损益 | 月末预测」三栏。
  final double? pnlAfter;

  /// 「损益明细 ›」。
  final VoidCallback? onOpenPnl;

  /// 三栏里的月末预测；null = 不出预测那一栏。
  final double? forecastValue;
  final VoidCallback? onOpenForecast;

  /// 2026-12-10 · 点增量柱时拉那段时间的利润构成：(日期 YYYY-MM-DD, 起始分钟, 结束分钟) → 构成。
  /// null = 卡片只显示时段增量，不出构成（详情页 / 筛了分类时不传）。只在利润指标下调用。
  final Future<LhIntradayBreakdown> Function(String date, int start, int end)? fetchBreakdown;

  @override
  State<LighthouseIntradayHero> createState() => _LighthouseIntradayHeroState();
}

class _LighthouseIntradayHeroState extends State<LighthouseIntradayHero> {
  /// 近期走势里点开浮层的那一天（走势里那份天的下标）。
  int? _tipIndex;

  /// 近期走势看 14 天（有 [LighthouseIntradayHero.longDays] 时）。默认 7 天，点「14天」切。
  bool _long = false;

  /// 分时里点开解读的那一根增量柱（全天按当前柱宽分桶的下标）。
  int? _bucketTip;

  /// 时间窗口（[kLhIntradayWindows] 的下标）和翻到第几段（0 = 最近一段，-1 往前一段……）。
  int _window = kLhIntradayDefaultWindow;
  int _windowPage = 0;

  /// 在最近一段里点开解读时记下当时的最新快照分钟：解读开着时窗口钉住不动，
  /// 否则新快照一来窗口往后挪，选中的柱被挤出去、解读自己就关了。
  int? _anchorLatest;

  /// 正在横向拖动选柱：拖动中不拉构成，松手再拉。
  bool _dragging = false;

  /// 时段利润构成缓存：键 = 日期|起|止|最新快照分钟（今天有新快照就换键重拉）。
  final Map<String, LhIntradayBreakdown> _breakdowns = {};
  final Set<String> _breakdownLoading = {};

  /// 同一时段（日期|起|止）上一次拿到的构成：今天来了新快照重拉时先显示它，不闪「加载中」。
  final Map<String, LhIntradayBreakdown> _breakdownLatest = {};

  /// 双击判定：两次抬手间隔不超过 320ms、点的是同一天。
  /// 不用 GestureDetector.onDoubleTap —— 那会让单击都多等 300ms 才响应。
  int? _lastTapOffset;
  DateTime? _lastTapAt;

  @override
  void didUpdateWidget(covariant LighthouseIntradayHero old) {
    super.didUpdateWidget(old);
    if (old.metricKey != widget.metricKey ||
        old.view != widget.view ||
        old.monthly != widget.monthly ||
        old.committedOffset != widget.committedOffset) {
      _tipIndex = null;
      _bucketTip = null;
      // 2026-12-15 · 换了指标 / 切回近期走势 / 换了天：一律回到默认 7 天。
      _long = false;
    }
    if (old.selectedOffset != widget.selectedOffset ||
        old.data?.date != widget.data?.date) {
      _bucketTip = null;
      _windowPage = 0;
    }
    if (old.monthly != widget.monthly ||
        old.committedOffset != widget.committedOffset) {
      _lastTapOffset = null;
      _lastTapAt = null;
    }
  }

  /// 缓存键去掉最后的快照分钟 = 同一个时段。
  static String _breakdownSlot(String key) => key.substring(0, key.lastIndexOf('|'));

  /// 拉一段时间的利润构成（已有或在拉就不重复）；回来后刷新卡片。失败结果下次点柱时清掉重拉。
  void _ensureBreakdown(String key, String date, int start, int end) {
    final fetch = widget.fetchBreakdown;
    if (fetch == null || _breakdowns.containsKey(key) || _breakdownLoading.contains(key)) return;
    _breakdownLoading.add(key);
    fetch(date, start, end)
        .catchError((Object _) => LhIntradayBreakdown.failed(start: start, end: end))
        .then((v) {
          _breakdownLoading.remove(key);
          if (!mounted) return;
          setState(() {
            if (_breakdowns.length >= 64) _breakdowns.clear();
            if (_breakdownLatest.length >= 64) _breakdownLatest.clear();
            _breakdowns[key] = v;
            if (!v.failed) _breakdownLatest[_breakdownSlot(key)] = v;
          });
        });
  }

  /// 单击马上响应；第二下落在同一天、间隔够短 = 双击。
  void _tapDay(int offset) {
    final now = DateTime.now();
    final last = _lastTapAt;
    final isDouble =
        _lastTapOffset == offset && last != null && now.difference(last).inMilliseconds <= 320;
    if (isDouble) {
      _lastTapOffset = null;
      _lastTapAt = null;
      setState(() => _tipIndex = null);
      widget.onDayCommit(offset);
      return;
    }
    _lastTapOffset = offset;
    _lastTapAt = now;
    widget.onDayTap(offset);
  }

  Color _c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
      DunesColors.resolve(context, x, role: role);

  // ── 数的写法 ──
  String get _unit => widget.isRate ? '%' : '万';
  String _num(double v) => widget.isRate ? v.toStringAsFixed(1) : _lhWan(v);
  String _withUnit(double v) => '${_num(v)}$_unit';

  /// 差值：金额写「1.20万」，比率写「1.2pt」。
  String _diff(double d) => widget.isRate ? '${d.abs().toStringAsFixed(1)}pt' : '${_lhWan(d.abs())}万';

  /// 「盈利」/「核销额」…
  String get _word => widget.metricKey == 'profit'
      ? (widget.beforePnl ? '利润' : '盈利')
      : widget.metricLabel;

  String _dayName(LhIntradayDay d) {
    if (widget.monthly) return d.isToday ? '本月' : '${d.date.month}月';
    return switch (d.offset) {
      0 => '今日',
      -1 => '昨日',
      _ => '${_md(d.date)} ',
    };
  }

  String _bucketLabel(DateTime date) =>
      widget.monthly ? '${date.month}月' : _md(date);

  int get _selIndex {
    final i = widget.days.indexWhere((d) => d.offset == widget.selectedOffset);
    return i < 0 ? widget.days.length - 1 : i;
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final sel = _selIndex;
    final day = days[sel];
    final isToday = day.isToday;
    final prevDay = sel > 0 ? days[sel - 1] : null;
    final prevTotal = prevDay?.value;
    final previewing = widget.selectedOffset != widget.committedOffset;
    // 2026-12-22 · 今天的金额还在累计：不拿半天比上月同日整天，写「累计中」。
    final todayPartial = isToday && !widget.monthly && !widget.isRate;

    final red = _c(_kIntradayRed);
    final green = _c(LhColors.pos);
    final ink = _c(LhColors.ink);
    final mute = _c(LhColors.mute2);
    final purple = _c(LhColors.purple);
    final valueColor = widget.value < 0 && !widget.isRate ? green : red;

    // ── 分时：只画真实快照，不做节奏推算 ──
    final metric = widget.metricKey;
    final snapOk = !widget.monthly && !widget.isRate && lhIntradayHasSnapshot(metric);
    final d = widget.data;
    final restricted = !widget.monthly && (d?.restricted == true);
    final realDay = snapOk && d != null && !restricted ? _snapPoints(d.today, metric) : const <_Pt>[];
    final realPrev = snapOk && d != null && !restricted ? _snapPoints(d.prev, metric) : const <_Pt>[];
    final realBack = snapOk && d != null && !restricted
        ? [for (final b in d.backDays) _snapPoints(b, metric)]
        : const <List<_Pt>>[];
    final asOf = widget.asOfMinute;
    final dayPts = realDay;
    final prevPts = realPrev;

    // 今天的「现在」（最后一次真实快照）和昨天同一时刻（都得是真快照）。
    final nowPt = isToday && realDay.isNotEmpty ? realDay.last : null;
    final clockMin = isToday ? (widget.clockMinute ?? asOf) : null;
    final staleMinutes = isToday
        ? lhIntradayStaleFor(lastMinute: nowPt?.minute, clockMinute: clockMin)
        : null;
    _Pt? prevSame;
    if (nowPt != null) {
      for (final p in realPrev) {
        if (p.minute > nowPt.minute) break;
        prevSame = p;
      }
    }

    // ── 大数右边的比较 ──
    final yLabel = widget.monthly
        ? (isToday ? '上月' : '前一月')
        : (isToday ? '昨日' : '前一日');
    final whole = widget.monthly ? '全月' : '全天';
    String? cmpMain;
    Color cmpColor = red;
    final cmpSubs = <String>[];
    if (nowPt != null && prevSame != null && prevSame.v.abs() >= 1) {
      final diff = nowPt.v - prevSame.v;
      final pct = diff / prevSame.v.abs() * 100;
      cmpColor = diff >= 0 ? red : green;
      cmpMain = '较昨日同时 ${_signed(_diff(diff), diff)}  ${_signed('${pct.abs().toStringAsFixed(1)}%', pct)}';
      if (prevTotal != null) cmpSubs.add('昨日全天 ${_withUnit(prevTotal)}');
      cmpSubs.add('昨日同时 ${_withUnit(prevSame.v)}');
    } else if (isToday && prevTotal != null && prevTotal > 0 && !widget.isRate) {
      cmpMain = '已达$yLabel$whole ${(widget.value / prevTotal * 100).toStringAsFixed(0)}%';
      cmpColor = valueColor;
      cmpSubs.add('$yLabel$whole ${_withUnit(prevTotal)}');
    } else if (prevTotal != null) {
      final diff = widget.value - prevTotal;
      cmpColor = diff >= 0 ? red : green;
      final pct = !widget.isRate && prevTotal.abs() >= 1 ? diff / prevTotal.abs() * 100 : null;
      cmpMain = '较$yLabel ${_signed(_diff(diff), diff)}'
          '${pct == null ? '' : '  ${_signed('${pct.abs().toStringAsFixed(1)}%', pct)}'}';
      cmpSubs.add('$yLabel${isToday ? '' : ' ${_bucketLabel(prevDay!.date)}'}$whole ${_withUnit(prevTotal)}');
    } else if (!previewing && !todayPartial && widget.fallbackDelta != null) {
      final fd = widget.fallbackDelta!;
      cmpColor = fd.isUp ? red : green;
      final suffix = widget.monthly && widget.isRate ? 'pp' : '%';
      cmpMain = '${fd.isUp ? '▲' : '▼'} ${fd.pct.abs().toStringAsFixed(1)}$suffix';
      cmpSubs.add(widget.fallbackVs);
    }

    // 2026-11-30 · 环比（vs 上月同日）不能只当兜底：近 7 天里总有前一天，
    // 上面前三档必中，环比就永远出不来。主行比昨天，这里固定再补一行环比。
    String? momText;
    Color momColor = red;
    final fdMom = widget.fallbackDelta;
    if (!previewing && fdMom != null && !cmpSubs.contains(widget.fallbackVs)) {
      final suffix = widget.monthly && widget.isRate ? 'pp' : '%';
      momColor = fdMom.isUp ? red : green;
      momText = '${fdMom.isUp ? '▲' : '▼'} ${fdMom.pct.abs().toStringAsFixed(1)}$suffix';
      if (todayPartial) {
        momText = '累计中';
        momColor = mute;
      }
    }

    // 2026-12-15 · 预计全天：今天现在 × 昨日全天 ÷ 昨日同时（只认真快照，太早 / 亏损时不出）。
    //   单独一行小药丸，放在比较那一列最下面，不跟「昨日全天 | 昨日同时」挤一行，也不会被今日异动换掉。
    final projected = isToday && !widget.monthly && !widget.isRate && nowPt != null
        ? lhProjectFullDay(value: nowPt.v, asOfMinute: nowPt.minute, data: d, metric: metric)
        : null;

    final monthAsOf = widget.monthAsOf;
    final stamp = widget.monthly
        ? (isToday
            ? (monthAsOf == null ? '进行中' : '截至 ${_md(monthAsOf)} · 进行中')
            : '${day.date.year}年${day.date.month}月 · 全月')
        : isToday
        ? (nowPt != null
              ? (staleMinutes != null
                    ? '截至 ${nowPt.at} · 已停更 ${lhDurationText(staleMinutes)}'
                    : '截至 ${nowPt.at} · 进行中')
              : (asOf != null ? '截至 ${_hhmm(asOf)} · 进行中' : '进行中'))
        : '${_md(day.date)} 周${_weekday(day.date)} · 全天';

    // ── 近期走势的统计（今天不计入日均）── 2026-12-15 · 可切 7 / 14 天，统计跟着走。
    final longList = widget.longDays;
    final hasLong = !widget.monthly && longList != null && longList.length > 7;
    final wDays = !hasLong ? days : (_long ? longList : longList.sublist(longList.length - 7));
    final wSelRaw = wDays.indexWhere((d) => d.offset == widget.selectedOffset);
    final wSel = wSelRaw < 0 ? wDays.length - 1 : wSelRaw;
    final done = [
      for (var i = 0; i < wDays.length; i++)
        if (!wDays[i].isToday && wDays[i].value != null) i,
    ];
    final avg = done.isEmpty ? null : done.fold<double>(0, (a, i) => a + wDays[i].value!) / done.length;
    int? maxI, minI;
    for (final i in done) {
      if (maxI == null || wDays[i].value! > wDays[maxI].value!) maxI = i;
      if (minI == null || wDays[i].value! < wDays[minI].value!) minI = i;
    }
    // 走势小标题里的叫法：利润统一叫「利润」（和列表卡「每日利润」一致）。
    final chartWord = widget.metricKey == 'profit' ? '利润' : _word;

    final week = widget.monthly || restricted || widget.view == 'week';

    final amount = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        key: ValueKey('big|${widget.metricKey}'),
        tween: Tween<double>(end: widget.value),
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        builder: (context, shown, _) => Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: _num(shown),
                style: LhTypography.number(
                  context: context, size: 34, color: valueColor,
                ).copyWith(letterSpacing: -0.6, height: 1),
              ),
              TextSpan(
                text: _unit,
                style: LhTypography.sans(
                  context: context, size: 14, weight: FontWeight.w600, color: valueColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final normal = isToday && !previewing && !widget.monthly ? widget.normal : null;
    final Widget amountBlock = normal == null || normal.hi <= normal.lo
        ? amount
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              amount,
              const SizedBox(height: 5),
              Text(
                '正常 ${_num(normal.lo)} – ${_num(normal.hi)}',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: LhTypography.sans(context: context, size: 11, color: mute),
              ),
            ],
          );
    final projectedPill = projected == null
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: _c(LhColors.purpleSoft, role: DunesColorRole.surface),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '预计全天 ',
                    style: LhTypography.sans(context: context, size: 11, color: purple),
                  ),
                  TextSpan(
                    text: '≈${_withUnit(projected.full)}',
                    style: LhTypography.sans(
                      context: context, size: 11.5, weight: FontWeight.w700, color: purple,
                    ),
                  ),
                  TextSpan(
                    text: ' · 按昨日节奏',
                    style: LhTypography.sans(context: context, size: 10.5, color: mute),
                  ),
                ],
              ),
              maxLines: 1,
            ),
          );
    final comparison = cmpMain == null
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  cmpMain,
                  style: LhTypography.sans(
                    context: context, size: 12.5, weight: FontWeight.w600, color: cmpColor,
                  ),
                ),
              ),
              if (cmpSubs.isNotEmpty) ...[
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    cmpSubs.join('  ｜  '),
                    style: LhTypography.sans(context: context, size: 11, color: mute),
                  ),
                ),
              ],
              if (momText != null) ...[
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${widget.fallbackVs}  ',
                          style: LhTypography.sans(context: context, size: 11, color: mute),
                        ),
                        TextSpan(
                          text: momText,
                          style: LhTypography.sans(
                            context: context, size: 11, weight: FontWeight.w600, color: momColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (projectedPill != null) ...[
                const SizedBox(height: 6),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: projectedPill),
              ],
            ],
          );
    Widget actualSummary({bool compact = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              layoutBuilder: (cur, prev) => Stack(
                alignment: Alignment.centerLeft,
                children: [...prev, if (cur != null) cur],
              ),
              child: Text(
                '${_dayName(day)}$_word'.replaceAll('  ', ' '),
                key: ValueKey('title|${day.offset}|${widget.metricKey}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LhTypography.sans(
                  context: context, size: 13, weight: FontWeight.w700, color: ink,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
              decoration: BoxDecoration(
                color: staleMinutes != null
                    ? red.withAlpha(24)
                    : _c(LhColors.purpleSoft, role: DunesColorRole.surface),
                borderRadius: BorderRadius.circular(99),
              ),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    stamp,
                    key: ValueKey('stamp|$stamp'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LhTypography.sans(
                      context: context,
                      size: 10.5,
                      weight: FontWeight.w600,
                      color: staleMinutes != null ? red : purple,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (compact) ...[
          amountBlock,
          if (comparison != null) ...[const SizedBox(height: 5), comparison],
          if (widget.summaryTrailing != null) ...[
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerRight, child: widget.summaryTrailing),
          ],
        ] else
          LayoutBuilder(
            builder: (context, box) {
              final trailing = widget.summaryTrailing;
              // 右边要放小卡：一行至少 370 才排得下「大数 | 对比 | 小卡」，
              // 再窄小卡落到下一行右侧，不去挤大数。
              final inline = trailing != null &&
                  box.maxWidth >= 370 * MediaQuery.textScalerOf(context).scale(1);
              final row = Row(
                children: [
                  if (inline) amountBlock else Flexible(flex: 5, child: amountBlock),
                  if (comparison != null) ...[
                    const SizedBox(width: 12),
                    Container(
                      width: 1,
                      height: 34,
                      color: _c(const Color(0xFFECE8F4), role: DunesColorRole.border),
                    ),
                    const SizedBox(width: 12),
                    Expanded(flex: 7, child: comparison),
                  ] else if (inline)
                    const Spacer(),
                  if (inline) ...[const SizedBox(width: 8), trailing!],
                ],
              );
              if (trailing == null || inline) return row;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  row,
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerRight, child: trailing),
                ],
              );
            },
          ),
      ],
    );
    final forecastPanel = widget.forecastPanel;

    // 汇总 Hero 已有外框，图表和日期区共用它的内容边缘。
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.toggle != null) ...[widget.toggle!, const SizedBox(height: 10)],
          if (widget.monthly && widget.pnlAfter != null)
            _pnlSummary(day: day, stamp: stamp, valueColor: valueColor)
          else if (forecastPanel == null)
            actualSummary()
          else
            LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth;
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                if (width < 310 * textScale) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      actualSummary(compact: width < 245 * textScale),
                      const SizedBox(height: 10),
                      forecastPanel,
                    ],
                  );
                }
                const gap = 12.0;
                final forecastWidth = (width * .41).clamp(124.0, 200.0).toDouble();
                return Row(
                  children: [
                    Expanded(
                      child: actualSummary(
                        compact: width - forecastWidth - gap < 260 * textScale,
                      ),
                    ),
                    const SizedBox(width: gap),
                    SizedBox(width: forecastWidth, child: forecastPanel),
                  ],
                );
              },
            ),
          ?widget.summaryBelow,
          const SizedBox(height: 14),
          if (!widget.monthly && !restricted) ...[
            _viewTabs(week),
            const SizedBox(height: 15),
          ],
          // ── 小标题 ──
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, size: 16, color: purple),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  widget.monthly
                      ? '近7个月 · 每月$_word${widget.beforePnl ? '（账面）' : ''}'
                      : week
                      ? '近${wDays.length}天 · 每日$chartWord'
                      : '${isToday ? '今日' : '${_md(day.date)} '}${widget.isRate ? widget.metricLabel : '累计$_word'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LhTypography.sans(context: context, size: 13, weight: FontWeight.w700, color: ink),
                ),
              ),
              if (week && hasLong) ...[
                const SizedBox(width: 6),
                _heroRangeToggle(purple, mute),
              ],
              const SizedBox(width: 8),
              Text(
                '单位：$_unit',
                textAlign: TextAlign.right,
                style: LhTypography.sans(context: context, size: 11, color: mute),
              ),
            ],
          ),
          if (week) ...[
            const SizedBox(height: 2),
            Text(
              widget.monthly
                  ? '每个点是当月${widget.beforePnl ? '账面利润，不含资管损益' : _word}${!widget.isRate && days.last.isToday ? ' · 本月仍在累计' : ''}'
                  : '每个点是当天$chartWord${widget.isRate ? '' : '（非累计）'} · 今天仍在累计',
              style: LhTypography.sans(context: context, size: 11, color: mute),
            ),
          ],
          const SizedBox(height: 6),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: week
                ? KeyedSubtree(
                    key: const ValueKey('week'),
                    child: _weekSection(wDays, wSel, avg, maxI, minI, done.length),
                  )
                : KeyedSubtree(
                    key: const ValueKey('min'),
                    child: _minuteSection(
                      day: day,
                      isToday: isToday,
                      dayPts: dayPts,
                      prevPts: prevPts,
                      // 有正常范围的紫带时，前天和更早几天就不画了（带子已经概括了），只留昨天。
                      backPts: (normal?.hasBand ?? false) ? realBack.take(1).toList() : realBack,
                      normal: normal,
                      nowPt: nowPt,
                      clockMinute: clockMin,
                      staleMinutes: staleMinutes,
                    ),
                  ),
          ),
          // 2026-12-15 · 按日不再放「选择日期查看分时」：近 7 天都画在分时图上了；
          //   整页切到某天走上面走势图的双击。按月还是靠这一排选月份。
          if (widget.monthly) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 12),
              child: SizedBox(
                height: 1,
                child: ColoredBox(
                  color: _c(const Color(0xFFEEEBF3), role: DunesColorRole.border),
                ),
              ),
            ),
            Text(
              '选择月份查看汇总',
              style: LhTypography.sans(context: context, size: 13, weight: FontWeight.w700, color: ink),
            ),
            const SizedBox(height: 8),
            _dateStrip(days),
          ],
          if (widget.footer != null) ...[const SizedBox(height: 12), widget.footer!],
        ],
      ),
    );
  }

  // ── 2026-11-24 · 月度利润三栏（原型 A）：本月利润 账面 | 含资管损益 · 损益 ±x万 › | 月末预测 · 报告 › ──
  //   三栏同三行：标签 22 / 数字 40（底对齐）/ 链接 20 —— 标签、数字、链接各自排成一条线。
  Widget _pnlSummary({
    required LhIntradayDay day,
    required String stamp,
    required Color valueColor,
  }) {
    final ink = _c(LhColors.ink);
    final ink2 = _c(LhColors.ink2);
    final mute = _c(LhColors.mute2);
    final purple = _c(LhColors.purple);
    final plum = _c(const Color(0xFF3B2A7A));
    final lilac = _c(const Color(0xFF9B85E6));
    final line = _c(const Color(0xFFECE8F3), role: DunesColorRole.border);
    final after = widget.pnlAfter!;
    final impact = after - widget.value;
    final impactColor = impact.abs() < 50
        ? mute
        : (impact > 0 ? _c(_kIntradayRed) : _c(LhColors.pos));

    const labelH = 22.0;
    const numberH = 40.0;
    const footH = 20.0;
    const gapV = 8.0;
    const mainSize = 34.0;

    // 数字单行不换行，放不下整体缩；小号数字往上垫一点，让三栏的数字底边落在同一条线上。
    Widget money(double v, {required double size, required Color color}) => Padding(
      padding: EdgeInsets.only(bottom: (mainSize - size) * 0.18),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.bottomLeft,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: _num(v),
                style: LhTypography.number(context: context, size: size, color: color)
                    .copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: size >= 30 ? -0.6 : -0.4,
                      height: 1,
                    ),
              ),
              TextSpan(
                text: _unit,
                style: LhTypography.sans(
                  context: context,
                  size: size >= 30 ? 14 : 12,
                  weight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
          maxLines: 1,
          softWrap: false,
        ),
      ),
    );

    TextStyle linkStyle([Color? color]) => LhTypography.sans(
      context: context,
      size: 11,
      weight: FontWeight.w700,
      color: color ?? purple,
    );

    Widget link(List<InlineSpan> spans, VoidCallback? onTap, String semantics) {
      final text = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(children: [...spans, TextSpan(text: ' ›', style: linkStyle())]),
          maxLines: 1,
          softWrap: false,
        ),
      );
      if (onTap == null) return text;
      return Semantics(
        button: true,
        label: semantics,
        child: LhPressScale(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: text,
          ),
        ),
      );
    }

    Widget label(String text) => Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: LhTypography.sans(
        context: context, size: 12, weight: FontWeight.w600, color: ink2,
      ),
    );

    Widget column({
      required Widget head,
      required Widget number,
      required Widget foot,
      bool divider = false,
    }) => Container(
      padding: EdgeInsets.only(left: divider ? 16 : 0),
      decoration: divider
          ? BoxDecoration(border: Border(left: BorderSide(color: line)))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: labelH, child: Align(alignment: Alignment.centerLeft, child: head)),
          const SizedBox(height: gapV),
          SizedBox(height: numberH, child: Align(alignment: Alignment.bottomLeft, child: number)),
          const SizedBox(height: gapV),
          SizedBox(height: footH, child: Align(alignment: Alignment.centerLeft, child: foot)),
        ],
      ),
    );

    final main = column(
      head: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              '${_dayName(day)}利润',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: LhTypography.sans(
                context: context, size: 15, weight: FontWeight.w800, color: ink,
              ),
            ),
          ),
        ],
      ),
      number: TweenAnimationBuilder<double>(
        key: ValueKey('big-book|${widget.metricKey}'),
        tween: Tween<double>(end: widget.value),
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        builder: (context, shown, _) => money(shown, size: mainSize, color: valueColor),
      ),
      foot: Text(
        stamp,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: LhTypography.sans(context: context, size: 12, color: mute),
      ),
    );

    final withPnl = column(
      divider: true,
      head: label('含资管损益'),
      number: money(after, size: 20, color: plum),
      foot: link(
        [
          TextSpan(text: '损益 ', style: linkStyle()),
          TextSpan(
            text: '${impact >= 0 ? '+' : '−'}${_lhWan(impact.abs())}万',
            style: linkStyle(impactColor),
          ),
        ],
        widget.onOpenPnl,
        '查看资管损益',
      ),
    );

    final forecast = widget.forecastValue;
    final forecastCol = forecast == null
        ? null
        : column(
            divider: true,
            head: label('月末预测'),
            number: money(forecast, size: 20, color: lilac),
            foot: link([TextSpan(text: '报告', style: linkStyle())], widget.onOpenForecast, '打开月末预测报告'),
          );

    return LayoutBuilder(
      builder: (context, box) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        if (box.maxWidth < 340 * textScale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              main,
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: withPnl),
                  if (forecastCol != null) Expanded(child: forecastCol),
                ],
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 135, child: main),
            Expanded(flex: 100, child: Padding(padding: const EdgeInsets.only(left: 14), child: withPnl)),
            if (forecastCol != null)
              Expanded(flex: 90, child: Padding(padding: const EdgeInsets.only(left: 14), child: forecastCol)),
          ],
        );
      },
    );
  }

  // ── 分时 | 近7天 ──
  Widget _viewTabs(bool week) {
    final ink2 = _c(LhColors.ink2);
    Widget tab(String text, String view) {
      final on = (view == 'week') == week;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (!on) widget.onViewChanged(view);
          },
          child: Center(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 250),
              style: LhTypography.sans(
                context: context,
                size: 13,
                weight: on ? FontWeight.w700 : FontWeight.w500,
                color: on ? _c(_kLinePurpleDeep) : ink2,
              ),
              child: Text(text),
            ),
          ),
        ),
      );
    }

    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFF2EFF7), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
            duration: const Duration(milliseconds: 300),
            curve: const Cubic(0.3, 0.7, 0.2, 1),
            alignment: week ? Alignment.centerRight : Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              // 2026-11-23 · 实心紫渐变太饱和（比大数还抢眼），改成白底块 + 紫字，
              //   和顶上「利润 | 资金」同一种切换条。
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _c(Colors.white, role: DunesColorRole.surface),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(color: Color(0x10281A5A), blurRadius: 5, offset: Offset(0, 1)),
                  ],
                ),
              ),
            ),
          ),
          ),
          Positioned.fill(child: Row(children: [tab('分时', 'min'), tab(widget.longDays != null && _long ? '近14天' : '近7天', 'week')])),
        ],
      ),
    );
  }

  // ── 分时 ──
  Widget _minuteSection({
    required LhIntradayDay day,
    required bool isToday,
    required List<_Pt> dayPts,
    required List<_Pt> prevPts,
    required List<List<_Pt>> backPts,
    required _Pt? nowPt,
    required int? clockMinute,
    required int? staleMinutes,
    LhIntradayNormal? normal,
  }) {
    final red = _c(_kIntradayRed);
    final green = _c(LhColors.pos);
    final mute = _c(LhColors.mute2);
    final d = widget.data;
    final empty = dayPts.isEmpty;
    // 2026-12-15 · 往前的日子直接写日期（12/10 · 12/9 · 12/8），比「当日 / 前一日」好认。
    final dayWord = isToday ? '今日' : _md(day.date);
    // 往前第 i+1 天的名字：今天看是「昨日 / 前天 / 12/12…」，往前的日子一律写日期。
    String backName(int i) => isToday && i == 0
        ? '昨日'
        : (isToday && i == 1 ? '前天' : _md(day.date.subtract(Duration(days: i + 1))));
    final prevWord = backName(0);
    final backLines = [
      for (var i = 0; i < backPts.length; i++)
        _BackLine(
          backPts[i],
          backName(i),
          _c(i == 0 ? _kPrevDash : (i == 1 ? _kPrev2Dash : _kOlderLine)),
          on: i == 0 ? 4 : (i == 1 ? 2 : 0),
          off: i == 0 ? 4 : (i == 1 ? 3 : 0),
          width: i < 2 ? 1.5 : 1.0,
          strong: i < 2,
        ),
    ];
    final olderCount = [for (var i = 2; i < backPts.length; i++) if (backPts[i].isNotEmpty) i].length;
    // 增量柱、选中时段只看当天的时段：0 点后补录不进柱子（它不属于 23 点那一段）。
    final core = _onTime(dayPts);
    final prevCore = _onTime(prevPts);
    final win = kLhIntradayWindows[_window.clamp(0, kLhIntradayWindows.length - 1)];
    final bar = win.bar;
    // 全天按柱宽分桶（下标稳定，选中的柱跨窗口翻页也认得出），画的时候只画窗口里那几根。
    final increments = core.isEmpty
        ? const <LhIntradayBucket>[]
        : _halfHourIncrementsFromPts(core, bucketMinutes: bar);
    final prevIncrements = prevCore.isEmpty
        ? const <LhIntradayBucket>[]
        : _halfHourIncrementsFromPts(prevCore, bucketMinutes: bar);
    final effectiveNowMinute = isToday
        ? (clockMinute ?? nowPt?.minute ?? (dayPts.isEmpty ? null : dayPts.last.minute))
        : null;
    // 还没发生的时段不能点。
    final limitMin = isToday
        ? (effectiveNowMinute ?? (dayPts.isEmpty ? 0 : dayPts.last.minute))
        : 1440;
    // 窗口：今天以最新快照为准往前数，往前的日子以 24:00 为准。
    final liveLatest = isToday ? (dayPts.isEmpty ? (effectiveNowMinute ?? 1439) : dayPts.last.minute) : 1439;
    final latest = (_bucketTip != null && _windowPage == 0 ? _anchorLatest : null) ?? liveLatest;
    final range = lhIntradayWindowRange(win, latest: latest, page: _windowPage);
    final ws = range.start;
    final we = range.end;

    // 选中的那根柱（换窗口 / 换天后可能越界或不在窗口里，就当没选）。
    var selBucket = _bucketTip;
    if (selBucket != null &&
        (selBucket < 0 ||
            selBucket >= increments.length ||
            increments[selBucket].startMinute >= limitMin ||
            increments[selBucket].startMinute < ws ||
            increments[selBucket].startMinute >= we)) {
      selBucket = null;
    }
    // 时段末端那次快照：画准星 + 圆环；前一日同一时刻画紫点。
    int? endIdx;
    _Pt? selPrev;
    if (selBucket != null) {
      final startMin = increments[selBucket].startMinute;
      final endMin = increments[selBucket].endMinute;
      for (var i = 0; i < core.length; i++) {
        if (core[i].minute >= endMin) break;
        // 只认落在时段里的快照；时段里一条都没有（无快照柱）就不画准星，免得指到时段外。
        if (core[i].minute >= startMin) endIdx = i;
      }
      if (endIdx != null) {
        final targetMin = core[endIdx].minute;
        for (final p in prevCore) {
          if (p.minute > targetMin) break;
          selPrev = p;
        }
      }
    }

    Widget chart;
    Widget? panel;
    if (widget.isRate) {
      chart = _placeholder('${widget.metricLabel}是比率，没有分时累计 · 看「近7天」');
    } else if (empty) {
      chart = _placeholder(
        d == null
            ? '分时数据加载中…'
            : d.failed
            ? '分时数据暂时取不到，稍后下拉刷新'
            : '暂无分时数据',
      );
    } else {
      int? hitBucket(double dx, double width) {
        final span = width - _MinutePainter._l - _MinutePainter._r;
        if (span <= 0 || increments.isEmpty) return null;
        if (dx < _MinutePainter._l - 6 || dx > width - _MinutePainter._r + 6) return null;
        final minute = (ws + (dx - _MinutePainter._l) / span * (we - ws)).clamp(ws.toDouble(), we - 0.5);
        final b = (minute ~/ bar).clamp(0, increments.length - 1);
        if (increments[b].startMinute >= limitMin) return null;
        return b;
      }

      chart = SizedBox(
        key: const ValueKey('lh-intraday-minute-chart'),
        // 2026-12-15 · 七条线 + 点位卡，比原来高 40。
        height: 286,
        child: LayoutBuilder(
          builder: (context, box) {
            final size = Size(box.maxWidth, 286);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (e) {
                final hit = hitBucket(e.localPosition.dx, size.width);
                // 上次拉失败的，这次点重新拉。
                _breakdowns.removeWhere((_, v) => v.failed);
                if (hit == null) {
                  if (_bucketTip != null) setState(() => _bucketTip = null);
                  return;
                }
                setState(() {
                  _bucketTip = _bucketTip == hit ? null : hit;
                  _anchorLatest = _bucketTip == null ? null : latest;
                });
              },
              onHorizontalDragStart: (_) => _dragging = true,
              onHorizontalDragUpdate: (e) {
                final hit = hitBucket(e.localPosition.dx, size.width);
                if (hit != null && hit != _bucketTip) {
                  setState(() {
                    _bucketTip = hit;
                    _anchorLatest = latest;
                  });
                }
              },
              onHorizontalDragEnd: (_) => setState(() => _dragging = false),
              onHorizontalDragCancel: () => setState(() => _dragging = false),
              child: TweenAnimationBuilder<double>(
                key: ValueKey('min|${widget.metricKey}|${day.offset}'),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (context, t, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _MinutePainter(
                    day: dayPts,
                    back: backLines,
                    normal: normal,
                    band: _c(const Color(0xFFE3DBF9), role: DunesColorRole.surface),
                    dayName: dayWord,
                    increments: increments,
                    bucketMinutes: bar,
                    selectedBucket: selBucket,
                    winStart: ws,
                    winEnd: we,
                    tickMinutes: win.tick,
                    isToday: isToday,
                    nowMinute: effectiveNowMinute,
                    staleMinutes: staleMinutes,
                    selectedIndex: endIdx,
                    progress: t,
                    fmtAxis: (v, step) {
                      final stepWan = step / 10000;
                      final digits = stepWan < 0.1 - 1e-9
                          ? 2
                          : ((stepWan - stepWan.roundToDouble()).abs() > 1e-6 ? 1 : 0);
                      return '${_lhWan(v, digits: digits)}万';
                    },
                    fmtValue: _withUnit,
                    red: red,
                    green: green,
                    accent: _c(_kLinePurpleDeep),
                    mute: _c(const Color(0xFF9A95AA)),
                    grid: _c(const Color(0xFFF0EDF6), role: DunesColorRole.border),
                    future: _c(const Color(0xFFFAF9FD), role: DunesColorRole.surface),
                    futureText: _c(const Color(0xFFB8B3C6)),
                    halo: _c(Colors.white, role: DunesColorRole.surface),
                    textScale: MediaQuery.textScalerOf(context),
                  ),
                ),
              ),
            );
          },
        ),
      );

      if (selBucket != null) {
        final b = increments[selBucket];
        LhIntradayBreakdown? breakdown;
        var loading = false;
        final wantBreakdown = widget.fetchBreakdown != null &&
            lhIntradaySnapshotKey(widget.metricKey) == 'profit' &&
            b.delta != null;
        if (wantBreakdown) {
          final date = (d != null && d.date.isNotEmpty) ? d.date : _ymd(day.date);
          final endMin = math.min(b.endMinute, 1440);
          final key = '$date|${b.startMinute}|$endMin|${isToday ? dayPts.last.minute : -1}';
          breakdown = _breakdowns[key];
          if (breakdown == null) {
            if (!_dragging) _ensureBreakdown(key, date, b.startMinute, endMin);
            // 今天来了新快照、同一时段重拉时，先显示上一次的结果。
            breakdown = _breakdownLatest[_breakdownSlot(key)];
            loading = breakdown == null;
          }
        }
        panel = _bucketPanel(
          day: day,
          isToday: isToday,
          bucket: b,
          prevDelta: _prevSameDelta(
            prevCore,
            b,
            fallback: selBucket < prevIncrements.length ? prevIncrements[selBucket].delta : null,
            // 今天还没走完的时段：前一日只比到同一时刻，不拿整段比半段。
            upTo: isToday && b.endMinute > core.last.minute ? core.last.minute : null,
          ),
          lastBucket: selBucket > 0 ? increments[selBucket - 1] : null,
          prevCumPt: selPrev,
          endPt: endIdx == null ? null : core[endIdx],
          lastPt: dayPts.last,
          showBreakdown: wantBreakdown,
          breakdown: breakdown,
          loading: loading,
        );
      }
    }

    final showWin = !widget.isRate && !empty;
    final tipPanel = panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showWin) ...[
          _windowBar(),
          if (win.span < 1440) ...[
            const SizedBox(height: 6),
            _windowNav(dayTag: isToday ? '今日' : _md(day.date), win: win, start: ws, end: we, latest: latest),
          ],
          const SizedBox(height: 8),
        ],
        chart,
        if (showWin) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _legend(Container(width: 16, height: 2.5, color: red), '$dayWord累计'),
              if (normal != null && normal.hasBand)
                _legend(
                  Container(
                    width: 16,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _c(const Color(0xFFE3DBF9), role: DunesColorRole.surface),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  '正常范围',
                ),
              if (prevPts.isNotEmpty)
                _legend(SizedBox(width: 16, height: 4, child: CustomPaint(painter: _DashPainter(_c(_kPrevDash)))), '$prevWord累计'),
              if (backPts.length > 1 && backPts[1].isNotEmpty)
                _legend(SizedBox(width: 16, height: 4, child: CustomPaint(painter: _DashPainter(_c(_kPrev2Dash)))), '${backName(1)}累计'),
              if (olderCount > 0)
                _legend(Container(width: 16, height: 1.5, color: _c(_kOlderLine)), '更早 $olderCount 天'),
              _legend(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(width: 4, height: 8, color: red.withAlpha(200)),
                    const SizedBox(width: 2),
                    Container(width: 4, height: 5, color: green.withAlpha(200)),
                  ],
                ),
                '每${lhIntradayBarLabel(bar)}增量',
              ),
              _legend(
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(color: mute.withAlpha(140), shape: BoxShape.circle),
                ),
                '无快照',
              ),
              // 横轴是资管数据同步到灯塔的时刻，不是交易发生的时刻。
              Text(
                '按数据同步时间',
                style: LhTypography.sans(context: context, size: 10.5, color: mute),
              ),
            ],
          ),
        ],
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: tipPanel == null
              ? const SizedBox(width: double.infinity)
              : Padding(padding: const EdgeInsets.only(top: 12), child: tipPanel),
        ),
      ],
    );
  }

  /// 时间窗口：30分钟 / 1小时 / 3小时 / 6小时 / 12小时 / 24小时。
  Widget _windowBar() {
    final purple = _c(_kLinePurpleDeep);
    final ink2 = _c(LhColors.ink2);
    return Container(
      key: const ValueKey('lh-intraday-window'),
      height: _kGranBarH,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFF2EFF7), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (var i = 0; i < kLhIntradayWindows.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == _window,
                label: kLhIntradayWindows[i].span >= 1440
                    ? '看全天'
                    : '只看最近${kLhIntradayWindows[i].label}',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (i == _window) return;
                    setState(() {
                      _window = i;
                      _windowPage = 0;
                      _bucketTip = null;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == _window ? purple : purple.withAlpha(0),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        kLhIntradayWindows[i].label,
                        maxLines: 1,
                        style: LhTypography.sans(
                          context: context,
                          size: 11.5,
                          weight: i == _window ? FontWeight.w700 : FontWeight.w500,
                          color: i == _window ? Colors.white : ink2,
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
  }

  /// 窗口下面一行：‹ 今日 13:20–13:50 最近30分钟 ›，左右各翻一个窗口。
  Widget _windowNav({
    required String dayTag,
    required LhIntradayWindow win,
    required int start,
    required int end,
    required int latest,
  }) {
    final purpleDeep = _c(const Color(0xFF3B2A7A));
    final mute = _c(LhColors.mute2);
    final canPrev = start > 0;
    final canNext = _windowPage < 0 &&
        lhIntradayWindowRange(win, latest: latest, page: _windowPage + 1).end > end;
    Widget arrow({required bool left, required bool enabled}) => Semantics(
      button: true,
      enabled: enabled,
      label: left ? '往前一个窗口' : '往后一个窗口',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: !enabled
            ? null
            : () => setState(() {
                _windowPage += left ? -1 : 1;
                _bucketTip = null;
              }),
        child: Container(
          width: 36,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _c(const Color(0xFFF7F5FC), role: DunesColorRole.surface),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
            size: 18,
            color: enabled ? purpleDeep : purpleDeep.withAlpha(70),
          ),
        ),
      ),
    );
    final note = _windowPage == 0 ? '最近${win.label}' : '往前 ${-_windowPage} 段';
    return Row(
      key: const ValueKey('lh-intraday-window-nav'),
      children: [
        arrow(left: true, enabled: canPrev),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  '$dayTag ${_hhmm(start)}–${end >= 1440 ? '24:00' : _hhmm(end)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LhTypography.sans(context: context, size: 12.5, weight: FontWeight.w700, color: purpleDeep),
                ),
              ),
              const SizedBox(width: 6),
              Text(note, style: LhTypography.sans(context: context, size: 10.5, color: mute)),
            ],
          ),
        ),
        arrow(left: false, enabled: canNext),
      ],
    );
  }

  /// 点一根增量柱后，图下面展开的「时段解读」：一句话讲清这段，再分三行对比、利润从哪来。
  Widget _bucketPanel({
    required LhIntradayDay day,
    required bool isToday,
    required LhIntradayBucket bucket,
    required double? prevDelta,
    required LhIntradayBucket? lastBucket,
    required _Pt? prevCumPt,
    required _Pt? endPt,
    required _Pt lastPt,
    required bool showBreakdown,
    required LhIntradayBreakdown? breakdown,
    required bool loading,
  }) {
    final red = _c(_kIntradayRed);
    final green = _c(LhColors.pos);
    final ink = _c(LhColors.ink);
    final ink2 = _c(LhColors.ink2);
    final mute = _c(LhColors.mute2);
    final purple = _c(_kLinePurpleDeep);
    final purpleDeep = _c(const Color(0xFF3B2A7A));
    final rule = _c(const Color(0xFFE9E4F5), role: DunesColorRole.border);
    TextStyle s(double sz, Color c, {FontWeight w = FontWeight.w500, double? height}) =>
        LhTypography.sans(context: context, size: sz, weight: w, color: c, height: height);
    Color tone(double v) => v >= 0 ? red : green;

    final endLabel = bucket.endMinute >= 1440 ? '24:00' : _hhmm(bucket.endMinute);
    final range = '${_hhmm(bucket.startMinute)}–$endLabel';
    final inProgress = isToday && bucket.endMinute > lastPt.minute;
    final lastAt = lastPt.at.isEmpty ? _hhmm(lastPt.minute) : lastPt.at;
    final delta = bucket.delta;
    final prevWord = isToday ? '昨日' : '前一日';
    final prevSpoken = isToday ? '昨天' : '前一天';
    final prevTag = isToday ? '昨日' : _md(day.date.subtract(const Duration(days: 1)));
    final span = bucket.endMinute - bucket.startMinute;
    final dur = span >= 60 ? '这 ${span ~/ 60} 小时' : (span == 30 ? '这半小时' : '这 $span 分钟');
    final isProfit = lhIntradaySnapshotKey(widget.metricKey) == 'profit';
    String amt(double v) => '${_num(v.abs())}$_unit';
    String moreLess(double v) => v >= 0 ? '多' : '少';

    Widget rule1() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: SizedBox(height: 1, child: ColoredBox(color: rule)),
    );

    final header = Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: _c(Colors.white, role: DunesColorRole.surface),
            border: Border.all(color: _c(const Color(0xFFE3DCF6), role: DunesColorRole.border)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(range, style: s(12, purple, w: FontWeight.w700)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  inProgress ? '截至 $lastAt' : dur,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s(12, ink2),
                ),
              ),
              if (delta != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _signed(amt(delta), delta),
                      maxLines: 1,
                      style: LhTypography.number(context: context, size: 20, color: tone(delta)),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          label: '收起时段解读',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _bucketTip = null),
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _c(Colors.white, role: DunesColorRole.surface),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(Icons.close_rounded, size: 16, color: ink2),
            ),
          ),
        ),
      ],
    );

    final children = <Widget>[header];

    if (delta == null) {
      children
        ..add(const SizedBox(height: 10))
        ..add(Text('这段时间没有快照，算不出增量。', style: s(13, mute, height: 1.6)));
    } else {
      // ── 三种对比（同一份数，既写进第一句话，也分三行列出来）──
      final phrases = <String>[];
      final rows = <Widget>[];
      void addRow(String label, String base, double diff, double baseValue) {
        final pct = baseValue.abs() >= 1 ? diff / baseValue.abs() * 100 : null;
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: s(12.5, ink))),
                    const SizedBox(width: 6),
                    Text(
                      '${_signed(_diff(diff), diff)}${pct == null ? '' : ' ${lhMomText(pct)}'}',
                      style: s(13, tone(diff), w: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(base, maxLines: 1, overflow: TextOverflow.ellipsis, style: s(11, _c(_kPrevDash))),
              ],
            ),
          ),
        );
      }

      // ① 较上一时段：上一根柱有快照、且不是跨断档的汇总柱才比。
      final lb = lastBucket;
      final ld = lb?.delta;
      if (lb != null && ld != null && !lb.gapCarry) {
        final lbEnd = lb.endMinute >= 1440 ? '24:00' : _hhmm(lb.endMinute);
        addRow(
          '较上一时段',
          '${_hhmm(lb.startMinute)}–$lbEnd${inProgress ? ' 整段' : ''} ${_signed(_diff(ld), ld)}',
          delta - ld,
          ld,
        );
        phrases.add('比上一时段${moreLess(delta - ld)} ${amt(delta - ld)}');
      }
      // ② 较前一日同时段：今天没走完的时段只比到同一时刻（见 _prevSameDelta）。
      final pd = prevDelta;
      if (pd != null) {
        final prevRange = inProgress ? '${_hhmm(bucket.startMinute)}–$lastAt' : range;
        addRow('较$prevWord同时段', '$prevTag $prevRange ${_signed(_diff(pd), pd)}', delta - pd, pd);
        phrases.add('比$prevSpoken同一时段${moreLess(delta - pd)} ${amt(delta - pd)}');
      }
      // ③ 累计较前一日同刻：时段末那次快照的累计 vs 前一日同一时刻（含）最近一次快照的累计。
      final pc = prevCumPt;
      final ec = endPt;
      String? cumPhrase;
      if (pc != null && ec != null) {
        final at = pc.at.isEmpty ? _hhmm(pc.minute) : pc.at;
        final cd = ec.v - pc.v;
        addRow('累计较$prevWord同刻', '$prevTag $at 累计 ${_withUnit(pc.v)}', cd, pc.v);
        final pct = pc.v.abs() >= 1 ? '（${lhMomText(cd / pc.v.abs() * 100)}）' : '';
        final ecAt = ec.at.isEmpty ? _hhmm(ec.minute) : ec.at;
        cumPhrase = '截至 $ecAt 累计 ${_withUnit(ec.v)}，比$prevSpoken同一时刻${moreLess(cd)} ${amt(cd)}$pct';
      } else if (ec != null) {
        final ecAt = ec.at.isEmpty ? _hhmm(ec.minute) : ec.at;
        cumPhrase = '截至 $ecAt 累计 ${_withUnit(ec.v)}';
      }

      // ── 第一句话 ──
      final verb = isProfit ? (delta >= 0 ? '赚了' : '亏了') : '$_word${delta >= 0 ? '增加' : '减少'}';
      final lead = StringBuffer('$dur$verb ${amt(delta)}');
      if (phrases.isNotEmpty) lead.write('，${phrases.join('，')}');
      if (cumPhrase != null) lead.write('；$cumPhrase');
      lead.write('。');
      if (bucket.gapCarry) lead.write('（含此前断档的累计）');
      children
        ..add(const SizedBox(height: 10))
        ..add(Text(lead.toString(), style: s(13.5, ink, height: 1.7)));

      // ── 第二句话：利润从哪来（有构成才写）──
      final bd = breakdown;
      if (showBreakdown && bd != null && bd.available && bd.items.isNotEmpty) {
        final sentence = _breakdownSentence(bd);
        if (sentence != null) {
          children
            ..add(const SizedBox(height: 6))
            ..add(Text(sentence, style: s(13.5, ink, height: 1.7)));
        }
      }

      if (rows.isNotEmpty) {
        children
          ..add(rule1())
          ..add(Text('对比', style: s(11.5, purpleDeep, w: FontWeight.w700)))
          ..addAll(rows);
      }
      if (showBreakdown) {
        children
          ..add(rule1())
          ..add(_breakdownView(breakdown, loading, delta));
      }
    }

    return Container(
      key: const ValueKey('lh-intraday-bucket-panel'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFF7F5FC), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  /// 「主要来自 中石油（广东中石油加油卡）+0.38万和中海油（浙江中海油直充）+0.29万；中石化（福建中石化电子券）拉低了 0.31万。」
  String? _breakdownSentence(LhIntradayBreakdown bd) {
    String who(LhIntradayBreakdownItem it) {
      final detail = it.project.isNotEmpty && it.project != '(无项目名称)' ? it.project : it.province;
      return detail.isEmpty ? it.product : '${it.product}（$detail）';
    }

    final ups = [for (final it in bd.items) if (it.profit > 0) it];
    final downs = [for (final it in bd.items) if (it.profit < 0) it];
    final parts = <String>[];
    if (ups.isNotEmpty) {
      parts.add('主要来自${ups.take(2).map((it) => '${who(it)} ${_signed('${_lhWan(it.profit.abs())}万', it.profit)}').join('和')}');
    }
    if (downs.isNotEmpty) {
      parts.add('${downs.take(2).map(who).join('、')}拉低了 ${_lhWan(downs.take(2).fold<double>(0, (a, it) => a + it.profit).abs())}万');
    }
    if (parts.isEmpty) return null;
    return '${parts.join('；')}。';
  }

  /// 解读下半：利润从哪来（前 N 条 + 其他），带一条按占比分段的色条。
  Widget _breakdownView(LhIntradayBreakdown? bd, bool loading, double? bucketDelta) {
    final red = _c(_kIntradayRed);
    final green = _c(LhColors.pos);
    final ink = _c(LhColors.ink);
    final ink2 = _c(LhColors.ink2);
    final mute = _c(LhColors.mute2);
    final purple = _c(_kLinePurpleDeep);
    final purpleDeep = _c(const Color(0xFF3B2A7A));
    TextStyle s(double sz, Color c, {FontWeight w = FontWeight.w500}) =>
        LhTypography.sans(context: context, size: sz, weight: w, color: c);

    Widget titled(Widget body, {String? note}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: Text('利润从哪来', style: s(11.5, purpleDeep, w: FontWeight.w700))),
            if (note != null) Text(note, style: s(10.5, mute)),
          ],
        ),
        const SizedBox(height: 8),
        body,
      ],
    );
    Widget note(String text) => titled(Text(text, style: s(12, mute)));

    if (bd == null) {
      if (!loading) return const SizedBox.shrink();
      return titled(
        Row(
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: purple),
            ),
            const SizedBox(width: 6),
            Text('利润构成加载中…', style: s(12, mute)),
          ],
        ),
      );
    }
    if (bd.failed) return note('构成暂时取不到，再点一次重试');
    if (bd.restricted) return note('当前数据范围看不到构成');
    if (!bd.available) return note('这一天还没有构成快照');
    if (bd.items.isEmpty) {
      return note(bd.endAt.isEmpty ? '该时段还没有构成快照' : '该时段各产品利润没有变化');
    }

    final other = bd.other;
    final segs = <({Color color, double share})>[
      for (var i = 0; i < bd.items.length; i++)
        (color: _c(_kCompColors[i % _kCompColors.length]), share: bd.items[i].share),
      if (other != null) (color: _c(_kCompOther), share: other.share),
    ];

    Widget row(Color color, String title, String meta, double profit, double share) => Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 5),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: s(13, ink, w: FontWeight.w600)),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _signed('${_lhWan(profit.abs())}万', profit),
                      style: s(13, profit >= 0 ? red : green, w: FontWeight.w700),
                    ),
                    const SizedBox(width: 8),
                    Text('${(share * 100).toStringAsFixed(0)}%', style: s(11.5, ink2)),
                  ],
                ),
                const SizedBox(height: 1),
                Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: s(11, mute)),
              ],
            ),
          ),
        ],
      ),
    );

    final mismatch = bucketDelta != null &&
        (bucketDelta - bd.total).abs() >= math.max(100.0, bucketDelta.abs() * 0.02);
    final head = 'Top ${bd.items.length}${other != null ? ' + 其他' : ''}';
    return titled(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 对不上时写清构成是拿哪两次快照相减的，方便和柱子的取点对照查原因。
          if (mismatch && bd.endAt.isNotEmpty) ...[
            Text(
              '构成按 ${bd.startAt.isEmpty ? '00:00' : bd.startAt}–${bd.endAt} 两次快照相减，'
              '和柱子差 ${_lhWan((bucketDelta! - bd.total).abs())}万',
              style: s(10.5, _c(LhColors.copper)),
            ),
            const SizedBox(height: 6),
          ],
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 7,
              child: Row(
                children: [
                  for (var i = 0; i < segs.length; i++) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: math.max(1, (segs[i].share * 1000).round()),
                      child: ColoredBox(color: segs[i].color),
                    ),
                  ],
                ],
              ),
            ),
          ),
          for (var i = 0; i < bd.items.length; i++)
            row(segs[i].color, bd.items[i].product, bd.items[i].meta, bd.items[i].profit, bd.items[i].share),
          if (other != null)
            row(_c(_kCompOther), '其他', '其余 ${other.count} 项', other.profit, other.share),
        ],
      ),
      // 构成快照和分时快照偶尔不是同一次（采样失败补采）：对不上时标出明细合计。
      note: bd.partial
          ? '$head · 含开始记录前累计'
          : mismatch
          ? '$head · 明细合计 ${_signed('${_lhWan(bd.total.abs())}万', bd.total)}'
          : '$head · 占本时段',
    );
  }

  Widget _placeholder(String text) => SizedBox(
    height: 150,
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: LhTypography.sans(context: context, size: 12, color: _c(LhColors.mute2)),
      ),
    ),
  );

  Widget _legend(Widget mark, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      mark,
      const SizedBox(width: 5),
      Text(text, style: LhTypography.sans(context: context, size: 11, color: _c(LhColors.mute2))),
    ],
  );

  // ── 近7天 ──
  /// 2026-12-15 · 大数卡近期走势「7天 | 14天」（样子同列表卡）。
  Widget _heroRangeToggle(Color purple, Color mute) {
    Widget seg(String text, bool on, bool toLong) => Semantics(
      button: true,
      selected: on,
      label: '看$text走势',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: on
            ? null
            : () => setState(() {
                _long = toLong;
                _tipIndex = null;
              }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: on ? _c(Colors.white, role: DunesColorRole.surface) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            text,
            style: LhTypography.sans(
              context: context,
              size: 10.5,
              weight: on ? FontWeight.w700 : FontWeight.w500,
              color: on ? purple : mute,
            ),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFF1EDF8), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [seg('7天', !_long, false), seg('14天', _long, true)],
      ),
    );
  }

  Widget _weekSection(List<LhIntradayDay> days, int sel, double? avg, int? maxI, int? minI, int doneCount) {
    final red = _c(_kIntradayRed);
    final ink2 = _c(LhColors.ink2);
    final mute = _c(LhColors.mute2);
    final todayI = days.lastIndexWhere((d) => d.isToday);
    final today = todayI < 0 ? null : days[todayI];

    // 今天那一列的「昨日同时」：今天、昨天都有真快照才画。
    double? prevSame;
    final td = widget.todayData;
    if (!widget.isRate && lhIntradayHasSnapshot(widget.metricKey) && td != null) {
      final tPts = _snapPoints(td.today, widget.metricKey);
      if (tPts.isNotEmpty) {
        for (final p in _snapPoints(td.prev, widget.metricKey)) {
          if (p.minute > tPts.last.minute) break;
          prevSame = p.v;
        }
      }
    }
    // 今天的数：卡正在看今天就用大数（和上面对得上），否则用日走势里的。
    final todayValue = today == null ? null : (sel == todayI ? widget.value : today.value);
    final values = [
      for (var i = 0; i < days.length; i++) i == todayI ? todayValue : days[i].value,
    ];

    // 2026-12-01 · 趋势图每一天都要环比：横轴日期下面一行「▲12% / ▼5.3%」。
    final momRow = days.any((d) => d.hasMom);
    final chartH = momRow ? 220.0 : 206.0;
    final chart = SizedBox(
      height: chartH,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = Size(box.maxWidth, chartH);
          final g = _WeekGeom(size, values, avg: avg, prevSame: prevSame, momRow: momRow);
          final tip = _tipIndex;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (e) {
              final i = g.indexAt(e.localPosition.dx);
              if (i == null || values[i] == null) {
                setState(() => _tipIndex = null);
                return;
              }
              final now = DateTime.now();
              final last = _lastTapAt;
              if (_lastTapOffset == days[i].offset &&
                  last != null &&
                  now.difference(last).inMilliseconds <= 320) {
                _lastTapOffset = null;
                _lastTapAt = null;
                setState(() => _tipIndex = null);
                widget.onDayCommit(days[i].offset);
                return;
              }
              _lastTapOffset = days[i].offset;
              _lastTapAt = now;
              setState(() => _tipIndex = _tipIndex == i ? null : i);
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('week|${widget.metricKey}'),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1000),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => CustomPaint(
                      painter: _WeekPainter(
                        geom: g,
                        days: days,
                        todayIndex: todayI,
                        selectedIndex: sel,
                        maxIndex: maxI,
                        minIndex: minI,
                        tipIndex: tip,
                        progress: t,
                        isRate: widget.isRate,
                        monthly: widget.monthly,
                        red: red,
                        green: _c(LhColors.pos),
                        redSoft: _c(const Color(0xFFFDF1EF), role: DunesColorRole.surface),
                        purple: _c(_kLinePurple),
                        purpleDeep: _c(_kLinePurpleDeep),
                        purpleLight: _c(_kLinePurpleLight),
                        selFill: _c(const Color(0xFFF5F2FC), role: DunesColorRole.surface),
                        ink2: ink2,
                        mute: _c(const Color(0xFF9A95AA)),
                        connector: _c(const Color(0xFFC9C4D6)),
                        tick: _c(const Color(0xFFA9A3BA)),
                        grid: _c(const Color(0xFFF0EDF6), role: DunesColorRole.border),
                        halo: _c(Colors.white, role: DunesColorRole.surface),
                        textScale: MediaQuery.textScalerOf(context),
                        dense: days.length > 7,
                      ),
                    ),
                  ),
                ),
                if (tip != null && tip < days.length && values[tip] != null)
                  _weekTip(g, days, tip, values[tip]!, avg, prevSame),
              ],
            ),
          );
        },
      ),
    );

    // 统计三格
    Widget stat(String label, String? value) => Expanded(
      child: Column(
        children: [
          Text(label, style: LhTypography.sans(context: context, size: 11, color: mute)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value ?? '—',
                    style: LhTypography.number(context: context, size: 16, color: red).copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (value != null)
                    TextSpan(
                      text: _unit,
                      style: LhTypography.sans(context: context, size: 10.5, weight: FontWeight.w600, color: red),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    Widget vline() => Container(width: 1, height: 30, color: _c(const Color(0xFFECE8F4), role: DunesColorRole.border));
    final sum = [
      for (var i = 0; i < days.length; i++)
        if (i != todayI && days[i].value != null) days[i].value!,
    ].fold<double>(0, (a, b) => a + b);
    final stats = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: widget.isRate
          ? [
              stat('日均', avg == null ? null : _num(avg)),
              vline(),
              stat(maxI == null ? '最高' : '最高 · ${_bucketLabel(days[maxI].date)}', maxI == null ? null : _num(days[maxI].value!)),
              vline(),
              stat(minI == null ? '最低' : '最低 · ${_bucketLabel(days[minI].date)}', minI == null ? null : _num(days[minI].value!)),
            ]
          : [
              stat(widget.monthly ? '$doneCount个月累计' : '$doneCount日累计', doneCount == 0 ? null : _num(sum)),
              vline(),
              stat('${widget.monthly ? '月均' : '日均'}$_word', avg == null ? null : _num(avg)),
              vline(),
              stat(maxI == null ? '最高' : '最高 · ${_bucketLabel(days[maxI].date)}', maxI == null ? null : _num(days[maxI].value!)),
            ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LighthouseChartSemantics(
          label: widget.monthly ? '月度趋势图' : '近7天趋势图',
          child: chart,
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            _legend(Container(width: 16, height: 2.5, color: _c(_kLinePurple)), widget.monthly ? '完整月' : '完整日'),
            _legend(
              SizedBox(width: 16, height: 4, child: CustomPaint(painter: _DashPainter(_c(_kLinePurple).withAlpha(150)))),
              widget.monthly ? '完整月均值' : '前${doneCount}日日均',
            ),
            if (!widget.monthly || todayI >= 0)
              _legend(Container(width: 16, height: 2.5, color: red), widget.monthly ? '本月（进行中）' : '今天（进行中）'),
            if (prevSame != null)
              _legend(SizedBox(width: 16, height: 4, child: CustomPaint(painter: _DashPainter(_c(const Color(0xFFA9A3BA))))), '昨日同时'),
          ],
        ),
        const SizedBox(height: 11),
        // 2026-12-15 · 去掉「x 最高 · 今天已达日均 x%」信息条：最高和上面统计重复，
        //   今天的累计比前几天全天日均，白天必然偏低，容易误读。
        stats,
      ],
    );
  }

  Widget _weekTip(_WeekGeom g, List<LhIntradayDay> days, int i, double v, double? avg, double? prevSame) {
    final day = days[i];
    final red = _c(_kIntradayRed);
    final green = _c(LhColors.pos);
    final ink = _c(LhColors.ink);
    final ink2 = _c(LhColors.ink2);
    final purple = _c(LhColors.purple);
    final lines = <Widget>[];
    TextStyle s(double size, Color c, {FontWeight w = FontWeight.w500}) =>
        LhTypography.sans(context: context, size: size, weight: w, color: c);
    if (widget.monthly) {
      lines.add(Text('${day.date.year}年${day.date.month}月${day.isToday ? ' · 进行中' : ' · 全月'}', style: s(11, ink2)));
    } else if (day.isToday) {
      lines.add(Text('今天 · 周${_weekday(day.date)}${widget.asOfMinute == null ? '' : ' 截至${_hhmm(widget.asOfMinute!)}'}', style: s(11, ink2)));
    } else {
      lines.add(Text('${_md(day.date)} 周${_weekday(day.date)}', style: s(11, ink2)));
    }
    final extra = <InlineSpan>[];
    if (day.isToday && prevSame != null) {
      final diff = v - prevSame;
      extra.add(TextSpan(text: '  比昨日同时 ${_signed(_diff(diff), diff)}', style: s(11, diff >= 0 ? red : green, w: FontWeight.w600)));
    } else if (!day.isToday && avg != null) {
      final diff = v - avg;
      extra.add(TextSpan(text: '  较${widget.monthly ? '月均' : '日均'} ${_signed(_diff(diff), diff)}', style: s(11, diff >= 0 ? red : green, w: FontWeight.w600)));
    }
    lines.add(
      Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: _withUnit(v),
              style: LhTypography.number(context: context, size: 14, color: ink).copyWith(fontWeight: FontWeight.w700),
            ),
            ...extra,
          ],
        ),
      ),
    );
    if (day.isToday && avg != null && avg.abs() >= 1e-9 && !widget.isRate) {
      lines.add(Text('已达${widget.monthly ? '月均' : '日均'} ${(v / avg * 100).toStringAsFixed(0)}%', style: s(11, ink2)));
    }
    final momUp = day.momUp;
    if (day.hasMom || days.any((d) => d.hasMom)) {
      lines.add(
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '环比 ${widget.monthly ? '上月' : '上月同日'} ', style: s(11, ink2)),
              TextSpan(
                text: day.momText(pp: widget.isRate, digits: 1) ?? (day.isToday ? '还在累计，不比' : '暂无'),
                style: s(11, momUp == null ? ink2 : (momUp ? red : green), w: FontWeight.w600),
              ),
            ],
          ),
        ),
      );
    }
    if (widget.monthly || !widget.isRate) {
      lines.add(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            setState(() => _tipIndex = null);
            widget.onDayTap(day.offset);
            if (!widget.monthly) widget.onViewChanged('min');
          },
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(widget.monthly ? '预览该月 →' : (day.isToday ? '看今天分时 →' : '看当天分时 →'), style: s(11, purple, w: FontWeight.w700)),
          ),
        ),
      );
    }
    final anchorX = math.min(math.max(g.x(i), 78.0), math.max(78.0, g.size.width - 70));
    // 浮层放点上面；上面放不下（会伸出图外，点不到「看当天分时」）就放点下面。
    const tipH = 98.0;
    final pointTop = math.min(g.y(v), prevSame != null && day.isToday ? g.y(prevSame) : g.y(v));
    final above = pointTop - 14 - tipH >= 0;
    return Positioned(
      left: anchorX,
      top: above ? pointTop - 14 : math.max(g.y(v), prevSame != null && day.isToday ? g.y(prevSame) : g.y(v)) + 16,
      child: FractionalTranslation(
        translation: Offset(-0.5, above ? -1 : 0),
        child: TweenAnimationBuilder<double>(
          key: ValueKey('tip|$i'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.scale(
              scale: 0.94 + 0.06 * t,
              alignment: above ? Alignment.bottomCenter : Alignment.topCenter,
              child: child,
            ),
          ),
          child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _c(Colors.white, role: DunesColorRole.surface),
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [BoxShadow(color: Color(0x2E28185A), blurRadius: 24, offset: Offset(0, 8))],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: lines,
          ),
        ),
        ),
      ),
    );
  }

  // ── 选择日期查看分时 ──
  Widget _dateStrip(List<LhIntradayDay> days) {
    final ink = _c(LhColors.ink);
    final mute = _c(LhColors.mute2);
    final purple = _c(LhColors.purple);
    return Row(
      children: [
        for (var i = 0; i < days.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Builder(
              builder: (context) {
                final day = days[i];
                final selected = day.offset == widget.selectedOffset;
                final committed = day.offset == widget.committedOffset && widget.committedOffset != widget.selectedOffset;
                final v = day.value;
                final top = widget.monthly
                    ? (day.isToday ? '本月' : '${day.date.year}')
                    : (day.isToday ? '今天' : _weekday(day.date));
                final deep = _c(_kLinePurpleDeep);
                final fg = selected ? deep : ink;
                final fgSoft = selected ? purple : mute;
                return LhPressScale(
                  scale: 0.93,
                  child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.monthly && v == null ? null : () => _tapDay(day.offset),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      // 2026-11-23 · 选中格不再用实心紫渐变：浅紫底 + 紫边 + 紫字。
                      color: _c(
                        selected ? const Color(0xFFF0EAFB) : const Color(0xFFF8F7FA),
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? _c(LhColors.purple, role: DunesColorRole.border)
                            : Colors.transparent,
                      ),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(top, textAlign: TextAlign.center, style: LhTypography.sans(context: context, size: 11, color: fgSoft)),
                            const SizedBox(height: 1),
                            Text(
                              widget.monthly ? '${day.date.month}月' : '${day.date.day}',
                              textAlign: TextAlign.center,
                              style: LhTypography.number(context: context, size: 14, color: fg).copyWith(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        // 整页现在停在这天（单击预览了别的天时提示一下）。
                        if (committed)
                          Positioned(
                            top: -2,
                            right: 5,
                            child: Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(color: purple, shape: BoxShape.circle),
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
      ],
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter old) => old.color != color;
}

TextPainter _tp(TextScaler scale, String text, double size, Color color, {FontWeight weight = FontWeight.w500}) =>
    TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: size, color: color, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scale,
      maxLines: 1,
    )..layout();

/// 分时图：上方阶梯累计线（当天实线/长间隔虚线 + 昨天紫虚线），下方半小时增量柱（涨红跌绿，无快照打灰点）。
class _MinutePainter extends CustomPainter {
  _MinutePainter({
    required this.day,
    this.back = const [],
    this.normal,
    this.band = const Color(0xFFE3DBF9),
    required this.dayName,
    required this.increments,
    this.bucketMinutes = kLhIntradayBucketMinutes,
    this.selectedBucket,
    this.winStart = 0,
    this.winEnd = 1440,
    this.tickMinutes = 240,
    required this.isToday,
    required this.nowMinute,
    required this.staleMinutes,
    required this.selectedIndex,
    required this.progress,
    required this.fmtAxis,
    required this.fmtValue,
    required this.red,
    required this.green,
    this.accent = _kLinePurpleDeep,
    required this.mute,
    required this.grid,
    required this.future,
    required this.futureText,
    required this.halo,
    required this.textScale,
  });

  final List<_Pt> day;

  /// 2026-12-15 · 往前 1–6 天各一条线：[0] 昨天（紫虚线）、[1] 前天（灰紫点线）、其余细灰线。
  final List<_BackLine> back;

  /// 2026-12-22 · 今天的正常范围：垫在最底下的紫带；整体变平时标出从几点开始。
  final LhIntradayNormal? normal;
  final Color band;

  /// 点位卡里当天那一行的名字（今日，往前的日子写日期）。
  final String dayName;
  final List<LhIntradayBucket> increments;

  /// 增量柱粒度（分钟）；横轴刻度、柱宽跟着走。
  final int bucketMinutes;

  /// 点开解读的那根柱（increments 下标）：画浅紫底带、横轴紫色括线，其余柱子变淡。
  final int? selectedBucket;

  /// 时间窗口 [winStart, winEnd)（当天第几分钟）：横轴只画这一段；不是全天时纵轴按窗口里的高低放大。
  final int winStart;
  final int winEnd;

  /// 横轴刻度间隔（分钟）。
  final int tickMinutes;
  final bool isToday;
  final int? nowMinute;
  final int? staleMinutes;
  final int? selectedIndex;
  final double progress;
  /// 纵轴刻度文案：(值, 刻度间隔) → 文案；间隔小时多留小数。
  final String Function(double v, double step) fmtAxis;
  final String Function(double) fmtValue;
  final Color red;
  final Color green;
  final Color accent;
  final Color mute;
  final Color grid;
  final Color future;
  final Color futureText;
  final Color halo;
  final TextScaler textScale;

  static const double _l = 36;
  static const double _r = 8;
  static const double _t = 18;
  static const double _b = 20;
  static const double _incH = 44;
  static const double _bandGap = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final incBottom = size.height - _b;
    final incTop = incBottom - _incH;
    final base = incTop - _bandGap;
    final ws = winStart;
    final we = math.max(winStart + 1, winEnd);
    final fullDay = ws <= 0 && we >= 1440;
    // 不夹到窗口里：窗口外的点画在可视区外面，靠 clipRect 裁掉（夹住会在边上画出假竖线）。
    double x(int minute) => _l + (w - _l - _r) * (minute - ws) / (we - ws);
    double xc(int minute) => x(minute).clamp(_l, w - _r);
    final plotClip = Rect.fromLTRB(_l, 0, w - _r, base + 2);

    double lo, hi;
    if (fullDay) {
      lo = 0;
      hi = 0;
      for (final p in [...day, for (final b in back) ...b.pts]) {
        lo = math.min(lo, p.v);
        hi = math.max(hi, p.v);
      }
      if (normal?.hasBand ?? false) {
        lo = math.min(lo, normal!.low.reduce(math.min));
        hi = math.max(hi, normal!.high.reduce(math.max));
      }
    } else {
      // 小窗口：按窗口里（含窗口开头那一刻）的高低放大，不然线几乎是平的。
      final vals = <double>[
        _valueBefore(day, ws),
        for (final b in back)
          if (b.pts.isNotEmpty) _valueBefore(b.pts, ws),
      ];
      for (final p in [...day, for (final b in back) ...b.pts]) {
        if (p.minute >= ws && p.minute < we) vals.add(p.v);
      }
      lo = vals.reduce(math.min);
      hi = vals.reduce(math.max);
      final minSpan = math.max(100.0, hi.abs() * 0.01);
      if (hi - lo < minSpan) {
        hi += minSpan / 2;
        lo -= minSpan / 2;
      }
    }
    final step = _nice((hi - lo) / 3);
    final top = fullDay ? math.max(step, (hi / step).ceil() * step) : (hi / step).ceil() * step;
    final bottom = (lo / step).floor() * step;
    final range = (top - bottom) <= 0 ? step : top - bottom;
    double y(double v) => _t + (top - v) / range * (base - _t);
    // 面积的底：全天是 0 线，放大的窗口是图底。
    final zeroY = fullDay ? y(0) : base;

    // 还没到的时段：浅底 +「尚未发生」（以当前墙上时间为界，覆盖累计区与增量区）
    final nm = nowMinute;
    if (isToday && nm != null && nm < we) {
      final nx = xc(nm);
      canvas.drawRect(Rect.fromLTRB(nx, _t - 4, w - _r, incBottom), Paint()..color = future);
      final ft = _tp(textScale, '尚未发生', 11, futureText);
      final cx = (nx + w - _r) / 2;
      if (w - _r - nx > ft.width + 12) {
        ft.paint(canvas, Offset(cx - ft.width / 2, _t + (base - _t) * 0.42));
      }
    }

    // 正常范围：紫带垫在网格和所有线下面。
    final nb = normal;
    if (nb != null && nb.hasBand) {
      final n = nb.minutes.length;
      final area = Path()..moveTo(x(nb.minutes[0]), y(nb.high[0]));
      for (var i = 1; i < n; i++) {
        area.lineTo(x(nb.minutes[i]), y(nb.high[i]));
      }
      for (var i = n - 1; i >= 0; i--) {
        area.lineTo(x(nb.minutes[i]), y(nb.low[i]));
      }
      area.close();
      canvas.save();
      canvas.clipRect(plotClip);
      canvas.drawPath(area, Paint()..color = band);
      canvas.restore();
    }

    // 选中的时段：浅紫底带贯通累计区与增量区。
    final selB = selectedBucket != null && selectedBucket! >= 0 && selectedBucket! < increments.length
        ? increments[selectedBucket!]
        : null;
    if (selB != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(xc(selB.startMinute), _t - 4, xc(selB.endMinute), incBottom),
          const Radius.circular(3),
        ),
        Paint()..color = accent.withAlpha(22),
      );
    }

    // 网格 + 左侧刻度
    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var t = bottom; t <= top + step / 2; t += step) {
      final ty = y(t);
      canvas.drawLine(Offset(_l, ty), Offset(w - _r, ty), gp);
      final label = t.abs() < 1e-9 ? '0' : fmtAxis(t, step);
      final tp = _tp(textScale, label, 10, mute);
      tp.paint(canvas, Offset(_l - 6 - tp.width, ty - tp.height / 2));
    }

    // 增量区顶部分隔线 + 左侧标签
    canvas.drawLine(Offset(_l, incTop - _bandGap / 2), Offset(w - _r, incTop - _bandGap / 2), gp);
    final incLabel = _tp(textScale, '增量', 9.5, mute);
    incLabel.paint(canvas, Offset(_l - 6 - incLabel.width, incTop + (_incH - incLabel.height) / 2));

    // 横轴刻度：跟着时间窗口走；选中时段的起止刻度标紫，轴上再画一道紫色括线。
    final ticks = lhIntradayWindowTicks(ws, we, tickMinutes);
    // 窄屏上刻度挤不下就隔一个画一个（选中时段的起止刻度照画）。
    final tickGap = ticks.length > 1 ? x(ticks[1]) - x(ticks[0]) : double.infinity;
    final thin = tickGap < _tp(textScale, '00:00', 10, mute).width + 6;
    for (var ti = 0; ti < ticks.length; ti++) {
      final m = ticks[ti];
      final on = selB != null && (m == selB.startMinute || m == math.min(selB.endMinute, 1440));
      if (thin && ti.isOdd && !on && ti != ticks.length - 1) continue;
      final tp = _tp(
        textScale,
        m >= 1440 ? '24:00' : _hhmm(m),
        10,
        on ? accent : mute,
        weight: on ? FontWeight.w700 : FontWeight.w500,
      );
      final cx = x(m);
      final lx = math.min(w - tp.width, math.max(0.0, cx - tp.width / 2));
      tp.paint(canvas, Offset(lx, size.height - tp.height));
    }
    if (selB != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(xc(selB.startMinute), incBottom + 1.5, xc(selB.endMinute), incBottom + 3.5),
          const Radius.circular(1),
        ),
        Paint()..color = accent,
      );
    }

    // 阶梯线只从窗口开头那一刻画起、画到窗口后第一个点为止（窗口外靠 clip 裁掉），
    // 小窗口时不会生成几万像素长的路径。
    // 2026-12-15 · 第一个快照之前不画线：那段是没采到，不是 0（12/9 下午才开始采，原来画成 0 再一跳）。
    double? startYOf(List<_Pt> ps) {
      double? v;
      for (final p in ps) {
        if (p.minute >= ws) break;
        v = p.v;
      }
      return v == null ? null : y(v);
    }

    Path stepPath(List<_Pt> ps) {
      final path = Path();
      double? prevY = startYOf(ps);
      if (prevY != null) path.moveTo(x(ws), prevY);
      for (final p in ps) {
        if (p.minute < ws) continue;
        final px = x(p.minute);
        final py = y(p.v);
        final oy = prevY;
        if (oy == null) {
          path.moveTo(px, py);
        } else {
          path
            ..lineTo(px, oy)
            ..lineTo(px, py);
        }
        prevY = py;
        if (p.minute >= we) break;
      }
      return path;
    }

    // 往前的日子：从最早的画起，昨天最后画（压在最上面）。
    for (final b in back.reversed) {
      if (b.pts.isEmpty) continue;
      canvas.save();
      canvas.clipRect(plotClip);
      final paint = Paint()
        ..color = b.color.withAlpha(210)
        ..strokeWidth = b.width
        ..style = PaintingStyle.stroke;
      if (b.on > 0) {
        _dashed(canvas, stepPath(b.pts), paint, b.on, b.off);
      } else {
        canvas.drawPath(stepPath(b.pts), paint);
      }
      canvas.restore();
    }

    // 底部增量柱（按所选粒度）：跨断档的汇总首柱（gapCarry）不参与常规最大值定标，避免压扁正常柱。
    final limitMin = isToday ? (nm ?? (day.isEmpty ? 0 : day.last.minute)) : 1440;
    var normalMax = 0.0;
    var allMax = 0.0;
    var hasNeg = false;
    for (final b in increments) {
      if (b.startMinute >= limitMin) break;
      if (b.endMinute <= ws || b.startMinute >= we) continue;
      final d = b.delta;
      if (d == null) continue;
      if (d < 0) hasNeg = true;
      allMax = math.max(allMax, d.abs());
      if (!b.gapCarry) {
        normalMax = math.max(normalMax, d.abs());
      }
    }
    final incMax = normalMax > 0 ? normalMax : (allMax > 0 ? allMax : 1.0);
    final incZeroY = hasNeg ? incTop + _incH * 0.56 : incBottom - 3.5;
    canvas.drawLine(
      Offset(_l, incZeroY),
      Offset(w - _r, incZeroY),
      Paint()
        ..color = grid
        ..strokeWidth = 0.8,
    );
    final maxUpH = math.max(4.0, incZeroY - incTop - 2);
    final maxDownH = math.max(4.0, incBottom - incZeroY - 2);
    final dotPaint = Paint()..color = mute.withAlpha(115);
    final upPaint = Paint()..color = red.withAlpha(200);
    final downPaint = Paint()..color = green.withAlpha(200);
    final gapUpPaint = Paint()..color = red.withAlpha(95);
    final gapDownPaint = Paint()..color = green.withAlpha(95);
    // 选中某根柱时其余柱子变淡，突出选中那根。
    final dimUpPaint = Paint()..color = red.withAlpha(80);
    final dimDownPaint = Paint()..color = green.withAlpha(80);
    final revealRight = _l + (w - _l - _r) * progress.clamp(0.0, 1.0);
    for (var i = 0; i < increments.length; i++) {
      final b = increments[i];
      if (b.startMinute >= limitMin) break;
      if (b.endMinute <= ws || b.startMinute >= we) continue;
      final bx = x((b.startMinute + b.endMinute) ~/ 2);
      if (bx > revealRight + 4) break;
      final d = b.delta;
      final dim = selB != null && i != selectedBucket;
      if (d == null) {
        canvas.drawCircle(Offset(bx, incZeroY), 1.6, dotPaint);
      } else {
        // 粒度大时柱子不铺满整段（24 小时只有一根），最宽 28。
        final bw = math.min(28.0, math.max(2.0, (x(b.endMinute) - x(b.startMinute)) * 0.62));
        if (d >= 0) {
          final bh = d == 0 ? 1.5 : math.min(maxUpH, math.max(2.0, (d / incMax) * maxUpH));
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTRB(bx - bw / 2, incZeroY - bh, bx + bw / 2, incZeroY),
              topLeft: const Radius.circular(1.5),
              topRight: const Radius.circular(1.5),
            ),
            dim ? dimUpPaint : (b.gapCarry ? gapUpPaint : upPaint),
          );
        } else {
          final bh = math.min(maxDownH, math.max(2.0, (d.abs() / incMax) * maxDownH));
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTRB(bx - bw / 2, incZeroY, bx + bw / 2, incZeroY + bh),
              bottomLeft: const Radius.circular(1.5),
              bottomRight: const Radius.circular(1.5),
            ),
            dim ? dimDownPaint : (b.gapCarry ? gapDownPaint : downPaint),
          );
        }
      }
    }

    if (day.isEmpty) return;

    // 当天：渐隐面积 + 阶梯线（两点间隔 ≥30 分钟的水平段画虚线）
    final last = day.last;
    final ex = x(last.minute);
    final ey = y(last.v);
    // 最新快照在不在窗口里（往前翻窗口时不在）：不在就不画「现在」的红点、药丸、停更尾巴。
    final lastVisible = last.minute >= ws && last.minute <= we;
    final line = stepPath(day);
    final dayStartY = startYOf(day);
    double? areaStart = dayStartY == null ? null : x(ws);
    var areaEnd = x(ws);
    for (final p in day) {
      if (p.minute < ws) continue;
      areaStart ??= x(p.minute);
      areaEnd = x(p.minute);
      if (p.minute >= we) break;
    }
    final area = Path.from(line)
      ..lineTo(areaEnd, zeroY)
      ..lineTo(areaStart ?? x(ws), zeroY)
      ..close();
    final fade = ((progress - 0.15) / 0.85).clamp(0.0, 1.0);
    canvas.save();
    canvas.clipRect(plotClip);
    canvas.clipRect(Rect.fromLTRB(_l, 0, _l + (math.min(areaEnd, w - _r) - _l) * progress.clamp(0.0, 1.0) + 2, base + 2));
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [red.withAlpha((52 * fade).round()), red.withAlpha(0)],
        ).createShader(Rect.fromLTRB(0, _t, w, math.max(_t + 1, zeroY))),
    );
    final solidPaint = Paint()
      ..color = red
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final gapPaint = Paint()
      ..color = red.withAlpha(180)
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;
    var prevMin = 0;
    for (final p in day) {
      if (p.minute >= ws) break;
      prevMin = p.minute;
    }
    double? prevX = dayStartY == null ? null : x(ws);
    double? prevY = dayStartY;
    for (final p in day) {
      if (p.minute < ws) continue;
      final px = x(p.minute);
      final py = y(p.v);
      final ox = prevX;
      final oy = prevY;
      if (ox != null && oy != null) {
        if (!p.late && p.minute - prevMin >= kLhIntradayStaleMinutes) {
          _dashedLine(canvas, Offset(ox, oy), Offset(px, oy), gapPaint, 4, 3);
        } else {
          canvas.drawLine(Offset(ox, oy), Offset(px, oy), solidPaint);
        }
        // 0 点后补录：线尾那一跳画虚线，和当天真实走出来的区分开。
        if (p.late) {
          _dashedLine(canvas, Offset(px, oy), Offset(px, py), gapPaint, 3, 3);
        } else {
          canvas.drawLine(Offset(px, oy), Offset(px, py), solidPaint);
        }
      }
      prevMin = p.minute;
      prevX = px;
      prevY = py;
      if (p.minute >= we) break;
    }
    canvas.restore();

    if (progress < 0.98) return;

    // 可点快照圆点提示（点数适中时画出小圆点，提示每个时间点可点）
    final inWin = [for (final p in day) if (!p.late && p.minute >= ws && p.minute < we) p];
    if (inWin.length <= 60) {
      final snapDotPaint = Paint()..color = red.withAlpha(190);
      for (final p in inWin) {
        canvas.drawCircle(Offset(x(p.minute), y(p.v)), 2.2, snapDotPaint);
      }
    }

    final selIdx = selectedIndex != null && selectedIndex! >= 0 && selectedIndex! < day.length
        ? selectedIndex
        : null;

    // 整体从几点起变平：竖虚线 + 深色小签，贴着图底，避开上面的点位卡。
    final flat = normal?.flatSince;
    if (flat != null && isToday && selIdx == null && flat >= ws && flat < we) {
      const inkFill = Color(0xFF3A3352);
      final fx = x(flat);
      final fy = y(_valueBefore(day, flat + 1));
      _dashedLine(canvas, Offset(fx, fy), Offset(fx, base), Paint()
        ..color = mute
        ..strokeWidth = 1, 3, 3);
      canvas.drawCircle(Offset(fx, fy), 4, Paint()..color = halo);
      canvas.drawCircle(
        Offset(fx, fy),
        4,
        Paint()
          ..color = inkFill
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      final ftp = _tp(textScale, '${_hhmm(flat)} 起变平', 10.5, Colors.white, weight: FontWeight.w600);
      final fw = ftp.width + 14;
      final fh = ftp.height + 6;
      final left = fx + 6 + fw <= w - _r ? fx + 6 : fx - 6 - fw;
      final rect = Rect.fromLTWH(math.max(_l, left), base - fh - 4, fw, fh);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), Paint()..color = inkFill);
      ftp.paint(canvas, Offset(rect.left + 7, rect.top + 3));
    }

    if (lastVisible && isToday) {
      // 停更尾段：从最后快照点横拉虚线至当前时间，并标出停更时长
      final stale = staleMinutes;
      final hasStaleTail = stale != null && nm != null && nm > last.minute;
      if (hasStaleTail) {
        final nx = xc(nm);
        _dashedLine(
          canvas,
          Offset(ex, ey),
          Offset(nx, ey),
          Paint()
            ..color = red.withAlpha(190)
            ..strokeWidth = 1.8,
          4,
          3,
        );
        _dashedLine(
          canvas,
          Offset(nx, _t),
          Offset(nx, incBottom),
          Paint()
            ..color = red.withAlpha(90)
            ..strokeWidth = 1,
          3,
          3,
        );
        final stp = _tp(textScale, '已停更 ${lhDurationText(stale)}', 10, red, weight: FontWeight.w600);
        final spw = stp.width + 10;
        final sph = stp.height + 4;
        final sx = math.min(w - _r - spw, math.max(_l, (ex + nx) / 2 - spw / 2));
        final sy = ey + 8 + sph <= base ? ey + 8 : math.max(_t, ey - sph - 8);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(sx, sy, spw, sph), Radius.circular(sph / 2)),
          Paint()..color = halo,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(sx, sy, spw, sph), Radius.circular(sph / 2)),
          Paint()
            ..color = red.withAlpha(120)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        stp.paint(canvas, Offset(sx + 5, sy + 2));
      }

      // 最后快照点：竖虚线到底
      if (selIdx == null) {
        _dashedLine(canvas, Offset(ex, ey), Offset(ex, zeroY), Paint()
          ..color = red.withAlpha(150)
          ..strokeWidth = 1, 3, 3);
      }
      // 最后快照点：光晕 + 空心红点（未点选其它点时显示红药丸，避免与浮层重叠）
      canvas.drawCircle(Offset(ex, ey), 9, Paint()..color = red.withAlpha(46));
      canvas.drawCircle(Offset(ex, ey), 4.5, Paint()..color = halo);
      canvas.drawCircle(
        Offset(ex, ey),
        4.5,
        Paint()
          ..color = red
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      if (selIdx == null) {
        final at = last.at.isEmpty ? _hhmm(last.minute) : last.at;
        _focusCard(canvas, size, ex, last.minute, last.v, '现在 $at');
      }
    } else if (lastVisible) {
      // 往前某一天：末端实心点；没点选时卡片写三条线的全天数。
      canvas.drawCircle(Offset(ex, ey), 4, Paint()..color = red);
      if (selIdx == null) {
        // 补录前那次快照：卡片里单写一行「0 点后补录 +x」。
        _Pt? onTimeLast;
        for (final p in day) {
          if (!p.late) onTimeLast = p;
        }
        final lateAdd = last.late && onTimeLast != null ? last.v - onTimeLast.v : null;
        _focusCard(
          canvas,
          size,
          ex,
          last.minute,
          last.v,
          last.late || last.minute >= 22 * 60 ? '全天' : '最后快照 ${last.at.isEmpty ? _hhmm(last.minute) : last.at}',
          lateAdd: lateAdd,
        );
      }
    }

    // 点选中的时间点：贯通累计与增量区的准星虚线 + 高亮圆环 + 昨日对应紫点
    if (selIdx != null) {
      final sp = day[selIdx];
      final sx = x(sp.minute);
      final sy = y(sp.v);
      _dashedLine(
        canvas,
        Offset(sx, _t),
        Offset(sx, incBottom),
        Paint()
          ..color = red.withAlpha(155)
          ..strokeWidth = 1.2,
        3,
        3,
      );
      _focusCard(canvas, size, sx, sp.minute, sp.v, sp.at.isEmpty ? _hhmm(sp.minute) : sp.at);
      canvas.drawCircle(Offset(sx, sy), 9, Paint()..color = red.withAlpha(56));
      canvas.drawCircle(Offset(sx, sy), 4.5, Paint()..color = halo);
      canvas.drawCircle(
        Offset(sx, sy),
        4.5,
        Paint()
          ..color = red
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MinutePainter old) =>
      old.progress != progress ||
      old.day != day ||
      old.back != back ||
      old.normal != normal ||
      old.band != band ||
      old.increments != increments ||
      old.bucketMinutes != bucketMinutes ||
      old.selectedBucket != selectedBucket ||
      old.winStart != winStart ||
      old.winEnd != winEnd ||
      old.nowMinute != nowMinute ||
      old.staleMinutes != staleMinutes ||
      old.selectedIndex != selectedIndex ||
      old.red != red ||
      old.green != green;

  /// 2026-12-15 · 点位卡：同一时刻七条线的数一起写出来（今日 / 昨日 / 前天 / 更早几天），
  /// 往前的日子在准星上各画一个点。那天那个时刻之前还没有快照就写「—」，不当 0。
  /// 卡片放在准星左边（放不下放右边），贴图顶。
  void _focusCard(
    Canvas canvas,
    Size size,
    double fx,
    int minute,
    double value,
    String title, {
    double? lateAdd,
  }) {
    final w = size.width;
    // (线色, 名字, 数, 数字用的颜色)
    final rows = <(Color, String, double?, Color)>[
      (red, dayName, value, red),
      for (final b in back)
        if (b.pts.isNotEmpty) (b.color, b.name, _valueAt(b.pts, minute), b.strong ? b.color : mute),
    ];
    // 准星上往前那几天的点（先画淡的）
    for (final (c, _, v, _) in rows.skip(1).toList().reversed) {
      if (v == null) continue;
      canvas.drawCircle(Offset(fx, _yOf(size, v)), 3, Paint()..color = c);
    }
    final head = _tp(textScale, title, 10, mute, weight: FontWeight.w600);
    final names = [for (final r in rows) _tp(textScale, r.$2, 10, mute)];
    final vals = [
      for (final r in rows)
        _tp(textScale, r.$3 == null ? '—' : fmtValue(r.$3!), 10.5, r.$3 == null ? mute : r.$4, weight: FontWeight.w700),
    ];
    final late = lateAdd != null && lateAdd.abs() >= 1
        ? _tp(textScale, '含 0 点后补录 ${lateAdd >= 0 ? '+' : '−'}${fmtValue(lateAdd.abs())}', 9.5, mute)
        : null;
    var nameW = 0.0;
    var valW = 0.0;
    for (var i = 0; i < rows.length; i++) {
      nameW = math.max(nameW, names[i].width);
      valW = math.max(valW, vals[i].width);
    }
    const pad = 7.0;
    const sw = 9.0; // 色块
    const rowH = 14.0;
    var cw = pad + sw + 5 + nameW + 10 + valW + pad;
    cw = math.max(cw, head.width + pad * 2);
    if (late != null) cw = math.max(cw, late.width + pad * 2);
    final ch = pad + head.height + 3 + rows.length * rowH + (late == null ? 0 : late.height + 3) + pad - 3;
    final left = fx - 10 - cw >= _l ? fx - 10 - cw : math.min(fx + 10, w - _r - cw);
    final rect = Rect.fromLTWH(math.max(_l, left), _t - 6, cw, ch);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(7));
    canvas.drawRRect(rr, Paint()..color = halo.withAlpha(240));
    canvas.drawRRect(
      rr,
      Paint()
        ..color = grid
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    head.paint(canvas, Offset(rect.left + pad, rect.top + pad));
    var ry = rect.top + pad + head.height + 3;
    for (var i = 0; i < rows.length; i++) {
      final cy = ry + rowH / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(rect.left + pad, cy - 1.5, sw, 3), const Radius.circular(1.5)),
        Paint()..color = rows[i].$1,
      );
      names[i].paint(canvas, Offset(rect.left + pad + sw + 5, cy - names[i].height / 2));
      vals[i].paint(canvas, Offset(rect.right - pad - vals[i].width, cy - vals[i].height / 2));
      ry += rowH;
    }
    late?.paint(canvas, Offset(rect.left + pad, ry + 1));
  }

  /// 和 [paint] 里同一套纵轴（卡片画准星上的点要用）。
  double _yOf(Size size, double v) {
    final base = size.height - _b - _incH - _bandGap;
    final ws = winStart;
    final we = math.max(winStart + 1, winEnd);
    final fullDay = ws <= 0 && we >= 1440;
    double lo, hi;
    if (fullDay) {
      lo = 0;
      hi = 0;
      for (final p in [...day, for (final b in back) ...b.pts]) {
        lo = math.min(lo, p.v);
        hi = math.max(hi, p.v);
      }
      if (normal?.hasBand ?? false) {
        lo = math.min(lo, normal!.low.reduce(math.min));
        hi = math.max(hi, normal!.high.reduce(math.max));
      }
    } else {
      final vals = <double>[
        _valueBefore(day, ws),
        for (final b in back)
          if (b.pts.isNotEmpty) _valueBefore(b.pts, ws),
      ];
      for (final p in [...day, for (final b in back) ...b.pts]) {
        if (p.minute >= ws && p.minute < we) vals.add(p.v);
      }
      lo = vals.reduce(math.min);
      hi = vals.reduce(math.max);
      final minSpan = math.max(100.0, hi.abs() * 0.01);
      if (hi - lo < minSpan) {
        hi += minSpan / 2;
        lo -= minSpan / 2;
      }
    }
    final step = _nice((hi - lo) / 3);
    final top = fullDay ? math.max(step, (hi / step).ceil() * step) : (hi / step).ceil() * step;
    final bottom = (lo / step).floor() * step;
    final range = (top - bottom) <= 0 ? step : top - bottom;
    return _t + (top - v) / range * (base - _t);
  }
}

/// 近7天图的几何：画图和浮层共用，保证点和浮层对得上。
class _WeekGeom {
  _WeekGeom(this.size, this.values, {required this.avg, required this.prevSame, this.momRow = false})
      : b = momRow ? _bMom : _b {
    // 2026-12-15 · 纵轴按数据的上下限取，不再强制从 0 起：
    //   原来全是正数的卡（4 万上下）线被压成一条平线，底下一大块紫；现在起伏撑满全图，每个点都写着数。
    final a = avg, ps = prevSame;
    final pool = [...values.whereType<double>(), if (a != null) a, if (ps != null) ps];
    var lo = pool.isEmpty ? 0.0 : pool.reduce(math.min);
    var hi = pool.isEmpty ? 0.0 : pool.reduce(math.max);
    if (hi - lo < 1e-9) {
      final pad = math.max(hi.abs() * 0.1, 1.0);
      lo -= pad;
      hi += pad;
    }
    // 5 格：4 格时 2.85 万会进成 5 万一格，线又被压扁。
    step = _nice((hi - lo) / 5);
    top = (hi / step).ceil() * step;
    bottom = (lo / step).floor() * step;
    if (top - bottom < step) top = bottom + step;
    // 最高点上面要放「最高」标签：离顶太近就再抬一格。
    if ((top - hi) / (top - bottom) < 0.08) top += step;
  }

  final Size size;
  final List<double?> values;
  final double? avg;
  final double? prevSame;
  late final double step;
  late double top;
  late final double bottom;

  static const double l = 36;
  static const double r = 10;
  static const double t = 30;
  static const double _b = 24;

  /// 横轴日期下面再写一行环比时的底边。
  static const double _bMom = 38;

  /// 日期下面有没有环比那一行。
  final bool momRow;
  final double b;

  int get n => values.length;
  double get stepX => (size.width - l - r) / n;
  double get base => size.height - b;
  double x(int i) => l + stepX * (i + 0.5);
  double y(double v) => t + (top - v) / ((top - bottom) <= 0 ? 1 : top - bottom) * (base - t);

  int? indexAt(double dx) {
    if (n == 0 || dx < l - 4) return null;
    return math.min(n - 1, math.max(0, ((dx - l) / stepX).floor()));
  }
}

/// 近7天：完整日平滑折线 + 面积，今天单独一列「进行中」，日均虚线、最高 / 最低标签。
class _WeekPainter extends CustomPainter {
  _WeekPainter({
    required this.geom,
    required this.days,
    required this.todayIndex,
    required this.selectedIndex,
    required this.maxIndex,
    required this.minIndex,
    required this.tipIndex,
    required this.progress,
    required this.isRate,
    required this.monthly,
    required this.red,
    required this.green,
    required this.redSoft,
    required this.purple,
    required this.purpleDeep,
    required this.purpleLight,
    required this.selFill,
    required this.ink2,
    required this.mute,
    required this.connector,
    required this.tick,
    required this.grid,
    required this.halo,
    required this.textScale,
    this.dense = false,
    this.precise = false,
  });

  /// 2026-12-08 · 列表卡：不到 10 万的数写两位小数（4.54，不写成 4.5），和卡上大数对得上。
  final bool precise;

  /// 2026-12-08 · 列表卡近 14 天：一格只有二十来 px —— 日期只写几号（跨月 / 第一格写月/日）、
  /// 环比不留小数，数和环比放不下就跳过（浮层里都有）。大数卡不用。
  final bool dense;

  final _WeekGeom geom;
  final List<LhIntradayDay> days;
  final int todayIndex;
  final int selectedIndex;
  final int? maxIndex;
  final int? minIndex;
  final int? tipIndex;
  final double progress;
  final bool isRate;
  final bool monthly;
  final Color red;
  final Color green;
  final Color redSoft;
  final Color purple;
  final Color purpleDeep;
  final Color purpleLight;
  final Color selFill;
  final Color ink2;
  final Color mute;
  final Color connector;
  final Color tick;
  final Color grid;
  final Color halo;
  final TextScaler textScale;

  String _short(double v) {
    if (isRate) return v.toStringAsFixed(1);
    final wan = v / 10000;
    return wan.toStringAsFixed(precise && wan.abs() < 10 ? 2 : 1);
  }

  /// 刻度：小数位跟着刻度间隔走 —— 间隔 0.05 万时写 0.05 / 0.10，不再两格都写成「0.1万」。
  String _axis(double v, double step) {
    if (v.abs() < 1e-9) return '0';
    if (isRate) return '${v.toStringAsFixed(step < 1 ? 1 : 0)}%';
    final wan = v / 10000;
    final stepWan = step / 10000;
    final whole = (wan - wan.roundToDouble()).abs() < 1e-6;
    final digits = stepWan >= 1 ? (whole ? 0 : 1) : (stepWan >= 0.1 ? 1 : 2);
    return '${_lhWan(v, digits: digits)}万';
  }

  @override
  void paint(Canvas canvas, Size size) {
    final g = geom;
    final w = size.width;
    final base = g.base;
    final values = g.values;
    final sw = g.stepX;

    // 选中的那天（不是今天时）：淡紫底
    if (selectedIndex >= 0 && selectedIndex < values.length && selectedIndex != todayIndex) {
      final cx = g.x(selectedIndex);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(cx - sw / 2 + 3, _WeekGeom.t - 16, cx + sw / 2 - 3, base), const Radius.circular(10)),
        Paint()..color = selFill,
      );
    }
    // 今天那一列：浅红底 +「进行中」
    if (todayIndex >= 0) {
      final cx = g.x(todayIndex);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(cx - sw / 2 + 3, _WeekGeom.t - 16, cx + sw / 2 - 3, base), const Radius.circular(10)),
        Paint()..color = redSoft,
      );
      final tp = _tp(textScale, '进行中', 10, red, weight: FontWeight.w600);
      tp.paint(canvas, Offset(cx - tp.width / 2, _WeekGeom.t - 13));
    }

    // 网格 + 左侧刻度（离日均签太近的刻度不写，免得叠在一起）
    final avg = g.avg;
    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var v = g.bottom; v <= g.top + g.step / 2; v += g.step) {
      final ty = g.y(v);
      canvas.drawLine(Offset(_WeekGeom.l, ty), Offset(w - _WeekGeom.r, ty), gp);
      if (avg != null && (ty - g.y(avg)).abs() <= 11) continue;
      final tp = _tp(textScale, _axis(v, g.step), 10, mute);
      tp.paint(canvas, Offset(_WeekGeom.l - 6 - tp.width, ty - tp.height / 2));
    }

    // 横轴日期
    var momRight = double.negativeInfinity;
    for (var i = 0; i < days.length; i++) {
      final today = i == todayIndex;
      final d = days[i].date;
      final denseLabel = i == 0 || d.month != days[i - 1].date.month ? _md(d) : '${d.day}';
      final tp = _tp(
        textScale,
        monthly
            ? (today ? '本月' : '${d.month}月')
            : (today ? '今天' : (dense ? denseLabel : _md(d))),
        dense ? 9.5 : 10.5,
        today ? red : mute,
        weight: today ? FontWeight.w600 : FontWeight.w400,
      );
      final dateY = base + 6;
      tp.paint(canvas, Offset(g.x(i) - tp.width / 2, geom.momRow ? dateY : size.height - tp.height - 2));
      // 日期下面：这一天的环比（涨红跌绿；没有对照写「—」）
      if (geom.momRow) {
        // 今天还在累计，不比，写「累计中」；14 天太密写不下就空着（顶上已写「进行中」）。
        if (today && dense && !days[i].hasMom) continue;
        final up = days[i].momUp;
        final mp = _tp(
          textScale,
          days[i].momText(pp: isRate, digits: dense ? 0 : null) ?? (today ? '累计中' : '—'),
          dense ? 8.5 : 9.5,
          up == null ? mute : (up ? red : green),
          weight: FontWeight.w600,
        );
        final left = g.x(i) - mp.width / 2;
        // 密的时候挨着上一个就跳过这格（今天那格总写）。
        if (!dense || today || left >= momRight + 2) {
          mp.paint(canvas, Offset(left, dateY + tp.height + 1));
          momRight = left + mp.width;
        }
      }
    }

    // 日均虚线 + 纵轴上的紫签
    if (avg != null) {
      final ay = g.y(avg);
      final endX = todayIndex >= 0 ? g.x(todayIndex) - sw / 2 : w - _WeekGeom.r;
      _dashedLine(canvas, Offset(_WeekGeom.l, ay), Offset(endX, ay), Paint()
        ..color = purple.withAlpha(140)
        ..strokeWidth = 1, 5, 4);
      final tp = _tp(textScale, '均${_short(avg)}', 9, Colors.white, weight: FontWeight.w600);
      final tw = math.max(_WeekGeom.l - 2, tp.width + 8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, ay - 8, tw, 16), const Radius.circular(8)),
        Paint()..color = purple,
      );
      tp.paint(canvas, Offset((tw - tp.width) / 2, ay - tp.height / 2));
    }

    // 选中浮层的竖线
    final tip = tipIndex;
    if (tip != null && tip < values.length) {
      canvas.drawLine(
        Offset(g.x(tip), _WeekGeom.t - 16),
        Offset(g.x(tip), base),
        Paint()
          ..color = purple.withAlpha(64)
          ..strokeWidth = 1,
      );
    }

    // 完整日：按连续段画平滑线 + 面积
    final runs = <List<int>>[];
    var cur = <int>[];
    for (var i = 0; i < values.length; i++) {
      if (i == todayIndex || values[i] == null) {
        if (cur.isNotEmpty) runs.add(cur);
        cur = <int>[];
        continue;
      }
      cur.add(i);
    }
    if (cur.isNotEmpty) runs.add(cur);
    // 2026-12-15 · 不再画线下面的紫色面积（全是正数时一大块紫，太重），只留线和点。
    for (final run in runs) {
      final pts = [for (final i in run) Offset(g.x(i), g.y(values[i]!))];
      if (pts.length >= 2) {
        final line = _smooth(pts);
        canvas.drawPath(
          _partial(line, progress),
          Paint()
            ..shader = LinearGradient(colors: [purpleLight, purpleDeep])
                .createShader(Rect.fromLTRB(pts.first.dx, 0, pts.last.dx + 1, 1))
            ..strokeWidth = 2.6
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }

    final labelAlpha = ((progress - 0.35) / 0.65).clamp(0.0, 1.0);
    int a(int max) => (max * labelAlpha).round();

    // 接到今天：灰色细虚线（不和完整日连成一条往下掉的线）
    final tv = todayIndex >= 0 ? values[todayIndex] : null;
    if (tv != null && todayIndex > 0 && values[todayIndex - 1] != null) {
      _dashedLine(
        canvas,
        Offset(g.x(todayIndex - 1), g.y(values[todayIndex - 1]!)),
        Offset(g.x(todayIndex), g.y(tv)),
        Paint()
          ..color = connector.withAlpha(a(255))
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
        2,
        4,
      );
    }

    // 完整日的点 + 数（密的时候数和已写的数撞了就只画点）
    final placed = <Rect>[];
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null || i == todayIndex) continue;
      final c = Offset(g.x(i), g.y(v));
      final isMax = i == maxIndex;
      final isMin = i == minIndex && !isMax;
      if (isMax) {
        canvas.drawCircle(c, 5, Paint()..color = purpleDeep.withAlpha(a(255)));
        final tp = _tp(textScale, '最高 ${_short(v)}', 10.5, Colors.white.withAlpha(a(255)), weight: FontWeight.w600);
        final pw = tp.width + 14;
        // 左边纵轴那条是「均」签和刻度：最高签不往左越过纵轴，免得两个签贴在一起。
        final px = math.min(w - pw, math.max(_WeekGeom.l + 2, c.dx - pw / 2));
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(px, c.dy - 27, pw, 18), const Radius.circular(9)),
          Paint()..color = purpleDeep.withAlpha(a(255)),
        );
        tp.paint(canvas, Offset(px + 7, c.dy - 27 + (18 - tp.height) / 2));
        placed.add(Rect.fromLTWH(px, c.dy - 27, pw, 18));
      } else {
        canvas.drawCircle(c, 3.6, Paint()..color = halo.withAlpha(a(255)));
        canvas.drawCircle(
          c,
          3.6,
          Paint()
            ..color = purple.withAlpha(a(255))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        final tp = _tp(textScale, _short(v), dense ? 9 : 10, (isMin ? mute : ink2).withAlpha(a(255)));
        final at = Offset(c.dx - tp.width / 2, lhWeekValueLabelTop(
          pointY: c.dy, labelHeight: tp.height, plotBottom: base, isMin: isMin,
        ));
        final rect = Rect.fromLTWH(at.dx - 1, at.dy, tp.width + 2, tp.height);
        if (!dense || !placed.any((p) => p.overlaps(rect))) {
          tp.paint(canvas, at);
          placed.add(rect);
        }
      }
    }

    // 今天：昨日同时短刻度 + 空心红点 + 数
    if (tv != null) {
      final cx = g.x(todayIndex);
      final ps = g.prevSame;
      if (ps != null) {
        final py = g.y(ps);
        _dashedLine(canvas, Offset(cx - sw / 2 + 7, py), Offset(cx + sw / 2 - 7, py), Paint()
          ..color = tick.withAlpha(a(255))
          ..strokeWidth = 1.6, 3, 2);
        final tp = _tp(textScale, '昨 ${_short(ps)}', 9, mute.withAlpha(a(255)));
        tp.paint(canvas, Offset(cx - tp.width / 2, py + 4));
      }
      final c = Offset(cx, g.y(tv));
      canvas.drawCircle(c, 9, Paint()..color = red.withAlpha(a(46)));
      canvas.drawCircle(c, 4.5, Paint()..color = halo.withAlpha(a(255)));
      canvas.drawCircle(
        c,
        4.5,
        Paint()
          ..color = red.withAlpha(a(255))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      final tp = _tp(textScale, _short(tv), 11.5, red.withAlpha(a(255)), weight: FontWeight.w700);
      tp.paint(canvas, Offset(cx - tp.width / 2, c.dy - 10 - tp.height));
    }
  }

  @override
  bool shouldRepaint(covariant _WeekPainter old) =>
      old.progress != progress ||
      old.tipIndex != tipIndex ||
      old.selectedIndex != selectedIndex ||
      old.monthly != monthly ||
      old.geom.values != geom.values ||
      old.geom.size != geom.size ||
      old.geom.momRow != geom.momRow ||
      old.dense != dense ||
      old.precise != precise ||
      old.red != red;
}

// ════════════════════════════════════════════════════════════════════════
// 2026-12-08 · 产品列表卡里的近7天
//
//   默认：一条紧凑数字条 [LighthouseWeekStrip]（7 格，每格「日期 / 当天数 / 环比」，约 50px）；
//   点利润格（或数字条）才换成大图 [LighthouseWeekTrendChart]，整页同一时间只开一张。
//   说明文字写在列表顶部一次，卡片里不重复。
//   环比 = vs 上月同日；上月同日不足 [kLhWeekMomMinBase] 元不算（写「—」），免得小基数乱跳。
//
//   大图和上面大数卡的近7天是同一张图（共用 _WeekGeom / _WeekPainter）：
//     · 每个点写当天的数，最高点紫签，前 6 日日均虚线；
//     · 日期下面一行环比（vs 上月同日，涨红跌绿，没有对照写「—」）；
//     · 今天单独一列「进行中」（空心红点，不和完整日连成往下掉的线）。
//   卡片里不要日期条 / 统计三格 / 分时；点一天出浮层：
//     当天的数 + 较日均、较前一天（今天写「已达前一天 x%」）、环比上月同日。
//   数据由页面组好（native_lighthouse_page 的 _ledgerWeekDays），这里纯展示。
// ════════════════════════════════════════════════════════════════════════
class LighthouseWeekTrendChart extends StatefulWidget {
  const LighthouseWeekTrendChart({
    super.key,
    required this.days,
    this.isRate = false,
    this.monthly = false,
    this.minuteToday,
    this.minutePrev = const [],
    this.minuteIsToday = true,
    this.initialMinute = false,
    this.title,
    this.subtitle,
    this.animationKey,
    this.onCollapse,
    this.longDays,
    this.initialTipIndex,
    this.reveal = false,
    this.checkupPanel,
    this.checkupBadge,
    this.initialCheckup = false,
  });

  /// 2026-12-17 · 并入同一条「分时 | 7天 | 14天 | 🩺 体检」切换的体检内容与角标。
  final Widget? checkupPanel;
  final Widget? checkupBadge;
  final bool initialCheckup;

  /// 打开时直接弹浮层的那一天（点数字条某一格进来时）；null = 不弹。
  final int? initialTipIndex;

  /// 刚被点开：挂上后滚到整张图露出来。只在点开那一下为 true ——
  /// 账本滚出屏幕被回收、再滚回来重新挂上时不能再拽一次滚动位置。
  final bool reveal;

  /// 小标题右边「收起 ⌃」；null 不画（需要有 [title]）。
  final VoidCallback? onCollapse;

  /// 2026-12-08 · 近 14 天（旧 → 新）。给了就在小标题旁画「7天 | 14天」切换；14 天按密排画。
  final List<LhIntradayDay>? longDays;

  /// 2026-12-15 · 月 · 近 7 个月：标题「近7个月」、浮层比上月 / 月均，不再写「环比 上月同日」。
  final bool monthly;

  /// 2026-12-15 · 列表卡的分时（当天 / 前一天的 (分钟, 元)）。有当天的点就在标题旁画「分时 | 近7天」。
  final List<(int, double)>? minuteToday;
  final List<(int, double)> minutePrev;
  final bool minuteIsToday;

  /// 打开时先看分时（从卡上的分时小图点进来）。
  final bool initialMinute;

  /// 近 7 天（旧 → 新）；[LhIntradayDay.offset] = 0 的那天按「进行中」画。
  final List<LhIntradayDay> days;
  final bool isRate;

  /// 「每日利润」；小标题写成「近7天 · 每日利润」（天数跟着切换）。null 不画小标题。
  final String? title;

  /// 小标题下面一行灰字。
  final String? subtitle;

  /// 换了这个 key 才重播入场动画（列表滚动重建不重播）。
  final Object? animationKey;

  @override
  State<LighthouseWeekTrendChart> createState() => _LighthouseWeekTrendChartState();
}

class _LighthouseWeekTrendChartState extends State<LighthouseWeekTrendChart> {
  int? _tipIndex;

  /// 正在看 14 天。2026-12-15 · 有 14 天就默认看 14 天。
  bool _long = false;

  /// 正在看分时（列表卡点分时小图进来时为 true）。
  bool _minute = false;

  /// 正在看 AI 体检（并入「分时 | 7天 | 14天 | 🩺 体检」同一条切换）。
  bool _checkup = false;

  bool get _hasMinute => (widget.minuteToday ?? const []).isNotEmpty;
  bool get _hasCheckup => widget.checkupPanel != null;

  @override
  void initState() {
    super.initState();
    _minute = widget.initialMinute && _hasMinute;
    _checkup = widget.initialCheckup && _hasCheckup && !_minute && widget.initialTipIndex == null;
    final long = widget.longDays;
    _long = long != null && long.length > widget.days.length;
    // 点数字条某一格进来：数字条是 7 天，图默认 14 天，下标往后挪。
    final shown = _long ? long! : widget.days;
    final i0 = widget.initialTipIndex;
    final i = i0 == null ? null : i0 + (shown.length - widget.days.length);
    if (i != null && i >= 0 && i < shown.length && shown[i].value != null) {
      _tipIndex = i;
    }
    // 打开时保证整张图露出来：上面那张卡收起会把这张顶走，图也可能伸到屏幕下面。
    if (!widget.reveal) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      if (!mounted) return;
      await Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  Color _c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
      DunesColors.resolve(context, x, role: role);

  String _withUnit(double v) => widget.isRate ? '${v.toStringAsFixed(1)}%' : '${_lhWan(v)}万';
  String _diff(double d) => widget.isRate ? '${d.abs().toStringAsFixed(1)}pt' : '${_lhWan(d.abs())}万';

  @override
  void didUpdateWidget(covariant LighthouseWeekTrendChart old) {
    super.didUpdateWidget(old);
    if (widget.longDays == null) _long = false;
    if (!_hasMinute) _minute = false;
    final shown = _long ? widget.longDays! : widget.days;
    final tip = _tipIndex;
    if (tip != null && (tip >= shown.length || shown[tip].value == null)) {
      _tipIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final long = widget.longDays;
    final days = _long && long != null ? long : widget.days;
    if (days.isEmpty) return const SizedBox.shrink();
    final dense = days.length > 7;
    final red = _c(_kIntradayRed);
    final ink = _c(LhColors.ink);
    final mute = _c(LhColors.mute2);
    final purple = _c(_kLinePurple);

    final todayI = days.lastIndexWhere((d) => d.isToday);
    final values = [for (final d in days) d.value];
    // 今天不计入日均 / 最高 / 最低（同大数卡）。
    final done = [
      for (var i = 0; i < days.length; i++)
        if (i != todayI && values[i] != null) i,
    ];
    final avg = done.isEmpty ? null : done.fold<double>(0, (a, i) => a + values[i]!) / done.length;
    int? maxI, minI;
    for (final i in done) {
      if (maxI == null || values[i]! > values[maxI]!) maxI = i;
      if (minI == null || values[i]! < values[minI]!) minI = i;
    }

    final momRow = days.any((d) => d.hasMom);
    final chartH = momRow ? 210.0 : 196.0;
    final chart = SizedBox(
      height: chartH,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = Size(box.maxWidth, chartH);
          final g = _WeekGeom(size, values, avg: avg, prevSame: null, momRow: momRow);
          final tip = _tipIndex;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (e) {
              final i = g.indexAt(e.localPosition.dx);
              setState(() {
                _tipIndex = (i == null || values[i] == null || _tipIndex == i) ? null : i;
              });
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('card-week|${widget.animationKey}|${days.length}'),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => CustomPaint(
                      painter: _WeekPainter(
                        geom: g,
                        days: days,
                        todayIndex: todayI,
                        selectedIndex: -1,
                        maxIndex: maxI,
                        minIndex: minI,
                        tipIndex: tip,
                        progress: t,
                        isRate: widget.isRate,
                        monthly: widget.monthly,
                        red: red,
                        green: _c(LhColors.pos),
                        redSoft: _c(const Color(0xFFFDF1EF), role: DunesColorRole.surface),
                        purple: purple,
                        purpleDeep: _c(_kLinePurpleDeep),
                        purpleLight: _c(_kLinePurpleLight),
                        selFill: _c(const Color(0xFFF5F2FC), role: DunesColorRole.surface),
                        ink2: _c(LhColors.ink2),
                        mute: _c(const Color(0xFF9A95AA)),
                        connector: _c(const Color(0xFFC9C4D6)),
                        tick: _c(const Color(0xFFA9A3BA)),
                        grid: _c(const Color(0xFFF0EDF6), role: DunesColorRole.border),
                        halo: _c(Colors.white, role: DunesColorRole.surface),
                        textScale: MediaQuery.textScalerOf(context),
                        dense: dense,
                        precise: true,
                      ),
                    ),
                  ),
                ),
                if (tip != null && tip < days.length && values[tip] != null)
                  _tip(g, days, values, tip, avg),
              ],
            ),
          );
        },
      ),
    );

    final checkup = _checkup && _hasCheckup;
    final minute = !checkup && _minute && _hasMinute;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.title != null) ...[
          Row(
            children: [
              if (!checkup) ...[
                Icon(Icons.bar_chart_rounded, size: 14, color: purple),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  checkup
                      ? '🩺 AI 体检'
                      : minute
                          ? '${widget.minuteIsToday ? '今日' : _md(days.last.date)}分时 · 累计利润'
                          : '近${days.length}${widget.monthly ? '个月' : '天'} · ${widget.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LhTypography.sans(context: context, size: 12, weight: FontWeight.w700, color: ink),
                ),
              ),
              // 2026-12-17 · 「分时 | 7天 | 14天 | 🩺 体检」合成一条，不再多占一行。
              if (_hasMinute || (long != null && long.isNotEmpty) || _hasCheckup) ...[
                const SizedBox(width: 6),
                _modeToggle(purple, mute, hasLong: long != null && long.isNotEmpty),
              ],
              const Spacer(),
              if (widget.onCollapse != null)
                Semantics(
                  button: true,
                  label: checkup ? '收起 AI 体检' : (widget.monthly ? '收起近7个月' : '收起近7天'),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() => _tipIndex = null);
                      widget.onCollapse!();
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10, top: 4, bottom: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('收起', style: LhTypography.sans(context: context, size: 11, weight: FontWeight.w600, color: purple)),
                          Icon(Icons.keyboard_arrow_up_rounded, size: 15, color: purple),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (!checkup && widget.subtitle != null) ...[
            const SizedBox(height: 2),
            Text(widget.subtitle!, style: LhTypography.sans(context: context, size: 10.5, color: mute)),
          ],
          const SizedBox(height: 6),
        ],
        if (checkup)
          widget.checkupPanel!
        else if (minute)
          LighthouseChartSemantics(label: '分时累计利润图', child: _minuteChart())
        else
          LighthouseChartSemantics(label: '近${days.length}${widget.monthly ? '个月' : '天'}趋势图', child: chart),
      ],
    );
  }

  /// 「分时 | 7天 | 14天 | 🩺 体检」一条切换。
  Widget _modeToggle(Color purple, Color mute, {required bool hasLong}) {
    final checkup = _checkup && _hasCheckup;
    final minute = !checkup && _minute && _hasMinute;
    Widget seg(String text, bool on, VoidCallback pick, {Widget? trailing}) => Semantics(
      button: true,
      selected: on,
      label: '看$text',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: on
            ? null
            : () => setState(() {
                pick();
                _tipIndex = null;
              }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: on ? _c(Colors.white, role: DunesColorRole.surface) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                style: LhTypography.sans(
                  context: context,
                  size: 10.5,
                  weight: on ? FontWeight.w700 : FontWeight.w500,
                  color: on ? purple : mute,
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 4), trailing],
            ],
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: _c(const Color(0xFFF1EDF8), role: DunesColorRole.surface),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_hasMinute)
            seg('分时', minute, () {
              _minute = true;
              _checkup = false;
            }),
          if (hasLong) ...[
            seg('7天', !checkup && !minute && !_long, () {
              _minute = false;
              _long = false;
              _checkup = false;
            }),
            seg('14天', !checkup && !minute && _long, () {
              _minute = false;
              _long = true;
              _checkup = false;
            }),
          ] else
            seg(widget.monthly ? '近7个月' : '近7天', !checkup && !minute, () {
              _minute = false;
              _checkup = false;
            }),
          if (_hasCheckup)
            seg('🩺 体检', checkup, () {
              _checkup = true;
              _minute = false;
            }, trailing: widget.checkupBadge),
        ],
      ),
    );
  }

  /// 列表卡的分时大图：全天 24 小时，同大数卡那张（当天红线 + 前一天紫虚线 + 每小时增量柱），
  /// 只看不点：点位卡停在最新一个点上。横轴是数据同步时间。
  Widget _minuteChart() {
    final day = [for (final p in widget.minuteToday ?? const <(int, double)>[]) _Pt(p.$1, p.$2, _hhmm(p.$1))];
    final prev = [for (final p in widget.minutePrev) _Pt(p.$1, p.$2, _hhmm(p.$1))];
    const h = 236.0;
    final isToday = widget.minuteIsToday;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: h,
          child: LayoutBuilder(
            builder: (context, box) => CustomPaint(
              size: Size(box.maxWidth, h),
              painter: _MinutePainter(
                day: day,
                back: [
                  if (prev.isNotEmpty)
                    _BackLine(
                      prev,
                      isToday ? '昨日' : '前一日',
                      _c(_kPrevDash),
                      on: 4,
                      off: 4,
                      width: 1.5,
                      strong: true,
                    ),
                ],
                dayName: isToday ? '今日' : '当日',
                increments: _halfHourIncrementsFromPts(day, bucketMinutes: 60),
                bucketMinutes: 60,
                winStart: 0,
                winEnd: 1440,
                tickMinutes: 240,
                isToday: isToday,
                nowMinute: isToday && day.isNotEmpty ? day.last.minute : null,
                staleMinutes: null,
                selectedIndex: null,
                progress: 1,
                fmtAxis: (v, step) {
                  final stepWan = step / 10000;
                  final digits = stepWan < 0.1 - 1e-9
                      ? 2
                      : ((stepWan - stepWan.roundToDouble()).abs() > 1e-6 ? 1 : 0);
                  return '${_lhWan(v, digits: digits)}万';
                },
                fmtValue: _withUnit,
                red: _c(_kIntradayRed),
                green: _c(LhColors.pos),
                accent: _c(_kLinePurpleDeep),
                mute: _c(const Color(0xFF9A95AA)),
                grid: _c(const Color(0xFFF0EDF6), role: DunesColorRole.border),
                future: _c(const Color(0xFFFAF9FD), role: DunesColorRole.surface),
                futureText: _c(const Color(0xFFB8B3C6)),
                halo: _c(Colors.white, role: DunesColorRole.surface),
                textScale: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '按数据同步时间 · 半小时一个点 · 柱 = 每小时增量',
          style: LhTypography.sans(context: context, size: 10.5, color: _c(LhColors.mute2)),
        ),
      ],
    );
  }

  Widget _tip(_WeekGeom g, List<LhIntradayDay> days, List<double?> values, int i, double? avg) {
    final day = days[i];
    final v = values[i]!;
    final red = _c(_kIntradayRed);
    final green = _c(LhColors.pos);
    final ink = _c(LhColors.ink);
    final ink2 = _c(LhColors.ink2);
    TextStyle s(double size, Color c, {FontWeight w = FontWeight.w500}) =>
        LhTypography.sans(context: context, size: size, weight: w, color: c);
    Color tone(double x) => x >= 0 ? red : green;

    final lines = <Widget>[
      Text(
        widget.monthly
            ? (day.isToday ? '本月 · 进行中' : '${day.date.year}年${day.date.month}月')
            : (day.isToday ? '今天 · 周${_weekday(day.date)} · 进行中' : '${_md(day.date)} 周${_weekday(day.date)}'),
        style: s(11, ink2),
      ),
    ];
    final prevWord = widget.monthly ? '上月' : '前一天';
    final extra = <InlineSpan>[];
    if (!day.isToday && avg != null) {
      final diff = v - avg;
      extra.add(TextSpan(
        text: '  较${widget.monthly ? '月均' : '日均'} ${_signed(_diff(diff), diff)}',
        style: s(11, tone(diff), w: FontWeight.w600),
      ));
    }
    lines.add(
      Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: _withUnit(v),
              style: LhTypography.number(context: context, size: 14, color: ink).copyWith(fontWeight: FontWeight.w700),
            ),
            ...extra,
          ],
        ),
      ),
    );

    // 较前一天：完整日比前一天；今天还在累计，写「已达前一天 x%」，不拿半天比整天。
    final prev = i > 0 ? values[i - 1] : null;
    if (prev != null && (widget.isRate ? prev.abs() > 1e-9 : prev.abs() >= kLhWeekMomMinBase)) {
      if (day.isToday) {
        if (!widget.isRate) {
          lines.add(Text.rich(TextSpan(children: [
            TextSpan(text: '已达$prevWord ', style: s(11, ink2)),
            TextSpan(text: '${(v / prev * 100).toStringAsFixed(0)}%', style: s(11, red, w: FontWeight.w600)),
          ])));
        }
      } else {
        final d = widget.isRate ? v - prev : (v - prev) / prev.abs() * 100;
        lines.add(Text.rich(TextSpan(children: [
          TextSpan(text: '较$prevWord ', style: s(11, ink2)),
          TextSpan(text: lhMomText(d, pp: widget.isRate, digits: 1), style: s(11, tone(d), w: FontWeight.w600)),
        ])));
      }
    }

    // 月：环比就是比上月，上面「较上月」已经写了，不重复。
    final momUp = day.momUp;
    if (!widget.monthly) {
      lines.add(Text.rich(TextSpan(children: [
        TextSpan(text: '环比 上月同日 ', style: s(11, ink2)),
        TextSpan(
          text: day.momText(pp: widget.isRate, digits: 1) ?? (day.isToday ? '还在累计，不比' : '暂无'),
          style: s(11, momUp == null ? ink2 : (momUp ? red : green), w: FontWeight.w600),
        ),
      ])));
    }

    final anchorX = math.min(math.max(g.x(i), 72.0), math.max(72.0, g.size.width - 72));
    // 浮层最多四行字，约 100 高；上面放不下（会盖住小标题和 7/14 切换）就放点下面。
    const tipH = 104.0;
    final pointY = g.y(v);
    final above = pointY - 14 - tipH >= 0;
    return Positioned(
      left: anchorX,
      top: above ? pointY - 14 : pointY + 16,
      child: FractionalTranslation(
        translation: Offset(-0.5, above ? -1 : 0),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _tipIndex = null),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _c(Colors.white, role: DunesColorRole.surface),
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [BoxShadow(color: Color(0x2E28185A), blurRadius: 24, offset: Offset(0, 8))],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: lines,
            ),
          ),
        ),
      ),
    );
  }
}


/// 列表卡带近7天（数字条 + 点利润开大图）的一级维度（日 · 一级列表）。
const Set<String> lighthouseLedgerWeekTabs = {'product', 'supply', 'channel'};

/// 产品卡近7天：对照（上月同日 / 前一天）不足这么多元就不算环比，写「—」。
const double kLhWeekMomMinBase = 1000;

/// 数字条里的数（万）：不到 10 万两位小数（4.54，和卡上大数一致）、10～100 万一位、再大取整。
String _lhStripWan(double yuan) {
  final wan = yuan.abs() / 10000;
  final digits = wan >= 100 ? 0 : (wan >= 10 ? 1 : 2);
  final s = (yuan < 0 ? '-' : '') + wan.toStringAsFixed(digits);
  return RegExp(r'^-0(\.0+)?$').hasMatch(s) ? s.substring(1) : s;
}

/// 2026-12-08 · 产品卡默认的近7天数字条：7 格「日期 / 当天数（万）/ 环比」，
/// 样子同大数卡底下「选择日期查看分时」那一排；今天那格浅红底、红字。
/// 点某一格 = [onTapDay]（页面拿来展开大图并直接弹那一天的浮层）。
/// 2026-12-15 · [monthly]：月 · 近 7 个月（格子写「10月 / 本月」，[LhIntradayDay.offset] 按月算）。
class LighthouseWeekStrip extends StatelessWidget {
  const LighthouseWeekStrip({
    super.key,
    required this.days,
    this.isRate = false,
    this.monthly = false,
    this.onTapDay,
  });

  final List<LhIntradayDay> days;
  final bool isRate;
  final bool monthly;
  final ValueChanged<int>? onTapDay;

  @override
  Widget build(BuildContext context) {
    Color c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
        DunesColors.resolve(context, x, role: role);
    final ink = c(LhColors.ink);
    final mute = c(const Color(0xFF9A95AA));
    final red = c(_kIntradayRed);
    final green = c(LhColors.pos);
    final row = Row(
      children: [
        for (var i = 0; i < days.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Builder(
              builder: (context) {
                final day = days[i];
                final v = day.value;
                final up = day.momUp;
                final label = monthly
                    ? (day.isToday ? '本月' : '${day.date.month}月')
                    : (day.isToday ? '今天' : _md(day.date));
                final cell = Container(
                  padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                  decoration: BoxDecoration(
                    color: c(
                      day.isToday ? const Color(0xFFFDF1EF) : const Color(0xFFF8F7FA),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: LhTypography.sans(
                          context: context,
                          size: 10,
                          color: day.isToday ? red : mute,
                          weight: day.isToday ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          v == null ? '—' : (isRate ? v.toStringAsFixed(1) : _lhStripWan(v)),
                          maxLines: 1,
                          style: LhTypography.number(
                            context: context,
                            size: 13,
                            color: v == null ? mute : (day.isToday ? red : ink),
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          day.momText(pp: isRate) ?? (day.isToday ? '累计中' : '—'),
                          maxLines: 1,
                          style: LhTypography.sans(
                            context: context,
                            size: 9.5,
                            weight: FontWeight.w600,
                            color: up == null ? mute : (up ? red : green),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
                final tap = onTapDay;
                if (tap == null) return cell;
                return Semantics(
                  button: true,
                  label: '$label 利润，点开看走势',
                  child: LhPressScale(
                    scale: 0.94,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => tap(i),
                      child: cell,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
    return row;
  }
}

/// 2026-12-15 · 列表卡（产品 / 供给）「详情」那格左边的分时小图：当天利润累计（红实线）
/// 和前一天（紫虚线），上面一行「今日分时 · 15:30」和「比昨日同时 ▲12%」。
/// 点它 = [onTap]（页面拿来展开近7天大图）。点是 (第几分钟, 元)，按时间排。
class LighthouseMiniIntraday extends StatelessWidget {
  const LighthouseMiniIntraday({
    super.key,
    required this.today,
    required this.prev,
    required this.isToday,
    this.dayLabel = '',
    this.onTap,
  });

  final List<(int, double)> today;
  final List<(int, double)> prev;

  /// 看的是今天（写「今日分时 · 几点」「比昨日同时」）；往前某天写「12/12 分时」「比前一日同时」。
  final bool isToday;
  final String dayLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (today.isEmpty) return const SizedBox.shrink();
    Color c(Color x) => DunesColors.resolve(context, x);
    final red = c(_kIntradayRed);
    final green = c(LhColors.pos);
    final mute = c(const Color(0xFF8A80AE));
    final last = today.last;
    double? prevSame;
    for (final p in prev) {
      if (p.$1 > last.$1) break;
      prevSame = p.$2;
    }
    String? cmp;
    Color cmpColor = mute;
    final ps = prevSame;
    if (ps != null && ps.abs() >= 1) {
      final pct = (last.$2 - ps) / ps.abs() * 100;
      cmp = '${isToday ? '比昨日同时' : '比前一日同时'} ${lhMomText(pct)}';
      cmpColor = pct >= 0 ? red : green;
    }
    final title = isToday ? '今日分时 · ${_hhmm(last.$1)}' : '$dayLabel 分时';
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LhTypography.sans(context: context, size: 10.5, color: mute),
              ),
            ),
            if (cmp != null) ...[
              const SizedBox(width: 4),
              Text(
                cmp,
                maxLines: 1,
                style: LhTypography.sans(context: context, size: 10.5, weight: FontWeight.w600, color: cmpColor),
              ),
            ],
          ],
        ),
        const SizedBox(height: 3),
        SizedBox(
          height: 24,
          child: CustomPaint(
            painter: _MiniIntradayPainter(
              today: today,
              prev: prev,
              red: red,
              prevColor: c(_kPrevDash),
            ),
          ),
        ),
      ],
    );
    final tap = onTap;
    if (tap == null) return body;
    return Semantics(
      button: true,
      label: '$title，点开看走势',
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap, child: body),
    );
  }
}

class _MiniIntradayPainter extends CustomPainter {
  _MiniIntradayPainter({
    required this.today,
    required this.prev,
    required this.red,
    required this.prevColor,
  });

  final List<(int, double)> today;
  final List<(int, double)> prev;
  final Color red;
  final Color prevColor;

  @override
  void paint(Canvas canvas, Size size) {
    var lo = 0.0;
    var hi = 0.0;
    for (final p in [...today, ...prev]) {
      lo = math.min(lo, p.$2);
      hi = math.max(hi, p.$2);
    }
    if (hi - lo < 1) hi = lo + 1;
    double x(int m) => size.width * m.clamp(0, 1440) / 1440;
    double y(double v) => 1.5 + (hi - v) / (hi - lo) * (size.height - 3);
    // 阶梯线，从第一个点起画（之前没快照，不当 0）。
    Path step(List<(int, double)> ps) {
      final path = Path();
      for (var i = 0; i < ps.length; i++) {
        final px = x(ps[i].$1);
        final py = y(ps[i].$2);
        if (i == 0) {
          path.moveTo(px, py);
        } else {
          path
            ..lineTo(px, y(ps[i - 1].$2))
            ..lineTo(px, py);
        }
      }
      return path;
    }

    if (prev.isNotEmpty) {
      _dashed(
        canvas,
        step(prev),
        Paint()
          ..color = prevColor.withAlpha(200)
          ..strokeWidth = 1.1
          ..style = PaintingStyle.stroke,
        3,
        2,
      );
    }
    canvas.drawPath(
      step(today),
      Paint()
        ..color = red
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    final last = today.last;
    canvas.drawCircle(Offset(x(last.$1), y(last.$2)), 2, Paint()..color = red);
  }

  @override
  bool shouldRepaint(covariant _MiniIntradayPainter old) =>
      old.today != today || old.prev != prev || old.red != red || old.prevColor != prevColor;
}
