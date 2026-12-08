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
  });

  final WeeklyPeriodRange period;
  final WeeklyReportModel? report;
  final List<WeeklyReportItemModel> candidates;
  final List<TechProductNode> techTree;
  final String defaultSector;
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
