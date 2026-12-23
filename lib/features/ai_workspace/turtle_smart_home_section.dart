import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import 'turtle_mac_file_actions.dart';

class _SmartPriorityItem {
  const _SmartPriorityItem({
    required this.id,
    required this.tag,
    required this.tagColor,
    required this.title,
    required this.subtitle,
    required this.score,
    required this.prompt,
  });

  final String id;
  final String tag;
  final Color tagColor;
  final String title;
  final String subtitle;
  final int score;
  final String prompt;
}

/// P1-1 个性化智能首页动态区（零模型调用、规则排序、按账号隔离）：
/// - 「今天先做什么」：合并本人待办审批 + 逾期/近期千机任务，最多展示 3 项，支持关闭推荐
/// - 「继续上次工作」：展示最近生成的文档/BP（含进行中与版本），支持一键预览/下载或接着改
class TurtleSmartHomeSection extends StatefulWidget {
  const TurtleSmartHomeSection({
    super.key,
    required this.session,
    required this.onSelectPrompt,
  });

  final AuthSession session;
  final ValueChanged<String> onSelectPrompt;

  @override
  State<TurtleSmartHomeSection> createState() => _TurtleSmartHomeSectionState();
}

class _TurtleSmartHomeSectionState extends State<TurtleSmartHomeSection> {
  static const Duration _reqTimeout = Duration(seconds: 6);

  List<_SmartPriorityItem> _priorities = const [];
  List<RecentTurtleFile> _recentFiles = const [];
  Set<String> _dismissedIds = const {};
  bool _loading = false;
  DateTime? _updatedAt;
  String _loadedScopeKey = '';

  String get _scopeKey =>
      '${widget.session.apiBase}::${widget.session.userId}';

  String get _dismissPrefsKey =>
      'turtle_smart_home_dismissed_v1_${widget.session.userId}';

  @override
  void initState() {
    super.initState();
    _loadedScopeKey = _scopeKey;
    unawaited(_loadAll());
  }

  @override
  void didUpdateWidget(covariant TurtleSmartHomeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_scopeKey != _loadedScopeKey) {
      _loadedScopeKey = _scopeKey;
      _priorities = const [];
      _recentFiles = const [];
      _dismissedIds = const {};
      _updatedAt = null;
      unawaited(_loadAll());
    }
  }

  Future<void> _loadAll() async {
    if (_loading) return;
    final current = AuthSessionCoordinator.instance.session;
    if (current == null ||
        current.isExternalUser ||
        current.userId != widget.session.userId ||
        current.apiBase != widget.session.apiBase) {
      return;
    }
    setState(() => _loading = true);

    final prefs = await SharedPreferences.getInstance();
    final dismissed = (prefs.getStringList(_dismissPrefsKey) ?? const [])
        .toSet();

    final results = await Future.wait<dynamic>([
      _fetchPendingTodos(current),
      _fetchMyTasks(current),
      _fetchRecentFiles(current),
    ]);

    if (!mounted || _scopeKey != _loadedScopeKey) return;

    final todoItems = results[0] as List<_SmartPriorityItem>;
    final taskItems = results[1] as List<_SmartPriorityItem>;
    final files = results[2] as List<RecentTurtleFile>;

    final combined = <_SmartPriorityItem>[...todoItems, ...taskItems]
      ..sort((a, b) => b.score.compareTo(a.score));

    setState(() {
      _dismissedIds = dismissed;
      _priorities = combined
          .where((item) => !dismissed.contains(item.id))
          .take(3)
          .toList(growable: false);
      _recentFiles = files.take(3).toList(growable: false);
      _updatedAt = DateTime.now();
      _loading = false;
    });
  }

  Future<void> _dismissPriority(String id) async {
    final next = {..._dismissedIds, id};
    setState(() {
      _dismissedIds = next;
      _priorities = _priorities.where((e) => e.id != id).toList();
    });
    final prefs = await SharedPreferences.getInstance();
    final trimmed = next.length > 60
        ? next.toList().sublist(next.length - 60)
        : next.toList();
    await prefs.setStringList(_dismissPrefsKey, trimmed);
  }

  Future<List<_SmartPriorityItem>> _fetchPendingTodos(
    AuthSession session,
  ) async {
    try {
      final resp = await dunesHttpGet(
        session,
        '/todos?status=PENDING',
      ).timeout(_reqTimeout);
      if (resp.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      final data = decoded is Map ? (decoded['data'] ?? decoded) : decoded;
      final list = data is List
          ? data
          : (data is Map && data['items'] is List
                ? data['items'] as List
                : const []);
      final out = <_SmartPriorityItem>[];
      for (final raw in list.take(6)) {
        if (raw is! Map) continue;
        final id = '${raw['id'] ?? ''}'.trim();
        final title = '${raw['title'] ?? raw['summary'] ?? ''}'.trim();
        if (title.isEmpty) continue;
        final applicant =
            '${raw['applicantName'] ?? raw['initiatorName'] ?? ''}'.trim();
        final btype = '${raw['businessType'] ?? raw['type'] ?? ''}'.trim();
        final subParts = <String>[
          if (applicant.isNotEmpty) '发起人：$applicant',
          if (btype.isNotEmpty) btype,
        ];
        out.add(
          _SmartPriorityItem(
            id: 'todo:$id:$title',
            tag: '待审批',
            tagColor: const Color(0xFFD97706),
            title: title,
            subtitle: subParts.isEmpty ? '待你审批处理' : subParts.join(' · '),
            score: 85,
            prompt:
                '请调用 dunes_todos_list 帮我查看待办审批「$title」的详情、关键金额与风险点，并给我审批处理建议。',
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<_SmartPriorityItem>> _fetchMyTasks(AuthSession session) async {
    try {
      final resp = await dunesHttpGet(
        session,
        '/qianji/tasks?scope=mine&size=12',
      ).timeout(_reqTimeout);
      if (resp.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      final data = decoded is Map ? (decoded['data'] ?? decoded) : decoded;
      final list = data is Map && data['items'] is List
          ? data['items'] as List
          : (data is List ? data : const []);
      final now = DateTime.now();
      final out = <_SmartPriorityItem>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final status = '${raw['status'] ?? ''}'.trim().toUpperCase();
        if (status == 'DONE' || status == 'COMPLETED' || status == 'CANCELLED') {
          continue;
        }
        final id = '${raw['id'] ?? ''}'.trim();
        final title = '${raw['title'] ?? ''}'.trim();
        if (title.isEmpty) continue;
        final dueRaw = '${raw['dueDate'] ?? raw['dueAt'] ?? ''}'.trim();
        final due = DateTime.tryParse(dueRaw);
        final priority = '${raw['priority'] ?? ''}'.trim().toUpperCase();

        var score = 50;
        var tag = '任务';
        var color = const Color(0xFF2563EB);
        var subtitle = dueRaw.isNotEmpty ? '截止：$dueRaw' : '本人负责任务';

        if (due != null && due.isBefore(now)) {
          score = 100;
          tag = '已逾期';
          color = const Color(0xFFDC2626);
          final days = now.difference(due).inDays;
          subtitle = days > 0 ? '已逾期 $days 天 · $dueRaw' : '今日已逾期';
        } else if (due != null && due.difference(now).inHours <= 48) {
          score = 90;
          tag = '即将到期';
          color = const Color(0xFFEA580C);
          subtitle = '48 小时内截止 · $dueRaw';
        } else if (priority == 'HIGH' || priority == 'URGENT' || priority == 'P0') {
          score = 75;
          tag = '高优先';
          color = const Color(0xFF7C3AED);
        }

        out.add(
          _SmartPriorityItem(
            id: 'task:$id:$title',
            tag: tag,
            tagColor: color,
            title: title,
            subtitle: subtitle,
            score: score,
            prompt:
                '请调用 dunes_tasks_list(scope="mine") 帮我核查千机任务「$title」的当前进展与阻塞点，并拆解今天最可落地的推进步骤。',
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<RecentTurtleFile>> _fetchRecentFiles(AuthSession session) async {
    final rows = <RecentTurtleFile>[];
    await Future.wait([
      for (final isDoc in [
        true,
        if (session.effectiveBpStudioMcpAccess) false,
      ])
        () async {
          try {
            rows.addAll(
              await recentTurtleFiles(session, isDoc).timeout(_reqTimeout),
            );
          } catch (_) {}
        }(),
    ]);
    rows.sort((a, b) => b.updated.compareTo(a.updated));
    return rows;
  }

  String _updatedLabel() {
    final dt = _updatedAt;
    if (dt == null) return '';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm 更新';
  }

  @override
  Widget build(BuildContext context) {
    if (_priorities.isEmpty && _recentFiles.isEmpty) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark
        ? cs.surfaceContainerHigh.withValues(alpha: 0.6)
        : cs.surface;
    final border = cs.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.65);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_priorities.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.bolt_rounded,
            title: '今天先做什么',
            trailing: _updatedLabel(),
            loading: _loading,
            onRefresh: _loadAll,
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border, width: 0.8),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _priorities.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 0.6, color: border),
                  _PriorityRow(
                    item: _priorities[i],
                    onTap: () => widget.onSelectPrompt(_priorities[i].prompt),
                    onDismiss: () => unawaited(
                      _dismissPriority(_priorities[i].id),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (_priorities.isNotEmpty && _recentFiles.isNotEmpty)
          const SizedBox(height: 14),
        if (_recentFiles.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.history_rounded,
            title: '继续上次工作',
            trailing: _priorities.isEmpty ? _updatedLabel() : '',
            loading: _priorities.isEmpty && _loading,
            onRefresh: _priorities.isEmpty ? _loadAll : null,
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border, width: 0.8),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _recentFiles.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 0.6, color: border),
                  _RecentFileRow(
                    item: _recentFiles[i],
                    session: widget.session,
                    onContinueEdit: () {
                      final f = _recentFiles[i].file;
                      widget.onSelectPrompt(
                        '请基于我之前生成的文件「${f.baseName}」（fileId=${f.taskId}），先简要列出当前结构并告诉我如何修改：',
                      );
                    },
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.trailing = '',
    this.loading = false,
    this.onRefresh,
  });

  final IconData icon;
  final String title;
  final String trailing;
  final bool loading;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 14, color: cs.primary),
        const SizedBox(width: 5),
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: cs.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        if (trailing.isNotEmpty)
          Text(
            trailing,
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurfaceVariant.withValues(alpha: 0.72),
            ),
          ),
        if (onRefresh != null) ...[
          const SizedBox(width: 4),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: loading ? null : onRefresh,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: loading
                  ? SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: cs.primary,
                      ),
                    )
                  : Icon(
                      Icons.refresh_rounded,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PriorityRow extends StatelessWidget {
  const _PriorityRow({
    required this.item,
    required this.onTap,
    required this.onDismiss,
  });

  final _SmartPriorityItem item;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: item.tagColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                item.tag,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: item.tagColor,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 2),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.65),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentFileRow extends StatelessWidget {
  const _RecentFileRow({
    required this.item,
    required this.session,
    required this.onContinueEdit,
  });

  final RecentTurtleFile item;
  final AuthSession session;
  final VoidCallback onContinueEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final f = item.file;
    final canOpen = !f.isPendingJob;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: cs.primaryContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Text(
              f.shortTag,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: cs.primary,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        f.baseName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    if (f.version != null && f.version! > 0) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'v${f.version}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  f.isPendingJob
                      ? '后台生成中…'
                      : '${f.typeLabel}${f.sizeLabel.isNotEmpty ? ' · ${f.sizeLabel}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (canOpen) ...[
            const SizedBox(width: 6),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
              ),
              onPressed: () {
                if (f.isHtml) {
                  unawaited(previewTurtleMacHtmlFile(context, session, f));
                } else {
                  unawaited(
                    saveTurtleMacFilesLocally(context, session, [f]),
                  );
                }
              },
              child: Text(
                f.isHtml ? '预览' : '下载',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            if (f.isDocRender)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                ),
                onPressed: onContinueEdit,
                child: const Text('接着改', style: TextStyle(fontSize: 12)),
              ),
          ],
        ],
      ),
    );
  }
}
