import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';

class PermissionDomainMeta {
  const PermissionDomainMeta({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
}

class PermissionDef {
  const PermissionDef({
    required this.key,
    required this.domainId,
    required this.label,
    required this.description,
    this.isHighRisk = false,
    this.isTag4Scope = false,
    this.isWeeklyReportScope = false,
    this.isTaskSubKey = false,
    this.isMcpKey = false,
  });

  final String key;
  final String domainId;
  final String label;
  final String description;
  final bool isHighRisk;
  final bool isTag4Scope;
  final bool isWeeklyReportScope;
  final bool isTaskSubKey;
  final bool isMcpKey;

  String get taskSubKey =>
      isTaskSubKey ? key.replaceFirst('taskPermissions.', '') : '';

  String get mcpKey => isMcpKey ? key.replaceFirst('mcpPermissions.', '') : '';
}

const List<PermissionDomainMeta> kPermissionDomains = [
  PermissionDomainMeta(
    id: 'finance',
    title: '资金与公司全景',
    subtitle: '资金拆借、流水、账单与公司全景',
    icon: Icons.account_balance_wallet_rounded,
    color: Color(0xFFB45309),
  ),
  PermissionDomainMeta(
    id: 'hr',
    title: '薪酬、绩效与标签四',
    subtitle: '薪资报表、绩效考评、标签四范围与行政',
    icon: Icons.badge_rounded,
    color: Color(0xFF7045B2),
  ),
  PermissionDomainMeta(
    id: 'qianji',
    title: '千机任务与周报',
    subtitle: '千机工作台、任务子权限、工作周报与经营周报',
    icon: Icons.hub_rounded,
    color: Color(0xFF2563EB),
  ),
  PermissionDomainMeta(
    id: 'proposal',
    title: '提案、审批与合同',
    subtitle: '提案受理、付款发票审批与合同管理',
    icon: Icons.description_rounded,
    color: Color(0xFF0F766E),
  ),
  PermissionDomainMeta(
    id: 'ai',
    title: 'AI 与智能助手',
    subtitle: 'Turtle、语音助手、机器人与数字员工',
    icon: Icons.auto_awesome_rounded,
    color: Color(0xFF7C3AED),
  ),
  PermissionDomainMeta(
    id: 'supervise',
    title: '全域督查与效能',
    subtitle: '跨部门督查与全员工作态势查看',
    icon: Icons.visibility_rounded,
    color: Color(0xFFDC2626),
  ),
];

/// 全量非灯塔权限定义（灯塔权限由灯塔独立管理，此处完全排除）。
const List<PermissionDef> kPermissionDefs = [
  // 1. 资金与公司全景
  PermissionDef(
    key: 'fundSecondmentAccess',
    domainId: 'finance',
    label: '资金拆借',
    description: '查看与操作公司资金拆借台账',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'cashFlowAccess',
    domainId: 'finance',
    label: '资金流水',
    description: '查看公司银行及现金资金流水明细',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'monthlyBillAccess',
    domainId: 'finance',
    label: '月度账单',
    description: '查看公司月度收支账单汇总',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'dailyReconAccess',
    domainId: 'finance',
    label: '每日对账',
    description: '进入每日财务对账工作台',
  ),
  PermissionDef(
    key: 'mineCompanyView',
    domainId: 'finance',
    label: '我的 · 公司全景',
    description: '「我的」页面按全公司维度查看营收目标与数据池',
    isHighRisk: true,
  ),

  // 2. 薪酬、绩效与标签四
  PermissionDef(
    key: 'tag4Scope',
    domainId: 'hr',
    label: '标签四查看范围',
    description: '控制标签四视角：隐藏 / 仅本人 / 团队 / 全局',
    isHighRisk: true,
    isTag4Scope: true,
  ),
  PermissionDef(
    key: 'payrollReportAccess',
    domainId: 'hr',
    label: '薪资报表',
    description: '进入工作台工资报表与导入管理',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'kpiPerformanceAccess',
    domainId: 'hr',
    label: 'KPI 绩效工作台',
    description: '查看与参与月度 KPI 绩效考评',
  ),
  PermissionDef(
    key: 'kpiFollowupAccess',
    domainId: 'hr',
    label: 'KPI 绩效催办',
    description: '在绩效工作台中查看和执行催办页签',
  ),
  PermissionDef(
    key: 'hrPerformanceHrAccess',
    domainId: 'hr',
    label: '人事绩效 · HR 权限',
    description: 'HR 维度管理人事绩效流程与归档',
  ),
  PermissionDef(
    key: 'hrPerformanceFinalAccess',
    domainId: 'hr',
    label: '人事绩效 · 终评权限',
    description: '对人事绩效结果进行终评确认',
  ),
  PermissionDef(
    key: 'hrPerformanceFollowupAccess',
    domainId: 'hr',
    label: '人事绩效 · 跟进权限',
    description: '跟踪各部门人事绩效填报进度',
  ),
  PermissionDef(
    key: 'administrativeNoticeAccess',
    domainId: 'hr',
    label: '行政通知发布',
    description: '在工作台发布公司级行政公告通知',
  ),
  PermissionDef(
    key: 'broadcastAccess',
    domainId: 'hr',
    label: '全员群发广播',
    description: '向全员或指定部门发送广播消息',
  ),
  PermissionDef(
    key: 'travelImportAccess',
    domainId: 'hr',
    label: '差旅数据导入',
    description: '导入员工差旅报销与行程数据',
  ),
  PermissionDef(
    key: 'travelViewAll',
    domainId: 'hr',
    label: '差旅全员查看',
    description: '差旅地图查看全部员工（未开通仅本人及下属）',
  ),

  // 3. 千机任务与周报
  PermissionDef(
    key: 'qianjiAccess',
    domainId: 'qianji',
    label: '千机工作台入口',
    description: '基础千机协作与任务入口',
  ),
  PermissionDef(
    key: 'qianjiAdminAccess',
    domainId: 'qianji',
    label: '千机管理权限',
    description: '管理千机系统配置与高级运维项',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'weeklyReportAccess',
    domainId: 'qianji',
    label: '工作周报（填报与复核）',
    description: '提交个人工作周报与复核下属周报',
  ),
  PermissionDef(
    key: 'dunesWeeklyReportScope',
    domainId: 'qianji',
    label: '沙丘经营周报 · IM推送',
    description: '控制每周一 08:30 沙丘周报 IM 推送与视角：不推送 / 板块负责人 / 老板全局',
    isHighRisk: true,
    isWeeklyReportScope: true,
  ),
  PermissionDef(
    key: 'taskLookupAccess',
    domainId: 'qianji',
    label: '任务查阅',
    description: '跨人查阅任务列表与完成情况',
  ),
  PermissionDef(
    key: 'dailyReportLookupAccess',
    domainId: 'qianji',
    label: '日报查阅',
    description: '查阅团队与成员工作日报',
  ),
  PermissionDef(
    key: 'groupReplyLookupAccess',
    domainId: 'qianji',
    label: '群回复查阅',
    description: '查阅工作群响应时效与回复记录',
  ),
  PermissionDef(
    key: 'proposalSlaLookupAccess',
    domainId: 'qianji',
    label: '提案 SLA 查阅',
    description: '查阅提案流转节点 SLA 达标情况',
  ),
  PermissionDef(
    key: 'dunesRequirementAccess',
    domainId: 'qianji',
    label: '沙丘需求池',
    description: '进入工作台「沙丘需求池」子版块，查看全员提报需求并管理状态与回复',
  ),
  PermissionDef(
    key: 'taskPermissions.pending',
    domainId: 'qianji',
    label: '千机子项 · 待办任务',
    description: '千机待办任务面板访问',
    isTaskSubKey: true,
  ),
  PermissionDef(
    key: 'taskPermissions.teamSummary',
    domainId: 'qianji',
    label: '千机子项 · 团队汇总',
    description: '千机团队任务汇总视图',
    isTaskSubKey: true,
  ),
  PermissionDef(
    key: 'taskPermissions.recurring',
    domainId: 'qianji',
    label: '千机子项 · 周期任务',
    description: '管理与配置周期性重复任务',
    isTaskSubKey: true,
  ),
  PermissionDef(
    key: 'taskPermissions.config',
    domainId: 'qianji',
    label: '千机子项 · 规则配置',
    description: '配置千机任务分类与流转规则',
    isTaskSubKey: true,
  ),
  PermissionDef(
    key: 'taskPermissions.calendar',
    domainId: 'qianji',
    label: '千机子项 · 任务日历',
    description: '查看团队任务日历排期',
    isTaskSubKey: true,
  ),
  PermissionDef(
    key: 'taskPermissions.import',
    domainId: 'qianji',
    label: '千机子项 · 批量导入',
    description: '通过模板批量导入任务数据',
    isTaskSubKey: true,
  ),
  PermissionDef(
    key: 'taskPermissions.importHistory',
    domainId: 'qianji',
    label: '千机子项 · 导入历史',
    description: '查看历史任务批量导入记录',
    isTaskSubKey: true,
  ),

  // 4. 提案、审批与合同
  PermissionDef(
    key: 'proposalIntakeAccess',
    domainId: 'proposal',
    label: '提案受理',
    description: '进入提案受理工作台处理新提案',
  ),
  PermissionDef(
    key: 'proposalIntakeViewAll',
    domainId: 'proposal',
    label: '提案全员可见',
    description: '查看全公司所有提案明细（不限本人负责）',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'paymentInvoiceAccess',
    domainId: 'proposal',
    label: '付款与发票审批',
    description: '进入付款发票审批聚合视图',
  ),
  PermissionDef(
    key: 'contractViewAccess',
    domainId: 'proposal',
    label: '合同查看',
    description: '查看企业合同台账与正文',
  ),
  PermissionDef(
    key: 'contractConfigAccess',
    domainId: 'proposal',
    label: '合同配置',
    description: '配置合同类型、模板与审批规则',
  ),
  PermissionDef(
    key: 'contractKbSyncAccess',
    domainId: 'proposal',
    label: '合同知识库同步',
    description: '将合同文档同步至企业知识库',
  ),

  // 5. AI 与智能助手
  PermissionDef(
    key: 'turtleDrawingAccess',
    domainId: 'ai',
    label: 'Turtle 画图',
    description: '允许在 Turtle 中生成图片。普通对话和识图对内部用户开放。',
  ),
  PermissionDef(
    key: 'turtleCodexAccess',
    domainId: 'ai',
    label: 'Turtle Codex',
    description: '授权在 Turtle 中调用本机隔离执行的 Codex 模型（生成文字与临时交付文件，默认关闭）。',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'turtleAntigravityAccess',
    domainId: 'ai',
    label: 'Turtle 反重力',
    description: '授权在 Turtle 中调用本机隔离执行的 Antigravity（反重力）模型（生成文字与临时交付文件，默认关闭）。',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'turtleProModeAccess',
    domainId: 'ai',
    label: 'Turtle 专业模式（DSH）',
    description: '授权在 Turtle 中使用专业模式（沙箱 PPT / HTML / PDF 制作与精修，默认关闭）。',
  ),
  PermissionDef(
    key: 'computeMonitorAccess',
    domainId: 'ai',
    label: '算力监控',
    description: '查看集群实时算力、四机节点、模型用量、成本核算与排程',
  ),
  PermissionDef(
    key: 'novaVoiceCallAccess',
    domainId: 'ai',
    label: '语音通话助手',
    description: '启用 AI 语音通话与实时对话',
  ),
  PermissionDef(
    key: 'robotAccess',
    domainId: 'ai',
    label: '机器人配置',
    description: '查看与管理群机器人及自动推送',
  ),
  PermissionDef(
    key: 'digitalEmployeeAccess',
    domainId: 'ai',
    label: '数字员工',
    description: '访问与调用企业数字员工能力',
  ),
  PermissionDef(
    key: 'mcpPermissions.shushang',
    domainId: 'ai',
    label: 'MCP · 数商查数工具',
    description: '授权在 Turtle 中调用外部数商查数 MCP（默认关闭，前后端强校验）',
    isHighRisk: true,
    isMcpKey: true,
  ),
  PermissionDef(
    key: 'mcpPermissions.shushang-verify',
    domainId: 'ai',
    label: 'MCP · 数商核销数据查询',
    description: '授权在 Turtle 中调用数商核销数据查询 MCP（默认关闭，前后端强校验）',
    isHighRisk: true,
    isMcpKey: true,
  ),
  PermissionDef(
    key: 'mcpPermissions.bpstudio',
    domainId: 'ai',
    label: 'MCP · 专业BP制作（全量知识库）',
    description: '授权在 Turtle 中跨部门检索全量知识库并使用 8 套精选风格制作专业 BP（默认关闭，前后端强校验）',
    isHighRisk: true,
    isMcpKey: true,
  ),

  // 6. 全域督查与效能
  PermissionDef(
    key: 'meetingMinutesSuperviseAll',
    domainId: 'supervise',
    label: '会议纪要全域督查',
    description: '跨部门查看全公司会议纪要与录音转写',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'kbSuperviseAll',
    domainId: 'supervise',
    label: '知识库全域督查',
    description: '跨部门查看全公司知识库空间文档',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'sessionSuperviseAll',
    domainId: 'supervise',
    label: '会话全域督查',
    description: '督查 AI 对话与重点工作会话记录',
    isHighRisk: true,
  ),
  PermissionDef(
    key: 'cursorSuperviseAll',
    domainId: 'supervise',
    label: 'Cursor 全域督查',
    description: '查看研发团队 AI 编程效能数据',
  ),
  PermissionDef(
    key: 'workSituationViewAll',
    domainId: 'supervise',
    label: '工作态势全员查看',
    description: '查看全部门工作态势（未开通仅本人及下属）',
  ),
  PermissionDef(
    key: 'workProfileViewAll',
    domainId: 'supervise',
    label: '工作画像全员查看',
    description: '查看全员工作画像分析报告',
  ),
  PermissionDef(
    key: 'tag3DailyViewAll',
    domainId: 'supervise',
    label: '标签三日报全员查看',
    description: '查看全员标签三每日进展汇报',
  ),
  PermissionDef(
    key: 'appUsageViewAll',
    domainId: 'supervise',
    label: '应用使用全员查看',
    description: '查看全员客户端使用热力与活跃度',
  ),
  PermissionDef(
    key: 'permissionConsoleAccess',
    domainId: 'supervise',
    label: '权限控制台入口',
    description: '授权其他核心高管共同管理权限控制台',
    isHighRisk: true,
  ),
];

const Map<String, String> kTag4ScopeLabels = {
  'none': '隐藏',
  'self': '仅本人',
  'team': '团队',
  'all': '全局',
};

const Map<String, String> kWeeklyReportScopeLabels = {
  'none': '不推送',
  'leader': '板块负责人',
  'boss': '老板全局',
};

class PermissionUserItem {
  const PermissionUserItem({
    required this.id,
    required this.username,
    required this.displayName,
    required this.phone,
    required this.departmentName,
    required this.title,
    required this.avatarPreset,
    required this.avatarObjectKey,
    required this.roles,
    required this.permissions,
    required this.tag4Scope,
    this.dunesWeeklyReportScope = 'none',
    required this.taskPermissions,
    this.mcpPermissions = const {},
  });

  final int id;
  final String username;
  final String displayName;
  final String phone;
  final String departmentName;
  final String title;
  final String avatarPreset;
  final String avatarObjectKey;
  final List<String> roles;
  final Map<String, bool> permissions;
  final String tag4Scope;
  final String dunesWeeklyReportScope;
  final Map<String, bool> taskPermissions;
  final Map<String, bool> mcpPermissions;

  String get nameOrFallback =>
      displayName.trim().isNotEmpty ? displayName.trim() : username;

  String get shortSubtitle {
    final parts = <String>[];
    if (departmentName.trim().isNotEmpty) parts.add(departmentName.trim());
    if (title.trim().isNotEmpty) parts.add(title.trim());
    return parts.isEmpty ? phone : parts.join(' · ');
  }

  bool isAuthorizedFor(PermissionDef def) {
    if (def.isTag4Scope) {
      return tag4Scope == 'all' || tag4Scope == 'team';
    }
    if (def.isWeeklyReportScope) {
      return dunesWeeklyReportScope == 'boss' ||
          dunesWeeklyReportScope == 'leader';
    }
    if (def.isTaskSubKey) {
      return taskPermissions[def.taskSubKey] == true;
    }
    if (def.isMcpKey) {
      return mcpPermissions[def.mcpKey] == true;
    }
    return permissions[def.key] == true;
  }

  bool boolValueFor(PermissionDef def) {
    if (def.isTaskSubKey) {
      return taskPermissions[def.taskSubKey] == true;
    }
    if (def.isMcpKey) {
      return mcpPermissions[def.mcpKey] == true;
    }
    return permissions[def.key] == true;
  }

  int get activePermissionCount {
    var count = 0;
    for (final def in kPermissionDefs) {
      if (def.isTag4Scope) {
        if (tag4Scope == 'team' || tag4Scope == 'all') count++;
      } else if (def.isWeeklyReportScope) {
        if (dunesWeeklyReportScope == 'leader' ||
            dunesWeeklyReportScope == 'boss') {
          count++;
        }
      } else if (boolValueFor(def)) {
        count++;
      }
    }
    return count;
  }

  PermissionUserItem withUpdated(String key, dynamic value) {
    if (key == 'tag4Scope') {
      return PermissionUserItem(
        id: id,
        username: username,
        displayName: displayName,
        phone: phone,
        departmentName: departmentName,
        title: title,
        avatarPreset: avatarPreset,
        avatarObjectKey: avatarObjectKey,
        roles: roles,
        permissions: permissions,
        tag4Scope: value.toString(),
        dunesWeeklyReportScope: dunesWeeklyReportScope,
        taskPermissions: taskPermissions,
      );
    }
    if (key == 'dunesWeeklyReportScope') {
      return PermissionUserItem(
        id: id,
        username: username,
        displayName: displayName,
        phone: phone,
        departmentName: departmentName,
        title: title,
        avatarPreset: avatarPreset,
        avatarObjectKey: avatarObjectKey,
        roles: roles,
        permissions: permissions,
        tag4Scope: tag4Scope,
        dunesWeeklyReportScope: value.toString(),
        taskPermissions: taskPermissions,
        mcpPermissions: mcpPermissions,
      );
    }
    if (key.startsWith('taskPermissions.')) {
      final sub = key.replaceFirst('taskPermissions.', '');
      final nextTask = Map<String, bool>.from(taskPermissions);
      nextTask[sub] = value == true;
      return PermissionUserItem(
        id: id,
        username: username,
        displayName: displayName,
        phone: phone,
        departmentName: departmentName,
        title: title,
        avatarPreset: avatarPreset,
        avatarObjectKey: avatarObjectKey,
        roles: roles,
        permissions: permissions,
        tag4Scope: tag4Scope,
        dunesWeeklyReportScope: dunesWeeklyReportScope,
        taskPermissions: nextTask,
        mcpPermissions: mcpPermissions,
      );
    }
    if (key.startsWith('mcpPermissions.')) {
      final mcpKey = key.replaceFirst('mcpPermissions.', '');
      final nextMcp = Map<String, bool>.from(mcpPermissions);
      nextMcp[mcpKey] = value == true;
      return PermissionUserItem(
        id: id,
        username: username,
        displayName: displayName,
        phone: phone,
        departmentName: departmentName,
        title: title,
        avatarPreset: avatarPreset,
        avatarObjectKey: avatarObjectKey,
        roles: roles,
        permissions: permissions,
        tag4Scope: tag4Scope,
        taskPermissions: taskPermissions,
        mcpPermissions: nextMcp,
      );
    }
    final nextPerms = Map<String, bool>.from(permissions);
    nextPerms[key] = value == true;
    return PermissionUserItem(
      id: id,
      username: username,
      displayName: displayName,
      phone: phone,
      departmentName: departmentName,
      title: title,
      avatarPreset: avatarPreset,
      avatarObjectKey: avatarObjectKey,
      roles: roles,
      permissions: nextPerms,
      tag4Scope: tag4Scope,
      dunesWeeklyReportScope: dunesWeeklyReportScope,
      taskPermissions: taskPermissions,
      mcpPermissions: mcpPermissions,
    );
  }

  factory PermissionUserItem.fromJson(Map<String, dynamic> json) {
    final permsRaw = json['permissions'];
    final perms = <String, bool>{};
    if (permsRaw is Map) {
      permsRaw.forEach((k, v) {
        perms[k.toString()] = v == true;
      });
    }
    final taskRaw = json['taskPermissions'];
    final tasks = <String, bool>{};
    if (taskRaw is Map) {
      taskRaw.forEach((k, v) {
        tasks[k.toString()] = v == true;
      });
    }
    final mcpRaw = json['mcpPermissions'];
    final mcps = <String, bool>{};
    if (mcpRaw is Map) {
      mcpRaw.forEach((k, v) {
        mcps[k.toString()] = v == true;
      });
    }
    return PermissionUserItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      username: (json['username'] ?? '').toString(),
      displayName: (json['displayName'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      departmentName: (json['departmentName'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      avatarPreset: (json['avatarPreset'] ?? '').toString(),
      avatarObjectKey: (json['avatarObjectKey'] ?? '').toString(),
      roles: (json['roles'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      permissions: perms,
      tag4Scope: (json['tag4Scope'] ?? 'self').toString().trim().toLowerCase(),
      dunesWeeklyReportScope:
          (json['dunesWeeklyReportScope'] ?? 'none').toString().trim().toLowerCase(),
      taskPermissions: tasks,
      mcpPermissions: mcps,
    );
  }
}

class PermissionAuditItem {
  const PermissionAuditItem({
    required this.id,
    required this.operatorName,
    required this.targetUserName,
    required this.permissionKey,
    required this.permissionLabel,
    required this.oldValue,
    required this.newValue,
    required this.action,
    required this.createdAt,
  });

  final int id;
  final String operatorName;
  final String targetUserName;
  final String permissionKey;
  final String permissionLabel;
  final String oldValue;
  final String newValue;
  final String action;
  final String createdAt;

  factory PermissionAuditItem.fromJson(Map<String, dynamic> json) {
    return PermissionAuditItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      operatorName: (json['operatorName'] ?? '').toString(),
      targetUserName: (json['targetUserName'] ?? '').toString(),
      permissionKey: (json['permissionKey'] ?? '').toString(),
      permissionLabel: (json['permissionLabel'] ?? '').toString(),
      oldValue: (json['oldValue'] ?? '').toString(),
      newValue: (json['newValue'] ?? '').toString(),
      action: (json['action'] ?? 'toggle').toString(),
      createdAt: (json['createdAt'] ?? '').toString(),
    );
  }
}

class PermissionConsoleService {
  PermissionConsoleService(this.session);

  final AuthSession session;

  Future<List<PermissionUserItem>> fetchOverview() async {
    final resp = await dunesHttpGet(session, '/permission-console/overview');
    final data = _unwrap(resp);
    final rawList = (data is Map ? data['users'] : null) as List<dynamic>? ??
        const [];
    return rawList
        .whereType<Map>()
        .map(
          (item) => PermissionUserItem.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  Future<void> toggleUsers({
    required List<int> userIds,
    required String key,
    required dynamic value,
  }) async {
    final resp = await dunesHttpPost(
      session,
      '/permission-console/toggle',
      body: jsonEncode({'userIds': userIds, 'key': key, 'value': value}),
    );
    _unwrap(resp);
  }

  Future<void> copyFromUser({
    required int fromUserId,
    required int toUserId,
  }) async {
    final resp = await dunesHttpPost(
      session,
      '/permission-console/copy',
      body: jsonEncode({'fromUserId': fromUserId, 'toUserId': toUserId}),
    );
    _unwrap(resp);
  }

  Future<List<PermissionAuditItem>> fetchAudit() async {
    final resp = await dunesHttpGet(session, '/permission-console/audit');
    final data = _unwrap(resp);
    final rawList = (data is Map ? data['items'] : null) as List<dynamic>? ??
        const [];
    return rawList
        .whereType<Map>()
        .map(
          (item) =>
              PermissionAuditItem.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false);
  }

  dynamic _unwrap(http.Response resp) {
    final text = utf8.decode(resp.bodyBytes);
    Map<String, dynamic>? decoded;
    try {
      final parsed = jsonDecode(text);
      if (parsed is Map<String, dynamic>) {
        decoded = parsed;
      }
    } catch (_) {}

    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      if (decoded != null && decoded.containsKey('data')) {
        if (decoded['success'] == false) {
          throw Exception(decoded['message'] ?? '请求失败');
        }
        return decoded['data'];
      }
      return decoded ?? text;
    }

    final msg = decoded?['message']?.toString() ??
        decoded?['error']?.toString() ??
        '请求失败';
    throw Exception('$msg (${resp.statusCode})');
  }
}
