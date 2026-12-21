import 'package:flutter/material.dart';

import '../../core/theme/dunes_theme.dart';
import '../profile/work_profile_kpi.dart';

// ═══════════════════════════════════════════════════════════════════════════
// 工作台「转发到 IM」的月度绩效汇总卡
//
// 旧版转发的是一张 Markdown 表格：六列硬塞进聊天气泡，「绩效等级 / 绩效系数」
// 两列被挤出右边只剩「辅（」半个字；全员 0.00 同色同重，领导翻开消息看不出
// 「整体怎么样、谁好谁差、分布如何」这三件事，只能一行一行横着扫。
//
// 这版把它当成一张给领导看的汇总卡：
//   · 顶部三格总览：人数 / 均分 / 项目绩效系数（整体绩效评价表 10 分制得分按档取 0.7–1.1）
//   · 等级分布条：优良中普改辅按人数分段上色，一眼看出结构
//   · 按通讯录板块分组（运营商/能源看能源板块、通信板块，不看任务产品）：序号 · 姓名 / 岗位 · 得分 + 等级 + 系数
//   · 超过 [kKpiSummaryCollapsedRows] 人先收起，点「展开全部」
//   · 点姓名打开这个人的绩效明细（payload 里有 userId + month 才行）
//
// 消息正文仍然是原来那段 Markdown（给会话列表预览、复制、老版本客户端兜底），
// 结构化数据走 payload['kpiSummary']；老消息没有结构化数据时，从 Markdown
// 表格里解析回来，历史转发也能直接变成卡片。
// ═══════════════════════════════════════════════════════════════════════════

const int kKpiSummaryCollapsedRows = 8;

/// 等级展示顺序（高 → 低）。
const List<String> kKpiGradeOrder = ['优', '良', '中', '普', '改', '辅', '不合格'];

class KpiScoreSummaryRow {
  const KpiScoreSummaryRow({
    required this.rank,
    required this.name,
    this.userId = 0,
    this.department = '',
    this.position = '',
    this.score = 0,
    this.gradeCode = '',
    this.gradeLabel = '',
    this.coefficient = 0,
    this.pending = false,
    this.skipped = false,
    this.unscored = false,
    this.skipLabel = '',
    this.projectScore,
  });

  final int rank;
  final String name;
  final int userId;
  final String department;
  final String position;
  final double score;
  final String gradeCode;
  final String gradeLabel;
  final double coefficient;
  final bool pending;
  final bool skipped;
  final bool unscored;
  final String skipLabel;
  final double? projectScore;

  bool get canOpenDetail => userId > 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'rank': rank,
    'name': name,
    if (userId > 0) 'userId': userId,
    'department': department,
    'position': position,
    'score': score,
    'grade': gradeCode,
    'gradeLabel': gradeLabel,
    'coefficient': coefficient,
    if (pending) 'pending': true,
    if (skipped) 'skipped': true,
    if (unscored) 'unscored': true,
    if (skipLabel.isNotEmpty) 'skipLabel': skipLabel,
    if (projectScore != null) 'projectScore': projectScore,
  };

  factory KpiScoreSummaryRow.fromJson(Map<String, dynamic> json, int index) {
    var label = '${json['gradeLabel'] ?? ''}'.trim();
    var code = '${json['grade'] ?? ''}'.trim();
    if (code.isEmpty) code = kpiGradeCodeFromLabel(label);
    final score = (json['score'] as num?)?.toDouble() ?? 0;
    var coef = (json['coefficient'] as num?)?.toDouble() ?? 0;
    final pending = json['pending'] == true;
    final skipped = json['skipped'] == true;
    final unscored = json['unscored'] == true;
    if (!pending && !skipped && !unscored && (code == '不合格' || score < 50)) {
      coef = 0;
      if (code.isEmpty || code == '辅') code = '不合格';
      if (label.isEmpty || label.startsWith('辅')) label = '不合格';
    }
    return KpiScoreSummaryRow(
      rank: (json['rank'] as num?)?.toInt() ?? index + 1,
      name: '${json['name'] ?? ''}'.trim(),
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      department: '${json['department'] ?? ''}'.trim(),
      position: '${json['position'] ?? ''}'.trim(),
      score: score,
      gradeCode: code,
      gradeLabel: label,
      coefficient: coef,
      pending: pending,
      skipped: skipped,
      unscored: unscored,
      skipLabel: '${json['skipLabel'] ?? ''}'.trim(),
      projectScore: _positiveSummaryNum(json['projectScore']),
    );
  }
}

class KpiScoreSummaryData {
  const KpiScoreSummaryData({
    required this.title,
    required this.rows,
    this.month = '',
    this.projectScore,
    this.projectCoefficient,
  });

  final String title;
  final String month;
  final List<KpiScoreSummaryRow> rows;

  /// 研发整体绩效评价表加权总分（满分 10）。行政 / 财务 / 业务板块没有。
  final double? projectScore;
  final double? projectCoefficient;

  List<KpiScoreSummaryRow> get scoredRows => [
    for (final r in rows)
      if (!r.pending && !r.skipped && !r.unscored) r,
  ];

  int get pendingCount => rows.where((r) => r.pending && !r.skipped).length;

  int get skippedCount => rows.where((r) => r.skipped).length;

  double? get averageScore {
    final scored = scoredRows;
    if (scored.isEmpty) return null;
    return scored.fold<double>(0, (s, r) => s + r.score) / scored.length;
  }

  double? get topScore {
    final scored = scoredRows;
    if (scored.isEmpty) return null;
    return scored.map((r) => r.score).reduce((a, b) => a > b ? a : b);
  }

  /// 已评分人员个人绩效系数的算术平均，未录入 / 不考核的人不计入。
  double? get departmentCoefficient {
    final scored = scoredRows;
    if (scored.isEmpty) return null;
    return scored.fold<double>(0, (s, r) => s + r.coefficient) / scored.length;
  }

  /// 已评分的人里全部是 0 分 —— 多半还没开始录入，卡片上给一句提示。
  bool get allScoresZero =>
      scoredRows.isNotEmpty && scoredRows.every((r) => r.score.abs() < 1e-9);

  /// 等级 → 人数（只数已评分的人），按 [kKpiGradeOrder] 排序。
  List<MapEntry<String, int>> get gradeCounts {
    final counts = <String, int>{};
    for (final r in scoredRows) {
      final code = r.gradeCode.isEmpty ? '—' : r.gradeCode;
      counts[code] = (counts[code] ?? 0) + 1;
    }
    final keys = counts.keys.toList()
      ..sort((a, b) {
        final ia = kKpiGradeOrder.indexOf(a);
        final ib = kKpiGradeOrder.indexOf(b);
        return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
      });
    return [for (final k in keys) MapEntry(k, counts[k]!)];
  }

  /// 按部门分组，组的先后按组内最高名次（名单本身已按得分排好）。
  List<MapEntry<String, List<KpiScoreSummaryRow>>> get byDepartment {
    final groups = <String, List<KpiScoreSummaryRow>>{};
    for (final r in rows) {
      final dept = r.department.isEmpty ? '未分部门' : r.department;
      groups.putIfAbsent(dept, () => []).add(r);
    }
    return groups.entries.toList();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    if (month.isNotEmpty) 'month': month,
    'rows': [for (final r in rows) r.toJson()],
    if (projectScore != null) 'projectScore': projectScore,
    if (projectCoefficient != null) 'projectCoefficient': projectCoefficient,
  };

  static KpiScoreSummaryData? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final rawRows = json['rows'];
    if (rawRows is! List) return null;
    final rows = <KpiScoreSummaryRow>[];
    for (var i = 0; i < rawRows.length; i++) {
      final row = rawRows[i];
      if (row is! Map) continue;
      final parsed = KpiScoreSummaryRow.fromJson(
        Map<String, dynamic>.from(row),
        i,
      );
      if (parsed.name.isNotEmpty) rows.add(parsed);
    }
    if (rows.isEmpty) return null;
    final title = '${json['title'] ?? ''}'.trim();
    final month = '${json['month'] ?? ''}'.trim().isNotEmpty
        ? '${json['month']}'.trim()
        : kpiMonthFromSummaryTitle(title);
    return KpiScoreSummaryData(
      title: title,
      month: month,
      rows: rows,
      projectScore: _positiveSummaryNum(json['projectScore']),
      projectCoefficient: _positiveSummaryNum(json['projectCoefficient']),
    );
  }

  /// 聊天消息 → 汇总卡数据。优先读结构化 payload，其次解析 Markdown 表格。
  /// 不是绩效汇总消息时返回 null，调用方照旧按 Markdown 渲染。
  static KpiScoreSummaryData? fromMessage(
    Map<String, dynamic>? payload,
    String text,
  ) {
    if (payload == null) return null;
    final flag = payload['kpiScoreSummary'];
    if (flag != true && '$flag'.toLowerCase() != 'true') return null;
    final data = fromJson(payload['kpiSummary']) ?? parseMarkdown(text);
    if (data == null) return null;
    final month = [
      '${payload['month'] ?? ''}'.trim(),
      data.month,
      kpiMonthFromSummaryTitle(data.title),
    ].firstWhere((s) => s.isNotEmpty, orElse: () => '');
    if (month.isEmpty || data.month == month) return data;
    return KpiScoreSummaryData(
      title: data.title,
      month: month,
      rows: data.rows,
      projectScore: data.projectScore,
      projectCoefficient: data.projectCoefficient,
    );
  }

  /// 解析 [kpiScoreSummaryMarkdown] 生成的表格（兼容「业务绩效汇总」旧标题）。
  static KpiScoreSummaryData? parseMarkdown(String text) {
    var title = '';
    List<String>? header;
    final rows = <KpiScoreSummaryRow>[];
    final pipe = RegExp(r'(?<!\\)\|');
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.startsWith('#')) {
        if (title.isEmpty) title = line.replaceFirst(RegExp(r'^#+\s*'), '');
        continue;
      }
      if (!line.startsWith('|')) continue;
      final cells = line
          .split(pipe)
          .map((c) => c.trim().replaceAll(r'\|', '|'))
          .toList();
      // 首尾两个 | 切出来的空串去掉。
      if (cells.isNotEmpty && cells.first.isEmpty) cells.removeAt(0);
      if (cells.isNotEmpty && cells.last.isEmpty) cells.removeLast();
      if (cells.isEmpty) continue;
      if (cells.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c))) continue;
      if (header == null) {
        header = cells;
        continue;
      }
      String at(String name) {
        final i = header!.indexOf(name);
        if (i < 0 || i >= cells.length) return '';
        final v = cells[i];
        return v == '—' ? '' : v;
      }

      final rawName = at('姓名');
      final m = RegExp(r'^(\d+)\.\s*(.*)$').firstMatch(rawName);
      final name = (m?.group(2) ?? rawName).trim();
      if (name.isEmpty) continue;
      var gradeLabel = at('绩效等级');
      final scoreText = at('绩效得分');
      final pending = gradeLabel == '待录入';
      final unscored = !pending && scoreText.isEmpty && gradeLabel.isEmpty;
      final score = double.tryParse(scoreText) ?? 0;
      var gradeCode = kpiGradeCodeFromLabel(gradeLabel);
      var coef = double.tryParse(at('绩效系数')) ?? 0;
      if (!pending && !unscored && (gradeCode == '不合格' || score < 50)) {
        coef = 0;
        if (gradeCode.isEmpty || gradeCode == '辅') gradeCode = '不合格';
        if (gradeLabel.isEmpty || gradeLabel.startsWith('辅')) {
          gradeLabel = '不合格';
        }
      }
      rows.add(
        KpiScoreSummaryRow(
          rank: int.tryParse(m?.group(1) ?? '') ?? rows.length + 1,
          name: name,
          department: at('部门'),
          position: at('岗位'),
          score: score,
          gradeCode: gradeCode,
          gradeLabel: gradeLabel,
          coefficient: coef,
          pending: pending,
          unscored: unscored,
        ),
      );
    }
    if (header == null || !header!.contains('姓名') || rows.isEmpty) {
      return null;
    }
    return KpiScoreSummaryData(
      title: title,
      month: kpiMonthFromSummaryTitle(title),
      rows: rows,
    );
  }
}

/// 「2026年8月 月度绩效考评汇总」→ `2026-08`。
String kpiMonthFromSummaryTitle(String title) {
  final m = RegExp(r'(\d{4})年(\d{1,2})月').firstMatch(title);
  if (m == null) return '';
  return '${m.group(1)}-${m.group(2)!.padLeft(2, '0')}';
}

/// 「辅（专项改进）」→「辅」，「不合格」→「不合格」。
String kpiGradeCodeFromLabel(String label) {
  final v = label.trim();
  if (v.isEmpty) return '';
  final cut = v.indexOf(RegExp(r'[（(]'));
  if (cut > 0) return v.substring(0, cut).trim();
  if (v == '不合格') return '不合格';
  return v.substring(0, 1).trim();
}

/// 工作台名单 → 转发用的结构化汇总（与 [kpiScoreSummaryMarkdown] 同顺序同口径）。
KpiScoreSummaryData kpiScoreSummaryData(
  WorkProfileKpiScore score, {
  List<WorkProfileKpiPerson>? people,
}) {
  final list = kpiPeopleByScoreDesc(people ?? score.people);
  final monthTitle = kpiScoreMonthTitle(score.month);
  final team = kpiSummaryProjectTeamOf(score, people: list);
  return KpiScoreSummaryData(
    title: monthTitle.isEmpty ? '月度绩效考评汇总' : '$monthTitle 月度绩效考评汇总',
    month: score.month.trim(),
    projectScore: team?.projectScore,
    projectCoefficient: team?.coefficient,
    rows: [
      for (var i = 0; i < list.length; i++)
        KpiScoreSummaryRow(
          rank: i + 1,
          name: list[i].userName.trim(),
          userId: list[i].userId,
          department: kpiPersonShareDepartment(list[i]),
          position: list[i].position.trim(),
          score: list[i].mainScore,
          gradeCode: list[i].resolvedGrade.code,
          gradeLabel: list[i].resolvedGrade.label,
          coefficient: list[i].resolvedGrade.coefficient,
          pending: list[i].isPending,
          skipped: list[i].isSkipped,
          unscored: list[i].isUnscored,
          skipLabel: list[i].isSkipped ? list[i].skipLabel : '',
          projectScore: kpiSummaryProjectTeamOf(
            score,
            people: [list[i]],
          )?.projectScore,
        ),
    ],
  );
}

/// 当前名单对应的项目绩效：行政/财务看汇总表第一行，研发看整体绩效评价表，
/// 运营商/能源看板块整体。名单跨组且分数不一致时不合成一个数。
WorkProfileKpiTeam? kpiSummaryProjectTeamOf(
  WorkProfileKpiScore score, {
  List<WorkProfileKpiPerson>? people,
}) {
  final list = people ?? score.people;
  WorkProfileKpiTeam? first;
  var missing = false;
  var found = false;
  for (final person in list) {
    if (person.isSkipped || person.isUnscored) continue;
    final team = kpiSummaryProjectTeamForPerson(score, person);
    if (team == null) {
      missing = true;
      continue;
    }
    found = true;
    first ??= team;
    if ((team.projectScore - first.projectScore).abs() >= 0.005) {
      return null;
    }
  }
  if (!found || missing) return null;
  return first;
}

String kpiSummaryTeamKey(WorkProfileKpiPerson person) {
  switch (kpiPrimarySectorOf(person)) {
    case 'telecom':
      return '运营商';
    case 'energy':
      return '能源';
    case 'office':
      return kpiCanonicalOfficeGroup(person.departmentName);
    case 'rd':
      return kpiCanonicalRdGroup(person.departmentName);
    default:
      final name = person.departmentName.trim();
      return name;
  }
}

WorkProfileKpiTeam? kpiSummaryProjectTeamForPerson(
  WorkProfileKpiScore score,
  WorkProfileKpiPerson person,
) {
  final key = kpiSummaryTeamKey(person);
  if (key.isEmpty || key == '未分组') return null;
  final sector = kpiPrimarySectorOf(person);
  WorkProfileKpiTeam? best;
  for (final team in score.teams) {
    if (team.projectScore <= 0) continue;
    if (!kpiSummaryTeamMatches(team, key, sector)) continue;
    if (best == null) {
      best = team;
      continue;
    }
    if ((sector == 'telecom' || sector == 'energy') &&
        team.departmentId == 0 &&
        best.departmentId != 0) {
      best = team;
    }
  }
  return best;
}

bool kpiSummaryTeamMatches(WorkProfileKpiTeam team, String key, String sector) {
  final name = team.departmentName.trim();
  if (name.isEmpty) return false;
  switch (sector) {
    case 'telecom':
    case 'energy':
      return name == key && team.departmentId == 0;
    case 'office':
      return name == key || kpiCanonicalOfficeGroup(name) == key;
    case 'rd':
      return name == key || kpiCanonicalRdGroup(name) == key;
    default:
      return name == key;
  }
}

double? _positiveSummaryNum(Object? raw) {
  if (raw is! num) return null;
  final v = raw.toDouble();
  if (v <= 0) return null;
  return v;
}

/// 等级色与工作台绩效列表、绩效助手结果卡保持一致。
(Color, Color) kpiSummaryGradeColors(String code) {
  switch (code) {
    case '优':
      return (DunesColors.green, DunesColors.greenSoft);
    case '良':
      return (DunesColors.brandPurple, DunesColors.brandPurpleSoft);
    case '中':
      return (DunesColors.blue, DunesColors.blueSoft);
    case '普':
      return (DunesColors.amber, DunesColors.amberSoft);
    case '改':
    case '辅':
      return (DunesColors.coral, DunesColors.coralSoft);
    case '不合格':
      return (const Color(0xFFB42318), const Color(0xFFFEE4E2));
  }
  return (DunesColors.text2, DunesColors.bgSoft);
}

String _fmtScore(double v) => v.toStringAsFixed(v.abs() >= 100 ? 0 : 1);

String _fmtProject(double v) => formatKpiProjectScore(v);

String _fmtCoef(double v) {
  if (v < 0) return '—';
  if (v == 0) return '0';
  final s = v.toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'0$'), '');
}

class ChatKpiScoreSummaryCard extends StatefulWidget {
  const ChatKpiScoreSummaryCard({
    super.key,
    required this.data,
    this.onOpenPerson,
  });

  final KpiScoreSummaryData data;
  final ValueChanged<KpiScoreSummaryRow>? onOpenPerson;

  @override
  State<ChatKpiScoreSummaryCard> createState() =>
      _ChatKpiScoreSummaryCardState();
}

class _ChatKpiScoreSummaryCardState extends State<ChatKpiScoreSummaryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final collapsible = data.rows.length > kKpiSummaryCollapsedRows;
    final visibleRanks = <int>{
      for (final r
          in (collapsible && !_expanded
              ? data.rows.take(kKpiSummaryCollapsedRows)
              : data.rows))
        r.rank,
    };

    return Container(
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
            DunesColors.borderSoft,
            role: DunesColorRole.border,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: DunesColors.brandPurpleDeep.withValues(alpha: 0.07),
            blurRadius: 14,
            spreadRadius: -2,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _header(data),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            child: _overview(data),
          ),
          if (data.gradeCounts.isNotEmpty && !data.allScoresZero)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: _gradeDistribution(data),
            ),
          if (data.allScoresZero)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: _notice('名单里的得分都还是 0，可能尚未评分'),
            ),
          const SizedBox(height: 8),
          for (final group in data.byDepartment)
            if (group.value.any((r) => visibleRanks.contains(r.rank)))
              _departmentBlock(
                group.key,
                group.value,
                visibleRanks: visibleRanks,
              ),
          if (collapsible)
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Container(
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.border,
                      ),
                      width: 0.7,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _expanded ? '收起' : '展开全部 ${data.rows.length} 人',
                      style: DunesTypography.sans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(
                          context,
                          DunesColors.brandPurpleDeep,
                        ),
                        height: 1.0,
                        context: context,
                      ),
                    ),
                    Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: DunesColors.resolve(
                        context,
                        DunesColors.brandPurpleDeep,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _header(KpiScoreSummaryData data) {
    final title = data.title.isEmpty ? '月度绩效考评汇总' : data.title;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.brandPurple,
                    role: DunesColorRole.surface,
                  ),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '沙丘绩效 · 汇总',
                style: DunesTypography.sans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: DunesColors.resolve(
                    context,
                    DunesColors.brandPurpleDeep,
                  ),
                  letterSpacing: 0.3,
                  height: 1.0,
                  context: context,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DunesTypography.sans(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: DunesColors.resolve(context, DunesColors.text),
              letterSpacing: -0.2,
              height: 1.25,
              context: context,
            ),
          ),
        ],
      ),
    );
  }

  Widget _overview(KpiScoreSummaryData data) {
    final avg = data.averageScore;
    final project = data.projectScore == null
        ? data.projectCoefficient
        : kpiProjectCoefficient(
            data.projectScore!,
            fallback: data.projectCoefficient ?? 0,
          );

    Widget cell(String caption, String value, {String unit = '', String? sub}) {
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              caption,
              style: DunesTypography.sans(
                fontSize: 10,
                color: DunesColors.resolve(context, DunesColors.text3),
                letterSpacing: 0.3,
                height: 1.0,
                context: context,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DunesTypography.mono(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: DunesColors.resolve(context, DunesColors.text),
                      letterSpacing: -0.6,
                      height: 1.0,
                      context: context,
                    ),
                  ),
                ),
                if (unit.isNotEmpty) ...[
                  const SizedBox(width: 2),
                  Text(
                    unit,
                    style: DunesTypography.sans(
                      fontSize: 10.5,
                      color: DunesColors.resolve(context, DunesColors.text3),
                      height: 1.0,
                      context: context,
                    ),
                  ),
                ],
              ],
            ),
            if (sub != null) ...[
              const SizedBox(height: 4),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DunesTypography.sans(
                  fontSize: 9.5,
                  color: DunesColors.resolve(context, DunesColors.amber),
                  height: 1.0,
                  context: context,
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget divider() => Container(
      width: 1,
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: DunesColors.resolve(
        context,
        DunesColors.brandPurpleLine,
        role: DunesColorRole.surface,
      ).withValues(alpha: 0.35),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            DunesColors.resolve(
              context,
              Color(0xFFF8F5FD),
              role: DunesColorRole.surface,
            ),
            DunesColors.resolve(
              context,
              DunesColors.brandPurpleSoft,
              role: DunesColorRole.surface,
            ),
          ],
        ),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          cell(
            '人数',
            '${data.rows.length}',
            unit: '人',
            sub:
                [
                  if (data.pendingCount > 0) '${data.pendingCount} 人待录入',
                  if (data.skippedCount > 0) '${data.skippedCount} 人不考核',
                ].isEmpty
                ? null
                : [
                    if (data.pendingCount > 0) '${data.pendingCount} 人待录入',
                    if (data.skippedCount > 0) '${data.skippedCount} 人不考核',
                  ].join(' · '),
          ),
          divider(),
          cell('均分', avg == null ? '—' : _fmtScore(avg)),
          divider(),
          cell(
            '项目绩效系数',
            project == null || project <= 0
                ? '—'
                : formatKpiProjectCoefficient(project),
            sub:
                data.projectScore != null &&
                    kpiProjectScoreOnTenScale(data.projectScore!)
                ? '项目得分 ${_fmtProject(data.projectScore!)}'
                : null,
          ),
        ],
      ),
    );
  }

  Widget _gradeDistribution(KpiScoreSummaryData data) {
    final counts = data.gradeCounts;
    final total = counts.fold<int>(0, (s, e) => s + e.value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '等级分布',
              style: DunesTypography.sans(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: DunesColors.resolve(context, DunesColors.text2),
                height: 1.0,
                context: context,
              ),
            ),
            const Spacer(),
            Text(
              '已评 $total 人',
              style: DunesTypography.sans(
                fontSize: 10,
                color: DunesColors.resolve(context, DunesColors.text3),
                height: 1.0,
                context: context,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 7,
            child: Row(
              children: [
                for (var i = 0; i < counts.length; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Expanded(
                    flex: counts[i].value,
                    child: Container(
                      color: DunesColors.resolveNullable(
                        context,
                        kpiSummaryGradeColors(counts[i].key).$1,
                        role: DunesColorRole.surface,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 10,
          runSpacing: 5,
          children: [
            for (final e in counts)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: DunesColors.resolveNullable(
                        context,
                        kpiSummaryGradeColors(e.key).$1,
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${e.key} ${e.value}人',
                    style: DunesTypography.sans(
                      fontSize: 10.5,
                      color: DunesColors.resolve(context, DunesColors.text2),
                      height: 1.0,
                      context: context,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _notice(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: DunesColors.resolve(
          context,
          DunesColors.amberSoft,
          role: DunesColorRole.surface,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 12,
            color: DunesColors.resolve(context, DunesColors.amber),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              text,
              style: DunesTypography.sans(
                fontSize: 10.5,
                color: DunesColors.resolve(context, DunesColors.amber),
                height: 1.3,
                context: context,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _departmentBlock(
    String department,
    List<KpiScoreSummaryRow> rows, {
    required Set<int> visibleRanks,
  }) {
    final scored = [
      for (final r in rows)
        if (!r.pending && !r.skipped && !r.unscored) r,
    ];
    final avg = scored.isEmpty
        ? null
        : scored.fold<double>(0, (s, r) => s + r.score) / scored.length;
    final projectScores = <double>{
      for (final r in rows)
        if (r.projectScore != null) r.projectScore!,
    };
    final project = projectScores.length == 1 ? projectScores.first : null;
    final coef = scored.isEmpty
        ? null
        : scored.fold<double>(0, (s, r) => s + r.coefficient) / scored.length;
    final shown = [
      for (final r in rows)
        if (visibleRanks.contains(r.rank)) r,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
          color: DunesColors.resolve(
            context,
            DunesColors.bgSoft,
            role: DunesColorRole.surface,
          ),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 12,
                decoration: BoxDecoration(
                  color: DunesColors.resolve(
                    context,
                    DunesColors.brandPurple,
                    role: DunesColorRole.surface,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  department,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DunesTypography.sans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: DunesColors.resolve(context, DunesColors.text),
                    height: 1.2,
                    context: context,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                [
                  '${rows.length} 人',
                  if (avg != null) '均分 ${_fmtScore(avg)}',
                  if (project != null)
                    '项目绩效系数 ${formatKpiProjectCoefficient(kpiProjectCoefficient(project))}',
                  if (project == null && coef != null) '系数 ${_fmtCoef(coef)}',
                ].join(' · '),
                style: DunesTypography.sans(
                  fontSize: 10.5,
                  color: DunesColors.resolve(context, DunesColors.text3),
                  height: 1.2,
                  context: context,
                ),
              ),
            ],
          ),
        ),
        for (var i = 0; i < shown.length; i++)
          _personRow(shown[i], last: i == shown.length - 1),
      ],
    );
  }

  Widget _personRow(KpiScoreSummaryRow r, {required bool last}) {
    final (gradeFg, gradeBg) = kpiSummaryGradeColors(r.gradeCode);
    final topThree =
        r.rank <= 3 && !r.pending && !r.skipped && !r.unscored && r.score > 0;
    final open = widget.onOpenPerson;
    final tappable =
        open != null && (r.canOpenDetail || widget.data.month.isNotEmpty);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key(
          r.userId > 0
              ? 'kpi-summary-person-${r.userId}'
              : 'kpi-summary-person-rank-${r.rank}',
        ),
        onTap: tappable ? () => open(r) : null,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(
                    bottom: BorderSide(
                      color: DunesColors.resolve(
                        context,
                        DunesColors.borderSoft,
                        role: DunesColorRole.border,
                      ),
                      width: 0.6,
                    ),
                  ),
          ),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: topThree
                      ? DunesColors.resolve(
                          context,
                          DunesColors.brandPurple,
                          role: DunesColorRole.surface,
                        )
                      : DunesColors.resolve(
                          context,
                          DunesColors.bgSoft,
                          role: DunesColorRole.surface,
                        ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${r.rank}',
                  style: DunesTypography.mono(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: topThree
                        ? DunesColors.resolve(context, Colors.white)
                        : DunesColors.resolve(context, DunesColors.text3),
                    height: 1.0,
                    context: context,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      r.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DunesTypography.sans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: DunesColors.resolve(context, DunesColors.text),
                        height: 1.25,
                        context: context,
                      ),
                    ),
                    if (r.position.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        r.position,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DunesTypography.sans(
                          fontSize: 10.5,
                          color: DunesColors.resolve(
                            context,
                            DunesColors.text3,
                          ),
                          height: 1.25,
                          context: context,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (r.skipped)
                Text(
                  r.skipLabel.isEmpty ? '不考核' : r.skipLabel,
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: DunesColors.resolve(context, DunesColors.text2),
                    height: 1.0,
                    context: context,
                  ),
                )
              else if (r.unscored)
                Text(
                  '—',
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: DunesColors.resolve(context, DunesColors.text3),
                    height: 1.0,
                    context: context,
                  ),
                )
              else if (r.pending)
                Text(
                  '待录入',
                  style: DunesTypography.sans(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: DunesColors.resolve(context, DunesColors.amber),
                    height: 1.0,
                    context: context,
                  ),
                )
              else ...[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      r.score.toStringAsFixed(2),
                      style: DunesTypography.mono(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: DunesColors.resolve(context, DunesColors.text),
                        letterSpacing: -0.4,
                        height: 1.1,
                        context: context,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '系数 ${_fmtCoef(r.coefficient)}',
                      style: DunesTypography.sans(
                        fontSize: 10,
                        color: DunesColors.resolve(context, DunesColors.text3),
                        height: 1.1,
                        context: context,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 9),
                Tooltip(
                  message: r.gradeLabel.isEmpty ? r.gradeCode : r.gradeLabel,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: r.gradeCode.length > 1 ? 6 : 0,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: DunesColors.resolveNullable(
                        context,
                        gradeBg,
                        role: DunesColorRole.surface,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: gradeFg.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      r.gradeCode.isEmpty ? '—' : r.gradeCode,
                      style: DunesTypography.sans(
                        fontSize: r.gradeCode.length > 1 ? 10.5 : 13,
                        fontWeight: FontWeight.w700,
                        color: gradeFg,
                        height: 1.0,
                        context: context,
                      ),
                    ),
                  ),
                ),
              ],
              if (tappable) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: DunesColors.resolve(context, DunesColors.text3),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
