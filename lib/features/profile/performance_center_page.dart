import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../chat/im_ui_kit.dart';
import '../hr_performance/native_hr_performance_page.dart';
import 'native_work_profile_perf_page.dart';

const performanceCenterScreenId = 'B2PERF_CENTER';

/// 绩效中心：将「业务绩效」（月度经营 KPI）与「绩效考核」（非业务侧周期考核）统一在一个入口下，
/// 顶部使用轻量分段 Tab 切换，并记住用户上次打开的页签，按需懒加载两个子页面。
class PerformanceCenterPage extends StatefulWidget {
  const PerformanceCenterPage({
    super.key,
    required this.session,
    required this.onBack,
    this.initialTab = 0,
    this.showBusinessTab = true,
    this.showHrTab = true,
  });

  final AuthSession session;
  final VoidCallback onBack;

  /// 0 = 业务绩效，1 = 绩效考核。
  final int initialTab;
  final bool showBusinessTab;
  final bool showHrTab;

  @override
  State<PerformanceCenterPage> createState() => _PerformanceCenterPageState();
}

class _PerformanceCenterPageState extends State<PerformanceCenterPage> {
  late int _tabIndex;
  late final Set<int> _mountedTabs;

  bool get _hasBothTabs => widget.showBusinessTab && widget.showHrTab;
  String get _prefKey => 'perf_center_tab_${widget.session.userId}';

  @override
  void initState() {
    super.initState();
    if (!widget.showBusinessTab && widget.showHrTab) {
      _tabIndex = 1;
    } else if (widget.showBusinessTab && !widget.showHrTab) {
      _tabIndex = 0;
    } else {
      _tabIndex = widget.initialTab == 1 ? 1 : 0;
    }
    _mountedTabs = {_tabIndex};
    if (_hasBothTabs) {
      unawaited(_restoreLastTab());
    }
  }

  Future<void> _restoreLastTab() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_prefKey);
      if (!mounted || saved == null || (saved != 0 && saved != 1)) return;
      if (saved != _tabIndex) {
        setState(() {
          _tabIndex = saved;
          _mountedTabs.add(saved);
        });
      }
    } catch (_) {}
  }

  void _selectTab(int next) {
    if (next == _tabIndex) return;
    setState(() {
      _tabIndex = next;
      _mountedTabs.add(next);
    });
    unawaited(_persistTab(next));
  }

  Future<void> _persistTab(int index) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefKey, index);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final bg = DunesColors.resolve(
      context,
      const Color(0xFFF8F5FC),
      role: DunesColorRole.surface,
    );
    final headerBg = DunesColors.resolveNullable(
      context,
      const Color(0xFFFCFAFF),
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      const Color(0xFFE7DFF0),
      role: DunesColorRole.border,
    );
    final ink = DunesColors.resolve(context, const Color(0xFF312249));
    final backColor = DunesColors.resolve(context, const Color(0xFF4A3866));

    return ColoredBox(
      color: bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: headerBg,
                border: Border(bottom: BorderSide(color: border, width: 0.9)),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回',
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                    color: backColor,
                  ),
                  Text(
                    '绩效中心',
                    style: DunesTypography.sans(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: ink,
                      context: context,
                    ),
                  ),
                  const Spacer(),
                  if (_hasBothTabs)
                    _PerfSegmentedSwitch(
                      index: _tabIndex,
                      onChanged: _selectTab,
                    ),
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  if (_mountedTabs.contains(0) && widget.showBusinessTab)
                    NativeWorkProfilePerfPage(
                      session: widget.session,
                      onBack: widget.onBack,
                      embedded: true,
                    )
                  else
                    const SizedBox.shrink(),
                  if (_mountedTabs.contains(1) && widget.showHrTab)
                    NativeHrPerformancePage(session: widget.session)
                  else
                    const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PerfSegmentedSwitch extends StatelessWidget {
  const _PerfSegmentedSwitch({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = ImVisualTokens.accent(context);
    final trackBg = DunesColors.resolve(
      context,
      const Color(0xFFEEE8F7),
      role: DunesColorRole.surface,
    );
    final pillBg = ImVisualTokens.cardSurface(context);
    final muted = DunesColors.resolve(context, const Color(0xFF6B5B82));

    Widget tab(int i, String label, IconData icon) {
      final active = index == i;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: active ? pillBg : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.14),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const [],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: active ? accent : muted,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: DunesTypography.sans(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? accent : muted,
                  context: context,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tab(0, '业务绩效', Icons.insights_outlined),
          tab(1, '绩效考核', Icons.fact_check_outlined),
        ],
      ),
    );
  }
}
