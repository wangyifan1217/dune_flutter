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
import 'tag4_models.dart';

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
  static const Duration _kContactsCacheTtl = Duration(minutes: 10);
  static const int _kMaxMonthCacheEntries = 12;

  static final Map<String, ({Tag4MonthSnapshot snapshot, DateTime cachedAt})>
  _monthCache = <String, ({Tag4MonthSnapshot snapshot, DateTime cachedAt})>{};
  static final Map<String, ({List<NativeContact> items, DateTime cachedAt})>
  _sharedContactsCache =
      <String, ({List<NativeContact> items, DateTime cachedAt})>{};

  String get _accountCacheKey =>
      '${session.apiBase.trim()}|${session.userId}|${session.effectiveTag4Scope}';

  String _monthCacheKey(String monthKey) => '$_accountCacheKey|$monthKey';

  /// 读取尚未过期的内存快照（供页面首帧秒开，不发起网络请求）。
  Tag4MonthSnapshot? peekCachedMonth(String monthKey) {
    final entry = _monthCache[_monthCacheKey(monthKey)];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > _kMonthCacheTtl) {
      return null;
    }
    return entry.snapshot;
  }

  /// 清理当前或全部标签四内存缓存。
  static void clearCache() {
    _monthCache.clear();
    _sharedContactsCache.clear();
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
    final userName = (session.displayName ?? '').trim().isNotEmpty
        ? session.displayName!.trim()
        : session.phone;
    final resolvedAccess = resolveSessionAccess(session);

    final results = await Future.wait<Object?>(<Future<Object?>>[
      _safe<Map<String, dynamic>>(() => _workProfile.fetchMe(month: monthKey)),
      _safe<TaskListPage>(() => _tasks.listTasksPage(scope: 'mine', size: 25)),
      if (resolvedAccess.canViewPersonal)
        _safe<Map<String, dynamic>>(
          () => PayslipService(session).personalPayroll(monthKey),
        )
      else
        Future<Object?>.value(null),
      _safe<List<HrPerformanceRecord>>(
        () => _fetchScopedHrRecords(
          monthKey,
          canExec: false,
          canManager: false,
        ),
      ),
    ]);

    final meMap = results[0] as Map<String, dynamic>?;
    final mineTasks =
        (results[1] as TaskListPage?)?.items ?? const <TaskItem>[];
    final personalPayroll = results[2] as Map<String, dynamic>?;
    final hrRecords =
        (results[3] as List<HrPerformanceRecord>?) ??
        const <HrPerformanceRecord>[];
    final importedAmounts = personalPayroll?['amounts'] is Map
        ? Map<String, dynamic>.from(personalPayroll!['amounts'] as Map)
        : null;

    final myProfile = _extractMyProfile(meMap, null, userName);
    final myHrRecord = _findMyHrRecord(hrRecords, userName);
    final grade = _resolveGrade(myHrRecord, myProfile);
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
    final taskOnTimeRate = _calcOnTimeRate(
      total: myProfile?.taskTotal ?? mineTasks.length,
      completed:
          myProfile?.taskCompleted ??
          mineTasks
              .where((t) => t.status == 'done' || t.progressPct >= 100)
              .length,
      overdue:
          myProfile?.taskOverdue ?? mineTasks.where((t) => t.overdue).length,
    );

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

  /// 拉取指定月份的标签四全视角真实数据快照。
  Future<Tag4MonthSnapshot> loadMonth({
    required String monthKey,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = peekCachedMonth(monthKey);
      if (cached != null) return cached;
    }

    final parsed = _parseMonth(monthKey);
    final totalDays = DateTime(parsed.year, parsed.month + 1, 0).day;
    final now = DateTime.now();
    final isCurrentMonth = now.year == parsed.year && now.month == parsed.month;
    final todayDay = isCurrentMonth ? now.day.clamp(1, totalDays) : totalDays;
    final monthLabel = '${parsed.year}年${parsed.month}月';

    final userName = (session.displayName ?? '').trim().isNotEmpty
        ? session.displayName!.trim()
        : session.phone;

    final resolvedAccess = resolveSessionAccess(session);
    final canExec = resolvedAccess.canViewExecutive;
    final canManager = resolvedAccess.canViewManager;

    // 单波并行拉取全部已授权数据（消除原本两波串行瀑布流等待）
    final results = await Future.wait<Object?>(<Future<Object?>>[
      _safe<Map<String, dynamic>>(() => _workProfile.fetchMe(month: monthKey)),
      _safe<TaskListPage>(() => _tasks.listTasksPage(scope: 'mine', size: 25)),
      if (canManager)
        _safe<WorkProfileTeamSnapshot>(
          () => _workProfile.fetchTeam(month: monthKey),
        )
      else
        Future<Object?>.value(null),
      if (canManager)
        _safe<List<NativeContact>>(
          () => _loadContactsCached(forceRefresh: forceRefresh),
        )
      else
        Future<Object?>.value(null),
      if (resolvedAccess.canViewPersonal)
        _safe<Map<String, dynamic>>(
          () => PayslipService(session).personalPayroll(monthKey),
        )
      else
        Future<Object?>.value(null),
      _safe<List<HrPerformanceRecord>>(
        () => _fetchScopedHrRecords(
          monthKey,
          canExec: canExec,
          canManager: canManager,
        ),
      ),
      if (canExec)
        _safe<List<Map<String, dynamic>>>(() => _hrPerf.alerts())
      else
        Future<Object?>.value(null),
      if (canManager || canExec)
        _safe<Map<String, dynamic>>(
          () => PayslipService(session).scopedPayroll(monthKey),
        )
      else
        Future<Object?>.value(null),
      if (canManager)
        _safe<TaskListPage>(() => _tasks.listTasksPage(scope: 'team', size: 35))
      else
        Future<Object?>.value(null),
      if (canExec)
        _safe<TaskListPage>(() => _tasks.listTasksPage(scope: 'all', size: 50))
      else
        Future<Object?>.value(null),
    ]);

    final personalPayroll = results[4] as Map<String, dynamic>?;
    final importedAmounts = personalPayroll?['amounts'] is Map
        ? Map<String, dynamic>.from(personalPayroll!['amounts'] as Map)
        : null;
    final meMap = results[0] as Map<String, dynamic>?;
    final mineTasks =
        (results[1] as TaskListPage?)?.items ?? const <TaskItem>[];
    final teamSnap = results[2] as WorkProfileTeamSnapshot?;
    final contacts =
        (results[3] as List<NativeContact>?) ?? const <NativeContact>[];

    final hrRecords =
        (results[5] as List<HrPerformanceRecord>?) ??
        const <HrPerformanceRecord>[];
    final hrAlerts =
        (results[6] as List<Map<String, dynamic>>?) ??
        const <Map<String, dynamic>>[];
    final scopedPayroll = results[7] as Map<String, dynamic>?;
    final teamTasks =
        (results[8] as TaskListPage?)?.items ?? const <TaskItem>[];
    final allTasks =
        (results[9] as TaskListPage?)?.items ?? const <TaskItem>[];

    final parsedPayrolls = _parseScopedHrPayroll(scopedPayroll);
    final loadedSources = <String>[
      if (meMap != null || teamSnap != null) '工作画像',
      if (hrRecords.isNotEmpty) '绩效考核',
      if (mineTasks.isNotEmpty || teamTasks.isNotEmpty || allTasks.isNotEmpty)
        '千机任务',
      if (parsedPayrolls.isNotEmpty || importedAmounts != null) 'HR导入工资',
      if (personalPayroll != null || scopedPayroll != null) 'HR导入奖惩',
    ];

    // 2. 解析当前员工的真实工作画像 + 绩效 + HR 导入工资条
    final myProfile = _extractMyProfile(meMap, teamSnap, userName);
    final myHrRecord = _findMyHrRecord(hrRecords, userName);
    final myPayroll = importedAmounts == null
        ? null
        : _ParsedPayrollRow(
            name: userName,
            department: session.departmentName,
            netSalary: _toDouble(importedAmounts['实发金额']),
            grossSalary:
                const [
                  '基本工资',
                  '绩效工资',
                  '交通补贴',
                  '差旅补贴',
                  '社保补贴',
                  '通讯补贴',
                  '全勤奖励',
                  '岗位津贴',
                  '其他应发',
                ].fold<double>(
                  0,
                  (sum, key) => sum + _toDouble(importedAmounts[key]),
                ),
            bonusTotal: 0,
            penaltyTotal: 0,
            items: const [],
          );

    final grade = _resolveGrade(myHrRecord, myProfile);
    final coefficient = _resolveCoefficient(myHrRecord, grade);
    final taskOnTimeRate = _calcOnTimeRate(
      total: myProfile?.taskTotal ?? mineTasks.length,
      completed:
          myProfile?.taskCompleted ??
          mineTasks
              .where((t) => t.status == 'done' || t.progressPct >= 100)
              .length,
      overdue:
          myProfile?.taskOverdue ?? mineTasks.where((t) => t.overdue).length,
    );

    final salaryItems = _buildPersonalSalaryItems(myPayroll);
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
    final hasPayrollData = importedAmounts != null;
    final netSalary = myPayroll?.netSalary ?? 0;
    final grossSalary = myPayroll?.grossSalary ?? 0;

    final personalDimensions = _buildDimensions(
      profile: myProfile,
      tasks: mineTasks,
      taskOnTimeRate: taskOnTimeRate,
    );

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

    // 3. 构建组织成员全名录（合并工作画像 + 绩效考核 + 工资报表 + 通讯录头像）
    final directory = _buildCompanyDirectory(
      teamPeople: teamSnap?.people ?? const <WorkProfileSafePerson>[],
      hrRecords: hrRecords,
      payrolls: parsedPayrolls,
      contacts: contacts,
    );

    // 主管视角成员列表（优先取工作画像团队成员，否则取同部门或前 12 名）
    final teamMembers = _resolveTeamMembers(
      directory: directory,
      teamPeople: teamSnap?.people ?? const <WorkProfileSafePerson>[],
      myDepartment: myProfile?.departmentName ?? session.departmentName,
    );

    final pendingDecisions = _buildPendingDecisions(hrRecords, monthKey);
    final teamGantt = _tasksToGantt(
      tasks: teamTasks.isNotEmpty ? teamTasks : mineTasks,
      year: parsed.year,
      month: parsed.month,
      totalDays: totalDays,
      maxCount: 10,
      showOwnerAsLabel: true,
    );

    // 4. 构建老板 / HR 全局视角数据
    final departments = _buildDepartmentSummaries(
      directory: directory,
      payrolls: parsedPayrolls,
      hrRecords: hrRecords,
    );
    final companyHeadcount = math.max(
      directory.length,
      math.max(parsedPayrolls.length, hrRecords.length),
    );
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
    final gradeDistribution = _buildGradeDistribution(hrRecords, directory);
    final companyAlerts = _buildCompanyAlerts(hrAlerts, hrRecords, directory);
    final companyGantt = _buildCompanyExecutiveGantt(
      allTasks: allTasks.isNotEmpty ? allTasks : teamTasks,
      departments: departments,
      hrRecords: hrRecords,
      year: parsed.year,
      month: parsed.month,
      totalDays: totalDays,
      hasPayrollData: parsedPayrolls.isNotEmpty,
    );

    final titleParts = <String>[
      if ((myProfile?.title ?? session.jobTitle).trim().isNotEmpty)
        (myProfile?.title ?? session.jobTitle).trim(),
      if ((myProfile?.departmentName ?? session.departmentName)
          .trim()
          .isNotEmpty)
        (myProfile?.departmentName ?? session.departmentName).trim(),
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
      access: resolvedAccess,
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
      teamBudgetUsage: _calcCompletionRatio(
        teamSnap?.taskCompleted ?? 0,
        teamSnap?.taskTotal ?? 0,
      ),
      teamMembers: teamMembers,
      pendingDecisions: pendingDecisions,
      teamGantt: teamGantt,
      companyTotalPayroll: companyTotalPayroll,
      companyPayrollMom: 0,
      companyHeadcount: companyHeadcount,
      companyRewardTotal: companyRewardTotal,
      companyPenaltyTotal: companyPenaltyTotal,
      companyEfficiencyRatio: _calcCompanyEfficiency(hrRecords, directory),
      departments: departments,
      gradeDistribution: gradeDistribution,
      companyAlerts: companyAlerts,
      companyGantt: companyGantt,
      companyDirectory: directory,
    );
    _monthCache[_monthCacheKey(monthKey)] = (
      snapshot: snapshot,
      cachedAt: DateTime.now(),
    );
    while (_monthCache.length > _kMaxMonthCacheEntries) {
      _monthCache.remove(_monthCache.keys.first);
    }
    return snapshot;
  }

  Future<List<NativeContact>> _loadContactsCached({
    bool forceRefresh = false,
  }) async {
    final key = _accountCacheKey;
    final cached = _sharedContactsCache[key];
    if (!forceRefresh &&
        cached != null &&
        cached.items.isNotEmpty &&
        DateTime.now().difference(cached.cachedAt) <= _kContactsCacheTtl) {
      return cached.items;
    }
    final fetched = await _contacts.fetchContacts();
    _sharedContactsCache[key] = (items: fetched, cachedAt: DateTime.now());
    return fetched;
  }

  Future<T?> _safe<T>(Future<T?> Function() fn) async {
    try {
      return await fn();
    } catch (_) {
      return null;
    }
  }

  Future<List<HrPerformanceRecord>> _fetchScopedHrRecords(
    String monthKey, {
    required bool canExec,
    required bool canManager,
  }) async {
    final scopes = <String>[if (canExec) 'all', if (canManager) 'team', 'mine'];
    final results = await Future.wait<List<HrPerformanceRecord>>(
      scopes.map((scope) async {
        try {
          return await _hrPerf.records(monthKey, scope);
        } catch (_) {
          return const <HrPerformanceRecord>[];
        }
      }),
    );
    for (final list in results) {
      if (list.isNotEmpty) return list;
    }
    return const <HrPerformanceRecord>[];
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
    String userName,
  ) {
    if (teamSnap != null) {
      for (final p in teamSnap.people) {
        if (p.userId == session.userId ||
            (userName.isNotEmpty && p.name.trim() == userName)) {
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
        if (p.userId != 0 ||
            p.name.isNotEmpty ||
            p.taskTotal > 0 ||
            p.meetings > 0 ||
            p.minutesGenerated > 0) {
          return p;
        }
      }
    }
    return null;
  }

  HrPerformanceRecord? _findMyHrRecord(
    List<HrPerformanceRecord> records,
    String userName,
  ) {
    for (final r in records) {
      if (r.userId == session.userId || r.name.trim() == userName) {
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
    if (raw is num && raw > 0) return raw.toDouble();
    return switch (grade.toUpperCase()) {
      'S' => 1.20,
      'A+' => 1.15,
      'A' => 1.05,
      'B+' => 1.00,
      'B' => 0.95,
      'C' => 0.85,
      _ => 1.00,
    };
  }

  int _calcOnTimeRate({
    required int total,
    required int completed,
    required int overdue,
  }) {
    if (total <= 0) return 0;
    final onTime = math.max(0, total - overdue);
    return ((onTime / total) * 100).round().clamp(0, 100);
  }

  double _calcCompletionRatio(int completed, int total) {
    if (total <= 0) return 0;
    return (completed / total).clamp(0.0, 1.0);
  }

  List<Tag4DimensionScore> _buildDimensions({
    required WorkProfileSafePerson? profile,
    required List<TaskItem> tasks,
    required int taskOnTimeRate,
  }) {
    final taskTotal = profile?.taskTotal ?? tasks.length;
    final taskDone =
        profile?.taskCompleted ??
        tasks.where((t) => t.status == 'done' || t.progressPct >= 100).length;
    final approvalTotal = profile?.approvalTotal ?? 0;
    final approvalPending = profile?.approvalPending ?? 0;
    final approvalScore = approvalTotal == 0
        ? 0
        : (((approvalTotal - approvalPending) / approvalTotal) * 100)
              .round()
              .clamp(0, 100);
    final kbDocs = profile?.knowledgeDocuments ?? 0;
    final kbRefs = profile?.knowledgeReferences ?? 0;
    final kbScore = (kbDocs * 6 + kbRefs * 2).clamp(0, 100);
    final meetings = profile?.meetings ?? 0;
    final minutes = profile?.minutesGenerated ?? 0;
    final aiScore = meetings == 0
        ? 0
        : ((minutes / meetings) * 100).round().clamp(0, 100);

    return <Tag4DimensionScore>[
      Tag4DimensionScore(
        name: '任务交付力',
        score: taskOnTimeRate,
        hasData: taskTotal > 0,
        hint: '本月任务 $taskTotal 项 · 已完成 $taskDone 项 · 按期率 $taskOnTimeRate%',
        color: const Color(0xFF7B5CD8),
      ),
      Tag4DimensionScore(
        name: '协同响应力',
        score: approvalScore,
        hasData: approvalTotal > 0,
        hint: '参与审批 $approvalTotal 笔 · 待处理 $approvalPending 笔',
        color: const Color(0xFF3B6E96),
      ),
      Tag4DimensionScore(
        name: '知识沉淀力',
        score: kbScore,
        hasData: kbDocs > 0 || kbRefs > 0,
        hint: '沉淀知识文档 $kbDocs 篇 · 被引用 $kbRefs 次',
        color: const Color(0xFF2F8F7E),
      ),
      Tag4DimensionScore(
        name: 'AI 提效力',
        score: aiScore,
        hasData: meetings > 0,
        hint: '会议 $meetings 场 · AI 纪要生成 $minutes 份',
        color: const Color(0xFFB07A2B),
      ),
    ];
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
    if ((profile?.approvalTotal ?? 0) >= 5) tags.add('高效协同');
    if (grade == 'S' || grade == 'A+') tags.add('绩效标杆');
    if (tags.isEmpty) tags.add('沙丘成员');
    return tags;
  }

  /// 严格从 HR 导入的员工工资（employee_payslip）与奖惩（employee_payroll_reward）汇总，
  /// 不混用财务外部工资报表。
  List<_ParsedPayrollRow> _parseScopedHrPayroll(Map<String, dynamic>? payload) {
    if (payload == null) return const <_ParsedPayrollRow>[];
    final payslips = (payload['payslips'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final rewards = (payload['rewards'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    if (payslips.isEmpty && rewards.isEmpty) {
      return const <_ParsedPayrollRow>[];
    }

    final netByName = <String, double>{};
    final grossByName = <String, double>{};
    final bonusByName = <String, double>{};
    final penaltyByName = <String, double>{};
    final deptByName = <String, String>{};

    const grossKeys = <String>[
      '基本工资',
      '绩效工资',
      '交通补贴',
      '差旅补贴',
      '社保补贴',
      '通讯补贴',
      '全勤奖励',
      '岗位津贴',
      '其他应发',
    ];

    for (final row in payslips) {
      final name = '${row['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      final dept = '${row['department'] ?? ''}'.trim();
      if (dept.isNotEmpty) deptByName[name] = dept;
      final amounts = row['amounts'] is Map
          ? Map<String, dynamic>.from(row['amounts'] as Map)
          : const <String, dynamic>{};
      final net = _toDouble(amounts['实发金额']);
      final gross = grossKeys.fold<double>(
        0,
        (sum, key) => sum + _toDouble(amounts[key]),
      );
      netByName[name] = net;
      grossByName[name] = gross > 0 ? gross : net;
    }

    for (final row in rewards) {
      final name = '${row['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      final dept = '${row['department'] ?? ''}'.trim();
      if (dept.isNotEmpty && !deptByName.containsKey(name)) {
        deptByName[name] = dept;
      }
      if (row['amount'] == null) continue;
      final amount = _toDouble(row['amount']).abs();
      if (amount <= 0) continue;
      if ('${row['kind'] ?? ''}' == '惩罚') {
        penaltyByName[name] = (penaltyByName[name] ?? 0) + amount;
      } else {
        bonusByName[name] = (bonusByName[name] ?? 0) + amount;
      }
    }

    final names = <String>{
      ...netByName.keys,
      ...bonusByName.keys,
      ...penaltyByName.keys,
    };
    return names
        .map(
          (name) => _ParsedPayrollRow(
            name: name,
            department: deptByName[name] ?? '',
            netSalary: netByName[name] ?? 0,
            grossSalary: grossByName[name] ?? (netByName[name] ?? 0),
            bonusTotal: bonusByName[name] ?? 0,
            penaltyTotal: penaltyByName[name] ?? 0,
            items: const <Tag4SalaryItem>[],
          ),
        )
        .toList(growable: false);
  }

  List<Tag4SalaryItem> _buildPersonalSalaryItems(_ParsedPayrollRow? payroll) {
    if (payroll == null) return const <Tag4SalaryItem>[];
    return payroll.items;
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
    required int maxCount,
    bool showOwnerAsLabel = false,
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

    for (var i = 0; i < tasks.length && items.length < maxCount; i++) {
      final t = tasks[i];
      final start = t.startAt ?? monthStart;
      final end =
          t.dueAt ?? t.completedAt ?? start.add(const Duration(days: 5));
      if (end.isBefore(monthStart) || start.isAfter(monthEnd)) continue;

      final startDay = start.isBefore(monthStart)
          ? 1
          : start.day.clamp(1, totalDays);
      final endDay = end.isAfter(monthEnd)
          ? totalDays
          : math.max(startDay, end.day.clamp(1, totalDays));
      final isDone = t.status == 'done' || t.progressPct >= 100;
      final progress = isDone
          ? 1.0
          : (t.progressPct > 0 ? t.progressPct / 100.0 : 0.35).clamp(0.0, 1.0);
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

      items.add(
        Tag4GanttItem(
          id: 'task-${t.id}',
          title: t.title.trim().isEmpty ? '未命名任务 #${t.id}' : t.title.trim(),
          ownerLabel: showOwnerAsLabel
              ? '${t.ownerName.isNotEmpty ? t.ownerName : '成员'} · ${t.displayStatus.isNotEmpty ? t.displayStatus : status.label}'
              : (t.category.isNotEmpty ? t.category : '千机任务 · #${t.id}'),
          detail: t.description.trim().isNotEmpty
              ? t.description.trim()
              : '负责人：${t.ownerName.isNotEmpty ? t.ownerName : '本人'} · 进度 ${(progress * 100).round()}%${t.evalLevel.isNotEmpty ? ' · 评价 ${t.evalLevel}' : ''}',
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
    required List<WorkProfileSafePerson> teamPeople,
    required List<HrPerformanceRecord> hrRecords,
    required List<_ParsedPayrollRow> payrolls,
    required List<NativeContact> contacts,
  }) {
    final byName = <String, _MemberAccumulator>{};
    final contactById = <int, NativeContact>{
      for (final c in contacts) c.userId: c,
    };
    final contactByName = <String, NativeContact>{
      for (final c in contacts)
        if (c.displayName.trim().isNotEmpty) c.displayName.trim(): c,
    };

    _MemberAccumulator ensure(String name) =>
        byName.putIfAbsent(name, () => _MemberAccumulator(name: name));

    for (final p in teamPeople) {
      final name = p.name.trim();
      if (name.isEmpty) continue;
      final acc = ensure(name);
      acc.id = 'u-${p.userId}';
      acc.userId = p.userId;
      if (p.title.trim().isNotEmpty) acc.role = p.title.trim();
      if (p.departmentName.trim().isNotEmpty) {
        acc.department = p.departmentName.trim();
      }
      if (p.performanceGrade.trim().isNotEmpty) {
        acc.grade = p.performanceGrade.trim();
      }
      acc.taskTotal = p.taskTotal;
      acc.taskCompleted = p.taskCompleted;
      acc.taskOverdue = p.taskOverdue;
      acc.kbDocs = p.knowledgeDocuments;
      acc.profile = p;
    }

    for (final r in hrRecords) {
      final name = r.name.trim();
      if (name.isEmpty) continue;
      final acc = ensure(name);
      if (acc.id.isEmpty) acc.id = 'hr-${r.userId}';
      if (acc.userId == 0) acc.userId = r.userId;
      if (r.position.trim().isNotEmpty) acc.role = r.position.trim();
      if (r.department.trim().isNotEmpty) acc.department = r.department.trim();
      final g = '${r.snapshot['grade'] ?? ''}'.trim();
      if (g.isNotEmpty) acc.grade = g;
      final coef = r.snapshot['coefficient'];
      if (coef is num && coef > 0) acc.coefficient = coef.toDouble();
      acc.stageLabel = r.stageLabel;
      acc.warningsCount += r.warnings.length;
    }

    for (final pay in payrolls) {
      final acc = ensure(pay.name);
      if (acc.department.isEmpty && pay.department.isNotEmpty) {
        acc.department = pay.department;
      }
      acc.netSalary = pay.netSalary;
      acc.rewardPenaltyNet = pay.bonusTotal - pay.penaltyTotal;
    }

    return byName.values
        .map((acc) {
          final contact =
              (acc.userId > 0 ? contactById[acc.userId] : null) ??
              contactByName[acc.name];
          final resolvedUserId = acc.userId > 0
              ? acc.userId
              : (contact?.userId ?? acc.name.hashCode);
          final onTime = _calcOnTimeRate(
            total: acc.taskTotal,
            completed: acc.taskCompleted,
            overdue: acc.taskOverdue,
          );
          final grade = acc.grade.isEmpty ? '待评' : acc.grade;
          final coef = acc.coefficient ?? _resolveCoefficient(null, grade);
          final needsAttention =
              acc.taskOverdue >= 2 || acc.warningsCount > 0 || grade == 'C';
          final tags = <String>[
            if (onTime >= 90 && acc.taskTotal > 0) '交付稳健',
            if (acc.kbDocs > 0) '知识沉淀',
            if (grade == 'S' || grade == 'A+') '高潜激励',
            if (needsAttention) '需关注',
            if (acc.stageLabel.isNotEmpty) acc.stageLabel,
          ];
          return Tag4TeamMember(
            id: acc.id.isEmpty ? 'm-${acc.name}' : acc.id,
            userId: resolvedUserId,
            name: acc.name,
            role: acc.role.isEmpty
                ? ((contact?.primaryRole ?? '').isNotEmpty
                      ? contact!.primaryRole
                      : '团队成员')
                : acc.role,
            department: acc.department.isEmpty
                ? ((contact?.department ?? '').isNotEmpty
                      ? contact!.department!
                      : '未分配部门')
                : acc.department,
            grade: grade,
            coefficient: coef,
            netSalary: acc.netSalary,
            rewardPenaltyNet: acc.rewardPenaltyNet,
            onTimeRate: onTime,
            dimensions: _buildDimensions(
              profile: acc.profile,
              tasks: const [],
              taskOnTimeRate: onTime,
            ),
            tags: tags.isEmpty ? const <String>['组织成员'] : tags.take(3).toList(),
            highlight: acc.taskTotal > 0
                ? '本月任务 ${acc.taskTotal} 项，已完成 ${acc.taskCompleted} 项，按期率 $onTime%。'
                : (acc.stageLabel.isNotEmpty
                      ? '绩效考核状态：${acc.stageLabel}'
                      : '已同步至沙丘组织名录'),
            needsAttention: needsAttention,
            recentRecord: acc.rewardPenaltyNet > 0
                ? '激励 +¥${acc.rewardPenaltyNet.round()}'
                : (acc.rewardPenaltyNet < 0
                      ? '扣减 -¥${acc.rewardPenaltyNet.abs().round()}'
                      : '本月无奖惩变动'),
            avatarPreset: contact?.avatarPreset,
            avatarObjectKey: contact?.avatarObjectKey,
          );
        })
        .toList(growable: false);
  }

  List<Tag4TeamMember> _resolveTeamMembers({
    required List<Tag4TeamMember> directory,
    required List<WorkProfileSafePerson> teamPeople,
    required String myDepartment,
  }) {
    if (teamPeople.isNotEmpty) {
      final teamNames = teamPeople.map((p) => p.name.trim()).toSet();
      final matched = directory
          .where((m) => teamNames.contains(m.name))
          .toList(growable: false);
      if (matched.isNotEmpty) return matched;
    }
    if (myDepartment.trim().isNotEmpty) {
      final sameDept = directory
          .where((m) => m.department == myDepartment.trim())
          .toList(growable: false);
      if (sameDept.isNotEmpty) return sameDept;
    }
    return directory.take(12).toList(growable: false);
  }

  List<Tag4PendingDecision> _buildPendingDecisions(
    List<HrPerformanceRecord> hrRecords,
    String monthKey,
  ) {
    final list = <Tag4PendingDecision>[];
    for (final r in hrRecords) {
      for (var i = 0; i < r.requests.length; i++) {
        final req = r.requests[i];
        final amount = _toDouble(req['amount'] ?? req['points']);
        list.add(
          Tag4PendingDecision(
            id: 'req-${r.id}-$i',
            memberName: r.name,
            title: '${req['title'] ?? req['type'] ?? '绩效调整 / 奖惩申请'}',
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

  List<Tag4DepartmentSummary> _buildDepartmentSummaries({
    required List<Tag4TeamMember> directory,
    required List<_ParsedPayrollRow> payrolls,
    required List<HrPerformanceRecord> hrRecords,
  }) {
    final grouped = <String, List<Tag4TeamMember>>{};
    for (final m in directory) {
      grouped.putIfAbsent(m.department, () => <Tag4TeamMember>[]).add(m);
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
      final reward = members
          .where((m) => m.rewardPenaltyNet > 0)
          .fold<double>(0, (s, m) => s + m.rewardPenaltyNet);
      final penalty = members
          .where((m) => m.rewardPenaltyNet < 0)
          .fold<double>(0, (s, m) => s + m.rewardPenaltyNet.abs());
      final topTag = members.expand((m) => m.tags).firstOrNull ?? '组织稳健';
      list.add(
        Tag4DepartmentSummary(
          name: entry.key,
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
    List<HrPerformanceRecord> hrRecords,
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
    final out = <Tag4GradeBucket>[];
    for (final entry in order.entries) {
      final c = counts[entry.key] ?? 0;
      if (entry.key == '待评' && c == 0) continue;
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
    List<HrPerformanceRecord> hrRecords,
    List<Tag4TeamMember> directory,
  ) {
    final out = <Tag4CompanyAlert>[];
    for (final a in hrAlerts.take(5)) {
      out.add(
        Tag4CompanyAlert(
          title: '${a['title'] ?? a['type'] ?? '组织绩效提醒'}',
          department: '${a['departmentName'] ?? a['department'] ?? '全公司'}',
          summary: '${a['message'] ?? a['summary'] ?? ''}',
          isPositive: false,
          amountLabel: '${a['status'] ?? '待跟进'}',
        ),
      );
    }
    final highPotential = directory
        .where((m) => m.grade == 'S' || m.grade == 'A+')
        .length;
    if (highPotential > 0) {
      out.add(
        Tag4CompanyAlert(
          title: '本月高绩效骨干（S / A+）已汇总',
          department: '全公司',
          summary: '共 $highPotential 位成员获评 S 或 A+，可纳入重点激励与年度调薪参考。',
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
  }) {
    final items = <Tag4GanttItem>[];

    // 1. 经营战略：取千机高优先级 / 主线任务
    final strategicTasks = _tasksToGantt(
      tasks: allTasks,
      year: year,
      month: month,
      totalDays: totalDays,
      maxCount: 4,
      showOwnerAsLabel: true,
    );
    for (final t in strategicTasks) {
      items.add(
        Tag4GanttItem(
          id: 'exec-${t.id}',
          category: '经营战略',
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
    for (var i = 0; i < departments.length && i < 6; i++) {
      final d = departments[i];
      final deptRecords = hrRecords
          .where((r) => r.department == d.name)
          .toList();
      final doneCount = deptRecords.where((r) => r.released).length;
      final progress = deptRecords.isEmpty
          ? 0.65
          : (doneCount / deptRecords.length).clamp(0.15, 1.0);
      items.add(
        Tag4GanttItem(
          id: 'exec-dept-$i',
          category: '部门交付',
          department: d.name,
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
              : Tag4GanttStatus.inProgress,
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

  String _calcCompanyEfficiency(
    List<HrPerformanceRecord> hrRecords,
    List<Tag4TeamMember> directory,
  ) {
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
    required this.name,
    required this.department,
    required this.netSalary,
    required this.grossSalary,
    required this.bonusTotal,
    required this.penaltyTotal,
    required this.items,
  });

  final String name;
  final String department;
  final double netSalary;
  final double grossSalary;
  final double bonusTotal;
  final double penaltyTotal;
  final List<Tag4SalaryItem> items;
}

class _MemberAccumulator {
  _MemberAccumulator({required this.name});

  final String name;
  String id = '';
  int userId = 0;
  String role = '';
  String department = '';
  String grade = '';
  double? coefficient;
  double netSalary = 0;
  double rewardPenaltyNet = 0;
  int taskTotal = 0;
  int taskCompleted = 0;
  int taskOverdue = 0;
  int kbDocs = 0;
  WorkProfileSafePerson? profile;
  String stageLabel = '';
  int warningsCount = 0;
}
