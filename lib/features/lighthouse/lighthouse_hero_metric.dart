/// Hero masthead metric resolution (shared by page + unit tests).
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'lighthouse_day_compare.dart';
import 'lighthouse_product_rules.dart';

export 'lighthouse_day_compare.dart';

/// Whether [key] should render as a percentage in the Hero masthead.
bool lighthouseHeroMetricIsRate(String key) =>
    key == 'rate' ||
    key == 'grossMargin' ||
    key == 'spreadRate' ||
    key == 'sharePct';

/// 人效人数格：达标 / 风险 / 合计，不能走金额「万」。
bool lighthouseHeroMetricIsCount(String key) =>
    key == 'peopleCount' || key == 'passCount' || key == 'riskCount';

/// 人效加权均分：一位小数 + 「分」，不是金额、也不是百分率。
bool lighthouseHeroMetricIsScore(String key) => key == 'avgScore';

/// 人数 / 分数的展示文本；金额和比率返回 null，交给页面自己的 `_fmtMoney`。
String? lighthouseHeroMetricPlainNumber(String key, double value) {
  if (lighthouseHeroMetricIsCount(key)) return value.round().toString();
  if (lighthouseHeroMetricIsScore(key)) return value.toStringAsFixed(1);
  return null;
}

/// 人数 / 分数的单位；金额和比率返回 null。
String? lighthouseHeroMetricPlainUnit(String key) {
  if (lighthouseHeroMetricIsCount(key)) return '人';
  if (lighthouseHeroMetricIsScore(key)) return '分';
  return null;
}

/// Shared compact Hero geometry for L1/L2/L3.
const int lighthouseCompactHeroKpiFlex = 3;
const int lighthouseCompactHeroTrendFlex = 7;

/// 给左侧 KPI（标签 + 大数 +「↓xx% vs 昨日」）留足高度，避免环比被裁切。
/// 2026-11-13 · 趋势图加高（原型 v2）：180 → 212，窄屏 216 → 248。读数改叠在图顶上，
/// 不再单独占一行，多出来的高度全给图。
const double lighthouseCompactHeroSparkHeight = 212;

/// 窄屏仍左右并排：走势图略加高，但不把「本日利润」整块挪到图上面。
const double lighthouseCompactHeroSparkHeightNarrow = 248;
const double lighthouseCompactHeroChartMaxHeightWide = 84;
const double lighthouseCompactHeroChartMaxHeightNarrow = 132;
const double lighthouseCompactHeroNarrowBreakpoint = 600;

bool lighthouseCompactHeroIsNarrow(double width) =>
    width < lighthouseCompactHeroNarrowBreakpoint;

double lighthouseCompactHeroSparkHeightFor(
  double width, {
  bool hasBiButton = false,
}) =>
    (lighthouseCompactHeroIsNarrow(width)
        ? lighthouseCompactHeroSparkHeightNarrow
        : lighthouseCompactHeroSparkHeight) +
    (hasBiButton ? lighthouseHeroBiButtonReserveHeight : 0);

/// 净TA 与产品 Hero 同一高度：项目 / 业务成本叠进总览图，不再垫分图。
/// 左侧再叠银行余额存量块时加高一截。块里有迷你走势和「vs 上月末」时，
/// 24px 不够，「本月净TA」的环比行会 BOTTOM OVERFLOW ~13px。
const double lighthouseNetTABankBalanceExtraHeight = 40;

/// L1 大数卡底「BI 视图」通栏底座高度。净TA 左侧已有银行余额时，
/// 这截不进原 40px extra，会 BOTTOM OVERFLOW ~31px。
const double lighthouseHeroBiButtonHeight = 32;
const double lighthouseHeroBiButtonReserveHeight = lighthouseHeroBiButtonHeight;

double lighthouseNetTAHeroSparkHeightFor(
  double width, {
  bool hasBankBalance = false,
  bool hasBiButton = false,
}) =>
    lighthouseCompactHeroSparkHeightFor(width) +
    (hasBankBalance ? lighthouseNetTABankBalanceExtraHeight : 0) +
    (hasBiButton ? lighthouseHeroBiButtonReserveHeight : 0);

double lighthouseCompactHeroChartMaxHeightFor(double width) =>
    lighthouseCompactHeroIsNarrow(width)
    ? lighthouseCompactHeroChartMaxHeightNarrow
    : lighthouseCompactHeroChartMaxHeightWide;

/// Hero §02 区块总高度（含走势卡 padding）。窄宽都是左右并排。
double lighthouseCompactHeroBlockHeightFor(double width) =>
    lighthouseCompactHeroSparkHeightFor(width) +
    lighthouseHeroChartCardPadding * 2;

// 指标格自己带了 2 的上下内边距（追溯方框用），格间距相应从 6 收到 2，
// 视觉上的行距还是 6。
// v2 · 格间距归 0、格子上下内边距 2→3：行距不变，去掉格与格之间点不中的缝。
const double lighthouseCompactHeroMetricGap = 0;
const bool lighthouseHeroUsesCategoryTint = false;
const bool lighthouseHeroUsesAccentRail = false;
const bool lighthouseHeroShowsEnglishKicker = false;
const bool lighthouseHeroUsesCardShadow = false;
const bool lighthouseHeroMetricUsesSansLabel = true;
const double lighthouseHeroCardRadius = 12;
const double lighthouseHeroCardGap = 8;
// 指标格自己带了 4 的左内边距，卡片这边从 8 收到 5，文字左缩进仍是 9。
const double lighthouseHeroCardPadding = 5;
const bool lighthouseHeroChartUsesCardSurface = true;
const double lighthouseHeroChartCardPadding = 8;
const bool lighthouseHeroSparkShowsAxes = false;
const bool lighthouseHeroSparkShowsGrid = false;
const bool lighthouseHeroSparkShowsAverage = false;
const bool lighthouseHeroSparkShowsEveryPeriodLabel = false;
const bool lighthouseHeroSparkShowsEveryValue = false;

String lighthouseHeroCompactPeriodLabel(String label) {
  final normalized = label.trim();
  final month = RegExp(r'^\d{4}[.-](\d{2})$').firstMatch(normalized);
  if (month != null) return '${month.group(1)}月';
  return normalized;
}

const double lighthouseHeroSectionIconSize = 18;
const lighthouseHeroSectionIconKeys = <String, String>{
  'scale': 'monitoring',
  'cost': 'receipt',
  'cash': 'wallet',
  'profit': 'trendingUp',
};

/// 「规模」语义色。hero 规模卡的 accent 和走势图的规模线族（核销主线 /
/// 销售细线 / 两者之间的带 / 月末预测虚线）共用它 —— 两处同色才能让
/// 「规模」在跨屏时是同一个东西，所以抽成一个常量，别再各写各的字面量。
const int lighthouseScaleAccentValue = 0xFF7565C7;

/// 走势图利润线。不能跟规模 accent 同紫族：规模带一铺，利润就溶进带里，
/// APP 一级/二级更窄，副行再一截断，利润数字也会一起消失。
const int lighthouseProfitAccentValue = 0xFFC45C26;

/// 走势图收入线。青 —— 由 #185FA5（冷蓝）换来。
///
/// 换的原因是量过的：蓝 #185FA5 与规模紫 #7565C7 在 OKLab 下正常视力色差只有
/// 12.3（安全线 15），红绿色觉下只有 6.6 —— 它们本来就是一个色团，五条线叠在
/// 一起时收入和规模根本分不开。换成青之后，紫/青/琥珀/橙 四色两两最差色差：
/// 正常视力 13.0、红绿色觉 8.4，紫青这一对提到 20.0。
///
/// 剩下那个 13.0 是「成本琥珀 ↔ 利润橙」—— 相邻色相，靠调深浅解决不了。它现在
/// 可接受，是因为 v16 的三种排版都不再把线叠在一起：每条线自己一格 / 一条带，
/// 身份由「位置 + 常驻名字和数字」承担，颜色只是辅助。真要把这一对也拉开，
/// 利润得挪到朱红 #D63F3F（四色全过线）—— 但中国金融色里红=涨，得先确认。
const int lighthouseRevenueAccentValue = 0xFF0E9384;

/// 走势图成本线。琥珀，对应利润恒等式「支出」，不能再跟规模同紫。
const int lighthouseCostAccentValue = 0xFF854F0B;

/// 净TA 业务成本线。钢蓝，与经营成本琥珀、项目成本橙分开。
const int lighthouseNetTABizCostAccentValue = 0xFF3B6E96;

/// 核销 / 销售几乎同量级，叠同一根 Y 会贴成一条线，所以各占一行、各自归一。
/// 收入 / 成本 / 利润量级接近，仍共用一格。
bool lighthouseHeroTrendIsScaleKey(String key) =>
    key == 'verifiedSales' || key == 'sales';

/// 规模每条单独一格；损益三条合为一格。
List<List<int>> lighthouseHeroTrendPaneIndexes(List<String> keys) {
  final scale = <int>[];
  final pnl = <int>[];
  for (var i = 0; i < keys.length; i++) {
    if (lighthouseHeroTrendIsScaleKey(keys[i])) {
      scale.add(i);
    } else {
      pnl.add(i);
    }
  }
  return [
    for (final i in scale) <int>[i],
    if (pnl.isNotEmpty) pnl,
  ];
}

/// 叠线的损益格多留高度；规模单行矮一档。
int lighthouseHeroTrendPaneFlex(int lineCount) => lineCount >= 3 ? 3 : 2;

/// 格内量级差得开时把下沿收到 0，让收入 / 成本 / 利润的高低有真实比例。
/// 核销和销售几乎贴在一起，不能收到 0，否则两条都会贴死在格顶。
bool lighthouseHeroPaneSnapsToZero({required double min, required double max}) {
  if (min < -1e-9 || max <= 1e-9) return false;
  return min < max * 0.5;
}

/// APP 窄屏图例必须换行；规模主线也在这一行，不再挂在「本期合计」旁边。
List<String> lighthouseTrendPnlLegendKeys({
  required bool hasProfit,
  required bool hasRevenue,
  required bool hasCost,
  required bool hasScaleAlt,
  bool hasScale = false,
  bool hasCostAlt = false,
  bool hasStock = false,
}) {
  return [
    if (hasScale) 'scale',
    if (hasStock) 'stock',
    if (hasProfit) 'profit',
    if (hasCostAlt) 'costAlt',
    if (hasRevenue) 'revenue',
    if (hasCost) 'cost',
    if (hasScaleAlt) 'scaleAlt',
  ];
}

// ══ v24 · 趋势区高度按内容算 ═══════════════════════════════════════════
//
//  旧版把图例当成固定 76px 的一块，走势图分剩下的高度。图例改成面板式
//  （一格一行、两列）之后，五六个指标要占三行 ≈ 120px，走势图被压到
//  五六十像素，线挤成一条缝 —— 手机上尤其明显。
//  现在图例高度按「行数 × 行高」实算，走势图有自己的下限；高度不够时
//  由这几个函数把 Hero 这一段撑开，而不是让图去让位。

/// 图例格行高 —— 必须和 `_trendLegendChip` 里那个 SizedBox 保持一致。
/// v25 · 压矮一档（30/34 → 26/28）：图例是一排读数不是六张卡，行高贴着
/// 文字走整块才像表；顺带把 Hero 还回去十几个像素。
double lighthouseTrendLegendRowHeightFor(double screenWidth) =>
    screenWidth < 430 ? 26 : 28;

/// 图例列数 —— 和图例 LayoutBuilder 里的规则保持一致。
int lighthouseTrendLegendColumnsFor(double legendWidth, int metricCount) =>
    metricCount <= 1 ? 1 : (legendWidth >= 460 ? 3 : 2);

int lighthouseTrendLegendRowCountFor(double legendWidth, int metricCount) {
  if (metricCount <= 0) return 0;
  final cols = lighthouseTrendLegendColumnsFor(legendWidth, metricCount);
  return (metricCount + cols - 1) ~/ cols;
}

/// 图例头一行（期间字 / 显示全部）+ 头与面板的间距 + 面板上下内边距。
const double lighthouseTrendLegendChromeHeight = 26;

/// 图例整块高度（含头一行）。
double lighthouseTrendLegendHeightFor({
  required double screenWidth,
  required double legendWidth,
  required int metricCount,
}) {
  final rows = lighthouseTrendLegendRowCountFor(legendWidth, metricCount);
  if (rows <= 0) return 14;
  return lighthouseTrendLegendChromeHeight +
      rows * lighthouseTrendLegendRowHeightFor(screenWidth) +
      (rows - 1) * lighthouseLedgerSummaryRowDividerHeight;
}

/// 月末预测条（一行：金额 + 概率 + 报告）。
/// v2 三行 → 两行（76 → 48）；v3 去掉盒子收成一行说明（48 → 20），
/// 区间改由图上预测点的须线表达。
const double lighthouseTrendForecastStripHeight = 20;

/// 图例 / 预测条与下一块之间的间距，以及图上方的间距。
const double lighthouseTrendBlockGap = 7;
const double lighthouseTrendChartTopGap = 10;

/// 横轴标签行 + 它与图之间的间距。
const double lighthouseTrendAxisLabelHeight = 18;

/// 走势图下限：再矮线就没有形状了，手机上尤其看不出走向。
const double lighthouseTrendChartMinHeight = 104;

/// 走势图以外的部分一共占多高（图例 + 预测条 + 横轴 + 各段间距）。
double lighthouseHeroTrendReservedHeightFor({
  required double screenWidth,
  required double legendWidth,
  required int metricCount,
  required bool hasForecastStrip,
}) =>
    lighthouseTrendLegendHeightFor(
      screenWidth: screenWidth,
      legendWidth: legendWidth,
      metricCount: metricCount,
    ) +
    (hasForecastStrip
        ? lighthouseTrendBlockGap + lighthouseTrendForecastStripHeight
        : 0) +
    lighthouseTrendChartTopGap +
    lighthouseTrendAxisLabelHeight;

/// 趋势区至少要这么高，走势图才能拿到 [lighthouseTrendChartMinHeight]。
double lighthouseHeroTrendSectionMinHeightFor({
  required double screenWidth,
  required double legendWidth,
  required int metricCount,
  required bool hasForecastStrip,
}) =>
    lighthouseHeroTrendReservedHeightFor(
      screenWidth: screenWidth,
      legendWidth: legendWidth,
      metricCount: metricCount,
      hasForecastStrip: hasForecastStrip,
    ) +
    lighthouseTrendChartMinHeight;

/// 「本期合计」旁边不再挂主指标大数，所有指标只走下方小图例。
const bool lighthouseTrendShowsHeroMetricBesideStatus = false;

/// 环比默认折到第二行；第一行只放名称 + 金额，避免跟环比抢宽度。
const bool lighthouseTrendLegendMomOnSecondLine = true;

/// 手机窄宽时图例按此最小宽度换行，保证「核销规模 463.1万」和环比都能看见。
const double lighthouseTrendLegendMinChipWidth = 78;

const double lighthouseTrendLegendAllSlotWidth = 28;

/// 图例环比文案自身约占宽度；不再跟金额挤在同一列。
const double lighthouseTrendLegendMomWidth = 48;

bool lighthouseTrendLegendShouldWrap({
  required double width,
  required int metricCount,
  bool showAll = false,
}) {
  if (metricCount <= 0) return false;
  final need =
      (showAll ? lighthouseTrendLegendAllSlotWidth : 0) +
      metricCount * lighthouseTrendLegendMinChipWidth;
  return width + 1e-6 < need;
}

/// Hero 点选月份 / 日时仍然算环比：月对前一月（6 月对 5 月），日对上月同日（11.02 对 10.02）。
/// 只有显式打开 [suppressPointMom] 才关掉——默认关上。
const bool lighthouseHeroSuppressPointMom = false;

/// 点选某一期时的对照文案，跟走势粒度走。
/// 日线是「上月同日」；自定义区间的日格仍是相邻一天（区间本身对的是上期）。
String lighthouseHeroPointVsLabel(String? granularity, {String? period}) {
  final p = (period ?? '').trim().toLowerCase();
  switch ((granularity ?? '').trim().toLowerCase()) {
    case 'daily':
      return p == 'custom' ? 'vs 上日' : lighthouseDayCompareLabel;
    case 'weekly':
      return 'vs 上周';
    case 'quarterly':
      return 'vs 上季';
    case 'yearly':
      return 'vs 上年';
    case 'monthly':
    case 'mom':
      return 'vs 上月';
  }
  switch (p) {
    case 'day':
      return lighthouseDayCompareLabel;
    case 'custom':
      return 'vs 上日';
    case 'week':
      return 'vs 上周';
    case 'quarter':
      return 'vs 上季';
    case 'year':
      return 'vs 上年';
    default:
      return 'vs 上月';
  }
}

/// 未走完的最后一点仍用后端同期窗口，不要拿 MTD 去对上期整期。
bool lighthouseHeroPointUsesAlignedPeriodDelta({
  required bool partialPeriod,
  required int selectedIndex,
  required int seriesLength,
}) => partialPeriod && seriesLength > 0 && selectedIndex == seriesLength - 1;

/// 环比：未点选用后端本期值；点选某一期用该点对前一点（2月对1月）。
/// 点在未走完的最后一期时仍用后端同期值，避免 MTD 去对上期整期。
///
/// [asPercentagePoints]：毛利率 / ROI 这类率，相邻点差是 pp，不是相对涨幅。
/// [compareIndexOf]：点选第 i 格时拿哪一格比。日线传「上月同日」那一格
///（[lighthouseSameDayPrevMonthIndex]），返回 null = 没有可比的格子、不出环比；
/// 不传就是前一格。
double? lighthouseTrendMomPct({
  required double? periodDeltaPct,
  required bool partialPeriod,
  required List<double> series,
  int? selectedIndex,
  bool suppressPointMom = false,
  bool asPercentagePoints = false,
  int? Function(int index)? compareIndexOf,
}) {
  double? cap(double? pct) {
    if (pct == null || asPercentagePoints) return pct;
    return lighthouseDeltaPctShown(pct) ? pct : null;
  }

  if (selectedIndex != null) {
    if (suppressPointMom) return null;
    if (lighthouseHeroPointUsesAlignedPeriodDelta(
      partialPeriod: partialPeriod,
      selectedIndex: selectedIndex,
      seriesLength: series.length,
    )) {
      return cap(periodDeltaPct);
    }
    if (selectedIndex < 0 || selectedIndex >= series.length) return null;
    final j = compareIndexOf != null
        ? compareIndexOf(selectedIndex)
        : selectedIndex - 1;
    if (j == null || j < 0 || j >= series.length || j == selectedIndex) {
      return null;
    }
    final prev = series[j];
    final cur = series[selectedIndex];
    if (asPercentagePoints) {
      final pp = cur - prev;
      if (pp.abs() <= 1e-9) return null;
      return pp;
    }
    if (prev.abs() <= 1e-6) return null;
    return cap((cur - prev) / prev.abs() * 100);
  }
  // 本期环比只认服务端的同期窗口，不能用走势末两点补数。
  return cap(periodDeltaPct);
}

/// 图例环比文案：箭头表达方向，数字用绝对值，避免「↓ -12%」。
/// 固定 1 位小数，四项列宽才齐。
String lighthouseTrendMomLabel(double pct) {
  return '${pct >= 0 ? '↑' : '↓'} ${pct.abs().toStringAsFixed(1)}%';
}

/// `_TrendChart` 序列在 `available` 里的下标。
/// [revenue, cost, profit, scale, scaleAlt, costAlt, stock]
const lighthouseTrendSeriesKeys = <String>[
  'revenue',
  'cost',
  'profit',
  'scale',
  'scaleAlt',
  'costAlt',
  'stock',
];

/// 「亏绿赚红」只作用在利润那一条线上 —— 收入 / 成本 / 规模不是赚亏，
/// 全画成红绿只会让整屏失去重点。2 就是 lighthouseTrendSeriesKeys 里的 profit。
const lighthouseTrendProfitIndex = 2;

/// 这段区间要不要按零轴分色：主线得是利润线，且真的跨过 0。
/// 全期在赚或全期在亏时不分色 —— 整条线一个颜色已经说清楚了，
/// 零轴贴在边上做参照即可。
bool lighthouseTrendSignSplit({
  required int heroIndex,
  required double min,
  required double max,
}) => heroIndex == lighthouseTrendProfitIndex && min < -1e-9 && max > 1e-9;

/// 一个值该用赚色还是亏色。0 算赚（不亏就是没亏）。
bool lighthouseTrendValueEarns(double v) => v >= 0;

/// 点图例：再点当前项（或点「全部」）恢复全显；点另一项只留该项。
String? lighthouseTrendSoloAfterTap(String? current, String tapped) {
  if (tapped.isEmpty) return null;
  return current == tapped ? null : tapped;
}

/// 应用 solo 后的可见性，长度恒为 7。solo 指向没有数据的项时回到默认主线。
///
/// 五条各自归一化叠在一张图里，纵轴根本不是同一个：交叉点和相对高低都不表示
/// 任何事，更要命的是**波动被伪造** —— 每条都拉满整个图高，成本环比 +1.4%
/// 在图上和翻倍一样起伏剧烈。那不是「看不清」，是「看错」。
///
/// 100pt 高、300pt 宽的卡里也放不下五条可读的线。所以默认只画主线，其余四条
/// 退成图例里的数字，点图例换线 —— 「一条走势 + 四个数」的信息量比
/// 「五条不可比的线」高。
///
/// 一次只画当前主指标。其余指标仍保留在图例中，点击后切换为主线。
///
/// 核销与销售虽然同单位，但量级可能相差数倍；共轴双线会把较小的一条压成近似
/// 水平线。单线各用自己的真实值域，既保留趋势可读性，也不伪造两条线的高低。
const bool lighthouseTrendDrawsSingleLine = true;

/// 点图例后只画选中指标；完整数据入口仍留在图例数字中。
const bool lighthouseTrendSoloKeepsContext = false;

/// 非焦点内容的统一淡化度 —— 走势上下文线、未选中的指标格共用同一个值。
///
///   淡化在全页必须是同一种语言：一处 0.34、一处 0.5、一处换个颜色，
///   读者就得为每个区域重新学一遍「什么叫没被选中」。
const double lighthouseHeroContextOpacity = 0.45;

/// 「哪几条有数据」。图例的可点性看这个，不受单线规则影响 ——
/// 没画在图上不等于点不了，恰恰相反：点它就是为了把它换上去。
List<bool> lighthouseTrendBaseFlags({
  required bool hasRevenue,
  required bool hasCost,
  required bool hasProfit,
  required bool hasScale,
  required bool hasScaleAlt,
  bool hasCostAlt = false,
  bool hasStock = false,
}) => <bool>[
  hasRevenue,
  hasCost,
  hasProfit,
  hasScale,
  hasScaleAlt,
  hasCostAlt,
  hasStock,
];

List<bool> lighthouseTrendVisibleFlags({
  required bool hasRevenue,
  required bool hasCost,
  required bool hasProfit,
  required bool hasScale,
  required bool hasScaleAlt,
  bool hasCostAlt = false,
  bool hasStock = false,
  String? soloKey,
  bool pairScale = false,
}) {
  final base = lighthouseTrendBaseFlags(
    hasRevenue: hasRevenue,
    hasCost: hasCost,
    hasProfit: hasProfit,
    hasScale: hasScale,
    hasScaleAlt: hasScaleAlt,
    hasCostAlt: hasCostAlt,
    hasStock: hasStock,
  );
  final n = lighthouseTrendSeriesKeys.length;
  final i = soloKey == null || soloKey.isEmpty
      ? -1
      : lighthouseTrendSeriesKeys.indexOf(soloKey);
  final soloValid = i >= 0 && i < base.length && base[i];
  if (soloValid) {
    // 保留全部基线，只是强调色改判给 solo 那条（见 lighthouseTrendSoloKeepsContext）。
    if (lighthouseTrendSoloKeepsContext) return base;
    return <bool>[for (var k = 0; k < n; k++) k == i];
  }
  if (!lighthouseTrendDrawsSingleLine) return base;
  final hero = lighthouseTrendHeroIndex(base);
  // 核销 + 销售共用真轴，两条一起画才看得出未核销差额。
  final keepsPair = pairScale && (hero == 3 || hero == 4) && base[3] && base[4];
  return <bool>[
    for (var k = 0; k < n; k++) keepsPair ? (k == 3 || k == 4) : k == hero,
  ];
}

/// 粗线 / 填充 / MAX·MIN 跟哪条走：规模在场时归规模，否则第一条可见的
/// 规模副线 / 利润 / 收入 / 成本。银行余额是存量，不当主线。
int lighthouseTrendHeroIndex(List<bool> available) {
  const order = <int>[3, 4, 2, 0, 1, 5, 6];
  for (final i in order) {
    if (i < available.length && available[i]) return i;
  }
  return 2;
}

/// 环比上色的门槛（百分点 / 百分比，取绝对值）。
///
/// 一屏十几个 ↓ 全部上色时，绿色退化成一层均匀纹理而不是信息：核销额 −52.3%
/// 和 −27% 长得一样重，该跳出来的没跳出来。只给越过这条线的上色，剩下的走灰，
/// 让「掉得狠」这件事重新变成视觉事件。
///
/// 30 不是拍脑袋：日环比在这门生意里 ±30% 以内是常态波动，越过就值得问一句。
const double lighthouseDeltaLoudThreshold = 30;

/// 主 Hero 走势图的末点是不是「本期」本身。
///
/// 点日视图里走势按天排、最后一点就是选中的那一天 = 本期；点它得到的数
/// 和本期一模一样，却要多出一颗「回本期」再点一下才能退出 —— 所以点日
/// 视图下点末点直接视为本期。周/月/季/年的末点只是「今天这一天」，跟整期
/// 合计不是一个数，仍然进点选态。自定义区间不按这个规则。
bool lighthouseHeroLastPointIsPeriod(
  String period, {
  bool isCustomRange = false,
}) => period == 'day' && !isCustomRange;

bool lighthouseDeltaIsLoud(double pct) =>
    pct.abs() >= lighthouseDeltaLoudThreshold;

/// 环比绝对值超过这个数，默认不画在灯塔上。
///
/// 上千的百分比多半是上期基数太小，或两期口径对不齐，跟真涨跌挤在一起
/// 会把整块读数带偏。500% 仍显示，超过才收起。率的百分点差不走这条。
const double lighthouseDeltaMaxShownPct = 500;

bool lighthouseDeltaPctShown(double? pct, {bool isRate = false}) {
  if (pct == null || !pct.isFinite) return false;
  if (isRate) return true;
  return pct.abs() <= lighthouseDeltaMaxShownPct;
}

/// 主 Hero 的涨跌上色门槛（2026-10 去杂）：默认一律走灰，
/// 只有越过 ±20% 才上红绿；利润 / 核销是看盘的两个主数，涨跌永远上色。
const double lighthouseHeroDeltaLoudThreshold = 20;
const Set<String> lighthouseHeroKeyDeltaMetrics = {'profit', 'verifiedSales'};

bool lighthouseHeroDeltaIsLoud(String key, double pct) =>
    lighthouseHeroKeyDeltaMetrics.contains(key)
    ? pct != 0
    : pct.abs() >= lighthouseHeroDeltaLoudThreshold;

/// 上下文线白名单：主线之外还画哪几条。
///
/// v16 起主 Hero 图不再把上下文线画在主图里（利润下沉到小柱层，见
/// [lighthouseTrendLaneIndex]），这个函数只留作口径说明和回退开关。
///
/// 序列下标同 lighthouseTrendSeriesKeys：0 收入 / 1 成本 / 2 利润 /
/// 3 规模 / 4 规模族另一条 / 5 成本另一条 / 6 存量。
///
/// 默认只留两条。留 4（规模族另一条）是因为它和主线同族、共用一根 Y，
/// 在图上是「销售 − 核销」那条差额带的上缘 —— 那是真的可比。留 2（利润）
/// 是给规模一个利润侧的参照。其余的各自归一、互不可比、也认不出是哪条，
/// 画上去只是墨：实测四条灰线的墨量是主线的两倍，背景比主体还响。
///
/// 撤掉的那几条没有消失 —— 点图例把它 solo 成主线，它就有自己的轴、
/// 自己的 fill 和 MAX/MIN 读数。想让四条灰线全回来，把这里改成 `=> true`。
bool lighthouseHeroTrendDrawsContextLine(int seriesIndex) =>
    seriesIndex == 2 || seriesIndex == 4;

/// 趋势图不再让两条规模线共用 Y 轴。
///
/// 即使标签是核销 / 销售，也可能出现 55 万对 278 万；共轴会把较小主线压平。
/// 图例仍可切换两项，但画布一次只显示一条、各用自己的值域。
bool lighthouseTrendShareScaleRange({
  required String scaleLabel,
  required String scaleAltLabel,
}) => false;

/// 月末预测只负责虚线终点和进度胶囊，不参与历史走势的 Y 值域。
///
/// 预测常是当前已发生额的数倍；纳入值域会把所有已完成月份压成水平线。
const bool lighthouseTrendForecastExpandsRange = false;

/// 单条走势自己的值域：留出足够上下边距，避免短序列的峰谷被放大成断崖。
const double lighthouseTrendRangePaddingFraction = 0.14;

/// 紧凑 Hero 不常驻 MAX/MIN 贴纸；极值小圈与点选读数已经足够。
const bool lighthouseCompactHeroShowsExtremeLabels = false;

({double min, double max}) lighthouseTrendSeriesRange(List<double> values) {
  if (values.isEmpty) return (min: 0.0, max: 1.0);
  var mn = values.first;
  var mx = values.first;
  for (final v in values) {
    if (v < mn) mn = v;
    if (v > mx) mx = v;
  }
  final span = mx - mn;
  if (span.abs() < 1e-9) {
    final pad = mx.abs() * 0.1;
    final floor = pad < 1e-9 ? 1.0 : pad;
    return (min: mn - floor, max: mx + floor);
  }
  final pad = span * lighthouseTrendRangePaddingFraction;
  return (min: mn - pad, max: mx + pad);
}

/// 四个分区色 —— 跑过对比度 / 色盲分离校验。
///
/// 旧的现金流紫 0xFF7B5CD8 和利润蓝 0xFF5C6FB5 正常视力下只差 ΔE 8.7（门槛
/// 15），当 14px 图标片时没人计较，铺成彩带就是两条分不开的带子。
/// 换成紫 / 琥珀 / 绿 / 品红这一组，和资金池面板同一套色系。
///
/// 绿只给现金流：这个 App 里涨红跌绿，绿是状态色，给规模或利润会和它们格子里
/// 那一片 ↓ 环比抢同一个含义；现金流只有一个指标，且「现金 = 绿」是通识。
const lighthouseHeroSectionAccentValues = <String, int>{
  'scale': 0xFF7B5CD8,
  'cost': 0xFFC4791C,
  'cash': 0xFF1E9E72,
  'profit': 0xFFB8478F,
};

/// 分区靠整卡淡色底区分，不用彩带 —— 2.5px 的一道杠又细又硬，
/// 四张卡顶上四条不同颜色的线，看着像贴了四条胶带。
const bool lighthouseHeroShowsSectionBand = false;
const double lighthouseHeroSectionBandHeight = 0;

int lighthouseHeroSectionBandAlpha({required bool tracing}) =>
    tracing ? 55 : 255;

/// 标题 chip 底色 —— 试过「颜色只给标题一小块」，最后选了整卡淡底，
/// 这套值留着备用，当前不接。
const lighthouseHeroSectionChipValues = <String, int>{
  'scale': 0xFFEAE3FA,
  'cost': 0xFFF6EADA,
  'cash': 0xFFDDF0E7,
  'profit': 0xFFF7E5F0,
};

/// 分区卡底色 —— 整张卡吃一层淡色，颜色铺满才有分组感。
///
/// 查表取固定值，不用 accent.withAlpha：透明度叠色压在白底上会掉彩度，
/// 四张卡会一起发灰，那正是「淡」和「脏」的区别。
// 底色只到「能看出这是一组」为止，不到「这是一块彩色」。
//
// 原来四块底色是同一个量级的色块，四个色相（紫 / 琥珀 / 绿 / 品红）在一屏里
// 同时占大面积、饱和度又接近，眼睛找不到落点。更要命的是颜色的重量压在背景上，
// 而信息在前景那些深色小字里 —— 屏幕上最响的东西恰好是最不带信息的东西。
//
// 现在饱和度压掉约一半，分组交给标题那颗 18px 色块和 0.8px 的边去做，
// 颜色预算让给数字本身。想找回原来的浓度，把这张表换回上一版即可。
const lighthouseHeroSectionTintValues = <String, int>{
  'scale': 0xFFFAF8FE,
  'cost': 0xFFFDFAF4,
  'cash': 0xFFF4FAF7,
  'profit': 0xFFFDF7FA,
};

const lighthouseHeroSectionEdgeValues = <String, int>{
  'scale': 0xFFDCD1F5,
  'cost': 0xFFEDDCC2,
  'cash': 0xFFC6E7D9,
  'profit': 0xFFEFD2E4,
};

const lighthouseHeroSectionTitleValues = <String, int>{
  'scale': 0xFF5B3FB0,
  'cost': 0xFF8F550F,
  'cash': 0xFF146B4E,
  'profit': 0xFF8E3169,
};

const bool lighthouseHeroShowsSectionAccentDash = false;

/// 规模 / 成本 / 利润 / 经营性净现金流 四块分区卡，和上面大数卡、走势卡
/// 用同一张白紫纸（0xFFFFFDFF + heroEdge 发丝边）。
///
/// 四种淡色底 + 四种色边放在雾紫 Hero 壳里，上半截是一套「紫框白卡」，
/// 下半截突然变成四块彩纸，读起来像两个页面拼在一起。分组不再靠底色，
/// 交给标题胶囊里那颗分区色图标 —— 和大数卡「2026.07」胶囊同一个写法。
/// 关掉即回到淡色底版。
const bool lighthouseHeroSectionUsesHeroSurface = true;

/// v23 · 主 Hero「产品汇总」与下方账本（产品 tab）同一套皮。
///
/// 旧版 Hero 是雾紫画布 + 白紫纸小卡 + 轻紫发丝边，左右各留 12；账本是白卡 +
/// 淡紫边、左右 22。统一成账本那套：
///   · 外壳：白底、账本面板同色同粗的边、同圆角同投影、左右同 22
///   · 大数卡 / 走势卡 / 规模 / 成本：中性灰面板
///   · 利润 / 经营性净现金流：淡蓝「结果」面板（跟账本右列一个色）
///   · 面板内格与格之间：内缩发丝线
/// 关掉即回到雾紫 Hero。
const bool lighthouseHeroMatchesLedgerCard = true;

/// 与账本外框同一条左沿。
/// 2026-10 · 试过 22 → 12（跟 PK 页同宽），整体太宽，改回 22。
const double lighthouseHeroShellMarginH = 22;

/// 一级主页底色：比白卡深一档的淡灰紫（跟 PK 页 #F6F5F9 同族、再沉一点），
/// 白卡 + 淡紫细边才浮得出来；原来的暖白 bgApp 跟白卡几乎一个色。
const Color lighthouseMainPageBg = Color(0xFFF3F1F7);
const double lighthouseHeroShellPaddingH = 12;

/// v23.1 · 面板浅边。灰面板（#F7F6FA）压在白壳上只差一点明度，
/// 没有边时规模 / 成本 / 利润三块像一片糊在一起的灰 —— 补一圈比底色
/// 深一档的发丝边把块框出来，但不回到旧版那种紫框白卡的重量。
const int lighthouseHeroPanelNeutralEdgeValue = 0xFFE7E3EF;

/// 蓝面板的边：同一支蓝，比底色（alpha 24）深一档。
const int lighthouseHeroPanelResultEdgeAlpha = 58;
const double lighthouseHeroPanelEdgeWidth = 0.8;

/// v23.2 · 蓝面板上的分区标题胶囊（利润 / 经营性净现金流）。
/// 图标片用结果蓝 [lighthouseLedgerResultBlockAccentValue]；胶囊比面板底色
/// 深一档的实色淡蓝；标题字用同色相的深蓝，保证对比度。
const int lighthouseHeroResultSectionChipValue = 0xFFEAE4F8;
const int lighthouseHeroResultSectionTitleValue = 0xFF5A458F;

/// 2026-10-21 · 大数卡一律走中性灰紫面板（#F7F6FA + 浅边），不再因为
/// 大数是利润就整块换成结果色 —— 翻到「资金与资产」或切到别的指标时
/// 卡片底色跟着跳，看着像换了一张卡。想恢复：改回 true。
const bool lighthouseHeroKpiUsesResultTint = false;

/// v23.3 · 分区标题「轻」版（方案 A）：线条图标 + 深灰字，去掉彩色胶囊。
/// 关掉即回到彩色胶囊（v23.2 的蓝色系仍生效）。
const bool lighthouseHeroSectionUsesQuietTitle = true;

/// 规模 / 成本标题图标的中性灰紫。利润 / 现金流用结果蓝。
const int lighthouseHeroQuietSectionIconValue = 0xFF8A84A0;
const bool lighthouseHeroMastheadLabelAboveNumber = true;
const double lighthouseHeroMastheadLabelFontSize = 11;
const double lighthouseHeroMastheadLabelIconSize = 18;
const double lighthouseHeroMastheadLabelRadius = 8;
const double lighthouseHeroGroupTitleFontSize = 10;

/// 2026-11-13 · 主 Hero 大数卡上的口径胶囊（「今日盈利」）放大、加粗，要醒目。
/// 只管主 Hero；BI 视图、收起摘要仍用上面 11 / 18 那组。
const double lighthouseHeroMastheadTitleFontSize = 15;
const double lighthouseHeroMastheadTitleIconSize = 24;
const double lighthouseHeroMastheadTitleGlyphSize = 15;
/// 2026-10-21 · 29 → 32：对齐改版原型（大数卡翻页后只放大数 + 环比 + 迷你柱）。
/// 2026-11-13 · 32 → 36：近 7 日迷你柱去掉、标题改成纯文字（方案 A），大数做主角。
const double lighthouseHeroMastheadFontSize = 36;

/// 大数按卡宽收：手机上大数卡只有 ~100px，36 号「13.35万」的「万」会被挤出去。
/// 150px 以上用满 36，再窄按比例缩，最小 26。
double lighthouseHeroMastheadFontSizeFor(double width) {
  if (!width.isFinite || width >= 150) return lighthouseHeroMastheadFontSize;
  return (lighthouseHeroMastheadFontSize * width / 150).clamp(26.0, lighthouseHeroMastheadFontSize);
}

/// 主 Hero 右卡用新走势卡（多线叠画 + 资金模式），见 lighthouse_hero_chart.dart。
/// 改回 false 退回原来的 _TrendChart（带历史拖动 / 月末预测）。
const bool lighthouseHeroUsesTrendCard = true;

/// 资金与资产的明细放进主 Hero 右卡「构成」，不再在 Hero 下面展开一块。
const bool lighthouseHeroFundsInHero = true;
const double lighthouseHeroMetricValueFontSize = 13;
const double lighthouseHeroMetricLabelFontSize = 9;
const double lighthouseHeroMetricDeltaFontSize = 8;

/// 主 Hero 指标格自己的标签 / 环比字号（BI 视图仍用上面两档）。
/// 9px 标签、8px 环比在手机上要凑近才读得清，各抬 1 档；
/// 数字仍是 13，格子宽度不变，长数字靠 LhScrollText 兜底。
const double lighthouseHeroCellLabelFontSize = 10;
const double lighthouseHeroCellDeltaFontSize = 9;

/// 大数卡底部「预收净增」（本期流量）：浅紫胶囊标签 + 两行。
///
///     [预收净增]        ↓562%
///     −104.4万
///
/// 为什么不是一行：Hero 里 KPI 卡只占 3/10 栏，手机上算下来 85~90 宽，
/// 胶囊 + 值 + 环比一行要 130+，塞不进去。之前那版两行（标签 10.5 / 值 13.5 /
/// 环比 10）看着「怪」，是因为一块里叠了三档字号、值还比下方按钮重；
/// 现在标签降成胶囊（10.5 / w700，仍与「资金与资产」同档），值收 12，
/// 三档压成两档半，卡底只剩数值一个焦点。
///
/// **字号不跟卡宽缩放**：这是手机 app，卡宽本来就是定死的，按比例缩只会
/// 越缩越挤。排不下就拆行，不缩字。
///
/// 高度 ≈ 胶囊 15.5 + 2 + 值 12 ≈ 29.5，上面的大数块是
/// Expanded + FittedBox(scaleDown)，多出来的高度它自己吃掉，不动 trendSectionH。
const double lighthouseHeroPrepaidLabelFontSize = 10.5;
const double lighthouseHeroPrepaidValueFontSize = 12;
const double lighthouseHeroPrepaidDeltaFontSize = 9.5;

/// 胶囊：横向 6 / 纵向 2.5，圆角 6 —— 比「资金与资产」按钮的圆角 9 更紧，
/// 它是标记，不是可以单独点的控件。
const double lighthouseHeroPrepaidChipPadH = 6;
const double lighthouseHeroPrepaidChipPadV = 2.5;
const double lighthouseHeroPrepaidChipRadius = 6;

/// 胶囊行与数值行之间那 2px：10.5 与 12 两行贴着会糊成一块。
const double lighthouseHeroPrepaidLineGap = 2;

/// 整块上下留白：两行加起来约 29.5，点击热区再靠这 3px 撑一点。
const double lighthouseHeroPrepaidRowPadV = 3;

/// 拍平格：金额和环比同一行、挨在一起左对齐，按字母基线对齐。
///
/// 宽栏里不要用 tight [Flexible] 把环比甩到栏尾；环比字号比金额小，
/// 也不要用 [CrossAxisAlignment.end] 把百分比沉到数字底下。
class LighthouseHeroFlatValueDeltaRow extends StatelessWidget {
  const LighthouseHeroFlatValueDeltaRow({
    super.key,
    required this.value,
    required this.delta,
    this.gap = 8,
  });

  final Widget value;
  final Widget delta;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(fit: FlexFit.loose, child: value),
        Padding(
          padding: EdgeInsets.only(left: gap),
          child: delta,
        ),
      ],
    );
  }
}

/// 期间条关掉常驻氛围动效，只留有反馈意义的滑块 / 涟漪 / 切换流光。
const bool lighthousePeriodAmbientMotion = false;

/// 期间条选中胶囊写具体期（本月 / 上周 / 7月），不只写粒度「月」。
const bool lighthousePeriodPillShowsInstance = true;

/// 主 Hero 大数标签在「聚焦某个指标」时挂一个 ×，一点回到默认口径。
const bool lighthouseHeroMastheadShowsFocusExit = true;

/// 切期间时已有数据：不整页盖白，旧内容压淡 + 期间条下细进度条。
const bool lighthouseSoftReloadKeepsContent = true;
const int lighthouseHeroScaleColumnFlex = 10;
const int lighthouseHeroCostColumnFlex = 14;
const int lighthouseHeroResultColumnFlex = 15;

/// v18 · 展开箭头下移到冻结列最后一行（毛利率行）。
/// 它和名称行的穿透箭头 › 之间隔着「分类」「占比/走势」两整行，
/// 视觉与热区都彻底分离，不再需要靠 Transform 偏移来躲。
const double lighthouseLedgerExpandArrowVerticalOffset = 3;
const double lighthouseLedgerExpandArrowLayoutHeight = 14;
const bool lighthouseChannelDetailIncludesProvince = false;
const bool lighthouseChannelRootIncludesProvinceFilter = false;

/// Three Y-axis ticks used by the compact Hero chart.
List<double> lighthouseHeroAxisTicks(List<double> values) {
  if (values.isEmpty) return const <double>[0, 0.5, 1];
  var minValue = values.first;
  var maxValue = values.first;
  for (final value in values.skip(1)) {
    if (value < minValue) minValue = value;
    if (value > maxValue) maxValue = value;
  }
  if ((maxValue - minValue).abs() < 1e-9) {
    final proportional = minValue.abs() * 0.1;
    final padding = proportional > 1 ? proportional : 1.0;
    minValue -= padding;
    maxValue += padding;
  }
  return <double>[minValue, (minValue + maxValue) / 2, maxValue];
}

class LighthouseHeroVerticalSection {
  const LighthouseHeroVerticalSection(this.key, this.title, this.metricKeys);

  final String key;
  final String title;
  final List<String> metricKeys;
}

const lighthouseHeroVerticalSections = <LighthouseHeroVerticalSection>[
  LighthouseHeroVerticalSection('scale', '规模', [
    'sales',
    'verifiedSales',
    'gmv',
  ]),
  LighthouseHeroVerticalSection('cost', '成本', [
    'totalCost',
    'projectCost',
    'cost',
  ]),
  LighthouseHeroVerticalSection('cash', '经营性净现金流', ['prepaid']),
  LighthouseHeroVerticalSection('profit', '利润', [
    'profit',
    'netProfit',
    'revenue',
    'spread',
    'grossMargin',
    'rate',
  ]),
];

const lighthouseHeroColumnSectionKeys = <List<String>>[
  ['scale'],
  ['cost'],
  ['profit'],
];

/// 点 Hero 格子不再出公式面板；走势图用与账本总图同一套 `_TrendChart`。
const bool lighthouseHeroShowsMetricFormulas = false;

/// 主 Hero 底部「成本合计 = 项目成本 + 业务成本 …」口径条。关掉，只留格子和走势。
const bool lighthouseHeroShowsFormulaBar = false;

/// 2026-11-23 · 主 Hero 的「规模 / 成本 / 利润」走经营概览 v2
/// （原型 docs/lighthouse_overview_rail_prototype.html）；关掉回到原来的三栏。
const bool lighthouseOverviewRailV2Enabled = true;

/// 底下不再堆每条指标一张图；点格子只改顶部那一张。
const bool lighthouseHeroShowsAllMetricTrends = false;

/// 顶部总图上的叠线：核销 / 销售 / 收入 / 成本合计 / 利润 / GMV。
/// 主 Hero 与账本 GMV 走 costAlt 槽；净TA 的 costAlt 是业务成本，
/// 必须带 [hasGmv] 才把 gmv 映射过去。
/// 点这些格子 = 总图里只留这一条；点其他格子 = 整张图换成该指标。
const Set<String> lighthouseHeroOverlayMetricKeys = <String>{
  'sales',
  'verifiedSales',
  'gmv',
  'revenue',
  'totalCost',
  'costTotal',
  'profit',
};

bool lighthouseHeroMetricIsOverlay(String key) =>
    lighthouseHeroOverlayMetricKeys.contains(key);

/// 点同一格回到总图；点另一格切到那一项。
String? lighthouseHeroTrendFocusAfterTap(String? current, String tapped) {
  if (tapped.trim().isEmpty) return current;
  return current == tapped ? null : tapped;
}

/// 总图叠线对应 `_TrendChart` 的 slot。不是这些线时返回 null，由调用方换整张图。
/// [hasGmv] 只给主 Hero：GMV 走 costAlt。账本 / 净TA 保持默认 false。
String? lighthouseHeroOverlaySoloSlot({
  required String? metricKey,
  required String scaleKey,
  required String scaleAltKey,
  bool hasScale = true,
  bool hasScaleAlt = true,
  bool hasGmv = false,
}) {
  if (metricKey == null || metricKey.isEmpty) return null;
  switch (metricKey) {
    case 'profit':
      return 'profit';
    case 'revenue':
      return 'revenue';
    case 'totalCost':
    case 'costTotal':
      return 'cost';
    case 'gmv':
      return hasGmv ? 'costAlt' : null;
    case 'sales':
    case 'verifiedSales':
      if (metricKey == scaleKey) return hasScale ? 'scale' : null;
      if (metricKey == scaleAltKey) return hasScaleAlt ? 'scaleAlt' : null;
      return hasScale ? 'scale' : (hasScaleAlt ? 'scaleAlt' : null);
    default:
      return null;
  }
}

List<String> lighthouseHeroMetricTrendKeys() => [
  for (final section in lighthouseHeroVerticalSections) ...section.metricKeys,
];

const String lighthouseCostBillMetricPrefix = 'costBill:';

String lighthouseCostBillMetricKey(String code) =>
    '$lighthouseCostBillMetricPrefix${code.trim()}';

bool lighthouseIsCostBillMetric(String key) =>
    key.startsWith(lighthouseCostBillMetricPrefix) &&
    key.length > lighthouseCostBillMetricPrefix.length;

String? lighthouseCostBillCode(String key) {
  if (!lighthouseIsCostBillMetric(key)) return null;
  final code = key.substring(lighthouseCostBillMetricPrefix.length).trim();
  return code.isEmpty ? null : code;
}

List<Map<String, String>> lighthouseParseCostBillTypes(dynamic raw) {
  if (raw is! List) return const [];
  final out = <Map<String, String>>[];
  final seen = <String>{};
  for (final item in raw) {
    if (item is! Map) continue;
    final key = '${item['key'] ?? item['code'] ?? ''}'.trim();
    final label = '${item['label'] ?? item['name'] ?? key}'.trim();
    final category = '${item['category'] ?? ''}'.trim();
    if (key.isEmpty || !seen.add(key)) continue;
    out.add({
      'key': key,
      'label': label.isEmpty ? key : label,
      'category': category,
      'l1': '${item['l1'] ?? item['billTypeL1Name'] ?? ''}'.trim(),
      'l2': '${item['l2'] ?? item['billTypeL2Name'] ?? ''}'.trim(),
    });
  }
  return out;
}

List<String> lighthouseHeroCostBillTrendKeys(dynamic raw) => [
  for (final item in lighthouseParseCostBillTypes(raw))
    lighthouseCostBillMetricKey(item['key']!),
];

String lighthouseCostBillTypeLabel(String metricKey, dynamic typesRaw) {
  final code = lighthouseCostBillCode(metricKey);
  if (code == null) return lighthouseHeroMetricLabel(metricKey);
  for (final item in lighthouseParseCostBillTypes(typesRaw)) {
    if (item['key'] == code) return item['label'] ?? code;
  }
  return code;
}

List<double> lighthouseCostBillTypeSeries(dynamic seriesRaw, String metricKey) {
  final code = lighthouseCostBillCode(metricKey);
  if (code == null || seriesRaw is! Map) return const <double>[];
  final raw = seriesRaw[code] ?? seriesRaw[metricKey];
  if (raw is! List || raw.isEmpty) return const <double>[];
  return [for (final e in raw) (e is num) ? e.toDouble() : 0.0];
}

const lighthouseProjectCostPreferredLabels = ['平台服务费', '支付手续费', '机构返佣'];

class LighthouseCostBillChartLine {
  const LighthouseCostBillChartLine({
    required this.key,
    required this.label,
    required this.category,
    required this.values,
  });
  final String key;
  final String label;
  final String category;
  final List<double> values;
}

String lighthouseCostBillChartLabel(Map<String, String> item) {
  final l3 = (item['label'] ?? '').trim();
  return l3.isEmpty ? (item['key'] ?? '') : l3;
}

/// 趋势图 X 轴：每个数据点都标日期，不做稀疏采样（避免 8.22 / 8.25 等中间日期空白）。
///
/// 日序列和主 Hero 同一套短标签：整段都在同一个月时只写 `.16`，换月那一格才写 `9.01`。
(List<String>, List<int>) lighthouseTrendXAxisLabels(
  List<String> labels,
  int pointCount,
) {
  final count = labels.length;
  if (count == 0 || pointCount == 0) {
    return (const <String>[], const <int>[]);
  }
  return (
    lighthouseTrendDayAxisLabels([
      for (final label in labels) lighthouseHeroCompactPeriodLabel(label),
    ]),
    List<int>.generate(count, (i) => i),
  );
}

final RegExp _lighthouseTrendDayLabel = RegExp(r'^(\d{1,2})\.(\d{1,2})$');

/// 日轴短标签。不是 `M.dd` 的标签（`02月`、周/季）原样返回。
List<String> lighthouseTrendDayAxisLabels(List<String> labels) {
  if (labels.isEmpty) return labels;
  final parsed = <({int month, int day})>[];
  for (final raw in labels) {
    final match = _lighthouseTrendDayLabel.firstMatch(raw.trim());
    if (match == null) return labels;
    final month = int.tryParse(match.group(1)!);
    final day = int.tryParse(match.group(2)!);
    if (month == null ||
        day == null ||
        month < 1 ||
        month > 12 ||
        day < 1 ||
        day > 31) {
      return labels;
    }
    parsed.add((month: month, day: day));
  }
  String dayOnly(int day) => '.${day.toString().padLeft(2, '0')}';
  final months = {for (final item in parsed) item.month};
  if (months.length == 1) {
    return [for (final item in parsed) dayOnly(item.day)];
  }
  final out = <String>[];
  int? prev;
  for (final item in parsed) {
    if (prev == null || item.month != prev) {
      out.add('${item.month}.${item.day.toString().padLeft(2, '0')}');
    } else {
      out.add(dayOnly(item.day));
    }
    prev = item.month;
  }
  return out;
}

/// 供给卡片资金池展开：右侧独立全高点击条（不缩放，保证手机好点）。
const double lighthouseFundPoolExpandTapWidth = 44;
const double lighthouseFundPoolExpandIconSize = 22;

/// 预览格内箭头。跟标签同高一档：再大就把标签行顶高，整行跟着变高。
const double lighthouseFundPoolPreviewChevronSize = 10;

/// 预览行与上方 KPI 格等高 —— 两者都是「标签 + 数字」两行，内边距也一致，
/// 43 装得下；高出一截只会让资金摘要看起来不属于同一张表。
const double lighthouseFundPoolPreviewHeight = 43;

/// 分区标题（资金 / 券 / 期末预付款对账 / 资产）：行高 1.0 时中文 w600
/// 的字脚超出 TextPainter 盒，被 LhScrollText 的 clipRect 切掉。
const double lighthouseFundPoolSectionTitleLineHeight = 1.3;

/// 图标片和标题之间的空隙；再贴会挡住「资」「券」左侧笔画。
const double lighthouseFundPoolSectionTitleIconGap = 7;

double lighthouseFundPoolPreviewRowHeight({
  required double summaryCellHeight,
  required double scale,
}) {
  final scaled = (lighthouseFundPoolPreviewHeight * scale).roundToDouble();
  return scaled < summaryCellHeight ? summaryCellHeight : scaled;
}

double lighthouseFundPoolPreviewExtraHeight({
  required double summaryCellHeight,
  required double scale,
}) {
  return lighthouseFundPoolPreviewRowHeight(
        summaryCellHeight: summaryCellHeight,
        scale: scale,
      ) -
      summaryCellHeight;
}

bool lighthouseSeriesHasVisibleData(List<double> series) {
  if (series.length < 2) return false;
  for (final v in series) {
    if (v.abs() > 1e-9) return true;
  }
  return false;
}

int lighthouseProjectCostLineRank(String label) {
  for (var i = 0; i < lighthouseProjectCostPreferredLabels.length; i++) {
    if (label.contains(lighthouseProjectCostPreferredLabels[i])) return i;
  }
  return lighthouseProjectCostPreferredLabels.length;
}

/// 项目成本图：资管 PROJECT_COST 三级各一条，优先平台服务费 / 支付手续费 / 机构返佣。
List<LighthouseCostBillChartLine> lighthouseCostBillChartLines({
  required dynamic typesRaw,
  required dynamic seriesRaw,
  required String category,
  int maxLines = 5,
}) {
  final wanted = category.trim();
  final lines = <LighthouseCostBillChartLine>[];
  for (final item in lighthouseParseCostBillTypes(typesRaw)) {
    if (wanted.isNotEmpty && item['category'] != wanted) continue;
    final key = item['key'] ?? '';
    if (key.isEmpty) continue;
    final values = lighthouseCostBillTypeSeries(
      seriesRaw,
      lighthouseCostBillMetricKey(key),
    );
    if (!lighthouseSeriesHasVisibleData(values)) continue;
    lines.add(
      LighthouseCostBillChartLine(
        key: key,
        label: lighthouseCostBillChartLabel(item),
        category: item['category'] ?? '',
        values: values,
      ),
    );
  }
  lines.sort((a, b) {
    final rank = lighthouseProjectCostLineRank(
      a.label,
    ).compareTo(lighthouseProjectCostLineRank(b.label));
    return rank != 0 ? rank : 0;
  });
  if (lines.length <= maxLines) return lines;
  return lines.take(maxLines).toList(growable: false);
}

/// 单条 Hero 走势落在 `_TrendChart` 哪一条槽，决定线色。
String lighthouseHeroTrendChartSlot(String key) {
  if (lighthouseIsCostBillMetric(key)) return 'cost';
  switch (key) {
    case 'revenue':
      return 'revenue';
    case 'totalCost':
    case 'costTotal':
    case 'projectCost':
    case 'cost':
    case 'businessCost':
      return 'cost';
    case 'profit':
    case 'netProfit':
    case 'spread':
      return 'profit';
    case 'netTaBankBalance':
      return 'stock';
    default:
      return 'scale';
  }
}

bool lighthouseHeroTrendChartIsRate(String key) =>
    key == 'rate' || key == 'grossMargin' || key == 'spreadRate';

const int lighthouseLedgerSummaryColumns = 2;

/// 账本行名比 Hero「产品汇总」小一档，长名称才折得住；仍大于右侧数字。
const double lighthouseLedgerNameFontSize = 12.5;

/// 产品名与供给/渠道同一档，不再跟 Hero 标题抢字号。
const double lighthouseLedgerLongNameFontSize = 12.5;

/// 二级「项目」名称更长，再降一档。
const double lighthouseLedgerProjectNameFontSize = 10.0;
const double lighthouseLedgerValueFontSize = 11.5;

/// 金额单位（万/亿/%）相对数字略小一档，与摘要格历史口径一致；字重用常规体。
const double lighthouseLedgerUnitFontSize = 9.0;
const double lighthouseLedgerMetricLabelFontSize = 10;
const double lighthouseLedgerDeltaFontSize = 9;

// ══ v23 · 账本摘要格「两块面板」═══════════════════════════════════════════
//
//  旧版一张卡里套六个各自描边、各自铺底的小框：规模灰、成本米、结果蓝三种底，
//  六条边，外面再一圈卡边 —— 框比数字响。数值 11.5 还跟环比挤在同一行右端，
//  「↓1853%」一长就把数字往左推。
//
//  改成按列合并成两块面板：左「规模 · 成本」中性底，右「结果」淡蓝底；
//  面板内行与行之间只用一根内缩发丝线。环比挪到标签行右端，数值独占一行、
//  左对齐、放大一档 —— 仍是两行（标签 / 数值），不回到三行结构。

/// 摘要格数值字号（只作用于卡片摘要格；展开网格仍用 [lighthouseLedgerValueFontSize]）。
const double lighthouseLedgerSummaryValueFontSize = 13;
const double lighthouseLedgerSummaryUnitFontSize = 8.5;
const double lighthouseLedgerSummaryDeltaFontSize = 9;

/// 点开走势时标签旁的 ▾。必须 ≤ 标签字号。
///
/// Material 的 `arrow_drop_down_rounded` 常用 14px，比 10px 标签大约高 2.6px；
/// 再叠上选中态上下 margin / 描边 / 末行 0.6px 发丝线，43px 摘要格会报
/// `BOTTOM OVERFLOWED BY 2.6 PIXELS`。
const double lighthouseLedgerSummaryActiveCaretSize =
    lighthouseLedgerMetricLabelFontSize;

/// 摘要格末行发丝线高度。选中态高度预算要把这一刀算进去。
const double lighthouseLedgerSummaryRowDividerHeight = 0.6;

/// 选中态只做水平 inset：上下再缩会把 43px 格的余量吃光。
const double lighthouseLedgerSummaryActiveInsetH = 2;

/// 左面板（规模 · 成本）底色。
const int lighthouseLedgerSummaryNeutralPanelValue = 0xFFF7F6FA;

/// 右面板（结果）底色不透明度：面板面积比单格大一倍，38 铺开会发闷，压到 24。
const int lighthouseLedgerSummaryResultPanelAlpha = 24;

/// 面板圆角、行间发丝线内缩。
const double lighthouseLedgerSummaryPanelRadius = 12;
const double lighthouseLedgerSummaryDividerInset = 8;

/// 账本行品牌标和 Hero 标题旁那颗标同一尺寸。
const double lighthouseLedgerIdentityMarkSize = lighthouseHeroSummaryIconSize;

/// 供给/渠道/产品用身份字号；项目更小。
double lighthouseLedgerNameFontSizeForTab(String tab) {
  switch (tab) {
    case 'project':
      return lighthouseLedgerProjectNameFontSize;
    case 'product':
    case 'productName':
      return lighthouseLedgerLongNameFontSize;
    default:
      return lighthouseLedgerNameFontSize;
  }
}

/// 冻结列里看见的业务名：比 Hero 标题小一档；项目名仍更小。
/// 冻结列名字字号。
///
/// v22 · 12.5 上机太大：Hero 的分区标题和指标标签都落在 10–11，账本行名字
/// 顶到 12.5，一屏四行滚下来像每行都在喊，跟上面不是一套字阶。落到 12 ——
/// 比原来的长名 11.0 仍高一档，而「醒目」这件事现在由名字前面那枚品牌标
/// 承担，不必再靠字号和字重去争。
const double lighthouseLedgerPinnedNameSize = 12.0;

double lighthouseLedgerPinnedNameFontSize(String tab) {
  if (tab == 'project') return lighthouseLedgerProjectNameFontSize;
  return lighthouseLedgerPinnedNameSize;
}

/// 「越低越好」的指标 —— 成本类。其余（规模 / 利润 / 现金流 / 率）越高越好。
const Set<String> lighthouseLedgerLowerIsBetterKeys = <String>{
  'costTotal',
  'totalCost',
  'projectCost',
  'cost',
  'businessCost',
};

/// 环比变化是否「向好」。返回 null = 无变化 / 数据缺失，应走中性色。
///
/// 颜色表达的是**好坏**而不是**涨跌**：方向已经由 ↑↓ 箭头和正负号表达了两遍，
/// 再用颜色重复编码一次方向没有信息量。旧口径无条件「涨红跌绿」，
/// 会把销售额 −50%、利润 −86% 渲染成一片绿色 —— 崩盘看起来像向好。
bool? lighthouseLedgerDeltaIsFavorable(String key, double? delta) {
  if (delta == null || delta.abs() < 0.05) return null;
  return lighthouseLedgerLowerIsBetterKeys.contains(key)
      ? delta < 0
      : delta > 0;
}

// ══ 环比可读性门槛 ═══════════════════════════════════════════════════════
//
//  百分比 = 变化 ÷ 上期基数。基数越小，同样的绝对变化就被放得越大：成本合计
//  从 43 元涨到 283 元就是「+558%」—— 数学没错，但它跟真实的「收入 ↓89%」在
//  屏幕上长得一模一样，读的人分不出哪个在真的动；而且两个数都显示成「0.00万」，
//  连回头核对都无从下手。一个人被这种数骗过一次，整块板子的数字都会被打折看。
//
//  门槛按**绝对金额**卡，不按周期缩放。账本是按行读的，单行量级比公司总量小
//  两三个数量级，套简报那套（日 5 万 / 月 50 万）会把真信号一起抹掉 ——
//  截图里「收入 1.31万 ↓89%」的基数约 12 万，那一条是真的。

/// 基数低于这个数，分母在两位小数的「万」里根本显示不出来，百分比无法被核对。
const double lighthouseDeltaMinBaseYuan = 1000;

/// 变化低于这个数，分子显示不出来 —— 屏幕上两期都是同一个「0.00万」。
const double lighthouseDeltaMinChangeYuan = 500;

/// 率（毛利率 / ROI / 利差率）另立一道门槛，卡的是**分母**。
///
/// 率本身不存在小基数放大 —— 百分点差是减法。但它的分母有：核销额 800 元
/// 算出来的「毛利率 0.8%」和它的 pp 变化都是噪声，一笔几十块的尾差就能让它
/// 跳几个点。后端的 minimumRateBase = 50 元形同虚设，前端另立一道。
///
/// 跟金额环比同一条 0.10 万线：账本格子里核销额 0.10万已经能画 ↓70%，
/// 旁边的毛利率却因 1 万门槛空白，看起来像没算环比。800 元那档仍视为噪声。
const double lighthouseRateDeltaMinBaseYuan = lighthouseDeltaMinBaseYuan;

/// 环比持平符。和 ↑↓ 同一套箭头，表示「算过了，效率没动」。
/// 不用 —（那是缺数），也不用 ↓0.0pp（没信息量还占位）。
const String lighthouseDeltaFlatMark = '→';

/// 率的环比有没有资格出现在屏幕上（含持平）。
///
/// 分母不够 = 噪声，不画；算出没动（|Δ| < 0.05pp）= 画 [lighthouseDeltaFlatMark]。
/// [base] 是率的分母（毛利率、净利率 = 核销额或销售额 / GMV）。取不到就不画 ——
/// 率的分母不在屏幕上，核不了，所以宁可不画。
bool lighthouseRateDeltaShouldShow(double? pp, {double? base}) {
  if (pp == null || !pp.isFinite) return false;
  if (base == null || !base.isFinite) return false;
  return base.abs() >= lighthouseRateDeltaMinBaseYuan;
}

/// 率的环比是不是一次「真变动」：够分母、且 |Δ| ≥ 0.05pp。
///
/// 持平不算 readable —— 颜色走中性，文案走 →，见 [lighthouseRateDeltaText]。
bool lighthouseRateDeltaIsReadable(double? pp, {double? base}) {
  if (pp == null || !pp.isFinite || pp.abs() < 0.05) return false;
  return lighthouseRateDeltaShouldShow(pp, base: base);
}

/// 账本环比文案。有变动走 ↑↓；算出没动走 →。
String lighthouseLedgerDeltaText(double d, {required bool isRate}) {
  if (!d.isFinite || d.abs() < 0.05) return lighthouseDeltaFlatMark;
  final a = d.abs();
  return '${d >= 0 ? '↑' : '↓'}'
      '${a.toStringAsFixed(a >= 10 ? 0 : 1)}'
      '${isRate ? 'pp' : '%'}';
}

/// 毛利率等率环比的最终文案：不该画返回 null，持平返回 →，否则 ↑/↓pp。
String? lighthouseRateDeltaText(double? pp, {double? base}) {
  if (!lighthouseRateDeltaShouldShow(pp, base: base)) return null;
  return lighthouseLedgerDeltaText(pp!, isRate: true);
}

/// 这个环比百分比值不值得画出来。
///
/// [value] 是本期金额（元）。取不到就不拦 —— 宁可多显示，不可误拦。
/// [isRate] 的环比是百分点差，不存在小基数放大，一律放行。
bool lighthouseDeltaIsReadable(
  double? pct, {
  double? value,
  bool isRate = false,
}) {
  if (pct == null || pct.abs() < 0.05) return false;
  // 超过 500% 默认不画，哪怕本期金额取不到。率的百分点差不在此列。
  if (!lighthouseDeltaPctShown(pct, isRate: isRate)) return false;
  if (isRate) return true;
  if (value == null) return true;
  final factor = 1 + pct / 100;
  // pct == −100：本期归零。「↓100%」本身就是完整的一句话，不靠基数也读得懂。
  if (factor.abs() < 1e-9) return true;
  final base = value / factor;
  if (base.abs() < lighthouseDeltaMinBaseYuan) return false;
  if ((value - base).abs() < lighthouseDeltaMinChangeYuan) return false;
  return true;
}

/// 环比颜色只表达方向：中国金融色，上涨红、下跌绿。
bool? lighthouseLedgerDeltaIsUp(double? delta) {
  if (delta == null || delta.abs() < 0.05) return null;
  return delta > 0;
}

/// 收起态核心数字 / 排序列用黑体（700）；展开态普通列略轻（600）。
/// 返回 FontWeight 的 numeric value，避免本文件依赖 Flutter painting。
int lighthouseLedgerValueWeightValue({
  required bool missing,
  required bool emphasized,
}) {
  if (missing) return 500;
  return emphasized ? 700 : 600;
}

const double lighthouseLedgerPinnedWidthRatio = 0.35;
const double lighthouseLedgerPinnedMaxWidth = 164;
const double lighthouseLedgerPinnedMinWidth = 112;

/// 净TA 五类名只有四字，但收起态还要给 01 和展开箭头留位；左栏再宽一截，
/// 避免「经营活动 / 经营成本」被箭头和右边指标卡挡住，看起来像同一个词出现两次。
const double lighthouseLedgerNetTAPinnedWidthRatio = 0.42;
const double lighthouseLedgerNetTAPinnedMinWidth = 136;

double lighthouseLedgerPinnedWidthFor(double width, {required String tab}) {
  final ratio = tab == 'netTa'
      ? lighthouseLedgerNetTAPinnedWidthRatio
      : lighthouseLedgerPinnedWidthRatio;
  final min = tab == 'netTa'
      ? lighthouseLedgerNetTAPinnedMinWidth
      : lighthouseLedgerPinnedMinWidth;
  return (width * ratio).clamp(min, lighthouseLedgerPinnedMaxWidth).toDouble();
}

/// 占比继续显示为文字与走势，不再用整行底色重复编码。
const bool lighthouseLedgerShowsShareWash = false;
const bool lighthouseLedgerCollapsedShowsShare = false;
const bool lighthouseLedgerCollapsedShowsSparkline = false;
const bool lighthouseLedgerCollapsedShowsGroup = false;
const bool lighthouseLedgerCollapsedShowsGrossMargin = true;

/// 冻结列「毛利率」字号：要比 mute 灰字大一档，跟右侧核心数字齐平。
const double lighthouseLedgerPinnedGrossMarginLabelSize = 10.5;
// v22: 12 → 11.5。毛利率和名字挨着，两个都按「最大」调就没有最大的了；
// 名字是这一列的主角，毛利率退半档，读起来才有先后。
const double lighthouseLedgerPinnedGrossMarginValueSize = 11.5;

/// 毛利率不得与展开按钮同一行。
/// 同行时按钮占约 33px，窄冻结列里「毛利率 68.6%」会溢出到右侧网格下方，
/// 看起来就像被挡住只显示一半。
const bool lighthouseLedgerPinnedGrossMarginSharesRowWithExpand = false;

/// 冻结列留给毛利率文案的可用宽度（不含展开按钮；展开在名称行）。
double lighthouseLedgerPinnedGrossMarginContentWidth({
  required double pinnedWidth,
  double horizontalPadding = 17, // left 11 + right 6
  double rankWidth = 28,
  double rankGap = 6,
}) {
  final w = pinnedWidth - horizontalPadding - rankWidth - rankGap;
  return w < 0 ? 0 : w;
}

/// 冻结列毛利率文案。null → 「—」。
String lighthouseLedgerPinnedGrossMarginText(double? pct) {
  if (pct == null) return '—';
  return '${pct.toStringAsFixed(1)}%';
}

/// 分组文字关掉之后，冻结列那条 3px 彩条就没有图例可以解码了 ——
/// 六种颜色对用户等价于噪点。跟着 ShowsGroup 一起关；要恢复请两个一起开。
const bool lighthouseLedgerCollapsedShowsGroupColorBar =
    lighthouseLedgerCollapsedShowsGroup;

/// 摘要网格标题 —— 列数是数据驱动的（整列空值会被摘掉），标题跟着变。
String lighthouseLedgerSummaryTitle(int count) {
  const cn = ['零', '一', '二', '三', '四', '五', '六', '七', '八'];
  final n = count >= 0 && count < cn.length ? cn[count] : '$count';
  return '$n项核心指标';
}

const lighthouseLedgerPrimaryTabs = <String>[
  'product',
  'supply',
  'channel',
  'people',
  'netTa',
];

/// 产品 / 供给 / 渠道二级页的交叉维。人效是「这个实体按负责人拆开」。
const lighthouseProductDetailSubTabs = <String>[
  'supply',
  'channel',
  'project',
  'people',
];
const lighthouseSupplyDetailSubTabs = <String>[
  'product',
  'channel',
  'project',
  'people',
];
const lighthouseChannelDetailSubTabs = <String>[
  'product',
  'supply',
  'project',
  'people',
];

List<String> lighthouseDetailSubTabsFor(String type) {
  switch (type) {
    case 'supply':
      return lighthouseSupplyDetailSubTabs;
    case 'channel':
      return lighthouseChannelDetailSubTabs;
    case 'people':
      return const ['product', 'supply', 'channel'];
    default:
      return lighthouseProductDetailSubTabs;
  }
}

const lighthouseLedgerPrimaryTabLabels = <String, String>{
  'product': '产品',
  'supply': '供给方',
  'channel': '渠道',
  'netTa': '净TA',
  'people': '人效',
  'analysis': '分析',
};

/// 人效也吃分类 chip：行上的板块是「这个人利润最大的那块」，
/// 与产品维的 product_line_group 同一套取值，筛选语义一致。
bool lighthouseLedgerTabShowsCategoryChips(String tab) =>
    tab == 'product' || tab == 'supply' || tab == 'channel' || tab == 'people';

const lighthouseLedgerNavigationLevels = <String>[
  'primaryTab',
  'filterChip',
  'subSegment',
];
const double lighthouseLedgerPrimaryTabHeight = 44;
const double lighthouseLedgerFilterRowHeight = 48;
const double lighthouseLedgerTouchTargetSize = 44;
const double lighthouseLedgerCompactTouchTargetSize = 40;
const double lighthouseLedgerFilterKickerWidth = 36;
const double lighthouseLedgerFilterChipRadius = 8;
const bool lighthouseLedgerCentersPrimaryDimensions = false;
const bool lighthouseLedgerPrimaryDimensionsFillAvailableWidth = true;
const bool lighthouseLedgerSeparatesAnalysisTab = false;
const bool lighthouseLedgerShowsAnalysisTab = false;
const bool lighthouseLedgerShowsPeopleTab = true;

/// 人效跟工作台「月度绩效考评」同一张牌：有 kpiPerformanceAccess 才出入口。
bool lighthousePeopleTabVisible({required bool kpiPerformanceAccess}) =>
    lighthouseLedgerShowsPeopleTab && kpiPerformanceAccess;

/// 资金页（总资产 / 资金池 / 预收净增）。敏感财务名单上的账号不展示。
bool lighthouseFundsHeroVisible({required bool hideSensitiveFinance}) =>
    !hideSensitiveFinance;
const bool lighthouseLedgerShowsDiscountBoard = false;
const bool lighthouseLedgerPrimaryTabUsesPeriodSegment = true;
const bool lighthouseLedgerUsesLavenderPanelFrame = true;
const double lighthouseLedgerPanelBorderWidth = 0.8;
const double lighthouseLedgerPanelRadius = 12;
const double lighthouseLedgerPanelShadowBlur = 12;
const bool lighthousePeriodUsesFloatingSegment = true;
// v24 · 顶栏 + 期间条比例重排（和下面 Hero 白卡配成一套）：
//   · 旧版 44 高轨道里只放 12px 字，五格等分后字小、空多，整条显得空；
//     现在 40 高 + 13px 字，字和轨道的比例从 0.27 抬到 0.33。
//   · 旧轨道是雾紫面 + 投影、半径 14，下面 Hero 卡是白面 + 发丝紫边、半径 12，
//     两块「浮起来的板」材质和圆角都不一样，叠在一起像两套组件。
//     现在轨道是「凹进去的槽」：不投影、边和 Hero 卡同一根紫发丝、半径 12 同卡；
//     选中胶囊才是「浮起来的那块」—— 白纸 + 同色边 + 轻投影，等于一张缩小的 Hero 卡。
//   · 选中项前那颗紫点和「今日 ⌄」的箭头说的是同一件事，去掉点，只留箭头。
//   · 半径 12 / 9 与 3 的内边距同心。
const double lighthousePeriodTrackHeight = 40;
const double lighthousePeriodTrackRadius = 12;
const double lighthousePeriodSelectedRadius = 9;
const double lighthousePeriodTrackPadding = 3;
const double lighthousePeriodLabelFontSize = 13;
const bool lighthousePeriodUsesHeroSurface = true;
const double lighthousePeriodStatusDotSize = 0;
const int lighthousePeriodAnimationMs = 180;

/// 期间条到 Hero 卡、顶栏到期间条的竖向间距。
const double lighthousePeriodGapAbove = 4;
const double lighthouseAppBarTitleFontSize = 20;

/// 2026-10-27 · 顶栏只留像素灯塔一个标识：「灯塔」前的紫色方块图标不再显示。
const bool lighthouseAppBarShowsBrandMark = false;

/// 2026-10-27 · 「产品汇总」标题旁的日期章不再显示：顶栏周期浮岛已经写了日期。
const bool lighthouseHeroShowsDateStamp = false;

/// 2026-10-27 · 下面账本卡向上面产品汇总看齐：去掉深紫实心（编号牌、选中的分类），
/// 指标面板统一用产品汇总「规模 / 成本 / 利润」那一种浅底。改回 false 即恢复旧样式。
const bool lighthouseLedgerMatchesHeroStyle = true;
const int lighthouseAppBarTitleColorValue = 0xFF7C5CE6;
const double lighthouseAppBarEnglishFontSize = 8.5;
const double lighthouseAppBarToolbarHeight = 30;
const double lighthouseAppBarToolbarRadius = 15;

/// 顶栏左右边距 = Hero / 期间条 / 账本卡的左沿（旧版 16，品牌标比下面的卡
/// 往外探出 6pt，右侧工具条也探出去，整页没有一条竖直参考线）。
const double lighthouseAppBarPaddingH = lighthouseHeroShellMarginH;

/// 日期与同步状态跟「灯塔 LIGHTHOUSE」同一行，不再单独占一行。
const bool lighthouseAppBarPutsDateOnTitleRow = false;
const bool lighthouseHeroShowsLiveMetadata = false;

/// 同步胶囊时间戳：日期 + 时分，强制由调用方传入 CST 时刻。
/// 顶栏同步戳 —— 同一天只报时刻，跨天才补月日。
///
/// 「2026.09.08 18:04」在顶栏是 16 个字符的低价值文本：年份永远是今年，
/// 月日在当天也是废话，读者真正要判断的只有「这数据是不是刚才的」。
/// 砍到「18:04」之后胶囊短了一半，那个绿点才有位置说话。
String lighthouseSyncedAtCompact(DateTime t, {required DateTime now}) {
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  final sameDay =
      t.year == now.year && t.month == now.month && t.day == now.day;
  if (sameDay) return '$hh:$mm';
  final mo = t.month.toString().padLeft(2, '0');
  final dd = t.day.toString().padLeft(2, '0');
  return '$mo.$dd $hh:$mm';
}

String lighthouseSyncedAtStamp(DateTime t) {
  final y = t.year.toString();
  final mo = t.month.toString().padLeft(2, '0');
  final dd = t.day.toString().padLeft(2, '0');
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '$y.$mo.$dd $hh:$mm';
}

/// v20 · 主 Hero 拍平。
///
/// 旧版是「每要分一组就加一个面」堆出来的：雾紫大卡 → 白卡（大数 / 走势）
/// → 分区卡（规模 / 成本 / 利润，各带一色底）→ 指标格。四层嵌套的面，
/// 去表达一个其实只有三层的信息结构 —— 那些淡紫淡黄淡粉不是设计决定，
/// 是「我得把这块和那块分开」的补丁。
///
/// 拍平之后只有一个白面，分组交给三样东西：发丝线、留白、字重。
/// 代价是两处，都在下面补掉了：
///   · 指标格失去边框底色之后「能点」变弱 → 标签右侧常驻 → 箭头，
///     并把整格热区留满（见 lighthouseHeroFlatCellArrowAlways）
///   · Hero 与账本的边界原本靠雾紫底 → 改用一条双线灰带（见 _buildPanel）
///
/// 想退回卡片版，把这一个常量改成 false 即可，两套版式都还在。
const bool lighthouseHeroUsesFlatLayout = false;

/// 拍平版里指标标签后面常驻的小箭头 —— 它是唯一还在说「这格能点」的东西。
const bool lighthouseHeroFlatCellArrowAlways = true;

/// 分区表头带的高度与底色浓度（压在白底上约 #F7F6F9）。
const double lighthouseHeroFlatBandHeight = 26;
const int lighthouseHeroFlatBandAlpha = 10;

/// 卡标题（产品汇总 / 供给方汇总…）走字号阶梯的 16 档，压过分区标题。
const double lighthouseHeroSummaryTitleFontSize = 16;
const double lighthouseHeroSummaryIconSize = 20;
const double lighthouseHeroSummaryIconRadius = 6;
const double lighthouseHeroSummaryRangeFontSize = 11;

String lighthouseTwoDigit(int n) => n.toString().padLeft(2, '0');

/// 与底部「选区间」同一写法：`08.01–08.31`。
String lighthouseMdDashRange(DateTime start, DateTime end) =>
    '${lighthouseTwoDigit(start.month)}.${lighthouseTwoDigit(start.day)}'
    '–${lighthouseTwoDigit(end.month)}.${lighthouseTwoDigit(end.day)}';

/// 单日 `08.25`，跨日 `08.01–08.25`。与后端 `rangeLabel` 一致。
String lighthouseRangeLabel(DateTime start, DateTime end) {
  final a = lighthouseDateOnly(start);
  final b = lighthouseDateOnly(end);
  if (a.year == b.year && a.month == b.month && a.day == b.day) {
    return '${lighthouseTwoDigit(b.month)}.${lighthouseTwoDigit(b.day)}';
  }
  return lighthouseMdDashRange(a, b);
}

/// 顶栏周期岛放不下完整日期时用的短写法：同月 `12.01–22`，跨月 `10.1–12.22`。
/// 带年份的（按年看）给空串：周期名「今年 / 2025」已经说清。其它原样返回。
String lighthouseIslandShortRange(String range) {
  final text = range.trim();
  if (RegExp(r'\d{4}').hasMatch(text)) return '';
  final m = RegExp(r'^(\d{2})\.(\d{2})[–-](\d{2})\.(\d{2})$').firstMatch(text);
  if (m == null) return text;
  if (m.group(1) == m.group(3)) return '${m.group(1)}.${m.group(2)}–${m.group(4)}';
  String n(int i) => '${int.parse(m.group(i)!)}';
  return '${n(1)}.${n(2)}–${n(3)}.${n(4)}';
}

DateTime lighthouseDateOnly(DateTime t) => DateTime(t.year, t.month, t.day);

bool lighthouseSameCalendarDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 选区间弹层：点「开始」/「结束」决定日历下一步改哪一头。
enum LighthouseRangeFocus { start, end }

class LighthouseRangeDraft {
  const LighthouseRangeDraft({
    this.start,
    this.end,
    this.focus = LighthouseRangeFocus.start,
  });

  final DateTime? start;
  final DateTime? end;
  final LighthouseRangeFocus focus;

  bool get canConfirm => start != null && end != null;
}

LighthouseRangeDraft lighthouseRangeDraftOpen({
  DateTime? start,
  DateTime? end,
}) {
  final s = start == null ? null : lighthouseDateOnly(start);
  final e = end == null ? null : lighthouseDateOnly(end);
  if (s == null) {
    return LighthouseRangeDraft(start: s, end: e);
  }
  if (e == null) {
    return LighthouseRangeDraft(
      start: s,
      end: e,
      focus: LighthouseRangeFocus.end,
    );
  }
  return LighthouseRangeDraft(
    start: s,
    end: e,
    focus: LighthouseRangeFocus.start,
  );
}

LighthouseRangeDraft lighthouseRangeDraftTapChip(
  LighthouseRangeDraft draft,
  LighthouseRangeFocus focus,
) => LighthouseRangeDraft(start: draft.start, end: draft.end, focus: focus);

/// 日历点一天：写入当前焦点字段。起止颠倒时对调，已选完整区间时不整段重来。
LighthouseRangeDraft lighthouseRangeDraftTapDay(
  LighthouseRangeDraft draft,
  DateTime day,
) {
  final d = lighthouseDateOnly(day);
  if (draft.focus == LighthouseRangeFocus.start) {
    var start = d;
    var end = draft.end == null ? null : lighthouseDateOnly(draft.end!);
    if (end != null && start.isAfter(end)) {
      final swapped = end;
      end = start;
      start = swapped;
      return LighthouseRangeDraft(
        start: start,
        end: end,
        focus: LighthouseRangeFocus.end,
      );
    }
    return LighthouseRangeDraft(
      start: start,
      end: end,
      focus: end == null
          ? LighthouseRangeFocus.end
          : LighthouseRangeFocus.start,
    );
  }

  if (draft.start == null) {
    return LighthouseRangeDraft(
      start: d,
      end: d,
      focus: LighthouseRangeFocus.end,
    );
  }
  final start = lighthouseDateOnly(draft.start!);
  if (d.isBefore(start)) {
    return LighthouseRangeDraft(
      start: d,
      end: start,
      focus: LighthouseRangeFocus.start,
    );
  }
  return LighthouseRangeDraft(
    start: start,
    end: d,
    focus: LighthouseRangeFocus.end,
  );
}

String lighthouseRangeDraftHint(LighthouseRangeDraft draft) {
  if (draft.start == null) return '点「开始」，再在日历里选起始日';
  if (draft.end == null) {
    return draft.focus == LighthouseRangeFocus.end
        ? '点日历选择结束日期，或点「开始」改起始'
        : '点「结束」后在日历里选结束日';
  }
  final days = draft.end!.difference(draft.start!).inDays + 1;
  return '共 $days 天 · 点开始/结束可改';
}

/// 上个月同一天；3/31 → 2/28（闰年 2/29），不会滚到 3/3。
DateTime lighthouseSameDayPrevMonth(DateTime ref) {
  final day = lighthouseDateOnly(ref);
  final prevFirst = DateTime(day.year, day.month - 1, 1);
  final lastDay = DateTime(prevFirst.year, prevFirst.month + 1, 0).day;
  final d = day.day > lastDay ? lastDay : day.day;
  return DateTime(prevFirst.year, prevFirst.month, d);
}

(DateTime start, DateTime end) lighthouseWeekBounds(DateTime ref) {
  final day = lighthouseDateOnly(ref);
  final start = day.subtract(Duration(days: day.weekday - 1));
  return (start, start.add(const Duration(days: 6)));
}

(DateTime start, DateTime end) lighthouseQuarterBounds(DateTime ref) {
  final day = lighthouseDateOnly(ref);
  final q0 = (day.month - 1) ~/ 3;
  final start = DateTime(day.year, q0 * 3 + 1, 1);
  final end = DateTime(start.year, start.month + 3, 0);
  return (start, end);
}

class LighthouseAlignedPeriod {
  const LighthouseAlignedPeriod({
    required this.currentLabel,
    required this.prevLabel,
    required this.deltaVs,
    required this.inProgress,
  });

  final String currentLabel;
  final String prevLabel;
  final String deltaVs;
  final bool inProgress;
}

/// 2026-08 运营会：环比必须同期对同期。
/// 日 = 上月同日；月/周/季未走完 = 已过天数对齐；年仍是整年对整年。
LighthouseAlignedPeriod lighthouseResolveAlignedPeriod({
  required String period,
  required DateTime now,
  int offset = 0,
}) {
  final today = lighthouseDateOnly(now);
  switch (period) {
    case 'day':
      final cur = today.add(Duration(days: offset));
      final prev = lighthouseSameDayPrevMonth(cur);
      return LighthouseAlignedPeriod(
        currentLabel: lighthouseRangeLabel(cur, cur),
        prevLabel: lighthouseRangeLabel(prev, prev),
        deltaVs: 'vs 上月同日',
        inProgress: offset == 0,
      );
    case 'week':
      var (start, end) = lighthouseWeekBounds(today);
      if (offset != 0) {
        start = start.add(Duration(days: offset * 7));
        end = start.add(const Duration(days: 6));
      }
      return _alignElapsed(
        start: start,
        end: end,
        today: today,
        offset: offset,
        completeVs: 'vs 上周',
        inProgressVs: 'vs 上周同期',
      );
    case 'quarter':
      var (start, end) = lighthouseQuarterBounds(today);
      if (offset != 0) {
        start = DateTime(start.year, start.month + offset * 3, 1);
        end = DateTime(start.year, start.month + 3, 0);
      }
      return _alignElapsed(
        start: start,
        end: end,
        today: today,
        offset: offset,
        completeVs: 'vs 上季',
        inProgressVs: 'vs 上季同期',
      );
    case 'year':
      final y = today.year + offset;
      final last = DateTime(y, 12, 31);
      return LighthouseAlignedPeriod(
        currentLabel: '$y.01.01–$y.12.31',
        prevLabel: '${y - 1}.01.01–${y - 1}.12.31',
        deltaVs: 'vs 去年',
        inProgress: offset == 0 && today.isBefore(last),
      );
    default:
      final monthStart = DateTime(today.year, today.month + offset, 1);
      final monthEnd = DateTime(monthStart.year, monthStart.month + 1, 0);
      return _alignElapsed(
        start: monthStart,
        end: monthEnd,
        today: today,
        offset: offset,
        completeVs: 'vs 上月',
        inProgressVs: 'vs 上月同期',
      );
  }
}

LighthouseAlignedPeriod _alignElapsed({
  required DateTime start,
  required DateTime end,
  required DateTime today,
  required int offset,
  required String completeVs,
  required String inProgressVs,
}) {
  var currentEnd = end;
  var inProgress = false;
  if (offset == 0 && !today.isBefore(start) && today.isBefore(end)) {
    currentEnd = today;
    inProgress = true;
  }
  final elapsed = currentEnd.difference(start).inDays;
  var prevStart = DateTime(start.year, start.month, start.day);
  // 上一窗口：周 = 往前 7 天；月 = 上个月 1 号；季 = 上季首日。
  if (completeVs == 'vs 上周') {
    prevStart = start.subtract(const Duration(days: 7));
  } else if (completeVs == 'vs 上季') {
    prevStart = DateTime(start.year, start.month - 3, 1);
  } else {
    prevStart = DateTime(start.year, start.month - 1, 1);
  }
  var prevEnd = prevStart.add(Duration(days: elapsed));
  DateTime prevLimit;
  if (completeVs == 'vs 上周') {
    prevLimit = start.subtract(const Duration(days: 1));
  } else if (completeVs == 'vs 上季') {
    prevLimit = DateTime(prevStart.year, prevStart.month + 3, 0);
  } else {
    prevLimit = DateTime(start.year, start.month, 0);
  }
  if (prevEnd.isAfter(prevLimit)) prevEnd = prevLimit;
  return LighthouseAlignedPeriod(
    currentLabel: lighthouseRangeLabel(start, currentEnd),
    prevLabel: lighthouseRangeLabel(prevStart, prevEnd),
    deltaVs: inProgress ? inProgressVs : completeVs,
    inProgress: inProgress,
  );
}

/// Hero「产品汇总 / 供给方汇总」右侧的区间，必须和列表控制条选中的窗口一致。
String lighthouseHeroSelectedRangeLabel({
  required bool isCustomRange,
  DateTime? customStart,
  DateTime? customEnd,
  required String periodInstanceDetail,
}) {
  if (isCustomRange && customStart != null && customEnd != null) {
    return lighthouseMdDashRange(customStart, customEnd);
  }
  return periodInstanceDetail.trim();
}

String lighthouseHeroSummaryIconKey(String title) {
  final normalized = title.trim();
  // 一级「xx汇总」、二级/三级「产品|供给|渠道 · 实体」都按前缀/关键字识别。
  if (normalized.startsWith('产品') ||
      (normalized.contains('汇总') && normalized.contains('产品'))) {
    return 'product';
  }
  if (normalized.startsWith('供给') ||
      normalized.startsWith('供应') ||
      (normalized.contains('汇总') &&
          (normalized.contains('供给') || normalized.contains('供应')))) {
    return 'supply';
  }
  if (normalized.startsWith('渠道') ||
      (normalized.contains('汇总') && normalized.contains('渠道'))) {
    return 'channel';
  }
  if (normalized.startsWith('净TA') ||
      normalized.contains('净TA') ||
      normalized.toLowerCase().contains('netta')) {
    return 'netTa';
  }
  if (normalized.startsWith('人效') ||
      (normalized.contains('汇总') && normalized.contains('人效'))) {
    return 'people';
  }
  if (normalized.contains('分析')) return 'analysis';
  return 'overview';
}

const double lighthouseCategoryLogoSize = 14;
const double lighthouseHeroCategoryLogoSize = 18;

/// L1 选中具体分类时，主 Hero 标题位与分类字样旁展示该分类 logo。
bool lighthouseHeroShowsCategoryLogo(String groupFilter) {
  final normalized = groupFilter.trim();
  return normalized.isNotEmpty && normalized != '全部';
}

String? lighthouseCategoryBrandAsset(String label) {
  final normalized = label.trim();
  if (normalized.contains('中石油') || normalized.contains('中国石油')) {
    return 'assets/brands/petrochina.svg';
  }
  if (normalized.contains('中石化') || normalized.contains('中国石化')) {
    return 'assets/brands/sinopec.svg';
  }
  if (normalized.contains('平安')) return 'assets/brands/ping_an.svg';
  if (normalized.contains('移动')) return 'assets/brands/china_mobile.svg';
  if (normalized.contains('电信')) return 'assets/brands/china_telecom.svg';
  if (normalized.contains('联通')) return 'assets/brands/china_unicom.svg';
  if (normalized.contains('银联')) return 'assets/brands/unionpay.svg';
  return null;
}

const lighthouseLedgerSummaryBlankKey = '_blank';

/// Flatten 净TA 五类映射为列表行：父行带流入/流出/占比，二级分类留在 secondaries。
List<Map<String, dynamic>> lighthousePrepareNetTARows(
  List<Map<String, dynamic>> categories,
) {
  final parents = <Map<String, dynamic>>[];
  for (final raw in categories) {
    final cat = Map<String, dynamic>.from(raw);
    final name = cat['name']?.toString() ?? '';
    if (name.isEmpty) continue;
    final secondaries = (cat['secondaries'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => (e['name']?.toString() ?? '').isNotEmpty)
        .toList();
    final net = (cat['netTa'] as num?)?.toDouble() ?? 0;
    var inflow = (cat['inflow'] as num?)?.toDouble();
    var outflow = (cat['outflow'] as num?)?.toDouble();
    if (inflow == null || outflow == null) {
      var inf = 0.0;
      var out = 0.0;
      if (secondaries.isEmpty) {
        if (net > 0) {
          inf = net;
        } else if (net < 0) {
          out = net;
        }
      } else {
        for (final sub in secondaries) {
          final v = (sub['netTa'] as num?)?.toDouble() ?? 0;
          if (v > 0) inf += v;
          if (v < 0) out += v;
        }
      }
      inflow ??= inf;
      outflow ??= out;
    }
    parents.add({
      ...cat,
      'group': cat['group'] ?? name,
      'netTa': net,
      'inflow': inflow,
      'outflow': outflow,
      'secondaries': secondaries,
    });
  }
  var pos = 0.0;
  var negAbs = 0.0;
  for (final row in parents) {
    final n = (row['netTa'] as num?)?.toDouble() ?? 0;
    if (n > 0) pos += n;
    if (n < 0) negAbs += n.abs();
  }
  for (final row in parents) {
    final n = (row['netTa'] as num?)?.toDouble() ?? 0;
    final share = n >= 0
        ? (pos == 0 ? 0.0 : n / pos * 100)
        : (negAbs == 0 ? 0.0 : n.abs() / negAbs * 100);
    row['sharePct'] = share;
    row['flow'] = n >= 0 ? 'in' : 'out';
  }
  return parents;
}

const lighthouseNetTASecondariesByMapped = <String, List<String>>{
  '经营活动': ['和包出行回款', '项目付款', '项目回款', '应收保证金', '分润', '预收保证金'],
  '筹资活动': ['往来款', '亚洲保理', '应付贷款', '应收往来款'],
  '经营成本': [
    '财务费用',
    '车辆使用费',
    '费用报销',
    '利息收入',
    '其他收入',
    '人员费用',
    '税费缴纳',
    '退税',
    '行政支出',
    '研发成本',
    '政府补贴',
  ],
  '项目成本': <String>[],
  '业务成本': ['营销费用'],
};

List<Map<String, dynamic>> lighthouseNetTASecondariesOrSeed(
  String mappedName,
  List<Map<String, dynamic>> secondaries,
) {
  if (secondaries.isNotEmpty) return secondaries;
  return [
    for (final name
        in lighthouseNetTASecondariesByMapped[mappedName] ?? const <String>[])
      {'name': name, 'netTa': 0.0},
  ];
}

/// 分组卡格子：超过 [maxCells] 时收成「其余 N 项」。
List<Map<String, dynamic>> lighthouseNetTACardMetrics(
  List<Map<String, dynamic>> secondaries, {
  int maxCells = 6,
}) {
  final items = [
    for (final raw in secondaries)
      if ((raw['name']?.toString() ?? '').isNotEmpty)
        Map<String, dynamic>.from(raw),
  ];
  if (items.length <= maxCells) return items;
  final ranked = [...items]
    ..sort((a, b) {
      final aa = ((a['netTa'] as num?)?.toDouble() ?? 0).abs();
      final bb = ((b['netTa'] as num?)?.toDouble() ?? 0).abs();
      return bb.compareTo(aa);
    });
  final head = ranked.take(maxCells - 1).toList();
  final rest = ranked.skip(maxCells - 1).toList();
  var restSum = 0.0;
  for (final row in rest) {
    restSum += (row['netTa'] as num?)?.toDouble() ?? 0;
  }
  return [
    ...head,
    {'name': '其余 ${rest.length} 项', 'netTa': restSum},
  ];
}

String lighthouseNetTAFlowLabel(num? netTa) =>
    (netTa ?? 0) >= 0 ? '净流入' : '净流出';

String lighthouseNetTAShareLabel(num? netTa) =>
    (netTa ?? 0) >= 0 ? '占净流入' : '占净流出';

/// 净TA 主 Hero 总览图：净TA / 经营活动 / 筹资活动 / 经营成本 / 项目成本 / 业务成本 / 银行余额。
const lighthouseNetTAHeroOverlaySlots = <String, String>{
  'netTa': 'scale',
  'netTaOperating': 'revenue',
  'netTaFinancing': 'scaleAlt',
  'netTaOpCost': 'cost',
  'netTaProjectCost': 'profit',
  'netTaBizCost': 'costAlt',
  'netTaBankBalance': 'stock',
};

/// 净TA 主 Hero 指标栏。三列与产品 / 供给方 / 渠道的
/// 规模 → 成本 → 利润 一一对应：进了多少 → 出了多少 → 净了多少。
/// flex 沿用 lighthouseHeroScaleColumnFlex / Cost / Result（10 : 14 : 15），不另开一套。
const lighthouseNetTAHeroSections = <LighthouseHeroVerticalSection>[
  LighthouseHeroVerticalSection('scale', '资金流入', [
    'netTaInflow',
    'netTaOperatingInflow',
    'netTaOtherInflow',
  ]),
  LighthouseHeroVerticalSection('cost', '资金流出', [
    'netTaOutflow',
    'netTaOperatingOutflow',
    'netTaFinancingOutflow',
    'netTaCostOutflow',
  ]),
  // 净TA 总额是 hero 大数，不进指标栏；未映射走列表顶部提示条，不占一张卡。
  LighthouseHeroVerticalSection('profit', '五类净额', [
    'netTaOperating',
    'netTaFinancing',
    'netTaOpCost',
    'netTaProjectCost',
    'netTaBizCost',
  ]),
];

const lighthouseNetTAHeroColumnSectionKeys = <List<String>>[
  ['scale'],
  ['cost'],
  ['profit'],
];

/// Hero 指标栏用到的全部键，_loadTab 按它把后端 `hero` 摊进 metrics。
List<String> lighthouseNetTAHeroMetricKeys() => [
  for (final section in lighthouseNetTAHeroSections) ...section.metricKeys,
];

String? lighthouseNetTAHeroOverlaySlot(String? metricKey) {
  if (metricKey == null || metricKey.isEmpty) return null;
  return lighthouseNetTAHeroOverlaySlots[metricKey];
}

String? lighthouseNetTAHeroMetricFromSlot(String? slot) {
  switch (slot) {
    case 'scale':
      return 'netTa';
    case 'revenue':
      return 'netTaOperating';
    case 'scaleAlt':
      return 'netTaFinancing';
    case 'cost':
      return 'netTaOpCost';
    case 'profit':
      return 'netTaProjectCost';
    case 'costAlt':
      return 'netTaBizCost';
    case 'stock':
      return 'netTaBankBalance';
    default:
      return null;
  }
}

class LighthouseNetTAHeroTrend {
  const LighthouseNetTAHeroTrend({
    required this.labels,
    required this.title,
    required this.rangeLabel,
    required this.netTa,
    required this.operating,
    required this.financing,
    required this.operatingCost,
    required this.projectCost,
    required this.businessCost,
    required this.projectAndBusiness,
  });

  final List<String> labels;
  final String title;
  final String rangeLabel;
  final List<double> netTa;
  final List<double> operating;
  final List<double> financing;
  final List<double> operatingCost;
  final List<double> projectCost;
  final List<double> businessCost;
  final List<double> projectAndBusiness;
}

List<double> lighthouseReadNumberSeries(dynamic raw) {
  if (raw is! List || raw.isEmpty) return const <double>[];
  return [for (final e in raw) (e is num) ? e.toDouble() : 0.0];
}

List<double> _lighthouseSumSeries(List<double> a, List<double> b) {
  if (a.isEmpty && b.isEmpty) return const <double>[];
  final n = a.length > b.length ? a.length : b.length;
  return [
    for (var i = 0; i < n; i++)
      (i < a.length ? a[i] : 0.0) + (i < b.length ? b[i] : 0.0),
  ];
}

double lighthouseNetTANamedAmount(
  List<Map<String, dynamic>> categories,
  String name,
) {
  for (final row in categories) {
    if (row['name']?.toString() == name) {
      return (row['netTa'] as num?)?.toDouble() ?? 0;
    }
  }
  return 0;
}

LighthouseNetTAHeroTrend lighthouseNetTAHeroTrendFromPayload(
  Map<String, dynamic> payload,
) {
  const labels = ['上期', '本期'];
  const title = '走势';
  const range = '上期 — 本期';
  final series = payload['series'];
  if (series is Map) {
    final m = Map<String, dynamic>.from(series);
    final parsedLabels =
        (m['labels'] is List && (m['labels'] as List).isNotEmpty)
        ? [
            for (final e in m['labels'] as List)
              if (e.toString().trim().isNotEmpty) e.toString().trim(),
          ]
        : labels;
    final projectCost = lighthouseReadNumberSeries(m['projectCost']);
    final businessCost = lighthouseReadNumberSeries(m['businessCost']);
    var projectAndBusiness = lighthouseReadNumberSeries(
      m['projectAndBusiness'],
    );
    if (projectAndBusiness.isEmpty &&
        (projectCost.isNotEmpty || businessCost.isNotEmpty)) {
      projectAndBusiness = _lighthouseSumSeries(projectCost, businessCost);
    }
    return LighthouseNetTAHeroTrend(
      labels: parsedLabels,
      title: (m['title']?.toString().trim().isNotEmpty ?? false)
          ? m['title'].toString().trim()
          : title,
      rangeLabel: (m['rangeLabel']?.toString().trim().isNotEmpty ?? false)
          ? m['rangeLabel'].toString().trim()
          : range,
      netTa: lighthouseReadNumberSeries(m['netTa']),
      operating: lighthouseReadNumberSeries(m['operating']),
      financing: lighthouseReadNumberSeries(m['financing']),
      operatingCost: lighthouseReadNumberSeries(m['operatingCost']),
      projectCost: projectCost,
      businessCost: businessCost,
      projectAndBusiness: projectAndBusiness,
    );
  }
  final cats = (payload['categories'] as List? ?? const [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
  final total = (payload['total'] as num?)?.toDouble() ?? 0;
  final projectCost = lighthouseNetTANamedAmount(cats, '项目成本');
  final businessCost = lighthouseNetTANamedAmount(cats, '业务成本');
  return LighthouseNetTAHeroTrend(
    labels: labels,
    title: title,
    rangeLabel: range,
    netTa: [0, total],
    operating: [0, lighthouseNetTANamedAmount(cats, '经营活动')],
    financing: [0, lighthouseNetTANamedAmount(cats, '筹资活动')],
    operatingCost: [0, lighthouseNetTANamedAmount(cats, '经营成本')],
    projectCost: [0, projectCost],
    businessCost: [0, businessCost],
    projectAndBusiness: [0, projectCost + businessCost],
  );
}

/// 主 Hero 折线最少两点才画得出来。
bool lighthouseNetTAHeroSeriesReady(Map<String, dynamic>? metrics) {
  final raw = metrics?['netTaSeries'];
  return raw is List && raw.length >= 2;
}

/// 产品 summary / 「全部」Hero 快照会整表替换 metrics，把净TA 走势冲掉。
/// 切回净TA 时若仍走「已加载」短路，主图就会空着。把 `netTa*` 键补回去。
void lighthouseCarryNetTAMetrics(
  Map<String, dynamic> from,
  Map<String, dynamic> into,
) {
  from.forEach((key, value) {
    if (!key.startsWith('netTa')) return;
    final existing = into[key];
    if (existing == null) {
      into[key] = value;
      return;
    }
    if (existing is List &&
        existing.isEmpty &&
        value is List &&
        value.isNotEmpty) {
      into[key] = value;
    }
  });
}

void lighthouseMergeNetTAHeroTrend(
  Map<String, dynamic> metrics,
  LighthouseNetTAHeroTrend trend,
) {
  double last(List<double> s) => s.isEmpty ? 0 : s.last;
  metrics['netTaSeries'] = trend.netTa;
  metrics['netTaOperatingSeries'] = trend.operating;
  metrics['netTaFinancingSeries'] = trend.financing;
  metrics['netTaOpCostSeries'] = trend.operatingCost;
  metrics['netTaProjectCostSeries'] = trend.projectCost;
  metrics['netTaBizCostSeries'] = trend.businessCost;
  metrics['netTaProjectBizSeries'] = trend.projectAndBusiness;
  metrics['netTaSeriesLabels'] = trend.labels;
  metrics['netTaSeriesTitle'] = trend.title;
  metrics['netTaSeriesRangeLabel'] = trend.rangeLabel;
  metrics['netTaOperating'] = last(trend.operating);
  metrics['netTaFinancing'] = last(trend.financing);
  metrics['netTaOpCost'] = last(trend.operatingCost);
  metrics['netTaProjectBiz'] = last(trend.projectAndBusiness);
}

double? lighthouseSeriesSignedDeltaPct(List<double> series) {
  if (series.length < 2) return null;
  final prev = series[series.length - 2];
  final cur = series.last;
  if (prev.abs() < 1e-9) return null;
  return (cur - prev) / prev.abs() * 100;
}

/// 与后端 absDeltaPct 同口径：上期为 0 则没有环比。
double? lighthouseSignedDeltaPct(double current, double previous) {
  if (previous.abs() < 1e-9) return null;
  final pct = (current - previous) / previous.abs() * 100;
  if (pct.abs() < 1e-9) return null;
  return pct;
}

/// 用本期金额和行上环比反推上期。prev = cur / (1 + pct/100)。
/// 上期为负时这个式子不成立，调用方应优先用 prevProfit。
double? lighthouseRecoverPreviousAmount({
  required double current,
  double? deltaPct,
}) {
  if (deltaPct == null) return null;
  final denom = 1 + deltaPct / 100;
  if (denom.abs() < 1e-12) return null;
  final prev = current / denom;
  if (prev.isNaN || prev.isInfinite) return null;
  return prev;
}

double _lighthouseRowAmount(Map<String, dynamic> row, String key) {
  switch (key) {
    case 'cost':
    case 'businessCost':
      return (row['cost'] as num?)?.toDouble() ??
          (row['operatingCost'] as num?)?.toDouble() ??
          0;
    case 'totalCost':
    case 'costTotal':
      return (row['totalCost'] as num?)?.toDouble() ??
          (row['costTotal'] as num?)?.toDouble() ??
          0;
    case 'verifiedSales':
      return (row['verifiedSales'] as num?)?.toDouble() ?? 0;
    default:
      return (row[key] as num?)?.toDouble() ?? 0;
  }
}

String _lighthouseDeltaLookupKey(String key) {
  return switch (key) {
    'costTotal' => 'totalCost',
    'businessCost' => 'cost',
    _ => key,
  };
}

double? _lighthouseRowDeltaPct(Map<String, dynamic> row, String key) {
  if (row['_deltaAvailable'] == false) return null;
  final lookup = _lighthouseDeltaLookupKey(key);
  final deltas = row['deltas'];
  if (deltas is Map) {
    final raw = deltas[lookup] ?? (lookup == key ? null : deltas[key]);
    if (raw is num) return raw.toDouble();
    if (raw is Map && raw['pct'] is num) return (raw['pct'] as num).toDouble();
  }
  if (key == 'profit' && row['deltaPct'] is num) {
    return (row['deltaPct'] as num).toDouble();
  }
  return null;
}

double? _lighthouseRowPreviousAmount(Map<String, dynamic> row, String key) {
  if (key == 'profit') {
    final prev = row['prevProfit'];
    if (prev is num) return prev.toDouble();
    return null;
  }
  return lighthouseRecoverPreviousAmount(
    current: _lighthouseRowAmount(row, key),
    deltaPct: _lighthouseRowDeltaPct(row, key),
  );
}

/// 筛选后的账本行重算 Hero 环比：先加总本期/上期金额，再算相对涨幅。
/// 毛利率 / 净利率（rate）返回百分点差，不是相对涨幅。
double? lighthouseAggregateRowsDeltaPct(
  Iterable<Map<String, dynamic>> rows, {
  required String key,
  bool usesSalesGrossMargin = false,
  bool usesGmvGrossMargin = false,
}) {
  final isRate = key == 'rate' || key == 'grossMargin' || key == 'spreadRate';
  if (isRate) {
    var profit = 0.0, prevProfit = 0.0;
    var totalCost = 0.0, prevTotalCost = 0.0;
    var sales = 0.0, prevSales = 0.0;
    var verified = 0.0, prevVerified = 0.0;
    var gmv = 0.0, prevGmv = 0.0;
    var revenue = 0.0, prevRevenue = 0.0;
    var net = 0.0, prevNet = 0.0;
    var netPrevKnown = true;
    var hasPrev = false;
    for (final row in rows) {
      profit += _lighthouseRowAmount(row, 'profit');
      net += _lighthouseRowAmount(row, 'netProfit');
      final pNet = _lighthouseRowPreviousAmount(row, 'netProfit');
      if (pNet == null) {
        netPrevKnown = false;
      } else {
        prevNet += pNet;
      }
      totalCost += _lighthouseRowAmount(row, 'totalCost');
      sales += _lighthouseRowAmount(row, 'sales');
      verified += _lighthouseRowAmount(row, 'verifiedSales');
      gmv += _lighthouseRowAmount(row, 'gmv');
      revenue += _lighthouseRowAmount(row, 'revenue');
      final pProfit = _lighthouseRowPreviousAmount(row, 'profit');
      final pCost = _lighthouseRowPreviousAmount(row, 'totalCost');
      final pSales = _lighthouseRowPreviousAmount(row, 'sales');
      final pVerified = _lighthouseRowPreviousAmount(row, 'verifiedSales');
      final pGmv = _lighthouseRowPreviousAmount(row, 'gmv');
      if (usesGmvGrossMargin && pGmv == null) return null;
      final pRevenue = _lighthouseRowPreviousAmount(row, 'revenue');
      if (pProfit != null) {
        prevProfit += pProfit;
        hasPrev = true;
      }
      if (pCost != null) prevTotalCost += pCost;
      if (pSales != null) prevSales += pSales;
      if (pVerified != null) prevVerified += pVerified;
      if (pGmv != null) prevGmv += pGmv;
      if (pRevenue != null) prevRevenue += pRevenue;
    }
    if (!hasPrev) return null;
    // 净利率要上期净利润；推不出来就不给环比，不拿利润顶。
    if (key == 'rate' && !netPrevKnown) return null;
    double rate(
      double p,
      double cost,
      double s,
      double v,
      double rev,
      double g,
      double n,
    ) {
      final marginBase = usesGmvGrossMargin
          ? g
          : usesSalesGrossMargin
          ? s
          : v;
      switch (key) {
        case 'rate':
          // 净利率 = 净利润 ÷ 毛利率同一个分母（2026-11-23 起替代 ROI）。
          return marginBase.abs() < 50 ? 0 : n / marginBase * 100;
        case 'grossMargin':
          final base = usesGmvGrossMargin
              ? g
              : usesSalesGrossMargin
              ? s
              : v;
          return base.abs() < 50 ? 0 : p / base * 100;
        case 'spreadRate':
          final anchor = v > 0 ? v : s;
          return anchor <= 0 ? 0 : rev / anchor * 100;
        default:
          return 0;
      }
    }

    final cur = rate(profit, totalCost, sales, verified, revenue, gmv, net);
    final prev = rate(
      prevProfit,
      prevTotalCost,
      prevSales,
      prevVerified,
      prevRevenue,
      prevGmv,
      prevNet,
    );
    final pp = cur - prev;
    if (pp.abs() < 1e-9) return null;
    return pp;
  }

  var current = 0.0;
  var previous = 0.0;
  var hasPrev = false;
  for (final row in rows) {
    current += _lighthouseRowAmount(row, key);
    final prev = _lighthouseRowPreviousAmount(row, key);
    if (prev == null) continue;
    previous += prev;
    hasPrev = true;
  }
  if (!hasPrev) return null;
  return lighthouseSignedDeltaPct(current, previous);
}

int lighthouseNetTASecondaryCount(Map<String, dynamic> row) {
  final secondaries = (row['secondaries'] as List? ?? const [])
      .whereType<Map>()
      .where((e) => (e['name']?.toString() ?? '').isNotEmpty)
      .length;
  return secondaries == 0 ? 1 : secondaries;
}

const lighthouseLedgerSummaryMetricKeys = <String>[
  'sales',
  'verifiedSales',
  'prepaid',
  'profit',
  'gmv',
  'costTotal',
  'revenue',
  'netTa',
];

/// 产品 / 供给 / 渠道默认金刚位：左列规模，右列经营结果。
/// 第三行成本合计 / 收入。满减券、中石化、点播（积分）、会员套餐订阅、民营加油把核销额换成 GMV。
const lighthouseLedgerSummaryMetricRows = <List<String>>[
  ['sales', 'prepaid'],
  ['verifiedSales', 'profit'],
  ['costTotal', 'revenue'],
];

/// 账本格可点开走势的指标，与主 Hero 格子同一批。
const lighthouseLedgerSoloTrendKeys = <String>{
  'sales',
  'verifiedSales',
  'gmv',
  'totalCost',
  'costTotal',
  'projectCost',
  'cost',
  'prepaid',
  'profit',
  'netProfit',
  'revenue',
  'spread',
  'grossMargin',
  'rate',
};

bool lighthouseLedgerMetricOpensSoloTrend(String key) =>
    lighthouseLedgerSoloTrendKeys.contains(key);

/// 点同一格收起；点另一格切换到那一条。
String? lighthouseLedgerSoloTrendAfterTap(String? current, String tapped) {
  if (!lighthouseLedgerMetricOpensSoloTrend(tapped)) return current;
  return current == tapped ? null : tapped;
}

/// Hero 用 `totalCost`、账本摘要用 `costTotal`，点开后要当成同一格。
bool lighthouseLedgerMetricKeysMatch(String? a, String b) {
  if (a == null || a.isEmpty) return false;
  if (a == b) return true;
  return lighthouseHeroFormulaCanonicalKey(a) ==
      lighthouseHeroFormulaCanonicalKey(b);
}

/// 总图槽位 → 账本格 key。成本槽用账本的 `costTotal`（Hero 格子是 `totalCost`）。
String? lighthouseLedgerMetricFromTrendSlot(
  String? slot, {
  required String scaleKey,
  required String scaleAltKey,
}) {
  switch (slot) {
    case 'profit':
      return 'profit';
    case 'revenue':
      return 'revenue';
    case 'cost':
      return 'costTotal';
    case 'scale':
      return scaleKey;
    case 'scaleAlt':
      return scaleAltKey.isEmpty ? scaleKey : scaleAltKey;
    case 'costAlt':
      return 'gmv';
    default:
      return null;
  }
}

/// 保留产品专用名称供既有调用使用，三维实际共用同一布局。
const lighthouseProductLedgerSummaryMetricRows =
    lighthouseLedgerSummaryMetricRows;

/// 供给卡片追加资金池预览；产品 / 渠道维度不展示。
/// 收起行：总资产金额 | 票税（资管标签二应开/实开/原件）。展开明细仍按日清/月结决定是否含发票块。
bool lighthouseLedgerShowsFundPoolPreview(String tab) => tab.trim() == 'supply';

/// 标签二的一行省份资金数据。金额单位沿用接口的「元」，税率为百分数。
class LighthouseFundPoolAmounts {
  const LighthouseFundPoolAmounts({
    this.endingPrepaymentBalance,
    this.endingReceivableRebate,
    this.fundPoolBalance,
    this.inventoryVoucherBalance,
    this.contractVoucherBalance,
    this.systemDifference,
    this.inTransitFunds,
    this.regulatoryAccountBalance,
    this.totalAssets,
    this.invoiceToIssue,
    this.invoiceIssued,
    this.invoiceTaxRate,
    this.invoiceOriginals = const [],
    this.advanceVoucherBalance,
  });

  final double? endingPrepaymentBalance;
  final double? endingReceivableRebate;
  final double? fundPoolBalance;
  final double? inventoryVoucherBalance;
  final double? contractVoucherBalance;
  final double? systemDifference;
  final double? inTransitFunds;
  final double? regulatoryAccountBalance;
  final double? totalAssets;
  final double? invoiceToIssue;
  final double? invoiceIssued;
  final double? invoiceTaxRate;
  final List<String> invoiceOriginals;
  final double? advanceVoucherBalance;

  static LighthouseFundPoolAmounts? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    return LighthouseFundPoolAmounts(
      endingPrepaymentBalance: _asOptionalDouble(
        raw['endingPrepaymentBalance'],
      ),
      endingReceivableRebate: _asOptionalDouble(raw['endingReceivableRebate']),
      fundPoolBalance: _asOptionalDouble(raw['fundPoolBalance']),
      inventoryVoucherBalance: _asOptionalDouble(
        raw['inventoryVoucherBalance'],
      ),
      contractVoucherBalance: _asOptionalDouble(raw['contractVoucherBalance']),
      systemDifference: _asOptionalDouble(raw['systemDifference']),
      inTransitFunds: _asOptionalDouble(raw['inTransitFunds']),
      regulatoryAccountBalance: _asOptionalDouble(
        raw['regulatoryAccountBalance'],
      ),
      totalAssets: _asOptionalDouble(raw['totalAssets']),
      invoiceToIssue: _asOptionalDouble(raw['invoiceToIssue']),
      invoiceIssued: _asOptionalDouble(raw['invoiceIssued']),
      invoiceTaxRate: _asOptionalDouble(raw['invoiceTaxRate']),
      invoiceOriginals: _asStringList(raw['invoiceOriginals']),
      advanceVoucherBalance: _asOptionalDouble(raw['advanceVoucherBalance']),
    );
  }
}

double? _asOptionalDouble(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

List<String> _asStringList(dynamic v) {
  if (v == null) return const [];
  if (v is String) return _splitUrlText(v);
  if (v is Map) {
    final one = _urlFromMap(v);
    return one == null ? const [] : [one];
  }
  if (v is! List) return const [];
  return [for (final item in v) ..._asStringList(item)];
}

List<String> _splitUrlText(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return const [];
  if (!text.contains(',')) return [text];
  return [
    for (final part in text.split(','))
      if (part.trim().isNotEmpty) part.trim(),
  ];
}

String? _urlFromMap(Map raw) {
  for (final key in const [
    'url',
    'fileUrl',
    'file_url',
    'originalUrl',
    'photoUrl',
    'src',
    'path',
  ]) {
    final value = raw[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  for (final nested in const ['file', 'image', 'photo', 'original']) {
    final value = raw[nested];
    if (value is Map) {
      final inner = _urlFromMap(value);
      if (inner != null) return inner;
    }
  }
  return null;
}

/// 将 `/fund-pool` 的 `byProvince` 解析为可匹配 map。
Map<String, LighthouseFundPoolAmounts> lighthouseParseFundPoolByProvince(
  dynamic raw,
) {
  if (raw is! Map) return const {};
  final out = <String, LighthouseFundPoolAmounts>{};
  raw.forEach((key, value) {
    final name = key?.toString().trim() ?? '';
    if (name.isEmpty) return;
    final amounts = LighthouseFundPoolAmounts.fromJson(value);
    if (amounts != null) out[name] = amounts;
  });
  return out;
}

/// 供给行名 → 标签二省份：精确匹配，再双向包含模糊匹配；合计行不参与模糊。
LighthouseFundPoolAmounts? lighthouseLookupFundPool(
  Map<String, LighthouseFundPoolAmounts> byProvince,
  String rowName,
) {
  final name = rowName.trim();
  if (name.isEmpty || byProvince.isEmpty) return null;
  final exact = byProvince[name];
  if (exact != null) return exact;
  for (final entry in byProvince.entries) {
    if (entry.key == '__TOTAL__') continue;
    final key = entry.key.trim();
    if (key.isEmpty) continue;
    if (key.contains(name) || name.contains(key)) return entry.value;
  }
  return null;
}

/// 标签二返回元；灯塔统一展示为 `12.3万` / `1.20亿`。
String lighthouseFormatFundPoolWan(double? amount) {
  final parts = lighthouseFormatFundPoolWanParts(amount);
  return '${parts.number}${parts.unit}';
}

/// 拆成数字 / 单位，便于与上方指标格一样：数字加粗、单位常规字重。
({String number, String unit}) lighthouseFormatFundPoolWanParts(
  double? amount,
) {
  if (amount == null) return (number: '—', unit: '');
  final sign = amount < 0 ? '-' : '';
  final wan = amount.abs() / 10000;
  if (wan >= 10000) {
    return (number: '$sign${(wan / 10000).toStringAsFixed(2)}', unit: '亿');
  }
  if (wan >= 1000) {
    return (number: '$sign${wan.toStringAsFixed(0)}', unit: '万');
  }
  if (wan >= 1) {
    return (number: '$sign${wan.toStringAsFixed(1)}', unit: '万');
  }
  return (number: '$sign${wan.toStringAsFixed(2)}', unit: '万');
}

String lighthouseFormatFundPoolRate(double? rate) {
  if (rate == null) return '—';
  return '${rate.toStringAsFixed(rate == rate.roundToDouble() ? 0 : 2)}%';
}

/// 日 / 周 / 月 / 季 / 年 / 自定义区间展开区都带发票块（原件、应开、实开）。
bool lighthouseFundPoolShowsInvoice(String _) => true;

enum LighthouseFundPoolSectionKind { invoice, assets, funds, vouchers, recon }

class LighthouseFundPoolMetricSpec {
  const LighthouseFundPoolMetricSpec(this.key, this.label);
  final String key;
  final String label;
}

class LighthouseFundPoolSectionSpec {
  const LighthouseFundPoolSectionSpec({
    required this.kind,
    required this.title,
    required this.metrics,
    this.flowStartIndex,
  });
  final LighthouseFundPoolSectionKind kind;
  final String title;
  final List<LighthouseFundPoolMetricSpec> metrics;

  /// 从第几格开始是**流量**（一段时间的增量），前面的都是**存量**（时点余额）。
  ///
  /// null = 整张卡同一种量，不画分隔。只有资产卡是混的：资产合计是余额，
  /// 两条新增利润是区间累计。存量能相加（资产合计就是几项余额之和），
  /// 流量加不进去 —— 中间一条细线 + 一个「期间新增」的小字，
  /// 比给七个存量格各挂一个「存量」角标省事得多，也不用教用户会计名词。
  final int? flowStartIndex;
}

class LighthouseFundPoolRowSpec {
  const LighthouseFundPoolRowSpec(this.left, [this.right]);
  final LighthouseFundPoolSectionSpec left;
  final LighthouseFundPoolSectionSpec? right;
}

class LighthouseFundPoolPreviewMetric {
  const LighthouseFundPoolPreviewMetric(this.key, this.label);
  final String key;
  final String label;
}

/// 收起行两块并列：左总资产、右票税（不进资产等式；数据来自资管标签二）。
List<LighthouseFundPoolPreviewMetric> lighthouseFundPoolPreviewMetrics() {
  return const [
    LighthouseFundPoolPreviewMetric('totalAssets', '总资产金额'),
    // 票税收成单值格：预览行里只放应开发票金额，和左边总资产同一个形状。
    // 实开 / 发票原件在展开的「发票」分区里有，预览行不必挤三行。
    LighthouseFundPoolPreviewMetric('invoiceToIssue', '票税 · 应开'),
  ];
}

const lighthouseFundPoolInvoiceSection = LighthouseFundPoolSectionSpec(
  kind: LighthouseFundPoolSectionKind.invoice,
  title: '发票',
  metrics: [
    LighthouseFundPoolMetricSpec('invoiceOriginals', '发票原件'),
    LighthouseFundPoolMetricSpec('invoiceToIssue', '应开发票金额'),
    LighthouseFundPoolMetricSpec('invoiceIssued', '实开金额'),
  ],
);

/// 卡上用业务名称（已入账 / 待入账 / 期末应收返利 / 在手券 / 同步在途 / 已预支 /
/// 可动用额度 / 券资产 / 期末预付 / 对账差额 / 账面资产），对应原来的
/// 现金·监管户 / 现金·在途 / 应收资金 / 库存券 / 同步券 / 预支券 /
/// 资金池可用 / 库存/同步券 / 期末预付款余额 / 系统差异 / 资产合计。
///
/// 资产卡 = 存量 + 增量。
///
/// 原来只有资产合计一个数，和左边四格的对账卡并排，整张卡三分之二是空的。
/// 更重要的是：这两条利润是**流量**（一段时间赚了多少），其余七个数全是
/// **存量**（某一时点的余额）——混在资金卡里，读的人会以为它也是余额。
/// 放在资产合计旁边，一张卡回答「手上有多少 / 最近赚了多少」，两种量各就各位。
const lighthouseFundPoolAssetsSection = LighthouseFundPoolSectionSpec(
  kind: LighthouseFundPoolSectionKind.assets,
  title: '资产',
  metrics: [
    LighthouseFundPoolMetricSpec('totalAssets', '账面资产'),
    LighthouseFundPoolMetricSpec('profitMonth', '本月利润'),
    LighthouseFundPoolMetricSpec('profitDay', '今日利润'),
  ],
  flowStartIndex: 1,
);

/// 分隔线上的小字。用「期间新增」不用「流量」—— 会计名词对着数字读没人懂。
const String lighthouseFundPoolFlowDividerLabel = '期间利润';

/// 按「增长」显示的格子：数字前挂 ↑ / ↓，正负吃涨跌色。
///
/// 其余格子都是余额，是中性的量，染色只会把「负数」和「变差」搞混；
/// 这两条本身就是增量，方向才是它要说的事。
const lighthouseFundPoolGrowthMetricKeys = <String>{'profitMonth', 'profitDay'};

const lighthouseFundPoolFundsSection = LighthouseFundPoolSectionSpec(
  kind: LighthouseFundPoolSectionKind.funds,
  title: '资金',
  metrics: [
    LighthouseFundPoolMetricSpec('regulatoryAccountBalance', '已入账'),
    LighthouseFundPoolMetricSpec('inTransitFunds', '待入账'),
    LighthouseFundPoolMetricSpec('endingReceivableRebate', '期末应收返利'),
    // 占位：口径和数据源都还没定，先把格子留出来，取不到值显示「—」。
    LighthouseFundPoolMetricSpec('turnoverDays', '周转周期'),
  ],
);

/// 值不来自 `/fund-pool` 的格子 —— 由调用方按省份另行喂进来。
const lighthouseFundPoolExternalMetricKeys = <String>{
  'profitMonth',
  'profitDay',
};

/// 供给行名 → 省份 map 的取值，口径和 [lighthouseLookupFundPool] 一致：
/// 先精确，再双向包含模糊匹配，合计行不参与模糊。
double? lighthouseLookupProvinceAmount(
  Map<String, double> byProvince,
  String rowName,
) {
  final name = rowName.trim();
  if (name.isEmpty || byProvince.isEmpty) return null;
  final exact = byProvince[name];
  if (exact != null) return exact;
  for (final entry in byProvince.entries) {
    if (entry.key == '__TOTAL__') continue;
    final key = entry.key.trim();
    if (key.isEmpty) continue;
    if (key.contains(name) || name.contains(key)) return entry.value;
  }
  return null;
}

const lighthouseFundPoolVouchersSection = LighthouseFundPoolSectionSpec(
  kind: LighthouseFundPoolSectionKind.vouchers,
  title: '券',
  metrics: [
    LighthouseFundPoolMetricSpec('inventoryVoucherBalance', '在手券'),
    LighthouseFundPoolMetricSpec('contractVoucherBalance', '同步在途'),
    LighthouseFundPoolMetricSpec('advanceVoucherBalance', '已预支'),
  ],
);

const lighthouseFundPoolReconSection = LighthouseFundPoolSectionSpec(
  kind: LighthouseFundPoolSectionKind.recon,
  title: '期末预付款对账',
  metrics: [
    LighthouseFundPoolMetricSpec('fundPoolBalance', '可动用额度'),
    LighthouseFundPoolMetricSpec('stockAndSyncVouchers', '券资产'),
    LighthouseFundPoolMetricSpec('systemDifference', '对账差额'),
    LighthouseFundPoolMetricSpec('endingPrepaymentBalance', '期末预付'),
  ],
);

/// ── Hero 指标格的关联关系 ────────────────────────────────────────────
///
/// 13 个格子都能点：走势切到这一项，有口径的同时打开底部公式行。
/// 算出来的格子会点亮来源、压暗无关格；取数项只出式子，不压暗别人。
enum LighthouseHeroFormulaRole { plus, minus, numerator, denominator }

/// 角标文案 —— 毛利率点亮「利润」当分子、净利率点亮「净利润」当分子，分母同为核销额，
/// 光靠点亮分不出谁除谁。
String lighthouseHeroFormulaRoleBadge(LighthouseHeroFormulaRole role) =>
    switch (role) {
      LighthouseHeroFormulaRole.plus => '+',
      LighthouseHeroFormulaRole.minus => '−',
      LighthouseHeroFormulaRole.numerator => '分子',
      LighthouseHeroFormulaRole.denominator => '分母',
    };

class LighthouseHeroFormulaSource {
  const LighthouseHeroFormulaSource(this.key, this.role);
  final String key;
  final LighthouseHeroFormulaRole role;
}

class LighthouseHeroFormula {
  const LighthouseHeroFormula({
    required this.resultKey,
    required this.result,
    required this.expression,
    required this.sources,
    this.substitutes = true,
  });

  final String resultKey;
  final String result;

  /// 空格分词，运算符单独成词。
  final String expression;
  final List<LighthouseHeroFormulaSource> sources;

  /// 底部那行右边是否把数代进去。
  ///
  /// 利润这条按口径挂上，但代进去是 `收入 − 成本合计 = 147.7`，
  /// 而格子里写着 140.5 —— 界面自己打自己。口径确认前只显示式子。
  final bool substitutes;
}

const lighthouseHeroFormulas = <LighthouseHeroFormula>[
  LighthouseHeroFormula(
    resultKey: 'sales',
    result: '销售额',
    expression: '下单张数 × 面值',
    sources: [],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'verifiedSales',
    result: '核销额',
    expression: '核销张数 × 面值',
    sources: [],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'gmv',
    result: 'GMV',
    expression: '撮合交易额',
    sources: [],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'totalCost',
    result: '成本合计',
    expression: '项目成本 + 业务成本',
    sources: [
      LighthouseHeroFormulaSource(
        'projectCost',
        LighthouseHeroFormulaRole.plus,
      ),
      LighthouseHeroFormulaSource('cost', LighthouseHeroFormulaRole.plus),
    ],
  ),
  LighthouseHeroFormula(
    resultKey: 'projectCost',
    result: '项目成本',
    expression: '利润对应成本',
    sources: [],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'cost',
    result: '业务成本',
    expression: '账单三级 BUSINESS_COST',
    sources: [],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'prepaid',
    result: '预收净增',
    // 「销售额 − 核销额」是会上的业务定义，但现网数字对不上：
    // 供给维 销售额 1575.0万 − 核销额 762.5万 = 812.5万，而预收净增显示 22.63万，
    // 差 36 倍；换一组（438.1 − 321.7 = 116.4 vs 5.74）差 20 倍，不是偶然。
    // 代码里也只是直读 prepaid 字段，没有做这个减法。
    //
    // 把那条式子写在界面上，用户拿旁边两个格子一减就能发现对不上 ——
    // 界面自己打自己。口径核清楚之前如实标「待核」。
    // v23 · 界面上不露字段名 prepaid；仍如实标明口径未核。
    expression: '系统直出数 · 口径核对中',
    sources: [
      LighthouseHeroFormulaSource('sales', LighthouseHeroFormulaRole.plus),
      LighthouseHeroFormulaSource(
        'verifiedSales',
        LighthouseHeroFormulaRole.minus,
      ),
    ],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'profit',
    result: '利润',
    expression: '收入 − 成本合计',
    sources: [
      LighthouseHeroFormulaSource('revenue', LighthouseHeroFormulaRole.plus),
      LighthouseHeroFormulaSource('totalCost', LighthouseHeroFormulaRole.minus),
    ],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'netProfit',
    result: '净利润',
    expression: '利润 − 业务成本',
    sources: [
      LighthouseHeroFormulaSource('profit', LighthouseHeroFormulaRole.plus),
      LighthouseHeroFormulaSource('cost', LighthouseHeroFormulaRole.minus),
    ],
  ),
  LighthouseHeroFormula(
    resultKey: 'revenue',
    result: '收入',
    expression: '核销额 × 利差率',
    sources: [],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'spread',
    result: '利差',
    expression: '已核销利差',
    sources: [],
    substitutes: false,
  ),
  LighthouseHeroFormula(
    resultKey: 'grossMargin',
    result: '毛利率',
    expression: '利润 ÷ 核销额',
    sources: [
      LighthouseHeroFormulaSource(
        'profit',
        LighthouseHeroFormulaRole.numerator,
      ),
      LighthouseHeroFormulaSource(
        'verifiedSales',
        LighthouseHeroFormulaRole.denominator,
      ),
    ],
  ),
  LighthouseHeroFormula(
    resultKey: 'rate',
    // 2026-11-23 · 这一格从 ROI 换成净利率（字段名还叫 rate）：净利润 ÷ 核销额，
    // 分母和毛利率同一个（运营商 ÷ 销售额、部分产品 ÷ GMV，见 lighthouseHeroFormulaForKey）。
    result: '净利率',
    expression: '净利润 ÷ 核销额',
    sources: [
      LighthouseHeroFormulaSource(
        'netProfit',
        LighthouseHeroFormulaRole.numerator,
      ),
      LighthouseHeroFormulaSource(
        'verifiedSales',
        LighthouseHeroFormulaRole.denominator,
      ),
    ],
  ),
];

const lighthouseGrossMarginFormulaSales = LighthouseHeroFormula(
  resultKey: 'grossMargin',
  result: '毛利率',
  expression: '利润 ÷ 销售额',
  sources: [
    LighthouseHeroFormulaSource('profit', LighthouseHeroFormulaRole.numerator),
    LighthouseHeroFormulaSource('sales', LighthouseHeroFormulaRole.denominator),
  ],
);

String lighthouseHeroFormulaCanonicalKey(String metricKey) =>
    switch (metricKey) {
      'costTotal' => 'totalCost',
      'businessCost' => 'cost',
      _ => metricKey,
    };

LighthouseHeroFormula? lighthouseHeroFormulaForKey(
  String metricKey, {
  String? group,
  String? product,
  String? basis,
}) {
  final canonical = lighthouseHeroFormulaCanonicalKey(metricKey);
  // 净利率：分母跟毛利率走。
  if (canonical == 'rate') {
    final den = lighthouseGrossMarginDenominatorKey(
      product: product,
      basis: basis,
      group: group,
    );
    if (den != 'verifiedSales') {
      return LighthouseHeroFormula(
        resultKey: 'rate',
        result: '净利率',
        expression: '净利润 ÷ ${den == 'gmv' ? 'GMV' : '销售额'}',
        sources: [
          const LighthouseHeroFormulaSource(
            'netProfit',
            LighthouseHeroFormulaRole.numerator,
          ),
          LighthouseHeroFormulaSource(
            den,
            LighthouseHeroFormulaRole.denominator,
          ),
        ],
      );
    }
  }
  if (canonical == 'grossMargin' &&
      lighthouseGrossMarginDenominatorKey(
            product: product,
            basis: basis,
            group: group,
          ) ==
          'gmv') {
    return const LighthouseHeroFormula(
      resultKey: 'grossMargin',
      result: '毛利率',
      expression: '利润 ÷ GMV',
      sources: [
        LighthouseHeroFormulaSource(
          'profit',
          LighthouseHeroFormulaRole.numerator,
        ),
        LighthouseHeroFormulaSource(
          'gmv',
          LighthouseHeroFormulaRole.denominator,
        ),
      ],
    );
  }
  if (canonical == 'grossMargin' && lighthouseGrossMarginUsesSales(group)) {
    return lighthouseGrossMarginFormulaSales;
  }
  for (final f in lighthouseHeroFormulas) {
    if (f.resultKey == canonical) return f;
  }
  return null;
}

/// 点格子：走势和口径一起切；再点同一格收起。
({String? focus, String? trace}) lighthouseHeroMetricActivateAfterTap(
  String? currentFocus,
  String tapped,
) {
  final focus = lighthouseHeroTrendFocusAfterTap(currentFocus, tapped);
  if (focus == null) return (focus: null, trace: null);
  final hasFormula = lighthouseHeroFormulaForKey(tapped) != null;
  return (focus: focus, trace: hasFormula ? tapped : null);
}

/// 追溯中这一格扮演什么角色；不参与返回 null。
LighthouseHeroFormulaRole? lighthouseHeroTraceRole(
  String? traced,
  String metricKey, {
  String? group,
  String? product,
  String? basis,
}) {
  if (traced == null) return null;
  final formula = lighthouseHeroFormulaForKey(
    traced,
    group: group,
    product: product,
    basis: basis,
  );
  if (formula == null) return null;
  for (final source in formula.sources) {
    if (source.key == metricKey) return source.role;
  }
  return null;
}

/// 追溯时无关的格子压暗 —— 只加亮的话，13 个里亮 2 个还是要找。
/// 取数项没有来源格，压暗整屏没有信息量，只出式子。
bool lighthouseHeroTraceDims(
  String? traced,
  String metricKey, {
  String? group,
  String? product,
  String? basis,
}) {
  if (traced == null) return false;
  if (traced == metricKey) return false;
  final formula = lighthouseHeroFormulaForKey(
    traced,
    group: group,
    product: product,
    basis: basis,
  );
  if (formula == null || formula.sources.isEmpty) return false;
  return lighthouseHeroTraceRole(
        traced,
        metricKey,
        group: group,
        product: product,
        basis: basis,
      ) ==
      null;
}

/// 点同一格收起；点另一个结果格切过去；点没有公式的键不动。
String? lighthouseHeroTraceAfterTap(String? current, String tappedKey) {
  if (lighthouseHeroFormulaForKey(tappedKey) == null) return current;
  return current == tappedKey ? null : tappedKey;
}

/// ── 标签对账状态 ────────────────────────────────────────────────
///
/// 对账**全部在资管后台做**，灯塔只呈现结果，不提供任何确认操作 ——
/// 这是会上唯一被明确否掉的方案（「沙丘前端应该是呈现不能去操作」）。
///
/// 状态不是布尔。对账按笔（或按财务项目）进行，标签是聚合的：一个省下 200 笔，
/// 对完 3 笔是「有对账」，全对完也是「有对账」，一个绿勾分不出来。
/// 参照银行流水子表现网分布（已拆分仅占 1%），按「有没有对账记录」打勾会绿成
/// 一片而绝大部分钱没对 —— 那比不显示还糟。所以必须带金额覆盖率。
/// 四态。`overdue` 是 D+N 账期机制存在的全部理由 ——
/// 「还在账期内正常等」和「超期没到」必须分开，否则等于没有这把尺子。
///
/// 原话可以当验收标准：「为什么同意他在 D+2 之内不显示风险事项」。
/// 账期内不报风险，超期才报，两者共用一个颜色就把这句话作废了。
/// 资管侧的一条对账备注。灯塔**只读**——会上唯一被否掉的方案就是让灯塔去操作，
/// 所以这里没有输入框、没有回复、没有已读。
///
/// 它回答的是 chip 回答不了的那个问题：为什么没对完。
/// 「未对账 2」只说有事，不说什么事；「对方账单未出，等下午再核」是能直接
/// 拿去问人的东西。差异的解释本来就写在资管里，搬过来看一眼，别让人再登一次。
class LighthouseReconComment {
  const LighthouseReconComment({
    required this.content,
    this.author = '',
    this.time = '',
    this.source = '资管',
    this.targetName = '',
    this.stage = '',
    this.isReject = false,
  });

  final String content;
  final String author;

  /// 后端给已格式化的串（`HH:mm` 或 `MM-dd HH:mm`）。
  /// 灯塔不做时区和相对时间的换算 —— 换算错了比不显示更糟。
  final String time;
  final String source;

  /// 备注指向的对象，例如「中智关爱通」。省内多个主体时靠它区分。
  final String targetName;

  /// 哪一环节写的：财务 / 业务 / 运营。标签三的新接口才有，标签二为空。
  final String stage;

  /// 这条是不是**驳回**。
  ///
  /// 新标签三接口不给超期数据，界面上的红色就只剩这一个来源 ——
  /// 驳回是「有人不认这笔账」，它替代不了「钱该到没到」，但它是目前
  /// 唯一能说「这里出事了」的信号。
  final bool isReject;

  bool get isEmpty => content.trim().isEmpty;

  /// 「资管 · 王艳丽 · 10:12」，缺项自动省略，不留空的分隔点。
  String get headline =>
      [source, author, time].where((s) => s.trim().isNotEmpty).join(' · ');

  String get body =>
      targetName.trim().isEmpty ? content : '${targetName.trim()}：$content';
}

/// `recon.comments` → 列表。非列表、空内容、超过上限的都丢掉。
///
/// 上限 5：面板里只露最新一条 + 「还有 N 条」，全量在资管里。
/// 不设上限的话，一个省挂几十条备注会把整个 JSON 撑起来，而界面一条都不会多显示。
List<LighthouseReconComment> lighthouseParseReconComments(dynamic raw) {
  if (raw is! List) return const [];
  final out = <LighthouseReconComment>[];
  for (final item in raw) {
    if (item is! Map) continue;
    // 资管那边先给的 demo 用的是 snake_case，正式契约走 camelCase。
    // 两种都收：联调期少一次来回，代价只是几个 ?? 。
    String pick(String camel, String snake) =>
        (item[camel] ?? item[snake])?.toString().trim() ?? '';
    final content = pick('content', 'comment_content');
    if (content.isEmpty) continue;
    out.add(
      LighthouseReconComment(
        content: content,
        author: pick('author', 'comment_author'),
        time: pick('time', 'comment_time'),
        source: () {
          final s = pick('source', 'comment_source');
          return s.isEmpty ? '资管' : s;
        }(),
        targetName: pick('targetName', 'target_name'),
        stage: pick('stage', 'stage_label'),
        isReject: item['isReject'] == true || item['is_reject'] == true,
      ),
    );
    if (out.length >= lighthouseReconCommentMax) break;
  }
  return out;
}

const int lighthouseReconCommentMax = 5;

enum LighthouseReconState { none, partial, done, overdue }

/// 结算周期。D+N 按天，M+N 按月（月回款渠道不按天判超期）。
enum LighthouseSettlementKind { day, month }

/// 这一行现在归谁 —— 没对完的时候「找谁」。
///
/// 和 [LighthouseReconStatus.confirmedBy] 是两个人：owner 是「现在归谁、催谁」，
/// confirmedBy 是「谁签的字」。已对账的行两个都有值很正常。
///
/// 会上定的标签三颗粒度是「按财务颗粒度打包分人」—— 分人是这一维的组织方式，
/// 所以人不是附加信息，是标签三的主键之一。
class LighthouseReconOwner {
  const LighthouseReconOwner({this.name = '', this.role = '', this.phone = ''});

  final String name;

  /// 运营 / 财务 / 业务。空串就只显示名字。
  final String role;
  final String phone;

  bool get isEmpty => name.trim().isEmpty;

  /// 「王艳丽 · 运营」。没有角色就只有名字。
  String get label {
    final n = name.trim();
    if (n.isEmpty) return '';
    final r = role.trim();
    return r.isEmpty ? n : '$n · $r';
  }
}

LighthouseReconOwner? lighthouseParseReconOwner(dynamic raw) {
  if (raw is! Map) return null;
  String pick(String key) => raw[key]?.toString().trim() ?? '';
  final owner = LighthouseReconOwner(
    name: pick('name'),
    role: pick('role'),
    phone: pick('phone'),
  );
  // 只有角色没有名字等于没给人 —— 界面上「· 运营」比空着更难看。
  return owner.isEmpty ? null : owner;
}

class LighthouseReconStatus {
  const LighthouseReconStatus({
    required this.state,
    this.coveredAmount = 0,
    this.totalAmount = 0,
    this.confirmedBy = '',
    this.confirmedAt = '',
    this.deepLink = '',
    this.crossCoveredPct,
    this.settlementKind,
    this.settlementDays,
    this.settlementFromProposal = true,
    this.overdueCount = 0,
    this.overdueAmount = 0,
    this.comments = const [],
    this.owner,
    this.confirmedCount = 0,
    this.totalCount = 0,
    this.pendingStageLabel = '',
  });

  final LighthouseReconState state;
  final double coveredAmount;
  final double totalAmount;
  final String confirmedBy;
  final String confirmedAt;

  /// 这行现在归谁。资管没给就是 null，界面上整块不显示 ——
  /// 和 recon 本身一样：没给不等于「没人负责」，不编一个「未分配」出来。
  final LighthouseReconOwner? owner;

  /// 项目数分数 —— **不是金额覆盖率**。
  ///
  /// 资管的新标签三接口（AM-LH-SHUCAI-TAG3V2-RECON-001）不给金额，
  /// 所以「对账 86%」那种金额口径没有数据源了。退而求其次数项目个数：
  /// 一个渠道行下 10 个项目确认完 9 个 = 9/10。
  ///
  /// 界面上必须写「已确认 9/10」，**不能写 90%** —— 百分号在这一屏的
  /// 其它地方全是金额，会被读成钱。
  ///
  /// 标签二（供给）如果将来给金额，仍然走 coveredAmount/totalAmount，
  /// 两种口径共存，靠哪个字段有值决定显示哪种。
  final int confirmedCount;
  final int totalCount;

  /// 卡在哪一步：财务 / 业务 / 运营。全过了或没数据为空串。
  final String pendingStageLabel;

  /// 有没有项目数口径可用。
  bool get hasProjectScore => totalCount > 0;

  /// 有没有驳回。红色的唯一来源（新标签三没有超期数据）。
  bool get hasReject => comments.any((c) => c.isReject);

  /// 「找谁」这句话有没有答案。
  bool get hasOwner => owner != null && !owner!.isEmpty;

  /// 资管后台对应页面。老板明确要的「前面页面映射到后台那个页面」——
  /// 状态只读，但入口在灯塔：看到没对完的，从这里点进去对。
  final String deepLink;

  /// 仅标签二：销售侧（标签三）已覆盖比例，**参考值，不改变自身状态**。
  ///
  /// 会上老板主张「标签三点完就等于标签二点完」，业务侧反对，没有结论。
  /// 两边各对一半：覆盖上老板对（三个标签是同一批交易的三个切面，标签三全确认
  /// 等于所有交易都被摸过一遍）；内容上业务侧对（标签三按**销售额**确认渠道应收，
  /// 标签二按**核销额**确认供给核销和折扣，是两个不同的检查项，中间差着预收和
  /// 供给侧折扣）。所以这里只传导「已被覆盖」，不传导「已确认」。
  final double? crossCoveredPct;

  /// 账期。来自提案的财务板块（结算模式 / 结算周期），对账时不允许另行判断。
  /// 同一个渠道方下不同渠道可能不同（平安有的 D+1 有的 D+2），所以挂在行上。
  final LighthouseSettlementKind? settlementKind;
  final int? settlementDays;

  /// 账期是不是从采购/合作协议自动带出的。
  ///
  /// 会上问过「这个是手填的吗？如果手填，数据会不会不准」——当场没答。
  /// 手填的账期一旦填错，超期判定跟着错，而界面上看不出来。所以这里留一个位：
  /// 非自动带出的，chip 上要能标出来，别让一个手填的 D+5 冒充事实。
  final bool settlementFromProposal;

  /// 超账期仍未到账的笔数与金额。这才是要报红的东西。
  final int overdueCount;
  final double overdueAmount;

  /// 资管侧写的对账备注，最新的在前。只读。
  final List<LighthouseReconComment> comments;

  bool get hasComments => comments.isNotEmpty;

  /// 覆盖率。总额为 0 时返回 null —— 没有分母的百分比不能显示。
  double? get coveredPct {
    if (totalAmount.abs() < 1e-9) return null;
    return coveredAmount / totalAmount * 100;
  }

  double get pendingAmount => totalAmount - coveredAmount;
  bool get hasDeepLink => deepLink.trim().isNotEmpty;
  bool get hasOverdue => overdueCount > 0 || overdueAmount.abs() > 1e-9;

  /// 账期文案：`D+2` / `M+1`。没有账期返回空串。
  String get settlementLabel {
    final days = settlementDays;
    final kind = settlementKind;
    if (days == null || kind == null) return '';
    final prefix = kind == LighthouseSettlementKind.month ? 'M' : 'D';
    return '$prefix+$days';
  }

  /// 主状态只看人对完没有。超期是钱的尺子，不挡「已对账」。
  bool get showsGreen => state == LighthouseReconState.done;
}

LighthouseReconState lighthouseParseReconState(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'done':
    case 'confirmed':
      return LighthouseReconState.done;
    case 'partial':
      return LighthouseReconState.partial;
    case 'overdue':
      return LighthouseReconState.overdue;
  }
  return LighthouseReconState.none;
}

LighthouseSettlementKind? lighthouseParseSettlementKind(String raw) {
  switch (raw.trim().toUpperCase()) {
    case 'D':
    case 'DAY':
      return LighthouseSettlementKind.day;
    case 'M':
    case 'MONTH':
      return LighthouseSettlementKind.month;
  }
  return null;
}

/// 行上的 `recon` 字段 → 状态。字段缺失返回 null，界面上整块不渲染 ——
/// 和银行余额同一套处理：拿不到就当没有，不显示「未对账」。
///
/// 「没有状态」和「未对账」是两件事：前者是资管还没接，后者是接了但没对。
/// 混成一个会让所有行在联调前全变红。
LighthouseReconStatus? lighthouseParseReconStatus(dynamic raw) {
  if (raw is! Map) return null;
  final stateRaw = raw['state']?.toString() ?? '';
  if (stateRaw.trim().isEmpty) return null;
  double num0(String key) => (raw[key] as num?)?.toDouble() ?? 0;
  int int0(String key) => (raw[key] as num?)?.toInt() ?? 0;
  final daysRaw = raw['settlementDays'];
  final crossRaw = raw['crossCoveredPct'];
  return LighthouseReconStatus(
    state: lighthouseParseReconState(stateRaw),
    coveredAmount: num0('coveredAmount'),
    totalAmount: num0('totalAmount'),
    confirmedBy: raw['confirmedBy']?.toString().trim() ?? '',
    confirmedAt: raw['confirmedAt']?.toString().trim() ?? '',
    deepLink: raw['deepLink']?.toString().trim() ?? '',
    crossCoveredPct: crossRaw is num ? crossRaw.toDouble() : null,
    settlementKind: lighthouseParseSettlementKind(
      raw['settlementKind']?.toString() ?? '',
    ),
    settlementDays: daysRaw is num ? daysRaw.toInt() : null,
    settlementFromProposal: raw['settlementFromProposal'] != false,
    overdueCount: int0('overdueCount'),
    overdueAmount: num0('overdueAmount'),
    comments: lighthouseParseReconComments(raw['comments']),
    owner: lighthouseParseReconOwner(raw['owner']),
    confirmedCount: int0('confirmedCount'),
    totalCount: int0('totalCount'),
    pendingStageLabel: raw['pendingStageLabel']?.toString().trim() ?? '',
  );
}

/// 账本维都不挂对账状态。渠道日清月结确认、已确认 / 有驳回一并关掉。
/// 空集合：要临时打开某个维，把 tab 名加回来即可。
const lighthouseReconTabs = <String>{};

bool lighthouseTabHasRecon(String tab) =>
    lighthouseReconTabs.contains(tab.trim());

/// 日清明细 / 三步确认（财务→业务→运营）也不再挂在账本行上。
const lighthouseDailyCloseTabs = <String>{};

bool lighthouseTabHasDailyClose(String tab) =>
    lighthouseDailyCloseTabs.contains(tab.trim());

const lighthouseUnconfirmedRecon = LighthouseReconStatus(
  state: LighthouseReconState.none,
);

/// 账本维都不走对账呈现。解析函数仍留给单测。
LighthouseReconStatus? lighthouseReconStatusForRow(String tab, Object? raw) {
  if (!lighthouseTabHasRecon(tab)) return null;
  return lighthouseParseReconStatus(raw) ?? lighthouseUnconfirmedRecon;
}

/// 本地 debug 预览对账 chip。渠道 / 供给都关掉后不再灌假数据。
const bool lighthouseReconUsesLocalPreview = false;

const lighthouseReconPreviewFixtures = <Map<String, dynamic>>[
  {
    'state': 'partial',
    'confirmedCount': 9,
    'totalCount': 10,
    'pendingStageLabel': '业务',
    'owner': {'name': '卢笛', 'role': '业务'},
    'comments': [
      {
        'content': '渠道账单未出，等下午再核。',
        'author': '卢笛',
        'time': '09-03 10:12',
        'stage': '业务',
      },
    ],
  },
  {
    'state': 'overdue',
    'confirmedCount': 9,
    'totalCount': 10,
    'pendingStageLabel': '业务',
    'owner': {'name': '卢笛', 'role': '业务'},
    'comments': [
      {
        'content': '折扣对不上，驳回。',
        'author': '卢笛',
        'time': '09-02 16:40',
        'stage': '业务',
        'isReject': true,
      },
      {
        'content': '财务已确认金额。',
        'author': '刘雨滴',
        'time': '09-02 10:12',
        'stage': '财务',
      },
    ],
  },
  {
    'state': 'done',
    'confirmedCount': 8,
    'totalCount': 8,
    'owner': {'name': 'LBZ', 'role': '运营'},
    'confirmedBy': 'LBZ',
    'comments': [
      {
        'content': '三步都过了。',
        'author': 'LBZ',
        'time': '09-03 09:01',
        'stage': '运营',
      },
    ],
  },
  {
    'state': 'none',
    'confirmedCount': 0,
    'totalCount': 6,
    'pendingStageLabel': '财务',
    'owner': {'name': '刘雨滴', 'role': '财务'},
  },
  {
    'state': 'partial',
    'coveredAmount': 860000,
    'totalAmount': 1000000,
    'owner': {'name': '王艳丽', 'role': '运营'},
    'comments': [
      {'content': '核销差 2 笔，等供应商补单。', 'author': '王艳丽', 'time': '11:08'},
    ],
  },
  {'state': 'none'},
];

Map<String, dynamic> lighthouseReconPreviewRaw(int index) {
  final n = lighthouseReconPreviewFixtures.length;
  return Map<String, dynamic>.from(lighthouseReconPreviewFixtures[index % n]);
}

/// 行上已有 `recon` 不覆盖。预览关掉或产品维原样返回。
Object? lighthouseReconRawOrPreview({
  required String tab,
  required int index,
  Object? raw,
  bool preview = false,
}) {
  if (!lighthouseTabHasRecon(tab)) return raw;
  if (raw != null) return raw;
  if (!preview) return raw;
  return lighthouseReconPreviewRaw(index);
}

/// chip 上的短文案。
///
/// `done` 不显示百分比 —— 已对账就是 100%，再写个数字是噪音。
/// `partial` 必须显示百分比，这是整个设计的要点。
String lighthouseReconChipLabel(LighthouseReconStatus status) {
  // 驳回优先于一切。新标签三接口没有超期数据，红色只剩这一个来源 ——
  // 一行 10 个项目确认完 9 个，只要有一条驳回也得先说驳回：
  // 老板会上要的是「有不通过的把那个问题暴露出来」。
  if (status.hasReject) return '有驳回';
  switch (status.state) {
    case LighthouseReconState.done:
      return '已对账';
    case LighthouseReconState.partial:
    case LighthouseReconState.overdue:
      // 金额口径优先（标签二）；没有金额才退到项目数口径（标签三）。
      final pct = status.coveredPct;
      if (pct != null) {
        return '对账 ${pct.toStringAsFixed(pct >= 10 ? 0 : 1)}%';
      }
      if (status.hasProjectScore) {
        return '已确认 ${status.confirmedCount}/${status.totalCount}';
      }
      return '对账中';
    case LighthouseReconState.none:
      // 有分数就说分数：「0/10」比「未对账」多告诉一件事 —— 一共有多少个。
      if (status.hasProjectScore) {
        return '已确认 ${status.confirmedCount}/${status.totalCount}';
      }
      return '未对账';
  }
}

/// 「卡在谁那儿」。资管给的是**三个人 + 卡在哪一步**，组合起来才是答案：
/// 「待业务确认 · 卢笛」。这比一个孤立的 owner 准确 —— 老板看到没对完，
/// 下一个动作是找人，要的正是这一句。
///
/// 没有环节或没配人返回空串，界面上整块不显示。
String lighthouseReconPendingWho(LighthouseReconStatus status) {
  final stage = status.pendingStageLabel.trim();
  final who = status.owner?.name.trim() ?? '';
  if (stage.isEmpty && who.isEmpty) return '';
  if (stage.isEmpty) return who;
  if (who.isEmpty) return '待$stage确认';
  return '待$stage确认 · $who';
}

/// 行状态旁始终显示评论条数；没有就是 0。正文只在只读弹层里。
int lighthouseReconCommentEntryCount(LighthouseReconStatus status) =>
    status.comments.length;

/// 账期一句话。界面上只印一个「D+2」，看的人无从知道它在说什么 ——
/// 实际被问到的原话就是「对账周期和 D+2 到底什么关系，不是回款吗」。
///
/// 是回款。D+N 不是对账的周期，是**钱应该什么时候到**的约定：
/// 对账做的是「该到的钱到没到、金额对不对」，D+N 只提供那把尺子 ——
/// 没有它，「还没到账」既可能是正常在途，也可能是出事了，分不出来。
/// 所以这句话要写在界面上，不能指望看的人自己接上。
///
/// 没有账期返回空串。
String lighthouseSettlementExplain(LighthouseReconStatus status) {
  final days = status.settlementDays;
  final kind = status.settlementKind;
  if (days == null || kind == null) return '';
  final when = kind == LighthouseSettlementKind.month
      ? (days == 1 ? '次月结算' : '第 $days 个月结算')
      : '交易后第 $days 天到账';
  final base = '账期 ${status.settlementLabel} · $when，超过未到才算超期';
  // 手填的账期：这句话的可信度取决于它是不是从提案带出来的。
  return status.settlementFromProposal ? base : '$base（人工填写，未核）';
}

/// 一屏行里的超期汇总。
///
/// 会上原话：「如果有不通过的，把那个问题给我暴露出来，是一个还是两个，
/// 在这里面就能看到」。逐行看要翻几十行，所以在列表顶上收一条。
///
/// 只统计**有 recon 数据**的行：字段没接的行不算「没问题」，也不算「有问题」。
class LighthouseReconOverview {
  const LighthouseReconOverview({
    required this.rowsWithStatus,
    required this.overdueRows,
    required this.overdueCount,
    required this.overdueAmount,
    required this.doneRows,
    this.noSettlementRows = 0,
    this.manualSettlementRows = 0,
  });

  final int rowsWithStatus;

  /// 有超期的行数（几个省 / 几个渠道出问题），不是笔数。
  final int overdueRows;

  /// 超期笔数与金额合计。
  final int overdueCount;
  final double overdueAmount;

  /// 已对账行数 —— 与 [LighthouseReconStatus.showsGreen] 同一口径。
  final int doneRows;

  /// 没有账期的行数。会上问的是「D+2 之内不显示风险」，可没有账期的行
  /// 连「之内」都无从算起 —— 它们既不绿也不红，是尺子本身缺了一段。
  final int noSettlementRows;

  /// 账期是人工手填的行数（`settlementFromProposal == false`）。
  /// 会上问过「手填的数据会不会不准」，当场没答。超期判定完全建立在这个数上，
  /// 手填的多，红点的可信度就低 —— 这个数得能被看见。
  final int manualSettlementRows;

  bool get hasAny => rowsWithStatus > 0;
  bool get hasOverdue => overdueRows > 0;
  bool get allGreen => hasAny && doneRows == rowsWithStatus;
}

LighthouseReconOverview lighthouseSummarizeRecon(
  Iterable<LighthouseReconStatus?> statuses,
) {
  var rows = 0, overdueRows = 0, overdueCount = 0, doneRows = 0;
  var noSettlement = 0, manualSettlement = 0;
  var overdueAmount = 0.0;
  for (final s in statuses) {
    if (s == null) continue;
    rows++;
    if (s.settlementLabel.isEmpty) {
      noSettlement++;
    } else if (!s.settlementFromProposal) {
      manualSettlement++;
    }
    if (s.hasOverdue || s.state == LighthouseReconState.overdue) {
      overdueRows++;
      overdueCount += s.overdueCount;
      overdueAmount += s.overdueAmount;
    }
    if (s.showsGreen) doneRows++;
  }
  return LighthouseReconOverview(
    rowsWithStatus: rows,
    overdueRows: overdueRows,
    overdueCount: overdueCount,
    overdueAmount: overdueAmount,
    doneRows: doneRows,
    noSettlementRows: noSettlement,
    manualSettlementRows: manualSettlement,
  );
}

/// 汇总条右侧的账期成色。空串 = 账期这块没什么要说的。
///
/// 和左边的超期分开写：左边说「对账做到哪了」，右边说「这把尺子准不准」。
/// 一个 100% 绿、但一半的行没账期的列表，绿得没有意义 —— 那才是要露出来的。
String lighthouseReconSettlementNote(LighthouseReconOverview o) {
  if (!o.hasAny) return '';
  final parts = <String>[];
  if (o.noSettlementRows > 0) parts.add('${o.noSettlementRows} 个无账期');
  if (o.manualSettlementRows > 0) parts.add('${o.manualSettlementRows} 个手填');
  return parts.join(' · ');
}

/// 顶栏不再报超期。进度已经写在每一行上。
String lighthouseReconOverviewLabel(LighthouseReconOverview overview) {
  return '';
}

/// 发版不再灌假对账 / 假日清。缺字段的行由 [lighthouseReconStatusForRow] 显示未对账。
List<Map<String, dynamic>> lighthouseAttachDemoRecon(
  String tab,
  List<Map<String, dynamic>> rows, {
  DateTime? now,
}) {
  return rows;
}

/// ── 日清明细 ──────────────────────────────────────────────────
///
/// 老板白板上就两行：**上日** 和 **当月累计**，各看规模和利润。
/// 「月回款的项目就两行，第一行前一天、第二行当月累计」是同一个要求。
/// 所以这里不做长表，就是 2×2 四个数。
///
/// 灯塔上只呈现，不填、不确认、不复核 ——
/// 「填一次一刀切全部结束」「只要出现人工复核，就代表系统逻辑不成立」。
enum LighthouseApprovalStep { pending, done }

class LighthouseDailyCloseRow {
  const LighthouseDailyCloseRow({
    required this.scale,
    required this.profit,
    this.label = '',
  });
  final double? scale;
  final double? profit;

  /// 日期范围文案，如 `9/1` 或 `9/1 – 9/2`。
  final String label;
}

class LighthouseDailyClose {
  const LighthouseDailyClose({
    required this.lastDay,
    required this.monthToDate,
    this.finance = LighthouseApprovalStep.pending,
    this.business = LighthouseApprovalStep.pending,
    this.operation = LighthouseApprovalStep.pending,
  });

  final LighthouseDailyCloseRow lastDay;
  final LighthouseDailyCloseRow monthToDate;

  /// 三步审批，顺序固定：财务先填 → 业务填 → 运营确认。
  final LighthouseApprovalStep finance;
  final LighthouseApprovalStep business;
  final LighthouseApprovalStep operation;

  bool get allApproved =>
      finance == LighthouseApprovalStep.done &&
      business == LighthouseApprovalStep.done &&
      operation == LighthouseApprovalStep.done;

  /// 卡在谁那儿。全过返回空串。
  String get pendingStepLabel {
    if (finance != LighthouseApprovalStep.done) return '财务';
    if (business != LighthouseApprovalStep.done) return '业务';
    if (operation != LighthouseApprovalStep.done) return '运营';
    return '';
  }
}

LighthouseApprovalStep lighthouseParseApprovalStep(String raw) =>
    raw.trim().toLowerCase() == 'done'
    ? LighthouseApprovalStep.done
    : LighthouseApprovalStep.pending;

/// 行上的 `daily` 字段 → 日清明细。缺失返回 null，整块不渲染。
LighthouseDailyClose? lighthouseParseDailyClose(dynamic raw) {
  if (raw is! Map) return null;
  LighthouseDailyCloseRow? row(dynamic v, String Function(Map) label) {
    if (v is! Map) return null;
    final scale = (v['scale'] as num?)?.toDouble();
    final profit = (v['profit'] as num?)?.toDouble();
    if (scale == null && profit == null) return null;
    return LighthouseDailyCloseRow(
      scale: scale,
      profit: profit,
      label: label(v),
    );
  }

  final last = row(raw['lastDay'], (m) => lighthouseShortDate(m['date']));
  final mtd = row(raw['monthToDate'], (m) {
    final from = lighthouseShortDate(m['from']);
    final to = lighthouseShortDate(m['to']);
    if (from.isEmpty || to.isEmpty) return from.isEmpty ? to : from;
    return from == to ? from : '$from – $to';
  });
  if (last == null && mtd == null) return null;

  final approval = raw['approval'];
  String step(String key) =>
      approval is Map ? (approval[key]?.toString() ?? '') : '';
  return LighthouseDailyClose(
    lastDay: last ?? const LighthouseDailyCloseRow(scale: null, profit: null),
    monthToDate:
        mtd ?? const LighthouseDailyCloseRow(scale: null, profit: null),
    finance: lighthouseParseApprovalStep(step('finance')),
    business: lighthouseParseApprovalStep(step('business')),
    operation: lighthouseParseApprovalStep(step('operation')),
  );
}

LighthouseDailyClose? lighthouseDailyCloseForRow(String tab, Object? raw) {
  if (!lighthouseTabHasDailyClose(tab)) return null;
  return lighthouseParseDailyClose(raw);
}

/// `2026-09-01` → `9/1`。冻结列和明细里都放不下完整日期。
String lighthouseShortDate(dynamic raw) {
  final t = raw?.toString().trim() ?? '';
  final m = RegExp(r'^\d{4}-(\d{2})-(\d{2})').firstMatch(t);
  if (m == null) return t;
  final mm = int.tryParse(m.group(1)!) ?? 0;
  final dd = int.tryParse(m.group(2)!) ?? 0;
  if (mm == 0 || dd == 0) return t;
  return '$mm/$dd';
}

/// 规模这一列的表头。
///
/// 供给维百分之百按**核销额**确认，渠道维大部分按**销售额** —— 两个 tab 用同一个
/// 「规模」标签却取不同的数，看表的人不可能知道。所以标签写死，不用含糊词。
String lighthouseDailyScaleLabel(String tab) =>
    tab.trim() == 'supply' ? '核销额' : '销售额';

/// ── 银行余额日序列 ────────────────────────────────────────────────
///
/// 余额是存量，日间波动主要由付款批次决定，跟昨天比噪音大过信号。
/// 跟上月末比才对应「这个月账上是多了还是少了」，也和旁边的本月净TA 同一个窗口。
///
/// [dates] 与 [totals] 按日期升序一一对应，格式 `yyyy-MM-dd`。

/// 末点所在年月之前、最后一个点的余额 = 上月末。取不到返回 null。
double? lighthouseBankBalancePrevMonthEnd(
  List<String> dates,
  List<double> totals,
) {
  final n = dates.length < totals.length ? dates.length : totals.length;
  if (n < 2) return null;
  String monthOf(String date) {
    final t = date.trim();
    return t.length >= 7 ? t.substring(0, 7) : t;
  }

  final lastMonth = monthOf(dates[n - 1]);
  if (lastMonth.isEmpty) return null;
  for (var i = n - 2; i >= 0; i--) {
    final m = monthOf(dates[i]);
    if (m.isNotEmpty && m.compareTo(lastMonth) < 0) return totals[i];
  }
  return null;
}

/// 环比 = (末点 − 上月末) ÷ |上月末| × 100。
///
/// 上月末缺失或为 0 时返回 null —— 除以 0 得到的百分比没有意义，
/// 界面上这一行直接不渲染，不显示 0%。
/// 新接口请用 [lighthouseBankBalanceChangeFromPayload]：按日/周/月/季/年
/// 给出「涨了多少钱」，这条只在旧后端没下发 change 时兜底。
double? lighthouseBankBalanceMomPct(List<String> dates, List<double> totals) {
  final prev = lighthouseBankBalancePrevMonthEnd(dates, totals);
  if (prev == null || prev.abs() < 1e-9) return null;
  final n = dates.length < totals.length ? dates.length : totals.length;
  if (n < 2) return null;
  return (totals[n - 1] - prev) / prev.abs() * 100;
}

/// 银行余额这一期相对上一期期末涨了多少钱。
///
/// 存量比的是「账上多了还是少了」，不是把本期流水加总。
/// `amount` 是元；`vs` 是对照文案（vs 昨日 / 上周末 / 上月末 / 上季末 / 年初）。
class LighthouseBankBalanceChange {
  const LighthouseBankBalanceChange({
    required this.amount,
    required this.vs,
    this.pct,
  });

  final double amount;
  final String vs;
  final double? pct;
}

LighthouseBankBalanceChange? lighthouseBankBalanceChangeFromPayload(
  dynamic raw,
) {
  if (raw is! Map) return null;
  final amount = (raw['amount'] as num?)?.toDouble();
  final vs = raw['vs']?.toString().trim() ?? '';
  if (amount == null || vs.isEmpty) return null;
  final pct = (raw['pct'] as num?)?.toDouble();
  return LighthouseBankBalanceChange(amount: amount, vs: vs, pct: pct);
}

String lighthouseBankBalanceSeriesLabel(String raw) {
  final t = raw.trim();
  if (t.contains('Q')) return t.replaceAll('-', '.');
  final day = RegExp(r'^\d{4}-(\d{2})-(\d{2})$').firstMatch(t);
  if (day != null) return '${day.group(1)}.${day.group(2)}';
  final month = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(t);
  if (month != null) return '${month.group(1)}.${month.group(2)}';
  return t;
}

/// 银行余额走势线颜色。跟左侧存量卡同一支绿，不跟净TA 紫抢身份。
const int lighthouseStockAccentValue = 0xFF1E9E72;

/// 存量图例：用这一期时点，不许把近 N 期余额加总冒充「本期合计」。
double lighthouseTrendStockLegendValue({
  required List<double> series,
  double? periodStock,
}) {
  if (periodStock != null) return periodStock;
  return series.isEmpty ? 0.0 : series.last;
}

/// 把银行余额点对到净TA 图的横轴。缺的月份沿用上一期存量，不补 0。
List<double> lighthouseAlignSeriesToLabels({
  required List<String> axisLabels,
  required List<String> seriesLabels,
  required List<double> values,
}) {
  if (axisLabels.isEmpty) return const [];
  final n = seriesLabels.length < values.length
      ? seriesLabels.length
      : values.length;
  if (n <= 0) return List<double>.filled(axisLabels.length, 0);
  final byKey = <String, double>{};
  for (var i = 0; i < n; i++) {
    byKey[lighthouseHeroCompactPeriodLabel(
          lighthouseBankBalanceSeriesLabel(seriesLabels[i]),
        )] =
        values[i];
  }
  var matched = 0;
  double? last;
  final out = <double>[];
  for (final label in axisLabels) {
    final key = lighthouseHeroCompactPeriodLabel(
      lighthouseBankBalanceSeriesLabel(label),
    );
    final hit = byKey[key];
    if (hit != null) {
      last = hit;
      matched++;
      out.add(hit);
    } else {
      out.add(last ?? 0);
    }
  }
  if (matched == 0 && values.length == axisLabels.length) return values;
  return out;
}

// ═════════════════════════════════════════════════════════════════════════════
// 存量（银行余额）折到走势图横轴
//
//   资管那支接口给的是**日度**余额，净TA 走势图的横轴却跟着日/周/月/季/年变。
//   点数和标签都对不上时，`lighthouseAlignSeriesToLabels` 会返回一串 0，
//   `lighthouseSeriesHasVisibleData` 判它没数据 —— 于是整条余额线在图上消失。
//   这就是「银行余额有卡片、有迷你走势，唯独不在大图里」的原因。
//
//   这里按轴的口径把日度点折进每一格：
//     · 存量取「桶内最后一个点」＝ 期末余额。**绝不求和** —— 把每天的余额
//       加起来是个没有意义的数。
//     · 认得出轴标签口径就按日期精确分桶；认不出（后端换了文案）就按位置
//       等分兜底 —— 形状近似也好过整条线不画。
//     · 空格沿用上一期存量；开头的空格向后借第一个已知值。一律不补 0，
//       0 会被读成「账上没钱」。
// ═════════════════════════════════════════════════════════════════════════════

enum LhAxisGranularity { day, week, month, quarter, year, unknown }

/// 从轴标签反推这张图现在是什么口径。取第一个认得出的标签为准。
LhAxisGranularity lighthouseAxisGranularity(List<String> labels) {
  for (final raw in labels) {
    final t = raw.trim();
    if (t.isEmpty) continue;
    if (t.contains('Q') || t.contains('q') || t.contains('季')) {
      return LhAxisGranularity.quarter;
    }
    if (t.contains('周') ||
        RegExp(r'^W\d{1,2}$', caseSensitive: false).hasMatch(t)) {
      return LhAxisGranularity.week;
    }
    if (RegExp(r'^\d{4}\s*年?$').hasMatch(t)) return LhAxisGranularity.year;
    if (RegExp(r'^\d{1,2}\s*月$').hasMatch(t) ||
        RegExp(r'^\d{4}[.\-/]\d{1,2}$').hasMatch(t) ||
        RegExp(r'^\d{4}\s*年\s*\d{1,2}\s*月$').hasMatch(t)) {
      return LhAxisGranularity.month;
    }
    if (RegExp(r'^\d{4}[.\-/]\d{1,2}[.\-/]\d{1,2}$').hasMatch(t) ||
        RegExp(r'^\d{1,2}[.\-/]\d{1,2}$').hasMatch(t) ||
        RegExp(r'^\d{1,2}\s*月\s*\d{1,2}\s*日$').hasMatch(t)) {
      return LhAxisGranularity.day;
    }
  }
  return LhAxisGranularity.unknown;
}

/// 序列点的日期。`2026-09-03` / `2026.09` / `2026-Q3` 都认；
/// `09.03` 这种没年份的交给标签键那条路。
DateTime? lighthouseParseSeriesDate(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return null;
  var m = RegExp(r'^(\d{4})[.\-/](\d{1,2})[.\-/](\d{1,2})').firstMatch(t);
  if (m != null) {
    return DateTime(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  }
  m = RegExp(r'^(\d{4})[.\-/]?Q([1-4])$', caseSensitive: false).firstMatch(t);
  if (m != null) {
    return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!) * 3, 1);
  }
  m = RegExp(r'^(\d{4})[.\-/](\d{1,2})$').firstMatch(t);
  if (m != null) {
    return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), 1);
  }
  return null;
}

/// ISO 周序（周一为一周之始）。后端周口径若与此不同，会落到位置兜底那条路。
int lighthouseIsoWeekNumber(DateTime d) {
  final thursday = DateTime(
    d.year,
    d.month,
    d.day,
  ).add(Duration(days: 4 - d.weekday));
  final jan1 = DateTime(thursday.year, 1, 1);
  return thursday.difference(jan1).inDays ~/ 7 + 1;
}

/// 轴标签 → 桶键。认不出返回空串。
String lighthouseAxisBucketKey(String label, LhAxisGranularity gran) {
  final t = label.trim();
  switch (gran) {
    case LhAxisGranularity.year:
      {
        final m = RegExp(r'(\d{4})').firstMatch(t);
        return m == null ? '' : m.group(1)!;
      }
    case LhAxisGranularity.quarter:
      {
        final m =
            RegExp(r'[Qq季]\s*([1-4])').firstMatch(t) ??
            RegExp(r'^([1-4])\s*[Qq季]').firstMatch(t);
        return m == null ? '' : m.group(1)!;
      }
    case LhAxisGranularity.week:
      {
        final m = RegExp(r'(\d{1,2})').firstMatch(t);
        return m == null ? '' : int.parse(m.group(1)!).toString();
      }
    case LhAxisGranularity.month:
      {
        final ym =
            RegExp(r'^(\d{4})[.\-/](\d{1,2})$').firstMatch(t) ??
            RegExp(r'^(\d{4})\s*年\s*(\d{1,2})\s*月$').firstMatch(t);
        if (ym != null) return int.parse(ym.group(2)!).toString();
        final mm = RegExp(r'^(\d{1,2})\s*月$').firstMatch(t);
        if (mm != null) return int.parse(mm.group(1)!).toString();
        return '';
      }
    case LhAxisGranularity.day:
      {
        final ymd = RegExp(
          r'^(\d{4})[.\-/](\d{1,2})[.\-/](\d{1,2})$',
        ).firstMatch(t);
        if (ymd != null) {
          return '${int.parse(ymd.group(2)!)}-${int.parse(ymd.group(3)!)}';
        }
        final md = RegExp(r'^(\d{1,2})[.\-/](\d{1,2})$').firstMatch(t);
        if (md != null) {
          return '${int.parse(md.group(1)!)}-${int.parse(md.group(2)!)}';
        }
        final cn = RegExp(r'^(\d{1,2})\s*月\s*(\d{1,2})\s*日$').firstMatch(t);
        if (cn != null) {
          return '${int.parse(cn.group(1)!)}-${int.parse(cn.group(2)!)}';
        }
        return '';
      }
    case LhAxisGranularity.unknown:
      return '';
  }
}

String lighthouseDateBucketKey(DateTime d, LhAxisGranularity gran) {
  switch (gran) {
    case LhAxisGranularity.year:
      return '${d.year}';
    case LhAxisGranularity.quarter:
      return '${(d.month - 1) ~/ 3 + 1}';
    case LhAxisGranularity.week:
      return '${lighthouseIsoWeekNumber(d)}';
    case LhAxisGranularity.month:
      return '${d.month}';
    case LhAxisGranularity.day:
      return '${d.month}-${d.day}';
    case LhAxisGranularity.unknown:
      return '';
  }
}

/// 把存量序列折到 [axisLabels] 这条横轴上。[seriesLabels] 传原始日期最准
/// （`netTaBankBalanceSeriesDates`），只有标签时也能跑。
List<double> lighthouseFoldStockToAxis({
  required List<String> axisLabels,
  required List<String> seriesLabels,
  required List<double> values,
}) {
  if (axisLabels.isEmpty) return const <double>[];
  final n = seriesLabels.length < values.length
      ? seriesLabels.length
      : values.length;
  // 一个点都没有就不画。这里绝不能返回全 0 —— 那是「账上没钱」，不是「没数据」。
  if (n <= 0) return const <double>[];

  final gran = lighthouseAxisGranularity(axisLabels);
  final slot = List<double?>.filled(axisLabels.length, null);
  var matched = 0;

  if (gran != LhAxisGranularity.unknown) {
    final index = <String, int>{};
    for (var i = 0; i < axisLabels.length; i++) {
      final k = lighthouseAxisBucketKey(axisLabels[i], gran);
      if (k.isNotEmpty) index.putIfAbsent(k, () => i);
    }
    for (var i = 0; i < n; i++) {
      final raw = seriesLabels[i].trim();
      final d = lighthouseParseSeriesDate(raw);
      final key = d != null
          ? lighthouseDateBucketKey(d, gran)
          : lighthouseAxisBucketKey(
              lighthouseBankBalanceSeriesLabel(raw),
              gran,
            );
      if (key.isEmpty) continue;
      final at = index[key];
      if (at == null) continue;
      // 序列按时间升序，后来的覆盖先来的 —— 落到格子里的就是期末余额。
      slot[at] = values[i];
      matched++;
    }
  }

  // 一个都没对上（后端换了标签文案 / 周口径不一致）：按位置等分兜底。
  if (matched == 0) {
    for (var i = 0; i < axisLabels.length; i++) {
      var end = ((i + 1) * n + axisLabels.length - 1) ~/ axisLabels.length;
      if (end < 1) end = 1;
      if (end > n) end = n;
      slot[i] = values[end - 1];
    }
  }

  // 开头的空格向后借第一个已知值；其余空格沿用上一期。都不补 0。
  var first = -1;
  for (var i = 0; i < slot.length; i++) {
    if (slot[i] != null) {
      first = i;
      break;
    }
  }
  if (first < 0) return const <double>[];
  final out = List<double>.filled(axisLabels.length, slot[first]!);
  var last = slot[first]!;
  for (var i = 0; i < slot.length; i++) {
    final v = slot[i];
    if (v != null) last = v;
    if (i >= first) out[i] = last;
  }
  return out;
}

/// 把 /net-ta 的 `bankBalance.companies` 摊成界面用的行。
///
/// 账户必须跟着走：合并时只留公司名和总额的话，展开箭头永远出不来。
List<Map<String, dynamic>> lighthouseNetTABankBalanceCompanies(dynamic list) {
  if (list is! List) return const [];
  final out = <Map<String, dynamic>>[];
  for (final e in list.whereType<Map>()) {
    final name = e['company']?.toString().trim() ?? '';
    if (name.isEmpty) continue;
    final accounts = <Map<String, dynamic>>[];
    final rawAccounts = e['accounts'];
    if (rawAccounts is List) {
      for (final a in rawAccounts.whereType<Map>()) {
        final label = a['account']?.toString().trim() ?? '';
        if (label.isEmpty) continue;
        accounts.add({
          'account': label,
          'balance': (a['balance'] as num?)?.toDouble() ?? 0.0,
        });
      }
    }
    out.add({
      'company': name,
      'balance': (e['balance'] as num?)?.toDouble() ?? 0.0,
      'accounts': accounts,
    });
  }
  return out;
}

/// 资金池预览两格各自点开自己的面板：
/// 总资产金额 → 资金 / 券 / 期末预付款对账 / 资产；票税 · 应开 → 发票。
const lighthouseFundPoolPanelAssets = 'assets';

/// 供给一级列表上方那块「资产走势」（总资产 / 中石油 / 中石化 + 走势）。
/// 2026-10 挪进主 Hero：大数卡底部「总资产」点开就地看走势与对账，
/// 供给页不再重复一块。改回 true 即恢复原位置。
const bool lighthouseSupplyListShowsAssetOverview = false;

/// 明细卡顶上的「▤ 产品明细 · N 个 · 按 X 排 …… 日期」小标题。
/// 2026-10-20 去掉：维度 tab、排序、期间条都已经在页面上，再说一遍是噪音。
const bool lighthouseLedgerShowsTitle = false;
const lighthouseFundPoolPanelInvoice = 'invoice';

/// 预览格 key → 它点开的面板；不认识的 key 不展开。
String? lighthouseFundPoolPanelForPreviewKey(String key) {
  switch (key) {
    case 'totalAssets':
      return lighthouseFundPoolPanelAssets;
    case 'invoiceToIssue':
      return lighthouseFundPoolPanelInvoice;
  }
  return null;
}

/// 点同一格收起；点另一格直接换到那个面板。
String? lighthouseFundPoolPanelAfterTap(String? current, String tappedKey) {
  final panel = lighthouseFundPoolPanelForPreviewKey(tappedKey);
  if (panel == null) return current;
  return current == panel ? null : panel;
}

/// 展开面板底部的口径条。
///
/// 八个数里只有两个是「算出来的」——资产合计和系统差异，其余都是取数。
/// 这两条关系不写出来就只能靠猜，而且最容易猜错的是「应收资金」：它长在
/// 资金卡里，实际进的是系统差异那条，不进资产合计。
class LighthouseFundPoolFormula {
  const LighthouseFundPoolFormula({
    required this.kind,
    required this.resultKey,
    required this.result,
    required this.expression,
    required this.sourceKeys,
  });

  /// 取哪张卡的颜色 —— 口径条的配色跟着结果所在的卡走。
  final LighthouseFundPoolSectionKind kind;

  /// 结果格自己的 metric key，箭头挂在这一格上。
  final String resultKey;
  final String result;

  /// 用空格分词，运算符单独成词，方便按 token 分色。
  final String expression;

  /// 点箭头时要点亮的加数格，顺序与 [expression] 一致。
  final List<String> sourceKeys;
}

const lighthouseFundPoolFormulas = <LighthouseFundPoolFormula>[
  LighthouseFundPoolFormula(
    kind: LighthouseFundPoolSectionKind.assets,
    resultKey: 'totalAssets',
    result: '账面资产',
    expression: '已入账 + 待入账 + 期末预付',
    sourceKeys: [
      'regulatoryAccountBalance',
      'inTransitFunds',
      'endingPrepaymentBalance',
    ],
  ),
  LighthouseFundPoolFormula(
    kind: LighthouseFundPoolSectionKind.recon,
    resultKey: 'systemDifference',
    result: '对账差额',
    expression: '期末预付 − 可动用额度 − 券资产 − 期末应收返利',
    sourceKeys: [
      'endingPrepaymentBalance',
      'fundPoolBalance',
      'stockAndSyncVouchers',
      'endingReceivableRebate',
    ],
  ),
];

/// 这一格是不是「算出来的」—— 是就挂一个箭头，点开点亮它的加数。
LighthouseFundPoolFormula? lighthouseFundPoolFormulaForKey(String metricKey) {
  for (final f in lighthouseFundPoolFormulas) {
    if (f.resultKey == metricKey) return f;
  }
  return null;
}

/// 当前追溯的是哪条式子；`traced` 为空表示没点开。
bool lighthouseFundPoolMetricIsTraced(String? traced, String metricKey) {
  if (traced == null) return false;
  final formula = lighthouseFundPoolFormulaForKey(traced);
  if (formula == null) return false;
  return formula.sourceKeys.contains(metricKey);
}

/// 点同一个箭头收起；点另一个直接换过去。
String? lighthouseFundPoolTraceAfterTap(String? current, String tappedKey) {
  if (lighthouseFundPoolFormulaForKey(tappedKey) == null) return current;
  return current == tappedKey ? null : tappedKey;
}

/// 票税面板没有算式，三个数都是直接取的。
List<LighthouseFundPoolFormula> lighthouseFundPoolPanelFormulas(String panel) {
  if (panel == lighthouseFundPoolPanelInvoice) {
    return const <LighthouseFundPoolFormula>[];
  }
  return lighthouseFundPoolFormulas;
}

/// 展开区按面板取分区：票税只有发票块；总资产是资金 → 券 → 对账 → 资产。
List<LighthouseFundPoolRowSpec> lighthouseFundPoolPanelRows(String panel) {
  if (panel == lighthouseFundPoolPanelInvoice) {
    return const [LighthouseFundPoolRowSpec(lighthouseFundPoolInvoiceSection)];
  }
  return const [
    LighthouseFundPoolRowSpec(
      lighthouseFundPoolFundsSection,
      lighthouseFundPoolVouchersSection,
    ),
    LighthouseFundPoolRowSpec(
      lighthouseFundPoolReconSection,
      lighthouseFundPoolAssetsSection,
    ),
  ];
}

/// 展开：发票与资产并列且发票在上；下面资金 → 券 → 对账。
/// showInvoice=false 仅留给单测对照旧日清四宫格。
List<LighthouseFundPoolRowSpec> lighthouseFundPoolDetailRows({
  required bool showInvoice,
}) {
  if (showInvoice) {
    return const [
      LighthouseFundPoolRowSpec(
        lighthouseFundPoolInvoiceSection,
        lighthouseFundPoolAssetsSection,
      ),
      LighthouseFundPoolRowSpec(
        lighthouseFundPoolFundsSection,
        lighthouseFundPoolVouchersSection,
      ),
      LighthouseFundPoolRowSpec(lighthouseFundPoolReconSection),
    ];
  }
  return const [
    LighthouseFundPoolRowSpec(
      lighthouseFundPoolFundsSection,
      lighthouseFundPoolVouchersSection,
    ),
    LighthouseFundPoolRowSpec(
      lighthouseFundPoolReconSection,
      lighthouseFundPoolAssetsSection,
    ),
  ];
}

double? lighthouseFundPoolStockAndSyncVouchers(
  LighthouseFundPoolAmounts? amounts,
) {
  if (amounts == null) return null;
  final inventory = amounts.inventoryVoucherBalance;
  final sync = amounts.contractVoucherBalance;
  if (inventory == null && sync == null) return null;
  return (inventory ?? 0) + (sync ?? 0);
}

double? lighthouseFundPoolAmountByKey(
  LighthouseFundPoolAmounts? amounts,
  String key,
) {
  if (amounts == null) return null;
  return switch (key) {
    'endingPrepaymentBalance' => amounts.endingPrepaymentBalance,
    'endingReceivableRebate' => amounts.endingReceivableRebate,
    'fundPoolBalance' => amounts.fundPoolBalance,
    'inventoryVoucherBalance' => amounts.inventoryVoucherBalance,
    'contractVoucherBalance' => amounts.contractVoucherBalance,
    'advanceVoucherBalance' => amounts.advanceVoucherBalance,
    'systemDifference' => amounts.systemDifference,
    'inTransitFunds' => amounts.inTransitFunds,
    'regulatoryAccountBalance' => amounts.regulatoryAccountBalance,
    'totalAssets' => amounts.totalAssets,
    'invoiceToIssue' => amounts.invoiceToIssue,
    'invoiceIssued' => amounts.invoiceIssued,
    'stockAndSyncVouchers' => lighthouseFundPoolStockAndSyncVouchers(amounts),
    _ => null,
  };
}

String lighthouseLedgerSummaryMetricTone(String key) => switch (key) {
  'prepaid' || 'netTa' || 'sharePct' => 'cash',
  'profit' => 'profit',
  _ => 'neutral',
};

/// 「结果」指标 —— 经营性净现金流 / 净TA / 利润。
bool lighthouseLedgerIsResultMetric(String key) =>
    lighthouseLedgerSummaryMetricTone(key) != 'neutral';

/// 账本走势的强调色，跟上面那格同一套：
/// 右列结果格（现金流 / 利润）用结果蓝，左列规模和成本用主 Hero 的紫。
Color lighthouseLedgerTrendEmphasisColor(String? metricKey) {
  if (metricKey != null && lighthouseLedgerIsResultMetric(metricKey)) {
    return const Color(lighthouseLedgerResultBlockAccentValue);
  }
  return const Color(lighthouseScaleAccentValue);
}

/// 强调色写在数字上时收一点墨，避免淡蓝、淡紫在白底上发飘。
Color lighthouseTrendEmphasisInk(Color accent) =>
    Color.lerp(accent, const Color(0xFF1C1917), 0.32)!;

/// v19 · 结果区分块。
///
/// 旧版靠给单个数字换色相来强调（现金流紫 / 利润蓝），但这两个色比左边
/// 规模数字用的近黑更浅、对比度更低 —— 想突出的反而更轻，层级是反的。
/// 而且 11.5px 下色相只表达「另一类」，不表达「更重要」。
///
/// 改成分区：右半列整体铺一层极淡底 + 左缘一条竖轨，把「结果」从「规模」里
/// 切出来。强调由区块承担，字号一律不动。
const bool lighthouseLedgerUsesResultBlock = true;

/// 竖轨与底色同一支蓝。原来的 0xFF5C6FB5 偏灰靛，铺淡了只剩一层脏灰；
/// 这支蓝饱和度够，12% 就能读出「淡蓝」而不是「白里带脏」。
///
/// 2026-10-21 · 蓝改回灯塔紫：一屏里蓝紫两套主色打架，「结果」不再单独用蓝。
/// 想恢复蓝：改回 0xFF4A83C4（下面两颗胶囊 / 标题色同理）。
const int lighthouseLedgerResultBlockAccentValue = 0xFF7B5CD8;

/// 底色不透明度（0–255）。38 ≈ 15%，压在白底上约 #E4EDF6。
/// 往下 30 ≈ #EAF0F8（偏淡），往上 46 ≈ #DEE9F4 就开始跟数字抢注意力了。
const int lighthouseLedgerResultBlockTintAlpha = 38;
const double lighthouseLedgerResultBlockRailWidth = 2;

/// 区块已经在分区了，数字再上色就是重复编码 —— 关掉，数值回到中性墨色。
/// 想恢复紫/蓝两色数字，把这个改回 true 即可。
const bool lighthouseLedgerResultBlockKeepsMetricTint = false;

List<List<String>> lighthouseLedgerSummaryMetricRowsForTab(String tab) {
  if (tab.trim() == 'netTa') {
    return const [
      ['inflow', 'netTa'],
      ['outflow', 'sharePct'],
    ];
  }
  return lighthouseLedgerSummaryMetricRows;
}

/// 满减券 / 中石化 / 点播（积分）/ 会员套餐订阅 / 民营加油（交易）：金刚位核销额换成 GMV。
/// 点播和订阅的毛利率仍走销售额，不跟满减券绑在一起。
bool lighthouseLedgerSummaryReplacesVerifiedWithGmv({
  String? product,
  String? parent,
  String? basis,
}) =>
    lighthouseGrossMarginDenominatorKey(product: product, basis: basis) ==
        'gmv' ||
    lighthouseProductReplacesVerifiedHeroWithGmv(product) ||
    lighthouseProductReplacesVerifiedHeroWithGmv(parent);

List<List<String>> lighthouseLedgerSummaryMetricRowsForEntity({
  required String tab,
  String? product,
  String? basis,
}) {
  final rows = lighthouseLedgerSummaryMetricRowsForTab(tab);
  if (!lighthouseLedgerSummaryReplacesVerifiedWithGmv(
    product: product,
    basis: basis,
  )) {
    return rows;
  }
  return [
    for (final row in rows)
      [for (final key in row) key == 'verifiedSales' ? 'gmv' : key],
  ];
}

/// Resolve a totals value with key aliases used across L1/L2 payloads.
double? lighthouseHeroMetricValue(Map<String, double> totals, String key) {
  switch (key) {
    case 'totalCost':
    case 'costTotal':
      return totals['totalCost'] ?? totals['costTotal'];
    case 'cost':
    case 'businessCost':
      return totals['cost'] ?? totals['businessCost'];
    default:
      return totals[key];
  }
}

/// Human label for a metric key (fallback = key).
String lighthouseHeroMetricLabel(String key) {
  const labels = <String, String>{
    'sales': '销售额',
    'verifiedSales': '核销额',
    'revenue': '收入',
    'spread': '利差',
    'profit': '利润',
    'netProfit': '净利润',
    'totalCost': '成本合计',
    'costTotal': '成本合计',
    'projectCost': '项目成本',
    'cost': '业务成本',
    'businessCost': '业务成本',
    'grossMargin': '毛利率',
    'rate': '净利率',
    'spreadRate': '利差率',
    'gmv': 'GMV',
    'prepaid': '预收净增',
    'netTa': '净TA',
    'inflow': '流入',
    'outflow': '流出',
    'sharePct': '占比',
    'netTaInflow': '流入合计',
    'netTaOperatingInflow': '经营活动流入',
    'netTaOtherInflow': '其他流入',
    'netTaOutflow': '流出合计',
    'netTaOperatingOutflow': '经营性流出',
    'netTaFinancingOutflow': '筹资流出',
    'netTaCostOutflow': '项目+业务成本',
    'netTaOperating': '经营活动',
    'netTaFinancing': '筹资活动',
    'netTaOpCost': '经营成本',
    'netTaProjectCost': '项目成本',
    'netTaBizCost': '业务成本',
    'netTaProjectBiz': '项目+业务成本',
    'netTaUnmapped': '未映射金额',
    'netTaBankBalance': '银行余额',
    'avgScore': '加权均分',
    'peopleCount': '人数',
    'passCount': '达标人数',
    'riskCount': '风险人数',
  };
  return labels[key] ?? key;
}

/// 净TA 流出 / 成本 / 筹资活动：栏目已标明方向，数字只报规模，不带负号。
/// 净TA、经营活动仍保留正负（可进可出）。
const lighthouseNetTAMagnitudeMetricKeys = <String>{
  'outflow',
  'netTaOutflow',
  'netTaOperatingOutflow',
  'netTaFinancingOutflow',
  'netTaCostOutflow',
  'netTaOpCost',
  'netTaProjectCost',
  'netTaBizCost',
  'netTaProjectBiz',
  'netTaFinancing',
};

bool lighthouseHeroMetricDisplaysMagnitude(String key) =>
    lighthouseNetTAMagnitudeMetricKeys.contains(key);

double lighthouseHeroMetricDisplayAmount(String key, double value) =>
    lighthouseHeroMetricDisplaysMagnitude(key) ? value.abs() : value;

/// Period-prefixed masthead label, e.g. 本日核销额 / 本月利润.
String lighthouseHeroMetricPeriodLabel(String period, String metricKey) {
  final metric = lighthouseHeroMetricLabel(metricKey);
  final prefix = switch (period) {
    'day' => '本日',
    'week' => '本周',
    'month' => '本月',
    'quarter' => '本季',
    'year' => '本年',
    _ => '',
  };
  return prefix.isEmpty ? metric : '$prefix$metric';
}

/// 主 Hero 大数卡的标题。利润在这里叫「盈利」（2026-11-13 老板定）：
/// 本期写「今日 / 本周 / 本月 / 本季 / 本年」，翻到往前某一期写「当日 / 当周…」，
/// 不再出现「本日」。其它指标照旧走 [lighthouseHeroMetricPeriodLabel]。
String lighthouseHeroMastheadTitle(
  String period,
  String metricKey, {
  int periodOffset = 0,
}) {
  if (metricKey != 'profit') {
    return lighthouseHeroMetricPeriodLabel(period, metricKey);
  }
  final current = periodOffset == 0;
  final prefix = switch (period) {
    'day' => current ? '今日' : '当日',
    'week' => current ? '本周' : '当周',
    'month' => current ? '本月' : '当月',
    'quarter' => current ? '本季' : '当季',
    'year' => current ? '本年' : '当年',
    _ => '',
  };
  return '$prefix盈利';
}

/// Masthead follows the expanded Hero metric; default is 利润.
///
/// 点底下任意指标格（销售额 / 核销额 / 成本合计 / 收入 / ROI…）时，
/// 左侧大数标题、数值、环比一起切。
String lighthouseHeroMastheadKey(String? expandedTrendKey) {
  final key = (expandedTrendKey ?? '').trim();
  if (key.isEmpty) return 'profit';
  if (key == 'costTotal') return 'totalCost';
  if (key == 'businessCost') return 'cost';
  return key;
}

/// Every Hero sparkline point must receive a visible value label.
List<int> lighthouseHeroSparkLabelIndices(int count) =>
    count <= 0 ? const <int>[] : List<int>.generate(count, (index) => index);

/// Period cache key for L2 detail payloads (write + stale check must match).
String lighthouseDetailPeriodCacheKey({
  required String period,
  required int periodOffset,
  DateTime? customStart,
  DateTime? customEnd,
}) =>
    '$period:$periodOffset:${customStart?.toIso8601String() ?? ''}:${customEnd?.toIso8601String() ?? ''}';

/// Clamp a saved L1 list offset into the valid range after returning from L2.
double lighthouseRestoreScrollOffset(double saved, double maxExtent) {
  if (saved.isNaN || saved.isInfinite || saved < 0) return 0;
  if (maxExtent.isNaN || maxExtent.isInfinite || maxExtent < 0) return 0;
  return saved > maxExtent ? maxExtent : saved;
}

double lighthouseValidRateBase(double value, {double minimumBase = 50}) =>
    value >= minimumBase ? value : 0;

/// 比率展示上限：只用于拦住「核销极小 → 毛利率爆炸」的脏数。
/// 正常经营毛利率（哪怕到一两百 %）不应被挡掉。
const double lighthouseMaxDisplayRatePct = 1000;

/// 过滤 NaN / Infinity / 异常放大的比率；不合格返回 null。
double? lighthouseDisplayRatePct(
  double? pct, {
  double maxAbs = lighthouseMaxDisplayRatePct,
}) {
  if (pct == null) return null;
  if (pct.isNaN || pct.isInfinite) return null;
  if (pct.abs() > maxAbs) return null;
  return pct;
}

/// 运营商项目不怎么核销：毛利率分母改用销售额。
bool lighthouseGrossMarginUsesSales(String? group) =>
    (group ?? '').trim() == '运营商';

double lighthouseGrossMarginBase({
  required double verifiedSales,
  double sales = 0,
  double gmv = 0,
  String? product,
  String? basis,
  String? group,
  double minimumBase = 50,
}) {
  final key = lighthouseGrossMarginDenominatorKey(
    product: product,
    group: group,
    basis: basis,
  );
  final raw = key == 'gmv'
      ? gmv
      : key == 'sales'
      ? sales
      : verifiedSales;
  return lighthouseValidRateBase(raw, minimumBase: minimumBase);
}

String lighthouseGrossMarginFormulaText(
  String? group, {
  String? product,
  String? basis,
}) =>
    lighthouseGrossMarginDenominatorKey(
          product: product,
          group: group,
          basis: basis,
        ) ==
        'gmv'
    ? '利润 ÷ GMV'
    : lighthouseGrossMarginUsesSales(group)
    ? '利润 ÷ 销售额'
    : '利润 ÷ 核销额';

/// 列表/Hero 共用的毛利率展示值。默认利润 ÷ 核销额；运营商改用销售额。
/// 分母过小或结果爆炸时返回 null（UI 显示 —）。
double? lighthouseGrossMarginDisplayPct({
  required double profit,
  required double verifiedSales,
  double sales = 0,
  double gmv = 0,
  String? product,
  String? basis,
  String? group,
  double minimumVerified = 50,
  double maxAbsPct = lighthouseMaxDisplayRatePct,
}) {
  final base = lighthouseGrossMarginBase(
    verifiedSales: verifiedSales,
    sales: sales,
    gmv: gmv,
    product: product,
    basis: basis,
    group: group,
    minimumBase: minimumVerified,
  );
  if (base <= 0) return null;
  return lighthouseDisplayRatePct(profit / base * 100, maxAbs: maxAbsPct);
}

/// 毛利率走势。运营商按销售额做分母，其余按核销额。
List<double> lighthouseGrossMarginSeries({
  required List<double> profit,
  required List<double> verifiedSales,
  List<double> sales = const [],
  List<double> gmv = const [],
  String? product,
  String? basis,
  String? group,
  double minimumBase = 50,
}) {
  final key = lighthouseGrossMarginDenominatorKey(
    product: product,
    group: group,
    basis: basis,
  );
  final denom = key == 'gmv'
      ? gmv
      : key == 'sales' && sales.isNotEmpty
      ? sales
      : verifiedSales;
  final count = profit.length < denom.length ? profit.length : denom.length;
  return List<double>.generate(count, (index) {
    final validBase = lighthouseValidRateBase(
      denom[index],
      minimumBase: minimumBase,
    );
    if (validBase <= 0) return 0;
    final pct = profit[index] / validBase * 100;
    return lighthouseDisplayRatePct(pct) ?? 0;
  }, growable: false);
}

bool lighthouseCanFallbackToRootTrend({required bool isDrill}) => !isDrill;

/// L3 可以用「本实体在交叉维上的走势」，不能用 L2 父级走势冒充。
bool lighthouseCanFallbackToChildTrend({required bool isDrill}) => isDrill;

/// 子维对应哪张走势缓存。没有一级 tab 的维（SKU）返回 null，只吃详情 payload。
String? lighthouseTrendTabForSubDim(String dim) {
  switch (dim) {
    case 'product':
    case 'supply':
    case 'channel':
    case 'province':
    case 'project':
      return dim;
    case 'people':
      return dim;
    default:
      return null;
  }
}

bool lighthouseTrendMapUsable(Map<String, dynamic> t) {
  bool longEnough(Object? raw) {
    if (raw is! List) return false;
    var n = 0;
    for (final item in raw) {
      if (item is num) n++;
    }
    return n >= 2;
  }

  return longEnough(t['profit']) ||
      longEnough(t['points']) ||
      longEnough(t['revenue']) ||
      longEnough(t['sales']) ||
      longEnough(t['verifiedSales']) ||
      longEnough(t['gmv']) ||
      longEnough(t['prepaid']) ||
      longEnough(t['totalCost']) ||
      longEnough(t['cost']);
}

bool lighthouseCanUseRootComparison({required bool hasTotalsOverride}) =>
    !hasTotalsOverride;

/// 环比必须来自明确的本期/上期窗口，禁止用走势图相邻点推断。
bool lighthouseCanInferPeriodDeltaFromTrend() => false;

/// 解析 L1 默认分类：精确匹配 → 模糊包含 → 不存在则回退「全部」。
/// 避免日维度供给无「中石油」时仍锁默认分类导致列表被滤空。
String lighthouseResolvePreferredGroup({
  required String preferred,
  required List<String> options,
}) {
  final want = preferred.trim().isEmpty ? '全部' : preferred.trim();
  if (want == '全部') return '全部';
  if (options.contains(want)) return want;
  final idx = options.indexWhere((g) => g != '全部' && g.contains(want));
  if (idx >= 0) return options[idx];
  return '全部';
}

/// L1 Hero：无分类 / HUN / 异常时走后端共享 summary；有本地筛再按列表行加总。
///
/// 产品 / 供给 / 渠道在「全部」下应对齐同一套全量汇总，不能各自加维内列表。
bool lighthouseHeroUseRowAmounts({
  required bool filterActive,
  required bool hasRows,
}) => filterActive && hasRows;

/// summary 是否对应当前 Tab + 分类。切维后上一档的 filterGroup 不能再喂给「本日利润」。
bool lighthouseHeroSummaryAppliesTo({
  required String tab,
  required String group,
  String? filterTab,
  String? filterGroup,
}) {
  final g = group.trim().isEmpty ? '全部' : group.trim();
  final fg = (filterGroup ?? '').trim();
  // 后端有时给 null，有时给「全部」——两种都表示未分类筛选。
  final fgAll = fg.isEmpty || fg == '全部';
  if (g == '全部') return fgAll;
  if (!fgAll && fg != g) return false;
  if (fgAll && g != '全部') return false;
  final ft = (filterTab ?? '').trim();
  return ft.isEmpty || ft == '全部' || ft == tab;
}

/// 切回「全部」时剥掉分类标记，才能立刻用上一份全量 Hero，不必等接口。
Map<String, dynamic> lighthouseSharedHeroMetricsSnapshot(
  Map<String, dynamic> metrics,
) {
  final next = Map<String, dynamic>.from(metrics);
  next.remove('filterGroup');
  next.remove('filterTab');
  return next;
}

/// Hero 金额：分类筛用列表加总；匹配的 summary 优先；切维串档则回退全量快照。
/// 串档时禁止再用上一维的 metricsValue 冒充「本日利润」。
double lighthouseHeroMetricAmount({
  required bool useRowAmounts,
  required bool metricsMatch,
  double? metricsValue,
  double? sharedValue,
  required double rowSum,
}) {
  if (useRowAmounts) return rowSum;
  if (metricsMatch && metricsValue != null) return metricsValue;
  if (!metricsMatch) return sharedValue ?? rowSum;
  return metricsValue ?? sharedValue ?? rowSum;
}

/// 切产品 / 供给 / 渠道时带着当前分类走；新维没有该项才回「全部」。
String lighthouseGroupAfterTabSwitch({
  required String currentGroup,
  required List<String> nextTabOptions,
}) => lighthouseNormalizeGroupFilter(
  current: currentGroup,
  options: nextTabOptions,
);

/// L1 切维默认分类：三维一律「全部」（中石油 / 平安仅置顶，不默认选中）。
String lighthouseDefaultGroupFilter(String tab) {
  switch (tab) {
    case 'product':
    case 'supply':
    case 'channel':
    case 'people':
      return '全部';
    default:
      return '全部';
  }
}

/// 校正当前 L1 分类：用户选的「全部」必须保留；仅选项失效时回退。
/// 切维 / 展开分类条时用，禁止再把「全部」偷偷改成中石油、平安。
String lighthouseNormalizeGroupFilter({
  required String current,
  required List<String> options,
  String fallback = '全部',
}) {
  final cur = current.trim().isEmpty ? '全部' : current.trim();
  if (cur == '全部') return '全部';
  if (options.contains(cur)) return cur;
  return fallback;
}

/// L2 行 → drill map 主键（有 group 时为 `name::group`）。
String lighthouseDetailRowDrillKey({required String name, String group = ''}) {
  final g = group.trim();
  if (g.isEmpty) return name;
  return '$name::$g';
}

/// 按 name 合并子行时保留 group；同名多 group 则清空，避免误挂分类。
String lighthouseMergedSubRowGroup(String? existing, String? incoming) {
  final e = (existing ?? '').trim();
  final i = (incoming ?? '').trim();
  if (e.isEmpty) return i;
  if (i.isEmpty) return e;
  if (e == i) return e;
  return '';
}

/// 解析 L2→L3 drill 键。
///
/// 供给/渠道二级默认子 Tab 是「产品」，后端 `product_drill` / `sku_drill`
/// 键多为 `name::group`；v12 列表按 name 合并后 group 常被清空，需在
/// drill map 中唯一命中 `name` 或 `name::*` 时回退，才能进三级页。
String? lighthouseResolveDrillKey({
  required Iterable<String> drillKeys,
  required String name,
  String group = '',
}) {
  final keys = drillKeys is Set<String> ? drillKeys : drillKeys.toSet();
  if (keys.isEmpty || name.isEmpty) return null;

  final primary = lighthouseDetailRowDrillKey(name: name, group: group);
  if (keys.contains(primary)) return primary;
  if (keys.contains(name)) return name;

  final g = group.trim();
  if (g.isNotEmpty) {
    final alt = '$name::$g';
    if (keys.contains(alt)) return alt;
  }

  final prefix = '$name::';
  final matches = <String>[
    for (final k in keys)
      if (k == name || k.startsWith(prefix)) k,
  ];
  if (matches.length == 1) return matches.first;
  return null;
}

// ═════════════════════════════════════════════════════════════════════════════
// 趋势图 v16 · 视觉降噪（2026-09）
//
//   旧图的问题不是颜色，是 100 多 px 里叠了六层：核销线、销售线、差额带、
//   灰色利润线、当月竖虚线、MAX/MIN。改成：
//     · 上层主图只放「同一根真轴」上的线（规模 + 规模族另一条 + 差额带）；
//     · 利润这类各自归一的上下文线下沉到底部小柱层，共用横轴、永不交叉，
//       「各线自归一」那句解释也就不需要了；
//     · 当月没走完时，最后一列不再连到半个月的实际值（那是一道假断崖），
//       改成进度胶囊：胶囊顶 = 月末预测，实心部分 = 已发生 / 预测；
//     · 曲线用单调三次插值，不再在两点之间画出数据里没有的凹陷。
// ═════════════════════════════════════════════════════════════════════════════

/// 底部小柱层画哪条序列；-1 = 不画。
///
/// 序列下标同 lighthouseTrendSeriesKeys：0 收入 / 1 成本 / 2 利润 / 3 规模 /
/// 4 规模族另一条 / 5 成本另一条 / 6 存量。主线不是利润时给利润；主线就是
/// 利润（solo）时反过来给规模做参照。
int lighthouseTrendLaneIndex(List<bool> flags, int heroIndex) {
  bool on(int i) => i >= 0 && i < flags.length && flags[i];
  if (heroIndex != 2) return on(2) ? 2 : -1;
  if (on(3)) return 3;
  if (on(4)) return 4;
  return -1;
}

/// 画布矮于这个高度（账本行内的小图）就不分层，只画主图。
const double lighthouseTrendLaneMinCanvasHeight = 96;

/// 主图 / 小柱层的纵向切分。[lane] 为 false 时 laneTop == laneBottom == height。
({
  double plotTop,
  double plotBottom,
  double laneTop,
  double laneBottom,
  bool lane,
})
lighthouseTrendCanvasGeometry(double height, {required bool wantsLane}) {
  const plotTop = 12.0;
  final lane = wantsLane && height >= lighthouseTrendLaneMinCanvasHeight;
  if (!lane) {
    return (
      plotTop: plotTop,
      plotBottom: height - 10.0,
      laneTop: height,
      laneBottom: height,
      lane: false,
    );
  }
  final laneH = (height * 0.22).clamp(16.0, 28.0).toDouble();
  final laneBottom = height - 1.0;
  final laneTop = laneBottom - laneH;
  return (
    plotTop: plotTop,
    // 12px 缝里放小柱层的名字。
    plotBottom: laneTop - 12.0,
    laneTop: laneTop,
    laneBottom: laneBottom,
    lane: true,
  );
}

/// 当月进度胶囊的实心比例：已发生 / 月末预测，夹在 0..1。
double lighthouseTrendPaceRatio(double actual, double forecast) {
  if (forecast.abs() < 1e-9) return 0;
  final r = actual / forecast;
  if (r.isNaN) return 0;
  return r.clamp(0.0, 1.0);
}

/// 单调三次插值（Fritsch–Carlson）在每个点上的切线斜率。
///
/// 与 Catmull-Rom 不同，它保证相邻两点之间的曲线不会超出这两点的值 ——
/// 03→04 那种「线先往下掏一截再上来」的假凹陷就是 Catmull-Rom 过冲画出来的。
/// [xs] 单调（递增或递减都行，闭合带的回程是递减的）。
List<double> lighthouseMonotoneTangents(List<double> xs, List<double> ys) {
  final n = math.min(xs.length, ys.length);
  if (n < 2) return List<double>.filled(n, 0.0);
  final d = List<double>.filled(n - 1, 0.0);
  for (var i = 0; i < n - 1; i++) {
    final h = xs[i + 1] - xs[i];
    d[i] = h.abs() < 1e-9 ? 0.0 : (ys[i + 1] - ys[i]) / h;
  }
  final m = List<double>.filled(n, 0.0);
  m[0] = d[0];
  m[n - 1] = d[n - 2];
  for (var i = 1; i < n - 1; i++) {
    m[i] = d[i - 1] * d[i] <= 0 ? 0.0 : (d[i - 1] + d[i]) / 2;
  }
  for (var i = 0; i < n - 1; i++) {
    if (d[i].abs() < 1e-12) {
      m[i] = 0.0;
      m[i + 1] = 0.0;
      continue;
    }
    final a = m[i] / d[i];
    final b = m[i + 1] / d[i];
    final s = a * a + b * b;
    if (s > 9) {
      final t = 3 / math.sqrt(s);
      m[i] = t * a * d[i];
      m[i + 1] = t * b * d[i];
    }
  }
  return m;
}
