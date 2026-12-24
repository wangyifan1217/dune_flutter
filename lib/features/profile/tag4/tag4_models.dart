import 'package:flutter/material.dart';

import '../work_profile_service.dart';
import 'tag4_dune_people.dart' show tag4IsLowGrade;
import 'tag4_lighthouse.dart';

const String tag4CenterScreenId = 'B2TAG4';

enum Tag4Perspective { personal, manager, executive }

enum Tag4DimensionKind { task, collaboration, knowledge, ai }

/// 标签四三视角访问权限（基于沙丘 AuthSession、HR 绩效权限与工作画像团队权限综合判定）。
class Tag4Access {
  const Tag4Access({
    this.canViewPersonal = true,
    this.canViewManager = false,
    this.canViewExecutive = false,
    this.canViewPayrollReport = false,
    this.canViewAs = false,
  });

  final bool canViewPersonal;
  final bool canViewManager;
  final bool canViewExecutive;
  final bool canViewPayrollReport;

  /// 可以切换成任意员工的个人视角（后端 org_user.tag4_view_as 独立授权）。
  final bool canViewAs;

  List<Tag4Perspective> get allowedPerspectives => <Tag4Perspective>[
    if (canViewPersonal) Tag4Perspective.personal,
    if (canViewManager) Tag4Perspective.manager,
    if (canViewExecutive) Tag4Perspective.executive,
  ];

  bool allows(Tag4Perspective perspective) => switch (perspective) {
    Tag4Perspective.personal => canViewPersonal,
    Tag4Perspective.manager => canViewManager,
    Tag4Perspective.executive => canViewExecutive,
  };
}

enum RewardPenaltyKind { reward, penalty }

enum RewardPenaltyValueType { money, points, text }

class Tag4DimensionScore {
  const Tag4DimensionScore({
    required this.name,
    required this.score,
    this.hasData = true,
    required this.hint,
    required this.color,
    this.kind,
    this.status = 'ready',
    this.evidence = const [],
  });

  final String name;
  final int score; // 0 ~ 100
  final bool hasData;
  final String hint;
  final Color color;
  final Tag4DimensionKind? kind;
  final String status;
  final List<Tag4DimensionEvidence> evidence;

  String get statusLabel => switch (status) {
    'partial' => '部分数据',
    'no_samples' => '暂无有效样本',
    'unavailable' => '数据源不可用',
    _ => '已评分',
  };
}

class Tag4DimensionEvidence {
  const Tag4DimensionEvidence({
    required this.source,
    required this.label,
    required this.numerator,
    required this.denominator,
    this.weight,
  });

  final String source;
  final String label;
  final num? numerator;
  final num? denominator;
  final num? weight;
}

class Tag4OrganizationDepartment {
  const Tag4OrganizationDepartment({
    required this.id,
    required this.parentId,
    required this.name,
  });

  final int id;
  final int? parentId;
  final String name;
}

class Tag4SalaryItem {
  const Tag4SalaryItem({
    required this.label,
    required this.amount,
    required this.note,
    this.isDeduction = false,
    this.accentColor,
  });

  final String label;
  final double amount;
  final String note;
  final bool isDeduction;
  final Color? accentColor;
}

class Tag4RewardPenaltyRecord {
  const Tag4RewardPenaltyRecord({
    required this.id,
    required this.date,
    required this.title,
    required this.kind,
    required this.amount,
    required this.category,
    required this.refCode,
    required this.detail,
    required this.issuer,
    this.valueType = RewardPenaltyValueType.money,
    this.sourceValue = '',
  });

  final String id;
  final String date;
  final String title;
  final RewardPenaltyKind kind;
  final double amount;
  final String category;
  final String refCode;
  final String detail;
  final String issuer;
  final RewardPenaltyValueType valueType;
  final String sourceValue;
  bool get isMonetary => valueType == RewardPenaltyValueType.money;
  String displayValue({required bool masked}) {
    if (masked) return '****';
    if (valueType == RewardPenaltyValueType.text) return sourceValue;
    if (valueType == RewardPenaltyValueType.points) {
      final value = amount == amount.roundToDouble()
          ? amount.toInt().toString()
          : amount.toString();
      return '${kind == RewardPenaltyKind.reward ? '+' : '-'}$value 分';
    }
    return formatTag4Currency(
      kind == RewardPenaltyKind.reward ? amount : -amount,
      masked: false,
      showSign: true,
    );
  }
}

class Tag4TeamMember {
  const Tag4TeamMember({
    required this.id,
    this.userId = 0,
    this.departmentId = 0,
    this.hasPayroll = true,
    this.scoringProfile = '',
    this.hasOnTimeData = true,
    this.rewardTotal = 0,
    this.penaltyTotal = 0,
    this.taskDone = 0,
    this.taskTotal = 0,
    this.taskOverdue = 0,
    required this.name,
    required this.role,
    this.department = '数字化研发中心',
    required this.grade,
    required this.coefficient,
    required this.netSalary,
    required this.rewardPenaltyNet,
    required this.onTimeRate,
    required this.tags,
    required this.highlight,
    required this.needsAttention,
    required this.recentRecord,
    this.dimensions = const [],
    this.avatarPreset,
    this.avatarObjectKey,
    this.avatarUrl,
    this.performance,
  });

  final String id;
  final int userId;
  final int departmentId;
  final bool hasPayroll;
  final String scoringProfile;
  final bool hasOnTimeData;
  final double rewardTotal;
  final double penaltyTotal;
  final int taskDone;
  final int taskTotal;
  final int taskOverdue;
  final String name;
  final String role;
  final String department;
  final String grade;
  final double coefficient;
  final double netSalary;
  final double rewardPenaltyNet;
  final int onTimeRate;
  final List<String> tags;
  final String highlight;
  final bool needsAttention;
  final String recentRecord;
  final List<Tag4DimensionScore> dimensions;
  final String? avatarPreset;
  final String? avatarObjectKey;
  final String? avatarUrl;

  /// 当月绩效考核的环节、得分和指标；没有记录或没有权限为 null。
  final Tag4Performance? performance;

  /// 人事接口没给到这个人的结果时，用授权补充的结果把档位补齐。
  Tag4TeamMember withPerformance(Tag4Performance extra) {
    final graded = extra.grade.isNotEmpty;
    return Tag4TeamMember(
      id: id,
      userId: userId,
      departmentId: departmentId,
      hasPayroll: hasPayroll,
      scoringProfile: scoringProfile,
      hasOnTimeData: hasOnTimeData,
      rewardTotal: rewardTotal,
      penaltyTotal: penaltyTotal,
      taskDone: taskDone,
      taskTotal: taskTotal,
      taskOverdue: taskOverdue,
      name: name,
      role: role,
      department: department,
      grade: graded ? extra.grade : grade,
      coefficient: graded ? extra.coefficient ?? coefficient : coefficient,
      netSalary: netSalary,
      rewardPenaltyNet: rewardPenaltyNet,
      onTimeRate: onTimeRate,
      tags: tags,
      highlight: highlight,
      needsAttention:
          needsAttention || (graded && tag4IsLowGrade(extra.grade)),
      recentRecord: recentRecord,
      dimensions: dimensions,
      avatarPreset: avatarPreset,
      avatarObjectKey: avatarObjectKey,
      avatarUrl: avatarUrl,
      performance: extra,
    );
  }
}

class Tag4PendingDecision {
  const Tag4PendingDecision({
    required this.id,
    this.userId = 0,
    this.hasAmount = true,
    required this.memberName,
    required this.title,
    required this.kind,
    required this.amount,
    required this.reason,
    required this.submittedAt,
  });

  final String id;
  final int userId;
  final bool hasAmount;
  final String memberName;
  final String title;
  final RewardPenaltyKind kind;
  final double amount;
  final String reason;
  final String submittedAt;
}

class Tag4DepartmentSummary {
  const Tag4DepartmentSummary({
    required this.name,
    this.id = 0,
    required this.headcount,
    required this.totalPayroll,
    required this.avgCoefficient,
    required this.rewardTotal,
    required this.penaltyTotal,
    required this.topTag,
    required this.color,
  });

  final String name;
  final int id;
  final int headcount;
  final double totalPayroll;
  final double avgCoefficient;
  final double rewardTotal;
  final double penaltyTotal;
  final String topTag;
  final Color color;

  double get netRewardPenalty => rewardTotal - penaltyTotal;
}

class Tag4GradeBucket {
  const Tag4GradeBucket({
    required this.grade,
    required this.count,
    required this.ratio,
    required this.color,
  });

  final String grade;
  final int count;
  final double ratio;
  final Color color;
}

class Tag4CompanyAlert {
  const Tag4CompanyAlert({
    required this.title,
    this.userId,
    required this.department,
    required this.summary,
    required this.isPositive,
    required this.amountLabel,
  });

  final String title;
  final int? userId;
  final String department;
  final String summary;
  final bool isPositive;
  final String amountLabel;
}

enum Tag4GanttStatus {
  completed('已完成', Color(0xFF2F8F7E)),
  inProgress('推进中', Color(0xFF7B5CD8)),
  delayed('风险预警', Color(0xFFC2453A)),
  upcoming('待启动', Color(0xFF7D8596));

  const Tag4GanttStatus(this.label, this.color);

  final String label;
  final Color color;
}

class Tag4GanttMilestone {
  const Tag4GanttMilestone({
    required this.day,
    required this.label,
    required this.isReward,
    required this.amountText,
  });

  final int day;
  final String label;
  final bool isReward;
  final String amountText;
}

class Tag4GanttItem {
  const Tag4GanttItem({
    required this.id,
    required this.title,
    required this.ownerLabel,
    required this.detail,
    required this.startDay,
    required this.endDay,
    required this.progress,
    required this.status,
    required this.color,
    this.milestone,
    this.category = '',
    this.department = '',
    this.ownerUserId,
    this.departmentId,
  });

  final String id;
  final String title;
  final String ownerLabel;
  final String detail;
  final int startDay;
  final int endDay;
  final double progress;
  final Tag4GanttStatus status;
  final Color color;
  final Tag4GanttMilestone? milestone;
  final String category;
  final String department;
  final int? ownerUserId;
  final int? departmentId;
}

class Tag4MonthSnapshot {
  const Tag4MonthSnapshot({
    required this.monthKey,
    required this.monthLabel,
    required this.totalDays,
    required this.todayDay,
    this.isLiveData = false,
    this.hasPayrollData = true,
    this.hasRewardSource = true,
    this.loadedSources = const <String>[],
    this.access = const Tag4Access(),
    this.organization = const [],
    this.scoringProfile = '',
    this.windowDays = 30,
    this.windowLabel = '近 30 天',
    this.hasTaskOnTimeData = true,
    this.hasScopedTaskSource = true,
    this.subjectUserId = 0,
    this.trend = const [],
    this.taskDone = 0,
    this.taskTotal = 0,
    this.taskOverdue = 0,
    required this.userName,
    required this.userTitle,
    required this.grade,
    required this.coefficient,
    required this.grossSalary,
    required this.netSalary,
    required this.rewardPenaltyNet,
    required this.payrollStatus,
    required this.taskOnTimeRate,
    required this.personalTags,
    required this.dimensions,
    required this.salaryItems,
    required this.rewardPenaltyRecords,
    required this.personalGantt,
    required this.teamName,
    required this.teamBudgetUsage,
    required this.teamMembers,
    required this.pendingDecisions,
    required this.teamGantt,
    required this.companyTotalPayroll,
    required this.companyPayrollMom,
    required this.companyHeadcount,
    required this.companyRewardTotal,
    required this.companyPenaltyTotal,
    required this.companyEfficiencyRatio,
    required this.departments,
    required this.gradeDistribution,
    required this.companyAlerts,
    required this.companyGantt,
    required this.companyDirectory,
    this.performance,
  });

  final String monthKey;

  /// 个人视角里这个人当月的绩效考核；其他视角在各成员身上。
  final Tag4Performance? performance;
  final String monthLabel;
  final int totalDays;
  final int todayDay;
  final bool isLiveData;
  final bool hasPayrollData;
  final bool hasRewardSource;
  final List<String> loadedSources;
  final Tag4Access access;
  final List<Tag4OrganizationDepartment> organization;
  final String scoringProfile;
  final int windowDays;
  final String windowLabel;
  final bool hasTaskOnTimeData;
  final bool hasScopedTaskSource;

  /// 个人视角看的是谁；切换员工视角时不是登录人自己。
  final int subjectUserId;

  /// 截至所选月份的近 12 个月：完成任务、会议、纪要、知识文档。
  final List<WorkProfileTrendPoint> trend;
  final int taskDone;
  final int taskTotal;
  final int taskOverdue;

  // 员工本人视角
  final String userName;
  final String userTitle;
  final String grade;
  final double coefficient;
  final double grossSalary;
  final double netSalary;
  final double rewardPenaltyNet;
  final String payrollStatus;
  final int taskOnTimeRate;
  final List<String> personalTags;
  final List<Tag4DimensionScore> dimensions;
  final List<Tag4SalaryItem> salaryItems;
  final List<Tag4RewardPenaltyRecord> rewardPenaltyRecords;
  final List<Tag4GanttItem> personalGantt;

  // 主管团队视角
  final String teamName;
  final double teamBudgetUsage;
  final List<Tag4TeamMember> teamMembers;
  final List<Tag4PendingDecision> pendingDecisions;
  final List<Tag4GanttItem> teamGantt;

  // 老板 / HR 全局视角
  final double companyTotalPayroll;
  final double companyPayrollMom;
  final int companyHeadcount;
  final double companyRewardTotal;
  final double companyPenaltyTotal;
  final String companyEfficiencyRatio;
  final List<Tag4DepartmentSummary> departments;
  final List<Tag4GradeBucket> gradeDistribution;
  final List<Tag4CompanyAlert> companyAlerts;
  final List<Tag4GanttItem> companyGantt;
  final List<Tag4TeamMember> companyDirectory;
}

/// 生成结合沙丘当前业务口径的高保真多月份示例数据（后续可直接替换为后端 API）。
abstract final class Tag4MockRepository {
  static const List<String> availableMonths = <String>[
    '2026-12',
    '2026-11',
    '2026-10',
  ];

  static Tag4MonthSnapshot load({
    required String monthKey,
    required String userName,
  }) {
    final safeName = userName.trim().isEmpty ? '沙丘成员' : userName.trim();
    final factor = switch (monthKey) {
      '2026-11' => 0.96,
      '2026-10' => 0.92,
      _ => 1.0,
    };
    final monthLabel = switch (monthKey) {
      '2026-11' => '2026年11月',
      '2026-10' => '2026年10月',
      _ => '2026年12月',
    };
    final payrollStatus = monthKey == '2026-12' ? '已核算 · 预计本月15日发放' : '已发放至工资卡';
    final grade = monthKey == '2026-10' ? 'A+' : 'S';
    final coef = monthKey == '2026-10' ? 1.15 : 1.20;
    final bonus = monthKey == '2026-12'
        ? 2000.0
        : (monthKey == '2026-11' ? 1200.0 : 800.0);
    final penalty = monthKey == '2026-12' ? 200.0 : 0.0;
    final baseSalary = 14000.0;
    final perfSalary = (4500.0 * coef).roundToDouble();
    final allowance = 650.0;
    final socialInsurance = 2180.0;
    final tax = (1120.0 * factor).roundToDouble();
    final gross = baseSalary + perfSalary + allowance + bonus;
    final net = gross - socialInsurance - tax - penalty;

    final totalDays = monthKey == '2026-11' ? 30 : 31;
    final todayDay = monthKey == '2026-12' ? 18 : totalDays;
    final isCurrentMonth = monthKey == '2026-12';

    return Tag4MonthSnapshot(
      monthKey: monthKey,
      monthLabel: monthLabel,
      totalDays: totalDays,
      todayDay: todayDay,
      userName: safeName,
      userTitle: '核心业务骨干 · 数字化研发中心',
      grade: grade,
      coefficient: coef,
      grossSalary: gross,
      netSalary: net,
      rewardPenaltyNet: bonus - penalty,
      payrollStatus: payrollStatus,
      taskOnTimeRate: monthKey == '2026-10' ? 93 : 96,
      personalTags: const <String>['交付稳健', 'AI 先锋', '跨部门协同', '知识库贡献'],
      dimensions: <Tag4DimensionScore>[
        Tag4DimensionScore(
          name: '任务交付力',
          score: monthKey == '2026-12' ? 96 : (monthKey == '2026-11' ? 92 : 87),
          hint: '主任务按期完成率 96% · 0 严重逾期',
          color: const Color(0xFF7B5CD8),
        ),
        Tag4DimensionScore(
          name: '协同响应力',
          score: monthKey == '2026-12' ? 94 : (monthKey == '2026-11' ? 89 : 91),
          hint: '审批平均响应 1.2h · IM 协作高效',
          color: const Color(0xFF3B6E96),
        ),
        Tag4DimensionScore(
          name: '知识沉淀力',
          score: monthKey == '2026-12' ? 89 : (monthKey == '2026-11' ? 84 : 78),
          hint: '本月沉淀 4 篇知识文档 · 会议闭环 100%',
          color: const Color(0xFF2F8F7E),
        ),
        Tag4DimensionScore(
          name: 'AI 提效力',
          score: monthKey == '2026-12' ? 95 : (monthKey == '2026-11' ? 88 : 82),
          hint: 'Turtle 深度辅助分析 28 次 · 提效显著',
          color: const Color(0xFFB07A2B),
        ),
      ],
      salaryItems: <Tag4SalaryItem>[
        Tag4SalaryItem(
          label: '基本岗位薪资',
          amount: baseSalary,
          note: '固定月薪 · 职级 P6',
          accentColor: const Color(0xFF7B5CD8),
        ),
        Tag4SalaryItem(
          label: '月度绩效工资',
          amount: perfSalary,
          note: '基准 ¥4,500 × 绩效系数 ${coef.toStringAsFixed(2)}（$grade 档）',
          accentColor: const Color(0xFF3B6E96),
        ),
        Tag4SalaryItem(
          label: '专项激励与奖金',
          amount: bonus,
          note: '关联沙丘奖惩单据合计',
          accentColor: const Color(0xFFB07A2B),
        ),
        Tag4SalaryItem(
          label: '餐补与全勤津贴',
          amount: allowance,
          note: '工作日餐补 + 交通补贴',
          accentColor: const Color(0xFF2F8F7E),
        ),
        Tag4SalaryItem(
          label: '五险一金（个人）',
          amount: socialInsurance,
          note: '社保 + 公积金 12% 代扣',
          isDeduction: true,
        ),
        Tag4SalaryItem(
          label: '个人所得税预扣',
          amount: tax,
          note: '累计预扣法（含专项附加扣除）',
          isDeduction: true,
        ),
        if (penalty > 0)
          Tag4SalaryItem(
            label: '流程超时扣罚',
            amount: penalty,
            note: '关联 1 条考勤/流程惩戒单',
            isDeduction: true,
          ),
      ],
      rewardPenaltyRecords: <Tag4RewardPenaltyRecord>[
        Tag4RewardPenaltyRecord(
          id: 'rp-1',
          date: '$monthKey-06',
          title: 'Turtle AI 工作区上线攻坚专项嘉奖',
          kind: RewardPenaltyKind.reward,
          amount: monthKey == '2026-12' ? 1500 : 800,
          category: '项目专项奖',
          refCode: 'PRJ-2026-1206',
          detail: '提前 3 天完成核心能力交付并保障全员平稳切换，经部门主管提报、终审通过给予现金专项激励。',
          issuer: '研发中心 · 终审通过',
        ),
        Tag4RewardPenaltyRecord(
          id: 'rp-2',
          date: '$monthKey-03',
          title: '知识库高价值沉淀之星',
          kind: RewardPenaltyKind.reward,
          amount: monthKey == '2026-12' ? 500 : 400,
          category: '知识激励',
          refCode: 'KB-2026-1182',
          detail: '输出《沙丘工作流与 AI 协同最佳实践》被团队引用 34 次，纳入公司月度知识标杆奖励。',
          issuer: '行政人事部 · 知识委员会',
        ),
        if (penalty > 0)
          Tag4RewardPenaltyRecord(
            id: 'rp-3',
            date: '$monthKey-02',
            title: '跨部门审批节点超时提醒扣罚',
            kind: RewardPenaltyKind.penalty,
            amount: penalty,
            category: '流程规范',
            refCode: 'APV-2026-8841',
            detail: '1 笔采购提案初审超过 SLA 48 小时未处理，按《沙丘审批时效管理办法》记录轻微扣罚。',
            issuer: '效能督办 · 自动核验',
          ),
      ],
      personalGantt: <Tag4GanttItem>[
        Tag4GanttItem(
          id: 'pg-1',
          title: 'Turtle AI 工作区上线攻坚',
          ownerLabel: '核心项目 · PRJ-1206',
          detail: '提前 3 天完成核心能力交付并保障全员平稳切换，触发专项现金嘉奖。',
          startDay: 1,
          endDay: 10,
          progress: 1.0,
          status: Tag4GanttStatus.completed,
          color: const Color(0xFF2F8F7E),
          milestone: Tag4GanttMilestone(
            day: 9,
            label: '专项嘉奖',
            isReward: true,
            amountText: isCurrentMonth ? '+¥1,500' : '+¥800',
          ),
        ),
        Tag4GanttItem(
          id: 'pg-2',
          title: '跨部门采购审批 SLA 治理',
          ownerLabel: '协同流程 · APV-8841',
          detail: '1 笔采购提案初审超时触发提醒扣罚，后续已补齐自动提醒规则。',
          startDay: 2,
          endDay: 13,
          progress: 1.0,
          status: penalty > 0
              ? Tag4GanttStatus.delayed
              : Tag4GanttStatus.completed,
          color: penalty > 0
              ? const Color(0xFFC2453A)
              : const Color(0xFF3B6E96),
          milestone: penalty > 0
              ? Tag4GanttMilestone(
                  day: 6,
                  label: 'SLA 超时扣罚',
                  isReward: false,
                  amountText: '-¥${penalty.toStringAsFixed(0)}',
                )
              : null,
        ),
        Tag4GanttItem(
          id: 'pg-3',
          title: '沙丘知识库最佳实践沉淀',
          ownerLabel: '知识贡献 · KB-1182',
          detail: '输出 4 篇高频复用文档并被引用 34 次，入选月度知识激励榜单。',
          startDay: 7,
          endDay: 19,
          progress: isCurrentMonth ? 0.88 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF7B5CD8),
          milestone: Tag4GanttMilestone(
            day: 14,
            label: '知识之星',
            isReward: true,
            amountText: isCurrentMonth ? '+¥500' : '+¥400',
          ),
        ),
        Tag4GanttItem(
          id: 'pg-4',
          title: '标签四 · 薪酬奖惩三视角驾驶舱',
          ownerLabel: '重点需求 · TAG4-01',
          detail: '打通个人、主管、老板/HR 三视角联动视图与甘特可视化体验。',
          startDay: 13,
          endDay: 26,
          progress: isCurrentMonth ? 0.68 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF3B6E96),
        ),
        Tag4GanttItem(
          id: 'pg-5',
          title: '年度效能复盘与 Q1 预算对齐',
          ownerLabel: '规划排期 · OKR-Q1',
          detail: '面向新季度目标拆解人效指标、AI 提效口径与激励池建议。',
          startDay: 22,
          endDay: totalDays,
          progress: isCurrentMonth ? 0.15 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.upcoming
              : Tag4GanttStatus.completed,
          color: const Color(0xFFB07A2B),
        ),
      ],
      teamName: '数字化产品与研发组（12人）',
      teamBudgetUsage: monthKey == '2026-12' ? 0.942 : 0.915,
      teamMembers: <Tag4TeamMember>[
        Tag4TeamMember(
          id: 'm1',
          name: safeName,
          role: '核心负责人',
          grade: grade,
          coefficient: coef,
          netSalary: net,
          rewardPenaltyNet: bonus - penalty,
          onTimeRate: 96,
          tags: const ['交付稳健', 'AI 先锋', '跨部门协同'],
          highlight: '本月主导重点版本上线，任务闭环率团队第 1。',
          needsAttention: false,
          recentRecord: '专项嘉奖 +¥${bonus.toStringAsFixed(0)}',
        ),
        const Tag4TeamMember(
          id: 'm2',
          name: '林知夏',
          role: '高级前端工程师',
          grade: 'A+',
          coefficient: 1.15,
          netSalary: 17420,
          rewardPenaltyNet: 1200,
          onTimeRate: 95,
          tags: ['体验极致', '响应迅速'],
          highlight: '灯塔与桌面端体验优化收获多条业务好评。',
          needsAttention: false,
          recentRecord: '季度体验之星 +¥1,200',
        ),
        const Tag4TeamMember(
          id: 'm3',
          name: '周明远',
          role: '后端架构师',
          grade: 'A+',
          coefficient: 1.15,
          netSalary: 19850,
          rewardPenaltyNet: 1000,
          onTimeRate: 94,
          tags: ['系统稳定', '架构担当'],
          highlight: '完成消息推送与核心服务架构升级，本月服务可用率 99.98%。',
          needsAttention: false,
          recentRecord: '稳定性保障奖 +¥1,000',
        ),
        const Tag4TeamMember(
          id: 'm4',
          name: '陈语安',
          role: '业务产品经理',
          grade: 'A',
          coefficient: 1.05,
          netSalary: 15200,
          rewardPenaltyNet: 500,
          onTimeRate: 91,
          tags: ['需求清晰', '文档规范'],
          highlight: '梳理人事标签四与审批闭环方案，推进顺畅。',
          needsAttention: false,
          recentRecord: '知识沉淀奖 +¥500',
        ),
        const Tag4TeamMember(
          id: 'm5',
          name: '赵子墨',
          role: '测试开发工程师',
          grade: 'B+',
          coefficient: 1.00,
          netSalary: 13680,
          rewardPenaltyNet: 0,
          onTimeRate: 88,
          tags: ['回归严谨', '自动化'],
          highlight: '搭建自动化冒烟回归用例，整体表现平稳。',
          needsAttention: false,
          recentRecord: '本月无奖惩变动',
        ),
        const Tag4TeamMember(
          id: 'm6',
          name: '许嘉禾',
          role: '初级工程师',
          grade: 'C',
          coefficient: 0.85,
          netSalary: 10120,
          rewardPenaltyNet: -300,
          onTimeRate: 76,
          tags: ['需辅导跟进', '超时预警'],
          highlight: '连续两周有 2 项任务逾期，建议本周安排 1v1 辅导。',
          needsAttention: true,
          recentRecord: '任务逾期扣罚 -¥300',
        ),
      ],
      pendingDecisions: const <Tag4PendingDecision>[
        Tag4PendingDecision(
          id: 'pd-1',
          memberName: '林知夏',
          title: '桌面端流畅体验专项激励',
          kind: RewardPenaltyKind.reward,
          amount: 1000,
          reason: '独立定位并修复桌面端水印重绘与内存占用瓶颈，显著改善全员客户端体验。',
          submittedAt: '今天 10:20',
        ),
        Tag4PendingDecision(
          id: 'pd-2',
          memberName: '许嘉禾',
          title: '周报与任务节点连续逾期扣罚',
          kind: RewardPenaltyKind.penalty,
          amount: 200,
          reason: '本月累计 2 次未按期更新主任务进度，触发部门效能规范提醒。',
          submittedAt: '昨天 18:05',
        ),
      ],
      companyTotalPayroll: (2486000.0 * factor).roundToDouble(),
      companyPayrollMom: monthKey == '2026-12' ? 3.2 : 1.4,
      companyHeadcount: 146,
      companyRewardTotal: (68500.0 * factor).roundToDouble(),
      companyPenaltyTotal: (9400.0 * factor).roundToDouble(),
      companyEfficiencyRatio: monthKey == '2026-12' ? '4.86x' : '4.62x',
      departments: <Tag4DepartmentSummary>[
        Tag4DepartmentSummary(
          name: '业务增长部',
          headcount: 42,
          totalPayroll: (762000 * factor).roundToDouble(),
          avgCoefficient: 1.12,
          rewardTotal: 28500,
          penaltyTotal: 2100,
          topTag: '业绩领跑',
          color: const Color(0xFF7B5CD8),
        ),
        Tag4DepartmentSummary(
          name: '产品研发中心',
          headcount: 38,
          totalPayroll: (748000 * factor).roundToDouble(),
          avgCoefficient: 1.09,
          rewardTotal: 19200,
          penaltyTotal: 1800,
          topTag: 'AI 提效标杆',
          color: const Color(0xFF3B6E96),
        ),
        Tag4DepartmentSummary(
          name: '供应链与运营部',
          headcount: 34,
          totalPayroll: (498000 * factor).roundToDouble(),
          avgCoefficient: 1.04,
          rewardTotal: 11800,
          penaltyTotal: 3200,
          topTag: '履约稳健',
          color: const Color(0xFFB07A2B),
        ),
        Tag4DepartmentSummary(
          name: '财务与法务部',
          headcount: 18,
          totalPayroll: (286000 * factor).roundToDouble(),
          avgCoefficient: 1.06,
          rewardTotal: 5400,
          penaltyTotal: 900,
          topTag: '合规零差错',
          color: const Color(0xFF2F8F7E),
        ),
        Tag4DepartmentSummary(
          name: '行政与人事部',
          headcount: 14,
          totalPayroll: (192000 * factor).roundToDouble(),
          avgCoefficient: 1.05,
          rewardTotal: 3600,
          penaltyTotal: 1400,
          topTag: '服务响应快',
          color: const Color(0xFF8C5A91),
        ),
      ],
      gradeDistribution: const <Tag4GradeBucket>[
        Tag4GradeBucket(
          grade: 'S',
          count: 16,
          ratio: 0.11,
          color: Color(0xFF7B5CD8),
        ),
        Tag4GradeBucket(
          grade: 'A+',
          count: 32,
          ratio: 0.22,
          color: Color(0xFF5A458F),
        ),
        Tag4GradeBucket(
          grade: 'A',
          count: 54,
          ratio: 0.37,
          color: Color(0xFF3B6E96),
        ),
        Tag4GradeBucket(
          grade: 'B+',
          count: 29,
          ratio: 0.20,
          color: Color(0xFF2F8F7E),
        ),
        Tag4GradeBucket(
          grade: 'B',
          count: 11,
          ratio: 0.07,
          color: Color(0xFFB07A2B),
        ),
        Tag4GradeBucket(
          grade: 'C/待改善',
          count: 4,
          ratio: 0.03,
          color: Color(0xFFC2453A),
        ),
      ],
      companyAlerts: const <Tag4CompanyAlert>[
        Tag4CompanyAlert(
          title: '双十二大促业务增量团队嘉奖',
          department: '业务增长部',
          summary: '本月销售额超额完成 118%，批复团队专项奖金池并计入本月工资核算。',
          isPositive: true,
          amountLabel: '+¥28,500',
        ),
        Tag4CompanyAlert(
          title: '全公司 4 名员工触发连续逾期预警',
          department: '供应链 / 研发中心',
          summary: '任务按期率低于 80% 且存在审批超时，建议 HR 协同直属主管在本周完成面谈。',
          isPositive: false,
          amountLabel: '待面谈 4 人',
        ),
        Tag4CompanyAlert(
          title: '高潜骨干年度调薪候选池已更新',
          department: '全公司',
          summary: '连续 3 个月获评 S / A+ 且具备「跨部门协同」「AI 先锋」标签共 11 人。',
          isPositive: true,
          amountLabel: '11 位高潜',
        ),
      ],
      teamGantt: <Tag4GanttItem>[
        Tag4GanttItem(
          id: 'tg-1',
          title: '沙丘智能工作区桌面端体验升级',
          ownerLabel: '$safeName · 负荷 92%',
          detail: '完成核心交互体验升级与响应提速，助力全员日常协作更顺畅。',
          startDay: 2,
          endDay: 21,
          progress: isCurrentMonth ? 0.86 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF7B5CD8),
          milestone: const Tag4GanttMilestone(
            day: 12,
            label: '里程碑嘉奖',
            isReward: true,
            amountText: '+¥1,500',
          ),
        ),
        Tag4GanttItem(
          id: 'tg-2',
          title: '灯塔数据看板 & 交互动效升级',
          ownerLabel: '林知夏 · 负荷 88%',
          detail: '重构图表动效与多端适配，获业务侧 5 星体验反馈。',
          startDay: 1,
          endDay: 17,
          progress: 1.0,
          status: Tag4GanttStatus.completed,
          color: const Color(0xFF2F8F7E),
          milestone: const Tag4GanttMilestone(
            day: 16,
            label: '体验之星',
            isReward: true,
            amountText: '+¥1,200',
          ),
        ),
        Tag4GanttItem(
          id: 'tg-3',
          title: '高并发消息推送与服务容量提升',
          ownerLabel: '周明远 · 负荷 90%',
          detail: '峰值消息吞吐提升 2.4 倍，全月稳定运行达标。',
          startDay: 4,
          endDay: 24,
          progress: isCurrentMonth ? 0.78 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF3B6E96),
        ),
        Tag4GanttItem(
          id: 'tg-4',
          title: '双十二大促业务链路全量验收',
          ownerLabel: '陈语安 · 负荷 82%',
          detail: '梳理 180 条核心业务验收场景，保障大促节点平稳落地。',
          startDay: 6,
          endDay: 22,
          progress: isCurrentMonth ? 0.72 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF5A458F),
        ),
        Tag4GanttItem(
          id: 'tg-5',
          title: '采购提案表单升级与流程协同',
          ownerLabel: '许嘉禾 · 负荷 108% 需关注',
          detail: '并行 4 条旧链路且出现 2 次进度延期，建议主管协助拆解排期。',
          startDay: 3,
          endDay: 26,
          progress: isCurrentMonth ? 0.48 : 0.92,
          status: Tag4GanttStatus.delayed,
          color: const Color(0xFFC2453A),
          milestone: const Tag4GanttMilestone(
            day: 15,
            label: '进度提醒',
            isReward: false,
            amountText: '-¥300',
          ),
        ),
      ],
      companyGantt: <Tag4GanttItem>[
        // ── 经营战略 ──
        Tag4GanttItem(
          id: 'cg-s1',
          category: '经营战略',
          department: '业务增长部',
          title: '双十二全渠道业绩攻坚与大单签约',
          ownerLabel: '业务增长部 · 沈清川牵头',
          detail: '本月销售额超额达成 118%，大客户签约转化率同比提升 14%，已批复团队专项激励池。',
          startDay: 1,
          endDay: 18,
          progress: 1.0,
          status: Tag4GanttStatus.completed,
          color: const Color(0xFF7B5CD8),
          milestone: const Tag4GanttMilestone(
            day: 14,
            label: '大促增量嘉奖',
            isReward: true,
            amountText: '+¥28,500',
          ),
        ),
        Tag4GanttItem(
          id: 'cg-s2',
          category: '经营战略',
          department: '客户成功部',
          title: '核心客户年度续约与应收回款闭环',
          ownerLabel: '客户成功部 · 程知微牵头',
          detail: '核心客户续费率达 97.5%，应收回款周期缩短 4 天，现金流回笼进度超预期。',
          startDay: 3,
          endDay: 25,
          progress: isCurrentMonth ? 0.84 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF2F8F7E),
          milestone: const Tag4GanttMilestone(
            day: 19,
            label: '续约标杆奖',
            isReward: true,
            amountText: '+¥9,600',
          ),
        ),
        Tag4GanttItem(
          id: 'cg-s3',
          category: '经营战略',
          department: '供应链运营部',
          title: '华东仓配成本优化与供应商比价提效',
          ownerLabel: '供应链运营部 · 顾承泽牵头',
          detail: '单票履约成本下降 6.4%，但 2 笔大宗采购比价审批临期，需重点关注交付节奏。',
          startDay: 4,
          endDay: 27,
          progress: isCurrentMonth ? 0.62 : 0.96,
          status: isCurrentMonth
              ? Tag4GanttStatus.delayed
              : Tag4GanttStatus.completed,
          color: const Color(0xFFC2453A),
          milestone: const Tag4GanttMilestone(
            day: 17,
            label: '审批时效提醒',
            isReward: false,
            amountText: '-¥2,400',
          ),
        ),
        // ── 部门交付 ──
        Tag4GanttItem(
          id: 'cg-d1',
          category: '部门交付',
          department: '数字化研发中心',
          title: '数字化研发中心 · 标签四与智能工作区交付',
          ownerLabel: '28人 · 均系 1.12',
          detail: '完成沙丘智能工作区、灯塔数据看板及标签四三视角原型交付，按期率 95%。',
          startDay: 2,
          endDay: 24,
          progress: isCurrentMonth ? 0.86 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF5A458F),
          milestone: const Tag4GanttMilestone(
            day: 12,
            label: '版本攻坚奖',
            isReward: true,
            amountText: '+¥18,200',
          ),
        ),
        Tag4GanttItem(
          id: 'cg-d2',
          category: '部门交付',
          department: '业务增长部',
          title: '业务增长部 · 销售提案履约与渠道拓展',
          ownerLabel: '32人 · 均系 1.14',
          detail: '本月共闭环 48 份销售提案，新拓华南渠道 6 家，人效产出居全公司第一。',
          startDay: 1,
          endDay: 28,
          progress: isCurrentMonth ? 0.88 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF3B6E96),
        ),
        Tag4GanttItem(
          id: 'cg-d3',
          category: '部门交付',
          department: '财务法务部',
          title: '财务法务部 · 月度发票勾稽与合同归档',
          ownerLabel: '16人 · 均系 1.08',
          detail: '发票 OCR 勾稽自动化率达 94%，合同用印审批平均耗时缩短至 1.8 小时。',
          startDay: 2,
          endDay: 22,
          progress: isCurrentMonth ? 0.91 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF2F8F7E),
        ),
        Tag4GanttItem(
          id: 'cg-d4',
          category: '部门交付',
          department: '行政人事部',
          title: '行政人事部 · 组织绩效校准与高潜盘点',
          ownerLabel: '14人 · 均系 1.05',
          detail: '完成 6 大部门绩效正态校准与 11 名年度高潜调薪候选人盘点。',
          startDay: 5,
          endDay: 21,
          progress: isCurrentMonth ? 0.92 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFFB07A2B),
        ),
        // ── 薪酬结算 ──
        Tag4GanttItem(
          id: 'cg-p1',
          category: '薪酬结算',
          department: '行政人事部',
          title: '全员考勤冻结与主管绩效系数锁定',
          ownerLabel: '结算 1/3 · HRSSC',
          detail: '146 名在职员工考勤、请假与 6 大部门绩效系数已全部复核锁定。',
          startDay: 1,
          endDay: 10,
          progress: 1.0,
          status: Tag4GanttStatus.completed,
          color: const Color(0xFF2F8F7E),
        ),
        Tag4GanttItem(
          id: 'cg-p2',
          category: '薪酬结算',
          department: '行政人事部',
          title: '专项奖惩终审入账与薪酬个税试算',
          ownerLabel: '结算 2/3 · 老板 / 薪酬组',
          detail: '累计批复正向激励 ¥84,500、流程扣罚 ¥6,800，146 份工资单试算差异率 < 0.02%。',
          startDay: 10,
          endDay: 22,
          progress: isCurrentMonth ? 0.78 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.inProgress
              : Tag4GanttStatus.completed,
          color: const Color(0xFF7B5CD8),
        ),
        Tag4GanttItem(
          id: 'cg-p3',
          category: '薪酬结算',
          department: '财务法务部',
          title: '财务复核、银行代发与电子工资条推送',
          ownerLabel: '结算 3/3 · 财务中心',
          detail: '终审通过后触发银行代发，并在沙丘「标签四」同步推送本月电子工资条。',
          startDay: 22,
          endDay: totalDays,
          progress: isCurrentMonth ? 0.0 : 1.0,
          status: isCurrentMonth
              ? Tag4GanttStatus.upcoming
              : Tag4GanttStatus.completed,
          color: const Color(0xFF5A458F),
        ),
      ],
      companyDirectory: <Tag4TeamMember>[
        Tag4TeamMember(
          id: 'm1',
          name: safeName,
          role: '核心负责人',
          department: '数字化研发中心',
          grade: grade,
          coefficient: coef,
          netSalary: net,
          rewardPenaltyNet: bonus - penalty,
          onTimeRate: 96,
          tags: const ['交付稳健', 'AI 先锋', '跨部门协同'],
          highlight: '本月主导重点版本上线，任务闭环率团队第 1。',
          needsAttention: false,
          recentRecord: '专项嘉奖 +¥${bonus.toStringAsFixed(0)}',
        ),
        const Tag4TeamMember(
          id: 'm2',
          name: '林知夏',
          role: '高级前端工程师',
          department: '数字化研发中心',
          grade: 'A+',
          coefficient: 1.15,
          netSalary: 17420,
          rewardPenaltyNet: 1200,
          onTimeRate: 95,
          tags: ['体验极致', '响应迅速'],
          highlight: '灯塔与桌面端体验优化收获多条业务好评。',
          needsAttention: false,
          recentRecord: '季度体验之星 +¥1,200',
        ),
        const Tag4TeamMember(
          id: 'm3',
          name: '周明远',
          role: '后端架构师',
          department: '数字化研发中心',
          grade: 'A+',
          coefficient: 1.15,
          netSalary: 19850,
          rewardPenaltyNet: 1000,
          onTimeRate: 94,
          tags: ['系统稳定', '架构担当'],
          highlight: '完成消息推送与核心服务架构升级，本月服务可用率 99.98%。',
          needsAttention: false,
          recentRecord: '稳定性保障奖 +¥1,000',
        ),
        const Tag4TeamMember(
          id: 'm4',
          name: '陈语安',
          role: '业务产品经理',
          department: '数字化研发中心',
          grade: 'A',
          coefficient: 1.05,
          netSalary: 15200,
          rewardPenaltyNet: 500,
          onTimeRate: 91,
          tags: ['需求清晰', '文档规范'],
          highlight: '梳理人事标签四与审批闭环方案，推进顺畅。',
          needsAttention: false,
          recentRecord: '知识沉淀奖 +¥500',
        ),
        const Tag4TeamMember(
          id: 'm6',
          name: '许嘉禾',
          role: '初级工程师',
          department: '数字化研发中心',
          grade: 'C',
          coefficient: 0.85,
          netSalary: 10120,
          rewardPenaltyNet: -300,
          onTimeRate: 76,
          tags: ['需辅导跟进', '进度提醒'],
          highlight: '连续两周有 2 项任务延期，建议本周安排 1v1 辅导。',
          needsAttention: true,
          recentRecord: '任务逾期扣罚 -¥300',
        ),
        const Tag4TeamMember(
          id: 'd-bg-1',
          name: '沈清川',
          role: '大客户销售总监',
          department: '业务增长部',
          grade: 'S',
          coefficient: 1.25,
          netSalary: 26800,
          rewardPenaltyNet: 6500,
          onTimeRate: 98,
          tags: ['业绩领跑', '大单攻坚'],
          highlight: '双十二重点客户签约达成率 126%，带动部门超额完成季度目标。',
          needsAttention: false,
          recentRecord: '大促增量团队嘉奖 +¥6,500',
        ),
        const Tag4TeamMember(
          id: 'd-bg-2',
          name: '陆思涵',
          role: '渠道增长经理',
          department: '业务增长部',
          grade: 'A+',
          coefficient: 1.15,
          netSalary: 16900,
          rewardPenaltyNet: 2200,
          onTimeRate: 94,
          tags: ['提案高效', '客户口碑'],
          highlight: '本月发起 14 份销售提案全部按期闭环，回款周期缩短 4 天。',
          needsAttention: false,
          recentRecord: '回款标杆奖 +¥2,200',
        ),
        const Tag4TeamMember(
          id: 'd-sc-1',
          name: '顾承泽',
          role: '供应链运营主管',
          department: '供应链运营部',
          grade: 'A',
          coefficient: 1.08,
          netSalary: 15800,
          rewardPenaltyNet: 1200,
          onTimeRate: 92,
          tags: ['履约稳健', '成本优化'],
          highlight: '完成华东仓配成本优化，单票履约成本下降 6.4%。',
          needsAttention: false,
          recentRecord: '降本增效激励 +¥1,200',
        ),
        const Tag4TeamMember(
          id: 'd-sc-2',
          name: '宋晚舟',
          role: '采购专员',
          department: '供应链运营部',
          grade: 'B',
          coefficient: 0.92,
          netSalary: 11200,
          rewardPenaltyNet: -400,
          onTimeRate: 79,
          tags: ['需关注时效'],
          highlight: '2 笔供应商比价单审批临期，已纳入本周效率复盘。',
          needsAttention: true,
          recentRecord: '审批超时提醒 -¥400',
        ),
        const Tag4TeamMember(
          id: 'd-fn-1',
          name: '苏南乔',
          role: '高级财务经理',
          department: '财务法务部',
          grade: 'A+',
          coefficient: 1.15,
          netSalary: 19400,
          rewardPenaltyNet: 1500,
          onTimeRate: 99,
          tags: ['零差错核算', '合规标杆'],
          highlight: '主导月度发票勾稽与薪酬复核自动化，核对耗时压缩 40%。',
          needsAttention: false,
          recentRecord: '内控卓越奖 +¥1,500',
        ),
        const Tag4TeamMember(
          id: 'd-cs-1',
          name: '程知微',
          role: '客户成功负责人',
          department: '客户成功部',
          grade: 'A+',
          coefficient: 1.12,
          netSalary: 15400,
          rewardPenaltyNet: 1800,
          onTimeRate: 96,
          tags: ['续费专家', '服务满星'],
          highlight: '核心客户续费率达 97.5%，收获 6 封客户表扬信。',
          needsAttention: false,
          recentRecord: '客户表扬专项奖 +¥1,800',
        ),
        const Tag4TeamMember(
          id: 'd-hr-1',
          name: '唐若琳',
          role: '高级 HRBP',
          department: '行政人事部',
          grade: 'A',
          coefficient: 1.08,
          netSalary: 14800,
          rewardPenaltyNet: 800,
          onTimeRate: 97,
          tags: ['组织赋能', '制度落地'],
          highlight: '牵头绩效校准与标签四口径对齐，6 部门校准 100% 按期收口。',
          needsAttention: false,
          recentRecord: '组织协同奖 +¥800',
        ),
      ],
    );
  }
}

String formatTag4Currency(
  double value, {
  required bool masked,
  bool showSign = false,
}) {
  if (masked) return showSign ? '¥****' : '¥****';
  final negative = value < 0;
  final parts = value.abs().toStringAsFixed(2).split('.');
  final raw = parts.first;
  final fraction = parts.last == '00' ? '' : '.${parts.last}';
  final buf = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    final remain = raw.length - i;
    if (i > 0 && remain % 3 == 0) buf.write(',');
    buf.write(raw[i]);
  }
  final prefix = negative ? '-¥' : (showSign && value > 0 ? '+¥' : '¥');
  return '$prefix$buf$fraction';
}
