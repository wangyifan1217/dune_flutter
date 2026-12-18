import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/dunes_month_picker.dart';
import '../../core/util/friendly_error.dart';
import '../auth/auth_session.dart';
import '../hr_performance/hr_performance_service.dart';
import '../hr_performance/hr_performance_sheet.dart';
import '../hr_performance/hr_performance_overlay.dart';
import '../kpi/kpi_metric_list.dart';
import '../kpi/kpi_formal_corrections.dart';
import '../shell/dunes_toast.dart';
import 'work_profile_controls.dart';
import 'work_profile_kpi.dart';

const _perfAccent = Color(0xFF8C5A91);

String formatKpiAdj(double v) {
  final body = v.abs() == v.roundToDouble()
      ? v.abs().toInt().toString()
      : v.abs().toStringAsFixed(2);
  if (v > 0) return '+$body';
  if (v < 0) return '-$body';
  return '0';
}

String formatKpiMonth(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

String formatKpiMonthLabel(DateTime d) => '${d.year}年${d.month}月';

DateTime kpiMonthStart(DateTime d) => DateTime(d.year, d.month);

DateTime kpiDefaultScoreMonth(DateTime now) =>
    DateTime(now.year, now.month - 1);

DateTime kpiShiftMonth(DateTime d, int delta) =>
    DateTime(d.year, d.month + delta);

DateTime parseKpiMonth(String raw, DateTime fallback) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(raw.trim());
  if (match == null) return kpiMonthStart(fallback);
  return DateTime(int.parse(match.group(1)!), int.parse(match.group(2)!));
}

/// 绩效发展：按灯塔数据规则查看切片与得分等级。
/// 能源「回款」「折扣（分省）」由业务本人在本页填写。
/// 默认上一自然月（与工作台月度绩效考评、灯塔月报一致），可自选月份；
/// 未注入 [score] 时请求 `/kpi/my-score`。
class NativeWorkProfilePerfPage extends StatefulWidget {
  const NativeWorkProfilePerfPage({
    super.key,
    required this.session,
    required this.onBack,
    this.embedded = false,
    this.showPublishedHr = false,
    this.score,
    this.initialMonth,
    this.now,
    this.loadScore,
    this.loadHrRecords,
    this.ackScore,
    this.submitAppeal,
    this.listMyAppeals,
    this.saveDiscount,
    this.savePayment,
  });

  final AuthSession session;
  final VoidCallback onBack;
  final bool embedded;
  final bool showPublishedHr;
  final WorkProfileKpiScore? score;
  final DateTime? initialMonth;
  final DateTime? now;
  final Future<WorkProfileKpiScore> Function(String month)? loadScore;
  final Future<List<HrPerformanceRecord>> Function(String month)? loadHrRecords;
  final Future<WorkProfileKpiScore> Function(String month)? ackScore;
  final Future<KpiAppeal> Function(String month, String comment)? submitAppeal;
  final Future<List<KpiAppeal>> Function(String month)? listMyAppeals;
  final Future<WorkProfileKpiScore> Function({
    required String month,
    required int taskId,
    double? points,
    bool clear,
  })?
  saveDiscount;
  final Future<WorkProfileKpiScore> Function({
    required String month,
    required int taskId,
    double? points,
    bool clear,
  })?
  savePayment;

  @override
  State<NativeWorkProfilePerfPage> createState() =>
      _NativeWorkProfilePerfPageState();
}

class _NativeWorkProfilePerfPageState extends State<NativeWorkProfilePerfPage> {
  late DateTime _month;
  WorkProfileKpiScore? _score;
  HrPerformanceRecord? _hrResult;
  bool _loading = true;
  Object? _error;
  int _loadGen = 0;
  List<KpiAppeal> _appeals = const [];
  int _savingScoreTaskId = 0;

  DateTime get _clock => widget.now ?? DateTime.now();
  DateTime get _currentMonth => kpiMonthStart(_clock);
  DateTime get _earliestMonth => DateTime(_currentMonth.year - 3, 1);

  @override
  void initState() {
    super.initState();
    final injected = widget.score?.month ?? '';
    _month = injected.isNotEmpty
        ? parseKpiMonth(injected, _currentMonth)
        : kpiMonthStart(widget.initialMonth ?? kpiDefaultScoreMonth(_clock));
    _score = widget.score;
    if (widget.score != null) {
      _loading = false;
    } else {
      unawaited(_load());
    }
    if (!widget.showPublishedHr) unawaited(_refreshAppeals());
  }

  Future<void> _load() async {
    if (widget.score != null) {
      setState(() {});
      return;
    }
    final gen = ++_loadGen;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final month = formatKpiMonth(_month);
      if (widget.showPublishedHr) {
        final records = widget.loadHrRecords != null
            ? await widget.loadHrRecords!(month)
            : await HrPerformanceService(widget.session).records(month, 'mine');
        final published = records
            .where((r) => r.userId == widget.session.userId && r.released)
            .toList();
        if (!mounted || gen != _loadGen) return;
        if (published.isNotEmpty) {
          setState(() {
            _hrResult = published.first;
            _score = null;
            _appeals = const [];
            _loading = false;
          });
          return;
        }
      }
      final score = widget.loadScore != null
          ? await widget.loadScore!(month)
          : await WorkProfileKpiService(session: widget.session)
                .fetchMyScore(month: month);
      final appeals = await _fetchAppeals(month);
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _hrResult = null;
        _score =
            widget.showPublishedHr &&
                (score.me == null ||
                    score.me!.publishedAt.trim().isEmpty ||
                    score.me!.needsPublish)
            ? null
            : score;
        _appeals = appeals;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _error = e;
        _hrResult = null;
        _score = null;
        _loading = false;
      });
    }
  }

  Future<List<KpiAppeal>> _fetchAppeals(String month) async {
    try {
      if (widget.listMyAppeals != null) {
        return await widget.listMyAppeals!(month);
      }
      if (widget.score != null) return const [];
      return await WorkProfileKpiService(session: widget.session)
          .listMyAppeals(month: month);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _refreshAppeals() async {
    final appeals = await _fetchAppeals(formatKpiMonth(_month));
    if (!mounted) return;
    setState(() => _appeals = appeals);
  }

  Future<void> _pickMonth() async {
    final picked = await showDunesMonthPicker(
      context: context,
      initialMonth: _month,
      firstMonth: _earliestMonth,
      lastMonth: _currentMonth,
      title: '选择月份',
    );
    if (picked == null || !mounted) return;
    setState(() => _month = kpiMonthStart(picked));
    unawaited(_load());
  }

  void _shiftMonth(int delta) {
    final next = kpiShiftMonth(_month, delta);
    if (next.isBefore(_earliestMonth) || next.isAfter(_currentMonth)) return;
    setState(() => _month = next);
    unawaited(_load());
  }

  Future<void> _ack() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认本月绩效？'),
        content: const Text('确认后表示已知悉并接受本月量表结果。改分后需重新确认。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('work-profile-perf-ack-ok'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final month = formatKpiMonth(_month);
      final score = widget.ackScore != null
          ? await widget.ackScore!(month)
          : await WorkProfileKpiService(session: widget.session)
                .ackRubricScore(month: month);
      if (!mounted) return;
      setState(() => _score = score);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  Future<void> _openAppeal() async {
    final person = _score?.me;
    if (person == null) return;
    final isRubric = person.isRubric;
    final tasks = [for (final category in person.categories) ...category.tasks];
    final draft = await showDialog<_KpiAppealDraft>(
      context: context,
      builder: (ctx) => _KpiAppealDialog(isRubric: isRubric, tasks: tasks),
    );
    if (draft == null || !mounted) return;
    try {
      final month = formatKpiMonth(_month);
      final saved = widget.submitAppeal != null
          ? await widget.submitAppeal!(month, draft.comment)
          : await WorkProfileKpiService(session: widget.session).submitAppeal(
              month: month,
              comment: draft.comment,
              subjectTaskId: draft.taskId,
              expectedChange: draft.expectedChange,
            );
      if (!mounted) return;
      setState(() => _appeals = [saved, ..._appeals]);
      showDunesToast(context, '已提交');
    } catch (e) {
      if (!mounted) return;
      showDunesToast(
        context,
        friendlyErrorText(e, fallback: '申诉失败'),
        kind: DunesToastKind.error,
      );
    }
  }

  Future<void> _saveSelfScore(
    String metricKey,
    int taskId,
    double? points, {
    required bool clear,
  }) async {
    if (_savingScoreTaskId != 0) return;
    final month = formatKpiMonth(_month);
    final gen = _loadGen;
    final payment = metricKey == 'payment';
    final label = payment ? '回款分数' : '分省折扣';
    setState(() => _savingScoreTaskId = taskId);
    try {
      final save = payment ? widget.savePayment : widget.saveDiscount;
      final service = WorkProfileKpiService(session: widget.session);
      final score =
          await (save ??
              (payment ? service.saveMyPayment : service.saveMyDiscount))(
            month: month,
            taskId: taskId,
            points: points,
            clear: clear,
          );
      if (!mounted) return;
      setState(() {
        if (formatKpiMonth(_month) == month && gen == _loadGen) {
          _score = score;
        }
        _savingScoreTaskId = 0;
      });
      showDunesToast(context, clear ? '已清空$label' : '$label已保存');
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingScoreTaskId = 0);
      showDunesToast(
        context,
        friendlyErrorText(e, fallback: '保存失败'),
        kind: DunesToastKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final person = _loading || _error != null ? null : _score?.me;
    final hrResult = _loading || _error != null ? null : _hrResult;
    final canPrev = !_month.isAtSameMomentAs(_earliestMonth);
    final canNext = _month.isBefore(_currentMonth);
    final hasScore =
        person != null &&
        (person.categories.isNotEmpty || !person.omitsScore);
    final empty = !hasScore;
    return ColoredBox(
      key: ValueKey<int>(widget.session.userId),
      color: DunesColors.resolve(
        context,
        const Color(0xFFF8F5FC),
        role: DunesColorRole.surface,
      ),
      child: SafeArea(
        top: !widget.embedded,
        bottom: false,
        child: Column(
          children: [
            if (!widget.embedded)
              _Header(
                onBack: widget.onBack,
                onAppeal: hasScore ? () => unawaited(_openAppeal()) : null,
                appealed: _appeals.any((a) => a.isOpen),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: WorkProfileMonthBar(
                          label: formatKpiMonthLabel(_month),
                          canPrev: canPrev,
                          canNext: canNext,
                          onPrev: () => _shiftMonth(-1),
                          onNext: () => _shiftMonth(1),
                          onPick: _pickMonth,
                          monthKey: const Key('work-profile-perf-month'),
                          prevKey: const Key('work-profile-perf-month-prev'),
                          nextKey: const Key('work-profile-perf-month-next'),
                        ),
                      ),
                      if (widget.embedded && hasScore) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () => unawaited(_openAppeal()),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: DunesColors.resolve(
                              context,
                              _perfAccent,
                            ),
                            side: BorderSide(
                              color: DunesColors.resolve(
                                context,
                                _perfAccent,
                              ).withValues(alpha: 0.35),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(
                            Icons.rate_review_outlined,
                            size: 14,
                          ),
                          label: Text(
                            _appeals.any((a) => a.isOpen) ? '查看申诉' : '申诉',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (hrResult == null &&
                      !_loading &&
                      _error == null &&
                      person != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: const Key('kpi-formal-corrections'),
                        onPressed: () => showKpiFormalCorrections(
                          context,
                          widget.session,
                          month: formatKpiMonth(_month),
                          person: person,
                        ),
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('绩效更正与审批'),
                      ),
                    ),
                  if (person?.formalCorrection.isNotEmpty == true)
                    Text(
                      '正式结果已按审批更正：${person!.formalCorrection}。下方指标保留发布时的明细。',
                    ),
                  const SizedBox(height: 12),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    _ErrorCard(onRetry: () => unawaited(_load()))
                  else if (hrResult != null) ...[
                    _PublishedHrSummary(
                      record: hrResult,
                      session: widget.session,
                    ),
                    const SizedBox(height: 12),
                    HrAssessmentSheet(
                      lines: hrResult.lines,
                      bonuses: hrResult.bonuses,
                      finalTotal: hrResult.snapshot['total'] as num?,
                      scoresVisible: true,
                      month: formatKpiMonthLabel(_month),
                      name: hrResult.name,
                      supervisor:
                          '${hrResult.snapshot['directSupervisorName'] ?? ''}',
                    ),
                  ] else if (empty)
                    _EmptyCard(publishedOnly: widget.showPublishedHr)
                  else ...[
                    _SummaryCard(person: person),
                    if (person.isAcked) ...[
                      const SizedBox(height: 8),
                      Text(
                        '已确认 ${formatKpiAckedAt(person.ackedAt)}',
                        key: const Key('work-profile-perf-acked'),
                        style: DunesTypography.sans(
                          fontSize: 13,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text2,
                          ),
                          context: context,
                        ),
                      ),
                    ],
                    if (person.canAck) ...[
                      const SizedBox(height: 10),
                      FilledButton(
                        key: const Key('work-profile-perf-ack'),
                        onPressed: _loading ? null : () => unawaited(_ack()),
                        style: FilledButton.styleFrom(
                          backgroundColor: _perfAccent,
                        ),
                        child: const Text('确认本月绩效'),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (person.categories.isEmpty && !person.isRubric)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: DunesColors.resolve(
                            context,
                            Colors.white,
                            role: DunesColorRole.surface,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '本月暂无灯塔业务绩效数据，绩效按 0 分（不合格，系数 0）计算。',
                          style: DunesTypography.sans(
                            fontSize: 13,
                            color: DunesColors.resolve(
                              context,
                              DunesColors.text2,
                            ),
                            context: context,
                          ),
                        ),
                      )
                    else if (hasScore)
                      for (final cat in person.categories) ...[
                        _CategoryBlock(
                          key: ValueKey(
                            '${formatKpiMonth(_month)}-${cat.category}',
                          ),
                          category: cat,
                          savingTaskId: _savingScoreTaskId,
                          onSaveScore: _saveSelfScore,
                        ),
                        const SizedBox(height: 14),
                      ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PublishedHrSummary extends StatelessWidget {
  const _PublishedHrSummary({required this.record, required this.session});
  final HrPerformanceRecord record;
  final AuthSession session;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '已发布绩效考核',
            style: DunesTypography.sans(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '总分 ${record.snapshot['total'] ?? '—'}  ·  等级 ${record.snapshot['grade'] ?? '—'}  ·  系数 ${record.snapshot['coefficient'] ?? '—'}',
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () =>
                  openHrPerformanceRecord(context, session, record.id),
              child: const Text('查看考核详情'),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack, this.onAppeal, this.appealed = false});

  final VoidCallback onBack;
  final VoidCallback? onAppeal;
  final bool appealed;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: DunesColors.resolveNullable(
          context,
          Color(0xFFFCFAFF),
          role: DunesColorRole.surface,
        ),
        border: Border(
          bottom: BorderSide(
            color: DunesColors.resolve(
              context,
              Color(0xFFE7DFF0),
              role: DunesColorRole.border,
            ),
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
            color: DunesColors.resolve(context, const Color(0xFF4A3866)),
          ),
          Expanded(
            child: Text(
              '已发布绩效',
              style: DunesTypography.sans(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: DunesColors.resolve(context, const Color(0xFF312249)),
                context: context,
              ),
            ),
          ),
          if (onAppeal != null)
            TextButton(
              key: const Key('work-profile-perf-appeal'),
              onPressed: onAppeal,
              child: Text(
                appealed ? '已申诉' : '绩效申诉',
                style: DunesTypography.sans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _perfAccent,
                  context: context,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _KpiAppealDraft {
  const _KpiAppealDraft({
    required this.taskId,
    required this.comment,
    required this.expectedChange,
  });

  final int taskId;
  final String comment;
  final String expectedChange;
}

class _KpiAppealDialog extends StatefulWidget {
  const _KpiAppealDialog({required this.isRubric, required this.tasks});

  final bool isRubric;
  final List<WorkProfileKpiTask> tasks;

  @override
  State<_KpiAppealDialog> createState() => _KpiAppealDialogState();
}

class _KpiAppealDialogState extends State<_KpiAppealDialog> {
  late final TextEditingController _controller;
  late final TextEditingController _expectedController;
  int _taskId = 0;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _expectedController = TextEditingController();
    if (widget.tasks.isNotEmpty) _taskId = widget.tasks.first.taskId;
  }

  @override
  void dispose() {
    _controller.dispose();
    _expectedController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(kpiAppealTitle(isRubric: widget.isRubric)),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<int>(
              key: const Key('work-profile-perf-appeal-subject'),
              initialValue: _taskId == 0 ? null : _taskId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '申诉指标'),
              items: [
                for (final task in widget.tasks)
                  DropdownMenuItem(
                    value: task.taskId,
                    child: Text(
                      [
                        task.taskName,
                        if (task.province.trim().isNotEmpty) task.province,
                      ].join(' · '),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _taskId = value ?? 0),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('work-profile-perf-appeal-expected'),
              controller: _expectedController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '期望修正为',
                hintText: '例如：湖南满减券应计入本月营收和利润',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('work-profile-perf-appeal-comment'),
              controller: _controller,
              maxLines: 4,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: '申诉理由',
                hintText: '写清数据来源和判断依据',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('work-profile-perf-appeal-ok'),
          onPressed: _taskId == 0
              ? null
              : () => Navigator.pop(
                  context,
                  _KpiAppealDraft(
                    taskId: _taskId,
                    comment: _controller.text.trim(),
                    expectedChange: _expectedController.text.trim(),
                  ),
                ),
          child: const Text('提交'),
        ),
      ],
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Column(
          children: [
            Text(
              '加载失败，请稍后重试',
              key: const Key('work-profile-perf-error'),
              style: DunesTypography.sans(
                fontSize: 14,
                color: DunesColors.resolve(context, DunesColors.text3),
                context: context,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onRetry,
              child: Text(
                '重试',
                style: DunesTypography.sans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, DunesColors.coral),
                  context: context,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.person});

  final WorkProfileKpiPerson person;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('work-profile-perf-summary'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFEEF4FF),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              Text(
                person.isRubric
                    ? '量表 ${person.mainScore.toStringAsFixed(2)}'
                    : '主营 ${person.mainScore.toStringAsFixed(2)}',
                style: DunesTypography.sans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: DunesColors.resolve(context, const Color(0xFF312249)),
                  context: context,
                ),
              ),
              _GradeChip(grade: person.resolvedGrade),
              if (person.bonus != 0)
                Text(
                  '加减分 ${formatKpiAdj(person.bonus)}',
                  style: DunesTypography.sans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFFB07A2B),
                    ),
                    context: context,
                  ),
                ),
              if (!person.isRubric && person.categories.isNotEmpty) ...[
                Text(
                  '运营商权重 ${person.telecomWeight.toStringAsFixed(4)}${person.categoryWeightManual ? '（手工）' : ''}',
                  style: DunesTypography.sans(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text2),
                    context: context,
                  ),
                ),
                Text(
                  '能源权重 ${person.energyWeight.toStringAsFixed(4)}${person.categoryWeightManual ? '（手工）' : ''}',
                  style: DunesTypography.sans(
                    fontSize: 12,
                    color: DunesColors.resolve(context, DunesColors.text2),
                    context: context,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({this.publishedOnly = false});
  final bool publishedOnly;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Text(
          publishedOnly ? '该月暂无已发布绩效' : '本月暂无对应的灯塔数据规则',
          key: const Key('work-profile-perf-empty'),
          style: DunesTypography.sans(
            fontSize: 14,
            color: DunesColors.resolve(context, DunesColors.text3),
            context: context,
          ),
        ),
      ),
    );
  }
}

class _CategoryBlock extends StatelessWidget {
  const _CategoryBlock({
    super.key,
    required this.category,
    required this.onSaveScore,
    required this.savingTaskId,
  });

  final WorkProfileKpiCategory category;
  final int savingTaskId;
  final Future<void> Function(
    String metricKey,
    int taskId,
    double? points, {
    required bool clear,
  })
  onSaveScore;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE6DCF0),
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            category.category == 'rd' || category.category == 'office'
                ? '${category.categoryLabel}（${category.tasks.length}项）'
                : '${category.categoryLabel}（${category.tasks.length}条规则）',
            style: DunesTypography.sans(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, const Color(0xFF312249)),
              context: context,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            category.category == 'rd' || category.category == 'office'
                ? '量表得分 ${category.score.toStringAsFixed(2)}'
                : '板块得分 ${category.score.toStringAsFixed(2)} · 权重 ${category.categoryWeight.toStringAsFixed(4)}',
            style: DunesTypography.sans(
              fontSize: 12,
              color: DunesColors.resolve(context, DunesColors.text3),
              context: context,
            ),
          ),
          const SizedBox(height: 8),
          for (final task in category.tasks)
            _TaskRow(
              task: task,
              saving: savingTaskId != 0,
              onSaveScore: onSaveScore,
            ),
        ],
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.task,
    required this.saving,
    required this.onSaveScore,
  });

  final WorkProfileKpiTask task;
  final bool saving;
  final Future<void> Function(
    String metricKey,
    int taskId,
    double? points, {
    required bool clear,
  })
  onSaveScore;

  @override
  Widget build(BuildContext context) {
    final bucket = task.bucketLabel.replaceAll('板块', '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: DunesColors.resolve(
            context,
            const Color(0xFFF8F5FC),
            role: DunesColorRole.surface,
          ),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: DunesColors.resolve(
              context,
              const Color(0xFFE6DCF0),
              role: DunesColorRole.border,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kpiLighthouseSliceTitle(task),
                        style: DunesTypography.sans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(context, DunesColors.text),
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        kpiLighthouseSliceSubtitle(task),
                        style: DunesTypography.sans(
                          fontSize: 12,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
                if (bucket.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: DunesColors.resolve(
                          context,
                          Colors.white,
                          role: DunesColorRole.surface,
                        ),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        bucket,
                        style: DunesTypography.sans(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                          context: context,
                        ),
                      ),
                    ),
                  ),
                Text(
                  task.isRubric
                      ? '${task.taskTotal.toStringAsFixed(1)} / ${task.weightPct == task.weightPct.roundToDouble() ? task.weightPct.toStringAsFixed(0) : task.weightPct.toStringAsFixed(1)}'
                      : task.taskTotal.toStringAsFixed(1),
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: DunesColors.resolve(context, DunesColors.text),
                    context: context,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (!task.isRubric)
              Row(
                children: [
                  if (task.weightOverridden)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        '手工',
                        style: DunesTypography.sans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFFB07A2B),
                          ),
                          context: context,
                        ),
                      ),
                    ),
                  Text(
                    '权重 ${task.weightPct.toStringAsFixed(2)}%',
                    style: DunesTypography.sans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.coral),
                      context: context,
                    ),
                  ),
                ],
              ),
            if (!task.isRubric &&
                task.weightOverridden &&
                task.autoWeightPct != null)
              Text(
                '自动权重 ${task.autoWeightPct!.toStringAsFixed(2)}%',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, const Color(0xFFB07A2B)),
                  context: context,
                ),
              ),
            if (task.remark.isNotEmpty)
              Text(
                '备注 ${task.remark}',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, const Color(0xFFB07A2B)),
                  context: context,
                ),
              ),
            if (task.scoreAdjusted || task.scoreAdj != 0)
              Text(
                '加减分 ${formatKpiAdj(task.scoreAdj)}',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, const Color(0xFFB07A2B)),
                  context: context,
                ),
              ),
            if (!task.isRubric) ...[
              Text(
                '本月营收 ${kpiMoney(task.curRevenue)} · 上月 ${kpiMoney(task.prevRevenue)}',
                style: DunesTypography.sans(
                  fontSize: 12,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
              Text(
                task.scoreAdjusted && task.autoTaskTotal != null
                    ? '任务分 ${task.taskTotal.toStringAsFixed(1)}（自动 ${task.autoTaskTotal!.toStringAsFixed(1)}）'
                    : '任务分 ${task.taskTotal.toStringAsFixed(1)}',
                style: DunesTypography.sans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: DunesColors.resolve(context, DunesColors.text2),
                  context: context,
                ),
              ),
            ],
            const SizedBox(height: 6),
            // 收入/利润/用户的本月上月都在指标明细里，不再单独铺三行文字。
            KpiMetricList(metrics: task.metrics),
            for (final metric in task.metrics)
              if ((metric.key == 'discount' && !metric.discountLocked) ||
                  (metric.key == 'payment' && !metric.paymentLocked)) ...[
                const SizedBox(height: 8),
                _SelfScoreFill(
                  key: ValueKey('${task.taskId}-${metric.key}'),
                  taskId: task.taskId,
                  metric: metric,
                  busy: saving,
                  onSave: (points, {required clear}) => onSaveScore(
                    metric.key,
                    task.taskId,
                    points,
                    clear: clear,
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _SelfScoreFill extends StatefulWidget {
  const _SelfScoreFill({
    super.key,
    required this.taskId,
    required this.metric,
    required this.busy,
    required this.onSave,
  });

  final int taskId;
  final WorkProfileKpiMetric metric;
  final bool busy;
  final Future<void> Function(double? points, {required bool clear}) onSave;

  @override
  State<_SelfScoreFill> createState() => _SelfScoreFillState();
}

class _SelfScoreFillState extends State<_SelfScoreFill> {
  late final TextEditingController _controller;
  String? _error;

  String get _label => widget.metric.key == 'payment' ? '回款分数' : '分省折扣';

  double get _cap {
    if (widget.metric.maxPoints > 0) return widget.metric.maxPoints;
    if (widget.metric.weight > 0) return widget.metric.weight;
    return 20;
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _pointsText(widget.metric));
  }

  @override
  void didUpdateWidget(covariant _SelfScoreFill oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _pointsText(widget.metric);
    if (next != _pointsText(oldWidget.metric) && _controller.text != next) {
      _controller.text = next;
      _error = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static String _pointsText(WorkProfileKpiMetric metric) {
    final pts = metric.points;
    if (pts == null) return '';
    if (pts == pts.roundToDouble()) return pts.toInt().toString();
    return pts.toString();
  }

  Future<void> _submit({required bool clear}) async {
    if (widget.busy) return;
    if (clear) {
      setState(() => _error = null);
      await widget.onSave(null, clear: true);
      return;
    }
    final raw = _controller.text.trim();
    final parsed = double.tryParse(raw);
    if (parsed == null || !parsed.isFinite) {
      setState(() => _error = '请填写数字');
      return;
    }
    if (parsed < 0 || parsed > _cap) {
      setState(() => _error = '需在 0 到 ${_cap.toStringAsFixed(0)} 之间');
      return;
    }
    setState(() => _error = null);
    await widget.onSave(parsed, clear: false);
  }

  @override
  Widget build(BuildContext context) {
    final capLabel = _cap.toStringAsFixed(0);
    final filled = widget.metric.points != null;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$_label由本人填写，满分 $capLabel',
            style: DunesTypography.sans(
              fontSize: 11,
              color: DunesColors.resolve(context, const Color(0xFFB07A2B)),
              context: context,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: 96,
                child: TextField(
                  key: Key(
                    'work-profile-perf-${widget.metric.key}-${widget.taskId}',
                  ),
                  controller: _controller,
                  enabled: !widget.busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  style: DunesTypography.sans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    context: context,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '0–$capLabel',
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: Key(
                  'work-profile-perf-${widget.metric.key}-save-${widget.taskId}',
                ),
                onPressed: widget.busy
                    ? null
                    : () => unawaited(_submit(clear: false)),
                style: FilledButton.styleFrom(
                  backgroundColor: _perfAccent,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(widget.busy ? '保存中' : '保存'),
              ),
              if (filled) ...[
                const SizedBox(width: 4),
                TextButton(
                  key: Key(
                    'work-profile-perf-${widget.metric.key}-clear-${widget.taskId}',
                  ),
                  onPressed: widget.busy
                      ? null
                      : () => unawaited(_submit(clear: true)),
                  child: const Text('清空'),
                ),
              ],
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 4),
            Text(
              _error!,
              style: DunesTypography.sans(
                fontSize: 11,
                color: DunesColors.resolve(context, const Color(0xFFA5473C)),
                context: context,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GradeChip extends StatelessWidget {
  const _GradeChip({required this.grade});

  final KpiGrade grade;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('work-profile-perf-grade'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          const Color(0xFFEDE4F6),
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '${grade.label} · 系数 ${formatKpiCoefficient(grade.coefficient)}',
        style: DunesTypography.sans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: _perfAccent,
          context: context,
        ),
      ),
    );
  }
}
