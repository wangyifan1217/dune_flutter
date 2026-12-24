import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart' show LongPressGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show CustomPainterSemantics, SemanticsBuilderCallback;
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter/services.dart' show HapticFeedback;

import 'tag4_dune_avatar.dart';
import 'tag4_dune_layout.dart';

/// 一粒沙怎么画。位置由 [DuneScene] 给，外观由它给。
class DuneSpeck {
  const DuneSpeck({
    required this.id,
    required this.color,
    this.ink = Colors.white,
    this.label = '',
    this.compactLabel,
    this.detail = '',
    this.tooltip = '',
    this.note = '',
    this.avatar,
    this.dimmed = false,
    this.hollow = false,
    this.alert = false,
  });

  final String id;
  final Color color;
  final Color ink;

  /// 有头像时画头像，沙粒够大再在下面写姓名；没设置头像或还没下载好时，
  /// 退回文字：够大写全名，不够大写第一个字。
  final String label;
  final String? compactLabel;
  final String detail;
  final String tooltip;

  /// 放大镜里的第二行：档位和小组。
  final String note;
  final DuneAvatar? avatar;

  /// 被筛选掉：变淡但不消失，保持沙丘整体形状。
  final bool dimmed;
  final bool hollow;
  final bool alert;
}

const Color kDuneNight = Color(0xFF1B1530);
const Color kDuneGold = Color(0xFFF3C677);
const Color _kGround = Color(0xFFC9A867);
const Color _kAlert = Color(0xFFFF6B5B);

/// 沙丘舞台：换排法、换视角、换员工时，沙粒从原来的位置飞到新位置重新堆。
///
/// 用一个画布画完全部沙粒，几百粒也只有一个动画控制器；停稳后不再耗电。
class Tag4DuneStage extends StatefulWidget {
  const Tag4DuneStage({
    super.key,
    required this.scene,
    required this.sceneKey,
    required this.specks,
    this.primaryIds = const {},
    this.secondaryIds = const {},
    this.activeLabels = const {},
    this.onTapSpeck,
    this.onTapLabel,
    this.onSwipe,
    this.onLens,
  });

  final DuneScene scene;

  /// 排法 + 周期 + 视角。只有宽度变化时它不变，沙粒直接就位，不播动画。
  final String sceneKey;
  final List<DuneSpeck> specks;

  /// 选中的人（白圈）和对比的人（金圈）。选中一个组时是整组的 id。
  final Set<String> primaryIds;
  final Set<String> secondaryIds;
  final Set<String> activeLabels;
  final ValueChanged<String>? onTapSpeck;
  final ValueChanged<String>? onTapLabel;

  /// 左右滑：1 是下一个，-1 是上一个。
  final ValueChanged<int>? onSwipe;

  /// 传了才能按住滑动找人：手指经过谁就放大谁，松手选中。
  /// 每次松手后回调一次。
  final VoidCallback? onLens;

  @override
  State<Tag4DuneStage> createState() => _Tag4DuneStageState();
}

class _Pose {
  const _Pose(this.x, this.y, this.size, this.opacity, this.color);

  final double x;
  final double y;
  final double size;
  final double opacity;
  final Color color;
}

class _Sprite {
  _Sprite({
    required this.speck,
    required this.from,
    required this.to,
    required this.delay,
    this.leaving = false,
  });

  final DuneSpeck speck;
  final _Pose from;
  final _Pose to;

  /// 0~1，相对整段动画的起步延迟：从左到右依次起飞。
  final double delay;
  final bool leaving;

  static const Curve _move = Cubic(0.25, 1.1, 0.4, 1);

  _Pose at(double t) {
    if (t >= 1) return to;
    final span = 1 - _Tag4DuneStageState.staggerShare;
    final local = ((t - delay) / span).clamp(0.0, 1.0);
    final m = _move.transform(local);
    // 透明度和颜色不回弹，避免超出范围。
    final f = Curves.easeOut.transform(local);
    double lerp(double a, double b, double k) => a + (b - a) * k;
    return _Pose(
      lerp(from.x, to.x, m),
      lerp(from.y, to.y, m),
      math.max(0, lerp(from.size, to.size, m)),
      lerp(from.opacity, to.opacity, f).clamp(0.0, 1.0),
      Color.lerp(from.color, to.color, f) ?? to.color,
    );
  }
}

class _Tag4DuneStageState extends State<Tag4DuneStage>
    with TickerProviderStateMixin {
  static const double staggerShare = 0.26;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 640),
  )..addStatusListener(_onStatus);
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  Set<String> _pulsing = const {};
  final ValueNotifier<String?> _hovered = ValueNotifier<String?>(null);

  /// 按住滑动时手指下面的人。
  final ValueNotifier<String?> _lens = ValueNotifier<String?>(null);
  final _DuneTextCache _texts = _DuneTextCache();
  Map<String, _Sprite> _sprites = {};
  bool _started = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_started) {
      _started = true;
      _retarget(animate: true);
    }
  }

  @override
  void didUpdateWidget(covariant Tag4DuneStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _pulseNew(oldWidget.primaryIds, widget.primaryIds);
    _pulseNew(oldWidget.secondaryIds, widget.secondaryIds);
    final sceneChanged = !identical(oldWidget.scene, widget.scene);
    if (!sceneChanged && identical(oldWidget.specks, widget.specks)) return;
    final onlyResized =
        sceneChanged &&
        oldWidget.sceneKey == widget.sceneKey &&
        oldWidget.scene.width != widget.scene.width;
    _retarget(animate: !onlyResized);
  }

  @override
  void dispose() {
    _controller.dispose();
    _pulse.dispose();
    _hovered.dispose();
    _lens.dispose();
    _texts.dispose();
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _sprites.removeWhere((_, sprite) => sprite.leaving);
  }

  void _retarget({required bool animate}) {
    DuneAvatarStore.instance.request([
      for (final speck in widget.specks)
        if (speck.avatar != null) speck.avatar!,
    ]);
    final t = _controller.value;
    final scene = widget.scene;
    final next = <String, _Sprite>{};
    for (final speck in widget.specks) {
      final slot = scene.slots[speck.id];
      if (slot == null) continue;
      final to = _Pose(
        slot.x,
        slot.y,
        slot.size,
        speck.dimmed ? 0.16 : 1,
        speck.color,
      );
      final old = _sprites[speck.id];
      // 新来的沙粒从地面下冒出来；已有的从当前位置（哪怕还在飞）接着飞。
      final from =
          old?.at(t) ??
          _Pose(slot.x, scene.height + 12, slot.size, 0, speck.color);
      final moves =
          (from.x - to.x).abs() > 0.5 ||
          (from.y - to.y).abs() > 0.5 ||
          (from.size - to.size).abs() > 0.5;
      next[speck.id] = _Sprite(
        speck: speck,
        from: from,
        to: to,
        delay: moves && scene.width > 0
            ? (slot.x / scene.width).clamp(0.0, 1.0) * staggerShare
            : 0,
      );
    }
    final leaving = <String, _Sprite>{};
    if (animate) {
      _sprites.forEach((id, sprite) {
        if (next.containsKey(id)) return;
        final now = sprite.at(t);
        if (now.opacity < 0.02) return;
        leaving[id] = _Sprite(
          speck: sprite.speck,
          from: now,
          to: _Pose(now.x, now.y + 52, now.size * 0.7, 0, now.color),
          delay: 0,
          leaving: true,
        );
      });
    }
    _sprites = {...leaving, ...next};
    if (_hovered.value != null && !next.containsKey(_hovered.value)) {
      _hovered.value = null;
    }
    if (animate && !_reduceMotion) {
      _controller.forward(from: 0);
    } else {
      _controller.value = 1;
      _sprites.removeWhere((_, sprite) => sprite.leaving);
    }
  }

  /// 新选中的那个人跳一下，换到谁一眼能看见。
  void _pulseNew(Set<String> before, Set<String> after) {
    if (_reduceMotion || after.length != 1 || setEquals(before, after)) return;
    _pulsing = after;
    _pulse.forward(from: 0);
  }

  void _moveLens(Offset point) {
    String? found;
    var best = double.infinity;
    for (final speck in widget.specks) {
      // 正在筛选时只在筛出来的人里找。
      final slot = speck.dimmed ? null : widget.scene.slots[speck.id];
      if (slot == null) continue;
      final dx = slot.centerX - point.dx;
      final dy = slot.centerY - point.dy;
      final distance = dx * dx + dy * dy;
      if (distance < best) {
        best = distance;
        found = speck.id;
      }
    }
    // 手指滑出去很远就当放弃，松手不选人。
    final next = best <= 72 * 72 ? found : null;
    if (next == _lens.value) return;
    _lens.value = next;
    if (next != null) HapticFeedback.selectionClick();
  }

  void _endLens({required bool pick}) {
    final id = _lens.value;
    _lens.value = null;
    if (!pick) return;
    if (id != null) widget.onTapSpeck?.call(id);
    widget.onLens?.call();
  }

  Map<Type, GestureRecognizerFactory> get _lensGestures => {
    if (widget.onLens != null)
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              // 比系统长按短一点；手指先动的话还是页面滚动或左右滑。
              duration: const Duration(milliseconds: 220),
            ),
            (recognizer) => recognizer
              ..onLongPressStart = ((details) =>
                  _moveLens(details.localPosition))
              ..onLongPressMoveUpdate = ((details) =>
                  _moveLens(details.localPosition))
              ..onLongPressEnd = ((_) => _endLens(pick: true))
              ..onLongPressCancel = (() => _endLens(pick: false)),
          ),
  };

  void _swipe(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0;
    if (speed.abs() < 240) return;
    widget.onSwipe!(speed < 0 ? 1 : -1);
  }

  /// 手指比沙粒大，取最近的一粒；离得太远就当没点中。
  String? _nearest(Offset point, {double reach = 24}) {
    String? found;
    var best = double.infinity;
    widget.scene.slots.forEach((id, slot) {
      final dx = slot.centerX - point.dx;
      final dy = slot.centerY - point.dy;
      final distance = dx * dx + dy * dy;
      if (distance < best) {
        best = distance;
        found = id;
      }
    });
    if (found == null) return null;
    final limit = math.max(reach, widget.scene.slots[found]!.size * 0.75);
    return best <= limit * limit ? found : null;
  }

  @override
  Widget build(BuildContext context) {
    final scene = widget.scene;
    final textStyle = DefaultTextStyle.of(context).style;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: scene.height),
      duration: _reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, height, child) => ClipRect(
        clipper: const _DuneStageClip(),
        child: SizedBox(width: scene.width, height: height, child: child),
      ),
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: scene.height,
        maxHeight: scene.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: _DuneBackdropPainter(scene)),
              ),
            ),
            Positioned.fill(
              child: MouseRegion(
                cursor: widget.onTapSpeck == null
                    ? MouseCursor.defer
                    : SystemMouseCursors.click,
                onHover: (event) =>
                    _hovered.value = _nearest(event.localPosition, reach: 10),
                onExit: (_) => _hovered.value = null,
                child: RawGestureDetector(
                  // 读屏直接用每个人自己的点按，不需要长按。
                  excludeFromSemantics: true,
                  gestures: _lensGestures,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragEnd: widget.onSwipe == null ? null : _swipe,
                    onTapUp: widget.onTapSpeck == null
                        ? null
                        : (details) {
                            final id = _nearest(details.localPosition);
                            if (id != null) widget.onTapSpeck!(id);
                          },
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _DuneGrainPainter(
                          state: this,
                          scene: scene,
                          textStyle: textStyle,
                          primary: widget.primaryIds,
                          secondary: widget.secondaryIds,
                          onTap: widget.onTapSpeck,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                child: Stack(
                  key: ValueKey<String>(widget.sceneKey),
                  children: [
                    for (final label in scene.labels) _label(label),
                    for (final tick in scene.ticks)
                      Positioned(
                        left: tick.x - 36,
                        top: tick.y,
                        width: 72,
                        child: IgnorePointer(
                          child: Text(
                            tick.text,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFFCFC4EE),
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // 放大卡片单独一层，盖在组名上面。
            if (widget.onLens != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _DuneGrainPainter(
                        state: this,
                        scene: scene,
                        textStyle: textStyle,
                        primary: const {},
                        secondary: const {},
                        onTap: null,
                        lensOnly: true,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _label(DuneLabel label) {
    final active = widget.activeLabels.contains(label.key);
    final onTap = widget.onTapLabel;
    return Positioned(
      left: label.x,
      top: label.y,
      width: label.width,
      child: Semantics(
        button: onTap != null,
        selected: active,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap == null ? null : () => onTap(label.key),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: active ? 0.18 : 0),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                Text(
                  label.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                Text(
                  label.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.3,
                    color: Color(0xFFCFC4EE),
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 只裁掉底部：画布变高的过程中不盖住下面的图例，左右的选中圈仍能露出来；
/// 上面留得多，最高一排的放大卡片可以盖到按钮上。
class _DuneStageClip extends CustomClipper<Rect> {
  const _DuneStageClip();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-24, -120, size.width + 24, size.height);

  @override
  bool shouldReclip(covariant _DuneStageClip oldClipper) => false;
}

/// 文字排版缓存：同一个字、同一种颜色只排一次，画的时候缩放。
class _DuneTextCache {
  static const double baseSize = 20;
  final Map<(String, int, int), TextPainter> _cache = {};

  TextPainter get(String text, Color color, TextStyle style, int weight) {
    final key = (text, color.toARGB32(), weight);
    final existing = _cache[key];
    if (existing != null) return existing;
    if (_cache.length > 2400) dispose();
    return _cache[key] = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
          fontSize: baseSize,
          height: 1.15,
          color: color,
          fontWeight: weight >= 600 ? FontWeight.w600 : FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void dispose() {
    for (final painter in _cache.values) {
      painter.dispose();
    }
    _cache.clear();
  }
}

/// 夜空、像素月亮和远处的沙丘，和「我的」标题旁的像素沙丘同一套画法。
class _DuneBackdropPainter extends CustomPainter {
  const _DuneBackdropPainter(this.scene);

  final DuneScene scene;

  static const _stars = <(double, double)>[
    (0.05, 24),
    (0.17, 58),
    (0.31, 14),
    (0.46, 36),
    (0.68, 12),
    (0.80, 50),
    (0.87, 92),
    (0.11, 112),
  ];

  /// 左边界、宽度（占画布宽的比例）、离地高度、层高、是否近景。
  static const _hills = <(double, double, double, double, bool)>[
    (0, 1, 0, 52, false),
    (0.05, 0.32, 52, 20, false),
    (0.12, 0.18, 72, 20, false),
    (0.60, 0.34, 52, 20, false),
    (0.67, 0.22, 72, 20, false),
    (0.73, 0.11, 92, 20, false),
    (0, 1, 0, 24, true),
    (0.22, 0.46, 24, 20, true),
    (0.33, 0.23, 44, 20, true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final paint = Paint()..isAntiAlias = false;
    paint.color = const Color(0xFF8D7FBE);
    for (final (x, y) in _stars) {
      canvas.drawRect(Rect.fromLTWH(x * size.width, y, 3, 3), paint);
    }
    paint.color = const Color(0xFFE8C98F);
    final moon = size.width - 44;
    for (final (dx, dy, w, h) in const <(double, double, double, double)>[
      (7.0, 0.0, 14.0, 7.0),
      (0.0, 7.0, 28.0, 7.0),
      (7.0, 14.0, 14.0, 7.0),
    ]) {
      canvas.drawRect(Rect.fromLTWH(moon + dx, 2 + dy, w, h), paint);
    }
    if (scene.grounds.isEmpty) return;
    final ground = scene.grounds.map((g) => g.y).reduce(math.max);
    for (final (x, w, lift, h, near) in _hills) {
      paint.color = near ? const Color(0xFF392B74) : const Color(0xFF2F2460);
      canvas.drawRect(
        Rect.fromLTWH(x * size.width, ground - lift - h, w * size.width, h),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DuneBackdropPainter oldDelegate) =>
      !identical(oldDelegate.scene, scene);
}

class _DuneGrainPainter extends CustomPainter {
  _DuneGrainPainter({
    required this.state,
    required this.scene,
    required this.textStyle,
    required this.primary,
    required this.secondary,
    required this.onTap,
    this.lensOnly = false,
  }) : super(
         repaint: Listenable.merge([
           if (lensOnly)
             state._lens
           else ...[
             state._controller,
             state._hovered,
             state._pulse,
             DuneAvatarStore.instance,
           ],
         ]),
       );

  final _Tag4DuneStageState state;
  final DuneScene scene;
  final TextStyle textStyle;
  final Set<String> primary;
  final Set<String> secondary;
  final ValueChanged<String>? onTap;

  /// 只画按住滑动时的放大卡片。
  final bool lensOnly;

  @override
  void paint(Canvas canvas, Size size) {
    final t = state._controller.value;
    if (lensOnly) {
      final looked = state._sprites[state._lens.value];
      if (looked != null) _lensCard(canvas, size, looked.speck, looked.at(t));
      return;
    }
    final groundPaint = Paint()
      ..isAntiAlias = false
      ..color = _kGround.withValues(alpha: (t * 2).clamp(0.0, 1.0));
    for (final ground in scene.grounds) {
      canvas.drawRect(
        Rect.fromLTWH(ground.x, ground.y, ground.width, 3),
        groundPaint,
      );
    }

    // 选中的最后画，圈不会被旁边的沙粒压住。
    final marked = <(String, _Sprite)>[];
    state._sprites.forEach((id, sprite) {
      if (!sprite.leaving && (primary.contains(id) || secondary.contains(id))) {
        marked.add((id, sprite));
      } else {
        _grain(canvas, sprite.speck, sprite.at(t));
      }
    });
    final bump = 0.24 * math.sin(math.pi * state._pulse.value);
    for (final (id, sprite) in marked) {
      var pose = sprite.at(t);
      if (bump > 0.001 && state._pulsing.contains(id)) {
        final grow = pose.size * bump;
        pose = _Pose(
          pose.x - grow / 2,
          pose.y - grow / 2,
          pose.size + grow,
          pose.opacity,
          pose.color,
        );
      }
      final second = secondary.contains(id);
      final solo = (second ? secondary : primary).length == 1;
      _ring(canvas, pose, second ? kDuneGold : Colors.white, solo ? 3 : 1.6);
      _grain(canvas, sprite.speck, pose);
    }

    final hovered = state._hovered.value;
    final sprite = hovered == null ? null : state._sprites[hovered];
    if (sprite != null && sprite.speck.tooltip.isNotEmpty) {
      _tooltip(canvas, size, sprite.speck.tooltip, sprite.at(t));
    }
  }

  /// 手指上方的放大卡片：头像、姓名、分数、档位和小组。
  void _lensCard(Canvas canvas, Size size, DuneSpeck speck, _Pose pose) {
    _ring(canvas, pose, kDuneGold, 2.5);
    _grain(
      canvas,
      speck,
      _Pose(pose.x, pose.y, pose.size, 1, pose.color),
      plain: true,
    );
    const width = 186.0;
    const height = 66.0;
    const face = 50.0;
    final left = (pose.x + pose.size / 2 - width / 2)
        .clamp(0.0, math.max(0.0, size.width - width))
        .toDouble();
    // 离手指远一点，不被挡住。
    final top = pose.y - height - 26;
    final card = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, width, height),
      const Radius.circular(15),
    );
    canvas
      ..drawRRect(card.inflate(1.5), Paint()..color = kDuneGold)
      ..drawRRect(card, Paint()..color = const Color(0xFF17112A));
    _grain(
      canvas,
      speck,
      _Pose(left + 8, top + 8, face, 1, speck.color),
      plain: true,
    );
    final textLeft = left + 8 + face + 10;
    final room = left + width - 10 - textLeft;
    void line(String text, Color color, int weight, double fontSize, double y) {
      final painter = state._texts.get(text, color, textStyle, weight);
      final shown = math.min(
        room,
        painter.width * fontSize / _DuneTextCache.baseSize,
      );
      _text(
        canvas,
        text,
        color,
        weight: weight,
        fontSize: fontSize,
        maxWidth: room,
        center: Offset(textLeft + shown / 2, y),
      );
    }

    line(
      speck.detail.isEmpty ? speck.label : '${speck.label}  ${speck.detail}',
      Colors.white,
      600,
      16,
      top + 23,
    );
    if (speck.note.isNotEmpty) {
      line(speck.note, const Color(0xFFD9D0F2), 500, 12, top + 45);
    }
  }

  RRect _shape(_Pose pose, [double grow = 0]) => RRect.fromRectAndRadius(
    Rect.fromLTWH(pose.x, pose.y, pose.size, pose.size).inflate(grow),
    Radius.circular(pose.size * 0.18 + grow),
  );

  void _ring(Canvas canvas, _Pose pose, Color color, double width) {
    final paint = Paint()..color = color.withValues(alpha: pose.opacity);
    canvas.drawRRect(_shape(pose, 1.5 + width), paint);
    paint.color = kDuneNight.withValues(alpha: pose.opacity);
    canvas.drawRRect(_shape(pose, 1.5), paint);
  }

  /// [plain]：放大卡片里用，只画头像，不写名字和红点。
  void _grain(
    Canvas canvas,
    DuneSpeck speck,
    _Pose pose, {
    bool plain = false,
  }) {
    if (pose.opacity <= 0.01 || pose.size <= 0.5) return;
    final shape = _shape(pose);
    canvas.drawRRect(
      shape,
      Paint()
        ..color = pose.color.withValues(alpha: pose.color.a * pose.opacity),
    );
    if (speck.hollow) {
      canvas.drawRRect(
        shape.deflate(0.6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0xFF8D7FBE).withValues(alpha: pose.opacity),
      );
    }
    final avatar = speck.avatar;
    final image = avatar == null
        ? null
        : DuneAvatarStore.instance.imageOf(avatar);
    if (image != null) {
      _avatar(canvas, speck, pose, image, plain: plain);
    } else if (speck.label.isNotEmpty && pose.size >= 14) {
      // 透明度按 1/8 取整，淡入淡出时不会撑爆文字缓存。
      final alpha = (pose.opacity * 8).round() / 8;
      final ink = speck.ink.withValues(alpha: alpha);
      final full = !plain && pose.size >= 40;
      final name = full
          ? speck.label
          : (speck.compactLabel ?? speck.label.characters.first);
      final showDetail = full && speck.detail.isNotEmpty;
      final centerX = pose.x + pose.size / 2;
      final centerY = pose.y + pose.size / 2;
      _text(
        canvas,
        name,
        ink,
        weight: 600,
        fontSize: full
            ? math.min(15, pose.size * 0.27)
            : pose.size * (name.length > 2 ? 0.37 : 0.5),
        maxWidth: pose.size * 0.92,
        center: Offset(
          centerX,
          showDetail ? centerY - pose.size * 0.14 : centerY,
        ),
      );
      if (showDetail) {
        _text(
          canvas,
          speck.detail,
          ink,
          weight: 500,
          fontSize: math.min(13, pose.size * 0.24),
          maxWidth: pose.size * 0.92,
          center: Offset(centerX, centerY + pose.size * 0.2),
        );
      }
    }
    if (speck.alert && !speck.dimmed && !plain) {
      final dot = (pose.size * 0.2).clamp(4.0, 8.0);
      final rect = Rect.fromLTWH(
        pose.x + pose.size - dot * 0.6,
        pose.y - dot * 0.4,
        dot,
        dot,
      );
      final paint = Paint()
        ..isAntiAlias = false
        ..color = kDuneNight.withValues(alpha: pose.opacity);
      canvas.drawRect(rect.inflate(1.5), paint);
      paint.color = _kAlert.withValues(alpha: pose.opacity);
      canvas.drawRect(rect, paint);
    }
  }

  /// 头像贴在沙粒中间，四周露出的底色就是档位颜色。
  /// 沙粒够大时头像只裁掉底边、宽度不变，下面写姓名和分数。
  void _avatar(
    Canvas canvas,
    DuneSpeck speck,
    _Pose pose,
    ui.Image image, {
    required bool plain,
  }) {
    final frame = (pose.size * 0.08).clamp(1.5, 3.5);
    final named = !plain && pose.size >= 40 && speck.label.isNotEmpty;
    final caption = named ? pose.size * 0.25 : 0.0;
    final side = pose.size - frame * 2;
    final visible = (side - caption) / side;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height * visible),
      Rect.fromLTWH(pose.x + frame, pose.y + frame, side, side * visible),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Colors.white.withValues(alpha: pose.opacity),
    );
    if (!named) return;
    final alpha = (pose.opacity * 8).round() / 8;
    final text = pose.size >= 54 && speck.detail.isNotEmpty
        ? '${speck.label} ${speck.detail}'
        : speck.label;
    _text(
      canvas,
      text,
      speck.ink.withValues(alpha: alpha),
      weight: 600,
      fontSize: math.min(12, pose.size * 0.22),
      maxWidth: pose.size * 0.92,
      center: Offset(
        pose.x + pose.size / 2,
        pose.y + pose.size - (caption + frame) / 2,
      ),
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Color color, {
    required int weight,
    required double fontSize,
    required double maxWidth,
    required Offset center,
  }) {
    final painter = state._texts.get(text, color, textStyle, weight);
    if (painter.width <= 0) return;
    final scale = math.min(
      fontSize / _DuneTextCache.baseSize,
      maxWidth / painter.width,
    );
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(scale);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  }

  void _tooltip(Canvas canvas, Size size, String text, _Pose pose) {
    const fontSize = 12.0;
    final painter = state._texts.get(text, Colors.white, textStyle, 500);
    const scale = fontSize / _DuneTextCache.baseSize;
    final width = painter.width * scale + 18;
    final height = painter.height * scale + 10;
    final left = (pose.x + pose.size / 2 - width / 2)
        .clamp(0.0, math.max(0.0, size.width - width))
        .toDouble();
    final above = pose.y - height - 7;
    final top = above >= 0 ? above : pose.y + pose.size + 7;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, width, height),
        const Radius.circular(8),
      ),
      Paint()..color = const Color(0xF20F0B1E),
    );
    _text(
      canvas,
      text,
      Colors.white,
      weight: 500,
      fontSize: fontSize,
      maxWidth: width,
      center: Offset(left + width / 2, top + height / 2),
    );
  }

  /// 画布里的沙粒对读屏也要可读、可点。
  @override
  SemanticsBuilderCallback? get semanticsBuilder => lensOnly
      ? null
      : (size) => [
          for (final sprite in state._sprites.values)
            if (!sprite.leaving && sprite.speck.tooltip.isNotEmpty)
              CustomPainterSemantics(
                rect: Rect.fromLTWH(
                  sprite.to.x,
                  sprite.to.y,
                  sprite.to.size,
                  sprite.to.size,
                ),
                properties: SemanticsProperties(
                  label: sprite.speck.tooltip,
                  textDirection: TextDirection.ltr,
                  button: onTap != null,
                  selected:
                      primary.contains(sprite.speck.id) ||
                      secondary.contains(sprite.speck.id),
                  onTap: onTap == null ? null : () => onTap!(sprite.speck.id),
                ),
              ),
        ];

  @override
  bool shouldRepaint(covariant _DuneGrainPainter oldDelegate) => true;

  @override
  bool shouldRebuildSemantics(covariant _DuneGrainPainter oldDelegate) =>
      !lensOnly;
}
