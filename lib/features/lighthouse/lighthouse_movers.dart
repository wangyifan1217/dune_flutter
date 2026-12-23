import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import 'lighthouse_intraday_hero.dart' show LhIntradayData, LhIntradayPoint;
import 'lighthouse_profit_split.dart' show lhProfitSplitNameTag;
import 'lighthouse_theme.dart';

// ═════════════════════════════════════════════════════════════════════════════
// 灯塔 · 今日异动（2026-11-25；2026-12-22 按「今日异动改版」原型重做）
//
//   「今日盈利」大数右边一张小卡，只说最要紧的一条：今日异动 ③ / [断流] 中石油特惠… / −2.20 万。
//   点开从小卡画圆盖满主 Hero，一列往下排：
//     · 整体：差多少 + 正常范围条；
//     · 每个异动一行：[断流 / ↑ 偏高 / ↓ 偏低 / 转亏] 名称 …… ±金额，下面一根条看今天落在正常范围哪边；
//       点开看原因、是哪几个项目，「看产品」「不算异动」。
//   项目自己偏得多、但所在产品正常的，也排在同一列里。
//
//   数全在后端算（lighthouse-go · intraday_movers.go / intraday_range.go）：
//   每个产品跟自己近 4 周同一时刻的正常范围比，出了范围且连续两次快照都这样才报；
//   近 2 小时没进数算断流；10 点前不判断。
//   颜色按涨跌：多 = 红，少 = 绿。金额单位：元，显示成万。
//
//   模拟：基准不到 2 个完整日时后端标 simulated（照算，基准只有昨天）；后端还没有基准 /
//   取不到时前端按同样规则用「昨日同一时刻」自己估一份（[lhSimulateMovers]）。
//   两种都在面板上写明「今天为模拟，x/x 起正式」。
//   连分时快照都没有（比如本地没配 Postgres）：按时间进度粗估（昨日全天 × 今天已过时间比例），
//   面板上写明是粗估、要等分时快照记满 2 天才正式（simBasis = time）。
//   示例（simBasis = demo，[lhDemoMovers]）：正式数据出来之前，页面上放一份示例看效果——
//   整体按今天真实利润推，产品 / 项目是示例数；小卡、面板都写「示例 · 明日起真实」，不能点进详情。
// ═════════════════════════════════════════════════════════════════════════════

const _kInkStrong = Color(0xFF231D38);
const _kInk = Color(0xFF3A3352);
const _kMute = Color(0xFF6E6890);
const _kDeep = Color(0xFF4B36A8);
const _kPurple = Color(0xFF5B3FD0);
const _kUp = Color(0xFFD23C3C);
const _kUpBg = Color(0xFFFDECEA);
const _kDown = Color(0xFF1F8A5C);
const _kDownBg = Color(0xFFE6F5EC);
const _kEdge = Color(0xFFE6E0F5);
const _kRule = Color(0xFFEFECF6);
const _kBand = Color(0xFFB7A6EC);

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
List<double> _ds(Object? v) => v is List ? [for (final e in v) _d(e)] : const <double>[];
List<int> _is(Object? v) => v is List ? [for (final e in v) _i(e)] : const <int>[];

@immutable
class LhMoverOverall {
  const LhMoverOverall({
    this.today = 0,
    this.baseline = 0,
    this.diff = 0,
    this.pct = 0,
    this.flagged = false,
    this.lo = 0,
    this.hi = 0,
    this.flatSince = '',
  });

  factory LhMoverOverall.fromJson(Map<String, dynamic> j) => LhMoverOverall(
    today: _d(j['today']),
    baseline: _d(j['baseline']),
    diff: _d(j['diff']),
    pct: _d(j['pct']),
    flagged: j['flagged'] == true,
    lo: _d(j['lo']),
    hi: _d(j['hi']),
    flatSince: '${j['flatSince'] ?? ''}',
  );

  final double today;
  final double baseline;
  final double diff;

  /// −0.31 = 比平常慢 31%。
  final double pct;
  final bool flagged;

  /// 此刻的正常范围；老后端没有（都是 0）。
  final double lo;
  final double hi;

  /// 整体从几点起变平（HH:MM）；还在正常进数时为空。
  final String flatSince;

  bool get hasRange => hi > lo;
}

/// 异动产品里的一个项目（这次偏离的原因之一）。
@immutable
class LhProjectMover {
  const LhProjectMover({
    required this.name,
    required this.actual,
    required this.baseline,
    required this.diff,
    this.pct = 0,
  });

  factory LhProjectMover.fromJson(Map<String, dynamic> j) => LhProjectMover(
    name: '${j['name'] ?? ''}'.trim(),
    actual: _d(j['actual']),
    baseline: _d(j['baseline']),
    diff: _d(j['diff']),
    pct: _d(j['pct']),
  );

  final String name;
  final double actual;
  final double baseline;
  final double diff;
  final double pct;
}

/// 藏在产品里的项目：所在产品整体没触发，项目自己偏得多（差额 ≥ 1 万）。
@immutable
class LhHiddenProject {
  const LhHiddenProject({
    required this.product,
    required this.name,
    required this.kind,
    required this.actual,
    required this.baseline,
    required this.diff,
    this.pct = 0,
    this.productPct = 0,
    this.lo = 0,
    this.hi = 0,
    this.muted = false,
  });

  factory LhHiddenProject.fromJson(Map<String, dynamic> j) => LhHiddenProject(
    product: '${j['product'] ?? ''}'.trim(),
    name: '${j['name'] ?? ''}'.trim(),
    kind: '${j['kind'] ?? ''}',
    actual: _d(j['actual']),
    baseline: _d(j['baseline']),
    diff: _d(j['diff']),
    pct: _d(j['pct']),
    productPct: _d(j['productPct']),
    lo: _d(j['lo']),
    hi: _d(j['hi']),
    muted: j['muted'] == true,
  );

  final String product;
  final String name;
  final String kind;
  final double actual;
  final double baseline;
  final double diff;
  final double pct;

  /// 所在产品整体的偏离（−0.08 = 只慢 8%）。
  final double productPct;
  final double lo;
  final double hi;
  final bool muted;

  LhHiddenProject withMuted(bool v) => LhHiddenProject(
    product: product, name: name, kind: kind, actual: actual, baseline: baseline,
    diff: diff, pct: pct, productPct: productPct, lo: lo, hi: hi, muted: v,
  );

  bool get up => kind == 'faster' || kind == 'turnProfit';
  String get badge => _moverBadge(kind, pct);
}

String _moverBadge(String kind, double pct) {
  final p = (pct.abs() * 100).round();
  return switch (kind) {
    'stalled' => '断流',
    'turnLoss' => '由盈转亏',
    'turnProfit' => '由亏转盈',
    'faster' => pct == 0 ? '↑ 明显多' : '↑ 高 $p%',
    _ => pct == 0 ? '↓ 明显少' : '↓ 低 $p%',
  };
}

/// 标签上的字。
String lhMoverTagText(String kind) => switch (kind) {
  'stalled' => '断流',
  'turnLoss' => '转亏',
  'turnProfit' => '转盈',
  'faster' => '↑ 偏高',
  _ => '↓ 偏低',
};

/// 读屏用：不念箭头。
String lhMoverTagSpoken(String kind) => lhMoverTagText(kind).replaceAll(RegExp('[↑↓] '), '');

/// 面板里的一行：一个产品，或产品正常、自己偏得多的一个项目（[project] 不为空）。
@immutable
class LhMoverItem {
  const LhMoverItem({
    required this.product,
    this.project = '',
    required this.kind,
    required this.actual,
    required this.baseline,
    required this.diff,
    this.pct = 0,
    this.lo = 0,
    this.hi = 0,
    this.since = '',
    this.muted = false,
    this.projects = const <LhProjectMover>[],
  });

  final String product;
  final String project;

  /// stalled / faster / slower / turnLoss / turnProfit
  final String kind;
  final double actual;
  final double baseline;
  final double diff;
  final double pct;
  final double lo;
  final double hi;

  /// 断流从几点开始（HH:MM）。
  final String since;

  /// 自己今天点过「不算异动」。
  final bool muted;
  final List<LhProjectMover> projects;

  String get id => '$product|$project';
  String get title => project.isEmpty ? product : project;
  bool get stalled => kind == 'stalled';
  bool get up => kind == 'faster' || kind == 'turnProfit';
  bool get hasRange => hi > lo;
}

@immutable
class LhProductMover {
  const LhProductMover({
    required this.name,
    required this.kind,
    required this.actual,
    required this.baseline,
    required this.diff,
    required this.pct,
    this.projects = const <LhProjectMover>[],
    this.cover = 0,
    this.lo = 0,
    this.hi = 0,
    this.since = '',
    this.muted = false,
  });

  factory LhProductMover.fromJson(Map<String, dynamic> j) => LhProductMover(
    name: '${j['name'] ?? ''}'.trim(),
    kind: '${j['kind'] ?? ''}',
    actual: _d(j['actual']),
    baseline: _d(j['baseline']),
    diff: _d(j['diff']),
    pct: _d(j['pct']),
    projects: [
      if (j['projects'] is List)
        for (final e in j['projects'] as List)
          if (e is Map) LhProjectMover.fromJson(Map<String, dynamic>.from(e)),
    ],
    cover: _d(j['cover']),
    lo: _d(j['lo']),
    hi: _d(j['hi']),
    since: '${j['since'] ?? ''}',
    muted: j['muted'] == true,
  );

  final double lo;
  final double hi;

  /// 断流从几点开始（HH:MM）。
  final String since;

  /// 自己今天点过「不算异动」。
  final bool muted;

  LhProductMover withMuted(bool v) => LhProductMover(
    name: name, kind: kind, actual: actual, baseline: baseline, diff: diff, pct: pct,
    projects: projects, cover: cover, lo: lo, hi: hi, since: since, muted: v,
  );

  /// 这次偏离主要来自哪几个项目（后端已按差额排好，最多 3 个）。
  final List<LhProjectMover> projects;

  /// 上面几个项目合计解释了这次偏离的几成（0–1）。
  final double cover;

  final String name;

  /// faster / slower / turnLoss / turnProfit / stalled
  final String kind;
  final double actual;
  final double baseline;
  final double diff;

  /// 基准太小或由盈转亏时为 0：不写百分比。
  final double pct;

  bool get up => kind == 'faster' || kind == 'turnProfit';

  String get badge => _moverBadge(kind, pct);
}

@immutable
class LhMovers {
  const LhMovers({
    this.available = false,
    this.restricted = false,
    this.at = '',
    this.minute = 0,
    this.baselineDays = 0,
    this.productDays = 0,
    this.productBasis = 'none',
    this.early = false,
    this.overall = const LhMoverOverall(),
    this.products = const <LhProductMover>[],
    this.count = 0,
    this.seriesMinutes = const <int>[],
    this.seriesMedian = const <double>[],
    this.seriesLow = const <double>[],
    this.seriesHigh = const <double>[],
    this.todayMinutes = const <int>[],
    this.today = const <double>[],
    this.simulated = false,
    this.formalFrom = '',
    this.projectDays = 0,
    this.projectBasis = 'none',
    this.hiddenProjects = const <LhHiddenProject>[],
    this.simBasis = '',
  });

  factory LhMovers.fromJson(Map<String, dynamic> j) {
    final series = j['series'] is Map
        ? Map<String, dynamic>.from(j['series'] as Map)
        : const <String, dynamic>{};
    return LhMovers(
      available: j['available'] == true,
      restricted: j['restricted'] == true,
      at: '${j['at'] ?? ''}',
      minute: _i(j['minute']),
      baselineDays: _i(j['baselineDays']),
      productDays: _i(j['productDays']),
      productBasis: '${j['productBasis'] ?? 'none'}',
      early: j['early'] == true,
      overall: j['overall'] is Map
          ? LhMoverOverall.fromJson(Map<String, dynamic>.from(j['overall'] as Map))
          : const LhMoverOverall(),
      products: [
        if (j['products'] is List)
          for (final e in j['products'] as List)
            if (e is Map) LhProductMover.fromJson(Map<String, dynamic>.from(e)),
      ],
      count: _i(j['count']),
      seriesMinutes: _is(series['minutes']),
      seriesMedian: _ds(series['median']),
      seriesLow: _ds(series['low']),
      seriesHigh: _ds(series['high']),
      todayMinutes: _is(series['todayMinutes']),
      today: _ds(series['today']),
      simulated: j['simulated'] == true,
      formalFrom: '${j['formalFrom'] ?? ''}',
      projectDays: _i(j['projectDays']),
      projectBasis: '${j['projectBasis'] ?? 'none'}',
      hiddenProjects: [
        if (j['hiddenProjects'] is List)
          for (final e in j['hiddenProjects'] as List)
            if (e is Map) LhHiddenProject.fromJson(Map<String, dynamic>.from(e)),
      ],
    );
  }

  final bool available;
  final bool restricted;
  final String at;
  final int minute;
  final int baselineDays;
  final int productDays;

  /// snapshot = 产品按同一时刻中位数；yesterday = 按昨日节奏估算；none = 没有产品基准。
  final String productBasis;
  final bool early;
  final LhMoverOverall overall;
  final List<LhProductMover> products;
  final int count;
  final List<int> seriesMinutes;
  final List<double> seriesMedian;
  final List<double> seriesLow;
  final List<double> seriesHigh;
  final List<int> todayMinutes;
  final List<double> today;

  /// 项目层：基准天数 / 依据（snapshot / yesterday / none）。
  final int projectDays;
  final String projectBasis;

  /// 藏在产品里的项目（所在产品整体没触发）。
  final List<LhHiddenProject> hiddenProjects;

  /// 前端模拟的依据：snapshot = 昨日同一时刻；time = 没有分时快照，按时间进度粗估；
  /// demo = 示例数（看效果用）。后端给的为空。
  final String simBasis;

  bool get isDemo => simBasis == 'demo';

  /// 正式：后端按够天数的同期基准算出来的（不是模拟、不是示例）。
  bool get isFormal => usable && !simulated;

  /// 基准天数不够，这份是模拟；[formalFrom]（YYYY-MM-DD）起正式。
  final bool simulated;
  final String formalFrom;

  /// 「11/26」；没给就写「明天」。
  String get formalLabel {
    final m = RegExp(r'^\d{4}-(\d{2})-(\d{2})$').firstMatch(formalFrom);
    if (m == null) return '明天';
    return '${int.parse(m.group(1)!)}/${int.parse(m.group(2)!)}';
  }

  /// 能判断异动：有今天的快照和至少一天基准，且账号可查看。
  bool get usable => available && !restricted && baselineDays > 0;
  bool get hasMovers =>
      usable && !early && (overall.flagged || products.isNotEmpty || hiddenProjects.isNotEmpty);

  /// 产品和项目排成一列，差额大的在前。
  List<LhMoverItem> get items => [
    for (final p in products)
      LhMoverItem(
        product: p.name, kind: p.kind, actual: p.actual, baseline: p.baseline, diff: p.diff, pct: p.pct,
        lo: p.lo, hi: p.hi, since: p.since, muted: p.muted, projects: p.projects,
      ),
    for (final h in hiddenProjects)
      LhMoverItem(
        product: h.product, project: h.name, kind: h.kind, actual: h.actual, baseline: h.baseline,
        diff: h.diff, pct: h.pct, lo: h.lo, hi: h.hi, muted: h.muted,
      ),
  ]..sort((a, b) => b.diff.abs().compareTo(a.diff.abs()));

  /// 没被自己忽略的。
  List<LhMoverItem> get activeItems => [for (final i in items) if (!i.muted) i];

  /// 产品列表卡上的标签：这个产品现在是哪种异动；没有、太早或已忽略返回 null。
  String? tagKindOf(String product) {
    if (!usable || early || simulated) return null;
    for (final p in products) {
      if (p.name == product) return p.muted ? null : p.kind;
    }
    return null;
  }

  /// 点了「不算异动」/「撤销」先在本地改掉，不等下一次刷新。
  LhMovers withMuted(LhMoverItem item, bool muted) => LhMovers(
    available: available,
    restricted: restricted,
    at: at,
    minute: minute,
    baselineDays: baselineDays,
    productDays: productDays,
    productBasis: productBasis,
    early: early,
    overall: overall,
    products: [
      for (final p in products) item.project.isEmpty && p.name == item.product ? p.withMuted(muted) : p,
    ],
    count: count,
    seriesMinutes: seriesMinutes,
    seriesMedian: seriesMedian,
    seriesLow: seriesLow,
    seriesHigh: seriesHigh,
    todayMinutes: todayMinutes,
    today: today,
    simulated: simulated,
    formalFrom: formalFrom,
    projectDays: projectDays,
    projectBasis: projectBasis,
    hiddenProjects: [
      for (final h in hiddenProjects)
        h.product == item.product && h.name == item.project ? h.withMuted(muted) : h,
    ],
    simBasis: simBasis,
  );
  bool get hasSeries =>
      seriesMinutes.length >= 2 &&
      seriesMedian.length == seriesMinutes.length &&
      seriesLow.length == seriesMinutes.length &&
      seriesHigh.length == seriesMinutes.length;

  String get compareLabel =>
      baselineDays <= 1 ? '对比昨日同一时刻' : '对比近 $baselineDays 天同一时刻';
}

/// 元 → 「2.30」（万，两位小数）；带号的用 −（不是 -）。
String _wan(double yuan) => (yuan.abs() / 1e4).toStringAsFixed(2);
String _signedWan(double yuan) =>
    '${yuan < 0 ? '−' : (yuan > 0 ? '+' : '')}${_wan(yuan)}';
String _plainWan(double yuan) => '${yuan < 0 ? '−' : ''}${_wan(yuan)}';

TextStyle _sans(
  BuildContext context,
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = _kInk,
  bool tabular = false,
  double? height,
  double? letterSpacing,
}) {
  final s = LhTypography.sans(
    context: context,
    size: size,
    weight: weight,
    color: DunesColors.resolve(context, color),
    height: height,
    letterSpacing: letterSpacing,
  );
  return tabular ? s.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]) : s;
}

Color _surface(BuildContext context, Color c) =>
    DunesColors.resolve(context, c, role: DunesColorRole.surface);

Color _border(BuildContext context, Color c) =>
    DunesColors.resolve(context, c, role: DunesColorRole.border);

// ─────────────────────────────────────────────────────────────────────────────
// 小卡（大数右边）：只说最要紧的一条
// ─────────────────────────────────────────────────────────────────────────────

/// 小卡宽度固定：展开面板的圆心按它的中线对。
const double kLhMoversChipWidth = 140;

/// 不用示例数替代接口结果；权限受限时隐藏卡片。
LhMovers? lhMoversForDisplay(LhMovers? result) =>
    result?.restricted == true ? null : (result ?? const LhMovers());

/// 今日异动还没出来时，小卡里先放的东西（「昨日复盘 · 2 个要处理」）。
class LhMoversFallback {
  const LhMoversFallback({
    required this.title,
    required this.value,
    required this.note,
    this.icon = Icons.schedule_rounded,
    this.alert = false,
    this.onTap,
  });

  final String title;
  final String value;
  final String note;
  final IconData icon;

  /// 有要处理的：[value] 用醒目色，否则紫色。
  final bool alert;
  final VoidCallback? onTap;
}

/// 「断流」「↓ 偏低」小标签：小卡、面板、产品列表同一个。
class LhMoverTag extends StatelessWidget {
  const LhMoverTag({super.key, required this.kind, this.size = 11});

  final String kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final stalled = kind == 'stalled';
    final up = kind == 'faster' || kind == 'turnProfit';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        // 断流用深底白字，深浅色主题一样，不跟着反色。
        color: stalled ? const Color(0xFF3A3352) : _surface(context, up ? _kUpBg : _kDownBg),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        lhMoverTagText(kind),
        maxLines: 1,
        softWrap: false,
        style: stalled
            ? _sans(context, size, weight: FontWeight.w700, height: 1.25).copyWith(color: Colors.white)
            : _sans(context, size, weight: FontWeight.w700, color: up ? _kUp : _kDown, height: 1.25),
      ),
    );
  }
}

class LhMoversChip extends StatelessWidget {
  const LhMoversChip({
    super.key,
    required this.movers,
    required this.open,
    required this.onTap,
    this.loadFailed = false,
    this.fallback,
  });

  final LhMovers movers;
  final bool open;
  final VoidCallback onTap;
  final bool loadFailed;

  /// 异动还在准备 / 基准不足 / 数据太少时用它填小卡，不留一块灰的「数据准备中」。
  final LhMoversFallback? fallback;

  Widget _shell(BuildContext context, List<Widget> children, {bool strong = false}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: kLhMoversChipWidth,
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: _surface(
          context,
          strong ? (open ? const Color(0xFFEDE8FC) : const Color(0xFFF4F1FD)) : const Color(0xFFFAF9FD),
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border(context, strong ? const Color(0xFFCFC3F3) : const Color(0xFFE6E1F0))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _title(BuildContext context, String text, {bool strong = false, int? count}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _sans(context, 11.5, weight: FontWeight.w700, color: strong ? _kDeep : _kMute),
          ),
        ),
        if (count != null)
          Container(
            constraints: const BoxConstraints(minWidth: 17),
            height: 17,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: DunesColors.resolve(context, _kPurple),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              '$count',
              style: _sans(context, 10.5, weight: FontWeight.w700, height: 1.0).copyWith(color: Colors.white),
            ),
          ),
      ],
    );
  }

  Widget _fallbackChip(BuildContext context, LhMoversFallback f) {
    final tap = f.onTap;
    final body = Semantics(
      button: tap != null,
      label: '${f.title} ${f.value}，${f.note}',
      excludeSemantics: true,
      child: _shell(context, [
        Row(
          children: [
            Icon(f.icon, size: 13, color: DunesColors.resolve(context, _kPurple)),
            const SizedBox(width: 5),
            Expanded(child: _title(context, f.title)),
          ],
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            f.value,
            maxLines: 1,
            style: _sans(context, 15, weight: FontWeight.w800, color: f.alert ? _kUp : _kPurple, tabular: true),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          f.note,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _sans(context, 10.5, color: _kMute),
        ),
      ]),
    );
    if (tap == null) return body;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap, child: body);
  }

  /// 没有异动可看：准备中 / 太早 / 都正常。不可点。
  Widget _quietChip(BuildContext context) {
    final m = movers;
    final calm = m.usable && !m.early && !m.simulated;
    final message = switch ((m.available, m.baselineDays, m.early)) {
      (false, _, _) => loadFailed ? '获取失败，稍后再试' : '数据准备中',
      (true, 0, _) => '历史基准不足',
      (true, _, true) => '10 点起判断',
      _ when m.simulated => '基准不足，仅供参考',
      _ => '都正常',
    };
    return Semantics(
      label: '今日异动，$message',
      excludeSemantics: true,
      child: _shell(context, [
        _title(context, '今日异动'),
        const SizedBox(height: 6),
        Row(
          children: [
            if (calm) ...[
              Icon(Icons.check_rounded, size: 16, color: DunesColors.resolve(context, _kPurple)),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: calm
                    ? _sans(context, 14, weight: FontWeight.w700, color: _kInkStrong)
                    : _sans(context, 11.5, color: _kMute),
              ),
            ),
          ],
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = movers;
    if (!m.hasMovers) {
      // 还拿不出异动结论（准备中 / 基准不足 / 太早）：有昨日复盘就先放它。
      final notReady = !m.available || m.baselineDays == 0 || m.early;
      final f = fallback;
      return notReady && f != null ? _fallbackChip(context, f) : _quietChip(context);
    }
    final active = m.activeItems;
    final top = active.isEmpty ? null : active.first;
    final o = m.overall;
    // 没有单独的产品，只是整体偏了：小卡说整体。
    final overallOnly = top == null && o.flagged;
    final diff = top?.diff ?? o.diff;
    final Widget line;
    final Widget value;
    if (top == null && !overallOnly) {
      line = Text('都已忽略', style: _sans(context, 13, weight: FontWeight.w700, color: _kInkStrong));
      value = Text('${m.items.length} 项', style: _sans(context, 12, color: _kMute));
    } else {
      final name = top == null ? '整体' : lhProfitSplitNameTag(top.title).$1;
      line = Row(
        children: [
          LhMoverTag(kind: top?.kind ?? (o.diff > 0 ? 'faster' : 'slower')),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _sans(context, 12.5, weight: FontWeight.w700, color: _kInkStrong),
            ),
          ),
        ],
      );
      value = FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text('${_signedWan(diff)} 万', maxLines: 1, style: _money(context, 15, diff > 0 ? _kUp : _kDown)),
      );
    }
    final spoken = top == null
        ? (overallOnly ? '整体${o.diff > 0 ? '多' : '少'} ${_wan(o.diff)} 万' : '都已忽略')
        : '最大一项 ${top.title} ${lhMoverTagSpoken(top.kind)}，${diff > 0 ? '多' : '少'} ${_wan(diff)} 万';
    final count = overallOnly ? 1 : active.length;
    return Semantics(
      button: true,
      expanded: open,
      label: '今日异动 $count 项，$spoken。${open ? '点一下收起' : '点开查看'}',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: _shell(
            context,
            [
              _title(context, '今日异动', strong: true, count: count == 0 ? null : count),
              const SizedBox(height: 6),
              line,
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(child: value),
                  Icon(Icons.chevron_right_rounded, size: 16, color: DunesColors.resolve(context, _kPurple)),
                ],
              ),
            ],
            strong: true,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 展开面板
// ─────────────────────────────────────────────────────────────────────────────

/// 就地展开 / 收起：高度跟着长，内容淡入并轻轻往下落。
class LhMoversReveal extends StatelessWidget {
  const LhMoversReveal({super.key, required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedSize(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, -0.03), end: Offset.zero).animate(a),
            child: c,
          ),
        ),
        layoutBuilder: (cur, prev) => Stack(
          alignment: Alignment.topCenter,
          children: [...prev, ?cur],
        ),
        child: open
            ? KeyedSubtree(
                key: const ValueKey('movers-open'),
                child: Padding(padding: const EdgeInsets.only(top: 14), child: child),
              )
            : const SizedBox(key: ValueKey('movers-closed'), width: double.infinity),
      ),
    );
  }
}

/// 金额：数字字体（等宽数位），「万」跟着同一个字号，整串一行。
TextStyle _money(BuildContext context, double size, Color color) =>
    LhTypography.number(context: context, size: size, color: DunesColors.resolve(context, color))
        .copyWith(height: 1.15, letterSpacing: -0.2, fontFeatures: const [ui.FontFeature.tabularFigures()]);

/// 点开的面板（盖满主 Hero）：整体一条，下面每个异动一行，一次只展开一行。
/// 每行一根「正常范围」条：紫色 = 自己平常这个时候的范围，圆点 = 今天此刻。
class LhMoversPanel extends StatefulWidget {
  const LhMoversPanel({
    super.key,
    required this.movers,
    this.onProductTap,
    this.onMute,
    this.onClose,
  });

  final LhMovers movers;

  /// 右上角 ×；不给就不画。
  final VoidCallback? onClose;

  /// 「看产品」。
  final ValueChanged<String>? onProductTap;

  /// 「不算异动」/「撤销」：第二个参数 true = 忽略。
  final void Function(LhMoverItem item, bool muted)? onMute;

  @override
  State<LhMoversPanel> createState() => _LhMoversPanelState();
}

class _LhMoversPanelState extends State<LhMoversPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
  );
  bool _entered = false;

  /// 展开的那一行（[LhMoverItem.id]）；默认第一行。
  String? _open;

  @override
  void initState() {
    super.initState();
    final items = widget.movers.activeItems;
    _open = items.isEmpty ? null : items.first.id;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entered) return;
    _entered = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _enter.value = 1;
    } else {
      _enter.forward();
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  void _toggle(String id) => setState(() => _open = _open == id ? null : id);

  /// 第 [i] 块的入场（按序错开 70ms 左右）。
  Widget _rise(int i, Widget child) {
    final start = math.min(0.55, i * 0.09);
    return _Rise(
      controller: _enter,
      interval: Interval(start, math.min(1.0, start + 0.45), curve: Curves.easeOutCubic),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.movers;
    final items = m.items;
    final card = Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: _surface(context, Colors.white),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border(context, _kEdge)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _rise(0, _header(context, m)),
          if (m.simulated) ...[const SizedBox(height: 6), _rise(1, _notice(context, m))],
          const SizedBox(height: 8),
          _rise(1, _overall(context, m.overall)),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                m.productBasis == 'none' ? '产品基准还在积累，明天起可看' : '没有哪个产品特别不对',
                style: _sans(context, 12.5, color: _kMute),
              ),
            )
          else
            for (var i = 0; i < items.length; i++)
              _rise(
                2 + i,
                _MoverRow(
                  key: ValueKey('mover-${items[i].id}'),
                  item: items[i],
                  first: i == 0,
                  open: _open == items[i].id,
                  onToggle: () => _toggle(items[i].id),
                  projectBasis: m.projectBasis,
                  onTap: widget.onProductTap,
                  onMute: widget.onMute,
                ),
              ),
          if (m.productBasis == 'yesterday')
            Text('产品的「平常」暂按昨日节奏估算（快照积累中）', style: _sans(context, 11, color: _kMute))
          else if (m.overall.hasRange || items.any((e) => e.hasRange))
            Padding(padding: const EdgeInsets.only(top: 6), child: _legend(context)),
        ],
      ),
    );
    // 盖满主 Hero 时整块铺白，盖住底下渐隐的 Hero。
    return ColoredBox(color: _surface(context, Colors.white), child: card);
  }

  // ── 头：今日异动  3 项 · 截至 14:20 …… (×) ──
  Widget _header(BuildContext context, LhMovers m) {
    final n = m.activeItems.length;
    final note = [
      if (n > 0) '$n 项',
      if (m.at.isNotEmpty) '截至 ${m.at}',
    ].join(' · ');
    return Row(
      children: [
        Text('今日异动', style: _sans(context, 17, weight: FontWeight.w700, color: _kInkStrong, letterSpacing: -0.2)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _sans(context, 12.5, color: _kMute, tabular: true),
          ),
        ),
        if (widget.onClose != null)
          Semantics(
            button: true,
            label: '收起今日异动',
            excludeSemantics: true,
            child: _Press(
              onTap: widget.onClose!,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _surface(context, const Color(0xFFF1EDFA)),
                    ),
                    child: Icon(Icons.close_rounded, size: 16, color: DunesColors.resolve(context, _kInkStrong)),
                  ),
                ),
              ),
            ),
          )
        else
          const SizedBox(height: 44),
      ],
    );
  }

  /// 示例 / 基准不足：一句话，琥珀底。
  Widget _notice(BuildContext context, LhMovers m) {
    final text = m.isDemo
        ? '以下为示例效果，${m.formalLabel} 起显示真实异动。'
        : m.simBasis == 'time'
        ? '还没有分时快照，先按时间进度粗估。'
        : '历史天数不够，仅供参考。';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: _surface(context, const Color(0xFFFFF7E6)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border(context, const Color(0xFFF6E3BC))),
      ),
      child: Text(text, style: _sans(context, 12, color: const Color(0xFF8A5A12), height: 1.4)),
    );
  }

  Widget _overall(BuildContext context, LhMoverOverall o) {
    final tone = o.diff > 0 ? _kUp : _kDown;
    final title = !o.flagged ? '整体正常' : (o.diff > 0 ? '整体偏高' : '整体偏低');
    return Semantics(
      label: '$title，${o.diff > 0 ? '多' : '少'} ${_wan(o.diff)} 万；今天 ${_plainWan(o.today)} 万，${_normalText(o.lo, o.hi, o.baseline)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: _surface(context, const Color(0xFFF6F4FC)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: _sans(context, 14, weight: FontWeight.w700, color: _kInkStrong)),
                ),
                Text('${_signedWan(o.diff)} 万', maxLines: 1, style: _money(context, 21, o.flagged ? tone : _kInkStrong)),
              ],
            ),
            if (o.hasRange) ...[
              const SizedBox(height: 10),
              _RangeBar(lo: o.lo, hi: o.hi, value: o.today, tone: o.flagged ? tone : _kPurple),
            ],
            const SizedBox(height: 9),
            _TodayVsNormal(today: o.today, lo: o.lo, hi: o.hi, baseline: o.baseline),
          ],
        ),
      ),
    );
  }

  Widget _legend(BuildContext context) {
    Widget item(double w, double h, Color c, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: DunesColors.resolve(context, c),
            borderRadius: BorderRadius.circular(h / 2),
          ),
        ),
        const SizedBox(width: 5),
        Text(text, style: _sans(context, 11, color: _kMute)),
      ],
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 4,
      children: [
        item(16, 7, _kBand, '近 4 周正常范围'),
        item(9, 9, _kInk, '今天此刻'),
      ],
    );
  }
}

/// 「正常 4.30 – 5.60 万」；老后端没给范围时退回「平常 5.00 万」。
String _normalText(double lo, double hi, double baseline) =>
    hi > lo ? '正常 ${_plainWan(lo)} – ${_plainWan(hi)} 万' : '平常 ${_plainWan(baseline)} 万';

class _TodayVsNormal extends StatelessWidget {
  const _TodayVsNormal({required this.today, required this.lo, required this.hi, required this.baseline});

  final double today;
  final double lo;
  final double hi;
  final double baseline;

  @override
  Widget build(BuildContext context) {
    final style = _sans(context, 12, color: _kMute, tabular: true);
    // 大字号放不下时「正常」自己换到下一行。
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 10,
      runSpacing: 3,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '今天 ', style: style),
              TextSpan(
                text: '${_plainWan(today)} 万',
                style: _sans(context, 12, weight: FontWeight.w700, color: _kInkStrong, tabular: true),
              ),
            ],
          ),
        ),
        Text(_normalText(lo, hi, baseline), style: style),
      ],
    );
  }
}

/// 一根条：灰底 = 0 到最大，紫段 = 正常范围，圆点 = 今天。
class _RangeBar extends StatelessWidget {
  const _RangeBar({required this.lo, required this.hi, required this.value, required this.tone});

  final double lo;
  final double hi;
  final double value;
  final Color tone;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 14,
    child: CustomPaint(
      size: Size.infinite,
      painter: _RangePainter(
        lo: lo,
        hi: hi,
        value: value,
        track: _surface(context, const Color(0xFFE6E1F2)),
        band: DunesColors.resolve(context, _kBand),
        dot: DunesColors.resolve(context, tone),
        ring: _surface(context, Colors.white),
      ),
    ),
  );
}

class _RangePainter extends CustomPainter {
  const _RangePainter({
    required this.lo,
    required this.hi,
    required this.value,
    required this.track,
    required this.band,
    required this.dot,
    required this.ring,
  });

  final double lo;
  final double hi;
  final double value;
  final Color track;
  final Color band;
  final Color dot;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 6.0;
    var min = math.min(0.0, math.min(lo, value));
    var max = math.max(0.0, math.max(hi, value));
    final span = max - min;
    if (span <= 0 || size.width <= r * 2) return;
    // 两头留一点，点和范围不顶边。
    if (max > 0) max += span * 0.2;
    if (min < 0) min -= span * 0.1;
    double x(double v) => r + (size.width - r * 2) * (v - min) / (max - min);
    final cy = size.height / 2;
    void bar(double a, double b, double h, Color c) => canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(a, cy - h / 2, math.max(b, a + h), cy + h / 2), Radius.circular(h / 2)),
      Paint()..color = c,
    );
    bar(0, size.width, 5, track);
    bar(x(lo), x(hi), 9, band);
    canvas.drawCircle(Offset(x(value), cy), r + 1, Paint()..color = ring);
    canvas.drawCircle(Offset(x(value), cy), r - 1, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_RangePainter old) =>
      old.lo != lo ||
      old.hi != hi ||
      old.value != value ||
      old.track != track ||
      old.band != band ||
      old.dot != dot ||
      old.ring != ring;
}

/// 入场：跟着面板的总进度在自己的区间里淡入、上浮 10px。
class _Rise extends StatelessWidget {
  const _Rise({required this.controller, required this.interval, required this.child});

  final AnimationController controller;
  final Interval interval;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final t = interval.transform(controller.value);
        if (t >= 1) return child!;
        return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 10 * (1 - t)), child: child));
      },
    );
  }
}

/// 按下轻轻一缩（0.985），松开弹回；桌面上显示手型。
class _Press extends StatefulWidget {
  const _Press({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _down && !reduce ? 0.985 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 一个异动：标签 + 名字 + 差额 / 正常范围条 / 今天 · 正常；点开看原因、是哪几个项目。
class _MoverRow extends StatelessWidget {
  const _MoverRow({
    super.key,
    required this.item,
    required this.first,
    required this.open,
    required this.onToggle,
    required this.projectBasis,
    this.onTap,
    this.onMute,
  });

  final LhMoverItem item;
  final bool first;
  final bool open;
  final VoidCallback onToggle;
  final String projectBasis;
  final ValueChanged<String>? onTap;
  final void Function(LhMoverItem item, bool muted)? onMute;

  @override
  Widget build(BuildContext context) {
    final m = item;
    final (name, kindTag) = lhProfitSplitNameTag(m.title);
    final tone = m.diff > 0 ? _kUp : _kDown;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final head = Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              LhMoverTag(kind: m.kind, size: 11.5),
              const SizedBox(width: 7),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: name, style: _sans(context, 14.5, weight: FontWeight.w700, color: _kInkStrong)),
                      if (kindTag != null) TextSpan(text: '  $kindTag', style: _sans(context, 11, color: _kMute)),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text('${_signedWan(m.diff)} 万', maxLines: 1, style: _money(context, 15.5, tone)),
              const SizedBox(width: 2),
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: DunesColors.resolve(context, _kMute)),
              ),
            ],
          ),
          if (m.hasRange) ...[
            const SizedBox(height: 8),
            _RangeBar(lo: m.lo, hi: m.hi, value: m.actual, tone: tone),
          ],
          const SizedBox(height: 7),
          _TodayVsNormal(today: m.actual, lo: m.lo, hi: m.hi, baseline: m.baseline),
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: _border(context, _kRule))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            label: '$name，${lhMoverTagSpoken(m.kind)}，${m.diff > 0 ? '多' : '少'} ${_wan(m.diff)} 万；'
                '今天 ${_plainWan(m.actual)} 万，${_normalText(m.lo, m.hi, m.baseline)}。'
                '${m.muted ? '已忽略。' : ''}${open ? '点一下收起' : '点开看原因'}',
            excludeSemantics: true,
            child: _Press(
              onTap: onToggle,
              child: Opacity(opacity: m.muted ? 0.5 : 1, child: head),
            ),
          ),
          AnimatedSize(
            duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: open ? _detail(context, tone) : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  String get _why {
    final m = item;
    if (m.stalled) return m.since.isEmpty ? '近 2 小时几乎没进数' : '${m.since} 起几乎没进数';
    if (m.project.isNotEmpty) return '属于${lhProfitSplitNameTag(m.product).$1}，产品整体正常';
    if (m.kind == 'turnLoss') return '平时赚，今天亏';
    if (m.kind == 'turnProfit') return '平时亏，今天赚';
    if (m.up && m.pct >= 1) return '核对是否重复入账';
    if (m.projects.isEmpty) {
      return projectBasis == 'none' ? '项目明细积累中，明天起可看' : '分散在很多小项目里';
    }
    return m.up ? '主要多在这几个项目' : '主要少在这几个项目';
  }

  Widget _detail(BuildContext context, Color tone) {
    final m = item;
    final tap = onTap;
    final mute = onMute;
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: BoxDecoration(
        color: _surface(context, const Color(0xFFF6F4FC)),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_why, style: _sans(context, 13, weight: FontWeight.w700, color: _kInkStrong, height: 1.35)),
          for (final p in m.projects)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                label: '项目 ${p.name}，${p.diff > 0 ? '多' : '少'} ${_wan(p.diff)} 万',
                excludeSemantics: true,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _sans(context, 12.5, color: _kInk),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${_signedWan(p.diff)} 万', maxLines: 1, style: _money(context, 13, tone)),
                  ],
                ),
              ),
            ),
          if (tap != null || mute != null) ...[
            const SizedBox(height: 11),
            Row(
              children: [
                if (tap != null) Expanded(child: _button(context, '看产品', () => tap(m.product), primary: true)),
                if (tap != null && mute != null) const SizedBox(width: 8),
                if (mute != null)
                  Expanded(
                    child: _button(context, m.muted ? '已忽略，撤销' : '不算异动', () => mute(m, !m.muted)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _button(BuildContext context, String text, VoidCallback onTap, {bool primary = false}) {
    return Semantics(
      button: true,
      label: text,
      excludeSemantics: true,
      child: _Press(
        onTap: onTap,
        child: Container(
          height: 42,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: primary ? const Color(0xFF5B3FD0) : _surface(context, Colors.white),
            borderRadius: BorderRadius.circular(11),
            border: primary ? null : Border.all(color: _border(context, const Color(0xFFCFC3F3))),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              maxLines: 1,
              style: primary
                  ? _sans(context, 13.5, weight: FontWeight.w700).copyWith(color: Colors.white)
                  : _sans(context, 13.5, weight: FontWeight.w700, color: _kDeep),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 前端模拟（后端还没有基准 / 取不到时）：规则和后端 intraday_movers.go 一致，
// 基准只用昨天：整体 = 昨日同一时刻；产品 = 昨日全天 × 昨日此刻完成度。
// ─────────────────────────────────────────────────────────────────────────────

const _kSimOverallPct = 0.20;
const _kSimOverallAmount = 10000.0;
const _kSimProductPct = 0.50;
const _kSimProductAmount = 3000.0;
const _kSimSmallBase = 1000.0;
const _kSimEarlyProgress = 0.15;
const _kSimEarlyMinute = 8 * 60;
const _kSimMaxProducts = 5;
const _kSimStep = 20;

Map<String, double> _byName(List<Map<String, dynamic>> rows) {
  final out = <String, double>{};
  for (final r in rows) {
    final name = (r['name']?.toString() ?? '').trim();
    if (name.isEmpty) continue;
    out[name] = (out[name] ?? 0) + _d(r['profit']);
  }
  return out;
}

double _cumAt(List<LhIntradayPoint> pts, int minute) {
  var v = 0.0;
  for (final p in pts) {
    if (p.minute > minute) break;
    v = p.profit;
  }
  return v;
}

/// 产品异动判定（同后端 classifyProductMover）。不算异动返回 null。
LhProductMover? lhClassifyProductMover(String name, double actual, double base) {
  final diff = actual - base;
  if (diff.abs() < _kSimProductAmount) return null;
  String kind;
  var pct = 0.0;
  if (base > 0 && actual < 0) {
    kind = 'turnLoss';
  } else if (base < 0 && actual > 0) {
    kind = 'turnProfit';
  } else {
    if (base.abs() >= _kSimSmallBase) {
      pct = diff / base.abs();
      if (pct.abs() < _kSimProductPct) return null;
    }
    kind = diff > 0 ? 'faster' : 'slower';
  }
  return LhProductMover(name: name, kind: kind, actual: actual, baseline: base, diff: diff, pct: pct);
}

/// 用今天的分时快照（含昨天）+ 今天 / 昨天的产品行，按后端同一套规则估一份「模拟」异动。
/// 没有昨天的快照时返回不可用的空结果（[LhMovers.usable] 为 false）。
LhMovers lhSimulateMovers({
  required LhIntradayData? intraday,
  required List<Map<String, dynamic>> todayRows,
  required List<Map<String, dynamic>> yesterdayRows,
  required DateTime today,
  int? nowMinute,
}) {
  final last = intraday?.last;
  if (intraday == null || intraday.restricted) {
    if (intraday?.restricted == true) return const LhMovers();
    return _simulateByTime(todayRows, yesterdayRows, today, nowMinute);
  }
  if (!intraday.available || last == null || intraday.prev.isEmpty) {
    return _simulateByTime(todayRows, yesterdayRows, today, nowMinute);
  }
  final minute = last.minute;
  final base = _cumAt(intraday.prev, minute);
  final prevFull = intraday.prev.last.profit;
  final prevComplete = intraday.prev.last.minute >= 23 * 60 && prevFull > 0;
  final progress = prevComplete ? base / prevFull : null;
  final early = progress != null ? progress < _kSimEarlyProgress : minute < _kSimEarlyMinute;

  final diff = last.profit - base;
  final pct = base != 0 ? diff / base.abs() : 0.0;
  final overall = LhMoverOverall(
    today: last.profit,
    baseline: base,
    diff: diff,
    pct: pct,
    flagged: !early && base != 0 && pct.abs() >= _kSimOverallPct && diff.abs() >= _kSimOverallAmount,
  );

  final products = <LhProductMover>[];
  if (!early && progress != null && yesterdayRows.isNotEmpty) {
    final now = _byName(todayRows);
    final y = _byName(yesterdayRows);
    for (final name in {...now.keys, ...y.keys}) {
      final m = lhClassifyProductMover(name, now[name] ?? 0, (y[name] ?? 0) * progress);
      if (m != null) products.add(m);
    }
    products.sort((a, b) {
      final c = b.diff.abs().compareTo(a.diff.abs());
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    if (products.length > _kSimMaxProducts) {
      products.removeRange(_kSimMaxProducts, products.length);
    }
  }

  final minutes = <int>[for (var g = 0; g <= 1440; g += _kSimStep) g];
  final baseSeries = [for (final g in minutes) _cumAt(intraday.prev, g)];
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  String two(int v) => v.toString().padLeft(2, '0');
  return LhMovers(
    available: true,
    at: last.at,
    minute: minute,
    baselineDays: 1,
    productBasis: progress != null && yesterdayRows.isNotEmpty ? 'yesterday' : 'none',
    early: early,
    overall: overall,
    products: List<LhProductMover>.unmodifiable(products),
    count: early ? 0 : (overall.flagged ? 1 : 0) + products.length,
    seriesMinutes: minutes,
    seriesMedian: baseSeries,
    seriesLow: baseSeries,
    seriesHigh: baseSeries,
    todayMinutes: [for (final p in intraday.today) p.minute],
    today: [for (final p in intraday.today) p.profit],
    simulated: true,
    formalFrom: '${tomorrow.year}-${two(tomorrow.month)}-${two(tomorrow.day)}',
    simBasis: 'snapshot',
  );
}

/// 没有分时快照时的粗估：今天截至现在的产品合计 vs 昨日全天 × 今天已过时间比例。
/// 今天 / 昨天的产品行有一边是空的就不估（返回不可用）。
LhMovers _simulateByTime(
  List<Map<String, dynamic>> todayRows,
  List<Map<String, dynamic>> yesterdayRows,
  DateTime today,
  int? nowMinute,
) {
  if (todayRows.isEmpty || yesterdayRows.isEmpty) return const LhMovers();
  final minute = (nowMinute ?? today.hour * 60 + today.minute).clamp(0, 1440).toInt();
  final f = minute / 1440;
  final now = _byName(todayRows);
  final y = _byName(yesterdayRows);
  final todayTotal = now.values.fold<double>(0, (a, b) => a + b);
  final yTotal = y.values.fold<double>(0, (a, b) => a + b);
  final base = yTotal * f;
  final early = f < _kSimEarlyProgress;
  final diff = todayTotal - base;
  final pct = base != 0 ? diff / base.abs() : 0.0;
  final overall = LhMoverOverall(
    today: todayTotal,
    baseline: base,
    diff: diff,
    pct: pct,
    flagged: !early && base != 0 && pct.abs() >= _kSimOverallPct && diff.abs() >= _kSimOverallAmount,
  );
  final products = <LhProductMover>[];
  if (!early) {
    for (final name in {...now.keys, ...y.keys}) {
      final m = lhClassifyProductMover(name, now[name] ?? 0, (y[name] ?? 0) * f);
      if (m != null) products.add(m);
    }
    products.sort((a, b) {
      final c = b.diff.abs().compareTo(a.diff.abs());
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    if (products.length > _kSimMaxProducts) {
      products.removeRange(_kSimMaxProducts, products.length);
    }
  }
  // 小图：基准按时间直线累到昨日全天，今天只有「0 点 → 此刻」两个点。
  final minutes = <int>[for (var g = 0; g <= 1440; g += _kSimStep) g];
  final baseSeries = [for (final g in minutes) yTotal * g / 1440];
  String two(int v) => v.toString().padLeft(2, '0');
  return LhMovers(
    available: true,
    at: '${two(minute ~/ 60)}:${two(minute % 60)}',
    minute: minute,
    baselineDays: 1,
    productBasis: 'yesterday',
    early: early,
    overall: overall,
    products: List<LhProductMover>.unmodifiable(products),
    count: early ? 0 : (overall.flagged ? 1 : 0) + products.length,
    seriesMinutes: minutes,
    seriesMedian: baseSeries,
    seriesLow: baseSeries,
    seriesHigh: baseSeries,
    todayMinutes: [0, minute],
    today: [0, todayTotal],
    simulated: true,
    simBasis: 'time',
  );
}


// ─────────────────────────────────────────────────────────────────────────────
// 示例（正式数据出来之前看效果用）：整体按今天真实利润推（慢 31%），
// 产品 / 项目 / 藏在产品里的项目是示例数；小卡与面板都标「示例 · 明日起真实」。
// ─────────────────────────────────────────────────────────────────────────────

/// 一天里利润累计的典型形状（0–1）：上午慢、午后快，晚上收平。
double _demoShape(int minute) {
  double logistic(double m) => 1 / (1 + math.exp(-(m - 780) / 170));
  final lo = logistic(0);
  final hi = logistic(1440);
  return ((logistic(minute.toDouble()) - lo) / (hi - lo)).clamp(0.0, 1.0).toDouble();
}

/// [today] 今天截至现在的真实利润（元），[minute] 现在是第几分钟，[now] 用来算「明天」。
LhMovers lhDemoMovers({required double today, required int minute, required DateTime now}) {
  final m = minute.clamp(60, 1440).toInt();
  final shape = math.max(0.05, _demoShape(m));
  final todayNow = today == 0 ? 50500.0 : today;
  final baselineNow = todayNow / 0.69; // 示例：比平常慢 31%
  final fullDay = baselineNow / shape;
  final minutes = <int>[for (var g = 0; g <= 1440; g += _kSimStep) g];
  final median = [for (final g in minutes) fullDay * _demoShape(g)];
  final todayMinutes = <int>[for (var g = 0; g < m; g += 60) g, m];
  final todaySeries = [for (final g in todayMinutes) todayNow * _demoShape(g) / shape];
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  String two(int v) => v.toString().padLeft(2, '0');
  const products = <LhProductMover>[
    LhProductMover(
      name: '运营商点播（积分）', kind: 'slower', actual: 6200, baseline: 11900, diff: -5700, pct: -0.48, cover: 0.93,
      projects: [
        LhProjectMover(name: '联通视频会员', actual: 2200, baseline: 6300, diff: -4100, pct: -0.65),
        LhProjectMover(name: '移动流量包', actual: 1800, baseline: 3000, diff: -1200, pct: -0.40),
      ],
    ),
    LhProductMover(
      name: '满减券（交易）', kind: 'turnLoss', actual: -1600, baseline: 2200, diff: -3800, pct: 0, cover: 1,
      projects: [
        LhProjectMover(name: '美团满减合作', actual: -1900, baseline: 1200, diff: -3100),
        LhProjectMover(name: '饿了么满减', actual: 300, baseline: 1000, diff: -700),
      ],
    ),
    LhProductMover(
      name: '中石化普惠现金券（交易）', kind: 'faster', actual: 9600, baseline: 5900, diff: 3700, pct: 0.62, cover: 0.95,
      projects: [
        LhProjectMover(name: '广东中石化普惠', actual: 6100, baseline: 3200, diff: 2900, pct: 0.91),
        LhProjectMover(name: '江苏中石化普惠', actual: 1700, baseline: 1100, diff: 600, pct: 0.55),
      ],
    ),
  ];
  const hidden = <LhHiddenProject>[
    LhHiddenProject(
      product: '中石油特惠现金券（交易）', name: '湖南中石油加油', kind: 'slower',
      actual: 6300, baseline: 17500, diff: -11200, pct: -0.64, productPct: -0.08,
    ),
  ];
  return LhMovers(
    available: true,
    at: '${two(m ~/ 60)}:${two(m % 60)}',
    minute: m,
    baselineDays: 7,
    productDays: 7,
    productBasis: 'snapshot',
    projectDays: 7,
    projectBasis: 'snapshot',
    overall: LhMoverOverall(
      today: todayNow,
      baseline: baselineNow,
      diff: todayNow - baselineNow,
      pct: -0.31,
      flagged: true,
    ),
    products: products,
    hiddenProjects: hidden,
    count: 1 + products.length + hidden.length,
    seriesMinutes: minutes,
    seriesMedian: median,
    seriesLow: [for (final v in median) v * 0.88],
    seriesHigh: [for (final v in median) v * 1.1],
    todayMinutes: todayMinutes,
    today: todaySeries,
    simulated: true,
    formalFrom: '${tomorrow.year}-${two(tomorrow.month)}-${two(tomorrow.day)}',
    simBasis: 'demo',
  );
}
