import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tag4_models.dart';

/// 档位从高到低。S~C 是标签四早期口径，优~差是 HR 绩效默认配置
/// （hr_performance_domain.go 的 Grades），两套都认。
const List<String> _kGradeOrder = <String>[
  'S',
  '优',
  'A+',
  'A',
  '良',
  'B+',
  '中',
  'B',
  '普',
  'C',
  '改',
  '辅',
  '差',
];

const String kTag4PendingGrade = '待评';

/// 高绩效档位。
bool tag4IsHighGrade(String grade) => const {'S', 'A+', '优'}.contains(grade);

/// 需要跟进的低档位。
bool tag4IsLowGrade(String grade) => const {'C', '辅', '差'}.contains(grade);

/// 排序用：越小越高；待评排最后。
int tag4GradeRank(String grade) {
  if (grade == kTag4PendingGrade || grade.isEmpty) return 1000;
  final index = _kGradeOrder.indexOf(grade);
  return index < 0 ? 900 : index;
}

/// 沙粒颜色：档位越高越接近沙金，越低越沉进夜色；低档位用暖红提醒。
({Color fill, Color ink}) tag4GradeTone(String grade) => switch (grade) {
  'S' || '优' => (fill: const Color(0xFFF3C677), ink: const Color(0xFF2B2160)),
  'A+' || '良' => (
    fill: const Color(0xFFD9CBFF),
    ink: const Color(0xFF2B2160),
  ),
  'A' || '中' => (fill: const Color(0xFFA994E6), ink: const Color(0xFF1B1530)),
  'B+' || '普' => (fill: const Color(0xFF7D66C4), ink: Colors.white),
  'B' || '改' => (fill: const Color(0xFF574694), ink: Colors.white),
  'C' || '辅' || '差' => (
    fill: const Color(0xFFEE8A74),
    ink: const Color(0xFF2B1512),
  ),
  _ => (fill: const Color(0xFF3A2E68), ink: const Color(0xFFDCD3F5)),
};

/// 一个人当前的状态，用于顶部筛选。
enum Tag4DuneState {
  high('高潜', Color(0xFFF3C677)),
  steady('平稳', Color(0xFFA994E6)),
  attention('需关注', Color(0xFFFF6B5B)),
  pending('待评', Color(0xFF8D7FBE));

  const Tag4DuneState(this.label, this.color);

  final String label;
  final Color color;
}

extension Tag4DuneMember on Tag4TeamMember {
  /// 四维综合分：按岗位画像对有有效样本的维度加权平均。一个都没有就是没有分，不当 0 分。
  int? get duneScore =>
      tag4AverageScore(dimensions, profile: scoringProfile);

  Tag4DuneState get duneState {
    if (needsAttention) return Tag4DuneState.attention;
    if (grade == kTag4PendingGrade) return Tag4DuneState.pending;
    return tag4IsHighGrade(grade) ? Tag4DuneState.high : Tag4DuneState.steady;
  }
}

int _tag4DimensionWeight(Tag4DimensionKind? kind, String profile) {
  final weights = switch (profile.trim()) {
    '交付执行' => const (45, 20, 15, 20),
    '业务拓展' => const (45, 25, 15, 15),
    '协同管理' => const (30, 40, 15, 15),
    '知识运营' => const (35, 20, 25, 20),
    _ => const (35, 25, 20, 20),
  };
  return switch (kind) {
    Tag4DimensionKind.task => weights.$1,
    Tag4DimensionKind.collaboration => weights.$2,
    Tag4DimensionKind.knowledge => weights.$3,
    Tag4DimensionKind.ai => weights.$4,
    null => 25,
  };
}

int? tag4AverageScore(
  List<Tag4DimensionScore> dimensions, {
  String profile = '',
}) {
  var weightedSum = 0;
  var totalWeight = 0;
  for (final d in dimensions) {
    if (!d.hasData) continue;
    final w = _tag4DimensionWeight(d.kind, profile);
    weightedSum += d.score * w;
    totalWeight += w;
  }
  if (totalWeight <= 0) return null;
  return (weightedSum / totalWeight).round();
}

double? _mean(Iterable<num> values) {
  var total = 0.0;
  var count = 0;
  for (final value in values) {
    total += value;
    count++;
  }
  return count == 0 ? null : total / count;
}

const List<String> kTag4DimensionShortNames = <String>[
  '任务交付',
  '协同响应',
  '知识沉淀',
  'AI 提效',
];

/// 可以放进详情和对比的对象：一个人、一个组，或者全公司。
class Tag4DuneEntity {
  const Tag4DuneEntity({
    required this.key,
    required this.name,
    required this.subtitle,
    required this.scores,
    required this.score,
    required this.coefficient,
    required this.onTimeRate,
    required this.taskDone,
    required this.taskTotal,
    required this.taskOverdue,
    required this.netSalary,
    required this.rewardNet,
    this.grade = '',
    this.count = 1,
    this.member,
    this.groupId,
  });

  /// `p:用户ID`、`g:部门ID` 或 `all`。
  final String key;
  final String name;
  final String subtitle;

  /// 固定四项：任务、协同、知识、AI；没有样本为 null。
  final List<int?> scores;
  final double? score;
  final double coefficient;
  final int? onTimeRate;
  final int taskDone;
  final int taskTotal;
  final int taskOverdue;

  /// 个人是本人实发，组和公司是人均实发；没有工资条为 null。
  final double? netSalary;
  final double rewardNet;
  final String grade;
  final int count;
  final Tag4TeamMember? member;
  final int? groupId;

  bool get isPerson => member != null;

  static String personKey(int userId) => 'p:$userId';
  static String groupKey(int departmentId) => 'g:$departmentId';
  static const String everyoneKey = 'all';

  factory Tag4DuneEntity.person(Tag4TeamMember m) => Tag4DuneEntity(
    key: personKey(m.userId),
    name: m.name,
    subtitle: [
      if (m.department.isNotEmpty) m.department,
      if (m.role.isNotEmpty) m.role,
    ].join('，'),
    scores: dimensionScores(m.dimensions),
    score: m.duneScore?.toDouble(),
    coefficient: m.coefficient,
    onTimeRate: m.hasOnTimeData ? m.onTimeRate : null,
    taskDone: m.taskDone,
    taskTotal: m.taskTotal,
    taskOverdue: m.taskOverdue,
    netSalary: m.hasPayroll ? m.netSalary : null,
    rewardNet: m.rewardPenaltyNet,
    grade: m.grade,
    member: m,
    groupId: m.departmentId,
  );

  factory Tag4DuneEntity.crowd({
    required String key,
    required String name,
    required List<Tag4TeamMember> members,
    int? groupId,
  }) {
    final perPerson = [for (final m in members) dimensionScores(m.dimensions)];
    return Tag4DuneEntity(
      key: key,
      name: name,
      subtitle: '${members.length} 人',
      scores: [
        for (var i = 0; i < 4; i++)
          _mean(perPerson.map((row) => row[i]).whereType<int>())?.round(),
      ],
      score: _mean(members.map((m) => m.duneScore).whereType<int>()),
      coefficient: _mean([for (final m in members) m.coefficient]) ?? 1,
      onTimeRate: _mean([
        for (final m in members)
          if (m.hasOnTimeData) m.onTimeRate,
      ])?.round(),
      taskDone: members.fold(0, (sum, m) => sum + m.taskDone),
      taskTotal: members.fold(0, (sum, m) => sum + m.taskTotal),
      taskOverdue: members.fold(0, (sum, m) => sum + m.taskOverdue),
      netSalary: _mean([
        for (final m in members)
          if (m.hasPayroll) m.netSalary,
      ]),
      rewardNet: members.fold(0.0, (sum, m) => sum + m.rewardPenaltyNet),
      count: members.length,
      groupId: groupId,
    );
  }

  static List<int?> dimensionScores(List<Tag4DimensionScore> dimensions) => [
    for (var i = 0; i < 4; i++)
      i < dimensions.length && dimensions[i].hasData
          ? dimensions[i].score
          : null,
  ];
}

/// 一个组和它的成员（成员按综合分从高到低）。
class Tag4DuneGroup {
  Tag4DuneGroup(this.id, this.name, this.members)
    : entity = Tag4DuneEntity.crowd(
        key: Tag4DuneEntity.groupKey(id),
        name: name,
        members: members,
        groupId: id,
      );

  final int id;
  final String name;
  final List<Tag4TeamMember> members;
  final Tag4DuneEntity entity;
}

/// 按部门分组，人多的在前。
List<Tag4DuneGroup> tag4DuneGroups(List<Tag4TeamMember> members) {
  final grouped = <int, List<Tag4TeamMember>>{};
  for (final member in members) {
    grouped.putIfAbsent(member.departmentId, () => []).add(member);
  }
  final groups = [
    for (final entry in grouped.entries)
      Tag4DuneGroup(
        entry.key,
        entry.value.first.department.isEmpty
            ? '未分配部门'
            : entry.value.first.department,
        entry.value..sort(compareTag4DuneMembers),
      ),
  ];
  groups.sort((a, b) {
    final bySize = b.members.length.compareTo(a.members.length);
    return bySize != 0 ? bySize : a.name.compareTo(b.name);
  });
  return groups;
}

int compareTag4DuneMembers(Tag4TeamMember a, Tag4TeamMember b) {
  final byScore = (b.duneScore ?? -1).compareTo(a.duneScore ?? -1);
  return byScore != 0 ? byScore : a.userId.compareTo(b.userId);
}

/// 对比结论：只比双方都有样本的维度。
String tag4CompareVerdict(Tag4DuneEntity a, Tag4DuneEntity b) {
  final lead = <String>[];
  String? worst;
  var gap = 0;
  var compared = 0;
  for (var i = 0; i < 4; i++) {
    final left = a.scores[i];
    final right = b.scores[i];
    if (left == null || right == null) continue;
    compared++;
    if (left > right) lead.add(kTag4DimensionShortNames[i]);
    if (right - left > gap) {
      gap = right - left;
      worst = kTag4DimensionShortNames[i];
    }
  }
  if (compared == 0) return '双方还没有可以对比的维度。';
  if (worst == null) {
    return lead.isEmpty ? '两边打平。' : '${a.name}没有落后的维度。';
  }
  if (lead.isEmpty) {
    return '${b.name}没有落后的维度，差得最多的是$worst，$gap 分。';
  }
  return '${a.name}在${lead.join('、')}上领先；$worst落后 $gap 分。';
}

/// 把 12 个月（或今年到目前）的成员快照合并成全年状态。
///
/// - 四维分：有样本的月份取平均；
/// - 绩效：已出结果的月份系数取平均，再对到最接近的档位；
/// - 实发和奖惩：逐月相加。
///
/// 任务数由调用方按任务 ID 去重后通过 [tasksOf] 给出，跨月任务不重复计。
List<Tag4TeamMember> mergeTag4Year(
  List<List<Tag4TeamMember>> months, {
  ({int? onTime, int done, int total, int overdue}) Function(int userId)?
  tasksOf,
}) {
  final byUser = <int, List<Tag4TeamMember>>{};
  final coefficients = <String, List<double>>{};
  for (final month in months) {
    for (final member in month) {
      byUser.putIfAbsent(member.userId, () => []).add(member);
      if (member.grade != kTag4PendingGrade) {
        coefficients.putIfAbsent(member.grade, () => []).add(member.coefficient);
      }
    }
  }
  final scale = {
    for (final entry in coefficients.entries) entry.key: _mean(entry.value)!,
  };
  String nearestGrade(double coefficient) {
    var best = kTag4PendingGrade;
    var distance = double.infinity;
    scale.forEach((grade, value) {
      final d = (value - coefficient).abs();
      if (d < distance) {
        distance = d;
        best = grade;
      }
    });
    return best;
  }

  return [
    for (final rows in byUser.values)
      () {
        // 岗位和部门以最近一个月为准。
        final last = rows.last;
        final graded = rows.where((m) => m.grade != kTag4PendingGrade);
        final coefficient = _mean([for (final m in graded) m.coefficient]);
        final grade = coefficient == null
            ? kTag4PendingGrade
            : nearestGrade(coefficient);
        final paid = rows.where((m) => m.hasPayroll).toList();
        final reward = rows.fold(0.0, (sum, m) => sum + m.rewardTotal);
        final penalty = rows.fold(0.0, (sum, m) => sum + m.penaltyTotal);
        final tasks =
            tasksOf?.call(last.userId) ??
            (onTime: null, done: 0, total: 0, overdue: 0);
        final attention = tasks.overdue >= 2 || tag4IsLowGrade(grade);
        final dimensionCount = rows.fold<int>(
          0,
          (most, m) => math.max(most, m.dimensions.length),
        );
        return Tag4TeamMember(
          id: last.id,
          userId: last.userId,
          departmentId: last.departmentId,
          hasPayroll: paid.isNotEmpty,
          scoringProfile: last.scoringProfile,
          hasOnTimeData: tasks.onTime != null,
          rewardTotal: reward,
          penaltyTotal: penalty,
          taskDone: tasks.done,
          taskTotal: tasks.total,
          taskOverdue: tasks.overdue,
          name: last.name,
          role: last.role,
          department: last.department,
          grade: grade,
          coefficient: coefficient ?? 1,
          netSalary: paid.fold(0.0, (sum, m) => sum + m.netSalary),
          rewardPenaltyNet: reward - penalty,
          onTimeRate: tasks.onTime ?? 0,
          tags: [
            if (tag4IsHighGrade(grade)) '高潜激励',
            if (attention) '需关注',
            '全年汇总',
          ],
          highlight: '${rows.length} 个月汇总，其中 ${graded.length} 个月已出绩效。',
          needsAttention: attention,
          recentRecord: last.recentRecord,
          dimensions: [
            for (var i = 0; i < dimensionCount; i++) _meanDimension(rows, i),
          ],
          avatarPreset: last.avatarPreset,
          avatarObjectKey: last.avatarObjectKey,
          avatarUrl: last.avatarUrl,
        );
      }(),
  ];
}

Tag4DimensionScore _meanDimension(List<Tag4TeamMember> rows, int index) {
  final all = [
    for (final m in rows)
      if (index < m.dimensions.length) m.dimensions[index],
  ];
  final scored = all.where((d) => d.hasData).toList();
  final mean = _mean([for (final d in scored) d.score]);
  final template = all.last;
  return Tag4DimensionScore(
    name: template.name,
    color: template.color,
    kind: template.kind,
    score: mean?.round() ?? 0,
    hasData: mean != null,
    status: mean == null ? 'no_samples' : 'ready',
    hint: mean == null ? '全年暂无有效样本。' : '${scored.length} 个有样本月份的平均分。',
  );
}
