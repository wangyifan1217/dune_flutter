import 'dart:convert';

import '../../core/config/dunes_defaults.dart';

class AuthSession {
  const AuthSession({
    required this.phone,
    required this.userId,
    required this.token,
    required this.apiBase,
    required this.roles,
    this.displayName,
    this.departmentId,
    this.departmentName = '',
    this.jobTitle = '',
    this.avatarUrl = '',
    this.avatarPreset = '',
    this.userType = 'ORG',
    this.novaLocalStorage,
    this.lighthouseAccess = false,
    this.lighthouseAudienceAccess = true,
    this.netTaAccess = false,
    this.hideSensitiveFinance = false,
    this.qianjiAccess = false,
    this.turtleDrawingAccess = false,
    this.turtleCodexAccess = false,
    this.turtleAntigravityAccess = false,
    this.turtleProModeAccess = false,
    this.computeMonitorAccess = false,
    this.novaVoiceCallAccess = false,
    this.novaVoiceCallLang = 'zh',
    this.novaVoiceCallVoice = 'female',
    this.qianjiAdminAccess = false,
    this.weeklyReportDualTreeAccess = false,
    this.taskPermissions = const {},
    this.mcpPermissions = const {},
    this.robotAccess = false,
    this.digitalEmployeeAccess = false,
    this.digitalEmployeeAccessKnown = false,
    this.hrbpAccess = false,
    this.administrativeNoticeAccess = false,
    this.broadcastAccess = false,
    this.fundSecondmentAccess = false,
    this.cashFlowAccess = false,
    this.monthlyBillAccess = false,
    this.taskLookupAccess = false,
    this.dailyReportLookupAccess = false,
    this.groupReplyLookupAccess = false,
    this.proposalSlaLookupAccess = false,
    this.contractViewAccess = false,
    this.contractConfigAccess = false,
    this.contractKbSyncAccess = false,
    this.proposalIntakeAccess = false,
    this.proposalIntakeViewAll = false,
    this.mineCompanyView = false,
    this.travelImportAccess = false,
    this.travelViewAll = false,
    this.workSituationViewAll = false,
    this.appUsageViewAll = false,
    this.kpiPerformanceAccess = false,
    this.kpiFollowupAccess = false,
    this.hrPerformanceHrAccess = false,
    this.hrPerformanceFinalAccess = false,
    this.hrPerformanceFollowupAccess = false,
    this.payrollReportAccess = false,
    this.paymentInvoiceAccess = false,
    this.tag4Scope = '',
    this.permissionConsoleAccess = false,
    this.dunesRequirementAccess = false,
  });

  final String phone;
  final int userId;
  final String token;
  final String apiBase;
  final List<String> roles;
  final String? displayName;
  final int? departmentId;
  final String departmentName;
  final String jobTitle;
  final String avatarUrl;
  final String avatarPreset;
  final String userType;
  final bool lighthouseAccess;

  /// 灯塔行上的「谁能看到」。旧会话没这个字段时仍显示；服务端明确关掉后才收起。
  final bool lighthouseAudienceAccess;
  final bool netTaAccess;

  /// 灯塔隐藏账款 / 人效 / 净TA / 资金。按手机号在后端拦截，前端用来藏「资金」页签。
  final bool hideSensitiveFinance;
  final bool qianjiAccess;
  final bool turtleDrawingAccess;
  final bool turtleCodexAccess;
  final bool turtleAntigravityAccess;
  final bool turtleProModeAccess;
  final bool computeMonitorAccess;
  final bool novaVoiceCallAccess;
  final String novaVoiceCallLang;
  final String novaVoiceCallVoice;
  final bool qianjiAdminAccess;
  final bool weeklyReportDualTreeAccess;
  final Map<String, bool> taskPermissions;
  final Map<String, bool> mcpPermissions;
  final bool robotAccess;
  final bool digitalEmployeeAccess;

  /// `/users/me` 是否下发了 digitalEmployeeAccess。旧后端无此字段时保持 Hub 全员可见。
  final bool digitalEmployeeAccessKnown;

  /// Backend-controlled access to the administrative notice module.
  final bool administrativeNoticeAccess;

  /// Backend-controlled access to publish company broadcasts.
  final bool broadcastAccess;

  /// 后端下发的 NOVA「资金借调」看板开关。
  final bool fundSecondmentAccess;

  /// 后端下发的 NOVA「资金流向」看板开关。
  final bool cashFlowAccess;

  /// 后端下发的 NOVA「月结」看板开关。
  final bool monthlyBillAccess;

  /// 业务查阅「任务」。关闭后入口隐藏，对应接口拒绝访问。
  final bool taskLookupAccess;

  /// 业务查阅「日报」。
  final bool dailyReportLookupAccess;

  /// 业务查阅「群响应」。
  final bool groupReplyLookupAccess;

  /// 业务查阅「提案时效」。关闭后入口隐藏，对应接口拒绝访问。
  final bool proposalSlaLookupAccess;

  /// 合同归集查看权限。
  final bool contractViewAccess;

  /// 合同归集配置/新增权限。
  final bool contractConfigAccess;

  /// 合同归集：同步台账合同知识库状态。
  final bool contractKbSyncAccess;

  /// 工作台「协作 / 提案」访问权限。
  final bool proposalIntakeAccess;

  /// 工作台协作提案查看全部；未开通时列表由服务端按相关人过滤。
  final bool proposalIntakeViewAll;

  /// 「我的」看全公司：营收目标、数据池、已完成提案按全公司展示。
  final bool mineCompanyView;

  /// 工作台行政「差旅导入」。
  final bool travelImportAccess;

  /// 差旅地图查看全部员工；未开通仅自己及下属。
  final bool travelViewAll;

  /// 工作情况查看全部部门；未开通仅自己及下属。
  final bool workSituationViewAll;

  /// 使用热力查看全部人员；未开通仅自己及下属。
  final bool appUsageViewAll;

  /// 工作台行政「月度绩效考评」。
  final bool kpiPerformanceAccess;

  /// 月度绩效考评里的「催办」页签。
  final bool kpiFollowupAccess;
  final bool hrPerformanceHrAccess;
  final bool hrPerformanceFinalAccess;
  final bool hrPerformanceFollowupAccess;

  /// 工作台行政「工资报表」。
  final bool payrollReportAccess;

  /// 工作台协作「付款发票审批」。
  final bool paymentInvoiceAccess;

  /// 「标签四」视角范围：none（隐藏）/ self（仅本人，默认）/ team（本人+主管团队）/ all（全局三视角）。
  final String tag4Scope;

  /// 工作台「权限控制台」入口开关（不含灯塔）。
  final bool permissionConsoleAccess;

  /// 工作台「沙丘需求池」子版块开关（受权限控制台管理）。
  final bool dunesRequirementAccess;

  /// 严格由后端 `org_user.permission_console_access` 控制展示。
  bool get effectivePermissionConsoleAccess {
    if (isExternalUser) return false;
    return permissionConsoleAccess || DunesDefaults.localLighthouseAccessBypass;
  }

  bool get effectiveDunesRequirementAccess {
    if (isExternalUser) return false;
    return dunesRequirementAccess || DunesDefaults.localLighthouseAccessBypass;
  }

  /// 外部受控 MCP 权限（如 `shushang`），严格以服务端 `org_user.mcp_permissions` 为准，默认关闭。
  bool hasMcpAccess(String serverKey) {
    if (isExternalUser) return false;
    return mcpPermissions[serverKey] == true;
  }

  bool get effectiveShushangMcpAccess => hasMcpAccess('shushang');
  bool get effectiveShushangVerifyMcpAccess => hasMcpAccess('shushang-verify');
  bool get effectiveBpStudioMcpAccess => hasMcpAccess('bpstudio');

  String get effectiveTag4Scope {
    if (isExternalUser) return 'none';
    final normalized = tag4Scope.trim().toLowerCase();
    if (const <String>{'none', 'self', 'team', 'all'}.contains(normalized)) {
      return normalized;
    }
    return 'self';
  }

  /// 后端下发的「任务汇总」能力开关；未下发时工作台会走接口探测。
  final bool hrbpAccess;

  bool get isExternalUser => userType.toUpperCase() == 'EXTERNAL';

  /// 内部员工可打卡，外部账号不可用。
  bool get canUseAttendance => !isExternalUser;

  /// 本地联调网关时自动视为已开通灯塔（见 [DunesDefaults.localLighthouseAccessBypass]）。
  bool get effectiveLighthouseAccess =>
      lighthouseAccess || DunesDefaults.localLighthouseAccessBypass;

  /// 后端下发的灯塔「净TA」标签访问权限。
  bool get effectiveNetTaAccess =>
      netTaAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveQianjiAccess =>
      qianjiAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveTurtleAccess => !isExternalUser;

  bool get canDrawWithTurtle => effectiveTurtleAccess && turtleDrawingAccess;

  bool get canUseTurtleCodex => effectiveTurtleAccess && turtleCodexAccess;

  bool get canUseTurtleAntigravity =>
      effectiveTurtleAccess && turtleAntigravityAccess;

  bool get canUseTurtleMacModels =>
      canUseTurtleCodex || canUseTurtleAntigravity;

  bool get canUseTurtleProMode => effectiveTurtleAccess && turtleProModeAccess;

  bool get effectiveComputeMonitorAccess =>
      computeMonitorAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveNovaVoiceCallAccess =>
      novaVoiceCallAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveQianjiAdminAccess =>
      qianjiAdminAccess || DunesDefaults.localLighthouseAccessBypass;

  bool _taskPermission(String key, bool fallback) {
    if (DunesDefaults.localLighthouseAccessBypass) return true;
    if (taskPermissions.containsKey(key)) return taskPermissions[key] == true;
    return fallback;
  }

  bool get taskPendingAccess => _taskPermission('pending', true);

  bool get taskTeamSummaryAccess => _taskPermission('teamSummary', false);

  bool get taskRecurringAccess => _taskPermission('recurring', false);

  bool get taskConfigAccess => _taskPermission('config', false);

  bool get taskCalendarAccess => _taskPermission('calendar', false);

  bool get taskImportAccess => _taskPermission('import', false);

  bool get taskImportHistoryAccess => _taskPermission('importHistory', false);

  bool get effectiveRobotAccess =>
      robotAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveDigitalEmployeeAccess {
    if (DunesDefaults.localLighthouseAccessBypass) return true;
    if (!digitalEmployeeAccessKnown) return effectiveQianjiAccess;
    return digitalEmployeeAccess;
  }

  bool get effectiveAdministrativeNoticeAccess => administrativeNoticeAccess;

  bool get effectiveBroadcastAccess => broadcastAccess;

  bool get effectiveFundSecondmentAccess =>
      fundSecondmentAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveCashFlowAccess =>
      cashFlowAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveMonthlyBillAccess =>
      monthlyBillAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveContractConfigAccess => contractConfigAccess;

  bool get effectiveContractKbSyncAccess => contractKbSyncAccess;

  bool get effectiveContractViewAccess =>
      contractViewAccess || contractConfigAccess || contractKbSyncAccess;

  bool get effectiveProposalIntakeAccess =>
      proposalIntakeAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveTravelImportAccess =>
      travelImportAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveKpiPerformanceAccess =>
      kpiPerformanceAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectiveKpiFollowupAccess =>
      kpiFollowupAccess || DunesDefaults.localLighthouseAccessBypass;

  bool get effectivePayrollReportAccess => payrollReportAccess;

  bool get effectivePaymentInvoiceAccess =>
      paymentInvoiceAccess || DunesDefaults.localLighthouseAccessBypass;

  AuthSession withLocalDevGrants() {
    var next = this;
    if (DunesDefaults.localLighthouseAccessBypass) {
      if (!next.lighthouseAccess) {
        next = next.copyWith(lighthouseAccess: true);
      }
      if (!next.netTaAccess) {
        next = next.copyWith(netTaAccess: true);
      }
      if (!next.qianjiAccess) {
        next = next.copyWith(qianjiAccess: true);
      }
      if (!next.qianjiAdminAccess) {
        next = next.copyWith(qianjiAdminAccess: true);
      }
      if (!next.robotAccess) {
        next = next.copyWith(robotAccess: true);
      }
      if (!next.digitalEmployeeAccess) {
        next = next.copyWith(
          digitalEmployeeAccess: true,
          digitalEmployeeAccessKnown: true,
        );
      }
      if (!next.fundSecondmentAccess) {
        next = next.copyWith(fundSecondmentAccess: true);
      }
      if (!next.cashFlowAccess) {
        next = next.copyWith(cashFlowAccess: true);
      }
      if (!next.monthlyBillAccess) {
        next = next.copyWith(monthlyBillAccess: true);
      }
      if (!next.taskLookupAccess) {
        next = next.copyWith(taskLookupAccess: true);
      }
      if (!next.dailyReportLookupAccess) {
        next = next.copyWith(dailyReportLookupAccess: true);
      }
      if (!next.groupReplyLookupAccess) {
        next = next.copyWith(groupReplyLookupAccess: true);
      }
      if (!next.workSituationViewAll) {
        next = next.copyWith(workSituationViewAll: true);
      }
      if (!next.appUsageViewAll) {
        next = next.copyWith(appUsageViewAll: true);
      }
    }
    return next;
  }

  /// Nova Provisioning 结果，注入 WebView localStorage（与 dunes JWT 分离）。
  final Map<String, String>? novaLocalStorage;

  static const _initialScreenFromDefine = String.fromEnvironment(
    'DUNES_INITIAL_SCREEN',
    defaultValue: '',
  );

  String get landingScreen =>
      _initialScreenFromDefine.isNotEmpty ? _initialScreenFromDefine : 'C1';

  bool get canUseApproval => roles.any(
    (r) => {'BUSINESS', 'INITIATOR', 'FINANCE', 'ADMIN'}.contains(r),
  );

  AuthSession copyWith({
    String? phone,
    int? userId,
    String? token,
    String? apiBase,
    List<String>? roles,
    String? displayName,
    int? departmentId,
    String? departmentName,
    String? jobTitle,
    String? avatarUrl,
    String? avatarPreset,
    String? userType,
    Map<String, String>? novaLocalStorage,
    bool? lighthouseAccess,
    bool? lighthouseAudienceAccess,
    bool? netTaAccess,
    bool? hideSensitiveFinance,
    bool? qianjiAccess,
    bool? turtleDrawingAccess,
    bool? turtleCodexAccess,
    bool? turtleAntigravityAccess,
    bool? turtleProModeAccess,
    bool? computeMonitorAccess,
    bool? novaVoiceCallAccess,
    String? novaVoiceCallLang,
    String? novaVoiceCallVoice,
    bool? qianjiAdminAccess,
    bool? weeklyReportDualTreeAccess,
    Map<String, bool>? taskPermissions,
    Map<String, bool>? mcpPermissions,
    bool? robotAccess,
    bool? digitalEmployeeAccess,
    bool? digitalEmployeeAccessKnown,
    bool? hrbpAccess,
    bool? administrativeNoticeAccess,
    bool? broadcastAccess,
    bool? fundSecondmentAccess,
    bool? cashFlowAccess,
    bool? monthlyBillAccess,
    bool? taskLookupAccess,
    bool? dailyReportLookupAccess,
    bool? groupReplyLookupAccess,
    bool? proposalSlaLookupAccess,
    bool? contractViewAccess,
    bool? contractConfigAccess,
    bool? contractKbSyncAccess,
    bool? proposalIntakeAccess,
    bool? proposalIntakeViewAll,
    bool? mineCompanyView,
    bool? travelImportAccess,
    bool? travelViewAll,
    bool? workSituationViewAll,
    bool? appUsageViewAll,
    bool? kpiPerformanceAccess,
    bool? kpiFollowupAccess,
    bool? hrPerformanceHrAccess,
    bool? hrPerformanceFinalAccess,
    bool? hrPerformanceFollowupAccess,
    bool? payrollReportAccess,
    bool? paymentInvoiceAccess,
    String? tag4Scope,
    bool? permissionConsoleAccess,
    bool? dunesRequirementAccess,
  }) {
    return AuthSession(
      phone: phone ?? this.phone,
      userId: userId ?? this.userId,
      token: token ?? this.token,
      apiBase: apiBase ?? this.apiBase,
      roles: roles ?? this.roles,
      displayName: displayName ?? this.displayName,
      departmentId: departmentId ?? this.departmentId,
      departmentName: departmentName ?? this.departmentName,
      jobTitle: jobTitle ?? this.jobTitle,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      avatarPreset: avatarPreset ?? this.avatarPreset,
      userType: userType ?? this.userType,
      novaLocalStorage: novaLocalStorage ?? this.novaLocalStorage,
      lighthouseAccess: lighthouseAccess ?? this.lighthouseAccess,
      lighthouseAudienceAccess:
          lighthouseAudienceAccess ?? this.lighthouseAudienceAccess,
      netTaAccess: netTaAccess ?? this.netTaAccess,
      hideSensitiveFinance: hideSensitiveFinance ?? this.hideSensitiveFinance,
      qianjiAccess: qianjiAccess ?? this.qianjiAccess,
      turtleDrawingAccess: turtleDrawingAccess ?? this.turtleDrawingAccess,
      turtleCodexAccess: turtleCodexAccess ?? this.turtleCodexAccess,
      turtleAntigravityAccess:
          turtleAntigravityAccess ?? this.turtleAntigravityAccess,
      turtleProModeAccess: turtleProModeAccess ?? this.turtleProModeAccess,
      computeMonitorAccess: computeMonitorAccess ?? this.computeMonitorAccess,
      novaVoiceCallAccess: novaVoiceCallAccess ?? this.novaVoiceCallAccess,
      novaVoiceCallLang: novaVoiceCallLang ?? this.novaVoiceCallLang,
      novaVoiceCallVoice: novaVoiceCallVoice ?? this.novaVoiceCallVoice,
      qianjiAdminAccess: qianjiAdminAccess ?? this.qianjiAdminAccess,
      weeklyReportDualTreeAccess:
          weeklyReportDualTreeAccess ?? this.weeklyReportDualTreeAccess,
      taskPermissions: taskPermissions ?? this.taskPermissions,
      mcpPermissions: mcpPermissions ?? this.mcpPermissions,
      robotAccess: robotAccess ?? this.robotAccess,
      digitalEmployeeAccess:
          digitalEmployeeAccess ?? this.digitalEmployeeAccess,
      digitalEmployeeAccessKnown:
          digitalEmployeeAccessKnown ?? this.digitalEmployeeAccessKnown,
      hrbpAccess: hrbpAccess ?? this.hrbpAccess,
      administrativeNoticeAccess:
          administrativeNoticeAccess ?? this.administrativeNoticeAccess,
      broadcastAccess: broadcastAccess ?? this.broadcastAccess,
      fundSecondmentAccess: fundSecondmentAccess ?? this.fundSecondmentAccess,
      cashFlowAccess: cashFlowAccess ?? this.cashFlowAccess,
      monthlyBillAccess: monthlyBillAccess ?? this.monthlyBillAccess,
      taskLookupAccess: taskLookupAccess ?? this.taskLookupAccess,
      dailyReportLookupAccess:
          dailyReportLookupAccess ?? this.dailyReportLookupAccess,
      groupReplyLookupAccess:
          groupReplyLookupAccess ?? this.groupReplyLookupAccess,
      proposalSlaLookupAccess:
          proposalSlaLookupAccess ?? this.proposalSlaLookupAccess,
      contractViewAccess: contractViewAccess ?? this.contractViewAccess,
      contractConfigAccess: contractConfigAccess ?? this.contractConfigAccess,
      contractKbSyncAccess: contractKbSyncAccess ?? this.contractKbSyncAccess,
      proposalIntakeAccess: proposalIntakeAccess ?? this.proposalIntakeAccess,
      proposalIntakeViewAll:
          proposalIntakeViewAll ?? this.proposalIntakeViewAll,
      mineCompanyView: mineCompanyView ?? this.mineCompanyView,
      travelImportAccess: travelImportAccess ?? this.travelImportAccess,
      travelViewAll: travelViewAll ?? this.travelViewAll,
      workSituationViewAll: workSituationViewAll ?? this.workSituationViewAll,
      appUsageViewAll: appUsageViewAll ?? this.appUsageViewAll,
      kpiPerformanceAccess: kpiPerformanceAccess ?? this.kpiPerformanceAccess,
      kpiFollowupAccess: kpiFollowupAccess ?? this.kpiFollowupAccess,
      hrPerformanceHrAccess:
          hrPerformanceHrAccess ?? this.hrPerformanceHrAccess,
      hrPerformanceFinalAccess:
          hrPerformanceFinalAccess ?? this.hrPerformanceFinalAccess,
      hrPerformanceFollowupAccess:
          hrPerformanceFollowupAccess ?? this.hrPerformanceFollowupAccess,
      payrollReportAccess: payrollReportAccess ?? this.payrollReportAccess,
      paymentInvoiceAccess: paymentInvoiceAccess ?? this.paymentInvoiceAccess,
      tag4Scope: tag4Scope ?? this.tag4Scope,
      permissionConsoleAccess:
          permissionConsoleAccess ?? this.permissionConsoleAccess,
      dunesRequirementAccess:
          dunesRequirementAccess ?? this.dunesRequirementAccess,
    );
  }

  /// refresh 后用新 JWT 刷新角色等声明字段；保留本地 nova / 访问开关。
  AuthSession withRefreshedToken(String newToken) {
    if (newToken.isEmpty) return this;
    final fromJwt = AuthSession.fromJwt(
      phone: phone,
      userId: userId,
      token: newToken,
      apiBase: apiBase,
    );
    return copyWith(
      token: newToken,
      userId: fromJwt.userId > 0 ? fromJwt.userId : userId,
      roles: fromJwt.roles,
      displayName: fromJwt.displayName ?? displayName,
      departmentId: fromJwt.departmentId ?? departmentId,
      departmentName: fromJwt.departmentName.isNotEmpty
          ? fromJwt.departmentName
          : departmentName,
      jobTitle: fromJwt.jobTitle.isNotEmpty ? fromJwt.jobTitle : jobTitle,
      avatarUrl: fromJwt.avatarUrl.isNotEmpty ? fromJwt.avatarUrl : avatarUrl,
      avatarPreset: fromJwt.avatarPreset.isNotEmpty
          ? fromJwt.avatarPreset
          : avatarPreset,
      userType: fromJwt.userType,
    );
  }

  static AuthSession enrichFromUsersMe(
    AuthSession session,
    Map<String, dynamic> data,
  ) {
    return session.copyWith(
      displayName: (data['displayName'] ?? session.displayName)?.toString(),
      departmentId:
          (data['departmentId'] as num?)?.toInt() ?? session.departmentId,
      departmentName:
          (data['departmentName'] ??
                  data['department'] ??
                  session.departmentName)
              .toString(),
      jobTitle: (data['jobTitle'] ?? data['title'] ?? session.jobTitle)
          .toString(),
      avatarUrl:
          (data['avatarUrl'] ?? data['avatarFullUrl'] ?? session.avatarUrl)
              .toString(),
      avatarPreset: (data['avatarPreset'] ?? session.avatarPreset).toString(),
      userType:
          (data['userType'] ?? session.userType)?.toString() ??
          session.userType,
      lighthouseAccess: data['lighthouseAccess'] == true,
      lighthouseAudienceAccess: _audienceFlag(
        data,
        session.lighthouseAudienceAccess,
      ),
      netTaAccess: data['netTaAccess'] == true,
      hideSensitiveFinance: data['hideSensitiveFinance'] == true,
      qianjiAccess: data['qianjiAccess'] == true,
      turtleDrawingAccess: data['turtleDrawingAccess'] == true,
      turtleCodexAccess: data['turtleCodexAccess'] == true,
      turtleAntigravityAccess: data['turtleAntigravityAccess'] == true,
      turtleProModeAccess: data['turtleProModeAccess'] == true,
      computeMonitorAccess: data['computeMonitorAccess'] == true,
      novaVoiceCallAccess: data['novaVoiceCallAccess'] == true,
      novaVoiceCallLang: (data['novaVoiceCallLang'] ?? 'zh').toString(),
      novaVoiceCallVoice: (data['novaVoiceCallVoice'] ?? 'female').toString(),
      qianjiAdminAccess: data['qianjiAdminAccess'] == true,
      weeklyReportDualTreeAccess: data['weeklyReportDualTreeAccess'] == true,
      taskPermissions: data.containsKey('taskPermissions')
          ? _parseTaskPermissions(data['taskPermissions'])
          : session.taskPermissions,
      mcpPermissions: data.containsKey('mcpPermissions')
          ? _parseTaskPermissions(data['mcpPermissions'])
          : session.mcpPermissions,
      robotAccess: data['robotAccess'] == true,
      digitalEmployeeAccess: data['digitalEmployeeAccess'] == true,
      digitalEmployeeAccessKnown: data.containsKey('digitalEmployeeAccess'),
      hrbpAccess: data['hrbpAccess'] == true,
      administrativeNoticeAccess: data['administrativeNoticeAccess'] == true,
      broadcastAccess: data['broadcastAccess'] == true,
      fundSecondmentAccess: data['fundSecondmentAccess'] == true,
      cashFlowAccess: data['cashFlowAccess'] == true,
      monthlyBillAccess: data['monthlyBillAccess'] == true,
      taskLookupAccess: data['taskLookupAccess'] == true,
      dailyReportLookupAccess: data['dailyReportLookupAccess'] == true,
      groupReplyLookupAccess: data['groupReplyLookupAccess'] == true,
      proposalSlaLookupAccess: data['proposalSlaLookupAccess'] == true,
      contractViewAccess: data['contractViewAccess'] == true,
      contractConfigAccess: data['contractConfigAccess'] == true,
      contractKbSyncAccess: data['contractKbSyncAccess'] == true,
      proposalIntakeAccess: data['proposalIntakeAccess'] == true,
      proposalIntakeViewAll: data['proposalIntakeViewAll'] == true,
      mineCompanyView: data['mineCompanyView'] == true,
      travelImportAccess: data['travelImportAccess'] == true,
      travelViewAll: data['travelViewAll'] == true,
      workSituationViewAll: data['workSituationViewAll'] == true,
      appUsageViewAll: data['appUsageViewAll'] == true,
      kpiPerformanceAccess: data['kpiPerformanceAccess'] == true,
      kpiFollowupAccess: data['kpiFollowupAccess'] == true,
      hrPerformanceHrAccess: data['hrPerformanceHrAccess'] == true,
      hrPerformanceFinalAccess: data['hrPerformanceFinalAccess'] == true,
      hrPerformanceFollowupAccess: data['hrPerformanceFollowupAccess'] == true,
      payrollReportAccess: data['payrollReportAccess'] == true,
      paymentInvoiceAccess: data['paymentInvoiceAccess'] == true,
      tag4Scope: (data['tag4Scope'] ?? data['tag4_scope'] ?? '').toString(),
      permissionConsoleAccess: data['permissionConsoleAccess'] == true,
      dunesRequirementAccess: data['dunesRequirementAccess'] == true,
    );
  }

  factory AuthSession.fromJwt({
    required String phone,
    required int userId,
    required String token,
    required String apiBase,
  }) {
    final claims = _decodeJwtClaims(token);
    final roles = (claims['roles'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(growable: false);
    final claimUserId = (claims['userId'] as num?)?.toInt();
    final subUserId = int.tryParse('${claims['sub'] ?? ''}'.trim());
    return AuthSession(
      phone: phone,
      userId: claimUserId ?? subUserId ?? userId,
      token: token,
      apiBase: apiBase,
      roles: roles,
      displayName: claims['displayName'] as String?,
      departmentId: (claims['departmentId'] as num?)?.toInt(),
      departmentName: (claims['departmentName'] ?? claims['department'] ?? '')
          .toString(),
      jobTitle: (claims['jobTitle'] ?? claims['title'] ?? '').toString(),
      avatarUrl: (claims['avatarUrl'] ?? claims['avatarFullUrl'] ?? '')
          .toString(),
      avatarPreset: (claims['avatarPreset'] ?? '').toString(),
      userType: _resolveUserType(claims),
      lighthouseAccess: claims['lighthouseAccess'] == true,
      lighthouseAudienceAccess: _audienceFlag(claims, true),
      netTaAccess: claims['netTaAccess'] == true,
      hideSensitiveFinance: claims['hideSensitiveFinance'] == true,
      qianjiAccess: claims['qianjiAccess'] == true,
      turtleDrawingAccess: claims['turtleDrawingAccess'] == true,
      turtleCodexAccess: claims['turtleCodexAccess'] == true,
      turtleAntigravityAccess: claims['turtleAntigravityAccess'] == true,
      turtleProModeAccess: claims['turtleProModeAccess'] == true,
      computeMonitorAccess: claims['computeMonitorAccess'] == true,
      novaVoiceCallAccess: claims['novaVoiceCallAccess'] == true,
      novaVoiceCallLang: (claims['novaVoiceCallLang'] ?? 'zh').toString(),
      novaVoiceCallVoice: (claims['novaVoiceCallVoice'] ?? 'female').toString(),
      qianjiAdminAccess: claims['qianjiAdminAccess'] == true,
      weeklyReportDualTreeAccess: claims['weeklyReportDualTreeAccess'] == true,
      robotAccess: claims['robotAccess'] == true,
      digitalEmployeeAccess: claims['digitalEmployeeAccess'] == true,
      digitalEmployeeAccessKnown: claims.containsKey('digitalEmployeeAccess'),
      hrbpAccess: claims['hrbpAccess'] == true,
      administrativeNoticeAccess: claims['administrativeNoticeAccess'] == true,
      broadcastAccess: claims['broadcastAccess'] == true,
      fundSecondmentAccess: claims['fundSecondmentAccess'] == true,
      cashFlowAccess: claims['cashFlowAccess'] == true,
      monthlyBillAccess: claims['monthlyBillAccess'] == true,
      taskLookupAccess: claims['taskLookupAccess'] == true,
      dailyReportLookupAccess: claims['dailyReportLookupAccess'] == true,
      groupReplyLookupAccess: claims['groupReplyLookupAccess'] == true,
      proposalSlaLookupAccess: claims['proposalSlaLookupAccess'] == true,
      contractViewAccess: claims['contractViewAccess'] == true,
      contractConfigAccess: claims['contractConfigAccess'] == true,
      contractKbSyncAccess: claims['contractKbSyncAccess'] == true,
      proposalIntakeAccess: claims['proposalIntakeAccess'] == true,
      proposalIntakeViewAll: claims['proposalIntakeViewAll'] == true,
      mineCompanyView: claims['mineCompanyView'] == true,
      travelImportAccess: claims['travelImportAccess'] == true,
      travelViewAll: claims['travelViewAll'] == true,
      workSituationViewAll: claims['workSituationViewAll'] == true,
      appUsageViewAll: claims['appUsageViewAll'] == true,
      kpiPerformanceAccess: claims['kpiPerformanceAccess'] == true,
      kpiFollowupAccess: claims['kpiFollowupAccess'] == true,
      hrPerformanceHrAccess: claims['hrPerformanceHrAccess'] == true,
      hrPerformanceFinalAccess: claims['hrPerformanceFinalAccess'] == true,
      hrPerformanceFollowupAccess:
          claims['hrPerformanceFollowupAccess'] == true,
      payrollReportAccess: claims['payrollReportAccess'] == true,
      paymentInvoiceAccess: claims['paymentInvoiceAccess'] == true,
      tag4Scope: (claims['tag4Scope'] ?? claims['tag4_scope'] ?? '').toString(),
      permissionConsoleAccess: claims['permissionConsoleAccess'] == true,
      dunesRequirementAccess: claims['dunesRequirementAccess'] == true,
    );
  }

  static String _resolveUserType(Map<String, dynamic> claims) {
    final raw = (claims['userType'] as String?)?.trim();
    if (raw != null && raw.isNotEmpty) return raw.toUpperCase();
    if (claims['external'] == true) return 'EXTERNAL';
    return 'ORG';
  }

  static Map<String, dynamic> _decodeJwtClaims(String token) {
    final parts = token.split('.');
    if (parts.length < 2) return const {};
    final normalized = base64Url.normalize(parts[1]);
    final decoded = utf8.decode(base64Url.decode(normalized));
    final claims = jsonDecode(decoded);
    return claims is Map<String, dynamic> ? claims : const {};
  }

  Map<String, dynamic> toJson() {
    return {
      'phone': phone,
      'userId': userId,
      'token': token,
      'apiBase': apiBase,
      'roles': roles,
      'displayName': displayName,
      'departmentId': departmentId,
      'departmentName': departmentName,
      'jobTitle': jobTitle,
      'avatarUrl': avatarUrl,
      'avatarPreset': avatarPreset,
      'userType': userType,
      if (novaLocalStorage != null && novaLocalStorage!.isNotEmpty)
        'novaLocalStorage': novaLocalStorage,
      'lighthouseAccess': lighthouseAccess,
      'lighthouseAudienceAccess': lighthouseAudienceAccess,
      'netTaAccess': netTaAccess,
      'hideSensitiveFinance': hideSensitiveFinance,
      'qianjiAccess': qianjiAccess,
      'turtleDrawingAccess': turtleDrawingAccess,
      'turtleCodexAccess': turtleCodexAccess,
      'turtleAntigravityAccess': turtleAntigravityAccess,
      'turtleProModeAccess': turtleProModeAccess,
      'computeMonitorAccess': computeMonitorAccess,
      'novaVoiceCallAccess': novaVoiceCallAccess,
      'novaVoiceCallLang': novaVoiceCallLang,
      'novaVoiceCallVoice': novaVoiceCallVoice,
      'qianjiAdminAccess': qianjiAdminAccess,
      'weeklyReportDualTreeAccess': weeklyReportDualTreeAccess,
      'taskPermissions': taskPermissions,
      'mcpPermissions': mcpPermissions,
      'robotAccess': robotAccess,
      'digitalEmployeeAccess': digitalEmployeeAccess,
      'digitalEmployeeAccessKnown': digitalEmployeeAccessKnown,
      'hrbpAccess': hrbpAccess,
      'administrativeNoticeAccess': administrativeNoticeAccess,
      'broadcastAccess': broadcastAccess,
      'fundSecondmentAccess': fundSecondmentAccess,
      'cashFlowAccess': cashFlowAccess,
      'monthlyBillAccess': monthlyBillAccess,
      'taskLookupAccess': taskLookupAccess,
      'dailyReportLookupAccess': dailyReportLookupAccess,
      'groupReplyLookupAccess': groupReplyLookupAccess,
      'proposalSlaLookupAccess': proposalSlaLookupAccess,
      'contractViewAccess': contractViewAccess,
      'contractConfigAccess': contractConfigAccess,
      'contractKbSyncAccess': contractKbSyncAccess,
      'proposalIntakeAccess': proposalIntakeAccess,
      'proposalIntakeViewAll': proposalIntakeViewAll,
      'mineCompanyView': mineCompanyView,
      'travelImportAccess': travelImportAccess,
      'travelViewAll': travelViewAll,
      'workSituationViewAll': workSituationViewAll,
      'appUsageViewAll': appUsageViewAll,
      'kpiPerformanceAccess': kpiPerformanceAccess,
      'kpiFollowupAccess': kpiFollowupAccess,
      'hrPerformanceHrAccess': hrPerformanceHrAccess,
      'hrPerformanceFinalAccess': hrPerformanceFinalAccess,
      'hrPerformanceFollowupAccess': hrPerformanceFollowupAccess,
      'payrollReportAccess': payrollReportAccess,
      'paymentInvoiceAccess': paymentInvoiceAccess,
      'tag4Scope': tag4Scope,
      'permissionConsoleAccess': permissionConsoleAccess,
      'dunesRequirementAccess': dunesRequirementAccess,
    };
  }

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final roles = (json['roles'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(growable: false);
    return AuthSession(
      phone: json['phone'] as String? ?? '',
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      token: json['token'] as String? ?? '',
      apiBase: json['apiBase'] as String? ?? '',
      roles: roles,
      displayName: json['displayName'] as String?,
      departmentId: (json['departmentId'] as num?)?.toInt(),
      departmentName: (json['departmentName'] ?? json['department'] ?? '')
          .toString(),
      jobTitle: (json['jobTitle'] ?? json['title'] ?? '').toString(),
      avatarUrl: (json['avatarUrl'] ?? json['avatarFullUrl'] ?? '').toString(),
      avatarPreset: (json['avatarPreset'] ?? '').toString(),
      userType: (json['userType'] as String?)?.toUpperCase() ?? 'ORG',
      novaLocalStorage: _parseNovaStorage(json['novaLocalStorage']),
      lighthouseAccess: json['lighthouseAccess'] == true,
      lighthouseAudienceAccess: _audienceFlag(json, true),
      netTaAccess: json['netTaAccess'] == true,
      hideSensitiveFinance: json['hideSensitiveFinance'] == true,
      qianjiAccess: json['qianjiAccess'] == true,
      turtleDrawingAccess: json['turtleDrawingAccess'] == true,
      turtleCodexAccess: json['turtleCodexAccess'] == true,
      turtleAntigravityAccess: json['turtleAntigravityAccess'] == true,
      turtleProModeAccess: json['turtleProModeAccess'] == true,
      computeMonitorAccess: json['computeMonitorAccess'] == true,
      novaVoiceCallAccess: json['novaVoiceCallAccess'] == true,
      novaVoiceCallLang: (json['novaVoiceCallLang'] ?? 'zh').toString(),
      novaVoiceCallVoice: (json['novaVoiceCallVoice'] ?? 'female').toString(),
      qianjiAdminAccess: json['qianjiAdminAccess'] == true,
      weeklyReportDualTreeAccess: json['weeklyReportDualTreeAccess'] == true,
      taskPermissions: _parseTaskPermissions(json['taskPermissions']),
      mcpPermissions: _parseTaskPermissions(json['mcpPermissions']),
      robotAccess: json['robotAccess'] == true,
      digitalEmployeeAccess: json['digitalEmployeeAccess'] == true,
      digitalEmployeeAccessKnown:
          json['digitalEmployeeAccessKnown'] == true ||
          json.containsKey('digitalEmployeeAccess'),
      hrbpAccess: json['hrbpAccess'] == true,
      administrativeNoticeAccess: json['administrativeNoticeAccess'] == true,
      broadcastAccess: json['broadcastAccess'] == true,
      fundSecondmentAccess: json['fundSecondmentAccess'] == true,
      cashFlowAccess: json['cashFlowAccess'] == true,
      monthlyBillAccess: json['monthlyBillAccess'] == true,
      taskLookupAccess: json['taskLookupAccess'] == true,
      dailyReportLookupAccess: json['dailyReportLookupAccess'] == true,
      groupReplyLookupAccess: json['groupReplyLookupAccess'] == true,
      proposalSlaLookupAccess: json['proposalSlaLookupAccess'] == true,
      contractViewAccess: json['contractViewAccess'] == true,
      contractConfigAccess: json['contractConfigAccess'] == true,
      contractKbSyncAccess: json['contractKbSyncAccess'] == true,
      proposalIntakeAccess: json['proposalIntakeAccess'] == true,
      proposalIntakeViewAll: json['proposalIntakeViewAll'] == true,
      mineCompanyView: json['mineCompanyView'] == true,
      travelImportAccess: json['travelImportAccess'] == true,
      travelViewAll: json['travelViewAll'] == true,
      workSituationViewAll: json['workSituationViewAll'] == true,
      appUsageViewAll: json['appUsageViewAll'] == true,
      kpiPerformanceAccess: json['kpiPerformanceAccess'] == true,
      kpiFollowupAccess: json['kpiFollowupAccess'] == true,
      hrPerformanceHrAccess: json['hrPerformanceHrAccess'] == true,
      hrPerformanceFinalAccess: json['hrPerformanceFinalAccess'] == true,
      hrPerformanceFollowupAccess: json['hrPerformanceFollowupAccess'] == true,
      payrollReportAccess: json['payrollReportAccess'] == true,
      paymentInvoiceAccess: json['paymentInvoiceAccess'] == true,
      tag4Scope: (json['tag4Scope'] ?? json['tag4_scope'] ?? '').toString(),
      permissionConsoleAccess: json['permissionConsoleAccess'] == true,
      dunesRequirementAccess: json['dunesRequirementAccess'] == true,
    );
  }

  static Map<String, String>? _parseNovaStorage(Object? raw) {
    if (raw is! Map) return null;
    final out = <String, String>{};
    raw.forEach((key, value) {
      if (key is String && value != null) out[key] = value.toString();
    });
    return out.isEmpty ? null : out;
  }

  static bool _audienceFlag(Map<String, dynamic> data, bool fallback) {
    if (!data.containsKey('lighthouseAudienceAccess')) return fallback;
    return data['lighthouseAudienceAccess'] == true;
  }

  static Map<String, bool> _parseTaskPermissions(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, bool>{};
    raw.forEach((key, value) {
      if (key is String && value is bool) out[key] = value;
    });
    return out;
  }
}
