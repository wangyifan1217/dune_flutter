import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'lighthouse_press.dart';
import 'lighthouse_theme.dart';

/// 经营账本使用新版卡片；关闭后回退到原布局。
const lighthouseLedgerCardV2Enabled = true;

// ════════════════════════════════════════════════════════════════════════
// 灯塔 · 产品卡 v2（2026-11-23，原型 docs/lighthouse_product_list_prototype.html）
//
//   ┌ 01 中石油特惠现金券                         👥14 ⇪  › ┐
//   │      ■ 能源 · 中石油 [交易]                            │
//   │ ┌ 利润          近7天 ┐ ┌ 毛利率              ┐        │
//   │ │ 5.30万 ↓1.1%        │ │ 4.4% ↑0.3pp         │        │
//   │ │ ～～～～～～～～～～ │ │ 利润 ÷ 核销额        │        │
//   │ └─────────────────────┘ └─────────────────────┘        │
//   │ 销售额 │ 核销额 │ 成本合计                              │
//   │ 收入   │         详情 →                                │
//   └─────────────────────────────────────────────────────────┘
//   细分子卡用同一个组件（isChild）：没有序号，名字小一档。
//   2026-12-08 · 日 · 产品列表：利润 / 毛利率下面是近7天（利润格不再画小走势）；
//   大图 [weekChart] 同大数卡那张图：每点写数，日期下写环比 vs 上月同日。
//   默认是一条紧凑数字条（[weekStrip]，细分子卡不给）；点利润格才换成大图，整页只开一张。
//
//   利润 / 毛利率与标题领读，金额和单位区分字重，所有数字使用等宽数字。
//   涨跌 |x| < 5% 灰色，超过才上红（涨）/ 绿（跌）。
//   纯展示：数、文案、点击回调都由 native_lighthouse_page 的 _ledgerCardV2 组好传进来。
// ════════════════════════════════════════════════════════════════════════

/// 涨跌的颜色档。
enum LhCardTone { up, down, flat, none }

/// 按原型的规矩给涨跌定色：率（pp）只看方向；百分比 |x| < 5 灰。
LhCardTone lhCardToneOf(double? delta, {bool isRate = false}) {
  if (delta == null || !delta.isFinite) return LhCardTone.none;
  if (delta.abs() < 0.05) return LhCardTone.flat;
  if (!isRate && delta.abs() < 5) return LhCardTone.flat;
  return delta > 0 ? LhCardTone.up : LhCardTone.down;
}

/// 一格指标。
class LhCardCell {
  const LhCardCell({
    required this.label,
    required this.number,
    this.unit = '',
    this.delta,
    this.tone = LhCardTone.none,
    this.onTap,
    this.active = false,
    this.missing = false,
  });

  final String label;
  final String number;
  final String unit;
  final String? delta;
  final LhCardTone tone;
  final VoidCallback? onTap;
  final bool active;
  final bool missing;
}

/// 两块大数（利润 / 毛利率）。
class LhCardKpi {
  const LhCardKpi({
    required this.label,
    required this.number,
    this.unit = '',
    this.delta,
    this.tone = LhCardTone.none,
    this.caption,
    this.spark = const <double>[],
    this.sparkLabel,
    this.hint,
    this.onTap,
    this.active = false,
    this.missing = false,
  });

  final String label;
  final String number;
  final String unit;
  final String? delta;
  final LhCardTone tone;

  /// 毛利率下面那行算式（利润 ÷ 核销额）。
  final String? caption;

  /// 利润下面的小走势（旧 → 新）。空就不画。
  final List<double> spark;
  final String? sparkLabel;

  /// 2026-12-08 · 标签右边紫色小字（「走势 ›」/「收起 ⌃」）：告诉人这一格能点开近7天大图。
  /// 有它时不写 [sparkLabel]。
  final String? hint;
  final VoidCallback? onTap;
  final bool active;
  final bool missing;
}

// 2026-11-23 · 用原型那套更干净的红 / 绿：砖红压在浅暖底上发闷。经营概览 v2 同一套。
const _kRed = Color(0xFFDC312B);
const _kGreen = Color(0xFF138448);
const _kPurple = Color(0xFF6944D4);
const _kWarm = Color(0xFFFFF3F2);
const _kWarmEdge = Color(0xFFF9D8D6);
const _kLav = Color(0xFFF5F1FC);
const _kLavEdge = Color(0xFFE6DDF8);
const _kLine = Color(0xFFE9E4F2);

const _kMono = 'monospace';

class LighthouseLedgerCardV2 extends StatelessWidget {
  const LighthouseLedgerCardV2({
    super.key,
    required this.name,
    required this.profit,
    required this.margin,
    required this.cells,
    this.rank,
    this.rankTop = false,
    this.kind,
    this.meta,
    this.groupColor,
    this.actions,
    this.onOpenDetail,
    this.detailButtonKey,
    this.onToggleTrend,
    this.trendToggleKey,
    this.trendExpanded = false,
    this.linkText = '产品详情',
    this.isChild = false,
    this.showHeader = true,
    this.weekChart,
    this.weekStrip,
    this.intraday,
    this.titleBadge,
  });

  /// 01 / 02…；细分子卡为 null。
  final String? rank;

  /// 第一名的序号使用更清晰的描边。
  final bool rankTop;
  final String name;

  /// 「交易」「积分」。
  final String? kind;

  /// 名字下面那行：「能源 · 中石油」。
  final String? meta;
  final Color? groupColor;

  /// 右上角：👥 人数、分享、PK…（页面原样传进来）。
  final Widget? actions;
  final VoidCallback? onOpenDetail;
  final Key? detailButtonKey;
  final VoidCallback? onToggleTrend;
  final Key? trendToggleKey;
  final bool trendExpanded;
  final LhCardKpi profit;
  final LhCardKpi margin;

  /// 指标网格；详情入口填在末尾。
  final List<LhCardCell> cells;
  final String linkText;
  final bool isChild;
  final bool showHeader;

  /// 2026-12-08 · 利润 / 毛利率下面整宽的「近7天 · 每日利润」（同大数卡那张图）。
  /// 有它时页面不再给利润格传小走势。
  final Widget? weekChart;

  /// 近7天没展开大图时：利润 / 毛利率下面一条紧凑数字条（7 格「日期 / 当天数 / 环比」）。
  /// 有 [weekChart] 时不画。
  final Widget? weekStrip;

  /// 2026-12-15 · 「详情」那格左边的分时小图（[LighthouseMiniIntraday]）。
  /// 只在那格至少占两列时放，详情入口缩成「详情 →」。
  final Widget? intraday;

  /// 2026-12-17 · 名字右边的小角标（AI 体检「要处理 N / 没问题」）。
  final Widget? titleBadge;

  @override
  Widget build(BuildContext context) {
    Color c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
        DunesColors.resolve(context, x, role: role);
    final purple = c(_kPurple);
    final ink = c(LhColors.ink);
    final mute = c(LhColors.mute2);
    final gColor = groupColor ?? c(LhColors.mute2);

    final titleText = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: LhTypography.sans(
        context: context,
        size: isChild ? 14 : 15,
        weight: FontWeight.w700,
        color: ink,
        height: 1.25,
      ),
    );
    final Widget title = titleBadge == null
        ? titleText
        : Row(
            children: [
              Flexible(child: titleText),
              const SizedBox(width: 6),
              titleBadge!,
            ],
          );

    final header = Padding(
      padding: EdgeInsets.fromLTRB(13, isChild ? 11 : 13, 8, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (rank != null) ...[
            Container(
              constraints: const BoxConstraints(minWidth: 26),
              height: 22,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: c(LhColors.purpleSoft, role: DunesColorRole.surface),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: rankTop
                      ? purple
                      : c(_kLavEdge, role: DunesColorRole.border),
                  width: rankTop ? 1.2 : 1,
                ),
              ),
              child: Text(
                rank!,
                style: LhTypography.mono(
                  context: context,
                  size: 11,
                  weight: FontWeight.w700,
                  color: purple,
                  height: 1.0,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onToggleTrend == null)
                  title
                else
                  Semantics(
                    button: true,
                    toggled: trendExpanded,
                    label: '${trendExpanded ? '收起' : '展开'}$name整行走势',
                    child: GestureDetector(
                      key: trendToggleKey,
                      behavior: HitTestBehavior.opaque,
                      onTap: onToggleTrend,
                      child: title,
                    ),
                  ),
                if ((meta != null && meta!.isNotEmpty) ||
                    (kind != null && kind!.isNotEmpty)) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (meta != null && meta!.isNotEmpty) ...[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: gColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            meta!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: LhTypography.sans(
                              context: context,
                              size: 11,
                              color: mute,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                      if (kind != null && kind!.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            color: c(
                              const Color(0xFFFAF9FC),
                              role: DunesColorRole.surface,
                            ),
                            border: Border.all(
                              color: c(
                                const Color(0xFFE4E0EE),
                                role: DunesColorRole.border,
                              ),
                            ),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            kind!,
                            style: LhTypography.sans(
                              context: context,
                              size: 10,
                              color: c(LhColors.ink2),
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (actions != null) ...[const SizedBox(width: 6), actions!],
          if (onOpenDetail != null)
            LhPressScale(
              scale: 0.9,
              child: GestureDetector(
                key: detailButtonKey,
                behavior: HitTestBehavior.opaque,
                onTap: onOpenDetail,
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: purple,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHeader) header,
        Padding(
          padding: EdgeInsets.fromLTRB(13, showHeader ? 0 : 12, 13, 0),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 114, child: _KpiTile(kpi: profit, warm: true)),
                const SizedBox(width: 8),
                Expanded(flex: 100, child: _KpiTile(kpi: margin, warm: false)),
              ],
            ),
          ),
        ),
        if (weekChart != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 0),
            child: weekChart!,
          )
        else if (weekStrip != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 9, 13, 0),
            child: weekStrip!,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(13, 11, 13, 3),
          child: _CellGrid(
            cells: cells,
            linkText: linkText,
            onLink: onOpenDetail,
            intraday: intraday,
          ),
        ),
      ],
    );
  }
}

TextStyle _deltaStyle(BuildContext context, LhCardTone tone) {
  final color = switch (tone) {
    LhCardTone.up => DunesColors.resolve(context, _kRed),
    LhCardTone.down => DunesColors.resolve(context, _kGreen),
    _ => DunesColors.resolve(context, const Color(0xFFB6B1C4)),
  };
  return LhTypography.mono(
    context: context,
    size: 10.5,
    weight: FontWeight.w600,
    color: color,
    height: 1.0,
  ).copyWith(fontFamilyFallback: const [_kMono]);
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({required this.kpi, required this.warm});

  final LhCardKpi kpi;
  final bool warm;

  @override
  Widget build(BuildContext context) {
    Color c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
        DunesColors.resolve(context, x, role: role);
    final red = c(_kRed);
    final ink = c(LhColors.ink);
    final mute = c(LhColors.mute2);
    final numColor = kpi.missing ? mute : (warm ? red : ink);
    final tone = kpi.tone;
    final pill = warm && kpi.delta != null;
    final pillBg = switch (tone) {
      LhCardTone.up => red.withAlpha(26),
      LhCardTone.down => c(_kGreen).withAlpha(26),
      _ => c(const Color(0xFF8C879E)).withAlpha(26),
    };

    return LhPressScale(
      enabled: kpi.onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: kpi.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.fromLTRB(11, 10, 11, 9),
          decoration: BoxDecoration(
            color: c(warm ? _kWarm : _kLav, role: DunesColorRole.surface),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: kpi.active
                  ? c(_kPurple, role: DunesColorRole.border)
                  : c(
                      warm ? _kWarmEdge : _kLavEdge,
                      role: DunesColorRole.border,
                    ),
              width: kpi.active ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      kpi.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LhTypography.sans(
                        context: context,
                        size: 11,
                        weight: FontWeight.w600,
                        color: mute,
                      ),
                    ),
                  ),
                  if (kpi.hint != null)
                    Text(
                      kpi.hint!,
                      style: LhTypography.sans(
                        context: context,
                        size: 10.5,
                        weight: FontWeight.w600,
                        color: c(_kPurple),
                      ),
                    )
                  else if (kpi.sparkLabel != null && kpi.spark.length >= 2)
                    Text(
                      kpi.sparkLabel!,
                      style: LhTypography.sans(
                        context: context,
                        size: 10,
                        color: mute,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: kpi.number,
                              style: LhTypography.number(
                                context: context,
                                size: 16.5,
                                color: numColor,
                              ).copyWith(height: 1.3),
                            ),
                            if (kpi.unit.isNotEmpty)
                              TextSpan(
                                text: kpi.unit,
                                style: LhTypography.sans(
                                  context: context,
                                  size: 11,
                                  weight: FontWeight.w600,
                                  color: numColor,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (kpi.delta != null) ...[
                    const SizedBox(width: 6),
                    pill
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: pillBg,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              kpi.delta!,
                              style: _deltaStyle(context, tone),
                            ),
                          )
                        : Text(kpi.delta!, style: _deltaStyle(context, tone)),
                  ],
                ],
              ),
              if (kpi.caption != null) ...[
                const SizedBox(height: 2),
                Text(
                  kpi.caption!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LhTypography.sans(
                    context: context,
                    size: 10.5,
                    color: mute,
                  ),
                ),
              ],
              if (kpi.spark.length >= 2) ...[
                const SizedBox(height: 3),
                SizedBox(
                  height: 22,
                  // 第一次出来从左往右描一遍。
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 750),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, _) => CustomPaint(
                      size: Size.infinite,
                      painter: _SparkPainter(kpi.spark, red, progress: t),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CellGrid extends StatelessWidget {
  const _CellGrid({
    required this.cells,
    required this.linkText,
    this.onLink,
    this.intraday,
  });

  final List<LhCardCell> cells;
  final String linkText;
  final VoidCallback? onLink;
  final Widget? intraday;

  @override
  Widget build(BuildContext context) {
    final line = DunesColors.resolve(
      context,
      _kLine,
      role: DunesColorRole.border,
    );
    final purple = DunesColors.resolve(context, _kPurple);
    const cols = 3;
    // 详情那格占几列：格子数正好排满时它单独占一整行。
    final linkSpan = cells.length % cols == 0 ? cols : cols - cells.length % cols;
    final mini = onLink != null && linkSpan >= 2 ? intraday : null;
    final items = <Widget>[
      for (final cell in cells) _Cell(cell: cell),
      if (onLink != null && mini != null)
        // 2026-12-15 · 分时小图 + 缩短的「详情 →」。
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 7, 6, 7),
                child: mini,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Container(width: 1, color: line),
            ),
            LhPressScale(
              scale: 0.94,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onLink,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '详情',
                          style: LhTypography.sans(
                            context: context,
                            size: 12,
                            weight: FontWeight.w700,
                            color: purple,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.arrow_forward_rounded, size: 14, color: purple),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        )
      else if (onLink != null)
        LhPressScale(
          scale: 0.94,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onLink,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        linkText,
                        style: LhTypography.sans(
                          context: context,
                          size: 12,
                          weight: FontWeight.w700,
                          color: purple,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: purple,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    final rows = <Widget>[];
    for (var start = 0; start < items.length; start += cols) {
      final rowItems = items.sublist(
        start,
        math.min(start + cols, items.length),
      );
      final linkFillsRest =
          onLink != null && start + rowItems.length == items.length;
      final slots = linkFillsRest ? rowItems.length : cols;
      rows.add(
        Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: line, width: 1)),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < slots; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Container(width: 1, color: line),
                    ),
                  Expanded(
                    flex: linkFillsRest && i == slots - 1
                        ? cols - slots + 1
                        : 1,
                    child: i < rowItems.length
                        ? rowItems[i]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.cell});

  final LhCardCell cell;

  @override
  Widget build(BuildContext context) {
    Color c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
        DunesColors.resolve(context, x, role: role);
    final mute = c(LhColors.mute2);
    final ink = c(LhColors.ink);
    return LhPressScale(
      enabled: cell.onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: cell.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(7, 9, 7, 10),
          decoration: BoxDecoration(
            color: cell.active
                ? c(LhColors.purpleSoft, role: DunesColorRole.surface)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                cell.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LhTypography.sans(
                  context: context,
                  size: 11,
                  color: cell.active ? c(_kPurple) : mute,
                  weight: cell.active ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: cell.number,
                              style: LhTypography.number(
                                context: context,
                                size: 14,
                                color: cell.missing ? mute : ink,
                              ).copyWith(height: 1.2),
                            ),
                            if (cell.unit.isNotEmpty)
                              TextSpan(
                                text: cell.unit,
                                style: LhTypography.sans(
                                  context: context,
                                  size: 10.5,
                                  color: c(LhColors.ink2),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (cell.delta != null) ...[
                    const SizedBox(width: 4),
                    Text(cell.delta!, style: _deltaStyle(context, cell.tone)),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 近 7 天小走势：平滑线 + 淡红渐隐；[progress] 0–1 画入场。
class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color, {this.progress = 1});

  final List<double> values;
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    var lo = values.first, hi = values.first;
    for (final v in values) {
      lo = math.min(lo, v);
      hi = math.max(hi, v);
    }
    final span = (hi - lo).abs() < 1e-9 ? 1.0 : hi - lo;
    final pts = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          size.width * i / (values.length - 1),
          2 + (size.height - 4) * (1 - (values[i] - lo) / span),
        ),
    ];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i + 2 < pts.length ? pts[i + 2] : p2;
      final loY = math.min(p1.dy, p2.dy);
      final hiY = math.max(p1.dy, p2.dy);
      path.cubicTo(
        p1.dx + (p2.dx - p0.dx) / 6,
        (p1.dy + (p2.dy - p0.dy) / 6).clamp(loY, hiY).toDouble(),
        p2.dx - (p3.dx - p1.dx) / 6,
        (p2.dy - (p3.dy - p1.dy) / 6).clamp(loY, hiY).toDouble(),
        p2.dx,
        p2.dy,
      );
    }
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    final t = progress.clamp(0.0, 1.0);
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withAlpha((42 * t).round()), color.withAlpha(0)],
        ).createShader(Offset.zero & size),
    );
    var line = path;
    if (t < 1) {
      line = Path();
      for (final m in path.computeMetrics()) {
        line.addPath(m.extractPath(0, m.length * t), Offset.zero);
      }
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) =>
      old.values != values || old.color != color || old.progress != progress;
}
