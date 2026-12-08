import 'package:flutter/material.dart';

const String tag4CenterScreenId = 'B2TAG4';

enum Tag4Perspective { personal, manager, executive }

enum RewardPenaltyKind { reward, penalty }

class Tag4DimensionScore {
  const Tag4DimensionScore({
    required this.name,
    required this.score,
    required this.hint,
    required this.color,
  });

  final String name;
  final int score; // 0 ~ 100
  final String hint;
  final Color color;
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
}

class Tag4TeamMember {
  const Tag4TeamMember({
    required this.id,
    required this.name,
    required this.role,
    required this.grade,
    required this.coefficient,
    required this.netSalary,
    required this.rewardPenaltyNet,
    required this.onTimeRate,
    required this.tags,
    required this.highlight,
    required this.needsAttention,
    required this.recentRecord,
  });

  final String id;
  final String name;
  final String role;
  final String grade;
  final double coefficient;
  final double netSalary;
  final double rewardPenaltyNet;
  final int onTimeRate;
  final List<String> tags;
  final String highlight;
  final bool needsAttention;
  final String recentRecord;
}

class Tag4PendingDecision {
  const Tag4PendingDecision({
    required this.id,
    required this.memberName,
    required this.title,
    required this.kind,
    required this.amount,
    required this.reason,
    required this.submittedAt,
  });

  final String id;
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
    required this.headcount,
    required this.totalPayroll,
    required this.avgCoefficient,
    required this.rewardTotal,
    required this.penaltyTotal,
    required this.topTag,
    required this.color,
  });

  final String name;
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
    required this.department,
    required this.summary,
    required this.isPositive,
    required this.amountLabel,
  });

  final String title;
  final String department;
  final String summary;
  final bool isPositive;
  final String amountLabel;
}

class Tag4MonthSnapshot {
  const Tag4MonthSnapshot({
    required this.monthKey,
    required this.monthLabel,
    required this.userName,
    required this.userTitle,
    required this.grade,
    required this.coefficient,
    required this.grossSalary,
    required this.netSalary,
    required this.rewardPenaltyNet,
    required this.payrollStatus,
    required this.attendanceRate,
    required this.taskOnTimeRate,
    required this.personalTags,
    required this.dimensions,
    required this.salaryItems,
    required this.rewardPenaltyRecords,
    required this.teamName,
    required this.teamBudgetUsage,
    required this.teamMembers,
    required this.pendingDecisions,
    required this.companyTotalPayroll,
    required this.companyPayrollMom,
    required this.companyHeadcount,
    required this.companyRewardTotal,
    required this.companyPenaltyTotal,
    required this.companyEfficiencyRatio,
    required this.departments,
    required this.gradeDistribution,
    required this.companyAlerts,
  });

  final String monthKey;
  final String monthLabel;

  // 员工本人视角
  final String userName;
  final String userTitle;
  final String grade;
  final double coefficient;
  final double grossSalary;
  final double netSalary;
  final double rewardPenaltyNet;
  final String payrollStatus;
  final int attendanceRate;
  final int taskOnTimeRate;
  final List<String> personalTags;
  final List<Tag4DimensionScore> dimensions;
  final List<Tag4SalaryItem> salaryItems;
  final List<Tag4RewardPenaltyRecord> rewardPenaltyRecords;

  // 主管团队视角
  final String teamName;
  final double teamBudgetUsage;
  final List<Tag4TeamMember> teamMembers;
  final List<Tag4PendingDecision> pendingDecisions;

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
    final payrollStatus = monthKey == '2026-12'
        ? '已核算 · 预计本月15日发放'
        : '已发放至工资卡';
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

    return Tag4MonthSnapshot(
      monthKey: monthKey,
      monthLabel: monthLabel,
      userName: safeName,
      userTitle: '核心业务骨干 · 数字化研发中心',
      grade: grade,
      coefficient: coef,
      grossSalary: gross,
      netSalary: net,
      rewardPenaltyNet: bonus - penalty,
      payrollStatus: payrollStatus,
      attendanceRate: monthKey == '2026-12' ? 99 : 100,
      taskOnTimeRate: monthKey == '2026-10' ? 93 : 96,
      personalTags: const <String>[
        '交付稳健',
        'AI 先锋',
        '跨部门协同',
        '知识库贡献',
      ],
      dimensions: <Tag4DimensionScore>[
        Tag4DimensionScore(
          name: '任务交付力',
          score: monthKey == '2026-10' ? 91 : 96,
          hint: '主任务按期完成率 96% · 0 严重逾期',
          color: const Color(0xFF7B5CD8),
        ),
        Tag4DimensionScore(
          name: '协同响应力',
          score: 94,
          hint: '审批平均响应 1.2h · IM 协作高效',
          color: const Color(0xFF3B6E96),
        ),
        Tag4DimensionScore(
          name: '知识沉淀力',
          score: 89,
          hint: '本月沉淀 4 篇知识文档 · 会议闭环 100%',
          color: const Color(0xFF2F8F7E),
        ),
        Tag4DimensionScore(
          name: 'AI 提效力',
          score: 93,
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
          highlight: '完成推送与高并发缓存改造，线上 0 P1 故障。',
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
          title: 'PC 端性能瘦身专项激励',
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
  final abs = value.abs().round();
  final raw = abs.toString();
  final buf = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    final remain = raw.length - i;
    if (i > 0 && remain % 3 == 0) buf.write(',');
    buf.write(raw[i]);
  }
  final prefix = negative
      ? '-¥'
      : (showSign && value > 0 ? '+¥' : '¥');
  return '$prefix$buf';
}
