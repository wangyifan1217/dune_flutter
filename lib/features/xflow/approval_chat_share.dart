import 'xflow_models.dart';

/// 会话内「审批」卡片 payload：`payload.approvalCard`。
class ApprovalChatShare {
  const ApprovalChatShare({
    required this.businessType,
    required this.businessId,
    required this.title,
    this.status = '',
    this.templateKey = '',
    this.code = '',
    this.submitterName = '',
    this.actionLabel = '',
    this.todoId = 0,
    this.kind = '',
    this.chatConversationId = 0,
    this.chatMessageId = 0,
    this.changeId = 0,
    this.tag = '',
  });

  final String businessType;
  final int businessId;
  final String title;
  final String status;
  final String templateKey;
  final String code;
  final String submitterName;
  final String actionLabel;
  final int todoId;
  final String kind;
  final int chatConversationId;
  final int chatMessageId;

  /// 提案变更待办：点名片打开这次变更，而不是只打开生效提案。
  final int changeId;
  final String tag;

  ApprovalChatShare withChatAnchor({
    required int conversationId,
    required int messageId,
  }) {
    return ApprovalChatShare(
      businessType: businessType,
      businessId: businessId,
      title: title,
      status: status,
      templateKey: templateKey,
      code: code,
      submitterName: submitterName,
      actionLabel: actionLabel,
      todoId: todoId,
      kind: kind,
      chatConversationId: conversationId,
      chatMessageId: messageId,
      changeId: changeId,
      tag: tag,
    );
  }

  bool get isProposalIntake =>
      businessType.toUpperCase() == 'PROPOSAL_INTAKE';

  bool get isFundingProposal =>
      businessType.toUpperCase() == 'FUNDING_PROPOSAL';

  bool get isTaskTodo => kind.toUpperCase() == 'TASK' || todoId > 0;

  /// 协作提案 / 审批待办：正文说明要对方做什么，名片只承担入口。
  static String? assistantInstruction({
    required ApprovalChatShare share,
    required String bodyText,
    Map<String, dynamic>? payload,
  }) {
    if (share.isTaskTodo) {
      final fromPayload = '${payload?['instruction'] ?? ''}'.trim();
      final text = fromPayload.isNotEmpty ? fromPayload : bodyText.trim();
      if (text.isEmpty) return '你有一条审批待办';
      return text;
    }
    return proposalIntakeInstruction(
      share: share,
      bodyText: bodyText,
      payload: payload,
    );
  }

  /// 协作提案名片旁的待办说明：优先用 payload.instruction，否则用消息正文。
  static String? proposalIntakeInstruction({
    required ApprovalChatShare share,
    required String bodyText,
    Map<String, dynamic>? payload,
  }) {
    if (!share.isProposalIntake) return null;
    final fromPayload = '${payload?['instruction'] ?? ''}'.trim();
    final text = fromPayload.isNotEmpty ? fromPayload : bodyText.trim();
    if (text.isEmpty) return null;
    final title = share.title.trim();
    if (title.isNotEmpty && (text == title || text == '[审批] $title')) {
      return null;
    }
    return text;
  }

  /// 审批待办名片副标题：动作名（付款 / 盖章）+ 子状态。
  String get taskCardLine {
    final parts = <String>[
      if (actionLabel.trim().isNotEmpty) actionLabel.trim(),
      if (status.trim().isNotEmpty) status.trim(),
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    return '审批待办';
  }

  /// 名片上已有可读提案名时直接用；只有「协作提案」这类类型名时要再去拉标题。
  bool get proposalTitleNeedsLookup =>
      isProposalIntake && approvalCardTitleIsWeak(title);

  /// 业务提案名片品牌标签：优先按 kind/templateKey/tag 区分采购提案或销售提案。
  String get proposalBrandLabel {
    if (!isProposalIntake) return '业务提案';
    final normalizedKind = kind.trim().toLowerCase();
    final normalizedKey = templateKey.trim().toLowerCase();
    if (normalizedKind == 'purchase' ||
        normalizedKind == 'procurement' ||
        normalizedKind == 'purchase-proposal' ||
        normalizedKind == 'procurement-proposal' ||
        normalizedKind == '采购' ||
        normalizedKind == '采购提案' ||
        normalizedKey == 'purchase-proposal' ||
        normalizedKey == 'procurement-proposal' ||
        tag.contains('采购')) {
      return '采购提案';
    }
    if (normalizedKind == 'sales' ||
        normalizedKind == 'sales-proposal' ||
        normalizedKind == '销售' ||
        normalizedKind == '销售提案' ||
        normalizedKey == 'sales-proposal' ||
        tag.contains('销售')) {
      return '销售提案';
    }
    return '业务提案';
  }

  /// 业务提案名片副标题：谁提交的 + 需要填写/复核/最终确认。
  String get proposalCardLine {
    if (changeId > 0) {
      final action = actionLabel.trim();
      return action.isEmpty ? '提案变更' : '提案变更 · $action';
    }
    final parts = <String>[
      if (submitterName.trim().isNotEmpty) '${submitterName.trim()} 提交',
      if (actionLabel.trim().isNotEmpty) actionLabel.trim(),
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    final label = proposalBrandLabel;
    return switch (status.trim().toLowerCase()) {
      'reviewing' => '$label · 复核中',
      'pending_president' => '$label · 待最终确认',
      'filling' || 'draft' => '$label · 填写中',
      'done' => '$label · 已完成',
      _ => label,
    };
  }

  /// 资金提案名片副标题。
  String get fundingCardLine {
    final parts = <String>[
      if (submitterName.trim().isNotEmpty) '${submitterName.trim()} 提交',
      if (code.trim().isNotEmpty) code.trim(),
    ];
    final state = switch (status.trim().toLowerCase()) {
      'approved' => '已通过',
      'reviewing' => '审批中',
      'rejected' => '已驳回',
      'draft' => '草稿',
      _ => '',
    };
    if (state.isNotEmpty) parts.add(state);
    return parts.isEmpty ? '资金提案' : parts.join(' · ');
  }

  String get bodyText {
    final t = title.trim().isEmpty ? '审批单' : title.trim();
    return '[审批] $t';
  }

  Map<String, dynamic> toMessagePayload() {
    return <String, dynamic>{
      'approvalCard': <String, dynamic>{
        'businessType': businessType,
        'businessId': businessId,
        'title': title,
        'status': status,
        'templateKey': templateKey,
        'code': code,
        if (submitterName.trim().isNotEmpty) 'submitterName': submitterName.trim(),
        if (actionLabel.trim().isNotEmpty) 'actionLabel': actionLabel.trim(),
        if (todoId > 0) 'todoId': todoId,
        if (kind.trim().isNotEmpty) 'kind': kind.trim(),
        if (changeId > 0) 'changeId': changeId,
        if (tag.trim().isNotEmpty) 'tag': tag.trim(),
      },
    };
  }

  XflowProposalItem toListItem() {
    return XflowProposalItem(
      id: businessId,
      businessType: businessType,
      code: code.isNotEmpty
          ? code
          : (businessId > 0 ? '#$businessId' : ''),
      title: title.isEmpty ? '审批单' : title,
      status: status,
      createdByName: submitterName,
      createdAt: null,
      templateKey: templateKey.isEmpty ? null : templateKey,
      todoHint: todoId > 0
          ? XflowTodoHint(
              id: todoId,
              businessType: businessType,
              businessId: businessId,
              status: 'OPEN',
              kind: kind.trim().isEmpty ? 'TASK' : kind.trim(),
            )
          : null,
    );
  }

  factory ApprovalChatShare.fromFundingProposal({
    required int id,
    required String title,
    required String status,
    String code = '',
    String submitterName = '',
  }) {
    final t = title.trim();
    return ApprovalChatShare(
      businessType: 'FUNDING_PROPOSAL',
      businessId: id,
      title: t.isEmpty ? '资金提案' : t,
      status: status,
      templateKey: 'funding-proposal',
      code: code,
      submitterName: submitterName.trim(),
    );
  }

  factory ApprovalChatShare.fromProposalIntake({
    required int id,
    required String title,
    required String status,
    String code = '',
    String submitterName = '',
    String kind = '',
  }) {
    final t = title.trim();
    final k = kind.trim().toLowerCase();
    final isPurchase =
        k == 'purchase' ||
        k == 'procurement' ||
        k == 'purchase-proposal' ||
        k == 'procurement-proposal' ||
        k == '采购' ||
        k == '采购提案';
    final fallbackTitle = isPurchase ? '未命名采购业务提案' : '未命名销售业务提案';
    final resolvedTemplateKey = isPurchase
        ? 'purchase-proposal'
        : (k == 'sales' || k == 'sales-proposal' || k == '销售' || k == '销售提案')
        ? 'sales-proposal'
        : 'proposal-intake';
    return ApprovalChatShare(
      businessType: 'PROPOSAL_INTAKE',
      businessId: id,
      title: t.isEmpty ? fallbackTitle : t,
      status: status,
      templateKey: resolvedTemplateKey,
      code: code,
      submitterName: submitterName.trim(),
      kind: kind.trim(),
    );
  }

  factory ApprovalChatShare.fromListItem(XflowProposalItem item) {
    final businessType = item.businessType.trim().isEmpty
        ? 'PROPOSAL'
        : item.businessType.trim();
    final rawTitle = item.title.trim();
    return ApprovalChatShare(
      businessType: businessType,
      businessId: item.id,
      title: _normalizeApprovalTitle(
        rawTitle.isEmpty ? _fallbackApprovalTitle(businessType) : rawTitle,
      ),
      status: item.status,
      templateKey: item.templateKey ??
          (businessType.toUpperCase() == 'PROPOSAL_INTAKE'
              ? 'proposal-intake'
              : ''),
      code: item.code,
      submitterName: item.createdByName.trim(),
    );
  }

  static ApprovalChatShare? fromPayload(Map<String, dynamic>? payload) {
    if (payload == null) return null;
    final raw = payload['approvalCard'];
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final businessId = (map['businessId'] as num?)?.toInt() ??
        int.tryParse((map['businessId'] ?? map['id'] ?? '').toString()) ??
        0;
    if (businessId <= 0) return null;
    final businessType = (map['businessType'] ?? 'PROPOSAL').toString().trim();
    if (businessType.isEmpty) return null;
    final title = (map['title'] ?? '').toString().trim();
    final todoId = (map['todoId'] as num?)?.toInt() ??
        int.tryParse((map['todoId'] ?? '').toString()) ??
        0;
    return ApprovalChatShare(
      businessType: businessType,
      businessId: businessId,
      title: _normalizeApprovalTitle(
        title.isEmpty ? '审批单 #$businessId' : title,
      ),
      status: (map['status'] ?? '').toString(),
      templateKey: (map['templateKey'] ?? '').toString(),
      code: (map['code'] ?? '').toString(),
      submitterName: (map['submitterName'] ?? map['createdByName'] ?? '')
          .toString()
          .trim(),
      actionLabel: (map['actionLabel'] ?? '').toString().trim(),
      todoId: todoId,
      kind: (map['kind'] ?? '').toString().trim(),
      changeId: (map['changeId'] as num?)?.toInt() ??
          int.tryParse('${map['changeId'] ?? ''}') ??
          0,
      tag: (map['tag'] ?? '').toString().trim(),
    );
  }
}

String _fallbackApprovalTitle(String businessType) {
  return switch (businessType.toUpperCase()) {
    'PROPOSAL_INTAKE' => '未命名销售业务提案',
    'PROPOSAL' => '销售提案',
    _ => '审批单',
  };
}

/// 兼容历史消息中后端重复加上的同一发起人前缀：
/// `陆青 - 陆青 - 广西卡品提案` → `陆青 - 广西卡品提案`。
String _normalizeApprovalTitle(String value) {
  final parts = value
      .split(' - ')
      .map((part) => part.trim())
      .toList(growable: false);
  if (parts.length >= 3 && parts[0].isNotEmpty && parts[0] == parts[1]) {
    return parts.skip(1).join(' - ');
  }
  return value.trim();
}

bool approvalCardTitleIsWeak(String title) {
  final t = title.trim();
  if (t.isEmpty) return true;
  const kinds = {
    '协作提案',
    '业务提案',
    '采购提案',
    '销售提案',
    '未命名提案',
    '未命名销售业务提案',
    '未命名采购业务提案',
    '审批单',
    '审批单据',
  };
  if (kinds.contains(t)) return true;
  if (RegExp(r'^审批单\s*#?\d+$').hasMatch(t)) return true;
  if (RegExp(r'^(NY|YYS)-[A-Z0-9]+-\d{8}$', caseSensitive: false).hasMatch(t)) {
    return true;
  }
  if (RegExp(r'^(UNNUMBERED-[A-Z0-9]+|P-\d+|#?\d+)$', caseSensitive: false)
      .hasMatch(t)) {
    return true;
  }
  final parts = t.split(' - ');
  if (parts.length >= 2 && kinds.contains(parts.last.trim())) return true;
  return false;
}

String proposalIntakeCardTitle({
  required String storedTitle,
  String? fetchedTitle,
  String fallbackLabel = '业务提案',
}) {
  final fetched = (fetchedTitle ?? '').trim();
  if (fetched.isNotEmpty && !approvalCardTitleIsWeak(fetched)) return fetched;
  final stored = storedTitle.trim();
  if (!approvalCardTitleIsWeak(stored)) return stored;
  if (fetched.isNotEmpty) return fetched;
  return stored.isEmpty ? fallbackLabel : stored;
}
