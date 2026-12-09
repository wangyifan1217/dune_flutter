import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/dunes_theme.dart';
import '../../auth/auth_session.dart';
import 'tag4_models.dart';
import 'tag4_privacy_lock.dart';
import 'tag4_service.dart';

/// 「我的」板块中的「标签四」高级入口卡片：
/// 深紫微光质感 + 悬停/按压缩放微动效 + 工资/绩效/奖惩实时摘要 + 一键隐私脱敏。
class Tag4EntryCard extends StatefulWidget {
  const Tag4EntryCard({
    super.key,
    required this.userName,
    required this.onTap,
    this.session,
  });

  final String userName;
  final VoidCallback onTap;
  final AuthSession? session;

  @override
  State<Tag4EntryCard> createState() => _Tag4EntryCardState();
}

class _Tag4EntryCardState extends State<Tag4EntryCard>
    with WidgetsBindingObserver {
  bool _hovered = false;
  bool _pressed = false;
  bool _masked = true;
  Tag4EntrySummary? _summary;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLiveSummary();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      final session = widget.session;
      if (session != null) {
        Tag4PrivacyLockStore.lock(session.userId);
      }
      if (mounted && !_masked) {
        setState(() => _masked = true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _toggleMask() async {
    HapticFeedback.selectionClick();
    if (!_masked) {
      setState(() => _masked = true);
      return;
    }
    final session = widget.session;
    if (session == null) {
      setState(() => _masked = false);
      return;
    }
    final unlocked = await verifyOrSetupTag4PrivacyLock(
      context,
      session: session,
    );
    if (!mounted || !unlocked) return;
    setState(() => _masked = false);
    unawaited(_loadLiveSummary());
  }

  Future<void> _loadLiveSummary() async {
    final session = widget.session;
    if (session == null) return;
    setState(() => _loading = true);
    try {
      final summary = await Tag4Service(session).loadEntrySummary();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final netText = _masked
        ? '¥****'
        : (summary == null
              ? (_loading ? '同步中...' : '待同步')
              : (summary.hasPayrollData
                    ? formatTag4Currency(summary.netSalary, masked: false)
                    : '待同步'));
    final gradeText = summary == null
        ? (_loading ? '同步中...' : '待评')
        : '${summary.grade} (${summary.coefficient.toStringAsFixed(2)}x)';
    final rpText = _masked
        ? '¥****'
        : (summary == null
              ? (_loading ? '同步中...' : '待同步')
              : summary.hasRewardSource
              ? formatTag4Currency(
                  summary.rewardPenaltyNet,
                  masked: false,
                  showSign: true,
                )
              : '待同步');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scale = _pressed ? 0.985 : (_hovered ? 1.006 : 1.0);
    final borderColor = _hovered
        ? const Color(0xFFC5AEFF).withValues(alpha: 0.55)
        : const Color(0xFFB69BFF).withValues(alpha: isDark ? 0.30 : 0.24);

    final scope = widget.session?.effectiveTag4Scope ?? 'self';
    final badgeText = switch (scope) {
      'all' => '三视角 · 工资奖惩',
      'team' => '双视角 · 工资奖惩',
      _ => '工资 · 绩效奖惩',
    };
    final subtitleText = switch (scope) {
      'all' => '员工本人 · 主管团队 · 公司视角',
      'team' => '员工本人 · 主管团队',
      _ => '本月实发 · 绩效等级 · 奖惩明细',
    };

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color(0xFF1D1732),
                  Color(0xFF2B2052),
                  Color(0xFF3E2D73),
                ],
                stops: <double>[0.0, 0.54, 1.0],
              ),
              border: Border.all(color: borderColor, width: 1.0),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: DunesColors.brandPurple.withValues(
                    alpha: _hovered ? 0.30 : 0.18,
                  ),
                  blurRadius: _hovered ? 28 : 20,
                  spreadRadius: -6,
                  offset: const Offset(0, 12),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                // 右上角柔光装饰
                Positioned(
                  top: -46,
                  right: -28,
                  child: IgnorePointer(
                    child: Container(
                      width: 170,
                      height: 170,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: <Color>[
                            const Color(0xFFB69BFF).withValues(alpha: 0.28),
                            const Color(0xFFB69BFF).withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // 左下角暖金微光
                Positioned(
                  bottom: -54,
                  left: -24,
                  child: IgnorePointer(
                    child: Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: <Color>[
                            const Color(0xFFF3C677).withValues(alpha: 0.16),
                            const Color(0xFFF3C677).withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: <Color>[
                                  Color(0xFF9B7BFF),
                                  Color(0xFF6B4EC9),
                                ],
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: const Color(0xFF9B7BFF)
                                      .withValues(alpha: 0.35),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.workspace_premium_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text(
                                      '标签四',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                        letterSpacing: 0.2,
                                        height: 1.2,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF3C677)
                                            .withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(99),
                                        border: Border.all(
                                          color: const Color(0xFFF3C677)
                                              .withValues(alpha: 0.36),
                                          width: 0.7,
                                        ),
                                      ),
                                      child: Text(
                                        badgeText,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFFF6D596),
                                          height: 1.1,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  subtitleText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.white.withValues(alpha: 0.68),
                                    height: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Tooltip(
                            message: _masked ? '验证显示金额' : '隐藏金额',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => unawaited(_toggleMask()),
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  _masked
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  size: 16,
                                  color: Colors.white.withValues(alpha: 0.78),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          AnimatedSlide(
                            offset: _hovered
                                ? const Offset(0.14, 0)
                                : Offset.zero,
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          _MiniMetricPill(
                            label: '本月实发',
                            value: netText,
                            valueColor: Colors.white,
                          ),
                          _MiniMetricPill(
                            label: '绩效等级',
                            value: gradeText,
                            valueColor: const Color(0xFFD6C4FF),
                          ),
                          _MiniMetricPill(
                            label: '奖惩净额',
                            value: rpText,
                            valueColor: const Color(0xFF7CE8AE),
                          ),
                        ],
                      ),
                    ],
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

class _MiniMetricPill extends StatelessWidget {
  const _MiniMetricPill({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.10),
          width: 0.7,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: Colors.white.withValues(alpha: 0.62),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: valueColor,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
