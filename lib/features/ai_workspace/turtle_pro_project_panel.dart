import 'dart:async';

import 'package:flutter/material.dart';

import 'turtle_pro_project_store.dart';

const Color _kPanelAccent = Color(0xFF4F46E5);

/// Compact persistent indicator in the composer bar (V6 §3):
/// Displays "项目名 · 第 N 页 · 版本", opens the responsive page panel on tap,
/// and provides a one-tap clear button for the selected page scope.
class TurtleProProjectScopePill extends StatelessWidget {
  const TurtleProProjectScopePill({
    super.key,
    required this.conversationId,
    this.onRequestRenderPage,
    this.onOpenPageArtifact,
    this.onOpenLatestMerged,
    this.onRequestMerge,
    this.onRequestDshBeautifyMerge,
  });

  final String conversationId;
  final void Function(TurtleProProject project, TurtleProPage page)?
  onRequestRenderPage;
  final void Function(TurtleProProject project, TurtleProPage page)?
  onOpenPageArtifact;
  final void Function(TurtleProProject project, TurtleProManifest manifest)?
  onOpenLatestMerged;
  final void Function(
    TurtleProProject project,
    List<TurtleProPage> pages, {
    required bool exportPdf,
  })?
  onRequestMerge;
  final void Function(
    TurtleProProject project,
    List<TurtleProPage> pages,
  )?
  onRequestDshBeautifyMerge;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: TurtleProProjectStore.instance,
      builder: (context, _) {
        final store = TurtleProProjectStore.instance;
        final project = store.activeProjectForConversation(conversationId);
        if (project == null) {
          return _buildChip(
            context,
            label: '项目面板',
            tooltip: '打开持续创作项目与页面管理（V6）',
            onTap: () => showTurtleProProjectPanel(
              context,
              conversationId: conversationId,
              onRequestRenderPage: onRequestRenderPage,
              onOpenPageArtifact: onOpenPageArtifact,
              onOpenLatestMerged: onOpenLatestMerged,
              onRequestMerge: onRequestMerge,
              onRequestDshBeautifyMerge: onRequestDshBeautifyMerge,
            ),
          );
        }

        final activePage = project.activePage;
        final pageNum = activePage != null
            ? project.pageNumberOf(activePage.pageId)
            : 0;
        final shortProj = project.title.length > 10
            ? '${project.title.substring(0, 10)}…'
            : project.title;
        final parts = <String>[
          shortProj,
          if (activePage != null && pageNum > 0) '第 $pageNum 页',
          'v${project.revision}',
        ];
        return _buildChip(
          context,
          label: parts.join(' · '),
          tooltip: '当前创作范围：${parts.join(' · ')}（点击管理页面与版本）',
          hasClear: activePage != null,
          onClear: activePage == null
              ? null
              : () => unawaited(store.setActivePage(project.projectId, null)),
          onTap: () => showTurtleProProjectPanel(
            context,
            conversationId: conversationId,
            onRequestRenderPage: onRequestRenderPage,
            onOpenPageArtifact: onOpenPageArtifact,
            onOpenLatestMerged: onOpenLatestMerged,
            onRequestMerge: onRequestMerge,
            onRequestDshBeautifyMerge: onRequestDshBeautifyMerge,
          ),
        );
      },
    );
  }

  Widget _buildChip(
    BuildContext context, {
    required String label,
    required String tooltip,
    required VoidCallback onTap,
    bool hasClear = false,
    VoidCallback? onClear,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? const Color(0xFFC7D2FE) : const Color(0xFF3730A3);
    final bg = _kPanelAccent.withValues(alpha: isDark ? 0.22 : 0.09);
    final border = _kPanelAccent.withValues(alpha: isDark ? 0.42 : 0.24);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: border, width: 0.7),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.layers_outlined, size: 12.5, color: fg),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
                if (hasClear && onClear != null) ...[
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: onClear,
                    child: Icon(
                      Icons.close_rounded,
                      size: 12.5,
                      color: fg.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the V6 project & page workspace: bottom sheet on mobile, right-side
/// drawer dialog on desktop (V6 §3).
Future<void> showTurtleProProjectPanel(
  BuildContext context, {
  required String conversationId,
  void Function(TurtleProProject project, TurtleProPage page)?
  onRequestRenderPage,
  void Function(TurtleProProject project, TurtleProPage page)?
  onOpenPageArtifact,
  void Function(TurtleProProject project, TurtleProManifest manifest)?
  onOpenLatestMerged,
  void Function(
    TurtleProProject project,
    List<TurtleProPage> pages, {
    required bool exportPdf,
  })?
  onRequestMerge,
  void Function(
    TurtleProProject project,
    List<TurtleProPage> pages,
  )?
  onRequestDshBeautifyMerge,
}) async {
  final width = MediaQuery.sizeOf(context).width;
  final isMobile = width < 720;

  if (isMobile) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * 0.82,
        child: TurtleProProjectPanel(
          conversationId: conversationId,
          isMobileSheet: true,
          onRequestRenderPage: onRequestRenderPage,
          onOpenPageArtifact: onOpenPageArtifact,
          onOpenLatestMerged: onOpenLatestMerged,
          onRequestMerge: onRequestMerge,
          onRequestDshBeautifyMerge: onRequestDshBeautifyMerge,
        ),
      ),
    );
    return;
  }

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭项目面板',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: const Duration(milliseconds: 180),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.08, 0),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(opacity: curved, child: child),
      );
    },
    pageBuilder: (ctx, _, _) => Align(
      alignment: Alignment.centerRight,
      child: Material(
        elevation: 16,
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 420,
          height: double.infinity,
          child: TurtleProProjectPanel(
            conversationId: conversationId,
            isMobileSheet: false,
            onRequestRenderPage: onRequestRenderPage,
            onOpenPageArtifact: onOpenPageArtifact,
            onOpenLatestMerged: onOpenLatestMerged,
            onRequestMerge: onRequestMerge,
            onRequestDshBeautifyMerge: onRequestDshBeautifyMerge,
          ),
        ),
      ),
    ),
  );
}

class TurtleProProjectPanel extends StatefulWidget {
  const TurtleProProjectPanel({
    super.key,
    required this.conversationId,
    this.isMobileSheet = false,
    this.onRequestRenderPage,
    this.onOpenPageArtifact,
    this.onOpenLatestMerged,
    this.onRequestMerge,
    this.onRequestDshBeautifyMerge,
  });

  final String conversationId;
  final bool isMobileSheet;
  final void Function(TurtleProProject project, TurtleProPage page)?
  onRequestRenderPage;
  final void Function(TurtleProProject project, TurtleProPage page)?
  onOpenPageArtifact;
  final void Function(TurtleProProject project, TurtleProManifest manifest)?
  onOpenLatestMerged;
  final void Function(
    TurtleProProject project,
    List<TurtleProPage> pages, {
    required bool exportPdf,
  })?
  onRequestMerge;
  final void Function(
    TurtleProProject project,
    List<TurtleProPage> pages,
  )?
  onRequestDshBeautifyMerge;

  @override
  State<TurtleProProjectPanel> createState() => _TurtleProProjectPanelState();
}

class _TurtleProProjectPanelState extends State<TurtleProProjectPanel> {
  final Set<String> _selectedPageIds = <String>{};
  final TextEditingController _renameCtrl = TextEditingController();
  bool _multiSelect = false;

  /// When non-null, panel switches in-place to show version history & rollback for this page.
  String? _historyPageId;

  /// When non-null, panel switches in-place to rename this page (no nested dialog lifecycle crash!).
  String? _renamingPageId;

  @override
  void dispose() {
    _renameCtrl.dispose();
    super.dispose();
  }

  Future<void> _createProjectDialog() async {
    final ctrl = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('新建创作项目', style: TextStyle(fontSize: 16)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '输入项目名称（如：能源业务并购 BP）',
            helperText: '无需预设总页数，可边聊边加页',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kPanelAccent),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (title == null || title.isEmpty) return;
    await TurtleProProjectStore.instance.createProject(
      conversationId: widget.conversationId,
      title: title,
    );
  }

  void _triggerMerge(TurtleProProject project, {required bool exportPdf}) {
    final candidates = _multiSelect && _selectedPageIds.isNotEmpty
        ? project.activePages
              .where((p) => _selectedPageIds.contains(p.pageId))
              .toList(growable: false)
        : project.activePages;
    if (candidates.isEmpty) return;

    final missing = candidates
        .where((p) => p.currentArtifactId == null)
        .toList(growable: false);
    if (missing.isNotEmpty) {
      final nums = missing
          .map((p) => '第 ${project.pageNumberOf(p.pageId)} 页')
          .join('、');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('以下页面尚未生成成品，不能静默跳过：$nums。请先生成后再合并。'),
        ),
      );
      return;
    }

    Navigator.of(context).maybePop();
    widget.onRequestMerge?.call(project, candidates, exportPdf: exportPdf);
  }

  void _triggerDshBeautifyMerge(TurtleProProject project) {
    final candidates = _multiSelect && _selectedPageIds.isNotEmpty
        ? project.activePages
              .where((p) => _selectedPageIds.contains(p.pageId))
              .toList(growable: false)
        : project.activePages;
    if (candidates.isEmpty) return;

    final missing = candidates
        .where((p) => p.currentArtifactId == null)
        .toList(growable: false);
    if (missing.isNotEmpty) {
      final nums = missing
          .map((p) => '第 ${project.pageNumberOf(p.pageId)} 页')
          .join('、');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('以下页面尚未生成成品：$nums。请先生成后再交由 DSH 统一美化合并。'),
        ),
      );
      return;
    }

    Navigator.of(context).maybePop();
    widget.onRequestDshBeautifyMerge?.call(project, candidates);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF151821) : Colors.white;
    final surface = isDark ? const Color(0xFF1D2230) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF2B3140) : const Color(0xFFE6EAF2);
    final textPrimary = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Container(
      color: bg,
      child: ListenableBuilder(
        listenable: TurtleProProjectStore.instance,
        builder: (context, _) {
          final store = TurtleProProjectStore.instance;
          final projects = store.projectsForConversation(widget.conversationId);
          final active = store.activeProjectForConversation(
            widget.conversationId,
          );
          final readyPages = active == null
              ? const <TurtleProPage>[]
              : active.activePages
                    .where((p) => p.currentArtifactId != null)
                    .toList(growable: false);
          final readyCount = readyPages.length;
          final readyFormats = <String>{
            if (active != null)
              for (final p in readyPages)
                if (active.artifacts[p.currentArtifactId!] != null)
                  active.artifacts[p.currentArtifactId!]!.fileType
                      .toUpperCase(),
          };
          final mergeFormatLabel = readyFormats.length == 1
              ? readyFormats.first
              : 'PPTX';
          final canMerge = active != null && readyCount > 0;

          return SafeArea(
            top: false,
            bottom: widget.isMobileSheet,
            child: Column(
            children: [
              if (widget.isMobileSheet)
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 9, bottom: 2),
                    decoration: BoxDecoration(
                      color: border,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              // Clean desktop-grade header
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  widget.isMobileSheet ? 8 : 14,
                  10,
                  12,
                ),
                child: Row(
                  children: [
                    if (_historyPageId != null || _renamingPageId != null) ...[
                      IconButton(
                        tooltip: '返回页面列表',
                        onPressed: () => setState(() {
                          _historyPageId = null;
                          _renamingPageId = null;
                        }),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          size: 19,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ] else ...[
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: _kPanelAccent.withValues(
                            alpha: isDark ? 0.22 : 0.10,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.layers_rounded,
                          size: 16,
                          color: _kPanelAccent,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _historyPageId != null
                                ? '单页历史版本与恢复'
                                : _renamingPageId != null
                                ? '重命名页面'
                                : '项目与页面管理',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          Text(
                            _historyPageId != null
                                ? '回退不会覆盖旧记录，随时可切换'
                                : _renamingPageId != null
                                ? '给本页取一个清晰主题名，多页时更易辨识'
                                : '持续讨论 · 逐页定稿 · 无损合并',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                        ],
                      ),
                    ),
                    if (_historyPageId == null && _renamingPageId == null)
                      TextButton.icon(
                        onPressed: _createProjectDialog,
                        style: TextButton.styleFrom(
                          foregroundColor: _kPanelAccent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                        ),
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text(
                          '新建项目',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.close_rounded, size: 19, color: muted),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: border),
              if (active != null &&
                  _renamingPageId != null &&
                  active.pages[_renamingPageId!] != null)
                Expanded(
                  child: _buildRenamePageView(
                    store: store,
                    project: active,
                    page: active.pages[_renamingPageId!]!,
                    surface: surface,
                    border: border,
                    textPrimary: textPrimary,
                    muted: muted,
                  ),
                )
              else if (active != null &&
                  _historyPageId != null &&
                  active.pages[_historyPageId!] != null)
                Expanded(
                  child: _buildPageHistoryView(
                    store: store,
                    project: active,
                    page: active.pages[_historyPageId!]!,
                    isDark: isDark,
                    surface: surface,
                    border: border,
                    textPrimary: textPrimary,
                    muted: muted,
                  ),
                )
              else if (projects.isEmpty || active == null)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: border),
                            ),
                            child: Icon(
                              Icons.auto_stories_outlined,
                              size: 26,
                              color: muted,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '当前会话还没有创作项目',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '直接在对话里讨论想法，或点击下方按钮新建一个项目开始逐页创作',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: muted,
                            ),
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _kPanelAccent,
                            ),
                            onPressed: _createProjectDialog,
                            icon: const Icon(Icons.add_rounded, size: 16),
                            label: const Text('新建创作项目'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                // Compact project bar + clear labeled actions
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: active.projectId,
                                  isExpanded: true,
                                  isDense: true,
                                  icon: Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 18,
                                    color: muted,
                                  ),
                                  items: [
                                    for (final p in projects)
                                      DropdownMenuItem(
                                        value: p.projectId,
                                        child: Text(
                                          '${p.title}  ·  ${p.activePages.length} 页 · v${p.revision}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: textPrimary,
                                          ),
                                        ),
                                      ),
                                  ],
                                  onChanged: (pid) {
                                    if (pid != null) {
                                      setState(() => _selectedPageIds.clear());
                                      unawaited(
                                        store.setActiveProject(
                                          widget.conversationId,
                                          pid,
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ),
                            ),
                            PopupMenuButton<String>(
                              tooltip: '项目操作',
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                Icons.more_vert_rounded,
                                size: 17,
                                color: muted,
                              ),
                              onSelected: (cmd) async {
                                if (cmd == 'delete') {
                                  await store.deleteProject(active.projectId);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('删除当前本地项目'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            '页面列表（$readyCount/${active.activePages.length} 页已生成）',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: muted,
                            ),
                          ),
                          const Spacer(),
                          _miniActionBtn(
                            icon: Icons.add_rounded,
                            label: '加一页',
                            color: _kPanelAccent,
                            bg: _kPanelAccent.withValues(
                              alpha: isDark ? 0.18 : 0.08,
                            ),
                            onTap: () =>
                                unawaited(store.addPage(active.projectId)),
                          ),
                          const SizedBox(width: 6),
                          _miniActionBtn(
                            icon: _multiSelect
                                ? Icons.check_box_rounded
                                : Icons.checklist_rounded,
                            label: _multiSelect ? '完成多选' : '多选',
                            color: _multiSelect ? _kPanelAccent : muted,
                            bg: _multiSelect
                                ? _kPanelAccent.withValues(
                                    alpha: isDark ? 0.18 : 0.08,
                                  )
                                : surface,
                            onTap: () => setState(() {
                              _multiSelect = !_multiSelect;
                              if (!_multiSelect) _selectedPageIds.clear();
                            }),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (active.latestManifest != null) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: active.isLatestManifestStale
                          ? const Color(0xFFF59E0B).withValues(alpha: 0.11)
                          : const Color(0xFF10B981).withValues(
                              alpha: isDark ? 0.16 : 0.08,
                            ),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: active.isLatestManifestStale
                            ? const Color(0xFFD97706).withValues(alpha: 0.35)
                            : const Color(0xFF10B981).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          active.isLatestManifestStale
                              ? Icons.update_rounded
                              : Icons.inventory_2_outlined,
                          size: 16,
                          color: active.isLatestManifestStale
                              ? const Color(0xFFD97706)
                              : const Color(0xFF059669),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '最近合并整稿 · v${active.latestManifest!.mergeVersion}（${active.latestManifest!.entries.length} 页 · ${active.latestManifest!.outputFormat.toUpperCase()}）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: textPrimary,
                                ),
                              ),
                              Text(
                                active.isLatestManifestStale
                                    ? '部分页面顺序或版本已更新，建议重新合并'
                                    : '与当前页面顺序和版本完全一致',
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ],
                          ),
                        ),
                        if (widget.onOpenLatestMerged != null)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              minimumSize: Size.zero,
                            ),
                            onPressed: () => widget.onOpenLatestMerged?.call(
                              active,
                              active.latestManifest!,
                            ),
                            child: const Text(
                              '打开整稿',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 16),
                    children: [
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: active.activePages.length,
                        onReorderItem: (oldIdx, newIdx) {
                          final order = List<String>.from(active.pageOrder);
                          final moved = order.removeAt(oldIdx);
                          order.insert(newIdx, moved);
                          unawaited(
                            store.reorderPages(active.projectId, order),
                          );
                        },
                        itemBuilder: (ctx, i) {
                          final page = active.activePages[i];
                          final isCurrent = active.activePageId == page.pageId;
                          final isChecked = _selectedPageIds.contains(
                            page.pageId,
                          );
                          return _buildPageTile(
                            ctx,
                            index: i,
                            store: store,
                            project: active,
                            page: page,
                            pageNumber: i + 1,
                            isCurrent: isCurrent,
                            isChecked: isChecked,
                            isDark: isDark,
                            surface: surface,
                            border: border,
                            textPrimary: textPrimary,
                            muted: muted,
                          );
                        },
                      ),
                      if (readyCount == 0)
                        Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.tips_and_updates_outlined,
                                    size: 15,
                                    color: _kPanelAccent,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '怎么一步步持续创作？',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _guideStep('1', '在聊天里直接讨论文案、查资料，不消耗文件任务', muted),
                              const SizedBox(height: 5),
                              _guideStep('2', '说「生成第 1 页」或「直接生成整份 12 页」出稿', muted),
                              const SizedBox(height: 5),
                              _guideStep('3', '多页完成后，可在此拖拽排序、锁定并无损合并', muted),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                if (active.deletedPages.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        '本地回收区（${active.deletedPages.length} 页可恢复）',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                      children: [
                        for (final del in active.deletedPages)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              del.title,
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            trailing: TextButton(
                              onPressed: () => unawaited(
                                store.restorePage(active.projectId, del.pageId),
                              ),
                              child: const Text('撤销删除'),
                            ),
                          ),
                      ],
                    ),
                  ),
                Divider(height: 1, color: border),
                // Bottom merge/export footer with clear disabled reason
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!canMerge)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 13.5,
                                color: muted,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '至少有 1 页成品后可导出，2 页及以上可无损合并整稿',
                                style: TextStyle(fontSize: 11, color: muted),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: canMerge
                                  ? () => _triggerMerge(
                                      active,
                                      exportPdf: mergeFormatLabel == 'PDF',
                                    )
                                  : null,
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: Icon(
                                mergeFormatLabel == 'PDF'
                                    ? Icons.picture_as_pdf_outlined
                                    : Icons.merge_type_rounded,
                                size: 15,
                              ),
                              label: Text(
                                _multiSelect && _selectedPageIds.isNotEmpty
                                    ? '无损合并(${_selectedPageIds.length})'
                                    : '无损合并 $mergeFormatLabel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          if (mergeFormatLabel != 'PDF') ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: canMerge
                                    ? () =>
                                          _triggerMerge(active, exportPdf: true)
                                    : null,
                                style: FilledButton.styleFrom(
                                  backgroundColor: _kPanelAccent,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.picture_as_pdf_outlined,
                                  size: 15,
                                ),
                                label: const Text(
                                  '合并并导 PDF',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (widget.onRequestDshBeautifyMerge != null) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: canMerge
                                ? () => _triggerDshBeautifyMerge(active)
                                : null,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _kPanelAccent,
                              side: BorderSide(
                                color: canMerge
                                    ? _kPanelAccent.withValues(alpha: 0.45)
                                    : border,
                              ),
                              backgroundColor: canMerge
                                  ? _kPanelAccent.withValues(
                                      alpha: isDark ? 0.14 : 0.05,
                                    )
                                  : Colors.transparent,
                              padding: const EdgeInsets.symmetric(
                                vertical: 9,
                                horizontal: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(
                              Icons.auto_awesome_rounded,
                              size: 15,
                            ),
                            label: const Text(
                              '合并并由 DSH 统一美化（补封面/目录/统一风格）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
          );
        },
      ),
    );
  }

  Widget _miniActionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required Color bg,
    required VoidCallback onTap,
  }) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: color),
              const SizedBox(width: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _guideStep(String num, String text, Color muted) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _kPanelAccent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            num,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: _kPanelAccent,
            ),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 11.5, height: 1.4, color: muted),
          ),
        ),
      ],
    );
  }

  Widget _statusTag({
    required IconData icon,
    required String label,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPageTile(
    BuildContext context, {
    required int index,
    required TurtleProProjectStore store,
    required TurtleProProject project,
    required TurtleProPage page,
    required int pageNumber,
    required bool isCurrent,
    required bool isChecked,
    required bool isDark,
    required Color surface,
    required Color border,
    required Color textPrimary,
    required Color muted,
  }) {
    final copyMeta = switch (page.copyState) {
      TurtleProCopyState.discussing => (
        icon: Icons.chat_bubble_outline_rounded,
        label: '讨论中',
        color: const Color(0xFF64748B),
      ),
      TurtleProCopyState.draft => (
        icon: Icons.edit_note_rounded,
        label: '草稿',
        color: const Color(0xFF2563EB),
      ),
      TurtleProCopyState.confirmed => (
        icon: Icons.verified_outlined,
        label: '已确认',
        color: const Color(0xFF059669),
      ),
    };

    final artMeta = switch (page.artifactState) {
      TurtleProArtifactState.none => (
        icon: Icons.hourglass_empty_rounded,
        label: '未制作',
        color: const Color(0xFF94A3B8),
      ),
      TurtleProArtifactState.rendering => (
        icon: Icons.autorenew_rounded,
        label: '制作中',
        color: _kPanelAccent,
      ),
      TurtleProArtifactState.ready => (
        icon: Icons.check_circle_outline_rounded,
        label: '成品可用',
        color: const Color(0xFF059669),
      ),
      TurtleProArtifactState.stale => (
        icon: Icons.update_rounded,
        label: '待更新',
        color: const Color(0xFFD97706),
      ),
      TurtleProArtifactState.failed => (
        icon: Icons.error_outline_rounded,
        label: '失败',
        color: const Color(0xFFDC2626),
      ),
    };

    final pageArt = page.currentArtifactId == null
        ? null
        : project.artifacts[page.currentArtifactId!];

    return Container(
      key: ValueKey<String>(page.pageId),
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: isCurrent
            ? _kPanelAccent.withValues(alpha: isDark ? 0.14 : 0.05)
            : surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCurrent ? _kPanelAccent.withValues(alpha: 0.65) : border,
          width: isCurrent ? 1.3 : 0.9,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () =>
            unawaited(store.setActivePage(project.projectId, page.pageId)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
          child: Row(
            children: [
              if (_multiSelect)
                Checkbox(
                  value: isChecked,
                  activeColor: _kPanelAccent,
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _selectedPageIds.add(page.pageId);
                    } else {
                      _selectedPageIds.remove(page.pageId);
                    }
                  }),
                )
              else
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? _kPanelAccent
                        : _kPanelAccent.withValues(
                            alpha: isDark ? 0.22 : 0.10,
                          ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'P$pageNumber',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isCurrent ? Colors.white : _kPanelAccent,
                    ),
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (page.locked) ...[
                          const Icon(
                            Icons.lock_rounded,
                            size: 13,
                            color: _kPanelAccent,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            page.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        _statusTag(
                          icon: copyMeta.icon,
                          label: copyMeta.label,
                          color: copyMeta.color,
                          isDark: isDark,
                        ),
                        _statusTag(
                          icon: artMeta.icon,
                          label: artMeta.label,
                          color: artMeta.color,
                          isDark: isDark,
                        ),
                        if (pageArt != null)
                          _statusTag(
                            icon: pageArt.fileType == 'html'
                                ? Icons.language_rounded
                                : Icons.slideshow_rounded,
                            label:
                                '${pageArt.fileType.toUpperCase()} v${pageArt.version}',
                            color: const Color(0xFF0EA5E9),
                            isDark: isDark,
                          ),
                        if (page.locked)
                          _statusTag(
                            icon: Icons.lock_outline_rounded,
                            label: '已锁定',
                            color: _kPanelAccent,
                            isDark: isDark,
                          ),
                        if (page.evidenceStale)
                          _statusTag(
                            icon: Icons.warning_amber_rounded,
                            label: '资料过期',
                            color: const Color(0xFFD97706),
                            isDark: isDark,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (pageArt != null && widget.onOpenPageArtifact != null)
                IconButton(
                  tooltip: '打开查看本页成品',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: () =>
                      widget.onOpenPageArtifact?.call(project, page),
                  icon: const Icon(
                    Icons.open_in_new_rounded,
                    size: 16,
                    color: _kPanelAccent,
                  ),
                )
              else if (pageArt == null &&
                  page.artifactState != TurtleProArtifactState.rendering &&
                  !page.locked &&
                  widget.onRequestRenderPage != null)
                IconButton(
                  tooltip: '立即生成本页',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: () {
                    Navigator.of(context).maybePop();
                    widget.onRequestRenderPage?.call(project, page);
                  },
                  icon: const Icon(
                    Icons.play_circle_outline_rounded,
                    size: 18,
                    color: _kPanelAccent,
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: '页面操作',
                padding: EdgeInsets.zero,
                icon: Icon(Icons.more_horiz_rounded, size: 18, color: muted),
                onSelected: (cmd) async {
                  try {
                    switch (cmd) {
                      case 'render':
                        Navigator.of(context).maybePop();
                        widget.onRequestRenderPage?.call(project, page);
                      case 'rename':
                        _renameCtrl.text = page.title;
                        setState(() => _renamingPageId = page.pageId);
                      case 'history':
                        setState(() => _historyPageId = page.pageId);
                      case 'lock':
                        await store.setPageLocked(
                          project.projectId,
                          page.pageId,
                          !page.locked,
                        );
                      case 'duplicate':
                        await store.duplicatePage(
                          project.projectId,
                          page.pageId,
                        );
                      case 'delete':
                        await store.softDeletePage(
                          project.projectId,
                          page.pageId,
                        );
                    }
                  } catch (e) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(e.toString())));
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'render', child: Text('生成本页')),
                  PopupMenuItem(
                    value: 'rename',
                    enabled: !page.locked,
                    child: Text(page.locked ? '重命名（请先解锁）' : '重命名页面'),
                  ),
                  const PopupMenuItem(
                    value: 'history',
                    child: Text('历史版本与恢复'),
                  ),
                  PopupMenuItem(
                    value: 'lock',
                    child: Text(page.locked ? '解锁本页' : '锁定本页'),
                  ),
                  const PopupMenuItem(
                    value: 'duplicate',
                    child: Text('复制为新页'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    enabled: !page.locked,
                    child: Text(page.locked ? '删除（请先解锁）' : '移入回收区'),
                  ),
                ],
              ),
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 17,
                    color: muted.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRenamePageView({
    required TurtleProProjectStore store,
    required TurtleProProject project,
    required TurtleProPage page,
    required Color surface,
    required Color border,
    required Color textPrimary,
    required Color muted,
  }) {
    final pageNum = project.pageNumberOf(page.pageId);
    Future<void> submit() async {
      final next = _renameCtrl.text.trim();
      if (next.isEmpty) return;
      try {
        await store.renamePage(project.projectId, page.pageId, next);
        if (mounted) setState(() => _renamingPageId = null);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '第 $pageNum 页标题',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _renameCtrl,
            autofocus: true,
            style: TextStyle(fontSize: 13.5, color: textPrimary),
            decoration: InputDecoration(
              isDense: true,
              hintText: '例如：封面与核心结论 / 行业规模分析',
              hintStyle: TextStyle(fontSize: 12, color: muted),
              filled: true,
              fillColor: surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: border),
              ),
            ),
            onSubmitted: (_) => unawaited(submit()),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => setState(() => _renamingPageId = null),
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _kPanelAccent),
                onPressed: () => unawaited(submit()),
                child: const Text('保存名称'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatTs(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$mm-$dd $hh:$min';
  }

  Widget _buildPageHistoryView({
    required TurtleProProjectStore store,
    required TurtleProProject project,
    required TurtleProPage page,
    required bool isDark,
    required Color surface,
    required Color border,
    required Color textPrimary,
    required Color muted,
  }) {
    final pageNum = project.pageNumberOf(page.pageId);
    final artIds = <String>[
      if (page.currentArtifactId != null) page.currentArtifactId!,
      ...page.candidateArtifactIds.reversed,
    ];
    final seenArts = <String>{};
    final arts = <TurtleProArtifact>[
      for (final id in artIds)
        if (seenArts.add(id) && project.artifacts[id] != null)
          project.artifacts[id]!,
    ];

    final revs =
        project.revisions.values
            .where((r) => r.pageId == page.pageId)
            .toList(growable: false)
          ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'P$pageNum · ${page.title}',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '成品版本与候选分支（${arts.length}）',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: muted,
          ),
        ),
        const SizedBox(height: 6),
        if (arts.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Text(
              '本页尚无已生成的成品记录。',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          )
        else
          for (final art in arts) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: art.artifactId == page.currentArtifactId
                    ? _kPanelAccent.withValues(alpha: isDark ? 0.16 : 0.06)
                    : surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: art.artifactId == page.currentArtifactId
                      ? _kPanelAccent.withValues(alpha: 0.6)
                      : border,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${art.fileType.toUpperCase()} v${art.version}${art.artifactId == page.currentArtifactId ? '（当前使用）' : '（历史/候选）'}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (art.storedName.isNotEmpty) art.storedName,
                            if (art.createdAtMs > 0) _formatTs(art.createdAtMs),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ],
                    ),
                  ),
                  if (art.artifactId != page.currentArtifactId)
                    TextButton(
                      onPressed: page.locked
                          ? null
                          : () async {
                              try {
                                await store.restorePageArtifact(
                                  projectId: project.projectId,
                                  pageId: page.pageId,
                                  artifactId: art.artifactId,
                                );
                              } catch (e) {
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.toString())),
                                );
                              }
                            },
                      child: const Text('恢复此成品', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
          ],
        const SizedBox(height: 14),
        Text(
          '文案修订记录（${revs.length}）',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: muted,
          ),
        ),
        const SizedBox(height: 6),
        if (revs.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Text(
              '暂无保存的文案草稿修订。',
              style: TextStyle(fontSize: 12, color: muted),
            ),
          )
        else
          for (final rev in revs)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            if (rev.revisionId == page.confirmedRevId) '已确认版本',
                            if (rev.revisionId == page.draftRevId) '最新草稿',
                            if (rev.createdAtMs > 0) _formatTs(rev.createdAtMs),
                          ].where((e) => e.isNotEmpty).join(' · '),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _kPanelAccent,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: page.locked
                            ? null
                            : () async {
                                try {
                                  await store.rollbackPageRevision(
                                    projectId: project.projectId,
                                    pageId: page.pageId,
                                    targetRevisionId: rev.revisionId,
                                  );
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('已基于该历史版本生成新草稿（未覆盖旧记录）'),
                                    ),
                                  );
                                } catch (e) {
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(e.toString())),
                                  );
                                }
                              },
                        child: const Text(
                          '回退到此文案',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    rev.content,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: textPrimary,
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}
