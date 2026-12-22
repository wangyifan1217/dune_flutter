import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../auth/auth_session.dart';
import '../chat/user_avatar_widget.dart';
import '../contacts/contact_models.dart';
import '../contacts/contact_service.dart';
import '../conversation/conversation_service.dart';
import '../profile/work_profile_kpi.dart';
import '../shell/dunes_toast.dart';
import 'hr_performance_detail.dart';
import 'hr_performance_department_final.dart';
import 'hr_performance_overlay.dart';
import 'hr_performance_service.dart';
import 'hr_performance_sheets.dart';

/// 李碧莲、叶睿不再作为部门负责人标记展示。
bool hrPerformanceNonDepartmentHead(String name) {
  switch (name.replaceAll(RegExp(r'\s'), '')) {
    case '李碧莲':
    case '叶睿':
      return true;
    default:
      return false;
  }
}

const _hrRdGroupExtraOrder = <String>[...kKpiRdGroupOrder, '资管'];

int _hrRdGroupRank(String group) {
  final idx = _hrRdGroupExtraOrder.indexOf(group);
  if (idx >= 0) return idx;
  if (group == '未分组') return _hrRdGroupExtraOrder.length + 1;
  return _hrRdGroupExtraOrder.length;
}

int _hrCompareRdGroups(String a, String b) {
  final ra = _hrRdGroupRank(a);
  final rb = _hrRdGroupRank(b);
  if (ra != rb) return ra.compareTo(rb);
  return a.compareTo(b);
}

bool isHrPerformancePayload(Map<String, dynamic>? payload) =>
    payload?['hrPerformanceSummary'] == true ||
    payload?['hrPerformanceNotice'] == true;

class HrPerformanceChatCard extends StatefulWidget {
  const HrPerformanceChatCard({
    super.key,
    required this.payload,
    required this.session,
    this.caption,
  });
  final Map<String, dynamic> payload;
  final AuthSession session;
  final String? caption;
  @override
  State<HrPerformanceChatCard> createState() => _HrPerformanceChatCardState();
}

class _HrPerformanceChatCardState extends State<HrPerformanceChatCard> {
  bool _expanded = false;
  String? _selectedProjectGroup;
  bool get _isPreview => widget.payload['preview'] == true;
  bool _loadingFinal = false;
  bool _loadedFinal = false;
  Map<int, HrPerformanceRecord> _currentFinalRows = {};
  late final ConversationService _avatars = ConversationService(
    session: widget.session,
  );
  Map<int, NativeContact> _orgPeople = const {};
  Map<String, NativeContact> _orgPeopleByName = const {};
  bool _loadingContacts = false;

  Future<void> _ensureContacts() async {
    if (_isPreview || _loadingContacts || _orgPeople.isNotEmpty) return;
    _loadingContacts = true;
    try {
      final org = await ContactService(
        session: widget.session,
      ).fetchOrgContacts();
      final byId = <int, NativeContact>{};
      final byName = <String, NativeContact>{};
      void walk(NativeDepartment dept) {
        for (final u in dept.users) {
          byId[u.userId] = u;
          final n = u.displayName.trim();
          if (n.isNotEmpty) byName[n] = u;
        }
        for (final child in dept.children) {
          walk(child);
        }
      }

      for (final d in org.departments) {
        walk(d);
      }
      if (mounted) {
        setState(() {
          _orgPeople = byId;
          _orgPeopleByName = byName;
        });
      }
    } catch (_) {
    } finally {
      _loadingContacts = false;
    }
  }

  Future<void> _refreshFinalRows() async {
    if (_isPreview) return;
    _ensureContacts();
    if (_loadingFinal) return;
    setState(() => _loadingFinal = true);
    try {
      final records = await HrPerformanceService(
        widget.session,
      ).records('${widget.payload['month'] ?? ''}', 'all');
      final ids = hrMaps(
        widget.payload['rows'],
      ).map((row) => int.tryParse('${row['id']}')).whereType<int>().toSet();
      if (mounted) {
        setState(() {
          _currentFinalRows = {
            for (final record in records)
              if (ids.contains(record.id)) record.id: record,
          };
          _loadedFinal = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadedFinal = false);
    } finally {
      if (mounted) setState(() => _loadingFinal = false);
    }
  }

  Future<void> _rejectFinal(int id) async {
    if (_isPreview) {
      showDunesToast(context, '这是样式预览，不会执行实际驳回');
      return;
    }
    final service = HrPerformanceService(widget.session);
    try {
      final record = await service.detail(id);
      if (!mounted) return;
      if (!record.actions.contains('reject_final')) {
        showDunesToast(
          context,
          '该考核已不在您的终审待办中，请刷新',
          kind: DunesToastKind.error,
        );
        await _refreshFinalRows();
        return;
      }
      final skipReview = record.skipsDirectReview;
      final reason = await showHrReasonSheet(
        context,
        title: '驳回 ${record.name}',
        minLength: 1,
        message: skipReview ? '该人员将退回本人自评，其他人员不受影响。' : '该人员将退回主管初评，其他人员不受影响。',
      );
      if (reason == null || !mounted) return;
      await service.action(record, {'action': 'reject_final', ...reason});
      if (!mounted) return;
      showDunesToast(context, '已驳回 ${record.name}');
      await _refreshFinalRows();
    } catch (e) {
      if (mounted) {
        showDunesToast(context, '驳回失败：$e', kind: DunesToastKind.error);
      }
    }
  }

  Future<void> _openDepartmentFinal(List<Map<String, dynamic>> rows) async {
    if (_isPreview) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('部门确认 · 样式预览'),
          content: Text(
            '实际操作时，将核对本部门 ${rows.length} 人的最新状态；确认后通过并下发。此处为静态预览，不会提交。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return;
    }
    final ids = rows
        .map((row) => int.tryParse('${row['id']}'))
        .whereType<int>()
        .where((id) => id > 0)
        .toSet();
    if (ids.isEmpty) return;
    setState(() => _loadingFinal = true);
    try {
      await confirmHrDepartmentFinalDirect(
        context,
        HrPerformanceService(widget.session),
        ids.first,
        recordIds: ids,
        departmentName: '${widget.payload['department'] ?? ''}',
      );
    } finally {
      if (mounted) {
        setState(() => _loadingFinal = false);
        await _refreshFinalRows();
      }
    }
  }

  bool _isDepartmentHeadRow(
    Map<String, dynamic> row, {
    HrPerformanceRecord? current,
    NativeContact? contact,
  }) {
    final name = '${row['name'] ?? current?.name ?? contact?.displayName ?? ''}';
    if (hrPerformanceNonDepartmentHead(name)) return false;
    if (row['isDepartmentHead'] == true) return true;
    final pos =
        '${row['position'] ?? row['positionName'] ?? current?.position ?? contact?.title ?? ''}';
    if (pos.contains('负责人')) return true;
    final uid = int.tryParse('${row['userId'] ?? current?.userId ?? ''}');
    if (uid != null && _currentFinalRows.isNotEmpty) {
      for (final rec in _currentFinalRows.values) {
        if (rec.directSupervisorId == uid && rec.userId != uid) {
          return true;
        }
      }
    }
    return false;
  }

  bool _isRdFinalGrouped(Map<String, dynamic> p) {
    if (p['hrPerformanceFinalSummary'] != true) return false;
    final rawGroups = p['projectGroups'];
    if (rawGroups is List && rawGroups.isNotEmpty) return true;
    return '${p['department'] ?? ''}'.contains('研发');
  }

  String _rowProjectGroup(Map<String, dynamic> row) {
    final explicit = '${row['projectGroup'] ?? ''}'.trim();
    if (explicit.isNotEmpty) return explicit;
    return kpiCanonicalRdGroup('${row['department'] ?? ''}');
  }

  List<MapEntry<String, List<Map<String, dynamic>>>> _groupRowsByProject(
    List<Map<String, dynamic>> rows,
    dynamic rawGroupMeta,
  ) {
    final buckets = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      buckets.putIfAbsent(_rowProjectGroup(row), () => []).add(row);
    }
    final metaOrder = <String>[];
    if (rawGroupMeta is List) {
      for (final item in rawGroupMeta) {
        if (item is Map) {
          final name = '${item['name'] ?? ''}'.trim();
          if (name.isNotEmpty && !metaOrder.contains(name)) {
            metaOrder.add(name);
          }
        }
      }
    }
    final keys = buckets.keys.toList()
      ..sort((a, b) {
        final ia = metaOrder.indexOf(a);
        final ib = metaOrder.indexOf(b);
        if (ia >= 0 || ib >= 0) {
          if (ia < 0) return 1;
          if (ib < 0) return -1;
          return ia.compareTo(ib);
        }
        return _hrCompareRdGroups(a, b);
      });
    return [for (final key in keys) MapEntry(key, buckets[key]!)];
  }

  double? _groupAverageCoefficient(List<Map<String, dynamic>> groupRows) {
    if (groupRows.isEmpty) return null;
    var sum = 0.0;
    var count = 0;
    for (final row in groupRows) {
      final id = int.tryParse('${row['id']}') ?? 0;
      final current = _currentFinalRows[id];
      final rawCoef = _loadedFinal && current != null
          ? (current.snapshot['coefficient'] ?? row['coefficient'])
          : row['coefficient'];
      final value = rawCoef is num
          ? rawCoef.toDouble()
          : double.tryParse('${rawCoef ?? ''}');
      if (value == null) return null;
      sum += value;
      count++;
    }
    return count == groupRows.length ? sum / count : null;
  }

  List<Map<String, dynamic>> _orderedRows(List<Map<String, dynamic>> rawRows) {
    if (rawRows.length <= 1) return rawRows;
    final heads = <Map<String, dynamic>>[];
    final others = <Map<String, dynamic>>[];
    for (final row in rawRows) {
      final id = int.tryParse('${row['id']}') ?? 0;
      final current = _currentFinalRows[id];
      final name = '${row['name'] ?? ''}'.trim();
      final uid = int.tryParse('${row['userId'] ?? current?.userId ?? ''}');
      final contact =
          (uid != null ? _orgPeople[uid] : null) ?? _orgPeopleByName[name];
      if (_isDepartmentHeadRow(row, current: current, contact: contact)) {
        heads.add(row);
      } else {
        others.add(row);
      }
    }
    return [...heads, ...others];
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.payload, rows = _orderedRows(hrMaps(widget.payload['rows']));
    final notice = p['hrPerformanceNotice'] == true;
    if (notice) return _noticeCard(p);
    final departmentFinal = p['hrPerformanceFinalSummary'] == true;
    final readOnlySummary = p['hrPerformanceReadOnlySummary'] == true;
    final finalStyle = departmentFinal || readOnlySummary;
    final isRdGrouped = _isRdFinalGrouped(p);
    final allProjectGroups = isRdGrouped
        ? _groupRowsByProject(rows, p['projectGroups'])
        : const <MapEntry<String, List<Map<String, dynamic>>>>[];
    final activeProjectGroup =
        _selectedProjectGroup != null &&
            allProjectGroups.any((e) => e.key == _selectedProjectGroup)
        ? _selectedProjectGroup
        : null;
    final visibleProjectGroups = activeProjectGroup == null
        ? allProjectGroups
        : allProjectGroups
              .where((e) => e.key == activeProjectGroup)
              .toList(growable: false);
    final averageCoefficient = (p['averageCoefficient'] as num?)?.toDouble();
    final progress = p['progress'] is Map
        ? Map<String, dynamic>.from(p['progress'])
        : <String, dynamic>{};
    final surface = DunesColors.resolve(
      context,
      Colors.white,
      role: DunesColorRole.surface,
    );
    final soft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final subtleBg = DunesColors.resolve(
      context,
      const Color(0xFFF5F5F7),
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      const Color(0xFFE5E5EA),
      role: DunesColorRole.border,
    );
    final text = DunesColors.resolve(context, DunesColors.text);
    final muted = DunesColors.resolve(context, DunesColors.text2);
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final accentTop = Color.lerp(accent, Colors.white, 0.24) ?? accent;
    final accentBottom = Color.lerp(accent, Colors.black, 0.14) ?? accent;
    final dept = '${p['department'] ?? ''}'.trim();
    final cardTitle = departmentFinal
        ? (dept.isNotEmpty ? '$dept · 部门绩效终审' : '部门绩效终审')
        : readOnlySummary
        ? (dept.isNotEmpty ? '$dept · 绩效考核汇总' : '绩效考核汇总')
        : '$hrPerformanceTitle汇总';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 348),
      child: Container(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: border.withValues(alpha: 0.8), width: 0.6),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 12,
              offset: Offset(0, 3),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [soft, soft.withValues(alpha: 0.45)],
                ),
                border: Border(
                  bottom: BorderSide(
                    color: border.withValues(alpha: 0.55),
                    width: 0.5,
                  ),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [accentTop, accent, accentBottom],
                      ),
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.22),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.fact_check_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cardTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DunesTypography.sans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: text,
                          ),
                        ),
                        const SizedBox(height: 1.5),
                        Text(
                          finalStyle
                              ? '${p['month'] ?? ''}'
                              : '${p['month'] ?? ''} · 发送时快照',
                          style: DunesTypography.sans(
                            fontSize: 11,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: surface.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.18),
                        width: 0.6,
                      ),
                    ),
                    child: Text(
                      '${rows.length} 人',
                      style: DunesTypography.sans(
                        fontSize: 11,
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (finalStyle)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              departmentFinal
                                  ? '发送时共 ${rows.length} 人待终审'
                                  : '发送时共 ${rows.length} 人 · 绩效快照',
                              style: DunesTypography.sans(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: text,
                              ),
                            ),
                            const SizedBox(height: 1.5),
                            Text(
                              readOnlySummary ? '已评分人员平均系数' : '部门平均系数',
                              style: DunesTypography.sans(
                                fontSize: 11,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            averageCoefficient?.toStringAsFixed(2) ?? '—',
                            style: DunesTypography.sans(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: accent,
                              height: 1.05,
                            ),
                          ),
                          const SizedBox(height: 1.5),
                          Text(
                            '平均系数',
                            style: DunesTypography.sans(
                              fontSize: 10,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Text(
                  '共 ${rows.length} 人${p['hasScores'] == true ? ' · 含已下发结果' : ' · 考核进度'}',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ),
            if (isRdGrouped && allProjectGroups.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (allProjectGroups.length >= 2)
                      _projectGroupChip(
                        label: '全部 ${rows.length}',
                        selected: activeProjectGroup == null,
                        accent: accent,
                        subtleBg: subtleBg,
                        text: text,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          final shouldExpand = !_expanded;
                          setState(() {
                            _selectedProjectGroup = null;
                            _expanded = true;
                          });
                          if (shouldExpand) _refreshFinalRows();
                        },
                      ),
                    for (final entry in allProjectGroups)
                      _projectGroupChip(
                        label: '${entry.key} ${entry.value.length}',
                        selected: activeProjectGroup == entry.key,
                        accent: accent,
                        subtleBg: subtleBg,
                        text: text,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          final shouldExpand = !_expanded;
                          setState(() {
                            _selectedProjectGroup =
                                activeProjectGroup == entry.key
                                ? null
                                : entry.key;
                            _expanded = true;
                          });
                          if (shouldExpand) _refreshFinalRows();
                        },
                      ),
                  ],
                ),
              ),
            if (progress.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in progress.entries)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: soft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${hrPerformanceStageLabels[e.key] ?? e.key} ${e.value}',
                          style: TextStyle(fontSize: 11, color: accent),
                        ),
                      ),
                  ],
                ),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                child: isRdGrouped && _expanded
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var gi = 0;
                              gi < visibleProjectGroups.length;
                              gi++) ...[
                            _projectGroupHeader(
                              name: visibleProjectGroups[gi].key,
                              rows: visibleProjectGroups[gi].value,
                              topPadding: gi == 0 ? 2 : 10,
                              text: text,
                              muted: muted,
                              accent: accent,
                              soft: soft,
                            ),
                            for (var ri = 0;
                                ri < visibleProjectGroups[gi].value.length;
                                ri++) ...[
                              if (ri > 0)
                                Divider(
                                  height: 1,
                                  thickness: 0.5,
                                  color: border.withValues(alpha: 0.65),
                                ),
                              _finalPersonRow(
                                visibleProjectGroups[gi].value[ri],
                                text,
                                muted,
                                accent,
                                soft,
                              ),
                            ],
                          ],
                        ],
                      )
                    : Column(
                        children: [
                          for (var i = 0;
                              i <
                                  (_expanded
                                          ? rows
                                          : finalStyle
                                          ? const <Map<String, dynamic>>[]
                                          : rows.take(5).toList())
                                      .length;
                              i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                thickness: 0.5,
                                color: border.withValues(alpha: 0.65),
                              ),
                            Builder(
                              builder: (context) {
                                final visibleRows = _expanded
                                    ? rows
                                    : finalStyle
                                    ? const <Map<String, dynamic>>[]
                                    : rows.take(5).toList();
                                final row = visibleRows[i];
                                if (finalStyle) {
                                  return _finalPersonRow(
                                    row,
                                    text,
                                    muted,
                                    accent,
                                    soft,
                                    readOnly: readOnlySummary,
                                  );
                                }
                                return Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => openHrPerformanceRecord(
                                      context,
                                      widget.session,
                                      int.tryParse('${row['id']}') ?? 0,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                        vertical: 8,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '${row['name']} · ${row['department'] ?? ''}',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: DunesTypography.sans(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: text,
                                                  ),
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  p['hasScores'] == true &&
                                                          const [
                                                            'result',
                                                            'interview',
                                                            'archived',
                                                          ].contains(
                                                            row['stage'],
                                                          ) &&
                                                          row['total'] != null
                                                      ? '${row['total']} 分 · ${row['grade'] ?? '—'} · 系数 ${row['coefficient'] ?? '—'}'
                                                      : hrPerformanceStageLabels['${row['stage']}'] ??
                                                            '考核中',
                                                  style: DunesTypography.sans(
                                                    fontSize: 11.5,
                                                    color: muted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            '查看',
                                            style: DunesTypography.sans(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: accent,
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 16,
                                            color: accent,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
              ),
            ),
            if (!finalStyle && rows.length > 5)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  textStyle: DunesTypography.sans(fontSize: 12),
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() => _expanded = !_expanded);
                  if (_expanded && departmentFinal) _refreshFinalRows();
                },
                child: Text(_expanded ? '收起人员' : '展开全部 ${rows.length} 人'),
              ),
            if (readOnlySummary && rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: border),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _expanded = !_expanded);
                  },
                  child: Text(_expanded ? '收起人员' : '展开人员（${rows.length}）'),
                ),
              ),
            if (departmentFinal && rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: accent,
                          side: BorderSide(
                            color: accent.withValues(alpha: 0.35),
                          ),
                          minimumSize: const Size(0, 34),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          textStyle: DunesTypography.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() => _expanded = !_expanded);
                          if (_expanded) _refreshFinalRows();
                        },
                        icon: Icon(
                          _expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 16,
                        ),
                        label: Text(
                          _expanded ? '收起人员' : '展开人员（${rows.length}）',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: accent.withValues(
                            alpha: 0.35,
                          ),
                          disabledForegroundColor: Colors.white70,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          minimumSize: const Size(0, 34),
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          textStyle: DunesTypography.sans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: _loadingFinal
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                _openDepartmentFinal(rows);
                              },
                        icon: const Icon(Icons.verified_rounded, size: 15),
                        label: const Text('部门确认'),
                      ),
                    ),
                  ],
                ),
              ),
            if (p['createdAt'] != null)
              Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 12, 10),
                decoration: BoxDecoration(
                  color: subtleBg.withValues(alpha: 0.55),
                  border: Border(
                    top: BorderSide(
                      color: border.withValues(alpha: 0.5),
                      width: 0.5,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        departmentFinal && _loadedFinal
                            ? '发送于 ${hrDate(p['createdAt'])} · 人员状态已刷新'
                            : '发送于 ${hrDate(p['createdAt'])} · 发送时快照',
                        style: DunesTypography.sans(fontSize: 11, color: muted),
                      ),
                    ),
                    if (departmentFinal)
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: _loadingFinal ? null : _refreshFinalRows,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_loadingFinal)
                                SizedBox(
                                  width: 11,
                                  height: 11,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.6,
                                    color: accent,
                                  ),
                                )
                              else
                                Icon(
                                  Icons.refresh_rounded,
                                  size: 13,
                                  color: accent,
                                ),
                              const SizedBox(width: 3),
                              Text(
                                '刷新',
                                style: DunesTypography.sans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _projectGroupChip({
    required String label,
    required bool selected,
    required Color accent,
    required Color subtleBg,
    required Color text,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3.5),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : subtleBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.45)
                : Colors.transparent,
            width: 0.7,
          ),
        ),
        child: Text(
          label,
          style: DunesTypography.sans(
            fontSize: 10.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? accent : text,
          ),
        ),
      ),
    );
  }

  Widget _projectGroupHeader({
    required String name,
    required List<Map<String, dynamic>> rows,
    required double topPadding,
    required Color text,
    required Color muted,
    required Color accent,
    required Color soft,
  }) {
    final avg = _groupAverageCoefficient(rows);
    return Padding(
      padding: EdgeInsets.fromLTRB(0, topPadding, 0, 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: soft.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 11,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DunesTypography.sans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: text,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${rows.length} 人',
              style: DunesTypography.sans(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            ),
            if (avg != null) ...[
              const Spacer(),
              Text(
                '均值 ${avg.toStringAsFixed(2)}',
                style: DunesTypography.sans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _finalPersonRow(
    Map<String, dynamic> row,
    Color text,
    Color muted,
    Color accent,
    Color soft, {
    bool readOnly = false,
  }) {
    final id = int.tryParse('${row['id']}') ?? 0;
    final current = _currentFinalRows[id];
    final total = _loadedFinal && current != null
        ? current.snapshot['total']
        : row['total'];
    final grade = _loadedFinal && current != null
        ? current.snapshot['grade']
        : row['grade'];
    final rawCoef = _loadedFinal && current != null
        ? (current.snapshot['coefficient'] ?? row['coefficient'])
        : row['coefficient'];
    final coefVal = rawCoef is num
        ? rawCoef.toDouble()
        : double.tryParse('${rawCoef ?? ''}');
    final coefNotOne = coefVal != null && (coefVal - 1.0).abs() > 0.0001;
    final coefHigh = coefVal != null && coefVal > 1.0;
    final canReject =
        id > 0 &&
        !_loadingFinal &&
        (!_loadedFinal || (current?.actions.contains('reject_final') ?? false));
    final name = '${row['name'] ?? ''}'.trim();
    final userId = int.tryParse('${row['userId'] ?? current?.userId ?? ''}');
    final contact = (userId != null ? _orgPeople[userId] : null) ??
        _orgPeopleByName[name];
    final position =
        '${row['position'] ?? row['positionName'] ?? current?.position ?? contact?.title ?? ''}'
            .trim();
    final isHead = _isDepartmentHeadRow(row, current: current, contact: contact);
    final initial = name.isEmpty ? '?' : name.substring(0, 1);
    final danger = DunesColors.resolve(context, const Color(0xFFD9383A));
    final highTone = DunesColors.resolve(context, const Color(0xFFD97706));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          ImUserAvatar(
            initial: initial,
            seed: userId ?? id,
            size: 28,
            borderRadius: 8,
            avatarPreset: contact?.avatarPreset ??
                (row['avatarPreset'] as String?),
            avatarObjectKey: contact?.avatarObjectKey ??
                (row['avatarObjectKey'] as String?),
            avatarUrl: row['avatarUrl'] as String?,
            avatarService: _avatars,
            fallbackBackground: soft,
            fallbackForeground: accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        position.isNotEmpty ? '$name · $position' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: text,
                        ),
                      ),
                    ),
                    if (isHead) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '负责人',
                          style: DunesTypography.sans(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3.5),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: soft,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '${total ?? '—'} 分',
                        style: DunesTypography.sans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ),
                    if (grade != null && '$grade'.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5.5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1F9D76).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '$grade',
                          style: DunesTypography.sans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1A8463),
                          ),
                        ),
                      ),
                    if (rawCoef != null)
                      coefNotOne
                          ? Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: (coefHigh ? highTone : danger)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '系数 $rawCoef',
                                style: DunesTypography.sans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: coefHigh ? highTone : danger,
                                ),
                              ),
                            )
                          : Text(
                              '系数 $rawCoef',
                              style: DunesTypography.sans(
                                fontSize: 10.5,
                                color: muted,
                              ),
                            ),
                  ],
                ),
              ],
            ),
          ),
          if (!readOnly) ...[
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: canReject
                  ? () {
                      HapticFeedback.selectionClick();
                      _rejectFinal(id);
                    }
                  : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: canReject
                      ? danger.withValues(alpha: 0.08)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  '驳回',
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: canReject ? danger : muted.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: _isPreview
                  ? () => showDunesToast(context, '这是样式预览，不打开真实考核表')
                  : id > 0
                  ? () {
                      HapticFeedback.selectionClick();
                      openHrPerformanceRecord(context, widget.session, id);
                    }
                  : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  '查看',
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _noticeCard(Map<String, dynamic> payload) {
    final title = '${payload['title'] ?? '$hrPerformanceTitle提醒'}';
    final body = '${payload['body'] ?? ''}'.trim();
    const reasonMarker = '\n督办内容：';
    final reasonAt = body.indexOf(reasonMarker);
    final structuredUrge =
        title == '人事绩效督办' &&
        body.startsWith('考核：') &&
        body.contains('\n发送时节点：') &&
        reasonAt >= 0;
    final urgeContext = structuredUrge ? body.substring(0, reasonAt) : '';
    final urgeReason = structuredUrge
        ? body.substring(reasonAt + reasonMarker.length).trim()
        : '';
    final recordId = int.tryParse('${payload['recordId']}') ?? 0;
    final transition = RegExp(
      r'^(\d{4}-\d{2}) · (.+)：当前节点 (.+)，请进入人事绩效查看。$',
    ).firstMatch(body);
    if (transition != null) {
      return _transitionCard(transition, recordId);
    }
    final surface = DunesColors.resolve(
      context,
      DunesColors.imSurface,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final text = DunesColors.resolve(context, DunesColors.text);
    final text2 = DunesColors.resolve(context, DunesColors.text2);
    final text3 = DunesColors.resolve(context, DunesColors.text3);
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final caption = widget.caption?.trim() ?? '';
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.brandPurpleSoft,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.fact_check_outlined, size: 16, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    title,
                    style: TextStyle(
                      color: text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
              if (caption.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 5, right: 4),
                  child: Text(
                    caption,
                    style: TextStyle(color: text3, fontSize: 11),
                  ),
                ),
            ],
          ),
          if (structuredUrge)
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 7, 8, 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    urgeContext,
                    style: DunesTypography.sans(
                      fontSize: 12,
                      color: text2,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: DunesColors.resolve(
                        context,
                        DunesColors.brandPurpleSoft,
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '督办内容',
                          style: DunesTypography.sans(
                            fontSize: 11,
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          urgeReason,
                          style: DunesTypography.sans(
                            fontSize: 12.5,
                            color: text,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else if (body.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(36, 6, 8, 0),
              child: Text(
                body,
                style: TextStyle(color: text2, fontSize: 13, height: 1.45),
              ),
            ),
          if (recordId > 0)
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: accent,
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      textStyle: DunesTypography.sans(fontSize: 12),
                    ),
                    onPressed: () => openHrPerformanceRecord(
                      context,
                      widget.session,
                      recordId,
                    ),
                    child: const Text('查看考核表'),
                  ),
                ],
              ),
            )
          else
            const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _transitionCard(RegExpMatch transition, int recordId) {
    final surface = DunesColors.resolve(
      context,
      DunesColors.imSurface,
      role: DunesColorRole.surface,
    );
    final border = DunesColors.resolve(
      context,
      DunesColors.borderSoft,
      role: DunesColorRole.border,
    );
    final soft = DunesColors.resolve(
      context,
      DunesColors.brandPurpleSoft,
      role: DunesColorRole.surface,
    );
    final text = DunesColors.resolve(context, DunesColors.text);
    final muted = DunesColors.resolve(context, DunesColors.text2);
    final accent = DunesColors.resolve(context, DunesColors.brandPurple);
    final caption = widget.caption?.trim() ?? '';
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: soft,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      Icons.fact_check_outlined,
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      '绩效考核待办',
                      style: DunesTypography.sans(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: text,
                      ),
                    ),
                  ),
                  if (caption.isNotEmpty)
                    Text(caption, style: TextStyle(fontSize: 11, color: muted)),
                ],
              ),
              const SizedBox(height: 13),
              Text(
                '${transition.group(2)} · ${transition.group(1)} 考核',
                style: DunesTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '发送时节点：${transition.group(3)}',
                style: DunesTypography.sans(fontSize: 12, color: muted),
              ),
              const SizedBox(height: 10),
              Container(height: 1, color: border),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '当前进度请查看考核表',
                      style: DunesTypography.sans(fontSize: 11, color: muted),
                    ),
                  ),
                  if (recordId > 0)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: accent,
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 36),
                        textStyle: DunesTypography.sans(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () => openHrPerformanceRecord(
                        context,
                        widget.session,
                        recordId,
                        initialAction: switch (transition.group(3)) {
                          '自评' => 'submit_self',
                          '主管初评' => 'submit_review',
                          _ => null,
                        },
                      ),
                      child: const Text('查看考核表'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
