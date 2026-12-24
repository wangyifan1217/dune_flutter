import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../auth/auth_session.dart';
import '../../contacts/contact_models.dart';
import '../../contacts/contact_service.dart';
import '../../hr_performance/hr_performance_service.dart';
import '../../payroll/payroll_report_service.dart';
import '../../tasks/task_api.dart';
import '../../tasks/task_models.dart';
import '../work_profile_service.dart';
import 'tag4_dune_people.dart';
import 'tag4_lighthouse.dart';
import 'tag4_models.dart';
import 'tag4_overview.dart';

typedef _Tag4MonthlyData = ({
  Map<String, dynamic>? profile,
  WorkProfileSafePerson? viewedProfile,
  List<TaskItem>? tasks,
  List<NativeContact>? contacts,
  Map<String, dynamic>? personalPayroll,
  List<HrPerformanceRecord> performance,
  List<Map<String, dynamic>>? alerts,
  Map<String, dynamic>? scopedPayroll,
});

/// 标签四真实数据聚合服务：
/// 并行拉取沙丘现有后端模块（工作画像、HR绩效考核、千机任务、工资报表），
/// 任何单个接口无权限或当月无数据时均优雅降级，不阻断整体展示。
class Tag4Service {
  Tag4Service(this.session)
    : _workProfile = WorkProfileService(session: session),
      _hrPerf = HrPerformanceService(session),
      _tasks = TaskApi(session),
      _contacts = ContactService(session: session);

  final AuthSession session;
  final WorkProfileService _workProfile;
  final HrPerformanceService _hrPerf;
  final TaskApi _tasks;
  final ContactService _contacts;

  static const Duration _kMonthCacheTtl = Duration(minutes: 2);
  static const int _kMaxMonthCacheEntries = 12;

  static final Map<String, ({Tag4MonthSnapshot snapshot, DateTime cachedAt})>
  _monthCache = <String, ({Tag4MonthSnapshot snapshot, DateTime cachedAt})>{};
  String get _accountCacheKey =>
      '${session.apiBase.trim()}|${session.userId}|${session.effectiveTag4Scope}';

  String _monthCacheKey(String monthKey, {int windowDays = 30}) =>
      '$_accountCacheKey|$monthKey|w$windowDays';

  /// 读取尚未过期的内存快照（供页面首帧秒开，不发起网络请求）。
  Tag4MonthSnapshot? peekCachedMonth(String monthKey, {int windowDays = 30}) {
    final entry = _monthCache[_monthCacheKey(monthKey, windowDays: windowDays)];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > _kMonthCacheTtl) {
      return null;
    }
    return entry.snapshot;
  }

  /// 清理当前或全部标签四内存缓存。
  static void clearCache() {
    _monthCache.clear();
  }

  /// 严格按照组织用户配置的 `tag4Scope` 解析三视角权限（安全优先：未配置时默认仅 `self`）：
  /// - `none`: 隐藏入口
  /// - `self`: 仅「员工本人」
  /// - `team`: 「员工本人 + 主管团队」
  /// - `all`: 「员工本人 + 主管团队 + 老板 / HR 全局」
  static Tag4Access resolveSessionAccess(AuthSession session) {
    final scope = session.effectiveTag4Scope;
    if (scope == 'none') {
      return const Tag4Access(
        canViewPersonal: false,
        canViewManager: false,
        canViewExecutive: false,
        canViewPayrollReport: false,
      );
    }
    final canExec = scope == 'all';
    final canManager = scope == 'team' || scope == 'all';
    return Tag4Access(
      canViewPersonal: true,
      canViewManager: canManager,
      canViewExecutive: canExec,
      canViewPayrollReport: session.payrollReportAccess,
    );
  }

  /// 生成近 6 个可选月份（含当前月），格式 YYYY-MM。
  static List<String> recentMonths({int count = 6}) {
    final now = DateTime.now();
    return List<String>.generate(count, (i) {
      final dt = DateTime(now.year, now.month - i, 1);
      final m = dt.month.toString().padLeft(2, '0');
      return '${dt.year}-$m';
    });
  }

  /// 轻量拉取入口卡片所需的默认月份（上一个月）摘要（带静默容错）。
  /// 优先复用已缓存快照；未命中时仅拉取个人范围接口，避免触发团队/全局大请求。
  Future<Tag4EntrySummary> loadEntrySummary() async {
    final now = DateTime.now();
    final prev = DateTime(now.year, now.month - 1, 1);
    final monthKey = '${prev.year}-${prev.month.toString().padLeft(2, '0')}';
    final cached = peekCachedMonth(monthKey);
    if (cached != null) {
      return Tag4EntrySummary(
        monthLabel: cached.monthLabel,
        netSalary: cached.netSalary,
        hasPayrollData: cached.hasPayrollData,
        grade: cached.grade,
        coefficient: cached.coefficient,
        rewardPenaltyNet: cached.rewardPenaltyNet,
        hasRewardSource: cached.hasRewardSource,
        taskOnTimeRate: cached.taskOnTimeRate,
      );
    }

    final parsed = _parseMonth(monthKey);
    final monthLabel = '${parsed.year}年${parsed.month}月';
    final resolvedAccess = resolveSessionAccess(session);

    final results = await Future.wait<Object?>(<Future<Object?>>[
      _safe<Map<String, dynamic>>(() => _workProfile.fetchMe(month: monthKey)),
      _safe<List<TaskItem>>(() => _monthTasks('mine', parsed)),
      if (resolvedAccess.canViewPersonal)
        _safe<Map<String, dynamic>>(
          () => PayslipService(session).personalPayroll(monthKey),
        )
      else
        Future<Object?>.value(null),
      _safe<List<HrPerformanceRecord>>(
        () => _hrPerf.records(tag4PerformanceMonth(monthKey), 'mine'),
      ),
    ]);

    final meMap = results[0] as Map<String, dynamic>?;
    final mineTasks = (results[1] as List<TaskItem>?) ?? const <TaskItem>[];
    final personalPayroll = results[2] as Map<String, dynamic>?;
    final hrRecords =
        (results[3] as List<HrPerformanceRecord>?) ??
        const <HrPerformanceRecord>[];
    final importedAmounts = personalPayroll?['amounts'] is Map
        ? Map<String, dynamic>.from(personalPayroll!['amounts'] as Map)
        : null;

    final myProfile = _extractMyProfile(meMap, null);
    final myHrRecord = _findHrRecord(hrRecords, session.userId);
    final grade = _resolveGrade(
      myHrRecord,
      tag4PerformanceMonth(monthKey) == monthKey ? myProfile : null,
    );
    final coefficient = _resolveCoefficient(myHrRecord, grade);
    final rewardPenaltyRecords = _buildPersonalRewardPenalties(
      importedRows: (personalPayroll?['rewards'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(),
      monthKey: monthKey,
    );
    final rewardPenaltyNet = rewardPenaltyRecords
        .where((r) => r.isMonetary)
        .fold<double>(
          0,
          (sum, r) =>
              sum + (r.kind == RewardPenaltyKind.reward ? r.amount : -r.amount),
        );
    final observedOnTime = _onTimeRate(mineTasks, parsed);
    final taskOnTimeRate = observedOnTime ?? 0;

    return Tag4EntrySummary(
      monthLabel: monthLabel,
      netSalary: importedAmounts == null
          ? 0
          : _toDouble(importedAmounts['实发金额']),
      hasPayrollData: importedAmounts != null,
      grade: grade,
      coefficient: coefficient,
      rewardPenaltyNet: rewardPenaltyNet,
      hasRewardSource: personalPayroll != null,
      taskOnTimeRate: taskOnTimeRate,
    );
  }

  Future<List<NativeContact>>? _contactsRequest;
  String? _activeMonth;
  var _requests = <(Tag4Perspective, int, int?), Future<Tag4MonthSnapshot>>{};
  final _monthlyData = <(Tag4Perspective, int?), Future<_Tag4MonthlyData>>{};
  Future<WorkProfileTeamSnapshot?>? _teamProfileFallback;
  final _personCards =
      <(String, Tag4Perspective, int?), Future<Tag4PersonCards>>{};
  final _histories = <(String, int), Future<List<Tag4HistoryPoint>>>{};

  /// 某个视角里所有人的灯塔情况。灯塔在另一个库，比沙丘慢，
  /// 所以单独取：沙丘先出来，取到后再补进卡片。
  Future<Tag4PersonCards> loadPersonCards(
    Tag4Perspective perspective,
    Tag4MonthSnapshot data,
  ) {
    final personal = perspective == Tag4Perspective.personal;
    final viewAs = personal && data.subjectUserId != session.userId
        ? data.subjectUserId
        : null;
    final key = (data.monthKey, perspective, viewAs);
    return _personCards.putIfAbsent(key, () async {
      try {
        return await Tag4PersonCards.fetch(
          session,
          month: data.monthKey,
          scopeView: switch (perspective) {
            Tag4Perspective.personal => 'personal',
            Tag4Perspective.manager => 'team',
            Tag4Perspective.executive => 'all',
          },
          viewAs: viewAs,
        );
      } catch (_) {
        _personCards.remove(key);
        rethrow;
      }
    });
  }

  /// IM 中按读者的权限重新获取数据。只保留卡片内成员，不能把读者
  /// 自己团队里其他人的数据合入分享，也不能拿发送人的权限读明细。
  Future<Tag4PersonCards> loadSharedCards(
    Tag4Perspective view,
    Tag4MonthSnapshot data,
  ) async {
    final access = resolveSessionAccess(session);
    final ids = switch (view) {
      Tag4Perspective.personal => {data.subjectUserId},
      Tag4Perspective.manager => data.teamMembers.map((m) => m.userId).toSet(),
      Tag4Perspective.executive =>
        data.companyDirectory.map((m) => m.userId).toSet(),
    };
    const forbidden = Tag4PersonCards(status: Tag4LighthouseStatus.forbidden);
    if (!access.allows(view) || ids.isEmpty || ids.any((id) => id <= 0))
      return forbidden;
    final records = _loadHrRecords(
      tag4PerformanceMonth(data.monthKey),
      view,
      viewAs:
          view == Tag4Perspective.personal &&
              data.subjectUserId != session.userId
          ? data.subjectUserId
          : null,
    );
    final cards = await _safe(() => loadPersonCards(view, data));
    final performance = <int, Tag4Performance>{
      if (cards != null)
        for (final e in cards.performance.entries)
          if (ids.contains(e.key)) e.key: e.value,
    };
    for (final record in await records) {
      if (ids.contains(record.userId))
        performance.putIfAbsent(
          record.userId,
          () => Tag4Performance.fromRecord(record),
        );
    }
    return Tag4PersonCards(
      status: cards?.status ?? Tag4LighthouseStatus.unavailable,
      lighthouse: {
        if (cards != null)
          for (final e in cards.lighthouse.entries)
            if (ids.contains(e.key)) e.key: e.value,
      },
      performance: performance,
    );
  }

  /// 点开某个人时才取他近 6 个月的走势。
  Future<List<Tag4HistoryPoint>> loadPersonHistory(
    int userId,
    String monthKey,
  ) {
    final key = (monthKey, userId);
    return _histories.putIfAbsent(key, () async {
      try {
        return await Tag4PersonCards.fetchHistory(
          session,
          month: monthKey,
          userId: userId,
        );
      } catch (_) {
        _histories.remove(key);
        rethrow;
      }
    });
  }

  /// 拉取指定月份（工资/绩效/甘特）及近 30/60/90 天滚动窗口（四维算法）的标签四快照。
  ///
  /// [viewAs] 只对个人视角有效：看指定员工的个人页，后端会校验授权。
  Future<Tag4MonthSnapshot> loadMonth({
    required String monthKey,
    int windowDays = 30,
    Tag4Perspective perspective = Tag4Perspective.personal,
    int? viewAs,
    bool forceRefresh = false,
  }) {
    final subject =
        perspective == Tag4Perspective.personal && viewAs != session.userId
        ? viewAs
        : null;
    if (!resolveSessionAccess(session).allows(perspective)) {
      throw StateError('当前账号无权查看该视角');
    }
    if (_activeMonth != monthKey || forceRefresh) {
      _activeMonth = monthKey;
      _requests = {};
      _monthlyData.clear();
      _personCards.clear();
      _histories.clear();
      _contactsRequest = null;
      _teamProfileFallback = null;
    }
    final requests = _requests;
    final key = (perspective, windowDays, subject);
    return requests.putIfAbsent(key, () async {
      try {
        final snapshot = await _fetchMonth(
          monthKey,
          windowDays,
          perspective,
          subject,
        );
        // 首页入口卡读这份缓存，只能存本人的，不能混进别的员工。
        if (identical(requests, _requests) &&
            subject == null &&
            perspective == Tag4Perspective.personal &&
            windowDays == 30) {
          _monthCache[_monthCacheKey(monthKey)] = (
            snapshot: snapshot,
            cachedAt: DateTime.now(),
          );
          while (_monthCache.length > _kMaxMonthCacheEntries) {
            _monthCache.remove(_monthCache.keys.first);
          }
        }
        return snapshot;
      } catch (_) {
        requests.remove(key);
        rethrow;
      }
    });
  }

  Future<Tag4MonthSnapshot> _fetchMonth(
    String monthKey,
    int windowDays,
    Tag4Perspective perspective,
    int? viewAs,
  ) async {
    final parsed = _parseMonth(monthKey);
    final totalDays = DateTime(parsed.year, parsed.month + 1, 0).day;
    final now = DateTime.now();
    final isCurrentMonth = now.year == parsed.year && now.month == parsed.month;
    final todayDay = isCurrentMonth ? now.day.clamp(1, totalDays) : totalDays;
    final monthLabel = '${parsed.year}年${parsed.month}月';

    final selfName = (session.displayName ?? '').trim().isNotEmpty
        ? session.displayName!.trim()
        : session.phone;
    final subjectId = viewAs ?? session.userId;

    final resolvedAccess = resolveSessionAccess(session);
    final isPersonal = perspective == Tag4Perspective.personal;
    final isExecutive = perspective == Tag4Perspective.executive;
    final scopeView = switch (perspective) {
      Tag4Perspective.personal => 'personal',
      Tag4Perspective.manager => 'team',
      Tag4Perspective.executive => 'all',
    };
    final overviewRequest = _safe(
      () => Tag4Overview.fetch(
        session,
        monthKey,
        windowDays: windowDays,
        scopeView: scopeView,
        viewAs: viewAs,
      ),
    );
    final monthlyData = _monthlyData.putIfAbsent(
      (perspective, viewAs),
      () => _loadMonthlyData(monthKey, parsed, perspective, scopeView, viewAs),
    );
    final generation = _requests;
    final (sources, overview) = await (monthlyData, overviewRequest).wait;
    final viewed = viewAs == null ? null : overview?.people[viewAs];
    if (viewAs != null && viewed == null) {
      // 没有授权或对方不可见时直接报错，不能退回去显示登录人自己的数据。
      throw StateError('无法读取该员工的视角');
    }
    final viewedName = viewed?.profile.name.trim() ?? '';
    final userName = viewAs == null
        ? selfName
        : (viewedName.isEmpty ? '成员 #$viewAs' : viewedName);
    final teamSnap =
        !isPersonal && overview == null && identical(generation, _requests)
        ? await (_teamProfileFallback ??= _safe(
            () => _workProfile.fetchTeam(month: monthKey),
          ))
        : null;

    final personalPayroll = sources.personalPayroll;
    final scopedPayroll = sources.scopedPayroll;
    final importedAmounts = personalPayroll?['amounts'] is Map
        ? Map<String, dynamic>.from(personalPayroll!['amounts'] as Map)
        : null;
    final mineTasks = viewAs == null
        ? sources.tasks ?? const <TaskItem>[]
        : [
            for (final task in overview?.tasks ?? const <TaskItem>[])
              if (task.ownerUserId == viewAs) task,
          ];
    final contacts = sources.contacts ?? const <NativeContact>[];
    final meMap = sources.profile;
    final initialTeamIds =
        overview?.teamUserIds ??
        {
          for (final person
              in teamSnap?.people ?? const <WorkProfileSafePerson>[])
            person.userId,
        };
    final denied = overview?.scope == 'none';
    final access = Tag4Access(
      canViewPersonal:
          resolvedAccess.canViewPersonal && !(isPersonal && denied),
      canViewManager:
          resolvedAccess.canViewManager &&
          !(isPersonal && denied) &&
          !(perspective == Tag4Perspective.manager &&
              (denied || overview?.scope == 'self')),
      canViewExecutive:
          resolvedAccess.canViewExecutive &&
          !(isPersonal && denied) &&
          !(isExecutive && overview != null && overview.scope != 'all'),
      canViewPayrollReport: resolvedAccess.canViewPayrollReport && !denied,
      canViewAs: overview?.canViewAs ?? false,
    );
    final teamIds = !isPersonal && !denied && access.canViewManager
        ? initialTeamIds
        : const <int>{};
    final allowedIds = <int>{
      if (access.canViewPersonal && !denied) subjectId,
      ...teamIds,
      if (isExecutive && access.canViewExecutive) ...?overview?.people.keys,
    };
    final hrRecords = sources.performance
        .where((row) => allowedIds.contains(row.userId))
        .toList(growable: false);
    final allTasks = (overview?.tasks ?? const <TaskItem>[])
        .where((task) => allowedIds.contains(task.ownerUserId))
        .toList(growable: false);
    final teamTasks = allTasks
        .where((task) => teamIds.contains(task.ownerUserId))
        .toList(growable: false);
    final parsedPayrolls = _parseScopedHrPayroll(scopedPayroll, allowedIds);
    final loadedSources = <String>[
      if (meMap != null || teamSnap != null) '工作画像',
      if (overview != null) '组织与四维证据',
      if (hrRecords.isNotEmpty) '绩效考核',
      if (mineTasks.isNotEmpty || teamTasks.isNotEmpty || allTasks.isNotEmpty)
        '千机任务',
      if (parsedPayrolls.isNotEmpty || importedAmounts != null) 'HR导入工资',
      if (personalPayroll != null || scopedPayroll != null) 'HR导入奖惩',
    ];

    // 2. 解析当前员工的真实工作画像 + 绩效 + HR 导入工资条
    final myProfile = viewAs == null
        ? _extractMyProfile(meMap, teamSnap)
        : sources.viewedProfile ?? viewed?.profile;
    final myHrRecord = _findHrRecord(hrRecords, subjectId);
    final myPayroll = importedAmounts == null
        ? null
        : _ParsedPayrollRow(
            userId: subjectId,
            name: userName,
            department:
                viewed?.profile.departmentName ?? session.departmentName,
            netSalary: _toDouble(importedAmounts['实发金额']),
            grossSalary: _grossSalary(importedAmounts),
            bonusTotal: 0,
            penaltyTotal: 0,
            items: _personalSalaryItems(importedAmounts),
            hasPayslip: importedAmounts.containsKey('实发金额'),
          );

    final grade = _resolveGrade(
      myHrRecord,
      tag4PerformanceMonth(monthKey) == monthKey ? myProfile : null,
    );
    final coefficient = _resolveCoefficient(myHrRecord, grade);
    final observedOnTime = _onTimeRate(mineTasks, parsed);
    final taskOnTimeRate = observedOnTime ?? 0;

    final salaryItems = myPayroll?.items ?? const <Tag4SalaryItem>[];
    final rewardPenaltyRecords = _buildPersonalRewardPenalties(
      importedRows: (personalPayroll?['rewards'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(),
      monthKey: monthKey,
    );
    final rewardPenaltyNet = rewardPenaltyRecords
        .where((r) => r.isMonetary)
        .fold<double>(
          0,
          (sum, r) =>
              sum + (r.kind == RewardPenaltyKind.reward ? r.amount : -r.amount),
        );
    final hasPayrollData = myPayroll?.hasPayslip ?? false;
    final netSalary = myPayroll?.netSalary ?? 0;
    final grossSalary = myPayroll?.grossSalary ?? 0;

    final personalDimensions =
        overview?.people[subjectId]?.dimensions ?? tag4Dimensions();
    final mineCounts = _taskCounts(mineTasks);

    final personalTags = _buildPersonalTags(
      profile: myProfile,
      grade: grade,
      taskOnTimeRate: taskOnTimeRate,
    );

    final personalGantt = _tasksToGantt(
      tasks: mineTasks,
      year: parsed.year,
      month: parsed.month,
      totalDays: totalDays,
      maxCount: 8,
    );

    final directory = _buildCompanyDirectory(
      useProfileGrade: tag4PerformanceMonth(monthKey) == monthKey,
      allowedIds: allowedIds,
      overview: overview,
      teamPeople: teamSnap?.people ?? const <WorkProfileSafePerson>[],
      hrRecords: hrRecords,
      payrolls: parsedPayrolls,
      contacts: contacts,
      tasks: {...mineTasks, ...teamTasks, ...allTasks},
      month: parsed,
    );
    final membersById = {for (final member in directory) member.userId: member};
    final teamMembers = directory
        .where((m) => teamIds.contains(m.userId))
        .toList();
    final pendingDecisions = _buildPendingDecisions(
      hrRecords.where((r) => teamIds.contains(r.userId)).toList(),
      monthKey,
    );
    final teamGantt = _tasksToGantt(
      tasks: teamTasks,
      year: parsed.year,
      month: parsed.month,
      totalDays: totalDays,
      showOwnerAsLabel: true,
      membersById: membersById,
    );
    final departments = _buildDepartmentSummaries(directory);
    final companyHeadcount = directory.length;
    final companyTotalPayroll = parsedPayrolls.fold<double>(
      0,
      (s, p) => s + p.netSalary,
    );
    final companyRewardTotal = parsedPayrolls.fold<double>(
      0,
      (s, p) => s + p.bonusTotal,
    );
    final companyPenaltyTotal = parsedPayrolls.fold<double>(
      0,
      (s, p) => s + p.penaltyTotal,
    );
    final gradeDistribution = _buildGradeDistribution(directory);
    final companyAlerts = access.canViewExecutive
        ? _buildCompanyAlerts(sources.alerts ?? const [], directory, monthKey)
        : const <Tag4CompanyAlert>[];
    final companyGantt = isExecutive
        ? _buildCompanyExecutiveGantt(
            allTasks: allTasks,
            departments: departments,
            hrRecords: hrRecords,
            year: parsed.year,
            month: parsed.month,
            totalDays: totalDays,
            hasPayrollData: parsedPayrolls.any((row) => row.hasPayslip),
            membersById: membersById,
          )
        : const <Tag4GanttItem>[];

    final jobTitle =
        (myProfile?.title ?? (viewAs == null ? session.jobTitle : '')).trim();
    final departmentName =
        (myProfile?.departmentName ??
                (viewAs == null ? session.departmentName : ''))
            .trim();
    final titleParts = <String>[
      if (jobTitle.isNotEmpty) jobTitle,
      if (departmentName.isNotEmpty) departmentName,
    ];

    final snapshot = Tag4MonthSnapshot(
      monthKey: monthKey,
      monthLabel: monthLabel,
      totalDays: totalDays,
      todayDay: todayDay,
      isLiveData: true,
      hasPayrollData: hasPayrollData,
      hasRewardSource: personalPayroll != null,
      loadedSources: loadedSources,
      access: access,
      organization:
          !isPersonal && (access.canViewExecutive || access.canViewManager)
          ? overview?.departments ?? const <Tag4OrganizationDepartment>[]
          : const <Tag4OrganizationDepartment>[],
      hasTaskOnTimeData: observedOnTime != null,
      hasScopedTaskSource: overview?.hasTaskSource ?? false,
      scoringProfile: overview?.people[subjectId]?.scoringProfile ?? '',
      subjectUserId: subjectId,
      trend: viewAs == null
          ? tag4Trend(meMap?['trend'])
          : overview?.trend ?? const <WorkProfileTrendPoint>[],
      taskDone: mineCounts.done,
      taskTotal: mineCounts.total,
      taskOverdue: mineCounts.overdue,
      windowDays: overview?.windowDays ?? windowDays,
      windowLabel: overview?.windowLabel ?? '近 $windowDays 天',
      userName: userName,
      userTitle: titleParts.isEmpty ? '沙丘组织成员' : titleParts.join(' · '),
      grade: grade,
      coefficient: coefficient,
      grossSalary: grossSalary,
      netSalary: netSalary,
      rewardPenaltyNet: rewardPenaltyNet,
      payrollStatus: hasPayrollData ? '已同步 $monthLabel 工资' : '本月工资待导入',
      taskOnTimeRate: taskOnTimeRate,
      personalTags: personalTags,
      dimensions: personalDimensions,
      salaryItems: salaryItems,
      rewardPenaltyRecords: rewardPenaltyRecords,
      personalGantt: personalGantt,
      teamName: (teamSnap?.scopeLabel ?? '').trim().isNotEmpty
          ? '${teamSnap!.scopeLabel}（${teamMembers.length}人）'
          : (session.departmentName.trim().isNotEmpty
                ? '${session.departmentName.trim()}（${teamMembers.length}人）'
                : '我的团队（${teamMembers.length}人）'),
      teamBudgetUsage: 0,
      teamMembers: teamMembers,
      pendingDecisions: pendingDecisions,
      teamGantt: teamGantt,
      companyTotalPayroll: companyTotalPayroll,
      companyPayrollMom: 0,
      companyHeadcount: companyHeadcount,
      companyRewardTotal: companyRewardTotal,
      companyPenaltyTotal: companyPenaltyTotal,
      companyEfficiencyRatio: _calcCompanyEfficiency(directory),
      departments: departments,
      gradeDistribution: gradeDistribution,
      companyAlerts: companyAlerts,
      companyGantt: companyGantt,
      companyDirectory: directory,
      performance: myHrRecord == null
          ? null
          : Tag4Performance.fromRecord(myHrRecord),
    );
    return snapshot;
  }

  /// 可以切换视角的员工名单（沙丘通讯录里在职的人）。
  Future<List<NativeContact>> loadSwitchablePeople() async => [
    for (final contact in await _loadContactsCached())
      if (contact.enabled) contact,
  ];

  /// 汇总某一年到目前为止的成员状态，口径见 [mergeTag4Year]。
  ///
  /// 后端按月给数，这里逐月取、同时最多 3 个月；个别月份取不到会跳过，
  /// 全部取不到才报错。
  Future<List<Tag4TeamMember>> loadYear({
    required int year,
    required Tag4Perspective perspective,
    void Function(int done, int total)? onProgress,
  }) async {
    if (perspective == Tag4Perspective.personal ||
        !resolveSessionAccess(session).allows(perspective)) {
      throw StateError('当前账号无权查看该视角');
    }
    final now = DateTime.now();
    final lastMonth = year == now.year ? now.month : 12;
    final isExecutive = perspective == Tag4Perspective.executive;
    final scopeView = isExecutive ? 'all' : 'team';
    final contacts =
        await _safe(_loadContactsCached) ?? const <NativeContact>[];
    final months = List<List<Tag4TeamMember>?>.filled(lastMonth, null);
    final tasksByUser = <int, Map<int, TaskItem>>{};
    var next = 0;
    var finished = 0;

    Future<List<Tag4TeamMember>?> loadOne(DateTime month) async {
      final key = '${month.year}-${month.month.toString().padLeft(2, '0')}';
      final overview = await _safe(
        () => Tag4Overview.fetch(
          session,
          key,
          windowDays: 0,
          scopeView: scopeView,
        ),
      );
      if (overview == null || overview.scope != scopeView) return null;
      final ids = isExecutive
          ? overview.people.keys.toSet()
          : overview.teamUserIds;
      final (payroll, records) = await (
        _safe(
          () =>
              PayslipService(session).scopedPayroll(key, scopeView: scopeView),
        ),
        _loadHrRecords(key, perspective),
      ).wait;
      final tasks = [
        for (final task in overview.tasks)
          if (ids.contains(task.ownerUserId)) task,
      ];
      for (final task in tasks) {
        tasksByUser.putIfAbsent(task.ownerUserId, () => {})[task.id] = task;
      }
      return _buildCompanyDirectory(
        allowedIds: ids,
        overview: overview,
        teamPeople: const <WorkProfileSafePerson>[],
        hrRecords: [
          for (final record in records)
            if (ids.contains(record.userId)) record,
        ],
        payrolls: _parseScopedHrPayroll(payroll, ids),
        contacts: contacts,
        tasks: tasks,
        month: month,
      );
    }

    Future<void> worker() async {
      while (next < lastMonth) {
        final index = next++;
        months[index] = await _safe(() => loadOne(DateTime(year, index + 1)));
        onProgress?.call(++finished, lastMonth);
      }
    }

    onProgress?.call(0, lastMonth);
    await Future.wait([worker(), worker(), worker()]);
    final loaded = [
      for (final month in months)
        if (month != null) month,
    ];
    if (loaded.isEmpty) throw StateError('全年数据暂不可用');
    return mergeTag4Year(
      loaded,
      tasksOf: (userId) {
        final tasks = tasksByUser[userId]?.values ?? const <TaskItem>[];
        final counts = _taskCounts(tasks);
        return (
          onTime: _onTimeRate(tasks, DateTime(year), until: DateTime(year + 1)),
          done: counts.done,
          total: counts.total,
          overdue: counts.overdue,
        );
      },
    );
  }

  Future<_Tag4MonthlyData> _loadMonthlyData(
    String monthKey,
    DateTime month,
    Tag4Perspective perspective,
    String scopeView,
    int? viewAs,
  ) async {
    final isPersonal = perspective == Tag4Perspective.personal;
    final isSelf = isPersonal && viewAs == null;
    final payroll = PayslipService(session);
    Future<T?> when<T>(bool condition, Future<T?> Function() load) =>
        condition ? _safe(load) : Future<T?>.value();
    final (
      profile,
      viewedProfile,
      tasks,
      contacts,
      personalPayroll,
      performance,
      alerts,
      scopedPayroll,
    ) = await (
      when(isSelf, () => _workProfile.fetchMe(month: monthKey)),
      when(
        viewAs != null,
        () => _workProfile.fetchPerson(userId: viewAs!, month: monthKey),
      ),
      when(isSelf, () => _monthTasks('mine', month)),
      when(!isPersonal, _loadContactsCached),
      when(isPersonal, () => payroll.personalPayroll(monthKey, viewAs: viewAs)),
      _loadHrRecords(
        tag4PerformanceMonth(monthKey),
        perspective,
        viewAs: viewAs,
      ),
      when(perspective == Tag4Perspective.executive, _hrPerf.alerts),
      when(
        !isPersonal,
        () => payroll.scopedPayroll(monthKey, scopeView: scopeView),
      ),
    ).wait;
    return (
      profile: profile,
      viewedProfile: viewedProfile,
      tasks: tasks,
      contacts: contacts,
      personalPayroll: personalPayroll,
      performance: performance,
      alerts: alerts,
      scopedPayroll: scopedPayroll,
    );
  }

  Future<List<NativeContact>> _loadContactsCached() {
    final existing = _contactsRequest;
    if (existing != null) return existing;
    late final Future<List<NativeContact>> request;
    request = _contacts.fetchContacts().catchError((
      Object error,
      StackTrace stack,
    ) {
      if (identical(_contactsRequest, request)) _contactsRequest = null;
      Error.throwWithStackTrace(error, stack);
    });
    return _contactsRequest = request;
  }

  Future<List<HrPerformanceRecord>> _loadHrRecords(
    String monthKey,
    Tag4Perspective perspective, {
    int? viewAs,
  }) async {
    final scopes = switch (perspective) {
      Tag4Perspective.personal =>
        viewAs == null ? const ['mine'] : const ['all', 'team'],
      Tag4Perspective.manager => const ['team', 'mine'],
      Tag4Perspective.executive => const ['all', 'team', 'mine'],
    };
    for (final scope in scopes) {
      final records = await _safe(() => _hrPerf.records(monthKey, scope));
      // 没权限会报错（null）才往下试；'all' 正常返回空就是当月没有考核，
      // 更小的范围也不会有，不再多等两次请求。
      if (records != null && (records.isNotEmpty || scope == 'all')) {
        return records;
      }
    }
    return const [];
  }

  Future<T?> _safe<T>(Future<T?> Function() fn) async {
    try {
      return await fn();
    } catch (_) {
      return null;
    }
  }

  DateTime _parseMonth(String monthKey) {
    final parts = monthKey.split('-');
    if (parts.length == 2) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (y != null && m != null && m >= 1 && m <= 12) {
        return DateTime(y, m, 1);
      }
    }
    final now = DateTime.now();
    return DateTime(now.year, now.month, 1);
  }

  WorkProfileSafePerson? _extractMyProfile(
    Map<String, dynamic>? meMap,
    WorkProfileTeamSnapshot? teamSnap,
  ) {
    if (teamSnap != null) {
      for (final p in teamSnap.people) {
        if (p.userId == session.userId) {
          return p;
        }
      }
    }
    if (meMap != null && meMap.isNotEmpty) {
      final personRaw = meMap['person'] ?? meMap['profile'] ?? meMap;
      if (personRaw is Map) {
        final merged = Map<String, dynamic>.from(personRaw);
        final statsRaw = meMap['stats'];
        if (statsRaw is Map) {
          for (final entry in statsRaw.entries) {
            merged.putIfAbsent('${entry.key}', () => entry.value);
            if ((merged['${entry.key}'] == null ||
                    merged['${entry.key}'] == 0) &&
                entry.value != null) {
              merged['${entry.key}'] = entry.value;
            }
          }
        }
        if ((merged['name'] ?? '').toString().trim().isEmpty &&
            (merged['displayName'] ?? '').toString().trim().isNotEmpty) {
          merged['name'] = merged['displayName'];
        }
        final p = WorkProfileSafePerson.fromJson(merged);
        if (p.userId == session.userId || p.userId == 0) {
          return p;
        }
      }
    }
    return null;
  }

  HrPerformanceRecord? _findHrRecord(
    List<HrPerformanceRecord> records,
    int userId,
  ) {
    for (final r in records) {
      if (r.userId == userId) {
        return r;
      }
    }
    return null;
  }

  String _resolveGrade(
    HrPerformanceRecord? hr,
    WorkProfileSafePerson? profile,
  ) {
    final hrGrade = '${hr?.snapshot['grade'] ?? ''}'.trim();
    if (hrGrade.isNotEmpty) return hrGrade;
    final pGrade = (profile?.performanceGrade ?? '').trim();
    if (pGrade.isNotEmpty) return pGrade;
    return '待评';
  }

  double _resolveCoefficient(HrPerformanceRecord? hr, String grade) {
    final raw = hr?.snapshot['coefficient'];
    // 「差」档的系数本来就是 0，不能当成没有数据。
    if (raw is num && (raw > 0 || tag4IsLowGrade(grade))) return raw.toDouble();
    return switch (grade.toUpperCase()) {
      'S' => 1.20,
      'A+' => 1.15,
      'A' => 1.05,
      'B+' => 1.00,
      'B' => 0.95,
      'C' => 0.85,
      '优' => 1.10,
      '良' => 1.00,
      '中' => 0.90,
      '普' => 0.80,
      '改' => 0.70,
      '辅' => 0.60,
      '差' => 0,
      _ => 1.00,
    };
  }

  Future<List<TaskItem>> _monthTasks(String scope, DateTime month) =>
      _tasks.listTasks(
        scope: scope,
        dateFrom: month,
        dateTo: DateTime(month.year, month.month + 1, 0),
      );

  bool _isDone(TaskItem task) =>
      task.status == 'done' ||
      task.status == 'completed' ||
      task.progressPct >= 100;

  /// 任务数按去掉已取消、待审批之后的算，和按期率口径一致。
  ({int done, int total, int overdue}) _taskCounts(Iterable<TaskItem> tasks) {
    var done = 0;
    var total = 0;
    var overdue = 0;
    for (final task in tasks) {
      if (task.status == 'cancelled' || task.isPending) continue;
      total++;
      if (_isDone(task)) {
        done++;
      } else if (task.overdue) {
        overdue++;
      }
    }
    return (done: done, total: total, overdue: overdue);
  }

  int? _onTimeRate(
    Iterable<TaskItem> tasks,
    DateTime month, {
    DateTime? until,
  }) {
    final nextMonth = until ?? DateTime(month.year, month.month + 1);
    final now = DateTime.now();
    final cutoff = now.isBefore(nextMonth) ? now : nextMonth;
    var withDeadline = 0;
    var delivered = 0;
    for (final task in tasks) {
      final due = task.dueAt?.toLocal();
      if (due == null ||
          due.isBefore(month) ||
          !due.isBefore(cutoff) ||
          task.status == 'cancelled' ||
          task.isPending) {
        continue;
      }
      final completed = task.completedAt?.toLocal();
      if (task.completedAtInferred || (completed == null && _isDone(task))) {
        continue;
      }
      withDeadline++;
      if (completed != null && !completed.isAfter(due)) {
        delivered++;
      }
    }
    return withDeadline == 0 ? null : (100 * delivered / withDeadline).round();
  }

  List<String> _buildPersonalTags({
    required WorkProfileSafePerson? profile,
    required String grade,
    required int taskOnTimeRate,
  }) {
    final tags = <String>[];
    if (taskOnTimeRate >= 90) tags.add('交付稳健');
    if ((profile?.knowledgeDocuments ?? 0) > 0) tags.add('知识沉淀');
    if ((profile?.minutesGenerated ?? 0) > 0) tags.add('AI 提效');
    if ((profile?.approvalTotal ?? 0) >= 5) tags.add('审批参与');
    if (tag4IsHighGrade(grade)) tags.add('绩效标杆');
    if (tags.isEmpty) tags.add('沙丘成员');
    return tags;
  }

  /// 严格从 HR 导入的员工工资（employee_payslip）与奖惩（employee_payroll_reward）汇总，
  /// 不混用财务外部工资报表。
  List<_ParsedPayrollRow> _parseScopedHrPayroll(
    Map<String, dynamic>? payload,
    Set<int> allowedIds,
  ) {
    if (payload == null) return const <_ParsedPayrollRow>[];
    final payslips = (payload['payslips'] as List? ?? const [])
        .whereType<Map>()
        .cast<Map<String, dynamic>>();
    final rewards = (payload['rewards'] as List? ?? const [])
        .whereType<Map>()
        .cast<Map<String, dynamic>>();

    final payslipById = <int, Map<String, dynamic>>{};
    final rewardById = <int, double>{};
    final penaltyById = <int, double>{};
    final identityById = <int, Map<String, dynamic>>{};
    for (final row in payslips) {
      final id = _userId(row);
      if (!allowedIds.contains(id)) continue;
      identityById[id] = row;
      final amounts = row['amounts'];
      if (amounts is Map) payslipById[id] = Map<String, dynamic>.from(amounts);
    }
    for (final row in rewards) {
      final id = _userId(row);
      if (!allowedIds.contains(id)) continue;
      identityById.putIfAbsent(id, () => row);
      final amount = _toDouble(row['amount']).abs();
      if (amount == 0) continue;
      final totals = row['kind'] == '惩罚' ? penaltyById : rewardById;
      totals[id] = (totals[id] ?? 0) + amount;
    }
    return [
      for (final entry in identityById.entries)
        _ParsedPayrollRow(
          userId: entry.key,
          name: '${entry.value['name'] ?? ''}'.trim(),
          department: '${entry.value['department'] ?? ''}'.trim(),
          netSalary: _toDouble(payslipById[entry.key]?['实发金额']),
          grossSalary: 0,
          bonusTotal: rewardById[entry.key] ?? 0,
          penaltyTotal: penaltyById[entry.key] ?? 0,
          items: const [],
          hasPayslip: payslipById[entry.key]?.containsKey('实发金额') ?? false,
        ),
    ];
  }

  static int _userId(Map<String, dynamic> row) =>
      int.tryParse('${row['userId'] ?? row['user_id'] ?? ''}') ?? 0;

  static const _grossKeys = [
    '基本工资',
    '标准工资',
    '绩效工资',
    '交通补贴',
    '差旅补贴',
    '社保补贴',
    '通讯补贴',
    '全勤奖励',
    '岗位津贴',
    '岗位补贴',
    '其他应发',
  ];

  double _grossSalary(Map<String, dynamic> amounts) =>
      amounts.containsKey('应发合计')
      ? _toDouble(amounts['应发合计'])
      : _grossKeys.fold<double>(
          0,
          (total, key) => total + _toDouble(amounts[key]),
        );

  List<Tag4SalaryItem> _personalSalaryItems(Map<String, dynamic> amounts) {
    const deductions = ['社保代扣', '公积金代扣', '本期个税', '其他扣款'];
    return [
      for (final key in [..._grossKeys, ...deductions])
        if (amounts.containsKey(key))
          Tag4SalaryItem(
            label: key,
            amount: _toDouble(amounts[key]).abs(),
            note: '工资条导入',
            isDeduction: deductions.contains(key),
          ),
    ];
  }

  List<Tag4RewardPenaltyRecord> _buildPersonalRewardPenalties({
    required List<Map<String, dynamic>> importedRows,
    required String monthKey,
  }) {
    final list = <Tag4RewardPenaltyRecord>[];
    for (final row in importedRows) {
      final monetary = row['amount'] != null;
      list.add(
        Tag4RewardPenaltyRecord(
          id: 'import-${row['id']}',
          date: '${row['date'] ?? monthKey}',
          title: '${row['item_name'] ?? '奖惩记录'}',
          kind: row['kind'] == '惩罚'
              ? RewardPenaltyKind.penalty
              : RewardPenaltyKind.reward,
          amount: monetary ? _toDouble(row['amount']).abs() : 0,
          valueType: monetary
              ? RewardPenaltyValueType.money
              : RewardPenaltyValueType.text,
          sourceValue: '${row['amount_text'] ?? ''}',
          category: monetary ? '现金奖惩' : '文字奖惩',
          refCode: 'IMP-${row['import_job_id']}',
          detail: '${row['reason'] ?? ''}',
          issuer: 'HR 奖惩导入',
        ),
      );
    }
    String sortDate(String date) {
      final parts = date.replaceAll('/', '-').split('-');
      return parts.map((part) => part.padLeft(2, '0')).join('-');
    }

    list.sort((a, b) => sortDate(b.date).compareTo(sortDate(a.date)));
    return list;
  }

  List<Tag4GanttItem> _tasksToGantt({
    required List<TaskItem> tasks,
    required int year,
    required int month,
    required int totalDays,
    int? maxCount,
    bool showOwnerAsLabel = false,
    Map<int, Tag4TeamMember> membersById = const {},
  }) {
    final palette = <Color>[
      const Color(0xFF7B5CD8),
      const Color(0xFF3B6E96),
      const Color(0xFF2F8F7E),
      const Color(0xFF5A458F),
      const Color(0xFFB07A2B),
    ];
    final monthStart = DateTime(year, month, 1);
    final monthEnd = DateTime(year, month, totalDays, 23, 59, 59);
    final items = <Tag4GanttItem>[];

    for (
      var i = 0;
      i < tasks.length && (maxCount == null || items.length < maxCount);
      i++
    ) {
      final t = tasks[i];
      final start = (t.startAt ?? t.dueAt ?? t.completedAt)?.toLocal();
      if (start == null) continue;
      final end = (t.dueAt ?? t.completedAt)?.toLocal() ?? start;
      if (end.isBefore(monthStart) || start.isAfter(monthEnd)) continue;

      final startDay = start.isBefore(monthStart)
          ? 1
          : start.day.clamp(1, totalDays);
      final endDay = end.isAfter(monthEnd)
          ? totalDays
          : math.max(startDay, end.day.clamp(1, totalDays));
      final isDone = _isDone(t);
      final progress = isDone ? 1.0 : (t.progressPct / 100.0).clamp(0.0, 1.0);
      final status = isDone
          ? Tag4GanttStatus.completed
          : (t.overdue
                ? Tag4GanttStatus.delayed
                : (progress > 0.05
                      ? Tag4GanttStatus.inProgress
                      : Tag4GanttStatus.upcoming));
      final color = status == Tag4GanttStatus.delayed
          ? const Color(0xFFC2453A)
          : (status == Tag4GanttStatus.completed
                ? const Color(0xFF2F8F7E)
                : palette[i % palette.length]);
      final owner = membersById[t.ownerUserId];
      var ownerName = owner?.name.trim() ?? '';
      if (ownerName.isEmpty) ownerName = t.ownerName.trim();
      if (ownerName.isEmpty && t.ownerUserId == session.userId) {
        ownerName = session.displayName?.trim() ?? '';
      }
      if (ownerName.isEmpty) {
        ownerName = t.ownerUserId > 0 ? '未知成员' : '未指定';
      }

      items.add(
        Tag4GanttItem(
          id: 'task-${t.id}',
          ownerUserId: t.ownerUserId,
          departmentId: owner?.departmentId ?? t.departmentId,
          department: owner?.department ?? '',
          title: t.title.trim().isEmpty ? '未命名任务 #${t.id}' : t.title.trim(),
          ownerLabel: showOwnerAsLabel
              ? '$ownerName · ${t.displayStatus.isNotEmpty ? t.displayStatus : status.label}'
              : (t.category.isNotEmpty ? t.category : '千机任务 · #${t.id}'),
          detail: t.description.trim().isNotEmpty
              ? t.description.trim()
              : '负责人：$ownerName · 进度 ${(progress * 100).round()}%${t.evalLevel.isNotEmpty ? ' · 评价 ${t.evalLevel}' : ''}',
          startDay: startDay,
          endDay: endDay,
          progress: progress,
          status: status,
          color: color,
        ),
      );
    }
    return items;
  }

  List<Tag4TeamMember> _buildCompanyDirectory({
    bool useProfileGrade = true,
    required Set<int> allowedIds,
    required Tag4Overview? overview,
    required List<WorkProfileSafePerson> teamPeople,
    required List<HrPerformanceRecord> hrRecords,
    required List<_ParsedPayrollRow> payrolls,
    required List<NativeContact> contacts,
    required Iterable<TaskItem> tasks,
    required DateTime month,
  }) {
    final contactsById = {
      for (final contact in contacts) contact.userId: contact,
    };
    final profilesById = {
      for (final person in teamPeople) person.userId: person,
    };
    final hrById = {for (final record in hrRecords) record.userId: record};
    final payrollById = {for (final row in payrolls) row.userId: row};
    final tasksByUser = <int, Map<int, TaskItem>>{};
    for (final task in tasks) {
      tasksByUser.putIfAbsent(task.ownerUserId, () => {})[task.id] = task;
    }

    final people = <Tag4TeamMember>[];
    for (final id in allowedIds) {
      final organization = overview?.people[id];
      final profile = profilesById[id];
      final person = organization?.profile ?? profile;
      final hr = hrById[id];
      final payroll = payrollById[id];
      final contact = contactsById[id];
      final name = _firstText([
        person?.name,
        hr?.name,
        contact?.displayName,
        payroll?.name,
      ], '成员 #$id');
      final grade = _resolveGrade(hr, useProfileGrade ? profile : null);
      final onTime = _onTimeRate(tasksByUser[id]?.values ?? const [], month);
      final counts = _taskCounts(tasksByUser[id]?.values ?? const []);
      final overdue = profile?.taskOverdue ?? counts.overdue;
      final warnings = hr?.warnings.length ?? 0;
      final needsAttention =
          overdue >= 2 || warnings > 0 || tag4IsLowGrade(grade);
      final reward = payroll?.bonusTotal ?? 0;
      final penalty = payroll?.penaltyTotal ?? 0;
      final net = reward - penalty;
      final tags = <String>[
        if (onTime != null && onTime >= 90) '交付稳健',
        if ((profile?.knowledgeDocuments ?? 0) > 0) '知识沉淀',
        if (tag4IsHighGrade(grade)) '高潜激励',
        if (needsAttention) '需关注',
        if ((hr?.stageLabel ?? '').isNotEmpty) hr!.stageLabel,
      ];
      people.add(
        Tag4TeamMember(
          id: 'u-$id',
          userId: id,
          name: name,
          role: _firstText([
            person?.title,
            hr?.position,
            contact?.primaryRole,
          ], '团队成员'),
          departmentId: person?.departmentId ?? 0,
          department: _firstText([
            person?.departmentName,
            hr?.department,
            contact?.department,
            payroll?.department,
          ], '未分配部门'),
          grade: grade,
          coefficient: _resolveCoefficient(hr, grade),
          netSalary: payroll?.netSalary ?? 0,
          hasPayroll: payroll?.hasPayslip ?? false,
          scoringProfile: organization?.scoringProfile ?? '',
          rewardPenaltyNet: net,
          rewardTotal: reward,
          penaltyTotal: penalty,
          taskDone: counts.done,
          taskTotal: counts.total,
          taskOverdue: overdue,
          onTimeRate: onTime ?? 0,
          hasOnTimeData: onTime != null,
          dimensions: organization?.dimensions ?? tag4Dimensions(),
          tags: tags.isEmpty ? const ['组织成员'] : tags.take(3).toList(),
          highlight: profile != null && profile.taskTotal > 0
              ? '本月任务 ${profile.taskTotal} 项，已完成 ${profile.taskCompleted} 项。'
              : ((hr?.stageLabel ?? '').isNotEmpty
                    ? '绩效考核状态：${hr!.stageLabel}'
                    : '已同步至沙丘组织名录'),
          needsAttention: needsAttention,
          recentRecord: net > 0 ? '本月有激励' : (net < 0 ? '本月有扣减' : '本月无净奖惩变动'),
          avatarUrl: contact?.avatarUrl,
          avatarPreset: contact?.avatarPreset,
          avatarObjectKey: contact?.avatarObjectKey,
          performance: hr == null ? null : Tag4Performance.fromRecord(hr),
        ),
      );
    }
    return people;
  }

  String _firstText(List<String?> values, String fallback) {
    for (final value in values) {
      final trimmed = value?.trim() ?? '';
      if (trimmed.isNotEmpty) return trimmed;
    }
    return fallback;
  }

  List<Tag4PendingDecision> _buildPendingDecisions(
    List<HrPerformanceRecord> hrRecords,
    String monthKey,
  ) {
    final list = <Tag4PendingDecision>[];
    for (final r in hrRecords) {
      for (var i = 0; i < r.requests.length; i++) {
        final req = r.requests[i];
        if (req['status'] != 'pending') continue;
        final amount = _toDouble(req['amount']);
        list.add(
          Tag4PendingDecision(
            id: 'req-${r.id}-${req['id'] ?? i}',
            memberName: r.name,
            userId: r.userId,
            hasAmount: req['amount'] != null,
            title: switch (req['kind']) {
              'adjustment' => '绩效指标调整',
              'appeal' => '绩效申诉',
              _ => '绩效提报',
            },
            kind: amount < 0
                ? RewardPenaltyKind.penalty
                : RewardPenaltyKind.reward,
            amount: amount.abs(),
            reason: '${req['reason'] ?? req['comment'] ?? '来自 HR 绩效考核流程'}',
            submittedAt: '${req['createdAt'] ?? monthKey}',
          ),
        );
      }
    }
    return list;
  }

  List<Tag4DepartmentSummary> _buildDepartmentSummaries(
    List<Tag4TeamMember> directory,
  ) {
    final grouped = <int, List<Tag4TeamMember>>{};
    for (final m in directory) {
      grouped.putIfAbsent(m.departmentId, () => <Tag4TeamMember>[]).add(m);
    }
    final deptPalette = <Color>[
      const Color(0xFF7B5CD8),
      const Color(0xFF3B6E96),
      const Color(0xFF2F8F7E),
      const Color(0xFFB07A2B),
      const Color(0xFF5A458F),
    ];
    final list = <Tag4DepartmentSummary>[];
    var colorIndex = 0;
    for (final entry in grouped.entries) {
      final members = entry.value;
      final totalPayroll = members.fold<double>(0, (s, m) => s + m.netSalary);
      final avgCoef = members.isEmpty
          ? 1.0
          : members.fold<double>(0, (s, m) => s + m.coefficient) /
                members.length;
      final reward = members.fold<double>(0, (s, m) => s + m.rewardTotal);
      final penalty = members.fold<double>(0, (s, m) => s + m.penaltyTotal);
      final topTag = members.expand((m) => m.tags).firstOrNull ?? '组织稳健';
      list.add(
        Tag4DepartmentSummary(
          id: entry.key,
          name: members.first.department,
          headcount: members.length,
          totalPayroll: totalPayroll,
          avgCoefficient: avgCoef,
          rewardTotal: reward,
          penaltyTotal: penalty,
          topTag: topTag,
          color: deptPalette[colorIndex++ % deptPalette.length],
        ),
      );
    }
    list.sort((a, b) => b.headcount.compareTo(a.headcount));
    return list;
  }

  List<Tag4GradeBucket> _buildGradeDistribution(
    List<Tag4TeamMember> directory,
  ) {
    final counts = <String, int>{};
    for (final m in directory) {
      counts[m.grade] = (counts[m.grade] ?? 0) + 1;
    }
    final total = math.max(1, directory.length);
    final order = <String, Color>{
      'S': const Color(0xFF7B5CD8),
      'A+': const Color(0xFF5A458F),
      'A': const Color(0xFF3B6E96),
      'B+': const Color(0xFF2F8F7E),
      'B': const Color(0xFFB07A2B),
      'C': const Color(0xFFC2453A),
      '待评': const Color(0xFF8B849E),
    };
    // HR 绩效默认用「优~差」档位；出现时按高低排在前面，没用到的旧档位不占行。
    final extras =
        counts.keys.where((grade) => !order.containsKey(grade)).toList()
          ..sort((a, b) => tag4GradeRank(a).compareTo(tag4GradeRank(b)));
    final out = <Tag4GradeBucket>[
      for (final grade in extras)
        Tag4GradeBucket(
          grade: grade,
          count: counts[grade]!,
          ratio: counts[grade]! / total,
          color: tag4GradeTone(grade).fill,
        ),
    ];
    for (final entry in order.entries) {
      final c = counts[entry.key] ?? 0;
      if (c == 0 && (entry.key == '待评' || extras.isNotEmpty)) continue;
      out.add(
        Tag4GradeBucket(
          grade: entry.key,
          count: c,
          ratio: c / total,
          color: entry.value,
        ),
      );
    }
    return out;
  }

  List<Tag4CompanyAlert> _buildCompanyAlerts(
    List<Map<String, dynamic>> hrAlerts,
    List<Tag4TeamMember> directory,
    String month,
  ) {
    final members = {for (final member in directory) member.userId: member};
    final out = <Tag4CompanyAlert>[];
    for (final alert in hrAlerts) {
      final member = members[_userId(alert)];
      if (member == null ||
          alert['month'] != month ||
          alert['status'] != 'open') {
        continue;
      }
      out.add(
        Tag4CompanyAlert(
          title: '${member.name} · ${alert['name'] ?? '绩效预警'}',
          userId: member.userId,
          department: member.department,
          summary: '${alert['reason'] ?? ''}',
          isPositive: false,
          amountLabel: '待跟进',
        ),
      );
    }
    final highPotential = directory
        .where((m) => tag4IsHighGrade(m.grade))
        .length;
    if (highPotential > 0) {
      out.add(
        Tag4CompanyAlert(
          title: '本月高绩效骨干已汇总',
          department: '全公司',
          summary: '共 $highPotential 位成员获评高绩效档位，可纳入重点激励与年度调薪参考。',
          isPositive: true,
          amountLabel: '$highPotential 位高潜',
        ),
      );
    }
    return out;
  }

  List<Tag4GanttItem> _buildCompanyExecutiveGantt({
    required List<TaskItem> allTasks,
    required List<Tag4DepartmentSummary> departments,
    required List<HrPerformanceRecord> hrRecords,
    required int year,
    required int month,
    required int totalDays,
    required bool hasPayrollData,
    required Map<int, Tag4TeamMember> membersById,
  }) {
    final items = <Tag4GanttItem>[];

    // 1. 经营战略：取千机高优先级 / 主线任务
    final strategicTasks = _tasksToGantt(
      tasks: allTasks,
      year: year,
      month: month,
      totalDays: totalDays,
      showOwnerAsLabel: true,
      membersById: membersById,
    );
    for (final t in strategicTasks) {
      items.add(
        Tag4GanttItem(
          id: 'exec-${t.id}',
          category: '经营战略',
          ownerUserId: t.ownerUserId,
          departmentId: t.departmentId,
          department: t.department,
          title: t.title,
          ownerLabel: t.ownerLabel,
          detail: t.detail,
          startDay: t.startDay,
          endDay: t.endDay,
          progress: t.progress,
          status: t.status,
          color: t.color,
        ),
      );
    }

    // 2. 部门交付：按真实部门聚合绩效与推进进度
    final deptColors = <Color>[
      const Color(0xFF5A458F),
      const Color(0xFF3B6E96),
      const Color(0xFF2F8F7E),
      const Color(0xFFB07A2B),
      const Color(0xFF7B5CD8),
    ];
    for (var i = 0; i < departments.length; i++) {
      final d = departments[i];
      final deptRecords = hrRecords
          .where((r) => membersById[r.userId]?.departmentId == d.id)
          .toList();
      final doneCount = deptRecords.where((r) => r.released).length;
      final progress = deptRecords.isEmpty
          ? 0.0
          : (doneCount / deptRecords.length).clamp(0.0, 1.0);
      items.add(
        Tag4GanttItem(
          id: 'exec-dept-$i',
          category: '部门交付',
          department: d.name,
          departmentId: d.id,
          title: '${d.name} · 月度目标与绩效推进',
          ownerLabel:
              '${d.headcount}人 · 均系 ${d.avgCoefficient.toStringAsFixed(2)}',
          detail:
              '${d.headcount} 人 · 平均绩效系数 ${d.avgCoefficient.toStringAsFixed(2)} · 部门标签「${d.topTag}」',
          startDay: 1,
          endDay: math.min(totalDays, 24 + (i % 5)),
          progress: progress,
          status: progress >= 0.99
              ? Tag4GanttStatus.completed
              : (progress > 0
                    ? Tag4GanttStatus.inProgress
                    : Tag4GanttStatus.upcoming),
          color: deptColors[i % deptColors.length],
        ),
      );
    }

    // 3. 薪酬与绩效结算流：基于真实 HR 绩效阶段与工资报表状态计算进度
    final totalHr = hrRecords.length;
    final reviewedHr = hrRecords
        .where(
          (r) => const {
            'calibration',
            'hr',
            'ready_final',
            'final',
            'result',
            'interview',
            'archived',
          }.contains(r.stage),
        )
        .length;
    final releasedHr = hrRecords.where((r) => r.released).length;
    final reviewProgress = totalHr == 0
        ? 0.0
        : (reviewedHr / totalHr).clamp(0.0, 1.0);
    final releaseProgress = totalHr == 0
        ? 0.0
        : (releasedHr / totalHr).clamp(0.0, 1.0);

    items.addAll(<Tag4GanttItem>[
      Tag4GanttItem(
        id: 'exec-pay-1',
        category: '薪酬结算',
        title: '各部门主管初评与绩效校准',
        ownerLabel: '结算 1/3 · 绩效考核 ($reviewedHr/$totalHr)',
        detail: totalHr > 0
            ? '全公司共 $totalHr 份绩效考核单，已完成初评/进入校准 $reviewedHr 份。'
            : '本月尚未发起 HR 绩效考核流程。',
        startDay: 1,
        endDay: 12,
        progress: reviewProgress,
        status: reviewProgress >= 0.99
            ? Tag4GanttStatus.completed
            : (reviewProgress > 0
                  ? Tag4GanttStatus.inProgress
                  : Tag4GanttStatus.upcoming),
        color: const Color(0xFF2F8F7E),
      ),
      Tag4GanttItem(
        id: 'exec-pay-2',
        category: '薪酬结算',
        title: '绩效终审发布与结果确认',
        ownerLabel: '结算 2/3 · 终审归档 ($releasedHr/$totalHr)',
        detail: totalHr > 0
            ? '已发布/确认结果 $releasedHr 份，发布后自动关联本月薪酬核算。'
            : '待绩效初评完成后进入终审发布。',
        startDay: 11,
        endDay: 22,
        progress: releaseProgress,
        status: releaseProgress >= 0.99
            ? Tag4GanttStatus.completed
            : (releaseProgress > 0
                  ? Tag4GanttStatus.inProgress
                  : Tag4GanttStatus.upcoming),
        color: const Color(0xFF7B5CD8),
      ),
      Tag4GanttItem(
        id: 'exec-pay-3',
        category: '薪酬结算',
        title: '月度工资报表同步与发放核对',
        ownerLabel: hasPayrollData ? '结算 3/3 · 已同步报表' : '结算 3/3 · 待同步',
        detail: hasPayrollData
            ? '本月工资报表已同步至沙丘，可在标签四查看各部门及人员实发汇总。'
            : '本月工资报表尚未同步，同步后将自动更新实发与奖惩总额。',
        startDay: 20,
        endDay: totalDays,
        progress: hasPayrollData ? 1.0 : 0.1,
        status: hasPayrollData
            ? Tag4GanttStatus.completed
            : Tag4GanttStatus.upcoming,
        color: const Color(0xFF5A458F),
      ),
    ]);

    return items;
  }

  String _calcCompanyEfficiency(List<Tag4TeamMember> directory) {
    if (directory.isEmpty) return '--';
    final avgCoef =
        directory.fold<double>(0, (s, m) => s + m.coefficient) /
        directory.length;
    return '${avgCoef.toStringAsFixed(2)}x';
  }

  double _toDouble(Object? raw) {
    if (raw == null) return 0;
    if (raw is num) return raw.toDouble();
    final cleaned = '$raw'.replaceAll(RegExp(r'[,¥￥\s]'), '');
    return double.tryParse(cleaned) ?? 0;
  }
}

class Tag4EntrySummary {
  const Tag4EntrySummary({
    required this.monthLabel,
    required this.netSalary,
    required this.hasPayrollData,
    this.hasRewardSource = false,
    required this.grade,
    required this.coefficient,
    required this.rewardPenaltyNet,
    required this.taskOnTimeRate,
  });

  final String monthLabel;
  final double netSalary;
  final bool hasPayrollData;
  final bool hasRewardSource;
  final String grade;
  final double coefficient;
  final double rewardPenaltyNet;
  final int taskOnTimeRate;
}

class _ParsedPayrollRow {
  const _ParsedPayrollRow({
    required this.userId,
    required this.hasPayslip,
    required this.name,
    required this.department,
    required this.netSalary,
    required this.grossSalary,
    required this.bonusTotal,
    required this.penaltyTotal,
    required this.items,
  });

  final int userId;
  final bool hasPayslip;
  final String name;
  final String department;
  final double netSalary;
  final double grossSalary;
  final double bonusTotal;
  final double penaltyTotal;
  final List<Tag4SalaryItem> items;
}
