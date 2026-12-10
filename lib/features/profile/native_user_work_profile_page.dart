import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../../core/widgets/dunes_month_picker.dart';
import '../auth/auth_session.dart';
import '../kb/native_kb_models.dart';
import '../kb/native_kb_service.dart';
import '../meeting/native_meeting_models.dart';
import '../meeting/native_meeting_service.dart';
import '../meeting/native_meeting_time.dart';
import '../tasks/task_api.dart';
import '../tasks/task_models.dart';
import '../workbench/native_avatar_sheet.dart';
import '../xflow/xflow_models.dart';
import '../xflow/xflow_service.dart';
import 'work_profile_controls.dart';
import 'work_profile_kpi.dart';
import 'work_profile_month.dart';
import 'work_profile_service.dart';

/// A local, replaceable view-model for the current user's work portrait.
///
/// Integrations can replace [modules] with service-backed states without
/// changing the page layout. The initial snapshot intentionally contains no
/// fabricated business values.
class UserWorkProfileSnapshot {
  const UserWorkProfileSnapshot({
    required this.modules,
    this.trend = const [],
    this.dimensions = const [],
    this.updatedAt = '',
  });

  final List<UserWorkProfileModule> modules;
  final List<WorkProfileTrendPoint> trend;
  final List<UserWorkProfileDimension> dimensions;
  final String updatedAt;

  factory UserWorkProfileSnapshot.connecting() {
    return UserWorkProfileSnapshot(
      modules: UserWorkProfileModuleType.values
          .where((type) => type != UserWorkProfileModuleType.benefits)
          .map(UserWorkProfileModule.connecting)
          .toList(growable: false),
    );
  }
}

class UserWorkProfileDimension {
  const UserWorkProfileDimension({
    required this.label,
    required this.value,
    required this.cap,
    required this.unit,
    required this.period,
  });

  final String label;
  final int? value;
  final int cap;
  final String unit;
  final String period;

  double get chartValue =>
      value == null ? 0 : clampWorkProfileRadarValue(value!, cap: cap);
}

enum UserWorkProfileModuleType {
  workRhythm('任务进展', Icons.task_alt_rounded, Color(0xFF7651B8)),
  collaboration('会议协作', Icons.groups_rounded, Color(0xFF9062B8)),
  knowledge('知识沉淀', Icons.auto_stories_rounded, Color(0xFF6F69BE)),
  business('审批与提案', Icons.fact_check_rounded, Color(0xFFB1689C)),
  performance('已发布绩效', Icons.fact_check_rounded, Color(0xFF8C5A91)),
  benefits('薪酬福利', Icons.volunteer_activism_rounded, Color(0xFF9A6B55));

  const UserWorkProfileModuleType(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;
}

enum UserWorkProfileModuleStatus { connecting, ready, unavailable }

class UserWorkProfileModule {
  const UserWorkProfileModule({
    required this.type,
    required this.status,
    this.summary = '',
    this.radarValue = 0,
    this.source = '',
    this.period = '',
  });

  final UserWorkProfileModuleType type;
  final UserWorkProfileModuleStatus status;
  final String summary;
  final String source;
  final String period;

  /// Relative activity for the radar chart, 0–1. Not a composite score.
  final double radarValue;

  factory UserWorkProfileModule.connecting(UserWorkProfileModuleType type) {
    return UserWorkProfileModule(
      type: type,
      status: UserWorkProfileModuleStatus.connecting,
    );
  }
}

double workProfileRadarValue({
  required UserWorkProfileModuleType type,
  required UserWorkProfileModuleStatus status,
  int count = 0,
  double score = 0,
}) {
  if (status != UserWorkProfileModuleStatus.ready) return 0;
  return switch (type) {
    UserWorkProfileModuleType.workRhythm => clampWorkProfileRadarValue(
      count,
      cap: 8,
    ),
    UserWorkProfileModuleType.collaboration => clampWorkProfileRadarValue(
      count,
      cap: 20,
    ),
    UserWorkProfileModuleType.knowledge => clampWorkProfileRadarValue(
      count,
      cap: 20,
    ),
    UserWorkProfileModuleType.business => clampWorkProfileRadarValue(
      count,
      cap: 6,
    ),
    UserWorkProfileModuleType.performance => clampWorkProfileRadarValue(
      score,
      cap: 100,
    ),
    UserWorkProfileModuleType.benefits => 0,
  };
}

String formatWorkProfileMonth(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}';

String formatWorkProfileMonthLabel(DateTime value) =>
    '${value.year}年${value.month}月';

DateTime workProfilePerformanceMonth(UserWorkProfileModule module) {
  final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(module.period.trim());
  if (match != null) {
    return DateTime(int.parse(match.group(1)!), int.parse(match.group(2)!));
  }
  final now = DateTime.now();
  return DateTime(now.year, now.month - 1);
}

Future<T?> _nullableWorkProfile<T>(Future<T> future) async {
  try {
    return await future;
  } catch (_) {
    return null;
  }
}

UserWorkProfileModule _unavailableWorkProfileModule(
  UserWorkProfileModuleType type,
) => UserWorkProfileModule(
  type: type,
  status: UserWorkProfileModuleStatus.unavailable,
  summary: '数据暂时无法加载',
  source: switch (type) {
    UserWorkProfileModuleType.workRhythm => '任务记录',
    UserWorkProfileModuleType.collaboration => '会议记录与纪要',
    UserWorkProfileModuleType.knowledge => '知识库',
    UserWorkProfileModuleType.business => '审批与提案记录',
    UserWorkProfileModuleType.performance => '已发布绩效记录',
    UserWorkProfileModuleType.benefits => '薪酬服务',
  },
);

/// Empty published performance stays openable. Only a failed profile load
/// uses the refresh action.
UserWorkProfileModule userWorkProfilePerformanceModule({
  required bool profileLoaded,
  required WorkProfileKpiScore? latestPerformance,
  required String summary,
  required String period,
  bool performanceUnavailable = false,
}) {
  final latest = latestPerformance;
  if (latest != null) {
    final me = latest.me;
    return UserWorkProfileModule(
      type: UserWorkProfileModuleType.performance,
      status: UserWorkProfileModuleStatus.ready,
      summary: me == null
          ? '${latest.month} 暂无已发布绩效'
          : '最近已发布 · ${latest.month} ${me.isRubric ? '量表' : '主营'} ${me.mainScore.toStringAsFixed(2)} · ${me.resolvedGrade.label}',
      source: '已发布绩效记录',
      period: latest.month,
    );
  }
  if (!profileLoaded || performanceUnavailable) {
    return const UserWorkProfileModule(
      type: UserWorkProfileModuleType.performance,
      status: UserWorkProfileModuleStatus.unavailable,
      summary: '绩效数据暂时无法加载',
      source: '已发布绩效记录',
    );
  }
  return UserWorkProfileModule(
    type: UserWorkProfileModuleType.performance,
    status: UserWorkProfileModuleStatus.ready,
    summary: summary.trim().isEmpty ? '暂无已发布绩效数据' : summary.trim(),
    source: '已发布绩效记录',
    period: period.trim(),
  );
}

bool _meetingInWorkProfileMonth(NativeMeetingSummary meeting, DateTime month) {
  final date =
      NativeMeetingTime.tryParse(meeting.meetingDate) ??
      NativeMeetingTime.tryParse(meeting.createdAt);
  return isSameWorkProfileMonth(date, month);
}

Future<UserWorkProfileSnapshot> loadUserWorkProfileSnapshot(
  AuthSession session,
  DateTime month,
) async {
  final monthText = formatWorkProfileMonth(month);
  final monthLabel = formatWorkProfileMonthLabel(month);
  final monthEnd = DateTime(month.year, month.month + 1, 0);
  final scoreFuture = _nullableWorkProfile(
    WorkProfileKpiService(session: session).fetchMyScore(month: monthText),
  );
  final taskFuture = _nullableWorkProfile(
    TaskApi(session).listTasks(
      scope: 'mine',
      dateFrom: month,
      dateTo: monthEnd,
      size: 100,
      maxPages: 5,
    ),
  );
  final kbFuture = _nullableWorkProfile(
    NativeKbService(session: session).fetchSummary(),
  );
  final meetingFuture = _nullableWorkProfile(
    NativeMeetingService(session: session).fetchList(page: 0, size: 100),
  );
  final initiatedFuture = _nullableWorkProfile(
    XflowService(session: session).fetchB14Initiated(),
  );
  final metaFuture = _nullableWorkProfile(
    WorkProfileService(session: session).fetchMe(month: monthText),
  );

  final results = await Future.wait<Object?>([
    scoreFuture,
    taskFuture,
    kbFuture,
    meetingFuture,
    initiatedFuture,
    metaFuture,
  ]);
  final score = results[0] as WorkProfileKpiScore?;
  final tasks = results[1] as List<TaskItem>?;
  final kb = results[2] as NativeKbSummary?;
  final meetings = results[3] as List<NativeMeetingSummary>?;
  final initiated = results[4] as List<XflowProposalItem>?;
  final meta = results[5] as Map<String, dynamic>?;
  final latestPerformanceMonth = '${meta?['latestPerformanceMonth'] ?? ''}'
      .trim();
  final latestPerformance =
      latestPerformanceMonth.isEmpty || meta?['latestPerformanceType'] == 'hr'
      ? null
      : await _nullableWorkProfile(
          WorkProfileKpiService(session: session)
              .fetchMyScore(month: latestPerformanceMonth),
        );
  final trend = (meta?['trend'] as List? ?? const [])
      .whereType<Map>()
      .map(
        (item) =>
            WorkProfileTrendPoint.fromJson(Map<String, dynamic>.from(item)),
      )
      .toList(growable: false);
  final performanceModules = (meta?['modules'] as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .where((item) => item['type'] == 'performance');
  final performanceSummary = performanceModules.isEmpty
      ? ''
      : '${performanceModules.first['summary'] ?? ''}'.trim();
  final performancePeriod = performanceModules.isEmpty
      ? ''
      : '${performanceModules.first['period'] ?? ''}'.trim();
  final portraitAligned = meta?['portraitAligned'] == true;
  final portraitStats = meta?['stats'] is Map
      ? Map<String, dynamic>.from(meta!['stats'] as Map)
      : const <String, dynamic>{};
  int? alignedCount(String key) {
    if (!portraitAligned) return null;
    final value = portraitStats[key];
    if (value is num) return value.toInt();
    return null;
  }

  final modules = <UserWorkProfileModule>[];
  if (tasks == null) {
    modules.add(
      _unavailableWorkProfileModule(UserWorkProfileModuleType.workRhythm),
    );
  } else {
    final active = tasks.where((item) => item.status == 'active').length;
    final pending = tasks
        .where((item) => item.status == 'pending_approval')
        .length;
    final completed =
        alignedCount('taskCompleted') ??
        tasks.where((item) => item.status == 'completed').length;
    final overdue = tasks.where((item) => item.overdue).length;
    const type = UserWorkProfileModuleType.workRhythm;
    const status = UserWorkProfileModuleStatus.ready;
    modules.add(
      UserWorkProfileModule(
        type: type,
        status: status,
        summary:
            '$monthLabel 进行中 $active · 待审核 $pending · 已完成 $completed · 已逾期 $overdue',
        source: '任务记录',
        period: monthLabel,
        radarValue: workProfileRadarValue(
          type: type,
          status: status,
          count: active + pending + completed,
        ),
      ),
    );
  }

  int? monthlyMeetingCount;
  if (meetings == null && alignedCount('meetings') == null) {
    modules.add(
      _unavailableWorkProfileModule(UserWorkProfileModuleType.collaboration),
    );
  } else {
    final monthlyMeetings = (meetings ?? const <NativeMeetingSummary>[])
        .where((item) => _meetingInWorkProfileMonth(item, month))
        .toList();
    monthlyMeetingCount = alignedCount('meetings') ?? monthlyMeetings.length;
    final minutes =
        alignedCount('minutesGenerated') ??
        monthlyMeetings
            .where((item) => (item.summary ?? '').trim().isNotEmpty)
            .length;
    final linked = monthlyMeetings
        .where((item) => (item.kbDocumentId ?? 0) > 0)
        .length;
    const type = UserWorkProfileModuleType.collaboration;
    modules.add(
      UserWorkProfileModule(
        type: type,
        status: UserWorkProfileModuleStatus.ready,
        summary:
            '$monthLabel 会议 $monthlyMeetingCount 场 · 已形成纪要 $minutes · 关联知识文档 $linked',
        source: '会议记录与纪要',
        period: monthLabel,
      ),
    );
  }

  if (kb == null && alignedCount('knowledgeDocuments') == null) {
    modules.add(
      _unavailableWorkProfileModule(UserWorkProfileModuleType.knowledge),
    );
  } else {
    final documentCount =
        alignedCount('knowledgeDocuments') ?? kb?.documentCount ?? 0;
    final facts = <String>[
      '当前累计：文档 $documentCount 篇',
      if (!portraitAligned && kb != null) '分类 ${kb.categoryCount} 个',
    ];
    const type = UserWorkProfileModuleType.knowledge;
    const status = UserWorkProfileModuleStatus.ready;
    modules.add(
      UserWorkProfileModule(
        type: type,
        status: status,
        summary: facts.join(' · '),
        source: '知识库',
        period: '当前累计',
      ),
    );
  }

  int? proposalCount;
  int? approvalCount;
  if (initiated != null) {
    final monthly = initiated
        .where((item) {
          final createdAt = item.createdAt;
          return createdAt != null &&
              createdAt.year == month.year &&
              createdAt.month == month.month;
        })
        .toList(growable: false);
    proposalCount = monthly
        .where((item) => item.businessType.toUpperCase() == 'PROPOSAL')
        .length;
    approvalCount = monthly
        .where((item) => item.businessType.toUpperCase() != 'PROPOSAL')
        .length;
  }
  proposalCount = alignedCount('proposalTotal') ?? proposalCount;
  approvalCount = alignedCount('approvalTotal') ?? approvalCount;
  if (score == null && proposalCount == null) {
    modules.add(
      _unavailableWorkProfileModule(UserWorkProfileModuleType.business),
    );
  } else {
    final facts = <String>[
      if (proposalCount != null) '发起提案 $proposalCount',
      if (approvalCount != null) '发起审批 $approvalCount',
    ];
    const type = UserWorkProfileModuleType.business;
    const status = UserWorkProfileModuleStatus.ready;
    modules.add(
      UserWorkProfileModule(
        type: type,
        status: status,
        summary: '$monthLabel ${facts.join(' · ')}',
        source: '审批与提案记录',
        period: monthLabel,
        radarValue: workProfileRadarValue(
          type: type,
          status: status,
          count: (proposalCount ?? 0) + (approvalCount ?? 0),
        ),
      ),
    );
  }

  modules.add(
    userWorkProfilePerformanceModule(
      profileLoaded: meta != null,
      latestPerformance: latestPerformance,
      summary: performanceSummary,
      period: performancePeriod,
      performanceUnavailable:
          performanceModules.isNotEmpty &&
          performanceModules.first['status'] == 'unavailable',
    ),
  );
  return UserWorkProfileSnapshot(
    modules: modules,
    trend: trend,
    dimensions: [
      UserWorkProfileDimension(
        label: '完成任务',
        value:
            alignedCount('taskCompleted') ??
            tasks?.where((item) => item.status == 'completed').length,
        cap: 8,
        unit: '项',
        period: monthLabel,
      ),
      UserWorkProfileDimension(
        label: '会议协作',
        value: monthlyMeetingCount,
        cap: 20,
        unit: '场',
        period: monthLabel,
      ),
      UserWorkProfileDimension(
        label: '知识沉淀',
        value: alignedCount('knowledgeDocuments') ?? kb?.documentCount,
        cap: 20,
        unit: '篇',
        period: '当前累计',
      ),
      UserWorkProfileDimension(
        label: '发起审批',
        value: approvalCount,
        cap: 6,
        unit: '项',
        period: monthLabel,
      ),
      UserWorkProfileDimension(
        label: '发起提案',
        value: proposalCount,
        cap: 6,
        unit: '项',
        period: monthLabel,
      ),
    ],
    updatedAt: '${meta?['updatedAt'] ?? ''}',
  );
}

/// A self-only personal work portrait.
///
/// Identity comes from [AuthSession]. Modules start as “数据对接中”;
/// 已发布绩效 is filled from `/work-profile/me` when that snapshot is not injected.
class NativeUserWorkProfilePage extends StatefulWidget {
  const NativeUserWorkProfilePage({
    super.key,
    required this.session,
    required this.onBack,
    this.snapshot,
    this.onOpenPerformance,
    this.onOpenPerformanceMonth,
    this.onOpenCollaborationMonth,
    this.onOpenWorkRhythmMonth,
    this.onOpenKnowledgeMonth,
    this.onOpenBusinessMonth,
    this.initialMonth,
    this.now,
    this.loadSnapshot,
  });

  final AuthSession session;
  final VoidCallback onBack;
  final UserWorkProfileSnapshot? snapshot;
  final VoidCallback? onOpenPerformance;
  final ValueChanged<DateTime>? onOpenPerformanceMonth;
  final ValueChanged<DateTime>? onOpenCollaborationMonth;
  final ValueChanged<DateTime>? onOpenWorkRhythmMonth;
  final ValueChanged<DateTime>? onOpenKnowledgeMonth;
  final ValueChanged<DateTime>? onOpenBusinessMonth;
  final DateTime? initialMonth;
  final DateTime? now;
  final Future<UserWorkProfileSnapshot> Function(DateTime month)? loadSnapshot;

  @override
  State<NativeUserWorkProfilePage> createState() =>
      _NativeUserWorkProfilePageState();
}

class _NativeUserWorkProfilePageState extends State<NativeUserWorkProfilePage> {
  UserWorkProfileSnapshot? _loaded;
  late DateTime _month;
  int _loadGeneration = 0;

  DateTime get _currentMonth {
    final now = widget.now ?? DateTime.now();
    return DateTime(now.year, now.month);
  }

  DateTime get _earliestMonth =>
      DateTime(_currentMonth.year, _currentMonth.month - 11);

  @override
  void initState() {
    super.initState();
    final initial = widget.initialMonth ?? _currentMonth;
    _month = DateTime(initial.year, initial.month);
    if (widget.snapshot == null || widget.loadSnapshot != null) {
      unawaited(_loadModules());
    }
  }

  Future<void> _loadModules() async {
    final generation = ++_loadGeneration;
    if (mounted) {
      setState(() => _loaded = UserWorkProfileSnapshot.connecting());
    }
    try {
      final snapshot = widget.loadSnapshot != null
          ? await widget.loadSnapshot!(_month)
          : await loadUserWorkProfileSnapshot(widget.session, _month);
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _loaded = snapshot);
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(
        () => _loaded = UserWorkProfileSnapshot(
          modules: UserWorkProfileModuleType.values
              .where((type) => type != UserWorkProfileModuleType.benefits)
              .map(
                (type) => type == UserWorkProfileModuleType.collaboration
                    ? UserWorkProfileModule.connecting(type)
                    : UserWorkProfileModule(
                        type: type,
                        status: UserWorkProfileModuleStatus.unavailable,
                        summary: '数据暂时无法加载',
                      ),
              )
              .toList(growable: false),
        ),
      );
    }
  }

  String _formatMonthLabel(DateTime value) =>
      formatWorkProfileMonthLabel(value);

  Future<void> _pickMonth() async {
    final picked = await showDunesMonthPicker(
      context: context,
      initialMonth: _month,
      firstMonth: _earliestMonth,
      lastMonth: _currentMonth,
      title: '选择月份',
    );
    if (!mounted || picked == null) return;
    _setMonth(DateTime(picked.year, picked.month));
  }

  void _shiftMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    if (next.isBefore(_earliestMonth) || next.isAfter(_currentMonth)) return;
    _setMonth(next);
  }

  void _setMonth(DateTime month) {
    setState(() => _month = month);
    if (widget.snapshot == null || widget.loadSnapshot != null) {
      unawaited(_loadModules());
    }
  }

  void _openPerformance() {
    final modules =
        (_loaded ?? widget.snapshot)?.modules ??
        const <UserWorkProfileModule>[];
    final performance = modules.where(
      (module) => module.type == UserWorkProfileModuleType.performance,
    );
    final selectedMonth = performance.isEmpty
        ? DateTime(_currentMonth.year, _currentMonth.month - 1)
        : workProfilePerformanceMonth(performance.first);
    final callback = widget.onOpenPerformanceMonth;
    if (callback != null) {
      callback(selectedMonth);
      return;
    }
    widget.onOpenPerformance?.call();
  }

  void _openCollaboration() {
    widget.onOpenCollaborationMonth?.call(_month);
  }

  @override
  Widget build(BuildContext context) {
    final portrait =
        widget.snapshot ?? _loaded ?? UserWorkProfileSnapshot.connecting();
    final name = (widget.session.displayName ?? '').trim().isEmpty
        ? (widget.session.phone.trim().isEmpty
              ? '我'
              : widget.session.phone.trim())
        : widget.session.displayName!.trim();
    final identityParts = <String>[
      if (widget.session.departmentName.trim().isNotEmpty)
        widget.session.departmentName.trim(),
      if (widget.session.jobTitle.trim().isNotEmpty)
        widget.session.jobTitle.trim(),
    ];

    return ColoredBox(
      color: DunesColors.resolve(
        context,
        const Color(0xFFF8F5FC),
        role: DunesColorRole.surface,
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(onBack: widget.onBack),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadModules,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _IdentityHero(
                        name: name,
                        identityLine: identityParts.isEmpty
                            ? '我的个人工作画像'
                            : identityParts.join(' · '),
                        avatarUrl: widget.session.avatarUrl,
                        avatarPreset: widget.session.avatarPreset,
                      ),
                      const SizedBox(height: 16),
                      const _ExplanationCard(),
                      const SizedBox(height: 14),
                      WorkProfileMonthBar(
                        label: _formatMonthLabel(_month),
                        canPrev:
                            DateTime(
                              _month.year,
                              _month.month - 1,
                            ).compareTo(_earliestMonth) >=
                            0,
                        canNext: _month.isBefore(_currentMonth),
                        onPrev: () => _shiftMonth(-1),
                        onNext: () => _shiftMonth(1),
                        onPick: _pickMonth,
                        loading: false,
                      ),
                      const SizedBox(height: 12),
                      WorkProfileTrendCard(
                        points: portrait.trend,
                        updatedAt: portrait.updatedAt,
                      ),
                      if (portrait.dimensions.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        WorkProfileRadarCard(
                          dimensions: portrait.dimensions,
                          monthLabel: _formatMonthLabel(_month),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Text(
                        '我的工作画像',
                        style: DunesTypography.sans(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFF312249),
                          ),
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '按月查看个人工作数据；知识库文档暂无月份字段，会标注“当前累计”。',
                        style: DunesTypography.sans(
                          fontSize: 13,
                          color: DunesColors.resolve(
                            context,
                            const Color(0xFF766B86),
                          ),
                          context: context,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final module in portrait.modules) ...[
                        _ModuleCard(
                          module: module,
                          onTap: switch (module.type) {
                            UserWorkProfileModuleType.workRhythm
                                when widget.onOpenWorkRhythmMonth != null =>
                              () => widget.onOpenWorkRhythmMonth!(_month),
                            UserWorkProfileModuleType.collaboration
                                when widget.onOpenCollaborationMonth != null =>
                              _openCollaboration,
                            UserWorkProfileModuleType.knowledge
                                when widget.onOpenKnowledgeMonth != null =>
                              () => widget.onOpenKnowledgeMonth!(_month),
                            UserWorkProfileModuleType.business
                                when widget.onOpenBusinessMonth != null =>
                              () => widget.onOpenBusinessMonth!(_month),
                            UserWorkProfileModuleType.performance =>
                              _openPerformance,
                            _ => null,
                          },
                          onRetry:
                              module.status ==
                                  UserWorkProfileModuleStatus.unavailable
                              ? () => unawaited(_loadModules())
                              : null,
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback onBack;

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
            tooltip: '返回我的',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
            color: DunesColors.resolve(context, const Color(0xFF4A3866)),
          ),
          const SizedBox(width: 2),
          Text(
            '个人工作画像',
            style: DunesTypography.sans(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolve(context, const Color(0xFF312249)),
              context: context,
            ),
          ),
        ],
      ),
    );
  }
}

class _IdentityHero extends StatelessWidget {
  const _IdentityHero({
    required this.name,
    required this.identityLine,
    required this.avatarUrl,
    required this.avatarPreset,
  });

  final String name;
  final String identityLine;
  final String avatarUrl;
  final String avatarPreset;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [
            DunesColors.resolve(
              context,
              Color(0xFF604084),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFF8E6BBC),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              Color(0xFFA286C6),
              role: DunesColorRole.surface,
            ),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33543675),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          NativeAvatarCircle(
            size: 72,
            avatarPreset: avatarPreset,
            avatarUrl: avatarUrl,
            fallbackText: name.characters.first,
            borderColor: DunesColors.resolve(
              context,
              const Color(0x99FFFFFF),
              role: DunesColorRole.border,
            ),
            borderWidth: 2,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '个人工作画像',
                  style: TextStyle(
                    color: DunesColors.resolveNullable(
                      context,
                      Color(0xCCFFFFFF),
                    ),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(context, Colors.white),
                    context: context,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  identityLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 13,
                    color: DunesColors.resolve(
                      context,
                      const Color(0xEFFFFFFF),
                    ),
                    context: context,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExplanationCard extends StatelessWidget {
  const _ExplanationCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE6DCF0),
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: DunesColors.resolveNullable(
                context,
                Color(0xFFF0E8FA),
                role: DunesColorRole.surface,
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              color: DunesColors.resolveNullable(context, Color(0xFF7651B8)),
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '这里汇总当前登录用户的任务、知识、业务与绩效数据，帮助你按月回顾投入与发展。所有指标均来自已有业务记录。',
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: DunesColors.resolveNullable(context, Color(0xFF5D536B)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WorkProfileRadarCard extends StatelessWidget {
  const WorkProfileRadarCard({
    super.key,
    required this.dimensions,
    required this.monthLabel,
  });

  final List<UserWorkProfileDimension> dimensions;
  final String monthLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE9E2EF),
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$monthLabel 工作维度',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: DunesColors.resolveNullable(context, Color(0xFF342740)),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '按任务、会议、知识、审批与提案记录展示；不是能力评分或排名。',
            style: TextStyle(
              fontSize: 11,
              color: DunesColors.resolveNullable(context, Color(0xFF817589)),
            ),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final size = math.min(340.0, constraints.maxWidth).toDouble();
              return Center(
                child: SizedBox.square(
                  dimension: size,
                  child: CustomPaint(
                    painter: _WorkProfileRadarPainter(
                      dimensions,
                      Theme.of(context).brightness,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final dimension in dimensions)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFFF8F5FC),
                      role: DunesColorRole.surface,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${dimension.label}  ${dimension.value == null ? '暂不可用' : '${dimension.value}/${dimension.cap}${dimension.unit}'}${dimension.period == '当前累计' ? ' · 累计' : ''}',
                    style: TextStyle(
                      color: DunesColors.resolveNullable(
                        context,
                        Color(0xFF62576F),
                      ),
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '图形采用柔和非线性缩放，提升低频记录的可读性；实际数量见各轴标签，不代表能力评分。',
            style: TextStyle(
              fontSize: 10.5,
              color: DunesColors.resolveNullable(context, Color(0xFF9A8FA3)),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkProfileRadarPainter extends CustomPainter {
  _WorkProfileRadarPainter(this.dimensions, this.brightness);

  final Brightness brightness;

  final List<UserWorkProfileDimension> dimensions;

  @override
  void paint(Canvas canvas, Size size) {
    if (dimensions.length < 3) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 48;
    if (radius <= 0) return;
    final pointsFor = (double scale) => [
      for (var index = 0; index < dimensions.length; index++)
        _radarPoint(center, radius * scale, index, dimensions.length),
    ];

    final gridPaint = Paint()
      ..color = DunesColors.forBrightness(
        brightness,
        const Color(0xFFE8E1F0),
        role: DunesColorRole.border,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var level = 1; level <= 4; level++) {
      final path = Path()..addPolygon(pointsFor(level / 4), true);
      canvas.drawPath(path, gridPaint);
    }

    final axisPaint = Paint()
      ..color = DunesColors.forBrightness(
        brightness,
        const Color(0xFFE8E1F0),
        role: DunesColorRole.border,
      )
      ..strokeWidth = 1;
    for (var index = 0; index < dimensions.length; index++) {
      final point = _radarPoint(center, radius, index, dimensions.length);
      canvas.drawLine(center, point, axisPaint);
      _paintRadarLabel(
        canvas,
        dimensions[index].label,
        _radarPoint(center, radius + 28, index, dimensions.length),
        size,
      );
    }

    if (dimensions.every((dimension) => dimension.value != null)) {
      final values = [
        for (var index = 0; index < dimensions.length; index++)
          _radarPoint(
            center,
            radius * math.sqrt(dimensions[index].chartValue),
            index,
            dimensions.length,
          ),
      ];
      final fill = Paint()
        ..color = const Color(0x407B5CD8)
        ..style = PaintingStyle.fill;
      final line = Paint()
        ..color = DunesColors.forBrightness(brightness, const Color(0xFF7B5CD8))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      final path = Path()..addPolygon(values, true);
      canvas.drawPath(path, fill);
      canvas.drawPath(path, line);
      final pointPaint = Paint()
        ..color = DunesColors.forBrightness(
          brightness,
          const Color(0xFF7B5CD8),
        );
      for (final point in values) {
        canvas.drawCircle(point, 3.2, pointPaint);
      }
    }
  }

  Offset _radarPoint(Offset center, double radius, int index, int count) {
    final angle = -math.pi / 2 + (2 * math.pi * index / count);
    return Offset(
      center.dx + math.cos(angle) * radius,
      center.dy + math.sin(angle) * radius,
    );
  }

  void _paintRadarLabel(Canvas canvas, String label, Offset point, Size size) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: 11,
          color: DunesColors.forBrightness(brightness, const Color(0xFF6E637A)),
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: 1,
    )..layout(maxWidth: 78);
    final dx = (point.dx - painter.width / 2)
        .clamp(0.0, size.width - painter.width)
        .toDouble();
    final dy = (point.dy - painter.height / 2)
        .clamp(0.0, size.height - painter.height)
        .toDouble();
    painter.paint(canvas, Offset(dx, dy));
  }

  @override
  bool shouldRepaint(covariant _WorkProfileRadarPainter oldDelegate) =>
      oldDelegate.dimensions != dimensions ||
      oldDelegate.brightness != brightness;
}

class WorkProfileTrendCard extends StatefulWidget {
  const WorkProfileTrendCard({
    super.key,
    required this.points,
    this.updatedAt = '',
  });

  final List<WorkProfileTrendPoint> points;
  final String updatedAt;

  @override
  State<WorkProfileTrendCard> createState() => _WorkProfileTrendCardState();
}

class _WorkProfileTrendCardState extends State<WorkProfileTrendCard> {
  String _metric = 'taskCompleted';

  int _valueOf(WorkProfileTrendPoint point) => switch (_metric) {
    'meetings' => point.meetings,
    'minutesGenerated' => point.minutesGenerated,
    'knowledgeDocuments' => point.knowledgeDocuments,
    _ => point.taskCompleted,
  };

  String get _metricLabel => switch (_metric) {
    'meetings' => '会议',
    'minutesGenerated' => '会议纪要',
    'knowledgeDocuments' => '知识文档',
    _ => '完成任务',
  };

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final maxValue = points.fold<int>(
      0,
      (max, point) => math.max(max, _valueOf(point)).toInt(),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE9E2EF),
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
                child: Text(
                  '近 12 个月趋势',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolveNullable(
                      context,
                      Color(0xFF342740),
                    ),
                  ),
                ),
              ),
              Text(
                _metricLabel,
                style: TextStyle(
                  fontSize: 11,
                  color: DunesColors.resolveNullable(
                    context,
                    Color(0xFF817589),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '本月为截至查询时的累计；各项是业务记录数量，不代表能力评分',
            style: TextStyle(
              fontSize: 11,
              color: DunesColors.resolveNullable(context, Color(0xFF9A8FA3)),
            ),
          ),
          if (widget.updatedAt.trim().isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              '查询于 ${widget.updatedAt}',
              style: TextStyle(
                fontSize: 10,
                color: DunesColors.resolveNullable(context, Color(0xFFAAA0B2)),
              ),
            ),
          ],
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _trendFilter('taskCompleted', '完成任务'),
                _trendFilter('meetings', '会议'),
                _trendFilter('minutesGenerated', '会议纪要'),
                _trendFilter('knowledgeDocuments', '知识文档'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (points.isEmpty)
            SizedBox(
              height: 112,
              child: Center(
                child: Text(
                  '暂无近 12 个月汇总数据',
                  style: TextStyle(
                    color: DunesColors.resolveNullable(
                      context,
                      Color(0xFF9A8FA3),
                    ),
                    fontSize: 12,
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: 120,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final point in points)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              '${_valueOf(point)}',
                              style: TextStyle(
                                fontSize: 9,
                                color: DunesColors.resolveNullable(
                                  context,
                                  Color(0xFF817589),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              height: maxValue == 0
                                  ? 3
                                  : math
                                        .max(
                                          4.0,
                                          66 * _valueOf(point) / maxValue,
                                        )
                                        .toDouble(),
                              decoration: BoxDecoration(
                                color: DunesColors.resolve(
                                  context,
                                  const Color(0xFF8057B7),
                                  role: DunesColorRole.surface,
                                ).withValues(alpha: .82),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              point.month.length >= 7
                                  ? point.month.substring(5)
                                  : '—',
                              style: TextStyle(
                                fontSize: 9,
                                color: DunesColors.resolveNullable(
                                  context,
                                  Color(0xFF9A8FA3),
                                ),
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
    );
  }

  Widget _trendFilter(String id, String label) {
    final selected = _metric == id;
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: () => setState(() => _metric = id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? DunesColors.resolve(
                    context,
                    const Color(0xFFF0E8FA),
                    role: DunesColorRole.surface,
                  )
                : DunesColors.resolve(
                    context,
                    const Color(0xFFF8F6FA),
                    role: DunesColorRole.surface,
                  ),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected
                  ? DunesColors.resolve(
                      context,
                      const Color(0xFFD4C1E9),
                      role: DunesColorRole.border,
                    )
                  : DunesColors.resolve(
                      context,
                      const Color(0xFFECE7F0),
                      role: DunesColorRole.border,
                    ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              color: selected
                  ? DunesColors.resolve(context, const Color(0xFF6743A0))
                  : DunesColors.resolve(context, const Color(0xFF817589)),
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({required this.module, this.onTap, this.onRetry});

  final UserWorkProfileModule module;
  final VoidCallback? onTap;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final isConnecting =
        module.status == UserWorkProfileModuleStatus.connecting;
    final summary = module.summary.trim().isEmpty
        ? '数据对接中'
        : module.summary.trim();
    final moduleKey = Key('work-profile-module-${module.type.name}');
    final card = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          Colors.white,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: DunesColors.resolve(
            context,
            const Color(0xFFE9E2EF),
            role: DunesColorRole.border,
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: DunesColors.resolveNullable(
                context,
                module.type.color.withValues(alpha: .12),
                role: DunesColorRole.surface,
              ),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              module.type.icon,
              color: DunesColors.resolveNullable(context, module.type.color),
              size: 21,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  module.type.label,
                  style: DunesTypography.sans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFF342740),
                    ),
                    context: context,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  summary,
                  style: DunesTypography.sans(
                    fontSize: 12,
                    color: DunesColors.resolve(
                      context,
                      const Color(0xFF817589),
                    ),
                    context: context,
                  ),
                ),
                if (module.source.isNotEmpty || module.period.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    [
                      if (module.period.isNotEmpty) '统计期 ${module.period}',
                      if (module.source.isNotEmpty) '来源 ${module.source}',
                    ].join(' · '),
                    style: DunesTypography.sans(
                      fontSize: 10.5,
                      color: DunesColors.resolve(
                        context,
                        const Color(0xFF9A8FA3),
                      ),
                      context: context,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Icon(
            onRetry != null
                ? Icons.refresh_rounded
                : onTap != null
                ? Icons.chevron_right_rounded
                : isConnecting
                ? Icons.hourglass_top_rounded
                : Icons.check_circle_outline_rounded,
            color: DunesColors.resolve(context, const Color(0xFF9A7FB8)),
            size: 19,
          ),
        ],
      ),
    );
    final action = onRetry ?? onTap;
    if (action == null) {
      return KeyedSubtree(key: moduleKey, child: card);
    }
    return Material(
      key: moduleKey,
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: action,
        child: card,
      ),
    );
  }
}

typedef WorkProfileModuleCard = _ModuleCard;
typedef WorkProfileExplanationCard = _ExplanationCard;
