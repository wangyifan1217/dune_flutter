import 'dart:convert';

import 'proposal_finance_formula.dart';
import 'proposal_intake_models.dart';

/// 列表 / 详情行上带的进行中变更摘要。
class ProposalIntakeChangeSummary {
  const ProposalIntakeChangeSummary({
    required this.id,
    required this.status,
    this.reason = '',
    this.applicantId = 0,
    this.affectedSections = const [],
    this.myAction = '',
    this.myActionLabel = '',
    this.version = 1,
  });

  final int id;
  final String status;
  final String reason;
  final int applicantId;
  final List<String> affectedSections;
  final String myAction;
  final String myActionLabel;
  final int version;

  static ProposalIntakeChangeSummary? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = _int(map['id']);
    if (id <= 0) return null;
    return ProposalIntakeChangeSummary(
      id: id,
      status: _text(map['status']),
      reason: _text(map['reason']),
      applicantId: _int(map['applicantId']),
      affectedSections: _strings(map['affectedSections']),
      myAction: _text(map['myAction']),
      myActionLabel: _text(map['myActionLabel']),
      version: _int(map['version'], fallback: 1),
    );
  }
}

class ProposalIntakeChangeValueDiff {
  const ProposalIntakeChangeValueDiff({
    required this.path,
    this.oldValue,
    this.newValue,
    this.oldExists = true,
    this.newExists = true,
  });

  final List<String> path;
  final Object? oldValue;
  final Object? newValue;
  final bool oldExists;
  final bool newExists;

  factory ProposalIntakeChangeValueDiff.fromJson(Map<String, dynamic> json) =>
      ProposalIntakeChangeValueDiff(
        path: _strings(json['path']),
        oldValue: json['oldValue'],
        newValue: json['newValue'],
        oldExists: json['oldExists'] != false,
        newExists: json['newExists'] != false,
      );
}

class ProposalIntakeChangeDiffItem {
  const ProposalIntakeChangeDiffItem({
    required this.key,
    this.sections = const [],
    this.changes = const [],
  });

  final String key;
  final List<String> sections;
  final List<ProposalIntakeChangeValueDiff> changes;

  factory ProposalIntakeChangeDiffItem.fromJson(Map<String, dynamic> json) =>
      ProposalIntakeChangeDiffItem(
        key: _text(json['key']),
        sections: _strings(json['sections']),
        changes: _maps(json['changes'])
            .map(ProposalIntakeChangeValueDiff.fromJson)
            .toList(),
      );
}

class ProposalIntakeChangeSection {
  const ProposalIntakeChangeSection({
    required this.section,
    this.label = '',
    this.status = '',
    this.reviewerId = 0,
    this.reviewerName = '',
    this.reviewerRole = '',
    this.actorId = 0,
    this.comment = '',
    this.at = '',
  });

  final String section;
  final String label;
  final String status;
  final int reviewerId;
  final String reviewerName;
  final String reviewerRole;
  final int actorId;
  final String comment;
  final String at;

  bool get approved => status == 'approved';
  bool get rejected => status == 'rejected';
  bool get pending => status == 'pending';

  factory ProposalIntakeChangeSection.fromJson(Map<String, dynamic> json) =>
      ProposalIntakeChangeSection(
        section: _text(json['section']),
        label: _text(json['label']),
        status: _text(json['status']),
        reviewerId: _int(json['reviewerId']),
        reviewerName: _text(json['reviewerName']),
        reviewerRole: _text(json['reviewerRole']),
        actorId: _int(json['actorId']),
        comment: _text(json['comment']),
        at: _text(json['at']),
      );
}

class ProposalIntakeChangeEvent {
  const ProposalIntakeChangeEvent({
    required this.event,
    this.actorId = 0,
    this.actorName = '',
    this.section = '',
    this.comment = '',
    this.detail = const {},
    this.createdAt = '',
  });

  final String event;
  final int actorId;
  final String actorName;
  final String section;
  final String comment;
  final Map<String, dynamic> detail;
  final String createdAt;

  factory ProposalIntakeChangeEvent.fromJson(Map<String, dynamic> json) =>
      ProposalIntakeChangeEvent(
        event: _text(json['event']),
        actorId: _int(json['actorId']),
        actorName: _text(json['actorName']),
        section: _text(json['section']),
        comment: _text(json['comment']),
        detail: _map(json['detail']),
        createdAt: _text(json['createdAt']),
      );
}

class ProposalIntakeChange {
  const ProposalIntakeChange({
    required this.id,
    required this.proposalId,
    required this.applicantId,
    required this.status,
    required this.version,
    this.reason = '',
    this.applicantName = '',
    this.proposalCode = '',
    this.proposalTitle = '',
    this.baseVersion = 0,
    this.baseForm = const {},
    this.proposedForm = const {},
    this.review = const {},
    this.affectedSections = const [],
    this.diff = const [],
    this.financeItemKeys = const [],
    this.sections = const [],
    this.events = const [],
    this.myAction = '',
    this.myActionLabel = '',
    this.canEdit = false,
    this.canEditSubtitle = false,
    this.canCancel = false,
    this.createdAt = '',
    this.submittedAt = '',
    this.decidedAt = '',
    this.notified = const [],
  });

  final int id;
  final int proposalId;
  final int applicantId;
  final String status;
  final int version;
  final String reason;
  final String applicantName;
  final String proposalCode;
  final String proposalTitle;
  final int baseVersion;
  final Map<String, dynamic> baseForm;
  final Map<String, dynamic> proposedForm;
  final Map<String, dynamic> review;
  final List<String> affectedSections;
  final List<ProposalIntakeChangeDiffItem> diff;
  final List<String> financeItemKeys;
  final List<ProposalIntakeChangeSection> sections;
  final List<ProposalIntakeChangeEvent> events;
  final String myAction;
  final String myActionLabel;
  final bool canEdit;
  final bool canEditSubtitle;
  final bool canCancel;
  final String createdAt;
  final String submittedAt;
  final String decidedAt;
  final List<String> notified;

  bool get active => proposalIntakeChangeIsActive(status);

  bool financeItemApproved(String key) {
    final items = review['financeItems'];
    if (items is! Map) return false;
    final entry = items[key];
    return entry is Map && entry['status'] == 'approved';
  }

  List<String> get pendingFinanceItems =>
      financeItemKeys.where((key) => !financeItemApproved(key)).toList();

  /// 历轮驳回意见（含当前这一轮）。
  List<Map<String, dynamic>> get rejectRounds {
    final out = <Map<String, dynamic>>[];
    final history = review['history'];
    if (history is List) {
      for (final item in history) {
        if (item is Map) out.add(Map<String, dynamic>.from(item));
      }
    }
    if (_text(review['rejectSection']).isNotEmpty ||
        review['presidentRejected'] == true) {
      out.add(review);
    }
    return out;
  }

  factory ProposalIntakeChange.fromJson(Map<String, dynamic> json) {
    final notified = <String>[];
    for (final item in _maps(json['notified'])) {
      final name = _text(item['name']);
      final role = _text(item['role']);
      final label = [role, name].where((e) => e.isNotEmpty).join(' ');
      if (label.isNotEmpty) notified.add(label);
    }
    return ProposalIntakeChange(
      id: _int(json['id']),
      proposalId: _int(json['proposalId']),
      applicantId: _int(json['applicantId']),
      status: _text(json['status']),
      version: _int(json['version'], fallback: 1),
      reason: _text(json['reason']),
      applicantName: _text(json['applicantName']),
      proposalCode: _text(json['proposalCode']),
      proposalTitle: _text(json['proposalTitle']),
      baseVersion: _int(json['baseVersion']),
      baseForm: _map(json['baseForm']),
      proposedForm: _map(json['proposedForm']),
      review: _map(json['review']),
      affectedSections: _strings(json['affectedSections']),
      diff: _maps(json['diff']).map(ProposalIntakeChangeDiffItem.fromJson).toList(),
      financeItemKeys: _strings(json['financeItemKeys']),
      sections: _maps(json['sections'])
          .map(ProposalIntakeChangeSection.fromJson)
          .toList(),
      events: _maps(json['events']).map(ProposalIntakeChangeEvent.fromJson).toList(),
      myAction: _text(json['myAction']),
      myActionLabel: _text(json['myActionLabel']),
      canEdit: json['canEdit'] == true,
      canEditSubtitle: json['canEditSubtitle'] == true,
      canCancel: json['canCancel'] == true,
      createdAt: _text(json['createdAt']),
      submittedAt: _text(json['submittedAt']),
      decidedAt: _text(json['decidedAt']),
      notified: notified,
    );
  }
}

class ProposalIntakeChangeList {
  const ProposalIntakeChangeList({
    this.items = const [],
    this.canStart = false,
    this.startBlockedReason = '',
  });

  final List<ProposalIntakeChange> items;
  final bool canStart;
  final String startBlockedReason;

  ProposalIntakeChange? get active {
    for (final item in items) {
      if (item.active) return item;
    }
    return null;
  }

  factory ProposalIntakeChangeList.fromJson(Map<String, dynamic> json) =>
      ProposalIntakeChangeList(
        items: _maps(json['items']).map(ProposalIntakeChange.fromJson).toList(),
        canStart: json['canStart'] == true,
        startBlockedReason: _text(json['startBlockedReason']),
      );
}

bool proposalIntakeChangeIsActive(String status) => switch (status) {
  'draft' ||
  'reviewing' ||
  'returned' ||
  'awaiting_submit' ||
  'pending_president' => true,
  _ => false,
};

String proposalIntakeChangeStatusLabel(String status) => switch (status) {
  'draft' => '草稿',
  'reviewing' => '复核中',
  'returned' => '已驳回待修改',
  'awaiting_submit' => '待通知最终人',
  'pending_president' => '待最终确认',
  'approved' => '已生效',
  'cancelled' => '已撤销',
  _ => status,
};

String proposalIntakeChangeSectionLabel(String section) => switch (section) {
  'market' => '市场部',
  'technology' => '科技部',
  'finance' => '财务部',
  'financeItems' => '财务逐条',
  'purchaseContract' => '采购合同',
  'salesContract' => '销售合同',
  _ => section,
};

String proposalIntakeChangeEventLabel(ProposalIntakeChangeEvent event) {
  final section = event.section.isEmpty
      ? ''
      : proposalIntakeChangeSectionLabel(event.section);
  return switch (event.event) {
    'created' => '发起变更',
    'saved' => '保存草稿',
    'submitted' => '提交复核',
    'finance_items_approved' => '财务逐条复核通过',
    'section_approved' => '$section复核通过',
    'section_rejected' => '$section驳回',
    'notified_final' => '通知最终人',
    'president_approved' => '最终人确认通过，变更生效',
    'president_rejected' => '最终人驳回',
    'cancelled' => '撤销变更',
    _ => event.event,
  };
}

/// 当前用户在变更里能做的复核动作对应的板块。
String proposalIntakeChangeReviewSection(String action) => switch (action) {
  'change_review_market' => 'market',
  'change_review_tech' => 'technology',
  'change_review_finance' => 'financeItems',
  'change_review_finance_module' => 'finance',
  _ => '',
};

const _kProposalChangeExtraLabels = <String, String>{
  'proposalName': '提案名称',
  'proposalType': '提案类型',
  'proposalSubtitle': '提案副标题',
  'projectBackground': '项目背景',
  'salesScale': '销售规模',
  'supplies': '供给',
  'supplierPolicy': '供货商政策',
  'channelPolicy': '渠道政策',
  'channelMode': '渠道模式',
  'channelCycle': '渠道周期',
  'cooperationMode': '合作模式',
  'profitModes': '盈利模式',
  'riskPoints': '风险点',
  'grossProfit': '毛利',
  'grossMargin': '毛利率',
  'netProfit': '净利润',
  'expectedRevenue': '预计收入',
  'expectedCost': '预计成本',
  'purchaseName': '采购合同名称',
  'purchaseSignDate': '采购合同签署时间',
  'purchaseOurParty': '采购合同我方签约主体',
  'purchaseCounterparty': '采购合同对方签约主体',
  'purchaseValidPeriod': '采购合同有效期',
  'purchaseCoreTerms': '采购合同核心条款',
  'purchaseInvoiceType': '采购发票类型',
  'purchaseInvoiceFlow': '采购开票流程',
  'sector': '业务板块',
  'sectorRef': '业务板块',
  'product': '产品（标签一）',
  'productRef': '产品（标签一）',
  'projectName': '项目名称（标签一二级）',
  'projectRef': '项目名称（标签一二级）',
  'supplyTagL1': '标签二一级',
  'supplyTagL1Ref': '标签二一级',
  'channelTagL1': '标签三一级',
  'channelTagL1Ref': '标签三一级',
  'technologyCapabilities': '能力',
  'technologyRecords': '科技记录',
  'onlineProductFiles': '上线产品文件',
  'syncSource': '业务平台',
  'skuDetails': '产品明细',
  'childProducts': '子产品',
  'channelSkus': '渠道产品',
  'skuSettlements': '产品结算',
  'sharedSettlements': '共享结算',
  'productFinance': '产品财务',
  'productFormulas': '产品公式',
  'financeModules': '财务模块',
  'launchRows': '上线省份',
  'launchModules': '上线模块',
  'costItems': '项目成本',
  'costItemAmounts': '项目成本金额',
  'costItemCodes': '项目成本项',
  'operatingCost': '经营成本',
  'operatingCostItems': '经营成本项',
  'operatingCostItemAmounts': '经营成本金额',
  'taxCost': '税费成本',
  'taxCostItems': '税费成本项',
  'taxCostItemAmounts': '税费成本金额',
  'businessCost': '业务成本',
  'businessCostItems': '业务成本项',
  'projectCost': '项目成本合计',
  'revenueFormula': '收入公式',
  'revenueFormulaGroup': '收入公式类型',
  'costItemFormulas': '项目成本公式',
  'businessCostItemFormulas': '业务成本公式',
  'businessCostItemRatios': '业务成本比例',
  'taxCostItemFormulas': '税费成本公式',
  'financeFormulaTouched': '财务公式已确认',
  'promotionPlans': '推广费方案',
  'promotionTiers': '促销阶梯',
  'strategy': '策略',
  'segments': '阶段配置',
  'fromMonth': '起始月',
  'toMonth': '结束月',
  'turnoverCash': '周转资金',
  'rollback': '回滚',
  'benefitProduct': '权益产品',
  'executionPlan': '执行计划',
  'couponPacks': '券包配置',
  'packs': '券包',
  'isCouponPack': '是否券包',
  'meetingMinutes': '会议纪要',
  'products': '产品列表',
  'settlements': '结算明细',
  'terms': '结算条款',
  'billType': '账单类型',
  'billTypeRef': '账单类型',
  'counterparty': '对方主体',
  'ourParty': '我方主体',
  'settleMode': '结算方式',
  'settleModeRef': '结算方式',
  'settleRatio': '结算比例',
  'settleUnitPrice': '结算单价',
  'settlePrice': '结算价',
  'settleRule': '结算规则',
  'expectedRedemptionRate': '预计核销率',
  'priceMode': '定价模式',
  'promoter': '推广方',
  'settleTiers': '结算阶梯',
  'tierPlans': '阶梯方案',
  'scale': '规模',
  'scalePeriod': '规模周期',
  'formula': '计算公式',
  'formulaRef': '计算公式',
  'invoiceType': '发票类型',
  'taxRate': '税率',
  'effectiveTime': '生效时间',
  'expireTime': '失效时间',
  'channelRef': '渠道',
  'supplier': '供应商',
  'supplierRef': '供应商',
  'productName': '产品名称',
  'skuName': '规格名称',
  'faceValue': '面值',
  'items': '明细项',
  'name': '名称',
  'title': '标题',
  'amount': '金额',
  'price': '价格',
  'salePrice': '售价',
  'settlementPrice': '结算价',
  'count': '数量',
  'quantity': '数量',
  'unit': '单位',
  'desc': '说明',
  'description': '说明',
  'remark': '备注',
  'status': '状态',
  'channel': '渠道',
  'settlement': '结算',
  'cost': '成本',
  'revenue': '收入',
  'profit': '毛利',
  'rate': '比例',
  'ratio': '比例',
  'percent': '百分比',
  'percentage': '百分比',
  'discount': '折扣',
  'fee': '费用',
  'tax': '税费',
  'type': '类型',
  'mode': '模式',
  'method': '方式',
  'min': '下限',
  'max': '上限',
  'from': '起',
  'to': '止',
  'start': '开始',
  'end': '结束',
  'startDate': '开始日期',
  'endDate': '结束日期',
  'date': '日期',
  'month': '月份',
  'year': '年份',
  'period': '周期',
  'cycle': '周期',
  'threshold': '阈值',
  'value': '数值',
  'tier': '阶梯',
  'tiers': '阶梯',
  'plan': '方案',
  'plans': '方案',
  'province': '省份',
  'city': '城市',
  'region': '地区',
  'platform': '平台',
  'category': '分类',
  'brand': '品牌',
  'spec': '规格',
  'fileName': '文件名',
  'note': '备注',
  'notes': '备注',
  'reason': '原因',
  'source': '来源',
  'target': '目标',
  'outputForms': '能力输出/输入形式',
  'rdAmount': '研发费用金额',
  'purchaseNo': '采购合同编号',
  'purchaseMode': '采购合同状态',
  'purchaseFiles': '采购合同文件',
  'salesNo': '销售合同编号',
  'salesMode': '销售合同状态',
  'salesName': '销售合同名称',
  'salesSignDate': '销售合同签署时间',
  'salesOurParty': '销售合同我方签约主体',
  'salesCounterparty': '销售合同对方签约主体',
  'salesValidPeriod': '销售合同有效期',
  'salesCoreTerms': '销售合同核心条款',
  'salesInvoiceType': '销售发票类型',
  'salesInvoiceFlow': '销售开票流程',
  'salesFiles': '销售合同文件',
};

String proposalIntakeChangeFieldLabel(String key) {
  final extra = _kProposalChangeExtraLabels[key];
  if (extra != null) return extra;
  final tech = kProposalTechnologyReviewLabels[key];
  if (tech != null) return tech;
  for (final field in kProposalSalesFinanceFillFields) {
    if (field.$1 == key) return field.$2;
  }
  return key;
}

const _kRefLikeKeys = <String>{
  'id',
  'code',
  'key',
  'uid',
  'name',
  'label',
  'title',
  'text',
  'value',
};

const _kEnumValueLabels = <String, String>{
  'fixed': '固定比例',
  'monthSeq': '连续月序',
  'annual': '年阶梯',
  'tier': '阶梯比例',
  'excess': '超额累进',
  'whole': '全额累进',
  'month': '按月',
  'monthly': '按月',
  'year': '按年',
  'yearly': '按年',
  'quarter': '按季',
  'quarterly': '按季',
  'day': '按日',
  'daily': '按日',
  'ratio': '按比例',
  'unitPrice': '按单价',
  'unit_price': '按单价',
  'EXPRESSION': '自定义公式',
  'SETTLE_SCALE': '按结算规模',
  'SETTLE_REVENUE': '按结算收入',
  'SCALE_RATE': '规模 × 比例',
  'REVENUE_RATE': '收入 × 比例',
  'GROSS_RATE': '毛利 × 比例',
  'NET_OP_RATE': '净经营收益 × 比例',
  'PRETAX_RATE': '税前利润 × 比例',
  'STAMP_BASE': '印花税计税基数',
  'VAT': '增值税',
  'TIERED': '阶梯测算',
  'PROFIT': '利润',
  'MARGIN': '毛利率',
};

String? _resolveFormulaCodeText(
  String raw,
  ProposalFinanceFormulaCatalog? catalog,
) {
  final code = raw.trim();
  if (code.isEmpty) return null;
  final cat = catalog ?? ProposalFinanceFormulaCatalog.fallback;
  for (final group in cat.revenueGroups) {
    if (group.key == code && group.name.trim().isNotEmpty) {
      return group.name.trim();
    }
    for (final f in group.formulas) {
      if (f.code == code) {
        final name = f.name.trim();
        final expr = f.expression.trim();
        if (name.isNotEmpty && expr.isNotEmpty && name != expr) {
          return '$name（$expr）';
        }
        return name.isNotEmpty ? name : expr;
      }
    }
  }
  for (final category in cat.costCategories) {
    for (final item in category.items) {
      for (final f in item.formulas) {
        if (f.code == code) {
          final name = f.name.trim();
          final expr = f.expression.trim();
          if (name.isNotEmpty && expr.isNotEmpty && name != expr) {
            return '$name（$expr）';
          }
          return name.isNotEmpty ? name : expr;
        }
      }
    }
  }
  return _kEnumValueLabels[code];
}

String _formatPromotionSegmentText(ProposalPromotionSegment seg) {
  if (!seg.tiered) {
    return '${seg.monthsLabel}：固定比例 ${proposalFormatPromotionRate(seg.rate)}';
  }
  final tiers = seg.sorted
      .map(
        (t) =>
            '满${t.from == t.from.roundToDouble() ? t.from.round() : t.from}万起 ${proposalFormatPromotionRate(t.rate)}',
      )
      .join('，');
  final mode = seg.excess ? '超额累进' : '全额累进';
  return tiers.isEmpty
      ? '${seg.monthsLabel}：$mode（未配置档位）'
      : '${seg.monthsLabel}：$mode（$tiers）';
}

String? _formatStructuredDomainMap(Map value) {
  // 推广费方案（ProposalPromotionTierPlan）
  if (value.containsKey('segments') || value.containsKey('strategy')) {
    final plan = ProposalPromotionTierPlan.fromJson(value);
    final parts = <String>[];
    if (plan.promoter.isNotEmpty) parts.add('推广商：${plan.promoter}');
    if (plan.fixed) {
      parts.add('固定比例 ${proposalFormatPromotionRate(plan.fixedRate)}');
    } else if (plan.annual) {
      parts.add(
        plan.segments.isEmpty
            ? '年阶梯（未配置档位）'
            : '年阶梯：${_formatPromotionSegmentText(plan.segments.first)}',
      );
    } else {
      final segs = plan.segments.map(_formatPromotionSegmentText).join('；');
      parts.add(segs.isEmpty ? '连续月序（未配置阶段）' : '连续月序：$segs');
    }
    return parts.join(' · ');
  }
  // 推广费阶段（ProposalPromotionSegment）
  if (value.containsKey('fromMonth') &&
      (value.containsKey('tiers') || value.containsKey('rate'))) {
    return _formatPromotionSegmentText(ProposalPromotionSegment.fromJson(value));
  }
  // 单个阶梯档位（{from, rate}）
  if (value.containsKey('from') &&
      value.containsKey('rate') &&
      value.length <= 3) {
    final fromNum = value['from'] is num
        ? (value['from'] as num).toDouble()
        : double.tryParse('${value['from']}') ?? 0;
    final rateNum = value['rate'] is num
        ? (value['rate'] as num).toDouble()
        : double.tryParse('${value['rate']}') ?? 0;
    final fromLabel = fromNum == fromNum.roundToDouble()
        ? '${fromNum.round()}'
        : '$fromNum';
    return '满$fromLabel万起 ${proposalFormatPromotionRate(rateNum)}';
  }
  return null;
}

/// 差异里的取值转成可读中文文本，不以原始 JSON 或公式代码形式展示。
String proposalIntakeChangeValueText(
  Object? value, {
  bool exists = true,
  int depth = 0,
  ProposalFinanceFormulaCatalog? formulaCatalog,
}) {
  if (!exists || value == null) return '（空）';
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return '（空）';
    // 若后端字段本身存的是 JSON 字符串，解析后再按可读格式渲染
    if (depth < 2 &&
        ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
            (trimmed.startsWith('[') && trimmed.endsWith(']')))) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map || decoded is List) {
          return proposalIntakeChangeValueText(
            decoded,
            depth: depth + 1,
            formulaCatalog: formulaCatalog,
          );
        }
      } catch (_) {}
    }
    final resolved = _resolveFormulaCodeText(trimmed, formulaCatalog);
    if (resolved != null && resolved.isNotEmpty) return resolved;
    return trimmed;
  }
  if (value is num || value is bool) {
    if (value is bool) return value ? '是' : '否';
    return '$value';
  }
  if (value is Map) {
    if (value.isEmpty) return '（空）';
    final domainText = _formatStructuredDomainMap(value);
    if (domainText != null && domainText.isNotEmpty) return domainText;
    final keys = value.keys.map((k) => '$k').toList(growable: false);
    // 纯引用对象（如 {code, name} / {id, label}）直接显示名称
    if (keys.every(_kRefLikeKeys.contains)) {
      for (final key in const ['name', 'label', 'title', 'text', 'value']) {
        final text = _text(value[key]);
        if (text.isNotEmpty) {
          return _resolveFormulaCodeText(text, formulaCatalog) ?? text;
        }
      }
    }
    final pairs = <String>[];
    for (final entry in value.entries) {
      final k = '${entry.key}';
      if (_shouldSkipDiffKey(k, value, value)) continue;
      final v = entry.value;
      if (v == null) continue;
      final formatted = proposalIntakeChangeValueText(
        v,
        depth: depth + 1,
        formulaCatalog: formulaCatalog,
      );
      if (formatted.isEmpty || formatted == '（空）') continue;
      pairs.add('${proposalIntakeChangeFieldLabel(k)}：$formatted');
    }
    if (pairs.isEmpty) {
      for (final key in const ['name', 'label', 'title', 'text']) {
        final text = _text(value[key]);
        if (text.isNotEmpty) return text;
      }
      return '（空）';
    }
    if (depth == 0 && (pairs.length > 3 || pairs.any((e) => e.contains('\n')))) {
      return pairs.join('\n');
    }
    return pairs.join(' · ');
  }
  if (value is List) {
    if (value.isEmpty) return '（空）';
    if (value.every((e) => e is String || e is num || e is bool)) {
      final items = value
          .map(
            (e) => proposalIntakeChangeValueText(
              e,
              depth: depth + 1,
              formulaCatalog: formulaCatalog,
            ),
          )
          .where((e) => e.isNotEmpty && e != '（空）')
          .toList(growable: false);
      return items.isEmpty ? '（空）' : items.join('、');
    }
    final lines = <String>[];
    for (var i = 0; i < value.length; i++) {
      final text = proposalIntakeChangeValueText(
        value[i],
        depth: depth + 1,
        formulaCatalog: formulaCatalog,
      );
      if (text.isEmpty || text == '（空）') continue;
      final singleLine = text.replaceAll('\n', ' · ');
      lines.add(value.length == 1 ? singleLine : '${i + 1}. $singleLine');
    }
    if (lines.isEmpty) return '（空）';
    return depth == 0 ? lines.join('\n') : lines.join('；');
  }
  return '$value';
}

String proposalIntakeChangePathLabel(List<String> path) {
  if (path.isEmpty) return '';
  final parts = <String>[];
  for (var i = 0; i < path.length; i++) {
    final seg = path[i].trim();
    if (seg.isEmpty) continue;
    final idx = int.tryParse(seg);
    if (i > 0 && idx != null) {
      parts.add('第${idx + 1}项');
    } else {
      parts.add(proposalIntakeChangeFieldLabel(seg));
    }
  }
  return parts.join(' · ');
}

const _kIgnoredDiffSubKeys = <String>{
  'id',
  'rowId',
  'uid',
  'key',
  'skuIds',
  'sort',
  'order',
  'createdAt',
  'updatedAt',
  'assetProductId',
  'syncSourceCode',
};

bool _shouldSkipDiffKey(String key, Map? oldMap, Map? newMap) {
  if (_kIgnoredDiffSubKeys.contains(key)) return true;
  if (key.endsWith('Ref') && key.length > 3) {
    final base = key.substring(0, key.length - 3);
    final hasBase =
        (oldMap != null && oldMap.containsKey(base)) ||
        (newMap != null && newMap.containsKey(base));
    if (hasBase) return true;
  }
  return false;
}

/// 将单个新增或删除的 Map 对象转成人类可读的「字段: 值」列表（自动过滤内部字段和 *Ref 镜像字段）。
List<(String, String)> proposalIntakeMapSummaryPairs(
  Object? raw, {
  ProposalFinanceFormulaCatalog? formulaCatalog,
}) {
  if (raw is! Map) return const [];
  final map = Map<String, dynamic>.from(raw);
  final out = <(String, String)>[];
  for (final entry in map.entries) {
    final k = entry.key;
    if (_shouldSkipDiffKey(k, map, map)) continue;
    final val = entry.value;
    if (val == null) continue;
    final text = proposalIntakeChangeValueText(
      val,
      formulaCatalog: formulaCatalog,
    );
    if (text.isEmpty || text == '（空）') continue;
    out.add((proposalIntakeChangeFieldLabel(k), text));
  }
  return out;
}

/// 将复杂 Map/List 差异展开到真正发生变化的叶子字段：
/// - 过滤内部技术字段与 `*Ref` 镜像重复字段；
/// - 列表中整条新增/删除的对象保留为单条记录，不再炸成一堆 `(空) → xxx`。
List<ProposalIntakeChangeValueDiff> proposalIntakeExpandDiffLeaves(
  ProposalIntakeChangeValueDiff diff,
) {
  final out = <ProposalIntakeChangeValueDiff>[];

  bool sameJson(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return a == b;
    try {
      return jsonEncode(a) == jsonEncode(b);
    } catch (_) {
      return a == b;
    }
  }

  void walk(
    List<String> path,
    Object? oldVal,
    Object? newVal,
    bool oldExists,
    bool newExists,
    int depth,
  ) {
    if (oldExists && newExists && sameJson(oldVal, newVal)) return;
    if (depth >= 4) {
      out.add(
        ProposalIntakeChangeValueDiff(
          path: path,
          oldValue: oldVal,
          newValue: newVal,
          oldExists: oldExists,
          newExists: newExists,
        ),
      );
      return;
    }
    if (oldVal is Map && newVal is Map) {
      final keys = <String>{
        for (final k in oldVal.keys) '$k',
        for (final k in newVal.keys) '$k',
      };
      for (final k in keys) {
        if (_shouldSkipDiffKey(k, oldVal, newVal)) continue;
        final hasOld = oldVal.containsKey(k);
        final hasNew = newVal.containsKey(k);
        walk(
          [...path, k],
          hasOld ? oldVal[k] : null,
          hasNew ? newVal[k] : null,
          hasOld,
          hasNew,
          depth + 1,
        );
      }
      return;
    }
    if (oldVal is List &&
        newVal is List &&
        (oldVal.any((e) => e is Map) || newVal.any((e) => e is Map))) {
      final maxLen = oldVal.length > newVal.length
          ? oldVal.length
          : newVal.length;
      for (var i = 0; i < maxLen; i++) {
        final hasOld = i < oldVal.length;
        final hasNew = i < newVal.length;
        final ov = hasOld ? oldVal[i] : null;
        final nv = hasNew ? newVal[i] : null;
        if (hasOld && hasNew && sameJson(ov, nv)) continue;
        // 整条对象新增或删除：直接保留为一条对象级变更，方便 UI 渲染「新增/删除」摘要卡片
        if ((!hasOld && nv is Map) || (hasOld && !hasNew && ov is Map)) {
          out.add(
            ProposalIntakeChangeValueDiff(
              path: [...path, '$i'],
              oldValue: ov,
              newValue: nv,
              oldExists: hasOld,
              newExists: hasNew,
            ),
          );
          continue;
        }
        // 尽量带出对象名称作为路径提示（结算行优先带出账单类型 / 对方主体）
        var seg = '$i';
        final refMap = nv is Map ? nv : (ov is Map ? ov : null);
        if (refMap != null) {
          for (final nk in const [
            'name',
            'skuName',
            'productName',
            'label',
            'title',
            'billType',
            'counterparty',
          ]) {
            final t = _text(refMap[nk]);
            if (t.isNotEmpty) {
              seg = t;
              break;
            }
          }
        }
        walk([...path, seg], ov, nv, hasOld, hasNew, depth + 1);
      }
      return;
    }
    out.add(
      ProposalIntakeChangeValueDiff(
        path: path,
        oldValue: oldVal,
        newValue: newVal,
        oldExists: oldExists,
        newExists: newExists,
      ),
    );
  }

  walk(
    diff.path,
    diff.oldValue,
    diff.newValue,
    diff.oldExists,
    diff.newExists,
    0,
  );
  return out.isEmpty ? [diff] : out;
}

/// 判断一个 Map 是否为结算明细行。
bool proposalIntakeIsSettlementMap(Object? raw) {
  if (raw is! Map) return false;
  return raw.containsKey('counterparty') ||
      raw.containsKey('ourParty') ||
      raw.containsKey('billType') ||
      raw.containsKey('settleMode') ||
      raw.containsKey('settleRatio') ||
      raw.containsKey('settleUnitPrice');
}

/// 直白结算行摘要：把「我方 / 对方 / 账单类型 / 结算条款」整理成人话。
class ProposalSettlementPlainSummary {
  const ProposalSettlementPlainSummary({
    required this.ourParty,
    required this.counterparty,
    required this.directionLabel,
    required this.isPayable,
    required this.billType,
    required this.details,
  });

  final String ourParty;
  final String counterparty;
  final String directionLabel; // '收款' / '付款' / '结算'
  final bool isPayable;
  final String billType;
  final List<String> details;

  static ProposalSettlementPlainSummary? tryParse(
    Object? raw, {
    ProposalFinanceFormulaCatalog? formulaCatalog,
  }) {
    if (!proposalIntakeIsSettlementMap(raw)) return null;
    final map = Map<String, dynamic>.from(raw as Map);
    final ourParty = _text(map['ourParty']);
    final counterparty = _text(map['counterparty']);
    final billType = _text(map['billType']).isNotEmpty
        ? _text(map['billType'])
        : proposalIntakeChangeValueText(
            map['billTypeRef'],
            formulaCatalog: formulaCatalog,
          ).replaceAll('（空）', '');

    final isPayable =
        billType.contains('应付') ||
        billType.contains('采购') ||
        billType.contains('成本') ||
        billType.contains('推广') ||
        billType.contains('分润') ||
        billType.contains('服务费') ||
        billType.contains('返佣');
    final isReceivable =
        !isPayable &&
        (billType.contains('应收') ||
            billType.contains('销售') ||
            billType.contains('收入'));
    final directionLabel = isPayable
        ? '付给'
        : isReceivable
        ? '收自'
        : '往来';

    final details = <String>[];
    void addIf(String label, Object? val, {String suffix = ''}) {
      if (val == null) return;
      final t = proposalIntakeChangeValueText(
        val,
        formulaCatalog: formulaCatalog,
      );
      if (t.isEmpty || t == '（空）') return;
      details.add('$label：$t$suffix');
    }

    addIf('结算方式', map['settleMode'] ?? map['settleModeRef']);
    addIf('结算比例', map['settleRatio']);
    addIf('结算单价', map['settleUnitPrice']);
    addIf('结算价', map['settlePrice']);
    addIf('预计核销率', map['expectedRedemptionRate']);
    addIf('计算公式', map['formula'] ?? map['formulaRef']);
    addIf('结算规则', map['settleRule']);
    final scale = _text(map['scale']);
    if (scale.isNotEmpty) {
      final period = proposalIntakeChangeValueText(
        map['scalePeriod'],
        formulaCatalog: formulaCatalog,
      );
      details.add(
        period.isNotEmpty && period != '（空）'
            ? '规模：$scale（$period）'
            : '规模：$scale',
      );
    }
    addIf('发票', map['invoiceType']);
    addIf('税率', map['taxRate']);
    addIf('推广方', map['promoter']);
    final eff = _text(map['effectiveTime']);
    final exp = _text(map['expireTime']);
    if (eff.isNotEmpty || exp.isNotEmpty) {
      details.add('有效期：${eff.isEmpty ? '不限' : eff} 至 ${exp.isEmpty ? '不限' : exp}');
    }
    if (map['settleTiers'] is List && (map['settleTiers'] as List).isNotEmpty) {
      addIf('结算阶梯', map['settleTiers']);
    }
    if (map['tierPlans'] is List && (map['tierPlans'] as List).isNotEmpty) {
      addIf('阶梯方案', map['tierPlans']);
    }

    return ProposalSettlementPlainSummary(
      ourParty: ourParty,
      counterparty: counterparty,
      directionLabel: directionLabel,
      isPayable: isPayable,
      billType: billType,
      details: details,
    );
  }
}

const _kProductScopedDiffKeys = <String>{
  'couponPacks',
  'packs',
  'skuDetails',
  'childProducts',
  'products',
  'channelSkus',
  'skuSettlements',
  'productFormulas',
  'productFinance',
};

class ProposalProductDiffEntry {
  const ProposalProductDiffEntry({
    required this.sourceKey,
    required this.category,
    required this.leaf,
    required this.subPath,
  });

  final String sourceKey;
  final String category; // '产品信息' / '结算明细' / '财务公式' / '财务信息'
  final ProposalIntakeChangeValueDiff leaf;
  final List<String> subPath;
}

class ProposalProductDiffGroup {
  const ProposalProductDiffGroup({
    required this.productName,
    required this.sections,
    required this.entries,
  });

  final String productName;
  final List<String> sections;
  final List<ProposalProductDiffEntry> entries;
}

class ProposalOrganizedDiff {
  const ProposalOrganizedDiff({
    required this.productGroups,
    required this.generalItems,
  });

  final List<ProposalProductDiffGroup> productGroups;
  final List<ProposalIntakeChangeDiffItem> generalItems;

  bool get isEmpty => productGroups.isEmpty && generalItems.isEmpty;
  int get totalCardCount => productGroups.length + generalItems.length;
}

Map<String, String> _buildProductNameLookup(ProposalIntakeChange change) {
  final map = <String, String>{};
  void scanForm(Map<String, dynamic> form) {
    for (final listKey in const [
      'skuDetails',
      'childProducts',
      'couponPacks',
      'packs',
      'products',
      'channelSkus',
    ]) {
      final raw = form[listKey];
      if (raw is! List) continue;
      for (var i = 0; i < raw.length; i++) {
        final item = raw[i];
        if (item is! Map) continue;
        var name = '';
        for (final nk in const ['name', 'skuName', 'productName', 'title', 'label']) {
          final t = _text(item[nk]);
          if (t.isNotEmpty) {
            name = t;
            break;
          }
        }
        if (name.isEmpty) continue;
        for (final ik in const ['id', 'rowId', 'skuId', 'productId', 'code']) {
          final id = _text(item[ik]);
          if (id.isNotEmpty) map.putIfAbsent(id, () => name);
        }
        map.putIfAbsent('$listKey:$i', () => name);
      }
    }
  }

  scanForm(change.proposedForm);
  scanForm(change.baseForm);
  if (change.proposalTitle.trim().isNotEmpty) {
    map.putIfAbsent('main', () => change.proposalTitle.trim());
    map.putIfAbsent('__main__', () => change.proposalTitle.trim());
  }
  return map;
}

/// 将提案变更差异重组为「按产品归组」+「全局/非产品项」，让同一产品的券包、结算、公式改动聚合在一起。
ProposalOrganizedDiff proposalIntakeOrganizeDiff(ProposalIntakeChange change) {
  final nameMap = _buildProductNameLookup(change);
  final productOrder = <String>[];
  final productEntries = <String, List<ProposalProductDiffEntry>>{};
  final productSections = <String, Set<String>>{};
  final general = <ProposalIntakeChangeDiffItem>[];

  for (final item in change.diff) {
    if (!_kProductScopedDiffKeys.contains(item.key)) {
      general.add(item);
      continue;
    }
    final leaves = <ProposalIntakeChangeValueDiff>[
      for (final c in item.changes) ...proposalIntakeExpandDiffLeaves(c),
    ];
    for (final leaf in leaves) {
      final afterRoot =
          leaf.path.isNotEmpty && leaf.path.first == item.key
              ? leaf.path.skip(1).toList(growable: false)
              : leaf.path;
      var productName = '';
      var remaining = afterRoot;
      if (afterRoot.isNotEmpty) {
        final first = afterRoot.first;
        final mappedById = nameMap[first];
        final mappedByIdx = nameMap['${item.key}:$first'];
        if (mappedById != null) {
          productName = mappedById;
          remaining = afterRoot.skip(1).toList(growable: false);
        } else if (mappedByIdx != null) {
          productName = mappedByIdx;
          remaining = afterRoot.skip(1).toList(growable: false);
        } else if (int.tryParse(first) == null &&
            !_kProposalChangeExtraLabels.containsKey(first)) {
          productName = first;
          remaining = afterRoot.skip(1).toList(growable: false);
        }
      }
      if (productName.isEmpty) {
        productName = change.proposalTitle.trim().isNotEmpty
            ? change.proposalTitle.trim()
            : proposalIntakeChangeFieldLabel(item.key);
      }

      // 归类到产品下的子板块：结算明细 / 财务公式 / 财务信息 / 产品信息
      final hasSettlementInPath =
          item.key == 'skuSettlements' ||
          remaining.any((s) => s == 'settlements' || s == 'terms') ||
          proposalIntakeIsSettlementMap(leaf.newValue) ||
          proposalIntakeIsSettlementMap(leaf.oldValue);
      final category = hasSettlementInPath
          ? '结算明细'
          : item.key == 'productFormulas'
          ? '财务公式'
          : item.key == 'productFinance'
          ? '财务信息'
          : '产品信息';

      // 去掉冗余的 'settlements' 段（已经在「结算明细」子板块里）
      final cleanedSubPath = hasSettlementInPath
          ? remaining.where((s) => s != 'settlements').toList(growable: false)
          : remaining;

      if (!productEntries.containsKey(productName)) {
        productEntries[productName] = <ProposalProductDiffEntry>[];
        productSections[productName] = <String>{};
        productOrder.add(productName);
      }
      productEntries[productName]!.add(
        ProposalProductDiffEntry(
          sourceKey: item.key,
          category: category,
          leaf: leaf,
          subPath: cleanedSubPath,
        ),
      );
      productSections[productName]!.addAll(item.sections);
    }
  }

  return ProposalOrganizedDiff(
    productGroups: [
      for (final name in productOrder)
        ProposalProductDiffGroup(
          productName: name,
          sections: productSections[name]!.toList(growable: false),
          entries: productEntries[name]!,
        ),
    ],
    generalItems: general,
  );
}

int _int(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}'.trim()) ?? fallback;
}

String _text(Object? value) => '${value ?? ''}'.trim();

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> _maps(Object? value) {
  if (value is! List) return const [];
  return value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}

List<String> _strings(Object? value) {
  if (value is! List) return const [];
  return value.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
}

/// 在现有提案表单里改变更草稿：保存和提交走变更申请，不改生效版本。
class ProposalIntakeChangeEdit {
  const ProposalIntakeChangeEdit({
    required this.change,
    required this.onSave,
    required this.onSubmit,
    this.onCancel,
  });

  final ProposalIntakeChange change;
  final Future<ProposalIntakeChange> Function(Map<String, dynamic> form) onSave;
  final Future<void> Function() onSubmit;
  final Future<void> Function()? onCancel;
}
