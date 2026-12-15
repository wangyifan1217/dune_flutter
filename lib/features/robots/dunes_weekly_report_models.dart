/// 沙丘经营周报（旧版仪表盘升级版）结构化数据模型与前后端 JSON 契约。
///
/// 约定消息 `payload['executiveReport']` 携带本结构；历史旧消息没有该字段时，
/// [DunesWeeklyReportCard] 自动回退到原有的 Markdown 正则渲染，保证 100% 向后兼容。
///
/// 设计原则：
/// - 主卡片保持高密度数字/状态胶囊/比例条风格，不平铺大段文字。
/// - 每一条 AI 提炼结论与上周计划对比，必须附带可溯源的 `sourceLabel`、`reportId`
///   与原文摘录 `quote`，禁止无依据编造。
class DunesExecutiveWeeklyReport {
  const DunesExecutiveWeeklyReport({
    this.periodLabel = '',
    this.periodStart = '',
    this.periodEnd = '',
    this.generatedAt = '',
    this.viewScope = 'executive',
    this.scopeBadge = '',
    this.overviewTableTitle = '部门一览',
    this.executiveSummary = const [],
    this.sections = const {},
    this.departmentAnalysis,
    this.planComparison,
    this.departmentRows = const [],
  });

  final String periodLabel;
  final String periodStart;
  final String periodEnd;
  final String generatedAt;

  /// `'executive'`（老板全局版）| `'leader'`（部门负责人操盘版）
  final String viewScope;
  final String scopeBadge;
  final String overviewTableTitle;

  /// 顶部 1~2 句高管一句话结论（每句须基于本期真实数据与周报原文）。
  final List<String> executiveSummary;

  /// 按模块标题索引的下钻明细，例如：
  /// `'灯塔资管'`, `'实际经营'`, `'提案进展'`, `'成本审批'`, `'会议纪要'`, `'差旅'`, `'部门一览'`
  final Map<String, DunesReportSectionDrilldown> sections;

  /// 各部门填报周报的 AI 提炼与原文（来源：`/qianji/weekly-reports`）。
  final DunesDepartmentAnalysis? departmentAnalysis;

  /// 上周（T-1）下周计划 vs 本周（T）实际落地的结构化对比。
  final DunesPlanComparison? planComparison;

  /// 部门一览结构化行（用于支持点击部门行弹出综合档案）。
  final List<DunesDepartmentOverviewRow> departmentRows;

  bool get hasAnyStructuredContent =>
      sections.isNotEmpty ||
      departmentAnalysis != null ||
      planComparison != null ||
      departmentRows.isNotEmpty;

  DunesReportSectionDrilldown? sectionFor(String title) => sections[title];

  static DunesExecutiveWeeklyReport? fromPayload(
    Map<String, dynamic>? payload,
  ) {
    if (payload == null) return null;
    final raw = payload['executiveReport'];
    if (raw is! Map) return null;
    final report = DunesExecutiveWeeklyReport.fromJson(
      Map<String, dynamic>.from(raw),
    );
    return report.hasAnyStructuredContent ? report : null;
  }

  factory DunesExecutiveWeeklyReport.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'];
    final parsedSections = <String, DunesReportSectionDrilldown>{};
    if (rawSections is Map) {
      for (final entry in rawSections.entries) {
        if (entry.value is Map) {
          final key = '${entry.key}'.trim();
          if (key.isEmpty) continue;
          parsedSections[key] = DunesReportSectionDrilldown.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
            fallbackTitle: key,
          );
        }
      }
    }
    final rawDept = json['departmentAnalysis'];
    final rawPlan = json['planComparison'];
    return DunesExecutiveWeeklyReport(
      periodLabel: '${json['periodLabel'] ?? ''}'.trim(),
      periodStart: '${json['periodStart'] ?? ''}'.trim(),
      periodEnd: '${json['periodEnd'] ?? ''}'.trim(),
      generatedAt: '${json['generatedAt'] ?? ''}'.trim(),
      viewScope: _nonEmpty('${json['viewScope'] ?? ''}', 'executive'),
      scopeBadge: '${json['scopeBadge'] ?? ''}'.trim(),
      overviewTableTitle: _nonEmpty(
        '${json['overviewTableTitle'] ?? ''}',
        '部门一览',
      ),
      executiveSummary: _strList(json['executiveSummary']),
      sections: parsedSections,
      departmentAnalysis: rawDept is Map
          ? DunesDepartmentAnalysis.fromJson(Map<String, dynamic>.from(rawDept))
          : null,
      planComparison: rawPlan is Map
          ? DunesPlanComparison.fromJson(Map<String, dynamic>.from(rawPlan))
          : null,
      departmentRows: _mapList(
        json['departmentRows'],
        DunesDepartmentOverviewRow.fromJson,
      ),
    );
  }
}

class DunesReportSectionDrilldown {
  const DunesReportSectionDrilldown({
    required this.title,
    this.subtitle = '',
    this.sourceLabel = '',
    this.formulaNote = '',
    this.summaryKpis = const [],
    this.metrics = const [],
    this.trendPoints = const [],
    this.groups = const [],
  });

  final String title;
  final String subtitle;
  final String sourceLabel;
  final String formulaNote;
  final List<DunesSummaryKpi> summaryKpis;
  final List<DunesMetricCompareRow> metrics;
  final List<DunesTrendPoint> trendPoints;
  final List<DunesDrilldownGroup> groups;

  bool get hasDetails =>
      summaryKpis.isNotEmpty ||
      metrics.isNotEmpty ||
      trendPoints.isNotEmpty ||
      groups.any((g) => g.items.isNotEmpty) ||
      formulaNote.isNotEmpty;

  factory DunesReportSectionDrilldown.fromJson(
    Map<String, dynamic> json, {
    String fallbackTitle = '',
  }) {
    return DunesReportSectionDrilldown(
      title: _nonEmpty('${json['title'] ?? ''}', fallbackTitle),
      subtitle: '${json['subtitle'] ?? ''}'.trim(),
      sourceLabel: '${json['sourceLabel'] ?? ''}'.trim(),
      formulaNote: '${json['formulaNote'] ?? ''}'.trim(),
      summaryKpis: _mapList(json['summaryKpis'], DunesSummaryKpi.fromJson),
      metrics: _mapList(json['metrics'], DunesMetricCompareRow.fromJson),
      trendPoints: _mapList(json['trendPoints'], DunesTrendPoint.fromJson),
      groups: _mapList(json['groups'], DunesDrilldownGroup.fromJson),
    );
  }
}

class DunesSummaryKpi {
  const DunesSummaryKpi({
    required this.label,
    required this.value,
    this.note = '',
    this.tone = 'purple',
  });

  final String label;
  final String value;
  final String note;
  final String tone;

  factory DunesSummaryKpi.fromJson(Map<String, dynamic> json) {
    return DunesSummaryKpi(
      label: '${json['label'] ?? ''}'.trim(),
      value: '${json['value'] ?? ''}'.trim(),
      note: '${json['note'] ?? ''}'.trim(),
      tone: _nonEmpty('${json['tone'] ?? ''}', 'purple'),
    );
  }
}

class DunesKeyValue {
  const DunesKeyValue({required this.label, required this.value});

  final String label;
  final String value;

  factory DunesKeyValue.fromJson(Map<String, dynamic> json) {
    return DunesKeyValue(
      label: '${json['label'] ?? ''}'.trim(),
      value: '${json['value'] ?? ''}'.trim(),
    );
  }
}

class DunesTrendPoint {
  const DunesTrendPoint({
    required this.label,
    required this.value,
    required this.displayValue,
    this.secondaryLabel = '',
  });

  final String label;
  final double value;
  final String displayValue;
  final String secondaryLabel;

  factory DunesTrendPoint.fromJson(Map<String, dynamic> json) {
    return DunesTrendPoint(
      label: '${json['label'] ?? ''}'.trim(),
      value: (json['value'] as num?)?.toDouble() ?? 0,
      displayValue: '${json['displayValue'] ?? ''}'.trim(),
      secondaryLabel: '${json['secondaryLabel'] ?? ''}'.trim(),
    );
  }
}

class DunesMetricCompareRow {
  const DunesMetricCompareRow({
    required this.label,
    required this.currentValue,
    this.previousValue = '',
    this.deltaLabel = '',
    this.note = '',
    this.sourceLabel = '',
  });

  final String label;
  final String currentValue;
  final String previousValue;
  final String deltaLabel;
  final String note;
  final String sourceLabel;

  factory DunesMetricCompareRow.fromJson(Map<String, dynamic> json) {
    return DunesMetricCompareRow(
      label: '${json['label'] ?? ''}'.trim(),
      currentValue: '${json['currentValue'] ?? ''}'.trim(),
      previousValue: '${json['previousValue'] ?? ''}'.trim(),
      deltaLabel: '${json['deltaLabel'] ?? ''}'.trim(),
      note: '${json['note'] ?? ''}'.trim(),
      sourceLabel: '${json['sourceLabel'] ?? ''}'.trim(),
    );
  }
}

class DunesDrilldownGroup {
  const DunesDrilldownGroup({
    required this.key,
    required this.label,
    this.badge = '',
    this.items = const [],
  });

  final String key;
  final String label;
  final String badge;
  final List<DunesDrilldownItem> items;

  factory DunesDrilldownGroup.fromJson(Map<String, dynamic> json) {
    final label = '${json['label'] ?? ''}'.trim();
    return DunesDrilldownGroup(
      key: _nonEmpty('${json['key'] ?? ''}', label),
      label: label,
      badge: '${json['badge'] ?? ''}'.trim(),
      items: _mapList(json['items'], DunesDrilldownItem.fromJson),
    );
  }
}

class DunesDrilldownItem {
  const DunesDrilldownItem({
    required this.title,
    this.subtitle = '',
    this.detailText = '',
    this.value = '',
    this.status = '',
    this.statusTone = 'purple',
    this.owner = '',
    this.department = '',
    this.sourceLabel = '',
    this.quote = '',
    this.facts = const [],
    this.taskId,
    this.proposalId,
    this.proposalKind = '',
  });

  final String title;
  final String subtitle;
  final String detailText;
  final String value;
  final String status;

  /// `'teal' | 'blue' | 'gold' | 'red' | 'purple'`
  final String statusTone;
  final String owner;
  final String department;
  final String sourceLabel;
  final String quote;
  final List<DunesKeyValue> facts;
  final int? taskId;
  final int? proposalId;
  final String proposalKind;

  bool get canOpenDetail =>
      (proposalId != null && proposalId! > 0) ||
      (taskId != null && taskId! > 0);

  factory DunesDrilldownItem.fromJson(Map<String, dynamic> json) {
    return DunesDrilldownItem(
      title: '${json['title'] ?? ''}'.trim(),
      subtitle: '${json['subtitle'] ?? ''}'.trim(),
      detailText: '${json['detailText'] ?? ''}'.trim(),
      value: '${json['value'] ?? ''}'.trim(),
      status: '${json['status'] ?? ''}'.trim(),
      statusTone: _nonEmpty('${json['statusTone'] ?? ''}', 'purple'),
      owner: '${json['owner'] ?? ''}'.trim(),
      department: '${json['department'] ?? ''}'.trim(),
      sourceLabel: '${json['sourceLabel'] ?? ''}'.trim(),
      quote: '${json['quote'] ?? ''}'.trim(),
      facts: _mapList(json['facts'], DunesKeyValue.fromJson),
      taskId: _toPositiveInt(json['taskId']),
      proposalId: _toPositiveInt(json['proposalId']),
      proposalKind: '${json['proposalKind'] ?? ''}'.trim(),
    );
  }
}

class DunesDepartmentAnalysis {
  const DunesDepartmentAnalysis({
    this.sourceLabel = '千机填报周报',
    this.submittedCount = 0,
    this.expectedCount = 0,
    this.submittedDepartments = const [],
    this.missingDepartments = const [],
    this.highlights = const [],
    this.risks = const [],
    this.coordinations = const [],
    this.rawReports = const [],
  });

  final String sourceLabel;
  final int submittedCount;
  final int expectedCount;
  final List<String> submittedDepartments;
  final List<String> missingDepartments;
  final List<DunesEvidenceInsight> highlights;
  final List<DunesEvidenceInsight> risks;
  final List<DunesEvidenceInsight> coordinations;
  final List<DunesRawDepartmentReport> rawReports;

  factory DunesDepartmentAnalysis.fromJson(Map<String, dynamic> json) {
    final submittedDepts = _strList(json['submittedDepartments']);
    final rawReports = _mapList(
      json['rawReports'],
      DunesRawDepartmentReport.fromJson,
    );
    final submitted =
        (json['submittedCount'] as num?)?.toInt() ??
        (submittedDepts.isNotEmpty ? submittedDepts.length : rawReports.length);
    final missingDepts = _strList(json['missingDepartments']);
    final expected =
        (json['expectedCount'] as num?)?.toInt() ??
        (submitted + missingDepts.length);
    return DunesDepartmentAnalysis(
      sourceLabel: _nonEmpty(
        '${json['sourceLabel'] ?? ''}',
        '千机填报周报',
      ),
      submittedCount: submitted,
      expectedCount: expected,
      submittedDepartments: submittedDepts,
      missingDepartments: missingDepts,
      highlights: _mapList(json['highlights'], DunesEvidenceInsight.fromJson),
      risks: _mapList(json['risks'], DunesEvidenceInsight.fromJson),
      coordinations: _mapList(
        json['coordinations'],
        DunesEvidenceInsight.fromJson,
      ),
      rawReports: rawReports,
    );
  }
}

class DunesEvidenceInsight {
  const DunesEvidenceInsight({
    required this.summary,
    this.department = '',
    this.author = '',
    this.reportId,
    this.quote = '',
    this.sourceLabel = '',
    this.urgency = 'normal',
    this.taskId,
    this.proposalId,
    this.proposalKind = '',
  });

  final String summary;
  final String department;
  final String author;
  final int? reportId;
  final String quote;
  final String sourceLabel;

  /// `'high' | 'normal'`
  final String urgency;
  final int? taskId;
  final int? proposalId;
  final String proposalKind;

  String get citationLabel {
    if (sourceLabel.isNotEmpty) return sourceLabel;
    final parts = <String>[
      if (department.isNotEmpty) department,
      if (author.isNotEmpty) author,
      if (reportId != null && reportId! > 0) '周报#$reportId',
    ];
    return parts.join(' · ');
  }

  factory DunesEvidenceInsight.fromJson(Map<String, dynamic> json) {
    return DunesEvidenceInsight(
      summary: '${json['summary'] ?? ''}'.trim(),
      department: '${json['department'] ?? ''}'.trim(),
      author: '${json['author'] ?? ''}'.trim(),
      reportId: _toPositiveInt(json['reportId']),
      quote: '${json['quote'] ?? ''}'.trim(),
      sourceLabel: '${json['sourceLabel'] ?? ''}'.trim(),
      urgency: _nonEmpty('${json['urgency'] ?? ''}', 'normal'),
      taskId: _toPositiveInt(json['taskId']),
      proposalId: _toPositiveInt(json['proposalId']),
      proposalKind: '${json['proposalKind'] ?? ''}'.trim(),
    );
  }
}

class DunesRawDepartmentReport {
  const DunesRawDepartmentReport({
    required this.reportId,
    required this.department,
    this.author = '',
    this.submittedAt = '',
    this.periodLabel = '',
    this.summary = '',
    this.highlights = '',
    this.risks = '',
    this.nextPlan = '',
  });

  final int reportId;
  final String department;
  final String author;
  final String submittedAt;
  final String periodLabel;
  final String summary;
  final String highlights;
  final String risks;
  final String nextPlan;

  factory DunesRawDepartmentReport.fromJson(Map<String, dynamic> json) {
    return DunesRawDepartmentReport(
      reportId: (json['reportId'] as num?)?.toInt() ?? 0,
      department: _nonEmpty('${json['department'] ?? json['sector'] ?? ''}', '未分部门'),
      author: '${json['author'] ?? json['userName'] ?? ''}'.trim(),
      submittedAt: '${json['submittedAt'] ?? ''}'.trim(),
      periodLabel: '${json['periodLabel'] ?? ''}'.trim(),
      summary: '${json['summary'] ?? ''}'.trim(),
      highlights: '${json['highlights'] ?? ''}'.trim(),
      risks: '${json['risks'] ?? ''}'.trim(),
      nextPlan: '${json['nextPlan'] ?? ''}'.trim(),
    );
  }
}

enum DunesPlanCompareStatus {
  achieved,
  inProgress,
  delayed,
  unmentioned;

  static DunesPlanCompareStatus parse(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'achieved':
      case 'done':
      case 'completed':
        return DunesPlanCompareStatus.achieved;
      case 'in_progress':
      case 'inprogress':
      case 'progress':
        return DunesPlanCompareStatus.inProgress;
      case 'delayed':
      case 'overdue':
      case 'blocked':
        return DunesPlanCompareStatus.delayed;
      default:
        return DunesPlanCompareStatus.unmentioned;
    }
  }

  String get label => switch (this) {
    DunesPlanCompareStatus.achieved => '已达成',
    DunesPlanCompareStatus.inProgress => '推进中',
    DunesPlanCompareStatus.delayed => '滞后',
    DunesPlanCompareStatus.unmentioned => '本周未提及',
  };

  bool get isAlert =>
      this == DunesPlanCompareStatus.delayed ||
      this == DunesPlanCompareStatus.unmentioned;
}

class DunesPlanComparison {
  const DunesPlanComparison({
    this.sourceLabel = '双周填报周报比对（T-1 下周计划 vs T 本周实际）',
    this.previousPeriodLabel = '',
    this.currentPeriodLabel = '',
    this.totalCount = 0,
    this.achievedCount = 0,
    this.inProgressCount = 0,
    this.delayedCount = 0,
    this.unmentionedCount = 0,
    this.missingLastWeekDepartments = const [],
    this.items = const [],
  });

  final String sourceLabel;
  final String previousPeriodLabel;
  final String currentPeriodLabel;
  final int totalCount;
  final int achievedCount;
  final int inProgressCount;
  final int delayedCount;
  final int unmentionedCount;
  final List<String> missingLastWeekDepartments;
  final List<DunesPlanCompareItem> items;

  int get alertCount => delayedCount + unmentionedCount;

  int get achievementRatePercent =>
      totalCount <= 0 ? 0 : ((achievedCount * 100) / totalCount).round();

  List<DunesPlanCompareItem> get alertItems =>
      items.where((e) => e.status.isAlert).toList(growable: false);

  factory DunesPlanComparison.fromJson(Map<String, dynamic> json) {
    final items = _mapList(json['items'], DunesPlanCompareItem.fromJson);
    final achieved =
        (json['achievedCount'] as num?)?.toInt() ??
        items.where((e) => e.status == DunesPlanCompareStatus.achieved).length;
    final inProgress =
        (json['inProgressCount'] as num?)?.toInt() ??
        items
            .where((e) => e.status == DunesPlanCompareStatus.inProgress)
            .length;
    final delayed =
        (json['delayedCount'] as num?)?.toInt() ??
        items.where((e) => e.status == DunesPlanCompareStatus.delayed).length;
    final unmentioned =
        (json['unmentionedCount'] as num?)?.toInt() ??
        items
            .where((e) => e.status == DunesPlanCompareStatus.unmentioned)
            .length;
    final total =
        (json['totalCount'] as num?)?.toInt() ??
        (achieved + inProgress + delayed + unmentioned);
    return DunesPlanComparison(
      sourceLabel: _nonEmpty(
        '${json['sourceLabel'] ?? ''}',
        '双周填报周报比对（T-1 下周计划 vs T 本周实际）',
      ),
      previousPeriodLabel: '${json['previousPeriodLabel'] ?? ''}'.trim(),
      currentPeriodLabel: '${json['currentPeriodLabel'] ?? ''}'.trim(),
      totalCount: total,
      achievedCount: achieved,
      inProgressCount: inProgress,
      delayedCount: delayed,
      unmentionedCount: unmentioned,
      missingLastWeekDepartments: _strList(json['missingLastWeekDepartments']),
      items: items,
    );
  }
}

class DunesPlanCompareItem {
  const DunesPlanCompareItem({
    required this.department,
    this.author = '',
    this.previousReportId,
    required this.previousPlanQuote,
    required this.status,
    this.currentReportId,
    this.currentEvidenceQuote = '',
    this.systemEvidence = '',
    this.comparisonReason = '',
    this.consecutiveDelayedWeeks = 0,
    this.taskId,
    this.proposalId,
    this.proposalKind = '',
  });

  final String department;
  final String author;
  final int? previousReportId;
  final String previousPlanQuote;
  final DunesPlanCompareStatus status;
  final int? currentReportId;
  final String currentEvidenceQuote;
  final String systemEvidence;
  final String comparisonReason;
  final int consecutiveDelayedWeeks;
  final int? taskId;
  final int? proposalId;
  final String proposalKind;

  factory DunesPlanCompareItem.fromJson(Map<String, dynamic> json) {
    return DunesPlanCompareItem(
      department: _nonEmpty('${json['department'] ?? ''}', '未分部门'),
      author: '${json['author'] ?? ''}'.trim(),
      previousReportId: _toPositiveInt(json['previousReportId']),
      previousPlanQuote: '${json['previousPlanQuote'] ?? ''}'.trim(),
      status: DunesPlanCompareStatus.parse('${json['status'] ?? ''}'),
      currentReportId: _toPositiveInt(json['currentReportId']),
      currentEvidenceQuote: '${json['currentEvidenceQuote'] ?? ''}'.trim(),
      systemEvidence: '${json['systemEvidence'] ?? ''}'.trim(),
      comparisonReason: '${json['comparisonReason'] ?? ''}'.trim(),
      consecutiveDelayedWeeks:
          (json['consecutiveDelayedWeeks'] as num?)?.toInt() ?? 0,
      taskId: _toPositiveInt(json['taskId']),
      proposalId: _toPositiveInt(json['proposalId']),
      proposalKind: '${json['proposalKind'] ?? ''}'.trim(),
    );
  }
}

class DunesDepartmentOverviewRow {
  const DunesDepartmentOverviewRow({
    required this.department,
    this.leaderNames = '',
    this.subDepartments = const [],
    this.missingSubDepartments = const [],
    this.isBusiness = true,
    this.proposalDone = '-',
    this.taskDone = '',
    this.taskOverdueCount = 0,
    this.taskDetailNote = '',
    this.costApproved = '-',
    this.minutesCount = '-',
    this.travelAmount = '-',
    this.weeklyReportSubmitted = false,
    this.weeklyReportStatusLabel = '',
    this.planRateLabel = '',
  });

  final String department;

  /// 该大口归口的主要负责人姓名（例如「石淼、徐峥、陈晨」）。
  final String leaderNames;

  /// 若按一级板块/中心合并展示，这里记录归并进来的下属子部门名称，便于弹框溯源。
  final List<String> subDepartments;

  /// 合并大口下未提交周报的子部门/子组，避免合并后掩盖局部未交。
  final List<String> missingSubDepartments;

  /// 业务部门看「提案」，非业务部门（研发/运营/财务/行政等）看「任务」。
  final bool isBusiness;
  final String proposalDone;
  final String taskDone;
  final int taskOverdueCount;
  final String taskDetailNote;
  final String costApproved;
  final String minutesCount;
  final String travelAmount;
  final bool weeklyReportSubmitted;
  final String weeklyReportStatusLabel;
  final String planRateLabel;

  String get primaryWorkLabel {
    if (isBusiness) return '提案 $proposalDone';
    final base = '任务 ${taskDone.isEmpty ? '-' : taskDone}';
    return taskOverdueCount > 0 ? '$base·逾$taskOverdueCount' : base;
  }

  String get resolvedWeeklyReportLabel => weeklyReportStatusLabel.isNotEmpty
      ? weeklyReportStatusLabel
      : (weeklyReportSubmitted ? '已交' : '未交');

  bool get isPartiallyMissingReport =>
      weeklyReportSubmitted && missingSubDepartments.isNotEmpty;

  factory DunesDepartmentOverviewRow.fromJson(Map<String, dynamic> json) {
    final isBiz = json['isBusiness'] != false;
    return DunesDepartmentOverviewRow(
      department: '${json['department'] ?? ''}'.trim(),
      leaderNames: '${json['leaderNames'] ?? ''}'.trim(),
      subDepartments: _strList(json['subDepartments']),
      missingSubDepartments: _strList(json['missingSubDepartments']),
      isBusiness: isBiz,
      proposalDone: _nonEmpty('${json['proposalDone'] ?? ''}', '-'),
      taskDone: '${json['taskDone'] ?? ''}'.trim(),
      taskOverdueCount: (json['taskOverdueCount'] as num?)?.toInt() ?? 0,
      taskDetailNote: '${json['taskDetailNote'] ?? ''}'.trim(),
      costApproved: _nonEmpty('${json['costApproved'] ?? ''}', '-'),
      minutesCount: _nonEmpty('${json['minutesCount'] ?? ''}', '-'),
      travelAmount: _nonEmpty('${json['travelAmount'] ?? ''}', '-'),
      weeklyReportSubmitted: json['weeklyReportSubmitted'] == true,
      weeklyReportStatusLabel: '${json['weeklyReportStatusLabel'] ?? ''}'
          .trim(),
      planRateLabel: '${json['planRateLabel'] ?? ''}'.trim(),
    );
  }
}

String _nonEmpty(String value, String fallback) {
  final trimmed = value.trim();
  return trimmed.isEmpty ? fallback : trimmed;
}

int? _toPositiveInt(Object? raw) {
  final n = (raw as num?)?.toInt();
  return (n != null && n > 0) ? n : null;
}

List<String> _strList(Object? raw) => (raw as List? ?? const [])
    .map((e) => '$e'.trim())
    .where((e) => e.isNotEmpty)
    .toList(growable: false);

List<T> _mapList<T>(Object? raw, T Function(Map<String, dynamic>) builder) =>
    (raw as List? ?? const [])
        .whereType<Map>()
        .map((e) => builder(Map<String, dynamic>.from(e)))
        .toList(growable: false);
