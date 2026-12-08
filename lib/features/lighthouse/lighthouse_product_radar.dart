import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import 'lighthouse_theme.dart';

// ════════════════════════════════════════════════════════════════════════
// 灯塔 · 产品八边形（2026-12-08，样子参照「成长概览 › 看八边形」）
//
//   产品卡右上角「八边形」按钮 → 底部面板：
//     · 八个维度，全部用产品行上现有的数算（不改后端）：
//         规模  利润、销售额
//         效率  毛利率、收入率（收入 ÷ 销售额）、成本控制（成本合计 ÷ 收入，越低越好）
//         增长  利润增长、销售增长（就是卡片上的环比）
//         稳定  近几期利润的波动（标准差 ÷ 均值，越小越好）
//     · 分数 = 在同分类里的相对位置（10–100）：规模按对数折算，比率 / 增长先夹住极端值，
//       再在同类最小～最大之间线性映射；成本率、波动反过来（越低分越高）。
//     · 实线 = 本产品，虚线 = 同分类其他产品的均值；同分类不足 3 个就和全部产品比。
//     · 低于均值最多的那一项标橙（同截图里的「管理经验 42」）。
//     · 图下面一张表写实际数：本产品 vs 同类均值，分数只管形状。
//   纯计算 + 纯展示：原始值由 native_lighthouse_page 的 _productRadarValues 组好传进来。
// ════════════════════════════════════════════════════════════════════════

enum LhRadarKind {
  /// 金额：对数折算，越大越好。
  scale,

  /// 百分比：越大越好。
  ratio,

  /// 环比 %：越大越好，夹在 -100～200。
  growth,

  /// 百分比：越小越好（成本率、波动）。
  lowerBetter,
}

class LhRadarAxisSpec {
  const LhRadarAxisSpec(this.key, this.label, this.kind);

  final String key;
  final String label;
  final LhRadarKind kind;
}

/// 八个维度（顺时针，从正上方开始）。
const kLhProductRadarAxes = <LhRadarAxisSpec>[
  LhRadarAxisSpec('profit', '利润', LhRadarKind.scale),
  LhRadarAxisSpec('grossMargin', '毛利率', LhRadarKind.ratio),
  LhRadarAxisSpec('profitGrowth', '利润增长', LhRadarKind.growth),
  LhRadarAxisSpec('stability', '稳定性', LhRadarKind.lowerBetter),
  LhRadarAxisSpec('costRate', '成本控制', LhRadarKind.lowerBetter),
  LhRadarAxisSpec('salesGrowth', '销售增长', LhRadarKind.growth),
  LhRadarAxisSpec('sales', '销售额', LhRadarKind.scale),
  LhRadarAxisSpec('takeRate', '收入率', LhRadarKind.ratio),
];

/// 一个产品的八维原始值（金额是元，比率 / 环比是 %）。
class LhRadarInput {
  const LhRadarInput(this.name, this.values);

  final String name;
  final Map<String, double?> values;
}

class LhRadarAxis {
  const LhRadarAxis({
    required this.spec,
    required this.value,
    required this.peerValue,
    required this.score,
    required this.peerScore,
  });

  final LhRadarAxisSpec spec;

  /// 本产品的原始值；null = 算不出（图上落在中心、写「暂无」）。
  final double? value;

  /// 同类其他产品原始值的均值。
  final double? peerValue;

  /// 0（暂无）或 10–100。
  final int score;
  final int? peerScore;
}

class LhRadarResult {
  const LhRadarResult({
    required this.axes,
    required this.peerCount,
    required this.peerLabel,
  });

  final List<LhRadarAxis> axes;

  /// 参与比较的其他产品个数。
  final int peerCount;

  /// 「同分类（能源）均值」/「全部产品均值」。
  final String peerLabel;

  /// 低于均值最多的一项（标橙）；没有低于均值的就是 null。
  int? get weakestIndex {
    int? best;
    var gap = 0;
    for (var i = 0; i < axes.length; i++) {
      final a = axes[i];
      final p = a.peerScore;
      if (a.value == null || p == null) continue;
      final g = p - a.score;
      if (g > gap) {
        gap = g;
        best = i;
      }
    }
    return best;
  }
}

double _radarT(LhRadarKind kind, double v) => switch (kind) {
  LhRadarKind.scale => v <= 0 ? 0 : math.log(1 + v / 100) / math.ln10,
  LhRadarKind.ratio => v.clamp(-50.0, 100.0).toDouble(),
  LhRadarKind.growth => v.clamp(-100.0, 200.0).toDouble(),
  LhRadarKind.lowerBetter => -v.clamp(0.0, 200.0).toDouble(),
};

/// 算八边形。[self] 必须在 [peers] 里（按 name 认）；[peers] 是同分类全部产品。
LhRadarResult? lighthouseProductRadar({
  required LhRadarInput self,
  required List<LhRadarInput> peers,
  required String peerLabel,
}) {
  final all = [
    self,
    for (final p in peers)
      if (p.name != self.name) p,
  ];
  final others = all.length - 1;
  if (others < 1) return null;
  final axes = <LhRadarAxis>[];
  for (final spec in kLhProductRadarAxes) {
    double? raw(LhRadarInput x) {
      final v = x.values[spec.key];
      return v != null && v.isFinite ? v : null;
    }

    final ts = <double>[
      for (final x in all)
        if (raw(x) != null) _radarT(spec.kind, raw(x)!),
    ];
    final lo = ts.isEmpty ? 0.0 : ts.reduce(math.min);
    final hi = ts.isEmpty ? 0.0 : ts.reduce(math.max);
    int? scoreOf(LhRadarInput x) {
      final v = raw(x);
      if (v == null) return null;
      if (hi - lo < 1e-9) return 55;
      return (10 + 90 * (_radarT(spec.kind, v) - lo) / (hi - lo)).round();
    }

    final otherScores = <int>[];
    final otherRaw = <double>[];
    for (final x in all.skip(1)) {
      final s = scoreOf(x);
      if (s != null) otherScores.add(s);
      final v = raw(x);
      if (v != null) otherRaw.add(v);
    }
    axes.add(
      LhRadarAxis(
        spec: spec,
        value: raw(self),
        peerValue: otherRaw.isEmpty
            ? null
            : otherRaw.reduce((a, b) => a + b) / otherRaw.length,
        score: scoreOf(self) ?? 0,
        peerScore: otherScores.isEmpty
            ? null
            : (otherScores.reduce((a, b) => a + b) / otherScores.length).round(),
      ),
    );
  }
  return LhRadarResult(axes: axes, peerCount: others, peerLabel: peerLabel);
}

/// 表里的实际数。
String lighthouseRadarValueText(LhRadarAxisSpec spec, double? v) {
  if (v == null || !v.isFinite) return '暂无';
  String pct(double x) => '${x.toStringAsFixed(x.abs() >= 100 ? 0 : 1)}%';
  switch (spec.kind) {
    case LhRadarKind.scale:
      final wan = v / 10000;
      final a = wan.abs();
      return '${wan.toStringAsFixed(a >= 100 ? 1 : (a >= 1 ? 2 : 3))}万';
    case LhRadarKind.growth:
      if (v.abs() >= 1000) return v >= 0 ? '▲>999%' : '▼>999%';
      return '${v >= 0 ? '▲' : '▼'}${pct(v.abs())}';
    case LhRadarKind.ratio:
      return pct(v);
    case LhRadarKind.lowerBetter:
      return spec.key == 'stability' ? '波动 ${pct(v)}' : pct(v);
  }
}

// ── 面板 ────────────────────────────────────────────────────────────────

const _kPurple = Color(0xFF6B4BD4);
const _kPurpleFill = Color(0x337B5CD8);
const _kPeer = Color(0xFF9A95AA);
const _kWeak = Color(0xFFD9822B);

/// 底部面板内容（外面由页面 showModalBottomSheet 包）。
class LighthouseProductRadarSheet extends StatelessWidget {
  const LighthouseProductRadarSheet({
    super.key,
    required this.name,
    required this.result,
    this.rangeLabel,
  });

  final String name;
  final LhRadarResult result;

  /// 「今日 · 2026.12.08」。
  final String? rangeLabel;

  @override
  Widget build(BuildContext context) {
    Color c(Color x, {DunesColorRole role = DunesColorRole.foreground}) =>
        DunesColors.resolve(context, x, role: role);
    final ink = c(LhColors.ink);
    final ink2 = c(LhColors.ink2);
    final mute = c(LhColors.mute2);
    final weak = result.weakestIndex;
    final peerShort = result.peerLabel.startsWith('全部') ? '全部均值' : '同类均值';

    Widget legend(Widget mark, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 5),
        Text(text, style: LhTypography.sans(context: context, size: 11, color: mute)),
      ],
    );

    TableRow row(List<Widget> cells, {bool header = false}) => TableRow(
      decoration: header
          ? null
          : BoxDecoration(
              border: Border(
                top: BorderSide(color: c(const Color(0xFFF0EDF6), role: DunesColorRole.border)),
              ),
            ),
      children: [
        for (final w in cells)
          Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: w),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: c(const Color(0xFFD9D4E4), role: DunesColorRole.border),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$name · 八维表现',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LhTypography.sans(context: context, size: 16, weight: FontWeight.w700, color: ink),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: '关闭八边形',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: c(const Color(0xFFF1EDF8), role: DunesColorRole.surface),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.close_rounded, size: 16, color: ink2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '对照：${result.peerLabel}（另 ${result.peerCount} 个产品）${rangeLabel == null ? '' : ' · $rangeLabel'}',
            style: LhTypography.sans(context: context, size: 11.5, color: mute),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, box) {
              // 左右要给「利润增长 100」这种标签留位置：画布用整宽，高度按宽折算。
              final w = math.min(420.0, box.maxWidth);
              return Center(
                child: Semantics(
                  label: '$name 八维雷达图',
                  child: SizedBox(
                    width: w,
                    height: math.min(320.0, w * 0.86),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, _) => CustomPaint(
                        painter: _RadarPainter(
                          axes: result.axes,
                          weakIndex: weak,
                          progress: t,
                          grid: c(const Color(0xFFE8E1F0), role: DunesColorRole.border),
                          gridFill: c(const Color(0xFFFAF8FD), role: DunesColorRole.surface),
                          line: c(_kPurple),
                          fill: _kPurpleFill,
                          peer: c(_kPeer),
                          weak: c(_kWeak),
                          label: ink2,
                          halo: c(Colors.white, role: DunesColorRole.surface),
                          textScale: MediaQuery.textScalerOf(context),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            children: [
              legend(Container(width: 16, height: 2.5, color: c(_kPurple)), '本产品'),
              legend(
                SizedBox(width: 16, height: 4, child: CustomPaint(painter: _DashMark(c(_kPeer)))),
                result.peerLabel,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Table(
            columnWidths: const {
              0: FlexColumnWidth(1.1),
              1: FlexColumnWidth(1.2),
              2: FlexColumnWidth(1.2),
              3: FixedColumnWidth(40),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              row(header: true, [
                Text('维度', style: LhTypography.sans(context: context, size: 11, color: mute)),
                Text('本产品', textAlign: TextAlign.right, style: LhTypography.sans(context: context, size: 11, color: mute)),
                Text(peerShort, textAlign: TextAlign.right, style: LhTypography.sans(context: context, size: 11, color: mute)),
                Text('分', textAlign: TextAlign.right, style: LhTypography.sans(context: context, size: 11, color: mute)),
              ]),
              for (var i = 0; i < result.axes.length; i++)
                () {
                  final a = result.axes[i];
                  final isWeak = i == weak;
                  final below = a.peerScore != null && a.value != null && a.score < a.peerScore!;
                  return row([
                    Text(
                      a.spec.label,
                      style: LhTypography.sans(
                        context: context,
                        size: 12.5,
                        weight: isWeak ? FontWeight.w700 : FontWeight.w500,
                        color: isWeak ? c(_kWeak) : ink,
                      ),
                    ),
                    Text(
                      lighthouseRadarValueText(a.spec, a.value),
                      textAlign: TextAlign.right,
                      style: LhTypography.number(context: context, size: 12.5, color: ink)
                          .copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      lighthouseRadarValueText(a.spec, a.peerValue),
                      textAlign: TextAlign.right,
                      style: LhTypography.number(context: context, size: 12.5, color: mute),
                    ),
                    Text(
                      a.value == null ? '—' : '${a.score}',
                      textAlign: TextAlign.right,
                      style: LhTypography.number(
                        context: context,
                        size: 12.5,
                        color: a.value == null ? mute : (below ? c(_kWeak) : c(_kPurple)),
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ]);
                }(),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '分数是在对照组里的相对位置（10–100）：规模按对数折算；成本控制看成本 ÷ 收入、'
            '稳定性看近几期利润的波动，都是越低分越高。分数只管图形，实际数以表为准。',
            style: LhTypography.sans(context: context, size: 10.5, color: mute),
          ),
        ],
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.axes,
    required this.weakIndex,
    required this.progress,
    required this.grid,
    required this.gridFill,
    required this.line,
    required this.fill,
    required this.peer,
    required this.weak,
    required this.label,
    required this.halo,
    required this.textScale,
  });

  final List<LhRadarAxis> axes;
  final int? weakIndex;
  final double progress;
  final Color grid;
  final Color gridFill;
  final Color line;
  final Color fill;
  final Color peer;
  final Color weak;
  final Color label;
  final Color halo;
  final TextScaler textScale;

  Offset _pt(Offset c, double r, int i) {
    final a = -math.pi / 2 + 2 * math.pi * i / axes.length;
    return Offset(c.dx + math.cos(a) * r, c.dy + math.sin(a) * r);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = axes.length;
    if (n < 3) return;
    final c = Offset(size.width / 2, size.height / 2);
    // 上下各留一行字，左右各留一个「成本控制 88」的宽度。
    final r = math.min(size.height / 2 - 26, size.width / 2 - 74);
    if (r <= 0) return;

    // 网格：4 圈八边形，最外圈浅底
    final outer = Path()..addPolygon([for (var i = 0; i < n; i++) _pt(c, r, i)], true);
    canvas.drawPath(outer, Paint()..color = gridFill);
    final gp = Paint()
      ..color = grid
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var k = 1; k <= 4; k++) {
      canvas.drawPath(
        Path()..addPolygon([for (var i = 0; i < n; i++) _pt(c, r * k / 4, i)], true),
        gp,
      );
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(c, _pt(c, r, i), gp);
    }

    // 同类均值：灰虚线
    final peerPts = [
      for (var i = 0; i < n; i++) _pt(c, r * ((axes[i].peerScore ?? 0) / 100) * progress, i),
    ];
    if (axes.any((a) => a.peerScore != null)) {
      final path = Path()..addPolygon(peerPts, true);
      final dash = Paint()
        ..color = peer
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      for (final m in path.computeMetrics()) {
        var d = 0.0;
        while (d < m.length) {
          canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), dash);
          d += 9;
        }
      }
    }

    // 本产品：紫实线 + 面
    final pts = [
      for (var i = 0; i < n; i++) _pt(c, r * (axes[i].score / 100) * progress, i),
    ];
    final poly = Path()..addPolygon(pts, true);
    canvas.drawPath(poly, Paint()..color = fill);
    canvas.drawPath(
      poly,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < n; i++) {
      final isWeak = i == weakIndex;
      canvas.drawCircle(pts[i], isWeak ? 4.5 : 3.2, Paint()..color = halo);
      canvas.drawCircle(pts[i], isWeak ? 4.5 : 3.2, Paint()..color = isWeak ? weak : line);
    }

    // 轴标签：「利润 92」，最弱项橙色加粗
    for (var i = 0; i < n; i++) {
      final a = axes[i];
      final isWeak = i == weakIndex;
      final tp = TextPainter(
        text: TextSpan(
          children: [
            TextSpan(text: a.spec.label),
            TextSpan(
              text: ' ${a.value == null ? '—' : a.score}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
          style: TextStyle(
            fontSize: 11,
            color: isWeak ? weak : label,
            fontWeight: isWeak ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: textScale,
        maxLines: 1,
      )..layout(maxWidth: 96);
      // 按方向往外贴：右边的左对齐、左边的右对齐、上下居中，字永远落在八边形外面。
      final ang = -math.pi / 2 + 2 * math.pi * i / n;
      final ca = math.cos(ang), sa = math.sin(ang);
      final p = _pt(c, r + 9, i);
      final x = ca > 0.3 ? p.dx : (ca < -0.3 ? p.dx - tp.width : p.dx - tp.width / 2);
      final y = sa > 0.3 ? p.dy : (sa < -0.3 ? p.dy - tp.height : p.dy - tp.height / 2);
      final dx = x.clamp(0.0, math.max(0.0, size.width - tp.width)).toDouble();
      final dy = y.clamp(0.0, math.max(0.0, size.height - tp.height)).toDouble();
      tp.paint(canvas, Offset(dx, dy));
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) =>
      old.progress != progress ||
      old.axes != axes ||
      old.weakIndex != weakIndex ||
      old.line != line;
}

class _DashMark extends CustomPainter {
  _DashMark(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 3.5, size.width), y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _DashMark old) => old.color != color;
}
