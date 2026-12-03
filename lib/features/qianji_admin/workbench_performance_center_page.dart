import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../chat/im_ui_kit.dart';
import '../hr_performance/hr_performance_library_page.dart';
import '../hr_performance/native_hr_performance_page.dart';
import '../kpi/native_workbench_kpi_page.dart';
import '../tasks/native_task_home_pane.dart';

class _WbPerfTab {
  const _WbPerfTab({
    required this.id,
    required this.label,
    required this.icon,
    this.badgeCount = 0,
  });

  final String id;
  final String label;
  final IconData icon;
  final int badgeCount;
}

/// 工作台「绩效中心」整页多 Tab 容器：
/// 按当前账号权限动态聚合「月度绩效考评」「绩效考核」「指标库」「考核模板」，
/// 仅 1 项权限时直达对应视图；多项权限时展示顶部轻量分段 Tab 并记住上次页签。
class WorkbenchPerformanceCenterPage extends StatefulWidget {
  const WorkbenchPerformanceCenterPage({
    super.key,
    required this.session,
    required this.showKpi,
    required this.showHr,
    required this.showHrConfig,
    this.hrPendingCount = 0,
    this.onChromeChanged,
    this.onCloseConfig,
  });

  final AuthSession session;
  final bool showKpi;
  final bool showHr;
  final bool showHrConfig;
  final int hrPendingCount;
  final ValueChanged<TaskShellChrome>? onChromeChanged;
  final VoidCallback? onCloseConfig;

  @override
  State<WorkbenchPerformanceCenterPage> createState() =>
      _WorkbenchPerformanceCenterPageState();
}

class _WorkbenchPerformanceCenterPageState
    extends State<WorkbenchPerformanceCenterPage> {
  late List<_WbPerfTab> _tabs;
  String _activeId = '';
  final Set<String> _mountedIds = <String>{};

  String get _prefKey => 'wb_perf_center_tab_${widget.session.userId}';

  @override
  void initState() {
    super.initState();
    _tabs = _buildTabs();
    if (_tabs.isNotEmpty) {
      _activeId = _tabs.first.id;
      _mountedIds.add(_activeId);
    }
    if (_tabs.length > 1) {
      unawaited(_restoreLastTab());
    }
  }

  @override
  void didUpdateWidget(covariant WorkbenchPerformanceCenterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showKpi != widget.showKpi ||
        oldWidget.showHr != widget.showHr ||
        oldWidget.showHrConfig != widget.showHrConfig ||
        oldWidget.hrPendingCount != widget.hrPendingCount) {
      _tabs = _buildTabs();
      if (_tabs.isNotEmpty && !_tabs.any((t) => t.id == _activeId)) {
        _activeId = _tabs.first.id;
        _mountedIds.add(_activeId);
      }
    }
  }

  List<_WbPerfTab> _buildTabs() {
    return [
      if (widget.showKpi)
        const _WbPerfTab(
          id: 'kpi',
          label: '业务绩效',
          icon: Icons.insights_outlined,
        ),
      if (widget.showHr)
        _WbPerfTab(
          id: 'hr',
          label: '绩效考核',
          icon: Icons.fact_check_outlined,
          badgeCount: widget.hrPendingCount,
        ),
      if (widget.showHrConfig) ...[
        const _WbPerfTab(
          id: 'library',
          label: '指标库',
          icon: Icons.tune_outlined,
        ),
        const _WbPerfTab(
          id: 'templates',
          label: '考核模板',
          icon: Icons.assignment_outlined,
        ),
      ],
    ];
  }

  Future<void> _restoreLastTab() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      if (!mounted || saved == null || saved == _activeId) return;
      if (_tabs.any((t) => t.id == saved)) {
        setState(() {
          _activeId = saved;
          _mountedIds.add(saved);
        });
      }
    } catch (_) {}
  }

  void _selectTab(String id) {
    if (id == _activeId) return;
    if (_activeId == 'kpi') {
      widget.onChromeChanged?.call(const TaskShellChrome());
    }
    setState(() {
      _activeId = id;
      _mountedIds.add(id);
    });
    unawaited(_persistTab(id));
  }

  Future<void> _persistTab(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, id);
    } catch (_) {}
  }

  Widget _buildTabContent(String id) {
    if (!_mountedIds.contains(id)) return const SizedBox.shrink();
    return switch (id) {
      'kpi' => NativeWorkbenchKpiPage(
        key: const ValueKey<String>('wb-perf-center-kpi'),
        session: widget.session,
        onChromeChanged: widget.onChromeChanged,
      ),
      'hr' => NativeHrPerformancePage(
        key: const ValueKey<String>('wb-perf-center-hr'),
        session: widget.session,
      ),
      'library' => HrPerformanceLibraryPage(
        key: const ValueKey<String>('wb-perf-center-library'),
        session: widget.session,
        showTemplates: false,
        onClose: widget.onCloseConfig,
      ),
      'templates' => HrPerformanceLibraryPage(
        key: const ValueKey<String>('wb-perf-center-templates'),
        session: widget.session,
        showTemplates: true,
        onClose: widget.onCloseConfig,
      ),
      _ => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_tabs.isEmpty) {
      return const Center(child: Text('暂无绩效相关权限'));
    }
    if (_tabs.length == 1) {
      return _buildTabContent(_tabs.first.id);
    }
    final activeIndex = _tabs.indexWhere((t) => t.id == _activeId).clamp(
      0,
      _tabs.length - 1,
    );
    final accent = ImVisualTokens.accent(context);
    final surface = ImVisualTokens.cardSurface(context);
    final trackBg = DunesColors.resolve(
      context,
      const Color(0xFFF1ECF9),
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final muted = DunesColors.resolve(context, DunesColors.text2);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          decoration: BoxDecoration(
            color: surface,
            border: Border(bottom: BorderSide(color: border, width: 0.8)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: trackBg,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final tab in _tabs)
                    _buildTabPill(
                      context,
                      tab: tab,
                      active: tab.id == _activeId,
                      accent: accent,
                      pillBg: surface,
                      muted: muted,
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: activeIndex,
            children: [
              for (final tab in _tabs) _buildTabContent(tab.id),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTabPill(
    BuildContext context, {
    required _WbPerfTab tab,
    required bool active,
    required Color accent,
    required Color pillBg,
    required Color muted,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _selectTab(tab.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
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
            Icon(tab.icon, size: 14.5, color: active ? accent : muted),
            const SizedBox(width: 6),
            Text(
              tab.label,
              style: DunesTypography.sans(
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? accent : muted,
                context: context,
              ),
            ),
            if (tab.badgeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: active
                      ? accent.withValues(alpha: 0.14)
                      : accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${tab.badgeCount}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
