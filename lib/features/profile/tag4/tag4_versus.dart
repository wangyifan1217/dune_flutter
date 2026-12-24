import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tag4_dune_stage.dart';

const List<FontFeature> _kTnum = <FontFeature>[FontFeature.tabularFigures()];
const Color _kLeftSand = Color(0xFF7B5CD8);
const Color _kRightSand = Color(0xFFE0AE5A);

/// 对阵的一方：一个人、一个组或全公司。
class Tag4VersusSide {
  const Tag4VersusSide({
    required this.id,
    required this.name,
    required this.note,
    required this.score,
    required this.face,
  });

  final String id;
  final String name;
  final String note;

  /// 四舍五入后的综合分；没有分是 null。
  final int? score;

  /// 站在沙丘顶上的头像。
  final Widget face;
}

/// 两座沙丘对阵：谁分高，谁的沙丘就高。还没选对手时右边是一座等人的空沙丘。
class Tag4VersusBand extends StatelessWidget {
  const Tag4VersusBand({super.key, required this.left, required this.right});

  final Tag4VersusSide left;
  final Tag4VersusSide? right;

  static const double _full = 66;
  static const double _low = 30;

  /// 高的一方堆满，低的一方按分差矮下去，一眼看出差多少。
  static (double, double) heights(int? left, int? right) {
    if (left == null && right == null) return (_low, _low);
    if (left == null) return (_low, _full);
    if (right == null) return (_full, _low);
    final gap = math.min(_full - _low, (left - right).abs() * 2.0);
    final short = ((_full - gap) / _Heap.cell).ceil() * _Heap.cell;
    return left >= right
        ? (_full, gap == 0 ? _full : short)
        : (short, _full);
  }

  @override
  Widget build(BuildContext context) {
    final other = right;
    final (leftHeight, rightHeight) = heights(left.score, other?.score);
    final gap = left.score == null || other?.score == null
        ? null
        : (left.score! - other!.score!).abs();
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kDuneNight, Color(0xFF34276A)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CustomPaint(
            painter: const _NightPainter(),
            // 聊天卡片比手机首页窄，整幅等比缩小。
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: 330,
                height: 140,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _dune(left, leftHeight, _kLeftSand, Colors.white),
                    Expanded(child: _gap(gap, other)),
                    _dune(
                      other,
                      rightHeight,
                      other == null ? const Color(0xFF5A4A86) : _kRightSand,
                      const Color(0xFF2B1C05),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(
            height: 3,
            child: ColoredBox(color: Color(0xFFC9A867)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 9, bottom: 12),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 330,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _name(left.name, left.note),
                    _name(other?.name ?? '和谁比？', other?.note ?? '点沙丘里的头像'),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dune(Tag4VersusSide? side, double height, Color sand, Color ink) =>
      SizedBox(
        width: 132,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: KeyedSubtree(
                key: ValueKey<String>(side?.id ?? 'waiting'),
                child: side?.face ?? const _EmptySeat(),
              ),
            ),
            _Heap(
              height: height,
              color: sand,
              child: side == null
                  ? null
                  : Text(
                      side.score == null ? '—' : '${side.score}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 25,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontFeatures: _kTnum,
                      ),
                    ),
            ),
          ],
        ),
      );

  Widget _gap(int? gap, Tag4VersusSide? other) {
    if (other == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              switch (gap) {
                null => '还比不了',
                0 => '打平',
                _ => '$gap 分',
              },
              maxLines: 1,
              style: TextStyle(
                fontSize: gap == null ? 13 : 20,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: kDuneGold,
                fontFeatures: _kTnum,
              ),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              switch (gap) {
                null => '有一方没有分',
                0 => '综合分',
                _ => '综合分相差',
              },
              maxLines: 1,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: Color(0xFFD9D0F2),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _name(String name, String note) => SizedBox(
    width: 132,
    child: Column(
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 15,
            height: 1.35,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        Text(
          note,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11.5,
            height: 1.45,
            color: Color(0xFFD9D0F2),
          ),
        ),
      ],
    ),
  );
}

/// 一座像素沙丘。换对手时从现在的高度长上去或塌下来。
class _Heap extends StatelessWidget {
  const _Heap({required this.height, required this.color, this.child});

  static const double cell = 6;

  final double height;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 6, end: height),
    duration: MediaQuery.maybeDisableAnimationsOf(context) ?? false
        ? Duration.zero
        : const Duration(milliseconds: 460),
    curve: Curves.easeOutCubic,
    builder: (context, tall, child) => SizedBox(
      width: 132,
      height: tall,
      child: CustomPaint(
        painter: _HeapPainter(color),
        // 沙丘还没长高时，数字先被地面挡住，不会撑破布局。
        child: ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: 0,
            maxHeight: 40,
            child: child,
          ),
        ),
      ),
    ),
    child: child,
  );
}

class _HeapPainter extends CustomPainter {
  const _HeapPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = _Heap.cell;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    final sand = Paint()
      ..color = color
      ..isAntiAlias = false;
    final shade = Paint()
      ..color = Color.lerp(color, Colors.black, 0.13)!
      ..isAntiAlias = false;
    final rows = (size.height / cell).ceil();
    for (var row = 0; row < rows; row++) {
      // 顶上平的，正好站一个人；每两层往外宽一格。
      final width = math.min(size.width, 72.0 + (row ~/ 2) * 2 * cell);
      final left = (size.width - width) / 2;
      final top = row * cell;
      canvas.drawRect(Rect.fromLTWH(left, top, width, cell + 0.5), sand);
      if (row.isOdd) {
        canvas
          ..drawRect(
            Rect.fromLTWH(left + cell + (row * 18) % 30, top, cell * 2, cell),
            shade,
          )
          ..drawRect(
            Rect.fromLTWH(
              left + width - cell * 4 - (row * 12) % 18,
              top,
              cell,
              cell,
            ),
            shade,
          );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeapPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 星星和远处的沙丘。
class _NightPainter extends CustomPainter {
  const _NightPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final star = Paint()
      ..color = const Color(0xFF8D7FBE)
      ..isAntiAlias = false;
    for (final (x, y) in const [
      (0.07, 30.0),
      (0.42, 22.0),
      (0.5, 12.0),
      (0.58, 42.0),
      (0.93, 26.0),
    ]) {
      canvas.drawRect(Rect.fromLTWH(size.width * x, y, 3, 3), star);
    }
    final far = Paint()
      ..color = const Color(0xFF2F2460)
      ..isAntiAlias = false;
    canvas
      ..drawRect(
        Rect.fromLTWH(0, size.height - 24, size.width, 24),
        far,
      )
      ..drawRect(
        Rect.fromLTWH(size.width / 2 - 59, size.height - 36, 118, 12),
        far,
      );
  }

  @override
  bool shouldRepaint(covariant _NightPainter oldDelegate) => false;
}

/// 还没选对手：虚线空位。
class _EmptySeat extends StatelessWidget {
  const _EmptySeat();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 52,
    height: 52,
    child: CustomPaint(
      painter: _DashedPainter(),
      child: Center(
        child: Text(
          '?',
          style: TextStyle(fontSize: 22, height: 1.1, color: kDuneGold),
        ),
      ),
    ),
  );
}

class _DashedPainter extends CustomPainter {
  const _DashedPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = kDuneGold;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(14),
        ),
      );
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 9) {
        canvas.drawPath(
          metric.extractPath(at, math.min(at + 4.5, metric.length)),
          line,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedPainter oldDelegate) => false;
}

/// 换对手：和谁比，点一下就换，沙丘原地变高变矮。
class Tag4OpponentTabs extends StatelessWidget {
  const Tag4OpponentTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
    required this.dark,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: dark ? const Color(0xFF2C2643) : const Color(0xFFF1EDFA),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selected,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i != selected
                        ? Colors.transparent
                        : (dark ? const Color(0xFF5A4A8E) : Colors.white),
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: i == selected && !dark
                        ? const [
                            BoxShadow(
                              color: Color(0x293C2878),
                              blurRadius: 3,
                              offset: Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: dark
                          ? Colors.white
                          : (i == selected
                                ? const Color(0xFF2B2160)
                                : const Color(0xFF5D5674)),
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

/// 一个维度：数字在两头，两条从中间往外长，领先的一边颜色更实。
class Tag4VersusBar extends StatelessWidget {
  const Tag4VersusBar({
    super.key,
    required this.name,
    required this.left,
    required this.right,
    required this.dark,
  });

  final String name;
  final int? left;
  final int? right;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final leftLeads = left != null && left! >= (right ?? -1);
    final rightLeads = right != null && right! >= (left ?? -1);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        children: [
          _VersusLine(
            label: name,
            left: left == null ? '—' : '$left',
            right: right == null ? '—' : '$right',
            leftLeads: leftLeads,
            rightLeads: rightLeads,
            size: 16,
            dark: dark,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: _bar(left, _kLeftSand, leftLeads, true)),
              const SizedBox(width: 4),
              Expanded(
                child: _bar(right, const Color(0xFFD9A24A), rightLeads, false),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bar(int? score, Color color, bool leads, bool fromRight) {
    final radius = BorderRadius.horizontal(
      left: Radius.circular(fromRight ? 4 : 1),
      right: Radius.circular(fromRight ? 1 : 4),
    );
    return ClipRRect(
      borderRadius: radius,
      child: Container(
        height: 8,
        color: color.withValues(alpha: 0.13),
        alignment: fromRight ? Alignment.centerRight : Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          alignment: fromRight ? Alignment.centerRight : Alignment.centerLeft,
          widthFactor: ((score ?? 0) / 100).clamp(0.0, 1.0),
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: leads ? color : color.withValues(alpha: 0.42),
              borderRadius: radius,
            ),
          ),
        ),
      ),
    );
  }
}

/// 一行指标：好的一方加粗上色。[lead] 大于 0 是左边好，小于 0 是右边好。
class Tag4VersusRow extends StatelessWidget {
  const Tag4VersusRow({
    super.key,
    required this.label,
    required this.left,
    required this.right,
    required this.dark,
    this.lead = 0,
  });

  final String label;
  final String left;
  final String right;
  final int lead;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 38),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      border: Border(
        top: BorderSide(
          color: dark
              ? Colors.white.withValues(alpha: 0.09)
              : const Color(0xFFEEE9F7),
        ),
      ),
    ),
    child: _VersusLine(
      label: label,
      left: left,
      right: right,
      leftLeads: lead > 0,
      rightLeads: lead < 0,
      size: 13.5,
      dark: dark,
    ),
  );
}

class _VersusLine extends StatelessWidget {
  const _VersusLine({
    required this.label,
    required this.left,
    required this.right,
    required this.leftLeads,
    required this.rightLeads,
    required this.size,
    required this.dark,
  });

  final String label;
  final String left;
  final String right;
  final bool leftLeads;
  final bool rightLeads;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final quiet = dark ? Colors.white70 : const Color(0xFF5D5674);
    Widget value(String text, bool leads, Color ink, TextAlign align) =>
        Expanded(
          child: Text(
            text,
            textAlign: align,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: size,
              height: 1.4,
              fontWeight: leads ? FontWeight.w700 : FontWeight.w500,
              color: leads ? ink : quiet,
              fontFeatures: _kTnum,
            ),
          ),
        );
    return Row(
      children: [
        value(
          left,
          leftLeads,
          dark ? const Color(0xFFD2C2FF) : const Color(0xFF5A3FBC),
          TextAlign.left,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              color: dark ? Colors.white70 : const Color(0xFF5D5674),
            ),
          ),
        ),
        value(
          right,
          rightLeads,
          dark ? kDuneGold : const Color(0xFF8A5714),
          TextAlign.right,
        ),
      ],
    );
  }
}
