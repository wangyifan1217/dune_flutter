class WeeklyPeriodRange {
  const WeeklyPeriodRange({
    required this.periodType,
    required this.startDate,
    required this.endDate,
    required this.label,
  });

  final String periodType;
  final String startDate;
  final String endDate;
  final String label;

  factory WeeklyPeriodRange.fromJson(Map<String, dynamic> json) {
    return WeeklyPeriodRange(
      periodType: '${json['periodType'] ?? 'week'}',
      startDate: '${json['startDate'] ?? ''}',
      endDate: '${json['endDate'] ?? ''}',
      label: '${json['label'] ?? ''}',
    );
  }
}

class TechProductNode {
  const TechProductNode({
    required this.id,
    required this.code,
    required this.name,
    this.parentId,
    this.capabilities = const [],
  });

  final int id;
  final int? parentId;
  final String code;
  final String name;
  final List<TechProductNode> capabilities;

  factory TechProductNode.fromJson(Map<String, dynamic> json) {
    return TechProductNode(
      id: (json['id'] as num?)?.toInt() ?? 0,
      parentId: (json['parentId'] as num?)?.toInt(),
      code: '${json['code'] ?? ''}',
      name: '${json['name'] ?? ''}',
      capabilities: (json['capabilities'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => TechProductNode.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false),
    );
  }
}

class WeeklyReportItemModel {
  WeeklyReportItemModel({
    this.id = 0,
    this.taskId,
    this.proposalId,
    this.proposalKind = '',
    this.sourceRole = '',
    this.marketSector = '',
    this.marketTagL1 = '',
    this.marketChannel = '',
    this.techProductL1 = '',
    this.techCapabilityL2 = '',
    this.taskTitle = '',
    this.selfEvalProgress = 0,
    this.workDone = '',
    this.businessOutcome = '',
    this.growthRelevance = 'medium',
    this.growthNote = '',
    this.receivableAmount,
    this.isHighlighted = false,
    this.latestEvalLevel = '',
    this.latestEvalComment = '',
    this.reviewComment = '',
    this.reportStatus = '',
  });

  int id;
  int? taskId;
  int? proposalId;
  String proposalKind;
  String sourceRole;
  String marketSector;
  String marketTagL1;
  String marketChannel;
  String techProductL1;
  String techCapabilityL2;
  String taskTitle;
  int selfEvalProgress;
  String workDone;
  String businessOutcome;
  String growthRelevance;
  String growthNote;
  double? receivableAmount;
  bool isHighlighted;
  String latestEvalLevel;
  String latestEvalComment;
  String reviewComment;
  String reportStatus;

  factory WeeklyReportItemModel.fromJson(Map<String, dynamic> json) {
    return WeeklyReportItemModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      taskId: (json['taskId'] as num?)?.toInt(),
      proposalId: (json['proposalId'] as num?)?.toInt(),
      proposalKind: '${json['proposalKind'] ?? ''}',
      sourceRole: '${json['sourceRole'] ?? ''}',
      marketSector: '${json['marketSector'] ?? ''}',
      marketTagL1: '${json['marketTagL1'] ?? ''}',
      marketChannel: '${json['marketChannel'] ?? ''}',
      techProductL1: '${json['techProductL1'] ?? ''}',
      techCapabilityL2: '${json['techCapabilityL2'] ?? ''}',
      taskTitle: '${json['taskTitle'] ?? ''}',
      selfEvalProgress: (json['selfEvalProgress'] as num?)?.toInt() ?? 0,
      workDone: '${json['workDone'] ?? ''}',
      businessOutcome: '${json['businessOutcome'] ?? ''}',
      growthRelevance: '${json['growthRelevance'] ?? 'medium'}',
      growthNote: '${json['growthNote'] ?? ''}',
      receivableAmount: (json['receivableAmount'] as num?)?.toDouble(),
      isHighlighted: json['isHighlighted'] == true,
      latestEvalLevel: '${json['latestEvalLevel'] ?? ''}',
      latestEvalComment: '${json['latestEvalComment'] ?? ''}',
      reviewComment: '${json['reviewComment'] ?? ''}',
      reportStatus: '${json['reportStatus'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
    if (taskId != null) 'taskId': taskId,
    if (proposalId != null) 'proposalId': proposalId,
    if (proposalKind.isNotEmpty) 'proposalKind': proposalKind,
    'marketSector': marketSector,
    'marketTagL1': marketTagL1,
    'marketChannel': marketChannel,
    'techProductL1': techProductL1,
    'techCapabilityL2': techCapabilityL2,
    'taskTitle': taskTitle,
    'selfEvalProgress': selfEvalProgress,
    'workDone': workDone,
    'businessOutcome': businessOutcome,
    'growthRelevance': growthRelevance,
    'growthNote': growthNote,
    if (receivableAmount != null) 'receivableAmount': receivableAmount,
    'isHighlighted': isHighlighted,
  };
}

class WeeklyReportChainStepModel {
  const WeeklyReportChainStepModel({
    required this.id,
    required this.actorUserId,
    required this.actorRole,
    required this.action,
    required this.comment,
    required this.createdAt,
  });

  final int id;
  final int actorUserId;
  final String actorRole;
  final String action;
  final String comment;
  final String createdAt;

  factory WeeklyReportChainStepModel.fromJson(Map<String, dynamic> json) {
    return WeeklyReportChainStepModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      actorUserId: (json['actorUserId'] as num?)?.toInt() ?? 0,
      actorRole: '${json['actorRole'] ?? ''}',
      action: '${json['action'] ?? ''}',
      comment: '${json['comment'] ?? ''}',
      createdAt: '${json['createdAt'] ?? ''}',
    );
  }
}

class WeeklyReportModel {
  const WeeklyReportModel({
    required this.id,
    this.userId = 0,
    this.userName = '',
    required this.periodType,
    required this.periodStart,
    required this.periodEnd,
    required this.sector,
    required this.departmentType,
    required this.status,
    required this.summary,
    required this.highlights,
    required this.risks,
    required this.nextPlan,
    required this.items,
    this.chainSteps = const [],
  });

  final int id;
  final int userId;
  final String userName;
  final String periodType;
  final String periodStart;
  final String periodEnd;
  final String sector;
  final String departmentType;
  final String status;
  final String summary;
  final String highlights;
  final String risks;
  final String nextPlan;
  final List<WeeklyReportItemModel> items;
  final List<WeeklyReportChainStepModel> chainSteps;

  factory WeeklyReportModel.fromJson(Map<String, dynamic> json) {
    return WeeklyReportModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      userName: '${json['userName'] ?? ''}',
      periodType: '${json['periodType'] ?? 'week'}',
      periodStart: '${json['periodStart'] ?? ''}',
      periodEnd: '${json['periodEnd'] ?? ''}',
      sector: '${json['sector'] ?? ''}',
      departmentType: '${json['departmentType'] ?? 'business'}',
      status: '${json['status'] ?? 'draft'}',
      summary: '${json['summary'] ?? ''}',
      highlights: '${json['highlights'] ?? ''}',
      risks: '${json['risks'] ?? ''}',
      nextPlan: '${json['nextPlan'] ?? ''}',
      items: (json['items'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) =>
                WeeklyReportItemModel.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
      chainSteps: (json['chainSteps'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => WeeklyReportChainStepModel.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList(growable: false),
    );
  }
}

class WeeklyMyBundle {
  const WeeklyMyBundle({
    required this.period,
    this.report,
    this.candidates = const [],
    this.techTree = const [],
    this.defaultSector = '',
    this.canViewDualTree,
  });

  final WeeklyPeriodRange period;
  final WeeklyReportModel? report;
  final List<WeeklyReportItemModel> candidates;
  final List<TechProductNode> techTree;
  final String defaultSector;
  final bool? canViewDualTree;
}

class WeeklyDualTreeRowModel {
  const WeeklyDualTreeRowModel({
    required this.marketSector,
    required this.marketTagL1,
    this.channels = const [],
    this.techProductL1 = '',
    this.techCapabilityL2 = '',
    this.techProducts = const [],
    this.techCapabilities = const [],
    this.marketTags = const [],
    this.rdTaskCount = 0,
    this.relatedTechProgress = const [],
    this.outcomes = const [],
    this.maxGrowth = 'medium',
    this.receivableTotal = 0,
    this.highlightedCount = 0,
    this.itemCount = 0,
    this.avgProgress = 0,
    this.items = const [],
  });

  final String marketSector;
  final String marketTagL1;
  final List<String> channels;
  final String techProductL1;
  final String techCapabilityL2;
  final List<String> techProducts;
  final List<String> techCapabilities;
  final List<String> marketTags;
  final int rdTaskCount;
  final List<String> relatedTechProgress;
  final List<String> outcomes;
  final String maxGrowth;
  final double receivableTotal;
  final int highlightedCount;
  final int itemCount;
  final int avgProgress;
  final List<WeeklyReportItemModel> items;

  factory WeeklyDualTreeRowModel.fromJson(Map<String, dynamic> json) {
    List<String> strList(Object? raw) => (raw as List? ?? const [])
        .map((e) => '$e'.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);

    return WeeklyDualTreeRowModel(
      marketSector: '${json['marketSector'] ?? ''}',
      marketTagL1: '${json['marketTagL1'] ?? ''}',
      channels: strList(json['channels']),
      techProductL1: '${json['techProductL1'] ?? ''}',
      techCapabilityL2: '${json['techCapabilityL2'] ?? ''}',
      techProducts: strList(json['techProducts']),
      techCapabilities: strList(json['techCapabilities']),
      marketTags: strList(json['marketTags']),
      rdTaskCount: (json['rdTaskCount'] as num?)?.toInt() ?? 0,
      relatedTechProgress: strList(json['relatedTechProgress']),
      outcomes: strList(json['outcomes']),
      maxGrowth: '${json['maxGrowth'] ?? 'medium'}',
      receivableTotal: (json['receivableTotal'] as num?)?.toDouble() ?? 0,
      highlightedCount: (json['highlightedCount'] as num?)?.toInt() ?? 0,
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
      avgProgress: (json['avgProgress'] as num?)?.toInt() ?? 0,
      items: (json['items'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) =>
                WeeklyReportItemModel.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
    );
  }
}

class WeeklyTextReportModel {
  WeeklyTextReportModel.fromJson(Map<String, dynamic> json)
    : periodStart = '${json['periodStart'] ?? ''}',
      periodEnd = '${json['periodEnd'] ?? ''}',
      sector = '${json['sector'] ?? ''}',
      sections = {
        '工作总结': '${json['summary'] ?? ''}',
        '亮点': '${json['highlights'] ?? ''}',
        '风险': '${json['risks'] ?? ''}',
        '下一步计划': '${json['nextPlan'] ?? ''}',
      };

  final String periodStart;
  final String periodEnd;
  final String sector;
  final Map<String, String> sections;
}

class WeeklyDualTreeReportModel {
  const WeeklyDualTreeReportModel({
    required this.period,
    this.sector = '',
    this.view = 'executive',
    this.groupBy = 'market',
    this.submittedCount = 0,
    this.totalItems = 0,
    this.highlighted = 0,
    this.receivableTotal = 0,
    this.rows = const [],
    this.textReports = const [],
  });

  final WeeklyPeriodRange period;
  final String sector;
  final String view;
  final String groupBy;
  final int submittedCount;
  final int totalItems;
  final int highlighted;
  final double receivableTotal;
  final List<WeeklyDualTreeRowModel> rows;
  final List<WeeklyTextReportModel> textReports;

  factory WeeklyDualTreeReportModel.fromJson(Map<String, dynamic> json) {
    return WeeklyDualTreeReportModel(
      period: WeeklyPeriodRange.fromJson(
        Map<String, dynamic>.from((json['period'] as Map?) ?? const {}),
      ),
      sector: '${json['sector'] ?? ''}',
      view: '${json['view'] ?? 'executive'}',
      groupBy: '${json['groupBy'] ?? 'market'}',
      submittedCount: (json['submittedCount'] as num?)?.toInt() ?? 0,
      totalItems: (json['totalItems'] as num?)?.toInt() ?? 0,
      highlighted: (json['highlighted'] as num?)?.toInt() ?? 0,
      receivableTotal: (json['receivableTotal'] as num?)?.toDouble() ?? 0,
      textReports: (json['textReports'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => WeeklyTextReportModel.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
      rows: (json['rows'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) =>
                WeeklyDualTreeRowModel.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
    );
  }
}

class WeeklyHybridSourceModel {
  const WeeklyHybridSourceModel({
    required this.reportId,
    required this.who,
    required this.sector,
    required this.submittedAt,
    required this.text,
  });

  final int reportId;
  final String who;
  final String sector;
  final String submittedAt;
  final String text;

  factory WeeklyHybridSourceModel.fromJson(Map<String, dynamic> json) {
    return WeeklyHybridSourceModel(
      reportId: (json['reportId'] as num?)?.toInt() ?? 0,
      who: '${json['who'] ?? ''}',
      sector: '${json['sector'] ?? ''}',
      submittedAt: '${json['submittedAt'] ?? ''}',
      text: '${json['text'] ?? ''}',
    );
  }
}

class WeeklyHybridCoordinationModel {
  const WeeklyHybridCoordinationModel({
    required this.projectName,
    required this.content,
    required this.owner,
    required this.urgency,
  });

  final String projectName;
  final String content;
  final String owner;
  final String urgency;

  factory WeeklyHybridCoordinationModel.fromJson(Map<String, dynamic> json) {
    return WeeklyHybridCoordinationModel(
      projectName: '${json['projectName'] ?? ''}',
      content: '${json['content'] ?? ''}',
      owner: '${json['owner'] ?? ''}',
      urgency: '${json['urgency'] ?? 'normal'}',
    );
  }
}

class WeeklyHybridProjectModel {
  const WeeklyHybridProjectModel({
    required this.projectKey,
    required this.projectName,
    required this.sourceType,
    this.proposalId,
    this.proposalKind = '',
    this.techProductL1 = '',
    this.techCapabilityL2 = '',
    this.progressPct,
    this.dueLabel = '',
    this.receivableTotal = 0,
    required this.marketProgress,
    required this.techProgress,
    required this.businessResult,
    required this.risks,
    required this.nextStep,
    this.coordinations = const [],
    this.hasConflict = false,
    this.conflictNote = '',
    this.sources = const [],
  });

  final String projectKey;
  final String projectName;
  final String sourceType; // proposal_bound | ai_matched | ai_pending
  final int? proposalId;
  final String proposalKind;
  final String techProductL1;
  final String techCapabilityL2;
  final int? progressPct;
  final String dueLabel;
  final double receivableTotal;
  final String marketProgress;
  final String techProgress;
  final String businessResult;
  final String risks;
  final String nextStep;
  final List<String> coordinations;
  final bool hasConflict;
  final String conflictNote;
  final List<WeeklyHybridSourceModel> sources;

  factory WeeklyHybridProjectModel.fromJson(Map<String, dynamic> json) {
    return WeeklyHybridProjectModel(
      projectKey: '${json['projectKey'] ?? ''}',
      projectName: '${json['projectName'] ?? ''}',
      sourceType: '${json['sourceType'] ?? 'ai_pending'}',
      proposalId: (json['proposalId'] as num?)?.toInt(),
      proposalKind: '${json['proposalKind'] ?? ''}',
      techProductL1: '${json['techProductL1'] ?? ''}',
      techCapabilityL2: '${json['techCapabilityL2'] ?? ''}',
      progressPct: (json['progressPct'] as num?)?.toInt(),
      dueLabel: '${json['dueLabel'] ?? ''}',
      receivableTotal: (json['receivableTotal'] as num?)?.toDouble() ?? 0,
      marketProgress: '${json['marketProgress'] ?? '本期未填报'}',
      techProgress: '${json['techProgress'] ?? '本期未填报'}',
      businessResult: '${json['businessResult'] ?? '本期未填报'}',
      risks: '${json['risks'] ?? '本期未填报'}',
      nextStep: '${json['nextStep'] ?? '本期未填报'}',
      coordinations: (json['coordinations'] as List? ?? const [])
          .map((e) => '$e')
          .where((e) => e.trim().isNotEmpty)
          .toList(growable: false),
      hasConflict: json['hasConflict'] == true,
      conflictNote: '${json['conflictNote'] ?? ''}',
      sources: (json['sources'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) =>
                WeeklyHybridSourceModel.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
    );
  }
}

class WeeklyHybridOverviewModel {
  const WeeklyHybridOverviewModel({
    required this.projectCount,
    required this.textReportCount,
    required this.boundItemCount,
    required this.coordinationCount,
    required this.pendingConfirmCount,
    required this.conflictCount,
    required this.receivableTotal,
    required this.confirmedSectors,
    required this.omittedSectors,
    required this.summaryText,
  });

  final int projectCount;
  final int textReportCount;
  final int boundItemCount;
  final int coordinationCount;
  final int pendingConfirmCount;
  final int conflictCount;
  final double receivableTotal;
  final List<String> confirmedSectors;
  final List<String> omittedSectors;
  final String summaryText;

  factory WeeklyHybridOverviewModel.fromJson(Map<String, dynamic> json) {
    return WeeklyHybridOverviewModel(
      projectCount: (json['projectCount'] as num?)?.toInt() ?? 0,
      textReportCount: (json['textReportCount'] as num?)?.toInt() ?? 0,
      boundItemCount: (json['boundItemCount'] as num?)?.toInt() ?? 0,
      coordinationCount: (json['coordinationCount'] as num?)?.toInt() ?? 0,
      pendingConfirmCount: (json['pendingConfirmCount'] as num?)?.toInt() ?? 0,
      conflictCount: (json['conflictCount'] as num?)?.toInt() ?? 0,
      receivableTotal: (json['receivableTotal'] as num?)?.toDouble() ?? 0,
      confirmedSectors: (json['confirmedSectors'] as List? ?? const [])
          .map((e) => '$e')
          .toList(growable: false),
      omittedSectors: (json['omittedSectors'] as List? ?? const [])
          .map((e) => '$e')
          .toList(growable: false),
      summaryText: '${json['summaryText'] ?? ''}',
    );
  }
}

class WeeklyHybridReportModel {
  const WeeklyHybridReportModel({
    required this.period,
    required this.sector,
    required this.status,
    required this.generatedBy,
    this.canConfirm = false,
    this.confirmedAt,
    required this.overview,
    required this.projects,
    required this.coordinations,
    this.markdown = '',
  });

  final WeeklyPeriodRange period;
  final String sector;
  final String status; // DRAFT | CONFIRMED | PUBLISHED
  final String generatedBy; // ai | fallback
  final bool canConfirm;
  final String? confirmedAt;
  final WeeklyHybridOverviewModel overview;
  final List<WeeklyHybridProjectModel> projects;
  final List<WeeklyHybridCoordinationModel> coordinations;
  final String markdown;

  factory WeeklyHybridReportModel.fromJson(Map<String, dynamic> json) {
    return WeeklyHybridReportModel(
      period: WeeklyPeriodRange.fromJson(
        Map<String, dynamic>.from((json['period'] as Map?) ?? const {}),
      ),
      sector: '${json['sector'] ?? ''}',
      status: '${json['status'] ?? 'DRAFT'}',
      generatedBy: '${json['generatedBy'] ?? 'ai'}',
      canConfirm: json['canConfirm'] == true,
      confirmedAt: json['confirmedAt']?.toString(),
      overview: WeeklyHybridOverviewModel.fromJson(
        Map<String, dynamic>.from((json['overview'] as Map?) ?? const {}),
      ),
      projects: (json['projects'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) =>
                WeeklyHybridProjectModel.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(growable: false),
      coordinations: (json['coordinations'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (e) => WeeklyHybridCoordinationModel.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList(growable: false),
      markdown: '${json['markdown'] ?? ''}',
    );
  }
}

class WeeklyReportHistoryItemModel {
  const WeeklyReportHistoryItemModel({
    required this.id,
    required this.periodType,
    required this.periodStart,
    required this.periodEnd,
    required this.sector,
    required this.status,
    required this.summary,
    required this.highlights,
    required this.risks,
    required this.nextPlan,
    required this.itemCount,
    required this.updatedAt,
  });

  final int id;
  final String periodType;
  final String periodStart;
  final String periodEnd;
  final String sector;
  final String status;
  final String summary;
  final String highlights;
  final String risks;
  final String nextPlan;
  final int itemCount;
  final String updatedAt;

  factory WeeklyReportHistoryItemModel.fromJson(Map<String, dynamic> json) {
    return WeeklyReportHistoryItemModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      periodType: '${json['periodType'] ?? 'week'}',
      periodStart: '${json['periodStart'] ?? ''}',
      periodEnd: '${json['periodEnd'] ?? ''}',
      sector: '${json['sector'] ?? ''}',
      status: '${json['status'] ?? 'draft'}',
      summary: '${json['summary'] ?? ''}',
      highlights: '${json['highlights'] ?? ''}',
      risks: '${json['risks'] ?? ''}',
      nextPlan: '${json['nextPlan'] ?? ''}',
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
      updatedAt: '${json['updatedAt'] ?? ''}',
    );
  }
}

class WeeklyReviewedHistoryItemModel {
  const WeeklyReviewedHistoryItemModel({
    required this.reportId,
    required this.periodStart,
    required this.periodEnd,
    required this.sector,
    required this.authorName,
    required this.reportStatus,
    required this.action,
    required this.comment,
    required this.reviewedAt,
    required this.summary,
  });

  final int reportId;
  final String periodStart;
  final String periodEnd;
  final String sector;
  final String authorName;
  final String reportStatus;
  final String action;
  final String comment;
  final String reviewedAt;
  final String summary;

  factory WeeklyReviewedHistoryItemModel.fromJson(Map<String, dynamic> json) {
    return WeeklyReviewedHistoryItemModel(
      reportId: (json['reportId'] as num?)?.toInt() ?? 0,
      periodStart: '${json['periodStart'] ?? ''}',
      periodEnd: '${json['periodEnd'] ?? ''}',
      sector: '${json['sector'] ?? ''}',
      authorName: '${json['authorName'] ?? ''}',
      reportStatus: '${json['reportStatus'] ?? ''}',
      action: '${json['action'] ?? ''}',
      comment: '${json['comment'] ?? ''}',
      reviewedAt: '${json['reviewedAt'] ?? ''}',
      summary: '${json['summary'] ?? ''}',
    );
  }
}

class WeeklyHybridHistoryItemModel {
  const WeeklyHybridHistoryItemModel({
    required this.periodType,
    required this.periodStart,
    required this.periodEnd,
    required this.label,
    required this.sector,
    required this.status,
    required this.generatedBy,
    required this.projectCount,
    required this.summaryText,
    required this.updatedAt,
  });

  final String periodType;
  final String periodStart;
  final String periodEnd;
  final String label;
  final String sector;
  final String status;
  final String generatedBy;
  final int projectCount;
  final String summaryText;
  final String updatedAt;

  factory WeeklyHybridHistoryItemModel.fromJson(Map<String, dynamic> json) {
    return WeeklyHybridHistoryItemModel(
      periodType: '${json['periodType'] ?? 'week'}',
      periodStart: '${json['periodStart'] ?? ''}',
      periodEnd: '${json['periodEnd'] ?? ''}',
      label: '${json['label'] ?? ''}',
      sector: '${json['sector'] ?? ''}',
      status: '${json['status'] ?? 'DRAFT'}',
      generatedBy: '${json['generatedBy'] ?? 'ai'}',
      projectCount: (json['projectCount'] as num?)?.toInt() ?? 0,
      summaryText: '${json['summaryText'] ?? ''}',
      updatedAt: '${json['updatedAt'] ?? ''}',
    );
  }
}
