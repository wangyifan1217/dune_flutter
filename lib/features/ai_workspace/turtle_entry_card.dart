import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';

const String kTurtleLogoOuterAsset = 'assets/turtle/turtle_outer.png';
const String kTurtleLogoInnerAsset = 'assets/turtle/turtle_inner.png';
const String kTurtleLogoHatchAsset = 'assets/turtle/turtle_hatch.gif';
const String kTurtleLogoHeroTag = 'turtle_workspace_logo_hero';

enum TurtleLogoVariant { outer, inner, hatch }

/// Turtle 品牌图标（外层破壳龟 / 入场孵化动效 / 内层小龟）。
class TurtleLogoMark extends StatelessWidget {
  const TurtleLogoMark({
    super.key,
    this.width = 36,
    this.height = 36,
    this.color,
    this.heroTag,
    this.variant = TurtleLogoVariant.outer,
    this.rawOriginal = false,
    this.onFirstFrame,
  });

  final double width;
  final double height;
  final Color? color;
  final Object? heroTag;
  final TurtleLogoVariant variant;
  /// 浅色白底容器上直接展示原图黑线稿，不做颜色矩阵滤镜，保证最锐利清晰。
  final bool rawOriginal;
  /// 首帧解码完成回调（用于 GIF 动图开始播放后再计时）。
  final VoidCallback? onFirstFrame;

  String get _assetPath {
    switch (variant) {
      case TurtleLogoVariant.outer:
        return kTurtleLogoOuterAsset;
      case TurtleLogoVariant.inner:
        return kTurtleLogoInnerAsset;
      case TurtleLogoVariant.hatch:
        return kTurtleLogoHatchAsset;
    }
  }

  /// 将白底黑线稿转换为透明底单色线稿，适配深色或渐变背景。
  static ColorFilter _lineArtFilter(Color target) {
    final r = (target.r * 255.0).roundToDouble();
    final g = (target.g * 255.0).roundToDouble();
    final b = (target.b * 255.0).roundToDouble();
    return ColorFilter.matrix(<double>[
      0, 0, 0, 0, r,
      0, 0, 0, 0, g,
      0, 0, 0, 0, b,
      -0.2126, -0.7152, -0.0722, 0, 255,
    ]);
  }

  Widget _buildImage(double w, double h, Color resolvedColor) {
    final img = Image.asset(
      _assetPath,
      width: w,
      height: h,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      gaplessPlayback: true,
      frameBuilder: onFirstFrame == null
          ? null
          : (context, child, frame, wasSynchronouslyLoaded) {
              if (frame != null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  onFirstFrame?.call();
                });
              }
              return child;
            },
    );
    if (rawOriginal) return img;
    return ColorFiltered(
      colorFilter: _lineArtFilter(resolvedColor),
      child: img,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedColor =
        color ?? (isDark ? Colors.white : const Color(0xFF111113));
    final mark = _buildImage(width, height, resolvedColor);
    if (heroTag == null) return mark;
    return Hero(
      tag: heroTag!,
      flightShuttleBuilder:
          (
            flightContext,
            animation,
            flightDirection,
            fromHeroContext,
            toHeroContext,
          ) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            );
            return AnimatedBuilder(
              animation: curved,
              builder: (context, _) {
                final t = curved.value;
                final isPush = flightDirection == HeroFlightDirection.push;
                final targetW = variant == TurtleLogoVariant.hatch ? 176.0 : 108.0;
                final targetH = variant == TurtleLogoVariant.hatch ? 100.0 : 108.0;
                final w = isPush
                    ? width + (targetW - width) * t
                    : targetW - (targetW - width) * t;
                final h = isPush
                    ? height + (targetH - height) * t
                    : targetH - (targetH - height) * t;
                final isFlightDark =
                    Theme.of(flightContext).brightness == Brightness.dark;
                final c = isFlightDark
                    ? Colors.white
                    : const Color(0xFF1D1D1F);
                return Center(
                  child: _buildImage(w, h, c),
                );
              },
            );
          },
      child: mark,
    );
  }
}

/// 「我的」页面 Turtle AI 工作区入口卡片（方案 A：淡紫轻渐变白卡）。
class TurtleEntryCard extends StatefulWidget {
  const TurtleEntryCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<TurtleEntryCard> createState() => _TurtleEntryCardState();
}

class _TurtleEntryCardState extends State<TurtleEntryCard> {
  bool _hovered = false;
  bool _pressed = false;

  void _handleTap() {
    HapticFeedback.lightImpact();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final bgStart = isDark ? const Color(0xFF1F1E2C) : Colors.white;
    final bgEnd = isDark ? const Color(0xFF28223D) : const Color(0xFFF6F2FF);
    final borderColor = _hovered
        ? (isDark
              ? DunesColors.brandPurple.withValues(alpha: 0.55)
              : DunesColors.brandPurple.withValues(alpha: 0.42))
        : (isDark
              ? Colors.white.withValues(alpha: 0.10)
              : const Color(0xFFE5DEF4));
    final badgeBgStart = isDark
        ? DunesColors.brandPurple.withValues(alpha: 0.24)
        : const Color(0xFFF4EEFF);
    final badgeBgEnd = isDark
        ? DunesColors.brandPurpleDeep.withValues(alpha: 0.16)
        : const Color(0xFFEAE0FF);
    final logoColor = isDark ? Colors.white : const Color(0xFF1D1D1F);
    final titleColor = isDark ? Colors.white : const Color(0xFF1D1D1F);
    final subtitleColor = isDark
        ? Colors.white.withValues(alpha: 0.62)
        : const Color(0xFF6E6E73);
    final pillBg = isDark
        ? DunesColors.brandPurple.withValues(alpha: 0.24)
        : DunesColors.brandPurpleSoft;
    final pillFg = isDark ? const Color(0xFFD6C8FF) : DunesColors.brandPurple;
    final arrowBg = _hovered
        ? (isDark
              ? DunesColors.brandPurple.withValues(alpha: 0.34)
              : DunesColors.brandPurple.withValues(alpha: 0.15))
        : (isDark
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFF3EEFA));

    final scale = reduceMotion
        ? 1.0
        : _pressed
        ? 0.986
        : 1.0;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: _handleTap,
        child: AnimatedScale(
          scale: scale,
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [bgStart, bgEnd],
              ),
              border: Border.all(color: borderColor, width: _hovered ? 1.1 : 0.9),
              boxShadow: [
                BoxShadow(
                  color: _hovered
                      ? DunesColors.brandPurple.withValues(
                          alpha: isDark ? 0.18 : 0.11,
                        )
                      : Color(isDark ? 0x22000000 : 0x08000000),
                  blurRadius: _hovered ? 22 : 18,
                  offset: Offset(0, _hovered ? 6 : 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Stack(
                children: [
                  // 右上角极淡品牌紫柔光装饰
                  Positioned(
                    right: -28,
                    top: -34,
                    child: IgnorePointer(
                      child: Container(
                        width: 132,
                        height: 132,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              DunesColors.brandPurple.withValues(
                                alpha: isDark ? 0.18 : 0.10,
                              ),
                              DunesColors.brandPurple.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        // 左侧徽章容器，浅色下用纯白底直接渲染原图，保证线稿最锐利
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: isDark ? null : Colors.white,
                            gradient: isDark
                                ? LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [badgeBgStart, badgeBgEnd],
                                  )
                                : null,
                            border: Border.all(
                              color: DunesColors.brandPurple.withValues(
                                alpha: isDark ? 0.28 : 0.16,
                              ),
                              width: 0.8,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          alignment: Alignment.center,
                          child: TurtleLogoMark(
                            width: 44,
                            height: 44,
                            color: logoColor,
                            heroTag: kTurtleLogoHeroTag,
                            rawOriginal: !isDark,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'Turtle',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.2,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: pillBg,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      'AI',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.4,
                                        color: pillFg,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0x33F59E0B)
                                          : const Color(0xFFFFF4E5),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: isDark
                                            ? const Color(0x55F59E0B)
                                            : const Color(0xFFFCD9A0),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      'Beta',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.3,
                                        color: isDark
                                            ? const Color(0xFFFCD34D)
                                            : const Color(0xFFB45309),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'AI 工作区 · 多模型对话与协作',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: subtitleColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        AnimatedContainer(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: arrowBg,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: AnimatedSlide(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            offset: (!reduceMotion && _hovered)
                                ? const Offset(0.10, 0)
                                : Offset.zero,
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: pillFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
