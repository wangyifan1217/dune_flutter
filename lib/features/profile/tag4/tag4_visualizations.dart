import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_theme.dart';
import 'tag4_models.dart';

const Color _kTag4Ink = Color(0xFF1D1B29);
const Color _kTag4Sub = Color(0xFF6B6680);

/// 平滑数字滚动计数器（支持隐私脱敏、带符号金额、表格等宽数字）。
/// 动画完成后自动停止，零常驻 CPU 占用。
class Tag4AnimatedCurrency extends StatelessWidget {
  const Tag4AnimatedCurrency({
    super.key,
    required this.value,
    required this.masked,
    required this.style,
    this.showSign = false,
    this.duration = const Duration(milliseconds: 520),
  });

  final double value;
  final bool masked;
  final TextStyle style;
  final bool showSign;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final tabularStyle = style.copyWith(
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    if (masked) {
      return Text(
        formatTag4Currency(value, masked: true, showSign: showSign),
        style: tabularStyle,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, animatedValue, _) {
        return Text(
          formatTag4Currency(animatedValue, masked: false, showSign: showSign),
          style: tabularStyle,
        );
      },
    );
  }
}

/// 一次性交错淡入上滑容器（切换视角或月份时呈现柔和层叠入场，停稳后零 Ticker 占用）。
class Tag4StaggerReveal extends StatelessWidget {
  const Tag4StaggerReveal({
    super.key,
    required this.index,
    required this.child,
    this.offsetY = 16,
  });

  final int index;
  final Widget child;
  final double offsetY;

  @override
  Widget build(BuildContext context) {
    final totalMs = 340 + (index.clamp(0, 6) * 70);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Curves.easeOutCubic,
      builder: (context, t, childWidget) {
        final delayThreshold = (index.clamp(0, 6) * 0.08).clamp(0.0, 0.42);
        final localT = ((t - delayThreshold) / (1 - delayThreshold)).clamp(
          0.0,
          1.0,
        );
        final eased = Curves.easeOutCubic.transform(localT);
        return Opacity(
          opacity: eased,
          child: Transform.translate(
            offset: Offset(0, (1 - eased) * offsetY),
            child: childWidget,
          ),
        );
      },
      child: child,
    );
  }
}

/// 动态四维能力雷达图（切换月份时多边形平滑形变，点击顶点可高亮查看维度详情）。
class Tag4RadarChart extends StatefulWidget {
  const Tag4RadarChart({
    super.key,
    required this.dimensions,
    this.size = 212,
    this.selectedIndex,
    this.onSelectDimension,
    this.showSelectedBanner = true,
  });

  final List<Tag4DimensionScore> dimensions;
  final double size;
  final int? selectedIndex;
  final ValueChanged<int>? onSelectDimension;
  final bool showSelectedBanner;

  @override
  State<Tag4RadarChart> createState() => _Tag4RadarChartState();
}

class _Tag4RadarChartState extends State<Tag4RadarChart>
    with SingleTickerProviderStateMixin {
  static const double _sideLabelWidth = 88;
  static const double _sideLabelGap = 12;

  late final AnimationController _controller;
  late List<double> _fromScores;
  late List<double> _toScores;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _selectedIndex = _clampIndex(widget.selectedIndex ?? 0);
    _toScores = _extractScores(widget.dimensions);
    _fromScores = List<double>.filled(_toScores.length, 0);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    )..forward();
  }

  int _clampIndex(int raw) {
    if (widget.dimensions.isEmpty) return 0;
    return raw.clamp(0, widget.dimensions.length - 1);
  }

  @override
  void didUpdateWidget(covariant Tag4RadarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextScores = _extractScores(widget.dimensions);
    if (!_listEquals(nextScores, _toScores)) {
      _fromScores = _currentScores();
      _toScores = nextScores;
      _controller
        ..reset()
        ..forward();
    }
    if (widget.selectedIndex != null) {
      _selectedIndex = _clampIndex(widget.selectedIndex!);
    } else if (_selectedIndex >= widget.dimensions.length) {
      _selectedIndex = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<double> _extractScores(List<Tag4DimensionScore> dims) {
    return dims
        .map((d) => d.hasData ? (d.score / 100.0).clamp(0.0, 1.0) : 0.0)
        .toList();
  }

  List<double> _currentScores() {
    final t = Curves.easeOutCubic.transform(_controller.value);
    final count = _toScores.length;
    return List<double>.generate(count, (i) {
      final a = i < _fromScores.length ? _fromScores[i] : 0.0;
      return a + (_toScores[i] - a) * t;
    });
  }

  bool _listEquals(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 0.0001) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.dimensions.isEmpty) return const SizedBox.shrink();
    final selected = widget.dimensions[_selectedIndex];
    final scored = widget.dimensions.where((d) => d.hasData).toList();
    final avg = scored.isEmpty
        ? null
        : scored.fold<int>(0, (sum, d) => sum + d.score) / scored.length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width:
                2 *
                (widget.size * _RadarPainter.radiusFactor +
                    _sideLabelGap +
                    _sideLabelWidth),
            height: widget.size + 46,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final scores = _currentScores();
                return Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    CustomPaint(
                      size: Size(widget.size, widget.size),
                      painter: _RadarPainter(
                        scores: scores,
                        colors: widget.dimensions.map((d) => d.color).toList(),
                        selectedIndex: _selectedIndex,
                      ),
                    ),
                    // 中心综合得分微章
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0xFF7B5CD8)
                              .withValues(alpha: 0.22),
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: const Color(0xFF5A458F)
                                .withValues(alpha: 0.10),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            avg?.toStringAsFixed(1) ?? '—',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF2B204B),
                              height: 1.05,
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            scored.isEmpty
                                ? '暂无数据'
                                : scored.length < widget.dimensions.length
                                ? '已采集均分'
                                : '综合分',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: _kTag4Sub,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 四个方向的交互式标签
                    ..._buildAxisLabels(),
                  ],
                );
              },
            ),
          ),
        ),
        if (widget.showSelectedBanner) ...<Widget>[
          const SizedBox(height: 6),
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: selected.color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected.color.withValues(alpha: 0.22)),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: selected.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    selected.hasData
                        ? '${selected.name} ${selected.score} 分${selected.status == 'partial' ? ' · 部分数据' : ''}'
                        : '${selected.name} · ${selected.statusLabel}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kTag4Ink,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildAxisLabels() {
    final dims = widget.dimensions;
    final alignments = <Alignment>[
      Alignment.topCenter,
      Alignment.centerRight,
      Alignment.bottomCenter,
      Alignment.centerLeft,
    ];
    return List<Widget>.generate(math.min(dims.length, 4), (i) {
      final d = dims[i];
      final isSelected = i == _selectedIndex;
      final label = GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _selectedIndex = i);
          widget.onSelectDimension?.call(i);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? d.color.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isSelected
                  ? d.color.withValues(alpha: 0.45)
                  : DunesColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                d.name.replaceAll('力', ''),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? d.color : _kTag4Ink,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                d.hasData ? '${d.score}' : '—',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: d.color,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      final isSideLabel = i == 1 || i == 3;
      return Align(
        alignment: alignments[i],
        child: isSideLabel
            ? SizedBox(
                width: _sideLabelWidth,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: i == 1
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: label,
                ),
              )
            : label,
      );
    });
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.scores,
    required this.colors,
    required this.selectedIndex,
  });

  static const double radiusFactor = 0.37;

  final List<double> scores;
  final List<Color> colors;
  final int selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final count = scores.length;
    if (count < 3) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * radiusFactor;

    final gridPaint = Paint()
      ..color = const Color(0xFF7B5CD8).withValues(alpha: 0.13)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // 4 层同心网格
    for (var ring = 1; ring <= 4; ring++) {
      final r = radius * (ring / 4);
      final path = Path();
      for (var i = 0; i < count; i++) {
        final angle = -math.pi / 2 + (2 * math.pi * i / count);
        final p = Offset(
          center.dx + r * math.cos(angle),
          center.dy + r * math.sin(angle),
        );
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      canvas.drawPath(path, gridPaint);
    }

    // 放射轴线
    for (var i = 0; i < count; i++) {
      final angle = -math.pi / 2 + (2 * math.pi * i / count);
      final end = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      canvas.drawLine(center, end, gridPaint);
    }

    // 数据多边形
    final dataPoints = <Offset>[];
    final dataPath = Path();
    for (var i = 0; i < count; i++) {
      final angle = -math.pi / 2 + (2 * math.pi * i / count);
      final r = radius * scores[i];
      final p = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      dataPoints.add(p);
      if (i == 0) {
        dataPath.moveTo(p.dx, p.dy);
      } else {
        dataPath.lineTo(p.dx, p.dy);
      }
    }
    dataPath.close();

    final fillPaint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          const Color(0xFF8B6CF0).withValues(alpha: 0.38),
          const Color(0xFF3B6E96).withValues(alpha: 0.16),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.fill;
    canvas.drawPath(dataPath, fillPaint);

    final strokePaint = Paint()
      ..color = const Color(0xFF6B4FD1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(dataPath, strokePaint);

    // 顶点圆点 + 选中光晕
    for (var i = 0; i < dataPoints.length; i++) {
      final p = dataPoints[i];
      final c = i < colors.length ? colors[i] : const Color(0xFF7B5CD8);
      if (i == selectedIndex) {
        canvas.drawCircle(p, 9, Paint()..color = c.withValues(alpha: 0.22));
      }
      canvas.drawCircle(p, 5.2, Paint()..color = Colors.white);
      canvas.drawCircle(p, 3.6, Paint()..color = c);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.scores != scores;
  }
}

/// 交互式动画甘特图（支持“今日”竖线光标、条形入场生长、奖惩菱形节点、老板全景分类筛选与点击展开详情）。
class Tag4GanttChart extends StatefulWidget {
  const Tag4GanttChart({
    super.key,
    required this.title,
    required this.subtitle,
    required this.items,
    required this.totalDays,
    required this.todayDay,
    required this.masked,
    this.enableCategoryFilter = false,
    this.limitInitialRows = false,
    this.focusDepartment,
  });

  final String title;
  final String subtitle;
  final List<Tag4GanttItem> items;
  final int totalDays;
  final int todayDay;
  final bool masked;
  final bool enableCategoryFilter;
  final bool limitInitialRows;
  final String? focusDepartment;

  @override
  State<Tag4GanttChart> createState() => _Tag4GanttChartState();
}

class _Tag4GanttChartState extends State<Tag4GanttChart> {
  final ScrollController _horizontalController = ScrollController();
  bool _isDragging = false;
  String? _selectedId;
  String? _hoveredId;
  String _selectedCategory = '全部';
  int _rowLimit = 12;
  List<Tag4GanttItem>? _cachedItems;

  @override
  void dispose() {
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant Tag4GanttChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.items, widget.items) ||
        oldWidget.focusDepartment != widget.focusDepartment ||
        oldWidget.enableCategoryFilter != widget.enableCategoryFilter ||
        oldWidget.limitInitialRows != widget.limitInitialRows ||
        oldWidget.todayDay != widget.todayDay) {
      _cachedItems = null;
      _rowLimit = 12;
      if (!_categories.contains(_selectedCategory)) _selectedCategory = '全部';
    }
    if (_selectedId != null &&
        !widget.items.any((item) => item.id == _selectedId)) {
      _selectedId = null;
    }
  }

  List<String> get _categories {
    final seen = <String>[];
    for (final item in widget.items) {
      if (item.category.isNotEmpty && !seen.contains(item.category)) {
        seen.add(item.category);
      }
    }
    return seen;
  }

  List<Tag4GanttItem> _filterItems() {
    return widget.items
        .where((item) {
          if (widget.focusDepartment != null &&
              widget.focusDepartment!.isNotEmpty &&
              item.department.isNotEmpty &&
              item.department != widget.focusDepartment) {
            return false;
          }
          if (widget.enableCategoryFilter &&
              _selectedCategory != '全部' &&
              item.category != _selectedCategory) {
            return false;
          }
          return true;
        })
        .toList(growable: false);
  }

  List<Tag4GanttItem> _orderedItems() {
    final items = _filterItems();
    if (!widget.limitInitialRows || items.length <= _rowLimit) return items;
    // 首屏最多置顶 2 条风险预警，避免历史月逾期任务霸屏，其余优先展示推进中与已完成任务。
    final delayed = <Tag4GanttItem>[];
    final active = <Tag4GanttItem>[];
    final completed = <Tag4GanttItem>[];
    for (final item in items) {
      switch (item.status) {
        case Tag4GanttStatus.delayed:
          delayed.add(item);
        case Tag4GanttStatus.inProgress:
        case Tag4GanttStatus.upcoming:
          active.add(item);
        case Tag4GanttStatus.completed:
          completed.add(item);
      }
    }
    int byTime(Tag4GanttItem a, Tag4GanttItem b) {
      final start = a.startDay.compareTo(b.startDay);
      if (start != 0) return start;
      return a.endDay.compareTo(b.endDay);
    }

    delayed.sort(byTime);
    active.sort(byTime);
    completed.sort(byTime);
    final topDelayed = delayed.take(2).toList(growable: false);
    final restDelayed = delayed.skip(2).toList(growable: false);
    return <Tag4GanttItem>[
      ...active,
      ...topDelayed,
      ...completed,
      ...restDelayed,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _cachedItems ??= _orderedItems();
    final renderedItems = widget.limitInitialRows
        ? visibleItems.take(_rowLimit).toList(growable: false)
        : visibleItems;
    final remaining = visibleItems.length - renderedItems.length;
    final ticks = <int>[1, 5, 10, 15, 20, 25, widget.totalDays];
    final categories = _categories;
    final completedCount = visibleItems
        .where((i) => i.status == Tag4GanttStatus.completed)
        .length;
    final inProgressCount = visibleItems
        .where((i) => i.status == Tag4GanttStatus.inProgress)
        .length;
    final delayedCount = visibleItems
        .where((i) => i.status == Tag4GanttStatus.delayed)
        .length;
    final avgProgress = visibleItems.isEmpty
        ? 0
        : ((visibleItems.fold<double>(0, (s, i) => s + i.progress) /
                      visibleItems.length) *
                  100)
              .round();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: DunesColors.border),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF1F1738).withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.view_timeline_rounded,
                          size: 18,
                          color: Color(0xFF6B4FD1),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            widget.title,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: _kTag4Ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.subtitle,
                      style: const TextStyle(fontSize: 12, color: _kTag4Sub),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  _legendDot('已完成', Tag4GanttStatus.completed.color),
                  _legendDot('推进中', Tag4GanttStatus.inProgress.color),
                  _legendDot('预警', Tag4GanttStatus.delayed.color),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (widget.enableCategoryFilter) ...[
            // 老板全景进度摘要条 + 多维泳道切换
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F5FC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF7B5CD8).withValues(alpha: 0.14),
                ),
              ),
              child: Wrap(
                spacing: 14,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  _summaryStat(
                    '总泳道',
                    '${visibleItems.length} 项',
                    const Color(0xFF5A458F),
                  ),
                  _summaryStat(
                    '已完成',
                    '$completedCount',
                    Tag4GanttStatus.completed.color,
                  ),
                  _summaryStat(
                    '推进中',
                    '$inProgressCount',
                    Tag4GanttStatus.inProgress.color,
                  ),
                  _summaryStat(
                    '风险关注',
                    '$delayedCount',
                    Tag4GanttStatus.delayed.color,
                  ),
                  _summaryStat(
                    '综合达成率',
                    '$avgProgress%',
                    const Color(0xFF3B6E96),
                  ),
                ],
              ),
            ),
            if (categories.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _categoryPill('全部', widget.items.length),
                  for (final cat in categories)
                    _categoryPill(
                      cat,
                      widget.items.where((i) => i.category == cat).length,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              const rowPadH = 6.0;
              const colGap = 12.0;
              final isCompact = constraints.maxWidth < 560;
              final labelWidth = isCompact ? 150.0 : 178.0;
              final minTrackWidth = math.max(460.0, widget.totalDays * 22.0);
              final minCanvasWidth =
                  labelWidth + colGap + rowPadH * 2 + minTrackWidth;
              final canvasWidth = math.max(
                constraints.maxWidth,
                minCanvasWidth,
              );
              final needsHorizontalScroll =
                  canvasWidth > constraints.maxWidth + 1.0;
              final trackWidth = math.max(
                180.0,
                canvasWidth - labelWidth - colGap - rowPadH * 2,
              );

              final chart = SizedBox(
                width: canvasWidth,
                child: Column(
                  children: <Widget>[
                    // 顶部日期刻度尺
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: rowPadH),
                      child: _buildHeaderRuler(
                        labelWidth: labelWidth,
                        trackWidth: trackWidth,
                        ticks: ticks,
                      ),
                    ),
                    const SizedBox(height: 8),
                    // 甘特行主体 + 竖向网格与今日光标
                    Stack(
                      children: <Widget>[
                        Positioned.fill(
                          left: rowPadH + labelWidth + colGap,
                          right: rowPadH,
                          child: CustomPaint(
                            painter: _GanttGridPainter(
                              totalDays: widget.totalDays,
                              todayDay: widget.todayDay,
                              ticks: ticks,
                            ),
                          ),
                        ),
                        if (visibleItems.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 28),
                            child: Center(
                              child: Text(
                                '该月份当前维度暂无排期任务记录',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: _kTag4Sub,
                                ),
                              ),
                            ),
                          )
                        else
                          Column(
                            children: List<Widget>.generate(
                              renderedItems.length,
                              (index) => _buildGanttRow(
                                item: renderedItems[index],
                                index: index,
                                labelWidth: labelWidth,
                                trackWidth: trackWidth,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );

              final scrollableChart = ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: const <PointerDeviceKind>{
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.trackpad,
                    PointerDeviceKind.stylus,
                    PointerDeviceKind.unknown,
                  },
                ),
                child: Scrollbar(
                  controller: _horizontalController,
                  thumbVisibility: needsHorizontalScroll,
                  child: SingleChildScrollView(
                    controller: _horizontalController,
                    scrollDirection: Axis.horizontal,
                    physics: const ClampingScrollPhysics(),
                    padding: EdgeInsets.only(
                      bottom: needsHorizontalScroll ? 10 : 0,
                    ),
                    child: chart,
                  ),
                ),
              );

              if (!needsHorizontalScroll) return scrollableChart;
              return Listener(
                onPointerDown: (_) {
                  if (!_isDragging) setState(() => _isDragging = true);
                },
                onPointerUp: (_) {
                  if (_isDragging) setState(() => _isDragging = false);
                },
                onPointerCancel: (_) {
                  if (_isDragging) setState(() => _isDragging = false);
                },
                child: MouseRegion(
                  cursor: _isDragging
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab,
                  child: scrollableChart,
                ),
              );
            },
          ),
          if (remaining > 0)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() => _rowLimit += 15),
                child: Text(
                  '已展示 ${renderedItems.length} / ${visibleItems.length} 条 · 再加载 ${math.min(15, remaining)} 条',
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.touch_app_rounded,
                  size: 14,
                  color: _kTag4Sub.withValues(alpha: 0.7),
                ),
                const SizedBox(width: 6),
                const Flexible(
                  child: Text(
                    '按住甘特图可左右拖动时间轴 · 点击甘特条弹窗查看周期进度与关联奖惩详情',
                    style: TextStyle(fontSize: 11.5, color: _kTag4Sub),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryStat(String label, String value, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          '$label ',
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: _kTag4Sub,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: color,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _categoryPill(String category, int count) {
    final selected = _selectedCategory == category;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _selectedCategory = category;
          _rowLimit = 12;
          _cachedItems = null;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF6B4FD1) : const Color(0xFFF3EFFB),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '$category ($count)',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? Colors.white : const Color(0xFF5A5272),
          ),
        ),
      ),
    );
  }

  Widget _legendDot(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: _kTag4Sub,
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderRuler({
    required double labelWidth,
    required double trackWidth,
    required List<int> ticks,
  }) {
    final todayRatio = ((widget.todayDay - 0.5) / widget.totalDays).clamp(
      0.0,
      1.0,
    );
    return Row(
      children: <Widget>[
        SizedBox(
          width: labelWidth,
          child: const Text(
            '事项 / 阶段',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: _kTag4Sub,
            ),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: trackWidth,
          height: 24,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              for (final day in ticks)
                Positioned(
                  left:
                      (((day - 1) / math.max(1, widget.totalDays - 1)) *
                              (trackWidth - 28))
                          .clamp(0.0, trackWidth - 28),
                  top: 4,
                  child: Text(
                    '$day日',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: _kTag4Sub,
                      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              // 今日光标徽章
              Positioned(
                left: (todayRatio * trackWidth - 22).clamp(
                  0.0,
                  trackWidth - 44,
                ),
                top: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6B4FD1),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: const Color(0xFF6B4FD1).withValues(alpha: 0.28),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    widget.todayDay == widget.totalDays
                        ? '月末'
                        : '${widget.todayDay}日·今',
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGanttRow({
    required Tag4GanttItem item,
    required int index,
    required double labelWidth,
    required double trackWidth,
  }) {
    final isSelected = _selectedId == item.id;
    final isHovered = _hoveredId == item.id;
    final startFrac = ((item.startDay - 1) / widget.totalDays).clamp(0.0, 0.95);
    final endFrac = (item.endDay / widget.totalDays).clamp(
      startFrac + 0.06,
      1.0,
    );
    final barLeft = startFrac * trackWidth;
    final barFullWidth = math.max(28.0, (endFrac - startFrac) * trackWidth);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hoveredId = item.id),
      onExit: (_) => setState(() {
        if (_hoveredId == item.id) _hoveredId = null;
      }),
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _selectedId = item.id);
          _showGanttDetailDialog(item);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? item.color.withValues(alpha: 0.08)
                : (isHovered ? const Color(0xFFF6F4FB) : Colors.transparent),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: labelWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(
                            color: item.status.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.title,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: isSelected
                                  ? FontWeight.w800
                                  : FontWeight.w700,
                              color: _kTag4Ink,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Padding(
                      padding: const EdgeInsets.only(left: 12.5),
                      child: Row(
                        children: <Widget>[
                          if (item.category.isNotEmpty) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: item.color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                item.category,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: item.color,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Expanded(
                            child: Text(
                              item.ownerLabel,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: _kTag4Sub,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 30,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey<String>(
                      '${item.id}_${widget.totalDays}_${widget.todayDay}',
                    ),
                    tween: Tween<double>(begin: 0, end: 1),
                    duration: Duration(milliseconds: 420 + index * 85),
                    curve: Curves.easeOutCubic,
                    builder: (context, growT, _) {
                      final animatedWidth = math.max(
                        12.0,
                        barFullWidth * growT,
                      );
                      final milestone = item.milestone;
                      double? milestoneX;
                      if (milestone != null) {
                        final mFrac = ((milestone.day - 0.5) / widget.totalDays)
                            .clamp(0.0, 1.0);
                        milestoneX = (mFrac * trackWidth).clamp(
                          barLeft + 6,
                          barLeft + animatedWidth - 6,
                        );
                      }

                      return Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.centerLeft,
                        children: <Widget>[
                          // 轨道底槽
                          Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1EFF7),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          // 甘特胶囊条
                          Positioned(
                            left: barLeft,
                            child: Container(
                              width: animatedWidth,
                              height: 24,
                              decoration: BoxDecoration(
                                color: item.color.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: item.color.withValues(
                                    alpha: isSelected || isHovered
                                        ? 0.72
                                        : 0.34,
                                  ),
                                  width: isSelected ? 1.4 : 1,
                                ),
                                boxShadow: isSelected || isHovered
                                    ? <BoxShadow>[
                                        BoxShadow(
                                          color: item.color.withValues(
                                            alpha: 0.22,
                                          ),
                                          blurRadius: 10,
                                          offset: const Offset(0, 3),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(7),
                                child: Stack(
                                  children: <Widget>[
                                    // 内部进度实心条
                                    FractionallySizedBox(
                                      widthFactor: item.progress.clamp(
                                        0.0,
                                        1.0,
                                      ),
                                      heightFactor: 1,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: <Color>[
                                              item.color.withValues(
                                                alpha: 0.88,
                                              ),
                                              item.color.withValues(
                                                alpha: 0.68,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    // 进度百分比文字
                                    if (animatedWidth >= 54)
                                      Positioned.fill(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                          ),
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              '${(item.progress * 100).round()}%',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: item.progress > 0.35
                                                    ? Colors.white
                                                    : item.color,
                                                fontFeatures: const <FontFeature>[
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // 奖惩里程碑菱形节点
                          if (milestone != null &&
                              milestoneX != null &&
                              growT > 0.75)
                            Positioned(
                              left: milestoneX - 6,
                              child: Transform.rotate(
                                angle: math.pi / 4,
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: milestone.isReward
                                        ? const Color(0xFFFFD875)
                                        : const Color(0xFFFF6B5B),
                                    borderRadius: BorderRadius.circular(2.5),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 1.6,
                                    ),
                                    boxShadow: <BoxShadow>[
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.18,
                                        ),
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showGanttDetailDialog(Tag4GanttItem item) {
    final milestone = item.milestone;
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: item.status.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        item.status.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: item.status.color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: _kTag4Ink,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    if (item.ownerLabel.isNotEmpty)
                      _detailPill(
                        '负责：${item.ownerLabel}',
                        const Color(0xFF5A458F),
                        const Color(0xFFF3EFFB),
                      ),
                    if (item.department.isNotEmpty)
                      _detailPill(
                        item.department,
                        const Color(0xFF3B6E96),
                        const Color(0xFFEAF3FA),
                      ),
                    if (item.category.isNotEmpty)
                      _detailPill(
                        item.category,
                        const Color(0xFF2F8F7E),
                        const Color(0xFFE8F6F2),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8F7FC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: item.color.withValues(alpha: 0.24),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            '周期：${item.startDay}日 – ${item.endDay}日',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: _kTag4Ink,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '进度 ${(item.progress * 100).round()}%',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: item.status.color,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: item.progress.clamp(0.0, 1.0),
                          minHeight: 7,
                          backgroundColor: const Color(0xFFE8E4F3),
                          valueColor: AlwaysStoppedAnimation<Color>(item.color),
                        ),
                      ),
                      if (milestone != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: milestone.isReward
                                ? const Color(0xFF2F8F7E)
                                      .withValues(alpha: 0.14)
                                : const Color(0xFFC2453A)
                                      .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${milestone.day}日 · ${milestone.label} ${widget.masked ? '¥****' : milestone.amountText}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: milestone.isReward
                                  ? const Color(0xFF227062)
                                  : const Color(0xFFC2453A),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  item.detail.isEmpty ? '暂无详细说明' : item.detail,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: _kTag4Sub,
                  ),
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF5A458F),
                    ),
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                    child: const Text('关闭'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detailPill(String text, Color ink, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: ink,
        ),
      ),
    );
  }
}

class _GanttGridPainter extends CustomPainter {
  _GanttGridPainter({
    required this.totalDays,
    required this.todayDay,
    required this.ticks,
  });

  final int totalDays;
  final int todayDay;
  final List<int> ticks;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFFEAE7F3)
      ..strokeWidth = 1;

    for (final day in ticks) {
      final frac = (day - 1) / math.max(1, totalDays - 1);
      final x = frac * size.width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    // 今日虚线竖标
    final todayFrac = ((todayDay - 0.5) / totalDays).clamp(0.0, 1.0);
    final todayX = todayFrac * size.width;
    final todayPaint = Paint()
      ..color = const Color(0xFF6B4FD1).withValues(alpha: 0.55)
      ..strokeWidth = 1.4;

    const dashHeight = 4.0;
    const dashSpace = 3.5;
    var y = 0.0;
    while (y < size.height) {
      canvas.drawLine(
        Offset(todayX, y),
        Offset(todayX, math.min(y + dashHeight, size.height)),
        todayPaint,
      );
      y += dashHeight + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _GanttGridPainter oldDelegate) {
    return oldDelegate.todayDay != todayDay ||
        oldDelegate.totalDays != totalDays;
  }
}
