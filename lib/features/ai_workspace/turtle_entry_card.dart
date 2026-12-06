import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/theme/dunes_theme.dart';

const String kTurtleLogoAsset = 'assets/turtle/turtle.svg';
const String kTurtleLogoHeroTag = 'turtle_workspace_logo_hero';

/// 可复用的 Turtle 品牌图标（保持原始宽幅比例，避免正方形裁切压扁）。
class TurtleLogoMark extends StatelessWidget {
  const TurtleLogoMark({
    super.key,
    this.width = 38,
    this.height = 22,
    this.color,
    this.heroTag,
  });

  final double width;
  final double height;
  final Color? color;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedColor =
        color ?? (isDark ? Colors.white : const Color(0xFF1D1D1F));
    final svg = SvgPicture.asset(
      kTurtleLogoAsset,
      width: width,
      height: height,
      fit: BoxFit.contain,
      colorFilter: ColorFilter.mode(resolvedColor, BlendMode.srcIn),
    );
    if (heroTag == null) return svg;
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
                final w = isPush
                    ? width + (108 - width) * t
                    : 108 - (108 - width) * t;
                final h = isPush
                    ? height + (60 - height) * t
                    : 60 - (60 - height) * t;
                final isFlightDark =
                    Theme.of(flightContext).brightness == Brightness.dark;
                final c = isFlightDark
                    ? Colors.white
                    : const Color(0xFF1D1D1F);
                return Center(
                  child: SvgPicture.asset(
                    kTurtleLogoAsset,
                    width: w,
                    height: h,
                    fit: BoxFit.contain,
                    colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
                  ),
                );
              },
            );
          },
      child: svg,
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
                        // 左侧宽幅徽章容器，让带尾巴的 Turtle Logo 舒展呈现
                        Container(
                          width: 56,
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [badgeBgStart, badgeBgEnd],
                            ),
                            border: Border.all(
                              color: DunesColors.brandPurple.withValues(
                                alpha: isDark ? 0.28 : 0.16,
                              ),
                              width: 0.8,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: TurtleLogoMark(
                            width: 40,
                            height: 22,
                            color: logoColor,
                            heroTag: kTurtleLogoHeroTag,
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
