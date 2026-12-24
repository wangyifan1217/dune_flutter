import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'tag4_dune_people.dart';
import 'tag4_lighthouse.dart';

/// 人头卡片里展开的是哪一块。
enum Tag4Fold { lighthouse, performance, more }

// 灯塔和奖章，线条粗细和底部导航的图标一致。
const String _kLighthouseIcon =
    '<svg viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.9" '
    'stroke-linecap="round" stroke-linejoin="round"><path d="M9 9h6l1.5 12h-9z'
    'M9.5 9V5.5L12 3l2.5 2.5V9M3 5l3 1.2M3 10l3-1M21 5l-3 1.2M21 10l-3-1'
    'M8.2 15h7.6"/></svg>';
const String _kMedalIcon =
    '<svg viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.9" '
    'stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="9" '
    'r="5.5"/><path d="M8.5 13.5L7 21l5-2.5L17 21l-1.5-7.5"/></svg>';

const List<FontFeature> _kTnum = <FontFeature>[FontFeature.tabularFigures()];

/// 明暗两套颜色。环比按中国习惯：涨红跌绿，和灯塔一致。
class _Tones {
  const _Tones(this.dark);

  final bool dark;

  Color get ink => dark ? Colors.white : const Color(0xFF1D1B29);
  Color get sub =>
      dark ? Colors.white.withValues(alpha: 0.7) : const Color(0xFF5D5674);
  Color get line =>
      dark ? Colors.white.withValues(alpha: 0.12) : const Color(0xFFE4DDF3);
  Color get up => dark ? const Color(0xFFFF9C8C) : const Color(0xFFBC3B2A);
  Color get down => dark ? const Color(0xFF85CF9B) : const Color(0xFF2F7A4A);
  Color get lighthouseInk =>
      dark ? const Color(0xFF9CCBF0) : const Color(0xFF255C89);
  Color get lighthouseFill =>
      dark ? const Color(0xFF22303F) : const Color(0xFFEAF2F9);
  Color get performanceInk =>
      dark ? const Color(0xFFD2C2FF) : const Color(0xFF5A3FBC);
  Color get performanceFill =>
      dark ? const Color(0xFF2C2643) : const Color(0xFFF4F0FC);
  Color get mutedFill =>
      dark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF4F3F7);

  Color mom(double? pct) =>
      pct == null || pct.abs() < 0.05 ? sub : (pct > 0 ? up : down);

  TextStyle text(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w400,
  }) => TextStyle(
    fontSize: size,
    height: 1.4,
    fontWeight: weight,
    color: color ?? ink,
    fontFeatures: _kTnum,
  );
}

/// 点开一个人后并排的两张小卡：灯塔和绩效。
///
/// 收起时一眼看结论，点一下在原地展开详情（由外面按 [fold] 画）。
class Tag4SmallCards extends StatelessWidget {
  const Tag4SmallCards({
    super.key,
    required this.month,
    this.performanceMonth,
    required this.status,
    required this.lighthouse,
    required this.performance,
    required this.history,
    required this.fold,
    required this.onFold,
    required this.dark,
  });

  /// 几月的数据。沙丘看全年时，这两张卡仍然是单月的。
  final int month;
  final int? performanceMonth;

  /// null 表示灯塔还在加载。
  final Tag4LighthouseStatus? status;
  final Tag4Lighthouse? lighthouse;
  final Tag4Performance? performance;
  final List<Tag4HistoryPoint> history;
  final Tag4Fold? fold;
  final ValueChanged<Tag4Fold> onFold;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final tones = _Tones(dark);
    // 展开详情时两张小卡只留结论那一行，把高度让给详情。
    final slim = fold == Tag4Fold.lighthouse || fold == Tag4Fold.performance;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _lighthouse(context, tones, slim)),
          const SizedBox(width: 10),
          Expanded(child: _performance(tones, slim)),
        ],
      ),
    );
  }

  Widget _shell({
    required _Tones tones,
    required String title,
    required String icon,
    required Color ink,
    required Color fill,
    required Tag4Fold target,
    required bool enabled,
    required List<Widget> children,
  }) {
    final open = fold == target;
    return Semantics(
      button: enabled,
      expanded: enabled ? open : null,
      child: Material(
        color: fill,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: open ? BorderSide(color: ink, width: 2) : BorderSide.none,
        ),
        child: InkWell(
          onTap: enabled ? () => onFold(target) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 11, 11, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    SvgPicture.string(
                      icon,
                      width: 17,
                      height: 17,
                      colorFilter: ColorFilter.mode(ink, BlendMode.srcIn),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        style: tones.text(
                          13,
                          color: ink,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (target == Tag4Fold.performance &&
                        performanceMonth != null)
                      Text(
                        '$performanceMonth月',
                        style: tones.text(11, color: ink),
                      ),
                    if (enabled)
                      Icon(
                        open
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: ink,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 大字结论 + 旁边的小字，太长就一起缩小，不换行。
  Widget _headline(_Tones tones, String value, String side, Color sideInk) =>
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(
            text: value,
            children: [
              if (side.isNotEmpty)
                TextSpan(
                  text: '  $side',
                  style: tones.text(
                    12.5,
                    color: sideInk,
                    weight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          maxLines: 1,
          style: tones.text(21, weight: FontWeight.w700),
        ),
      );

  Widget _footer(_Tones tones, String label, String value) => Row(
    children: [
      Text(label, style: tones.text(12, color: tones.sub)),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: tones.text(12, weight: FontWeight.w700),
        ),
      ),
    ],
  );

  Widget _lighthouse(BuildContext context, _Tones tones, bool slim) {
    final data = lighthouse;
    if (data == null && status == null) {
      // 和取到后一样高，数字到了不会把下面的内容顶一下。
      return _shell(
        tones: tones,
        title: '灯塔',
        icon: _kLighthouseIcon,
        ink: tones.lighthouseInk,
        fill: tones.lighthouseFill,
        target: Tag4Fold.lighthouse,
        enabled: false,
        children: [_Skeleton(slim: slim, color: tones.lighthouseInk)],
      );
    }
    if (data == null) {
      final (title, hint) = switch (status!) {
        Tag4LighthouseStatus.ready => ('没有灯塔项目', '$month 月没有负责的灯塔项目，看绩效'),
        Tag4LighthouseStatus.unavailable => ('暂时读不到', '灯塔数据没有取到，刷新再试'),
        Tag4LighthouseStatus.forbidden => ('没有查看权限', '需要开通标签四的全员查看授权'),
      };
      return _shell(
        tones: tones,
        title: '灯塔',
        icon: _kLighthouseIcon,
        ink: tones.sub,
        fill: tones.mutedFill,
        target: Tag4Fold.lighthouse,
        enabled: false,
        children: [
          Text(title, style: tones.text(14, weight: FontWeight.w700)),
          if (!slim) ...[
            const SizedBox(height: 2),
            Text(hint, style: tones.text(12, color: tones.sub)),
          ],
        ],
      );
    }
    final points = [
      for (final point in history)
        if (point.revenue != null) point.revenue!,
    ];
    return _shell(
      tones: tones,
      title: '灯塔',
      icon: _kLighthouseIcon,
      ink: tones.lighthouseInk,
      fill: tones.lighthouseFill,
      target: Tag4Fold.lighthouse,
      enabled: true,
      children: [
        _headline(
          tones,
          tag4CompactMoney(data.revenue.value),
          tag4MomText(data.revenue.momPct),
          tones.mom(data.revenue.momPct),
        ),
        if (!slim) ...[
          Text(
            '$month 月营收，${data.tasks.length} 个项目',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tones.text(12, color: tones.sub),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 24,
            child: points.length < 2
                ? null
                : TweenAnimationBuilder<double>(
                    // 换人时从左到右重新画一遍，走势一眼看得出方向。
                    key: ValueKey<int>(data.userId),
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: _motion(context, 520),
                    curve: Curves.easeOutCubic,
                    builder: (context, drawn, _) => CustomPaint(
                      size: Size.infinite,
                      painter: _TrendPainter(
                        points,
                        tones.lighthouseInk,
                        drawn,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 4),
          _footer(
            tones,
            '灯塔得分',
            data.score == null
                ? (data.skipLabel.isEmpty ? '还没有分' : data.skipLabel)
                : _score(data.score!),
          ),
        ],
      ],
    );
  }

  Widget _performance(_Tones tones, bool slim) {
    final month = performanceMonth ?? this.month;
    final data = performance;
    if (data == null) {
      return _shell(
        tones: tones,
        title: '绩效',
        icon: _kMedalIcon,
        ink: tones.sub,
        fill: tones.mutedFill,
        target: Tag4Fold.performance,
        enabled: false,
        children: [
          Text('没有考核记录', style: tones.text(14, weight: FontWeight.w700)),
          if (!slim) ...[
            const SizedBox(height: 2),
            Text('$month 月没有这个人的绩效考核', style: tones.text(12, color: tones.sub)),
          ],
        ],
      );
    }
    final exempt = data.step == null;
    final graded = data.grade.isNotEmpty;
    final coefficient = data.coefficient;
    return _shell(
      tones: tones,
      title: '绩效',
      icon: _kMedalIcon,
      ink: tones.performanceInk,
      fill: tones.performanceFill,
      target: Tag4Fold.performance,
      enabled: true,
      children: [
        _headline(
          tones,
          exempt ? '免考核' : (graded ? data.grade : kTag4PendingGrade),
          graded && coefficient != null
              ? '系数 ${coefficient.toStringAsFixed(1)}'
              : '',
          tones.sub,
        ),
        if (!slim) ...[
          Text(
            exempt
                ? '$month 月不参加考核'
                : data.total == null
                ? '结果确认后显示得分'
                : '${data.released ? '考核得分' : '还没公布，暂评'} ${_score(data.total!)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tones.text(12, color: tones.sub),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 24,
            child: Center(
              child: _StepBar(step: data.step, tones: tones),
            ),
          ),
          const SizedBox(height: 4),
          _footer(tones, '考核环节', data.stageLabel),
        ],
      ],
    );
  }
}

Duration _motion(BuildContext context, int milliseconds) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

/// 取数时的占位，不转圈也不写字。
class _Skeleton extends StatelessWidget {
  const _Skeleton({required this.slim, required this.color});

  final bool slim;
  final Color color;

  @override
  Widget build(BuildContext context) {
    Widget bar(double height, double width, double box) => SizedBox(
      height: box,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: width,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(5),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      label: '正在取灯塔数据',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bar(18, 0.62, 29.4),
          if (!slim) ...[
            bar(10, 0.86, 16.8),
            const SizedBox(height: 6),
            bar(14, 1, 24),
            const SizedBox(height: 4),
            bar(10, 1, 16.8),
          ],
        ],
      ),
    );
  }
}

/// 展开的详情从下往上浮出来；换一张小卡或换一个人都会重播。
class Tag4Reveal extends StatelessWidget {
  const Tag4Reveal({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0, end: 1),
    duration: _motion(context, 260),
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 10 * (1 - t)), child: child),
    ),
    child: child,
  );
}

/// 详情看完后就近换人，不用滑回沙丘。
class Tag4StepFooter extends StatelessWidget {
  const Tag4StepFooter({
    super.key,
    required this.previous,
    required this.next,
    required this.onStep,
    required this.dark,
  });

  /// 上一个、下一个人的名字；到头了是 null。
  final String? previous;
  final String? next;
  final ValueChanged<int> onStep;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final tones = _Tones(dark);
    Widget side(String? name, int offset) {
      final back = offset < 0;
      if (name == null) return const SizedBox.shrink();
      final icon = Icon(
        back ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
        size: 20,
        color: tones.performanceInk,
      );
      return Material(
        color: tones.performanceFill,
        borderRadius: BorderRadius.circular(13),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onStep(offset),
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (back) icon,
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tones.text(
                      13.5,
                      color: tones.performanceInk,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                if (!back) icon,
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        Expanded(child: side(previous, -1)),
        const SizedBox(width: 10),
        Expanded(child: side(next, 1)),
      ],
    );
  }
}

String _score(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

class _StepBar extends StatelessWidget {
  const _StepBar({
    required this.step,
    required this.tones,
    this.labels = false,
  });

  final int? step;
  final _Tones tones;
  final bool labels;

  @override
  Widget build(BuildContext context) {
    final at = step ?? 0;
    final last = Tag4Performance.steps.length;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, name) in Tag4Performance.steps.indexed) ...[
          if (index > 0) const SizedBox(width: 3),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 7,
                  decoration: BoxDecoration(
                    color: index + 1 < at || at == last
                        ? const Color(0xFF7B5CD8)
                        : index + 1 == at
                        ? const Color(0xFFE0A53A)
                        : tones.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                if (labels) ...[
                  const SizedBox(height: 4),
                  Text(
                    name,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: tones.text(
                      11,
                      color: index + 1 == at ? tones.ink : tones.sub,
                      weight: index + 1 == at
                          ? FontWeight.w700
                          : FontWeight.w400,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter(this.values, this.color, this.drawn);

  final List<double> values;
  final Color color;

  /// 画到哪儿了，0~1。
  final double drawn;

  @override
  void paint(Canvas canvas, Size size) {
    final low = values.reduce(math.min);
    final span = values.reduce(math.max) - low;
    Offset at(int index) => Offset(
      2 + (size.width - 4) * index / (values.length - 1),
      span <= 0
          ? size.height / 2
          : size.height - 3 - (values[index] - low) / span * (size.height - 6),
    );
    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      line.lineTo(at(i).dx, at(i).dy);
    }
    final area = Path.from(line)
      ..lineTo(at(values.length - 1).dx, size.height)
      ..lineTo(at(0).dx, size.height)
      ..close();
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(-4, -4, 2 + size.width * drawn, size.height + 4))
      ..drawPath(area, Paint()..color = color.withValues(alpha: 0.14))
      ..drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      )
      ..restore();
    if (drawn >= 1) {
      canvas.drawCircle(at(values.length - 1), 2.6, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.drawn != drawn ||
      oldDelegate.values != values ||
      oldDelegate.color != color;
}

/// 灯塔展开：合计 + 每个项目。
class Tag4LighthouseDetail extends StatelessWidget {
  const Tag4LighthouseDetail({
    super.key,
    required this.data,
    required this.dark,
  });

  final Tag4Lighthouse data;
  final bool dark;

  Widget _figure(
    _Tones tones,
    String name,
    Tag4Figure? figure,
    String Function(double) format, {
    double size = 13.5,
  }) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: tones.text(11.5, color: tones.sub)),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            figure == null ? '—' : format(figure.value),
            style: tones.text(size, weight: FontWeight.w700),
          ),
        ),
        Text(
          figure == null
              ? ''
              : (figure.momPct == null ? '上月无数据' : tag4MomText(figure.momPct)),
          style: tones.text(
            12,
            color: tones.mom(figure?.momPct),
            weight: figure?.momPct == null ? FontWeight.w400 : FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tones = _Tones(dark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
          decoration: BoxDecoration(
            color: tones.lighthouseFill,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              _figure(tones, '营收', data.revenue, tag4CompactMoney, size: 16),
              const SizedBox(width: 8),
              _figure(tones, '利润', data.profit, tag4CompactMoney, size: 16),
              const SizedBox(width: 8),
              _figure(tones, '真实用户', data.users, tag4CompactCount, size: 16),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('负责的项目', style: tones.text(14, weight: FontWeight.w700)),
        for (final task in data.tasks) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tones.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        task.province.isEmpty || task.province == '全国'
                            ? task.name
                            : '${task.name}，${task.province}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tones.text(14, weight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '占 ${task.weight.round()}%',
                      style: tones.text(12, color: tones.sub),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _score(task.score),
                      style: tones.text(
                        15,
                        color: tones.performanceInk,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    _figure(tones, '营收', task.revenue, tag4CompactMoney),
                    const SizedBox(width: 8),
                    _figure(tones, '利润', task.profit, tag4CompactMoney),
                    const SizedBox(width: 8),
                    _figure(tones, '用户', task.users, tag4CompactCount),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          '右上角是项目得分，百分比是和上月比，涨红跌绿。',
          style: tones.text(12, color: tones.sub),
        ),
      ],
    );
  }
}

/// 绩效展开：流程、每项指标、近 6 个月档位。
class Tag4PerformanceDetail extends StatelessWidget {
  const Tag4PerformanceDetail({
    super.key,
    required this.data,
    required this.history,
    required this.dark,
  });

  final Tag4Performance data;
  final List<Tag4HistoryPoint> history;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final tones = _Tones(dark);
    final step = data.step;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (step != null)
          Container(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
            decoration: BoxDecoration(
              color: tones.performanceFill,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        data.stageLabel,
                        style: tones.text(13, weight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      step == 0
                          ? '还没开始'
                          : '第 $step 步，共 ${Tag4Performance.steps.length} 步',
                      style: tones.text(12.5, color: tones.sub),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _StepBar(step: step, tones: tones, labels: true),
              ],
            ),
          ),
        if (data.lines.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '考核指标',
                  style: tones.text(14, weight: FontWeight.w700),
                ),
              ),
              Text(
                data.total == null ? '得分还没公布' : '合计 ${_score(data.total!)} 分',
                style: tones.text(12, color: tones.sub),
              ),
            ],
          ),
          for (final line in data.lines) _line(tones, line),
        ],
        if (history.any((point) => point.stage.isNotEmpty)) ...[
          const SizedBox(height: 14),
          Text(
            '近 ${history.length} 个月',
            style: tones.text(14, weight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final (index, point) in history.indexed) ...[
                if (index > 0) const SizedBox(width: 6),
                Expanded(child: _month(tones, point)),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _line(_Tones tones, Tag4PerformanceLine line) {
    final score = line.score;
    final color = score == null || score >= 85
        ? const Color(0xFF7B5CD8)
        : score >= 75
        ? const Color(0xFFA994E6)
        : const Color(0xFFEE8A74);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tones.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  line.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tones.text(13.5, weight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '权重 ${_score(line.weight)}%',
                style: tones.text(12, color: tones.sub),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 40),
                child: Text(
                  score == null ? '—' : _score(score),
                  textAlign: TextAlign.right,
                  style: tones.text(15, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: ((score ?? 0) / 100).clamp(0.0, 1.0),
              minHeight: 7,
              color: color,
              backgroundColor: color.withValues(alpha: 0.16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _month(_Tones tones, Tag4HistoryPoint point) {
    final graded = point.grade.isNotEmpty;
    final tone = tag4GradeTone(graded ? point.grade : kTag4PendingGrade);
    final text = graded
        ? point.grade
        : switch (point.stage) {
            '' => '—',
            'exempt' => '免',
            _ => '待评',
          };
    return Column(
      children: [
        Container(
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: graded ? tone.fill : tones.mutedFill,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            text,
            maxLines: 1,
            style: tones.text(
              graded ? 15 : 12,
              color: graded ? tone.ink : tones.sub,
              weight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '${point.monthNumber} 月',
          style: tones.text(11.5, color: tones.sub),
        ),
      ],
    );
  }
}

/// 卡片顶上的小尖角，指着沙丘里选中的那个人。
class Tag4CardNotch extends CustomPainter {
  const Tag4CardNotch(this.fill, this.border);

  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height);
    canvas
      ..drawPath(path, Paint()..color = fill)
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = border,
      );
  }

  @override
  bool shouldRepaint(covariant Tag4CardNotch oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.border != border;
}
