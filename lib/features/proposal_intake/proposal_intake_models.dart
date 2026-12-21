import 'dart:convert';

import 'proposal_finance_formula.dart';
import 'proposal_intake_change_models.dart';
import 'proposal_sla_models.dart';
import 'settlement_catalog.dart';

export 'proposal_intake_change_models.dart';
export 'proposal_sla_models.dart';

/// 提案归档 Excel 与生效版本快照。一期先关掉：没跑 V315 时读 revision 列会让提案页整体报错。
const kProposalIntakeArchiveExportEnabled = false;

String normalizeProposalIntakeKind(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'purchase':
    case 'procurement':
    case 'purchase-proposal':
    case 'procurement-proposal':
    case '采购':
    case '采购提案':
      return 'purchase';
    default:
      return 'sales';
  }
}

bool proposalIntakeIsPurchase(String kind) =>
    normalizeProposalIntakeKind(kind) == 'purchase';

String proposalIntakeUntitledTitle(String kind) =>
    proposalIntakeIsPurchase(kind) ? '未命名采购业务提案' : '未命名销售业务提案';

String proposalIntakeKindEyebrow(String kind) =>
    proposalIntakeIsPurchase(kind) ? '采购业务提案' : '销售业务提案';

String proposalIntakeKindShortLabel(String kind) =>
    proposalIntakeIsPurchase(kind) ? '采购提案' : '销售提案';

/// 按销售/采购过滤。空 [kind] 表示不过滤（全部）。
List<ProposalIntakeRow> proposalIntakeRowsOfKind(
  Iterable<ProposalIntakeRow> rows,
  String kind,
) {
  if (kind.trim().isEmpty) return List<ProposalIntakeRow>.from(rows);
  final want = normalizeProposalIntakeKind(kind);
  return [
    for (final row in rows)
      if (normalizeProposalIntakeKind(row.kind) == want) row,
  ];
}

/// 市场部产品类型展示名。
const kProposalMainProductLabel = '业务产品';
const kProposalChildProductLabel = '子产品';

String proposalIntakeProductKindLabel({required bool child}) =>
    child ? kProposalChildProductLabel : kProposalMainProductLabel;

const kProposalCouponKindCash = '现金券';
const kProposalCouponKindDiscount = '满减券';
const kProposalCouponKindBenefit = '权益';
const kProposalCouponKinds = <String>[
  kProposalCouponKindCash,
  kProposalCouponKindDiscount,
  kProposalCouponKindBenefit,
];

/// 产品类型行为。名称可以在后台改，测算和关联子产品看行为。
const kProposalProductTypeCash = 'cash';
const kProposalProductTypeDiscount = 'discount';
const kProposalProductTypeBenefit = 'benefit';

class ProposalProductType {
  const ProposalProductType({required this.name, required this.behavior});

  final String name;
  final String behavior;

  bool get isDiscount => behavior == kProposalProductTypeDiscount;
  bool get isBenefit => behavior == kProposalProductTypeBenefit;
}

const kProposalDefaultProductTypes = <ProposalProductType>[
  ProposalProductType(
    name: kProposalCouponKindCash,
    behavior: kProposalProductTypeCash,
  ),
  ProposalProductType(
    name: kProposalCouponKindDiscount,
    behavior: kProposalProductTypeDiscount,
  ),
  ProposalProductType(
    name: kProposalCouponKindBenefit,
    behavior: kProposalProductTypeBenefit,
  ),
];

/// 没配产品类型时用现金券、满减券、权益。
List<ProposalProductType> proposalIntakeResolvedProductTypes(
  List<ProposalProductType> types,
) => types.isNotEmpty ? types : kProposalDefaultProductTypes;

String proposalIntakeNormalizeProductTypeBehavior(String raw) {
  final value = raw.trim();
  switch (value.toLowerCase()) {
    case kProposalProductTypeCash:
    case '现金':
      return kProposalProductTypeCash;
    case kProposalProductTypeDiscount:
    case '满减':
      return kProposalProductTypeDiscount;
    case kProposalProductTypeBenefit:
    case '权益':
      return kProposalProductTypeBenefit;
  }
  if (value.contains('满减')) return kProposalProductTypeDiscount;
  if (value.contains('权益')) return kProposalProductTypeBenefit;
  if (value.contains('现金')) return kProposalProductTypeCash;
  return '';
}

/// 旧数据只存了名称。精确「权益」，或名称里带「现金 / 满减」，对到默认行为。
String proposalIntakeLegacyProductTypeBehavior(String raw) {
  final value = raw.trim();
  if (value == kProposalCouponKindBenefit || value == '权益') {
    return kProposalProductTypeBenefit;
  }
  if (value == kProposalCouponKindCash || value.contains('现金')) {
    return kProposalProductTypeCash;
  }
  if (value == kProposalCouponKindDiscount || value.contains('满减')) {
    return kProposalProductTypeDiscount;
  }
  return '';
}

List<ProposalProductType> proposalIntakeParseProductTypes(Object? raw) {
  final out = <ProposalProductType>[];
  final seen = <String>{};
  for (final item in _list(raw)) {
    var name = '';
    var behavior = '';
    if (item is String) {
      name = item.trim();
    } else if (item is Map) {
      name = '${item['name'] ?? item['value'] ?? ''}'.trim();
      behavior = proposalIntakeNormalizeProductTypeBehavior(
        '${item['behavior'] ?? ''}',
      );
    }
    if (name.isEmpty || !seen.add(name)) continue;
    if (behavior.isEmpty) {
      behavior = proposalIntakeLegacyProductTypeBehavior(name);
    }
    out.add(
      ProposalProductType(
        name: name,
        behavior: behavior.isEmpty ? kProposalProductTypeCash : behavior,
      ),
    );
  }
  return out;
}

/// 先按配置名称精确匹配。对不上时，用旧名称规则找到同行为的那一项。
String proposalIntakeNormalizeCouponKind(
  String raw, [
  List<ProposalProductType> types = const [],
]) {
  final list = proposalIntakeResolvedProductTypes(types);
  final value = raw.trim();
  if (value.isEmpty) return '';
  for (final item in list) {
    if (item.name == value) return item.name;
  }
  final behavior = proposalIntakeLegacyProductTypeBehavior(value);
  if (behavior.isEmpty) return '';
  for (final item in list) {
    if (item.behavior == behavior) return item.name;
  }
  return '';
}

bool proposalIntakeProductTypeKnown(
  String raw, [
  List<ProposalProductType> types = const [],
]) => proposalIntakeNormalizeCouponKind(raw, types).isNotEmpty;

bool proposalIntakeProductTypeIsDiscount(
  String raw, [
  List<ProposalProductType> types = const [],
]) {
  final list = proposalIntakeResolvedProductTypes(types);
  final name = proposalIntakeNormalizeCouponKind(raw, list);
  for (final item in list) {
    if (item.name == name) return item.isDiscount;
  }
  return false;
}

bool proposalIntakeProductTypeIsBenefit(
  String raw, [
  List<ProposalProductType> types = const [],
]) {
  final list = proposalIntakeResolvedProductTypes(types);
  final name = proposalIntakeNormalizeCouponKind(raw, list);
  for (final item in list) {
    if (item.name == name) return item.isBenefit;
  }
  return false;
}

final _kDiscountFacePattern = RegExp(
  r'满\s*([0-9]+(?:\.[0-9]+)?)\s*减\s*([0-9]+(?:\.[0-9]+)?)',
);
final _kDashFacePattern = RegExp(
  r'^([0-9]+(?:\.[0-9]+)?)\s*[-—~]\s*([0-9]+(?:\.[0-9]+)?)$',
);

(String threshold, String off) proposalIntakeSplitDiscountFace(String raw) {
  final text = raw.trim();
  final matched =
      _kDiscountFacePattern.firstMatch(text) ??
      _kDashFacePattern.firstMatch(text);
  if (matched == null) return ('', '');
  return (matched.group(1) ?? '', matched.group(2) ?? '');
}

bool proposalIntakeIsDiscountFace(String raw) {
  final split = proposalIntakeSplitDiscountFace(raw);
  return split.$1.isNotEmpty || split.$2.isNotEmpty;
}

String proposalIntakeJoinDiscountFace(String threshold, String off) {
  final a = threshold.trim();
  final b = off.trim();
  if (a.isEmpty && b.isEmpty) return '';
  return '满${a}减$b';
}

double proposalIntakeParseFaceNumber(String raw) {
  final text = raw
      .trim()
      .replaceAll('元', '')
      .replaceAll(',', '')
      .replaceAll('，', '');
  if (text.isEmpty) return 0;
  return double.tryParse(text) ?? 0;
}

/// 测算用面值：现金券取面值；满减券取满额（与销售规模同口径）。
double proposalIntakeSkuSettleFace(ProposalSkuDetailRow sku) {
  final face = sku.faceValue.trim();
  final kind = sku.couponKind.trim().isNotEmpty
      ? sku.couponKind
      : sku.productName;
  final discount =
      proposalIntakeProductTypeIsDiscount(kind) ||
      proposalIntakeIsDiscountFace(face);
  if (discount) {
    final split = proposalIntakeSplitDiscountFace(face);
    final threshold = proposalIntakeParseFaceNumber(split.$1);
    if (threshold > 0) return threshold;
    final off = proposalIntakeParseFaceNumber(split.$2);
    if (off > 0) return off;
  }
  final parsed = proposalIntakeParseFaceNumber(face);
  if (parsed > 0) return parsed;
  return proposalIntakeFaceInProductName(sku.productName);
}

/// 面值字段为空时，从产品名里取「200元」这种面值。
double proposalIntakeFaceInProductName(String name) {
  final match = RegExp(r'(\d+(?:\.\d+)?)\s*元').firstMatch(name);
  if (match == null) return 0;
  return double.tryParse(match.group(1) ?? '') ?? 0;
}

const kProposalSkuSettleKindIncome = 'income';
const kProposalSkuSettleKindCost = 'cost';

String proposalIntakeNormalizeSkuSettleKind(String raw) {
  final value = raw.trim().toLowerCase();
  if (value == kProposalSkuSettleKindCost ||
      value == '成本' ||
      value.contains('cost')) {
    return kProposalSkuSettleKindCost;
  }
  return kProposalSkuSettleKindIncome;
}

/// 产品在业务平台上的配置进度。
const kProposalSkuPlatformStatusPending = 'pending';
const kProposalSkuPlatformStatusCreating = 'creating';
const kProposalSkuPlatformStatusCreated = 'created';
const kProposalSkuPlatformStatusFailed = 'failed';

String normalizeProposalSkuPlatformStatus(String raw) {
  final value = raw.trim();
  if (value.isEmpty ||
      value == kProposalSkuPlatformStatusPending ||
      value == '待配置') {
    return kProposalSkuPlatformStatusPending;
  }
  return value;
}

/// 业务平台状态（资管建品回执）。还没和资管对接，先全部隐藏；对接好后改成 true。
const bool kProposalSkuPlatformStatusVisible = false;

/// 产品信息表里的「平台说明 / 建品状态」。开关关掉时科技部、财务部都不展示。
List<(String, String)> proposalSkuPlatformReceiptInfoRows({
  required String platformMessage,
  required String buildStatusText,
}) {
  if (!kProposalSkuPlatformStatusVisible) return const [];
  return [
    if (platformMessage.trim().isNotEmpty) ('平台说明', platformMessage.trim()),
    if (buildStatusText.trim().isNotEmpty) ('建品状态', buildStatusText.trim()),
  ];
}

String proposalSkuPlatformStatusLabel(String raw) {
  final code = normalizeProposalSkuPlatformStatus(raw);
  return switch (code) {
    kProposalSkuPlatformStatusPending => '待配置',
    kProposalSkuPlatformStatusCreating => '创建中',
    kProposalSkuPlatformStatusCreated => '已创建',
    kProposalSkuPlatformStatusFailed => '创建失败',
    _ => code,
  };
}

String proposalSkuPlatformStatusChipLabel(ProposalSkuDetailRow row) {
  final status = normalizeProposalSkuPlatformStatus(row.platformStatus);
  final label = proposalSkuPlatformStatusLabel(status);
  switch (status) {
    case kProposalSkuPlatformStatusCreated:
      final code = row.partnerProductCode.trim();
      if (code.isNotEmpty) return '业务平台状态 $label · $code';
      return '业务平台状态 $label';
    case kProposalSkuPlatformStatusFailed:
      final msg = row.platformMessage.trim();
      if (msg.isNotEmpty) return '业务平台状态 $label · $msg';
      return '业务平台状态 $label';
    default:
      return '业务平台状态 $label';
  }
}

class ProposalIntakeAccess {
  const ProposalIntakeAccess({
    required this.view,
    required this.fill,
    required this.review,
  });

  final bool view;
  final bool fill;
  final bool review;

  factory ProposalIntakeAccess.fromJson(Map<String, dynamic> json) =>
      ProposalIntakeAccess(
        view: json['view'] == true,
        fill: json['fill'] == true,
        review: json['review'] == true,
      );
}

class ProposalIntakeUploadedFile {
  const ProposalIntakeUploadedFile({
    required this.fileName,
    required this.objectKey,
    required this.url,
    required this.sizeBytes,
    required this.mimeType,
  });

  final String fileName;
  final String objectKey;
  final String url;
  final int sizeBytes;
  final String mimeType;
}

class ProposalPerson {
  const ProposalPerson({
    required this.userId,
    required this.name,
    required this.positionName,
    this.username = '',
    this.departmentName = '',
    this.avatarUrl = '',
    this.avatarObjectKey = '',
    this.avatarPreset = '',
  });

  final int userId;
  final String name;
  final String positionName;
  final String username;
  final String departmentName;
  final String avatarUrl;
  final String avatarObjectKey;
  final String avatarPreset;

  factory ProposalPerson.fromJson(Map<String, dynamic> json) {
    final name =
        '${json['displayName'] ?? json['name'] ?? json['username'] ?? ''}'
            .trim();
    return ProposalPerson(
      userId:
          (json['userId'] as num?)?.toInt() ??
          (json['id'] as num?)?.toInt() ??
          0,
      name: name,
      positionName: '${json['positionName'] ?? json['title'] ?? ''}'.trim(),
      username: '${json['username'] ?? ''}'.trim(),
      departmentName: '${json['departmentName'] ?? ''}'.trim(),
      avatarUrl: '${json['avatarUrl'] ?? json['avatarFullUrl'] ?? ''}'.trim(),
      avatarObjectKey: '${json['avatarObjectKey'] ?? ''}'.trim(),
      avatarPreset: '${json['avatarPreset'] ?? ''}'.trim(),
    );
  }
}

class ProposalApprovedPurchaseHit {
  const ProposalApprovedPurchaseHit({
    required this.id,
    required this.code,
    required this.title,
    this.purchaseMode = '',
    this.purchaseContractId,
    this.purchaseNo = '',
    this.purchaseName = '',
    this.purchaseSignDate = '',
    this.purchaseOurParty = '',
    this.purchaseCounterparty = '',
    this.purchaseValidPeriod = '',
    this.purchaseCoreTerms = '',
    this.purchaseFileName = '',
    this.purchaseObjectKey = '',
    this.purchaseFileUrl = '',
    this.supplierPolicy = '',
    this.supplySettleMode = '',
    this.supplySettleCycle = '',
    this.supplyPayer = '',
    this.supplyPayAccount = '',
    this.purchaseProducts = const [],
  });

  final int id;
  final String code;
  final String title;
  final String purchaseMode;
  final int? purchaseContractId;
  final String purchaseNo;
  final String purchaseName;
  final String purchaseSignDate;
  final String purchaseOurParty;
  final String purchaseCounterparty;
  final String purchaseValidPeriod;
  final String purchaseCoreTerms;
  final String purchaseFileName;
  final String purchaseObjectKey;
  final String purchaseFileUrl;
  final String supplierPolicy;
  final String supplySettleMode;
  final String supplySettleCycle;
  final String supplyPayer;
  final String supplyPayAccount;
  final List<String> purchaseProducts;

  String get label {
    if (title.isNotEmpty && code.isNotEmpty) return '$code · $title';
    if (title.isNotEmpty) return title;
    return code;
  }

  factory ProposalApprovedPurchaseHit.fromJson(Map<String, dynamic> json) {
    final products = json['purchaseProducts'];
    return ProposalApprovedPurchaseHit(
      id: (json['id'] as num?)?.toInt() ?? 0,
      code: '${json['code'] ?? ''}'.trim(),
      title: '${json['title'] ?? json['proposalName'] ?? ''}'.trim(),
      purchaseMode: '${json['purchaseMode'] ?? ''}'.trim(),
      purchaseContractId: (json['purchaseContractId'] as num?)?.toInt(),
      purchaseNo: '${json['purchaseNo'] ?? ''}'.trim(),
      purchaseName: '${json['purchaseName'] ?? ''}'.trim(),
      purchaseSignDate: '${json['purchaseSignDate'] ?? ''}'.trim(),
      purchaseOurParty: '${json['purchaseOurParty'] ?? ''}'.trim(),
      purchaseCounterparty: '${json['purchaseCounterparty'] ?? ''}'.trim(),
      purchaseValidPeriod: '${json['purchaseValidPeriod'] ?? ''}'.trim(),
      purchaseCoreTerms: '${json['purchaseCoreTerms'] ?? ''}'.trim(),
      purchaseFileName: '${json['purchaseFileName'] ?? ''}'.trim(),
      purchaseObjectKey: '${json['purchaseObjectKey'] ?? ''}'.trim(),
      purchaseFileUrl: '${json['purchaseFileUrl'] ?? ''}'.trim(),
      supplierPolicy: '${json['supplierPolicy'] ?? ''}'.trim(),
      supplySettleMode: '${json['supplySettleMode'] ?? ''}'.trim(),
      supplySettleCycle: '${json['supplySettleCycle'] ?? ''}'.trim(),
      supplyPayer: '${json['supplyPayer'] ?? ''}'.trim(),
      supplyPayAccount: '${json['supplyPayAccount'] ?? ''}'.trim(),
      purchaseProducts: products is List
          ? [
              for (final item in products) '$item'.trim(),
            ].where((item) => item.isNotEmpty).toList(growable: false)
          : const [],
    );
  }
}

bool proposalIntakeHasExistingPurchaseProposal(Map<String, dynamic> form) {
  final raw = form['hasExistingPurchaseProposal'];
  if (raw is bool) return raw;
  final text = '$raw'.trim().toLowerCase();
  return text == 'true' || text == '1' || text == '是' || text == 'yes';
}

int proposalIntakeLinkedPurchaseProposalId(Map<String, dynamic> form) {
  return int.tryParse('${form['linkedPurchaseProposalId'] ?? ''}'.trim()) ?? 0;
}

Map<String, dynamic> proposalIntakePatchFromApprovedPurchase(
  ProposalApprovedPurchaseHit hit,
) {
  final patch = proposalIntakeResetContractFields('purchase');
  patch['hasExistingPurchaseProposal'] = true;
  patch['linkedPurchaseProposalId'] = hit.id;
  patch['linkedPurchaseProposalCode'] = hit.code;
  patch['linkedPurchaseProposalTitle'] = hit.title;
  patch['purchaseMode'] = hit.purchaseMode;
  patch['purchaseContractId'] = hit.purchaseContractId;
  _putField(patch, 'purchaseNo', hit.purchaseNo);
  _putField(patch, 'purchaseName', hit.purchaseName);
  _putField(patch, 'purchaseSignDate', hit.purchaseSignDate);
  _putField(patch, 'purchaseOurParty', hit.purchaseOurParty);
  _putField(patch, 'purchaseCounterparty', hit.purchaseCounterparty);
  _putField(patch, 'purchaseValidPeriod', hit.purchaseValidPeriod);
  _putField(patch, 'purchaseCoreTerms', hit.purchaseCoreTerms);
  _putField(patch, 'purchaseFileName', hit.purchaseFileName);
  _putField(patch, 'purchaseObjectKey', hit.purchaseObjectKey);
  _putField(patch, 'purchaseFileUrl', hit.purchaseFileUrl);
  _putField(patch, 'supplierPolicy', hit.supplierPolicy);
  _putField(patch, 'supplyPayer', hit.supplyPayer);
  _putField(patch, 'supplyPayAccount', hit.supplyPayAccount);
  if (hit.purchaseProducts.isNotEmpty) {
    patch['purchaseProducts'] = hit.purchaseProducts;
  }
  return proposalIntakeSyncContractCollections(patch, 'purchase');
}

class ProposalContractChoice {
  const ProposalContractChoice({
    required this.id,
    required this.contractNo,
    required this.contractName,
    required this.partyA,
    required this.partyB,
    required this.signDate,
    required this.endDate,
  });

  final int id;
  final String contractNo;
  final String contractName;
  final String partyA;
  final String partyB;
  final String signDate;
  final String endDate;

  String get label =>
      contractName.isEmpty ? contractNo : '$contractNo · $contractName';

  factory ProposalContractChoice.fromJson(Map<String, dynamic> json) =>
      ProposalContractChoice(
        id: (json['id'] as num?)?.toInt() ?? 0,
        contractNo: '${json['contractNo'] ?? ''}'.trim(),
        contractName: '${json['contractName'] ?? ''}'.trim(),
        partyA: '${json['partyA'] ?? ''}'.trim(),
        partyB: '${json['partyB'] ?? ''}'.trim(),
        signDate: '${json['signDate'] ?? ''}'.trim(),
        endDate: '${json['endDate'] ?? ''}'.trim(),
      );
}

class ProposalIntakeRow {
  const ProposalIntakeRow({
    required this.id,
    required this.code,
    required this.title,
    required this.status,
    required this.form,
    required this.review,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    required this.version,
    this.kind = 'sales',
    this.stage = '',
    this.myAction = '',
    this.financeEstimate = const {},
    this.sla,
    this.revision = 0,
    this.change,
    this.relatedApprovalCount,
  });

  /// 进行中的提案变更；变更生效前 [form] 仍是旧版本。
  final ProposalIntakeChangeSummary? change;

  /// 当前生效版本号：V1 = 总裁第一次确认通过，之后每次变更生效 +1；0 = 还没生效过。
  /// 归档 Excel / 版本快照屏蔽期间后端不返回此字段，前端按 0 处理。
  final int revision;

  final int id;
  final int? relatedApprovalCount;
  final String code;
  final String title;
  final String kind;
  final String status;
  final Map<String, dynamic> form;
  final Map<String, dynamic> review;
  final int createdBy;
  final String createdAt;
  final String updatedAt;
  final int version;
  final String stage;
  final String myAction;
  final Map<String, dynamic> financeEstimate;

  /// 时限管理摘要。功能关闭、采购提案、历史在途单据没有。
  final ProposalSlaSummary? sla;

  /// Only final-approval rejections restart the full proposal workflow.
  List<Map<String, dynamic>> get finalRejectionHistory {
    final raw = review['finalRejectionHistory'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (review['presidentRejected'] == true &&
        '${review['presidentComment'] ?? ''}'.trim().isNotEmpty) {
      return [
        {
          'round': 1,
          'actorUserId': review['presidentRejectUserId'],
          'comment': review['presidentComment'],
          'decidedAt': review['presidentDecidedAt'],
          'legacy': true,
        },
      ];
    }
    return const [];
  }

  int get restartCount => finalRejectionHistory.length;

  factory ProposalIntakeRow.fromJson(Map<String, dynamic> json) {
    final review = _map(json['review']);
    return ProposalIntakeRow(
      id: (json['id'] as num?)?.toInt() ?? 0,
      relatedApprovalCount: (json['relatedApprovalCount'] as num?)?.toInt(),
      code: '${json['code'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      kind: normalizeProposalIntakeKind('${json['kind'] ?? ''}'),
      status: '${json['status'] ?? 'draft'}'.trim(),
      form: _map(json['form']),
      review: review,
      createdBy: (json['createdBy'] as num?)?.toInt() ?? 0,
      createdAt: '${json['createdAt'] ?? ''}'.trim(),
      updatedAt: '${json['updatedAt'] ?? ''}'.trim(),
      version: (json['version'] as num?)?.toInt() ?? 1,
      stage: '${json['stage'] ?? review['stage'] ?? ''}'.trim(),
      myAction: '${json['myAction'] ?? ''}'.trim(),
      financeEstimate: _map(json['financeEstimate']),
      sla: ProposalSlaSummary.tryParse(json['sla']),
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      change: ProposalIntakeChangeSummary.tryParse(json['change']),
    );
  }

  String get resolvedStage {
    if (stage.isNotEmpty) return stage;
    final fromReview = '${review['stage'] ?? ''}'.trim();
    if (fromReview.isNotEmpty) return fromReview;
    return switch (status) {
      'done' => 'done',
      'pending_president' => 'pending_president',
      'reviewing' => 'reviewing',
      _ => 'filling',
    };
  }

  int get techRevisionRound {
    final raw = review['techRevisionRound'];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('$raw'.trim()) ?? 0;
  }

  bool get isTechRevising => resolvedStage == 'tech_revising';

  bool get isTechReviewing => resolvedStage == 'tech_reviewing';

  bool get techRevisionOpen => isTechRevising || isTechReviewing;

  ProposalIntakeRow copyWith({
    String? title,
    String? kind,
    String? status,
    Map<String, dynamic>? form,
    Map<String, dynamic>? review,
    int? version,
    String? stage,
    String? myAction,
  }) => ProposalIntakeRow(
    id: id,
    relatedApprovalCount: relatedApprovalCount,
    code: code,
    title: title ?? this.title,
    kind: kind == null ? this.kind : normalizeProposalIntakeKind(kind),
    status: status ?? this.status,
    form: form ?? this.form,
    review: review ?? this.review,
    createdBy: createdBy,
    createdAt: createdAt,
    updatedAt: updatedAt,
    version: version ?? this.version,
    stage: stage ?? this.stage,
    myAction: myAction ?? this.myAction,
    financeEstimate: financeEstimate,
    sla: sla,
    revision: revision,
    change: change,
  );

  String initiatorDisplayName(List<ProposalPerson> people) {
    if (createdBy > 0) {
      for (final person in people) {
        if (person.userId == createdBy && person.name.isNotEmpty) {
          return person.name;
        }
      }
    }
    final fromForm = '${form['createdByName'] ?? form['initiatorName'] ?? ''}'
        .trim();
    if (fromForm.isNotEmpty) return fromForm;
    return '未指定';
  }

  bool get isDeletableStatus =>
      status != 'pending_president' && status != 'done';

  bool canDeleteBy(int userId) {
    if (userId <= 0 || !isDeletableStatus) return false;
    if (createdBy == userId) return true;
    final owner =
        int.tryParse('${form['marketOwner2UserId'] ?? ''}'.trim()) ?? 0;
    return owner == userId;
  }

  List<ProposalStakeholderLine> stakeholderLines({
    required List<ProposalPerson> people,
    ProposalIntakeOptions? options,
  }) {
    String named(String nameKey, String idKey) {
      final fromForm = '${form[nameKey] ?? ''}'.trim();
      if (fromForm.isNotEmpty) return fromForm;
      final id = int.tryParse('${form[idKey] ?? ''}'.trim()) ?? 0;
      if (id <= 0) return '未指定';
      for (final person in people) {
        if (person.userId == id && person.name.isNotEmpty) {
          return person.name;
        }
      }
      return '用户$id';
    }

    var president = named('president', 'presidentUserId');
    final configured = options?.presidentDisplayNames(people).trim() ?? '';
    if (configured.isNotEmpty) {
      president = president == '未指定' ? configured : '$president、$configured';
    }

    return [
      ProposalStakeholderLine(role: '创建人', name: initiatorDisplayName(people)),
      ProposalStakeholderLine(
        role: '市场部负责人二',
        name: named('marketOwner2', 'marketOwner2UserId'),
      ),
      ProposalStakeholderLine(
        role: '市场部负责人一',
        name: named('marketOwner1', 'marketOwner1UserId'),
      ),
      ProposalStakeholderLine(
        role: '运营',
        name: named('operator', 'operatorUserId'),
      ),
      ProposalStakeholderLine(
        role: '科技部负责人',
        name: named('technologyOwner', 'technologyOwnerUserId'),
      ),
      ProposalStakeholderLine(
        role: '财务部负责人一',
        name: named('financeOwner1', 'financeOwner1UserId'),
      ),
      ProposalStakeholderLine(
        role: '财务部负责人二',
        name: named('financeOwner2', 'financeOwner2UserId'),
      ),
      ProposalStakeholderLine(role: '最终确认人', name: president),
    ];
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is Map<String, dynamic>) return Map<String, dynamic>.from(value);
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }
}

class ProposalStakeholderLine {
  const ProposalStakeholderLine({required this.role, required this.name});

  final String role;
  final String name;
}

class ProposalIntakeListResult {
  const ProposalIntakeListResult({
    required this.items,
    required this.total,
    this.stats = const ProposalIntakeLibraryStats(),
  });

  final List<ProposalIntakeRow> items;
  final int total;
  final ProposalIntakeLibraryStats stats;

  factory ProposalIntakeListResult.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List? ?? const [];
    return ProposalIntakeListResult(
      items: raw
          .whereType<Map>()
          .map(
            (item) =>
                ProposalIntakeRow.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
      total: (json['total'] as num?)?.toInt() ?? raw.length,
      stats: ProposalIntakeLibraryStats.fromJson(json['stats']),
    );
  }
}

const kProposalIntakePeriodFilters = <(String, String)>[
  ('', '库内提案'),
  ('day', '本日提案'),
  ('week', '本周提案'),
  ('month', '本月提案'),
];

class ProposalIntakeLibraryStats {
  const ProposalIntakeLibraryStats({
    this.total = 0,
    this.day = 0,
    this.week = 0,
    this.month = 0,
    this.sectors = const [],
  });

  final int total;
  final int day;
  final int week;
  final int month;
  final List<ProposalIntakeSectorStat> sectors;

  factory ProposalIntakeLibraryStats.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalIntakeLibraryStats();
    final sectorsRaw = raw['sectors'];
    return ProposalIntakeLibraryStats(
      total: (raw['total'] as num?)?.toInt() ?? 0,
      day: (raw['day'] as num?)?.toInt() ?? 0,
      week: (raw['week'] as num?)?.toInt() ?? 0,
      month: (raw['month'] as num?)?.toInt() ?? 0,
      sectors: [
        if (sectorsRaw is List)
          for (final item in sectorsRaw)
            if (item is Map)
              ProposalIntakeSectorStat(
                name: '${item['name'] ?? ''}'.trim(),
                count: (item['count'] as num?)?.toInt() ?? 0,
              ),
      ],
    );
  }
}

class ProposalIntakeSectorStat {
  const ProposalIntakeSectorStat({required this.name, required this.count});

  final String name;
  final int count;
}

/// 板块计数：配置里的板块按顺序都展示（没有则 0），额外名称和「未填写」跟在后面。
List<(String, int)> proposalIntakeSectorCountRows({
  required List<String> catalog,
  required List<ProposalIntakeSectorStat> counts,
}) {
  final byName = <String, int>{
    for (final item in counts)
      if (item.name.trim().isNotEmpty) item.name.trim(): item.count,
  };
  final seen = <String>{};
  final out = <(String, int)>[];
  for (final raw in catalog) {
    final name = raw.trim();
    if (name.isEmpty || !seen.add(name)) continue;
    out.add((name, byName[name] ?? 0));
  }
  final extras = byName.keys.where((name) => !seen.contains(name)).toList()
    ..sort();
  for (final name in extras) {
    if (name == '未填写') continue;
    out.add((name, byName[name] ?? 0));
  }
  final blank = byName['未填写'] ?? 0;
  if (blank > 0) out.add(('未填写', blank));
  return out;
}

class ProposalLinkedOption {
  const ProposalLinkedOption({required this.value, this.children = const []});

  final String value;
  final List<String> children;

  factory ProposalLinkedOption.fromJson(
    Object? raw, {
    required String childKey,
  }) {
    if (raw is String) return ProposalLinkedOption(value: raw);
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    return ProposalLinkedOption(
      value: '${map['value'] ?? ''}'.trim(),
      children: _strings(map[childKey]),
    );
  }
}

class ProposalFinanceInterface {
  const ProposalFinanceInterface({
    required this.key,
    required this.label,
    required this.required,
    required this.defaultChecked,
  });

  final String key;
  final String label;
  final bool required;
  final bool defaultChecked;

  factory ProposalFinanceInterface.fromJson(Object? raw) {
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    return ProposalFinanceInterface(
      key: '${map['key'] ?? ''}'.trim(),
      label: '${map['label'] ?? ''}'.trim(),
      required: map['required'] == true,
      defaultChecked: map['defaultChecked'] == true,
    );
  }
}

/// 协作提案「项目成本」表头，顺序与财务口径一致。
const kProposalProjectCostItems = [
  '机构返佣',
  '万里通返佣',
  '补贴款分润',
  '平台交易服务费',
  '渠道服务费分润',
  '支付手续费',
  '推广费',
];

/// 电子券采购款是供给采购结算，不进入提案项目成本测算。
bool proposalExcludedProjectCostName(String name) {
  switch (name.trim()) {
    case '电子券采购款':
    case '应付电子券采购款':
    case '电子券采购':
    // 用券成本挂在收入下面、从收入里扣，不算项目成本，也不在项目成本类型里出现。
    case '券使用成本':
    case '用券成本':
      return true;
    default:
      return false;
  }
}

/// 管理后台「项目成本明细」优先；未配置时用默认名单。
List<String> proposalIntakeProjectCostNameCatalog({
  List<String> names = const [],
  List<ProposalCostItemOption> catalog = const [],
}) {
  final seen = <String>{};
  final out = <String>[];
  void add(String raw) {
    final name = proposalProjectCostDisplayName(raw.trim());
    if (name.isEmpty ||
        proposalExcludedProjectCostName(name) ||
        !seen.add(name)) {
      return;
    }
    out.add(name);
  }

  for (final name in names) {
    add(name);
  }
  // An explicit admin catalog is authoritative; asset catalog labels are only
  // used when no admin list has been configured.
  if (out.isNotEmpty) return out;
  for (final item in catalog) {
    add(item.name);
  }
  return out.isNotEmpty ? out : kProposalProjectCostItems;
}

/// 协作提案「经营成本」表头。
const kProposalOperatingCostItems = ['差旅成本', '招待费'];

/// 协作提案「税务成本」表头。
const kProposalTaxCostItems = ['增值税及附加（能源）', '增值税及附加（运营商+公共出行）', '印花税', '所得税'];

String proposalProjectCostDisplayName(String name) {
  final text = name.trim();
  if (text == '平台服务费') return '平台交易服务费';
  return text;
}

Set<String> proposalProjectCostNamesOf(String name) {
  final canonical = proposalProjectCostDisplayName(name);
  if (canonical == '平台交易服务费') {
    return {'平台交易服务费', '平台服务费'};
  }
  return {canonical};
}

class ProposalCostItemOption {
  const ProposalCostItemOption({
    required this.code,
    required this.name,
    this.l1 = '',
    this.l2 = '',
    this.category = '',
  });

  final String code;
  final String name;
  final String l1;
  final String l2;
  final String category;

  factory ProposalCostItemOption.fromJson(Object? raw) {
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    return ProposalCostItemOption(
      code: '${map['code'] ?? ''}'.trim(),
      name: '${map['name'] ?? ''}'.trim(),
      l1: '${map['l1'] ?? ''}'.trim(),
      l2: '${map['l2'] ?? ''}'.trim(),
      category: '${map['category'] ?? ''}'.trim(),
    );
  }
}

String proposalCostAmountId(
  String name, [
  List<ProposalCostItemOption> catalog = const [],
]) {
  final aliases = proposalProjectCostNamesOf(name);
  for (final item in catalog) {
    if (aliases.contains(item.name) && item.code.isNotEmpty) return item.code;
  }
  return proposalProjectCostDisplayName(name).isEmpty
      ? name
      : proposalProjectCostDisplayName(name);
}

double proposalCostAmountValue(Object? raw) {
  if (raw is num) return raw.toDouble();
  return double.tryParse('$raw'.trim()) ?? 0;
}

Map<String, double> proposalCostAmountMap(Object? raw) {
  if (raw is! Map) return {};
  final out = <String, double>{};
  for (final entry in raw.entries) {
    final id = '${entry.key}'.trim();
    if (id.isEmpty) continue;
    out[id] = proposalCostAmountValue(entry.value);
  }
  return out;
}

double proposalCostAmountTotal(Object? raw) => proposalCostAmountMap(
  raw,
).values.fold<double>(0, (sum, value) => sum + value);

Map<String, dynamic> proposalSyncCostSelection({
  required Map<String, dynamic> form,
  required List<String> names,
  required List<ProposalCostItemOption> catalog,
  required String namesKey,
  required String codesKey,
  required String amountsKey,
  required String totalKey,
  String settleTermsKey = '',
}) {
  final catalogCodes = {for (final item in catalog) item.code};
  final codes = [
    for (final name in names) proposalCostAmountId(name, catalog),
  ].where(catalogCodes.contains).toList();
  final keep = <String>{
    for (final name in names) ...proposalProjectCostNamesOf(name),
    for (final name in names) proposalCostAmountId(name, catalog),
  };
  final amounts = proposalCostAmountMap(form[amountsKey])
    ..removeWhere((id, _) => !keep.contains(id));
  final next = Map<String, dynamic>.from(form)
    ..[namesKey] = names
    ..[codesKey] = codes
    ..[amountsKey] = {
      for (final entry in amounts.entries) entry.key: entry.value,
    }
    ..[totalKey] = proposalCostAmountTotal(amounts);
  if (settleTermsKey.isNotEmpty) {
    final raw = form[settleTermsKey];
    if (raw is Map) {
      next[settleTermsKey] = {
        for (final entry in raw.entries)
          if (keep.contains('${entry.key}'.trim())) '${entry.key}': entry.value,
      };
    }
  }
  return next;
}

Map<String, ProposalFinanceSettleTerms> proposalCostSettleTermsMap(
  Object? raw,
) {
  if (raw is! Map) return {};
  final out = <String, ProposalFinanceSettleTerms>{};
  for (final entry in raw.entries) {
    final id = '${entry.key}'.trim();
    if (id.isEmpty) continue;
    final rows = proposalCostSettleTermsList(
      {id: entry.value},
      name: id,
      id: id,
    );
    out[id] = rows.isEmpty
        ? ProposalFinanceSettleTerms.fromJson(entry.value)
        : rows.first;
  }
  return out;
}

ProposalFinanceSettleTerms proposalCostSettleTermsOf({
  required Map<String, ProposalFinanceSettleTerms> terms,
  required String name,
  required String id,
}) => terms[id] ?? terms[name] ?? const ProposalFinanceSettleTerms();

List<ProposalFinanceSettleTerms> proposalCostSettleTermsList(
  Object? raw, {
  required String name,
  required String id,
}) {
  if (raw is! Map) return const [];
  Object? value = raw[id];
  value ??= raw[name];
  if (value == null) return const [];
  if (value is List) {
    return [
      for (final item in value)
        if (item is Map) ProposalFinanceSettleTerms.fromJson(item),
    ];
  }
  if (value is Map) {
    final nested = value['settlements'];
    if (nested is List) {
      return [
        for (final item in nested)
          if (item is Map) ProposalFinanceSettleTerms.fromJson(item),
      ];
    }
    return [ProposalFinanceSettleTerms.fromJson(value)];
  }
  return const [];
}

List<String> proposalIntakeNamedCostSettleIssues(
  Map<String, dynamic> form, {
  required String namesKey,
  required String termsKey,
  required String label,
  List<ProposalCostItemOption> catalog = const [],
}) {
  final raw = form[namesKey];
  if (raw is! List) return const [];
  final names = [
    for (final item in raw)
      if ('$item'.trim().isNotEmpty) '$item'.trim(),
  ];
  if (names.isEmpty) return const [];
  final issues = <String>[];
  for (final name in names) {
    final id = proposalCostAmountId(name, catalog);
    final rows = proposalCostSettleTermsList(
      form[termsKey],
      name: name,
      id: id,
    );
    if (rows.isEmpty || rows.any((row) => !row.isProjectCostComplete)) {
      issues.add('$label「$name」请填写结算比例或单价');
    }
    if (rows.any((row) => row.isPromotionFee && !row.promotionPromoterReady)) {
      issues.add('$label「$name」请选择推广商');
    }
  }
  return issues;
}

List<String> proposalIntakeCostItemSettleIssues(
  Map<String, dynamic> form, {
  List<ProposalCostItemOption> catalog = const [],
  List<ProposalCostItemOption> businessCatalog = const [],
}) => proposalIntakeNamedCostSettleIssues(
  form,
  namesKey: 'businessCostItems',
  termsKey: 'businessCostItemSettleTerms',
  label: '业务成本',
  catalog: businessCatalog,
);

class ProposalIntakeOptions {
  const ProposalIntakeOptions({
    required this.sectors,
    required this.proposalTypes,
    required this.products,
    required this.supplies,
    required this.channels,
    this.institutions = const [],
    required this.profitModes,
    this.supplyBrands = const [],
    this.rebateModes = const [],
    this.productTypes = const [],
    required this.platforms,
    required this.outputForms,
    required this.developmentTypes,
    required this.financeInterfaces,
    required this.costItems,
    this.costItemOptions = const [],
    this.businessCostItems = const [],
    this.businessCostItemOptions = const [],
    this.businessCostRules = '',
    this.operatingCostRules = '',
    this.costItemSource = '',
    required this.rollbackOptions,
    this.businessPlatforms = const [],
    this.settleModes = const [],
    this.settleCycles = const [],
    this.unitPriceFormulas = const [],
    this.financeFormulaCatalog,
    required this.ratingS,
    required this.ratingA,
    required this.ratingB,
    required this.minimumScale,
    required this.minimumMargin,
    this.presidentUserIds = const [],
    this.presidents = const [],
  });

  final List<String> sectors;
  final List<String> proposalTypes;
  final List<ProposalLinkedOption> products;
  final List<String> supplies;
  final List<String> channels;
  final List<CatalogRef> institutions;
  final List<String> profitModes;
  final List<String> supplyBrands;
  final List<String> rebateModes;

  /// 后台 `market.productTypes`。空列表时用现金券、满减券、权益。
  final List<ProposalProductType> productTypes;
  final List<ProposalLinkedOption> platforms;
  final List<CatalogRef> businessPlatforms;
  final List<String> outputForms;
  final List<String> developmentTypes;
  final List<ProposalFinanceInterface> financeInterfaces;
  final List<String> costItems;
  final List<ProposalCostItemOption> costItemOptions;
  final List<String> businessCostItems;
  final List<ProposalCostItemOption> businessCostItemOptions;
  final String businessCostRules;
  final String operatingCostRules;
  final String costItemSource;
  final List<String> rollbackOptions;
  final List<String> settleModes;
  final List<String> settleCycles;
  final List<String> unitPriceFormulas;

  /// 财务按公式测算的字典：收入公式（按业务平台分组）、四类成本项与公式、利润公式。
  /// 后端 `finance.formulaCatalog` 下发；没下发时用 [ProposalFinanceFormulaCatalog.fallback]。
  final ProposalFinanceFormulaCatalog? financeFormulaCatalog;

  ProposalFinanceFormulaCatalog get resolvedFinanceFormulaCatalog =>
      financeFormulaCatalog ?? ProposalFinanceFormulaCatalog.fallback;
  final double ratingS;
  final double ratingA;
  final double ratingB;
  final double minimumScale;
  final double minimumMargin;
  final List<int> presidentUserIds;
  final List<ProposalPerson> presidents;

  factory ProposalIntakeOptions.fromJson(Map<String, dynamic> json) {
    final market = _map(json['market']);
    final technology = _map(json['technology']);
    final finance = _map(json['finance']);
    final rules = _map(json['rules']);
    final people = _map(json['people']);
    final presidents = _list(people['presidents'])
        .whereType<Map>()
        .map((item) => ProposalPerson.fromJson(Map<String, dynamic>.from(item)))
        .where((item) => item.userId > 0)
        .toList(growable: false);
    final presidentIds = <int>{
      ..._ints(people['presidentUserIds']),
      ...presidents.map((item) => item.userId),
    };
    return ProposalIntakeOptions(
      sectors: _strings(market['sectors']),
      proposalTypes: _strings(market['proposalTypes']),
      products: _list(market['products'])
          .map(
            (item) => ProposalLinkedOption.fromJson(item, childKey: 'projects'),
          )
          .where((item) => item.value.isNotEmpty)
          .toList(growable: false),
      supplies: _strings(market['supplies']),
      channels: _strings(market['channels']),
      institutions: _catalogChoices(market['institutions']),
      profitModes: _strings(market['profitModes']),
      supplyBrands: _strings(market['supplyBrands']),
      rebateModes: _strings(market['rebateModes']),
      productTypes: proposalIntakeParseProductTypes(market['productTypes']),
      platforms: _list(technology['platforms'])
          .map(
            (item) =>
                ProposalLinkedOption.fromJson(item, childKey: 'capabilities'),
          )
          .where((item) => item.value.isNotEmpty)
          .toList(growable: false),
      businessPlatforms: _catalogChoices(technology['businessPlatforms']),
      outputForms: _strings(technology['outputForms']),
      developmentTypes: _strings(technology['developmentTypes']),
      financeInterfaces: _list(technology['financeInterfaces'])
          .map(ProposalFinanceInterface.fromJson)
          .where((item) => item.key.isNotEmpty && item.label.isNotEmpty)
          .toList(growable: false),
      costItems: _strings(finance['costItems']),
      costItemOptions: _costItemOptions(finance['costItemOptions']),
      businessCostItems: _strings(finance['businessCostItems']),
      businessCostItemOptions: _costItemOptions(
        finance['businessCostItemOptions'],
      ),
      businessCostRules: _nonEmpty(
        finance['businessCostRules'],
        '员工提成等按公司已定规则累计。提案只勾选适用表头，不填发生额。',
      ),
      operatingCostRules: _nonEmpty(
        finance['operatingCostRules'],
        '差旅、小额营销按项目收入的 2% 为阈值：以内直接批，超过另走新流程。提案阶段不填发生额。',
      ),
      costItemSource: '${finance['costItemSource'] ?? ''}'.trim(),
      rollbackOptions: _strings(finance['rollbackOptions']),
      settleModes: _strings(finance['settleModes']),
      settleCycles: _strings(finance['settleCycles']),
      unitPriceFormulas: _strings(finance['unitPriceFormulas']),
      financeFormulaCatalog: finance['formulaCatalog'] is Map
          ? ProposalFinanceFormulaCatalog.fromJson(finance['formulaCatalog'])
          : null,
      // 金额口径为万元。
      ratingS: _number(rules['ratingS'], 5000),
      ratingA: _number(rules['ratingA'], 2000),
      ratingB: _number(rules['ratingB'], 500),
      minimumScale: _number(rules['minimumScale'], 500),
      minimumMargin: _number(rules['minimumMargin'], 4.5),
      presidentUserIds: presidentIds.toList(growable: false),
      presidents: presidents,
    );
  }

  /// 档位比较已改由后端按测算收入计算。这里只保留同一套边界，供配置解析测试使用。
  String ratingFor(double scale) {
    if (scale >= ratingS) return 'S';
    if (scale >= ratingA) return 'A';
    if (scale >= ratingB) return 'B';
    return 'C';
  }

  List<ProposalProductType> get resolvedProductTypes =>
      proposalIntakeResolvedProductTypes(productTypes);

  List<String> get resolvedSettleModes =>
      settleModes.isNotEmpty ? settleModes : kProposalPreSettleModes;

  List<String> get resolvedSettleCycles =>
      settleCycles.isNotEmpty ? settleCycles : kProposalPreSettleCycles;

  List<CatalogRef> get resolvedBusinessPlatforms => businessPlatforms.isNotEmpty
      ? businessPlatforms
      : [
          for (final name in kProposalDefaultBusinessPlatforms)
            CatalogRef(code: name, name: name),
        ];

  List<CatalogRef> get resolvedUnitPriceFormulas {
    final names = unitPriceFormulas.isNotEmpty
        ? unitPriceFormulas
        : kProposalDefaultUnitPriceFormulas;
    return [for (final name in names) CatalogRef(code: name, name: name)];
  }

  List<String> get resolvedProjectCostItems =>
      proposalIntakeProjectCostNameCatalog(
        names: costItems,
        catalog: costItemOptions,
      );

  bool isConfiguredPresident(int userId) =>
      userId > 0 && presidentUserIds.contains(userId);

  String presidentDisplayNames(List<ProposalPerson> directory) {
    if (presidentUserIds.isEmpty) {
      return '';
    }
    return presidentUserIds
        .map((id) {
          for (final person in presidents) {
            if (person.userId == id && person.name.isNotEmpty) {
              return person.name;
            }
          }
          for (final person in directory) {
            if (person.userId == id && person.name.isNotEmpty) {
              return person.name;
            }
          }
          return '用户$id';
        })
        .join('、');
  }
}

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Object?> _list(Object? value) =>
    value is List ? List<Object?>.from(value) : const [];

List<int> _ints(Object? value) {
  final seen = <int>{};
  final out = <int>[];
  for (final item in _list(value)) {
    var id = 0;
    if (item is num) {
      id = item.toInt();
    } else if (item is Map) {
      id =
          (item['userId'] as num?)?.toInt() ??
          (item['id'] as num?)?.toInt() ??
          0;
    } else {
      id = int.tryParse('$item'.trim()) ?? 0;
    }
    if (id > 0 && seen.add(id)) {
      out.add(id);
    }
  }
  return List<int>.unmodifiable(out);
}

List<ProposalCostItemOption> _costItemOptions(Object? value) => _list(value)
    .map(ProposalCostItemOption.fromJson)
    .where((item) => item.code.isNotEmpty && item.name.isNotEmpty)
    .toList(growable: false);

List<String> _strings(Object? value) => _list(value)
    .map((item) => '$item'.trim())
    .where((item) => item.isNotEmpty)
    .toList(growable: false);

List<CatalogRef> _catalogChoices(Object? raw) {
  final out = <CatalogRef>[];
  for (final item in _list(raw)) {
    if (item is String) {
      final parts = item.split('|');
      final name = parts.first.trim();
      final code = parts.length > 1 ? parts[1].trim() : '';
      if (name.isEmpty && code.isEmpty) continue;
      out.add(
        CatalogRef(
          code: code.isEmpty ? name : code,
          name: name.isEmpty ? code : name,
        ),
      );
      continue;
    }
    if (item is! Map) continue;
    final map = Map<String, dynamic>.from(item);
    final name = '${map['label'] ?? map['name'] ?? map['value'] ?? ''}'.trim();
    final code = '${map['code'] ?? map['key'] ?? ''}'.trim();
    if (name.isEmpty && code.isEmpty) continue;
    out.add(
      CatalogRef(
        code: code.isEmpty ? name : code,
        name: name.isEmpty ? code : name,
      ),
    );
  }
  return List<CatalogRef>.unmodifiable(out);
}

String _nonEmpty(Object? value, String fallback) {
  final text = '$value'.trim();
  if (text.isEmpty || text == 'null') return fallback;
  return text;
}

double _number(Object? value, double fallback) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? fallback;

String _contractText(Map<String, dynamic> source, List<String> keys) {
  for (final key in keys) {
    final value = '${source[key] ?? ''}'.trim();
    if (value.isNotEmpty) return value;
  }
  return '';
}

void _putField(Map<String, dynamic> form, String key, String value) {
  form[key] = value.trim();
}

List<String> proposalIntakeContractFillKeys(String prefix) {
  final keys = <String>[
    '${prefix}No',
    '${prefix}Name',
    '${prefix}SignDate',
    '${prefix}OurParty',
    '${prefix}Counterparty',
    '${prefix}ValidPeriod',
    '${prefix}CoreTerms',
  ];
  if (prefix == 'purchase') {
    keys.addAll(const ['supplierPolicy', 'supplyPayer', 'supplyPayAccount']);
  } else {
    keys.addAll(const [
      'channelPolicy',
      'channelPayee',
      'channelReceiveAccount',
      'salesInvoiceType',
      'salesInvoiceFlow',
    ]);
  }
  return keys;
}

/// 票种要落在固定选项上，多份合同时保留第一份非空值，不参与逗号拼接。
const Set<String> kProposalContractSingleValueKeys = {'salesInvoiceType'};

const String kProposalContractFieldJoiner = '，';

/// 已签按选中份数计，未签按上传文件份数计；都没有时，填了编号或名称算 1 份。
int proposalIntakeVisibleContractCount(
  Map<String, dynamic> form,
  String prefix,
) {
  final mode = '${form['${prefix}Mode'] ?? ''}'.trim();
  if (mode != '未签署合同') {
    final selected = proposalIntakeSelectedContractIds(form, prefix).length;
    if (selected > 0) return selected;
  }
  if (mode == '未签署合同') {
    final files = proposalIntakeContractFiles(form, prefix).length;
    if (files > 0) return files;
  }
  final named =
      '${form['${prefix}Name'] ?? ''}'.trim().isNotEmpty ||
      '${form['${prefix}No'] ?? ''}'.trim().isNotEmpty;
  return named ? 1 : 0;
}

int proposalIntakeVisibleContractTotal(Map<String, dynamic> form) =>
    proposalIntakeVisibleContractCount(form, 'purchase') +
    proposalIntakeVisibleContractCount(form, 'sales');

String proposalIntakeJoinContractTexts(Iterable<String> values) {
  final seen = <String>{};
  final parts = <String>[];
  for (final raw in values) {
    final text = raw.trim();
    if (text.isEmpty || !seen.add(text)) continue;
    parts.add(text);
  }
  return parts.join(kProposalContractFieldJoiner);
}

/// 切换已签/未签时清空该合同抓取字段，避免上一份合同内容残留。
Map<String, dynamic> proposalIntakeResetContractFields(String prefix) {
  return <String, dynamic>{
    '${prefix}ContractId': null,
    '${prefix}ContractIds': const <int>[],
    '${prefix}Contracts': const <Map<String, dynamic>>[],
    '${prefix}FileName': '',
    '${prefix}ObjectKey': '',
    '${prefix}FileUrl': '',
    '${prefix}FileSize': null,
    '${prefix}Files': const <Map<String, dynamic>>[],
    for (final key in proposalIntakeContractFillKeys(prefix)) key: '',
  };
}

int _proposalIntakePositiveId(Object? raw) {
  if (raw is num) {
    final id = raw.toInt();
    return id > 0 ? id : 0;
  }
  return int.tryParse('$raw'.trim()) ?? 0;
}

String proposalIntakeContractRefLabel(Map<String, dynamic> ref) {
  final no = '${ref['contractNo'] ?? ''}'.trim();
  final name = '${ref['contractName'] ?? ''}'.trim();
  if (name.isEmpty) return no;
  if (no.isEmpty) return name;
  return '$no · $name';
}

List<int> proposalIntakeSelectedContractIds(
  Map<String, dynamic> form,
  String prefix,
) {
  final ids = <int>[];
  final raw = form['${prefix}ContractIds'];
  if (raw is List) {
    for (final item in raw) {
      final id = _proposalIntakePositiveId(item);
      if (id > 0 && !ids.contains(id)) ids.add(id);
    }
  }
  if (ids.isEmpty) {
    final single = _proposalIntakePositiveId(form['${prefix}ContractId']);
    if (single > 0) ids.add(single);
  }
  return ids;
}

List<Map<String, dynamic>> proposalIntakeSelectedContractRefs(
  Map<String, dynamic> form,
  String prefix,
) {
  final ids = proposalIntakeSelectedContractIds(form, prefix);
  final byId = <int, Map<String, dynamic>>{};
  final raw = form['${prefix}Contracts'];
  if (raw is List) {
    for (final item in raw) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = _proposalIntakePositiveId(map['id']);
      if (id > 0) byId[id] = map;
    }
  }
  if (ids.isEmpty) return const [];
  return [
    for (final id in ids)
      byId[id] ??
          <String, dynamic>{
            'id': id,
            'contractNo':
                id == _proposalIntakePositiveId(form['${prefix}ContractId'])
                ? '${form['${prefix}No'] ?? ''}'.trim()
                : '',
            'contractName':
                id == _proposalIntakePositiveId(form['${prefix}ContractId'])
                ? '${form['${prefix}Name'] ?? ''}'.trim()
                : '',
            'partyB':
                id == _proposalIntakePositiveId(form['${prefix}ContractId'])
                ? '${form['${prefix}Counterparty'] ?? ''}'.trim()
                : '',
          },
  ];
}

Map<String, dynamic> proposalIntakeContractFileMap(Map<dynamic, dynamic> raw) {
  final name = '${raw['fileName'] ?? ''}'.trim();
  final objectKey = '${raw['objectKey'] ?? ''}'.trim();
  final url = '${raw['url'] ?? raw['fileUrl'] ?? ''}'.trim();
  return <String, dynamic>{
    'fileName': name,
    'objectKey': objectKey,
    'url': url,
    'fileUrl': url,
    'sizeBytes': raw['sizeBytes'] ?? raw['fileSize'] ?? raw['size'],
    if (_proposalIntakePositiveId(raw['contractId']) > 0)
      'contractId': _proposalIntakePositiveId(raw['contractId']),
  };
}

bool proposalIntakeContractFileIsEmpty(Map<String, dynamic> file) =>
    '${file['fileName'] ?? ''}'.trim().isEmpty &&
    '${file['objectKey'] ?? ''}'.trim().isEmpty &&
    '${file['url'] ?? file['fileUrl'] ?? ''}'.trim().isEmpty;

List<Map<String, dynamic>> proposalIntakeContractFiles(
  Map<String, dynamic> form,
  String prefix,
) {
  final raw = form['${prefix}Files'];
  if (raw is List) {
    final files = [
      for (final item in raw)
        if (item is Map) proposalIntakeContractFileMap(item),
    ].where((file) => !proposalIntakeContractFileIsEmpty(file)).toList();
    if (files.isNotEmpty) return files;
  }
  final fromRefs = proposalIntakeFilesFromSelectedContractRefs(
    proposalIntakeSelectedContractRefs(form, prefix),
  );
  if (fromRefs.isNotEmpty) return fromRefs;
  final fallback = proposalIntakeContractFileMap({
    'fileName': form['${prefix}FileName'],
    'objectKey': form['${prefix}ObjectKey'],
    'url': form['${prefix}FileUrl'],
    'sizeBytes': form['${prefix}FileSize'],
  });
  if (proposalIntakeContractFileIsEmpty(fallback)) return const [];
  return [fallback];
}

List<Map<String, dynamic>> proposalIntakeFilesFromContractDetail(
  Map<String, dynamic> detail,
) {
  final files = detail['files'];
  if (files is! List || files.isEmpty) return const [];
  final contractId = _proposalIntakePositiveId(detail['id']);
  return [
    for (final item in files)
      if (item is Map)
        proposalIntakeContractFileMap({
          ...item,
          if (contractId > 0) 'contractId': contractId,
        }),
  ].where((file) => !proposalIntakeContractFileIsEmpty(file)).toList();
}

Map<String, String> proposalIntakeRecognizedFieldsFromDetail({
  required String prefix,
  required Map<String, dynamic> detail,
}) {
  final related = detail['proposalRelated'] is Map
      ? Map<String, dynamic>.from(detail['proposalRelated'] as Map)
      : const <String, dynamic>{};
  String pick(List<String> keys) {
    final fromRelated = _contractText(related, keys);
    if (fromRelated.isNotEmpty) return fromRelated;
    return _contractText(detail, keys);
  }

  final registerNo = _contractText(detail, ['contractNo']);
  final values = <String, String>{
    '${prefix}No': registerNo.isNotEmpty ? registerNo : pick(['${prefix}No']),
    '${prefix}Name': pick(['${prefix}Name', 'contractName']),
    '${prefix}SignDate': pick(['${prefix}SignDate', 'signDate']),
    '${prefix}OurParty': pick(['${prefix}OurParty', 'partyA']),
    '${prefix}Counterparty': pick(['${prefix}Counterparty', 'partyB']),
    '${prefix}ValidPeriod': pick(['${prefix}ValidPeriod', 'endDate']),
    '${prefix}CoreTerms': pick(['${prefix}CoreTerms']),
  };
  if (prefix == 'purchase') {
    values['supplierPolicy'] = pick(['supplierPolicy']);
    values['supplyPayer'] = pick(['supplyPayer']);
    values['supplyPayAccount'] = pick(['supplyPayAccount']);
  } else {
    values['channelPolicy'] = pick(['channelPolicy']);
    values['channelPayee'] = pick(['channelPayee']);
    values['channelReceiveAccount'] = pick(['channelReceiveAccount']);
    values['salesInvoiceType'] = pick([
      'salesInvoiceType',
      'invoiceType',
      'invoiceTypes',
    ]);
    values['salesInvoiceFlow'] = pick(['salesInvoiceFlow', 'invoiceFlow']);
  }
  return values;
}

bool proposalIntakeContractRefHasRecognized(Map<String, dynamic> ref) {
  final raw = ref['recognized'];
  if (raw is! Map || raw.isEmpty) return false;
  return raw.values.any((value) => '$value'.trim().isNotEmpty);
}

Map<String, dynamic> proposalIntakeContractRefFromDetail(
  Map<String, dynamic> detail, {
  String prefix = '',
}) {
  final related = detail['proposalRelated'] is Map
      ? Map<String, dynamic>.from(detail['proposalRelated'] as Map)
      : const <String, dynamic>{};
  String pick(List<String> keys) {
    final fromRelated = _contractText(related, keys);
    if (fromRelated.isNotEmpty) return fromRelated;
    return _contractText(detail, keys);
  }

  return <String, dynamic>{
    'id': _proposalIntakePositiveId(detail['id']),
    'contractNo': _contractText(detail, ['contractNo']),
    'contractName': pick(['contractName', 'purchaseName', 'salesName']),
    'partyA': pick(['partyA', 'purchaseOurParty', 'salesOurParty']),
    'partyB': pick(['partyB', 'purchaseCounterparty', 'salesCounterparty']),
    'signDate': pick(['signDate', 'purchaseSignDate', 'salesSignDate']),
    'files': proposalIntakeFilesFromContractDetail(detail),
    if (prefix == 'purchase' || prefix == 'sales')
      'recognized': proposalIntakeRecognizedFieldsFromDetail(
        prefix: prefix,
        detail: detail,
      ),
  };
}

Map<String, dynamic> proposalIntakeSyncContractCollections(
  Map<String, dynamic> form,
  String prefix,
) {
  final next = Map<String, dynamic>.from(form);
  final ids = proposalIntakeSelectedContractIds(next, prefix);
  next['${prefix}ContractIds'] = ids;
  next['${prefix}ContractId'] = ids.isEmpty ? null : ids.first;
  next['${prefix}Contracts'] = proposalIntakeSelectedContractRefs(next, prefix);
  final files = proposalIntakeContractFiles(next, prefix);
  next['${prefix}Files'] = files;
  if (files.isEmpty) {
    next['${prefix}FileName'] = '';
    next['${prefix}ObjectKey'] = '';
    next['${prefix}FileUrl'] = '';
    next['${prefix}FileSize'] = null;
  } else {
    final first = files.first;
    next['${prefix}FileName'] = '${first['fileName'] ?? ''}'.trim();
    next['${prefix}ObjectKey'] = '${first['objectKey'] ?? ''}'.trim();
    next['${prefix}FileUrl'] = '${first['url'] ?? first['fileUrl'] ?? ''}'
        .trim();
    next['${prefix}FileSize'] = first['sizeBytes'];
  }
  return next;
}

Map<String, dynamic> proposalIntakeSetSelectedContracts(
  Map<String, dynamic> form, {
  required String prefix,
  required List<int> ids,
  List<Map<String, dynamic>> refs = const [],
}) {
  final next = Map<String, dynamic>.from(form);
  final unique = <int>[];
  for (final id in ids) {
    if (id > 0 && !unique.contains(id)) unique.add(id);
  }
  next['${prefix}ContractIds'] = unique;
  next['${prefix}ContractId'] = unique.isEmpty ? null : unique.first;
  final byId = <int, Map<String, dynamic>>{
    for (final ref in refs)
      if (_proposalIntakePositiveId(ref['id']) > 0)
        _proposalIntakePositiveId(ref['id']): Map<String, dynamic>.from(ref),
  };
  next['${prefix}Contracts'] = [
    for (final id in unique) byId[id] ?? <String, dynamic>{'id': id},
  ];
  return next;
}

Map<String, dynamic> proposalIntakeSetContractFiles(
  Map<String, dynamic> form, {
  required String prefix,
  required List<Map<String, dynamic>> files,
}) {
  final next = Map<String, dynamic>.from(form);
  final kept = [
    for (final file in files)
      if (!proposalIntakeContractFileIsEmpty(file))
        proposalIntakeContractFileMap(file),
  ];
  next['${prefix}Files'] = kept;
  // 空列表时 proposalIntakeContractFiles 会回退到合同引用的 files 和旧的单文件字段，
  // 不清掉的话刚删除的最后一个文件会被读回来。
  if (kept.isEmpty) {
    next['${prefix}FileName'] = '';
    next['${prefix}ObjectKey'] = '';
    next['${prefix}FileUrl'] = '';
    next['${prefix}FileSize'] = null;
    final refs = next['${prefix}Contracts'];
    if (refs is List) {
      next['${prefix}Contracts'] = [
        for (final ref in refs)
          if (ref is Map)
            (Map<String, dynamic>.from(ref)..remove('files'))
          else
            ref,
      ];
    }
  }
  return proposalIntakeSyncContractCollections(next, prefix);
}

List<Map<String, dynamic>> proposalIntakeFilesOfContractRef(
  Map<String, dynamic> ref,
) {
  final id = _proposalIntakePositiveId(ref['id']);
  final raw = ref['files'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map)
        proposalIntakeContractFileMap({...item, if (id > 0) 'contractId': id}),
  ].where((file) => !proposalIntakeContractFileIsEmpty(file)).toList();
}

List<Map<String, dynamic>> proposalIntakeFilesFromSelectedContractRefs(
  List<Map<String, dynamic>> refs,
) {
  return [for (final ref in refs) ...proposalIntakeFilesOfContractRef(ref)];
}

List<Map<String, dynamic>> _proposalIntakeWithRefFiles({
  required Map<String, dynamic> form,
  required String prefix,
  required List<Map<String, dynamic>> refs,
}) {
  if (refs.isEmpty) return refs;
  final currentFiles = proposalIntakeContractFiles(form, prefix);
  final next = <Map<String, dynamic>>[];
  for (final ref in refs) {
    final copy = Map<String, dynamic>.from(ref);
    final existing = proposalIntakeFilesOfContractRef(copy);
    if (existing.isNotEmpty) {
      copy['files'] = existing;
      next.add(copy);
      continue;
    }
    final id = _proposalIntakePositiveId(copy['id']);
    final owned = [
      for (final file in currentFiles)
        if (id > 0 && _proposalIntakePositiveId(file['contractId']) == id) file,
    ];
    if (owned.isEmpty && next.isEmpty) {
      copy['files'] = [
        for (final file in currentFiles)
          if (_proposalIntakePositiveId(file['contractId']) == 0) file,
      ];
    } else if (owned.isNotEmpty) {
      copy['files'] = owned;
    }
    next.add(copy);
  }
  return next;
}

Map<String, dynamic> proposalIntakeSyncSelectedContractFiles(
  Map<String, dynamic> form, {
  required String prefix,
}) {
  final refs = proposalIntakeSelectedContractRefs(form, prefix);
  final fromRefs = proposalIntakeFilesFromSelectedContractRefs(refs);
  if (fromRefs.isNotEmpty) {
    return proposalIntakeSetContractFiles(
      form,
      prefix: prefix,
      files: fromRefs,
    );
  }
  final remainingIds = proposalIntakeSelectedContractIds(form, prefix);
  final kept = [
    for (final file in proposalIntakeContractFiles(form, prefix))
      if (remainingIds.isEmpty ||
          _proposalIntakePositiveId(file['contractId']) == 0 ||
          remainingIds.contains(_proposalIntakePositiveId(file['contractId'])))
        file,
  ];
  return proposalIntakeSetContractFiles(form, prefix: prefix, files: kept);
}

Map<String, dynamic> proposalIntakeAppendSelectedContract(
  Map<String, dynamic> form, {
  required String prefix,
  required Map<String, dynamic> detail,
}) {
  final id = _proposalIntakePositiveId(detail['id']);
  if (id <= 0) return Map<String, dynamic>.from(form);
  final ids = proposalIntakeSelectedContractIds(form, prefix);
  if (ids.contains(id)) return Map<String, dynamic>.from(form);
  if (ids.isEmpty) {
    return Map<String, dynamic>.from(form)
      ..addAll(proposalIntakePatchFromContract(prefix: prefix, detail: detail));
  }
  final refs = _proposalIntakeWithRefFiles(
    form: form,
    prefix: prefix,
    refs: [
      ...proposalIntakeSelectedContractRefs(form, prefix),
      proposalIntakeContractRefFromDetail(detail, prefix: prefix),
    ],
  );
  final next = proposalIntakeSetSelectedContracts(
    form,
    prefix: prefix,
    ids: [...ids, id],
    refs: refs,
  );
  return proposalIntakeRefreshJoinedContractFields(
    proposalIntakeSyncSelectedContractFiles(next, prefix: prefix),
    prefix: prefix,
  );
}

Map<String, String> _proposalIntakeSnapshotValues(
  Map<String, dynamic> form,
  String prefix,
) {
  final snapshots = form[kProposalContractSnapshotKey];
  if (snapshots is! Map) return const {};
  final raw = snapshots[prefix];
  if (raw is! Map) return const {};
  return <String, String>{
    for (final entry in raw.entries)
      '${entry.key}': '${entry.value ?? ''}'.trim(),
  };
}

Map<String, String> _proposalIntakeRecognizedOf(Map<String, dynamic> ref) {
  final raw = ref['recognized'];
  if (raw is! Map) return const {};
  return <String, String>{
    for (final entry in raw.entries)
      '${entry.key}': '${entry.value ?? ''}'.trim(),
  };
}

List<Map<String, dynamic>> _proposalIntakeBackfillRecognized({
  required String prefix,
  required List<Map<String, dynamic>> refs,
  required Map<String, String> snapshot,
}) {
  final keys = proposalIntakeContractFillKeys(prefix);
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < refs.length; i++) {
    final ref = Map<String, dynamic>.from(refs[i]);
    if (proposalIntakeContractRefHasRecognized(ref)) {
      out.add(ref);
      continue;
    }
    final recognized = <String, String>{for (final key in keys) key: ''};
    if (i == 0 && snapshot.isNotEmpty) {
      for (final key in keys) {
        recognized[key] = (snapshot[key] ?? '').trim();
      }
    }
    void fill(String key, String value) {
      if (recognized[key]!.isNotEmpty) return;
      recognized[key] = value.trim();
    }

    fill('${prefix}No', '${ref['contractNo'] ?? ''}');
    fill('${prefix}Name', '${ref['contractName'] ?? ''}');
    fill('${prefix}OurParty', '${ref['partyA'] ?? ''}');
    fill('${prefix}Counterparty', '${ref['partyB'] ?? ''}');
    fill('${prefix}SignDate', '${ref['signDate'] ?? ''}');
    fill(
      '${prefix}ValidPeriod',
      '${ref['endDate'] ?? ref['validPeriod'] ?? ''}',
    );
    ref['recognized'] = recognized;
    out.add(ref);
  }
  return out;
}

String _proposalIntakeMergeRecognized(
  String key,
  List<Map<String, dynamic>> refs,
) {
  final values = [
    for (final ref in refs) _proposalIntakeRecognizedOf(ref)[key] ?? '',
  ];
  if (kProposalContractSingleValueKeys.contains(key)) {
    for (final value in values) {
      final text = value.trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }
  return proposalIntakeJoinContractTexts(values);
}

/// 按当前选中的合同，把识别字段用中文逗号拼回表单。
/// 和上次带出值不一致的字段视为手改，保留不覆盖。
Map<String, dynamic> proposalIntakeRefreshJoinedContractFields(
  Map<String, dynamic> form, {
  required String prefix,
}) {
  final refs = proposalIntakeSelectedContractRefs(form, prefix);
  if (refs.isEmpty) return Map<String, dynamic>.from(form);
  final snapshot = _proposalIntakeSnapshotValues(form, prefix);
  final hasSnapshot =
      form[kProposalContractSnapshotKey] is Map &&
      (form[kProposalContractSnapshotKey] as Map)[prefix] is Map;
  final enriched = _proposalIntakeBackfillRecognized(
    prefix: prefix,
    refs: refs,
    snapshot: snapshot,
  );
  final next = Map<String, dynamic>.from(form);
  next['${prefix}Contracts'] = enriched;
  final stored = <String, String>{
    for (final key in proposalIntakeContractFillKeys(prefix))
      key: snapshot[key] ?? '',
  };
  final edits = next[kProposalContractEditsKey] is Map
      ? Map<String, dynamic>.from(next[kProposalContractEditsKey] as Map)
      : <String, dynamic>{};
  for (final key in proposalIntakeContractFillKeys(prefix)) {
    final merged = _proposalIntakeMergeRecognized(key, enriched);
    final current = '${form[key] ?? ''}'.trim();
    final previous = hasSnapshot ? (snapshot[key] ?? '').trim() : null;
    final edited = previous != null && current != previous;
    if (edited) {
      stored[key] = previous;
      continue;
    }
    next[key] = merged;
    stored[key] = merged;
    edits.remove(key);
  }
  final snapshots = next[kProposalContractSnapshotKey] is Map
      ? Map<String, dynamic>.from(next[kProposalContractSnapshotKey] as Map)
      : <String, dynamic>{};
  snapshots[prefix] = stored;
  next[kProposalContractSnapshotKey] = snapshots;
  next[kProposalContractEditsKey] = edits;
  return next;
}

bool proposalIntakeContractFieldsChanged(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
  String prefix,
) {
  for (final key in proposalIntakeContractFillKeys(prefix)) {
    if ('${before[key] ?? ''}'.trim() != '${after[key] ?? ''}'.trim()) {
      return true;
    }
  }
  return false;
}

/// 从合同归集详情取出源文件，写入提案表单，供内部 PDF 预览。主文件名取第一份。
Map<String, dynamic> proposalIntakeFilePatchFromContractDetail(
  String prefix,
  Map<String, dynamic> detail,
) {
  final files = proposalIntakeFilesFromContractDetail(detail);
  if (files.isEmpty) {
    return <String, dynamic>{
      '${prefix}FileName': '',
      '${prefix}ObjectKey': '',
      '${prefix}FileUrl': '',
      '${prefix}FileSize': null,
      '${prefix}Files': const <Map<String, dynamic>>[],
    };
  }
  final first = files.first;
  return <String, dynamic>{
    '${prefix}FileName': '${first['fileName'] ?? ''}'.trim(),
    '${prefix}ObjectKey': '${first['objectKey'] ?? ''}'.trim(),
    '${prefix}FileUrl': '${first['url'] ?? first['fileUrl'] ?? ''}'.trim(),
    '${prefix}FileSize': first['sizeBytes'],
    '${prefix}Files': files,
  };
}

/// 把合同归集详情和提案相关字段写入提案表单。
/// 新合同没有的抓取字段会写成空字符串，避免上一份合同的内容残留。
Map<String, dynamic> proposalIntakePatchFromContract({
  required String prefix,
  required Map<String, dynamic> detail,
}) {
  final contractId = _proposalIntakePositiveId(detail['id']);
  final recognized = proposalIntakeRecognizedFieldsFromDetail(
    prefix: prefix,
    detail: detail,
  );
  final patch = <String, dynamic>{
    '${prefix}ContractId': contractId > 0 ? contractId : detail['id'],
    '${prefix}ContractIds': contractId > 0 ? <int>[contractId] : const <int>[],
    '${prefix}Contracts': contractId > 0
        ? <Map<String, dynamic>>[
            proposalIntakeContractRefFromDetail(detail, prefix: prefix),
          ]
        : const <Map<String, dynamic>>[],
  };
  for (final key in proposalIntakeContractFillKeys(prefix)) {
    patch[key] = '';
  }
  // 合同编号必须用合同归集编号；AI 抽到的对方文号不能盖掉所选合同。
  for (final entry in recognized.entries) {
    _putField(patch, entry.key, entry.value);
  }
  patch['${prefix}FileName'] = '';
  patch['${prefix}ObjectKey'] = '';
  patch['${prefix}FileUrl'] = '';
  patch['${prefix}FileSize'] = null;
  patch['${prefix}Files'] = const <Map<String, dynamic>>[];
  patch.addAll(proposalIntakeFilePatchFromContractDetail(prefix, detail));
  return proposalIntakeSyncContractCollections(patch, prefix);
}

const kProposalContractSnapshotKey = 'contractFieldSnapshots';
const kProposalContractEditsKey = 'contractFieldEdits';

/// 只作废指定合同板块复核，不牵连市场、科技、财务等其他板块。
Map<String, dynamic> proposalIntakeClearContractReview(
  Map<String, dynamic> review, {
  required String prefix,
}) {
  final flag = '${prefix}ContractCompleted';
  final contractItems = review['contractItems'] is Map
      ? Map<String, dynamic>.from(review['contractItems'] as Map)
      : <String, dynamic>{};
  contractItems.removeWhere((key, _) => key.startsWith('$prefix.'));
  return Map<String, dynamic>.from(review)
    ..[flag] = false
    ..['contractsCompleted'] = false
    ..['contractItems'] = contractItems;
}

Map<String, String> proposalIntakeContractSnapshotValues(
  String prefix,
  Map<String, dynamic> form,
) {
  return <String, String>{
    for (final key in proposalIntakeContractFillKeys(prefix))
      key: '${form[key] ?? ''}'.trim(),
  };
}

Map<String, dynamic> proposalIntakeRememberContractSnapshot({
  required Map<String, dynamic> form,
  required String prefix,
}) {
  final next = Map<String, dynamic>.from(form);
  final snapshots = next[kProposalContractSnapshotKey] is Map
      ? Map<String, dynamic>.from(next[kProposalContractSnapshotKey] as Map)
      : <String, dynamic>{};
  snapshots[prefix] = proposalIntakeContractSnapshotValues(prefix, next);
  next[kProposalContractSnapshotKey] = snapshots;
  final edits = next[kProposalContractEditsKey] is Map
      ? Map<String, dynamic>.from(next[kProposalContractEditsKey] as Map)
      : <String, dynamic>{};
  for (final key in proposalIntakeContractFillKeys(prefix)) {
    edits.remove(key);
  }
  next[kProposalContractEditsKey] = edits;
  return next;
}

Map<String, dynamic> proposalIntakeConfirmContractEdits(
  Map<String, dynamic> form,
) {
  final snapshots = form[kProposalContractSnapshotKey] is Map
      ? Map<String, dynamic>.from(form[kProposalContractSnapshotKey] as Map)
      : const <String, dynamic>{};
  final edits = <String, dynamic>{};
  for (final prefix in const ['purchase', 'sales']) {
    final raw = snapshots[prefix];
    if (raw is! Map) continue;
    final original = Map<String, dynamic>.from(raw);
    for (final key in proposalIntakeContractFillKeys(prefix)) {
      final before = '${original[key] ?? ''}'.trim();
      final after = '${form[key] ?? ''}'.trim();
      if (before == after) continue;
      edits[key] = <String, String>{'original': before, 'current': after};
    }
  }
  final next = Map<String, dynamic>.from(form);
  next[kProposalContractEditsKey] = edits;
  return next;
}

ProposalContractFieldEdit? proposalIntakeContractEdit(
  Map<String, dynamic> form,
  String key,
) {
  final raw = form[kProposalContractEditsKey];
  if (raw is! Map) return null;
  final item = raw[key];
  if (item is! Map) return null;
  final original = '${item['original'] ?? ''}'.trim();
  final current = '${item['current'] ?? ''}'.trim();
  if (original == current) return null;
  return ProposalContractFieldEdit(
    key: key,
    original: original,
    current: current,
  );
}

class ProposalContractFieldEdit {
  const ProposalContractFieldEdit({
    required this.key,
    required this.original,
    required this.current,
  });

  final String key;
  final String original;
  final String current;
}

const _proposalIntakeAutoFormKeys = <String>{
  'marketOwner2',
  'marketOwner2UserId',
};

/// 仅当用户真正填写了业务内容时才算可以生成草稿。
/// 当前登录人自动带出的市场部负责人二不计入。
bool proposalIntakeHasMeaningfulContent(ProposalIntakeRow row) {
  if (row.title.trim().isNotEmpty) return true;
  return _formHasUserInput(row.form);
}

int proposalIntakeOwnerUserId(Map<String, dynamic> form, String prefix) {
  return int.tryParse('${form['${prefix}UserId'] ?? ''}'.trim()) ?? 0;
}

/// 当前账号是否允许 PATCH 草稿。与后端 UpdateProposalIntake 口径对齐：
/// 填写中为发起人 / 科技填写人 / 财务二 / 查看全部；复核中及复核驳回退回修改中另含市场一；
/// 科技修订仅科技填写人或财务二。旁观打开别人的单不能保存。
bool proposalIntakeCanPatchDraft(
  ProposalIntakeRow row, {
  required int userId,
  bool viewAll = false,
}) {
  if (userId <= 0) return false;
  bool isOwner(String prefix) {
    final id = proposalIntakeOwnerUserId(row.form, prefix);
    return id > 0 && id == userId;
  }

  if (row.techRevisionOpen) {
    return isOwner('technologyOwner') || isOwner('financeOwner2');
  }
  if (proposalIntakeIsPurchase(row.kind) &&
      isOwner('marketOwner1') &&
      row.status != 'pending_president' &&
      row.status != 'done') {
    return true;
  }
  if (row.createdBy == userId) return true;
  if (isOwner('technologyOwner') || isOwner('financeOwner2')) return true;
  if (viewAll) return true;
  final returnedForEdit =
      row.review['reviewRejected'] == true &&
      row.review['presidentRejected'] != true &&
      row.status != 'pending_president' &&
      row.status != 'done';
  return isOwner('marketOwner1') &&
      (row.status == 'reviewing' || returnedForEdit);
}

/// 返回列表时是否自动保存。已完成 / 待最终确认只读，不能再 PATCH 草稿。
/// 非填写人打开他人提案时也不保存，否则后端会拒绝并把人留在详情页。
bool proposalIntakeShouldAutoSaveOnBack(
  ProposalIntakeRow row, {
  required int userId,
  bool viewAll = false,
}) {
  if (!proposalIntakeHasMeaningfulContent(row)) return false;
  if (row.status == 'pending_president') return false;
  if (row.status == 'done' && !row.techRevisionOpen) return false;
  return proposalIntakeCanPatchDraft(row, userId: userId, viewAll: viewAll);
}

bool proposalIntakeIsWriteDeniedMessage(String text) {
  final msg = text.trim();
  if (msg.isEmpty) return false;
  return msg.contains('不是该提案填写人') ||
      msg.contains('无权查看该提案') ||
      msg.contains('无权修改');
}

bool proposalIntakeIsConflictMessage(String text) {
  final msg = text.trim();
  if (msg.isEmpty) return false;
  return msg.contains('已被其他协作者更新') ||
      (msg.contains('协作者') && msg.contains('刷新后重试'));
}

/// 返回列表时这些错误不应把人留在详情页：无权写入、或别人已改出版本。
bool proposalIntakeShouldLeaveDespiteSaveError(String text) {
  return proposalIntakeIsWriteDeniedMessage(text) ||
      proposalIntakeIsConflictMessage(text);
}

/// 自动保存成功后是否提示「已保存草稿」。
bool proposalIntakeShowDraftSavedToast(ProposalIntakeRow row) {
  return row.status == 'draft' ||
      row.status == 'filling' ||
      row.status.trim().isEmpty;
}

bool _formHasUserInput(Map<String, dynamic> form) {
  for (final entry in form.entries) {
    if (_proposalIntakeAutoFormKeys.contains(entry.key)) continue;
    if (_valueHasUserInput(entry.value)) return true;
  }
  return false;
}

bool _valueHasUserInput(Object? value) {
  if (value == null) return false;
  if (value is String) return value.trim().isNotEmpty;
  if (value is bool) return value;
  if (value is num) return true;
  if (value is List) return value.any(_valueHasUserInput);
  if (value is Map) return value.values.any(_valueHasUserInput);
  return true;
}

bool proposalIntakeOwnerFilled(Map<String, dynamic> form, String prefix) {
  return proposalIntakeOwnerDisplayName(form, prefix).isNotEmpty ||
      (int.tryParse('${form['${prefix}UserId'] ?? ''}'.trim()) ?? 0) > 0;
}

String proposalIntakeOwnerDisplayName(
  Map<String, dynamic> form,
  String prefix, {
  List<ProposalPerson> people = const [],
}) {
  final fromForm = '${form[prefix] ?? ''}'.trim();
  if (fromForm.isNotEmpty) return fromForm;
  final id = int.tryParse('${form['${prefix}UserId'] ?? ''}'.trim()) ?? 0;
  if (id <= 0) return '';
  for (final person in people) {
    if (person.userId == id && person.name.trim().isNotEmpty) {
      return person.name.trim();
    }
  }
  return '';
}

String proposalIntakeActionLabel(
  String action, {
  ProposalIntakeRow? row,
  List<ProposalPerson> people = const [],
}) {
  final form = row?.form ?? const <String, dynamic>{};
  String withOwner(String base, String prefix, {String fallback = ''}) {
    if (!proposalIntakeOwnerFilled(form, prefix)) {
      return fallback.isEmpty ? base : fallback;
    }
    final suffix = prefix.endsWith('1')
        ? '负责人一'
        : prefix.endsWith('2')
        ? '负责人二'
        : '';
    final titled = suffix.isEmpty ? base : '$base$suffix';
    final name = proposalIntakeOwnerDisplayName(form, prefix, people: people);
    if (name.isEmpty) return titled;
    return '$titled $name';
  }

  String withReviewer(String prefix, {required String fallback}) {
    final name = proposalIntakeOwnerDisplayName(form, prefix, people: people);
    if (name.isEmpty) return fallback;
    return '待$name复核';
  }

  String withName(String base, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == '未指定') return base;
    return '$base $trimmed';
  }

  String withConfirmSubmit() {
    final name = row?.initiatorDisplayName(people) ?? '';
    if (name.isEmpty || name == '未指定') return '待填写人确认并提交复核';
    return '待$name确认并提交复核';
  }

  return switch (action) {
    'fill' => withName('待填写', row?.initiatorDisplayName(people) ?? ''),
    'fill_tech' => withName('待填写科技', row?.initiatorDisplayName(people) ?? ''),
    'notify_market2' => withConfirmSubmit(),
    'fill_finance_interface' => withOwner('待填写财务技术接口', 'financeOwner2'),
    'start_review' => '待重新提交复核',
    'review_market' => withReviewer('marketOwner1', fallback: '待复核市场部'),
    'review_tech' => withReviewer('technologyOwner', fallback: '待复核科技'),
    'review_finance' => withReviewer('financeOwner2', fallback: '待复核财务'),
    'review_finance_interface' => withReviewer(
      'technologyOwner',
      fallback: '待复核财务技术接口',
    ),
    'review_finance_module' => withReviewer(
      'financeOwner1',
      fallback: '待整板块复核财务',
    ),
    'review_contract' => withReviewer('financeOwner2', fallback: '待审核合同'),
    'submit_president' => '待通知最终人',
    'president_confirm' => withName(
      '待最终确认',
      proposalIntakeOwnerDisplayName(form, 'president', people: people),
    ),
    'start_tech_revision' => '待发起科技变更',
    'revise' => '最终人已驳回请从头填写',
    'revise_module' => '板块已驳回请修改',
    'change_fill' => '待填写变更',
    'change_revise' => '变更已驳回请修改',
    'change_notify_final' => '变更待通知最终人',
    'change_president_confirm' => '变更待最终确认',
    'change_review_market' => '待复核变更（市场部）',
    'change_review_tech' => '待复核变更（科技部）',
    'change_review_finance' => '待逐条复核变更（财务）',
    'change_review_finance_module' => '待确认变更（财务部）',
    'change_review_contract' => '待审核变更（合同）',
    _ => '',
  };
}

bool proposalIntakeFinanceLineItemsReviewed(ProposalIntakeRow row) {
  final keys = proposalIntakeFinanceReviewKeys(row.form);
  if (keys.isEmpty) return false;
  final raw = row.review['financeItems'];
  final items = raw is Map ? raw : const {};
  for (final key in keys) {
    if (key == kProposalSkuSettlementsReviewKey) {
      if (!proposalIntakeSkuSettlementsReviewed(row.review, row.form)) {
        return false;
      }
      continue;
    }
    if (items[key] != true) return false;
  }
  return true;
}

bool proposalIntakeContractsReviewed(ProposalIntakeRow row) {
  bool done(String key) => row.review[key] == true;
  if (proposalIntakeIsPurchase(row.kind)) {
    return done('purchaseContractCompleted');
  }
  return done('purchaseContractCompleted') && done('salesContractCompleted');
}

/// 财务部负责人二是否已完成合同复核；销售提案还要财务逐条勾完。
bool proposalIntakeFinance2ReviewDone(ProposalIntakeRow row) {
  if (proposalIntakeIsPurchase(row.kind)) {
    return proposalIntakeContractsReviewed(row);
  }
  if (row.review['financeCompleted'] == true) return true;
  return proposalIntakeContractsReviewed(row) &&
      proposalIntakeFinanceLineItemsReviewed(row);
}

/// 当前仍待处理、且已经轮到的复核动作。列表文案和审批时间线共用。
List<String> proposalIntakeActiveReviewActions(ProposalIntakeRow row) {
  final stage = row.resolvedStage;
  if (stage != 'reviewing' && stage != 'tech_reviewing') return const [];
  bool done(String key) => row.review[key] == true;
  final purchase = proposalIntakeIsPurchase(row.kind);
  final actions = <String>[];
  if (!done('marketCompleted')) actions.add('review_market');
  if (!done('technologyCompleted')) actions.add('review_tech');
  if (stage == 'tech_reviewing') return actions;
  if (purchase) {
    if (!proposalIntakeFinance2ReviewDone(row)) {
      actions.add('review_contract');
    }
    return actions;
  }
  if (!proposalIntakeFinance2ReviewDone(row)) {
    actions.add('review_finance');
  } else if (!done('financeCompleted')) {
    actions.add('review_finance_module');
  }
  return actions;
}

/// 财务这条待办对应的复核已经完成。采购提案财务板块本身不复核，合同勾上即算完成。
bool proposalIntakeFinanceActionClosed(ProposalIntakeRow row, String action) {
  switch (action) {
    case 'review_contract':
    case 'change_review_contract':
      return proposalIntakeContractsReviewed(row);
    case 'review_finance':
    case 'change_review_finance':
      return proposalIntakeFinance2ReviewDone(row);
    case 'review_finance_module':
    case 'change_review_finance_module':
      if (proposalIntakeIsPurchase(row.kind)) return true;
      return row.review['financeCompleted'] == true;
    default:
      return false;
  }
}

bool _proposalOwnerIs(ProposalIntakeRow row, int userId, String prefix) {
  final id = proposalIntakeOwnerUserId(row.form, prefix);
  return id > 0 && id == userId;
}

/// 当前用户在这张提案上还没做完的动作。财务复核完成后不再算他的待办。
List<String> proposalIntakeOwedActions(ProposalIntakeRow row, int userId) {
  if (userId <= 0) return const [];
  final stage = row.resolvedStage;
  if (stage != 'reviewing' && stage != 'tech_reviewing') {
    final action = row.myAction.trim();
    if (action.isEmpty || proposalIntakeFinanceActionClosed(row, action)) {
      return const [];
    }
    return [action];
  }
  bool done(String key) => row.review[key] == true;
  final purchase = proposalIntakeIsPurchase(row.kind);
  final techOwner = proposalIntakeOwnerUserId(row.form, 'technologyOwner');
  final out = <String>[];
  if (!done('marketCompleted') &&
      _proposalOwnerIs(row, userId, 'marketOwner1')) {
    out.add('review_market');
  }
  if (!done('technologyCompleted') &&
      ((techOwner > 0 && techOwner == userId) ||
          (techOwner <= 0 && row.createdBy == userId))) {
    out.add('review_tech');
  }
  if (stage == 'tech_reviewing') return out;
  if (purchase) {
    if (!proposalIntakeFinance2ReviewDone(row) &&
        _proposalOwnerIs(row, userId, 'financeOwner2')) {
      out.add('review_contract');
    }
    return out;
  }
  if (!proposalIntakeFinance2ReviewDone(row) &&
      _proposalOwnerIs(row, userId, 'financeOwner2')) {
    out.add('review_finance');
  } else if (!done('financeCompleted') &&
      proposalIntakeFinance2ReviewDone(row) &&
      _proposalOwnerIs(row, userId, 'financeOwner1')) {
    out.add('review_finance_module');
  }
  return out;
}

/// 待我处理：财务复核已经完成的人不再看到这张单；市场、科技还没过的人继续看到。
bool proposalIntakeStillActionableFor(ProposalIntakeRow row, int userId) {
  if (userId <= 0) return true;
  if (proposalIntakeOwedActions(row, userId).isNotEmpty) return true;
  final change = row.change?.myAction.trim() ?? '';
  if (change.isNotEmpty && !proposalIntakeFinanceActionClosed(row, change)) {
    return true;
  }
  final action = row.myAction.trim();
  if (action.isEmpty || proposalIntakeFinanceActionClosed(row, action)) {
    return false;
  }
  return true;
}

/// 列表上给所有人看的待复核对象：有姓名则「待某某复核」，否则保留短状态。
List<String> proposalIntakePendingReviewLabels(
  ProposalIntakeRow row, {
  List<ProposalPerson> people = const [],
}) {
  return [
    for (final action in proposalIntakeActiveReviewActions(row))
      proposalIntakeActionLabel(action, row: row, people: people),
  ].where((item) => item.isNotEmpty).toList(growable: false);
}

String proposalIntakeListActionText(
  ProposalIntakeRow row, {
  List<ProposalPerson> people = const [],
}) {
  final pending = proposalIntakePendingReviewLabels(row, people: people);
  final mine = proposalIntakeActionLabel(
    row.myAction,
    row: row,
    people: people,
  );
  final labels = <String>[
    ...pending,
    if (mine.isNotEmpty && !pending.contains(mine)) mine,
  ];
  return labels.join('  ·  ');
}

const kProposalTechnologyReviewFields = <String>[
  'technologyPlatform',
  'outputForms',
  'syncSourceRef',
  'channelRef',
  'developmentTypes',
  'hasRdCost',
  'rdAmount',
  'deliveryDate',
  'financeInterfaces',
];

const kProposalSkuProductsReviewKey = 'skuProducts';
const kProposalSkuSettlementsReviewKey = 'skuSettlements';

const kProposalTechnologyReviewLabels = <String, String>{
  'technologyPlatform': 'τ-标签一',
  'outputForms': '能力输出/输入形式',
  'syncSourceRef': '业务平台',
  'channelRef': '渠道',
  'developmentTypes': '研发类型',
  'hasRdCost': '是否涉及研发费用',
  'rdAmount': '研发费用金额',
  'deliveryDate': '交付时间',
  'financeInterfaces': '财务技术接口',
  kProposalSkuProductsReviewKey: '业务平台产品',
};

/// 与后端 proposalIntakeTechnologyItemAliases 对齐：旧单按单个产品复核过的键也算数。
List<String> _proposalTechnologyItemAliases(String key) {
  if (key.startsWith('sku:')) {
    final id = key.substring(4);
    return [
      key,
      'skuDetails:$id',
      'channelSku:$id',
      'channelSkus:$id',
      'product:$id',
      id,
    ];
  }
  if (key.startsWith('child:')) {
    final id = key.substring(6);
    return [key, 'childProducts:$id', 'childProduct:$id', 'product:$id', id];
  }
  return [key];
}

/// 这一侧还有没改完的单条驳回。负责人已经退回这条，卡住计时不再算在他们头上。
bool proposalIntakeHasOpenItemReject(
  Map<String, dynamic> review,
  String prefix,
) {
  final raw = review['itemRejectComments'];
  if (raw is! Map) return false;
  for (final entry in raw.entries) {
    final section = '${entry.key}'.trim();
    final comment = '${entry.value ?? ''}'.trim();
    if (!section.startsWith(prefix) || comment.isEmpty) continue;
    if (_proposalItemRejectCleared(review, section)) continue;
    return true;
  }
  return false;
}

bool _proposalItemRejectCleared(Map<String, dynamic> review, String section) {
  final (mapKey, itemKey) = switch (section) {
    _ when section.startsWith('technologyItem:') => (
      'technologyItems',
      section.substring('technologyItem:'.length),
    ),
    _ when section.startsWith('financeItem:') => (
      'financeItems',
      section.substring('financeItem:'.length),
    ),
    _ when section.startsWith('contractItem:') => (
      'contractItems',
      section.substring('contractItem:'.length),
    ),
    _ => ('', ''),
  };
  if (mapKey.isEmpty || itemKey.isEmpty) return false;
  final items = review[mapKey];
  return items is Map && items[itemKey] == true;
}

/// 与后端 proposalIntakeTechnologyItemSatisfied / proposalIntakeSkuProductsReviewed 对齐。
bool proposalIntakeTechnologyItemReviewed(
  Map<String, dynamic> review,
  String key, {
  Map<String, dynamic>? form,
}) {
  final raw = review['technologyItems'];
  final items = raw is Map ? raw : const {};
  bool satisfied(String canonical) =>
      _proposalTechnologyItemAliases(canonical).any((k) => items[k] == true);
  if (satisfied(key)) return true;
  if (key != kProposalSkuProductsReviewKey || form == null) return false;
  final productKeys = <String>[
    for (final sku in proposalIntakeSkuDetails(form))
      if (sku.id.trim().isNotEmpty) 'sku:${sku.id.trim()}',
    for (final child in proposalIntakeChildProducts(form))
      if (child.id.trim().isNotEmpty) 'child:${child.id.trim()}',
  ];
  return productKeys.isNotEmpty && productKeys.every(satisfied);
}

List<String> proposalIntakeTechnologyReviewGaps(
  Map<String, dynamic> review, {
  Map<String, dynamic>? form,
  bool purchase = false,
}) {
  final keys = form == null
      ? proposalIntakeTechnologyReviewFields(purchase: purchase)
      : proposalIntakeTechnologyReviewItemKeys(form, purchase: purchase);
  String labelOf(String key) {
    if (key.startsWith(kProposalChildTechReviewPrefix)) {
      final field = key.substring(kProposalChildTechReviewPrefix.length);
      return '$kProposalChildProductLabel${kProposalTechnologyReviewLabels[field] ?? field}';
    }
    return kProposalTechnologyReviewLabels[key] ?? key;
  }

  return [
    for (final key in keys)
      if (!proposalIntakeTechnologyItemReviewed(review, key, form: form))
        labelOf(key),
  ];
}

enum ProposalIntakeNavSection { toc, market, tech, finance, flow }

ProposalIntakeNavSection? proposalIntakeNavSectionForAction(String action) {
  return switch (action) {
    'fill' ||
    'revise' ||
    'revise_module' ||
    'start_review' ||
    'review_market' => ProposalIntakeNavSection.market,
    'fill_tech' ||
    'notify_market2' ||
    'fill_finance_interface' ||
    'review_tech' ||
    'review_finance_interface' ||
    'start_tech_revision' => ProposalIntakeNavSection.tech,
    'review_finance' ||
    'review_finance_module' ||
    'review_contract' => ProposalIntakeNavSection.finance,
    _ => null,
  };
}

String proposalIntakeNavSectionLabel(ProposalIntakeNavSection section) {
  return switch (section) {
    ProposalIntakeNavSection.toc => '目录',
    ProposalIntakeNavSection.market => '市场部',
    ProposalIntakeNavSection.tech => '科技部',
    ProposalIntakeNavSection.finance => '财务部',
    ProposalIntakeNavSection.flow => '四流',
  };
}

/// 定位条右上角勾：该板块内容对应的复核都已完成。
bool proposalIntakeNavSectionComplete({
  required ProposalIntakeRow row,
  required ProposalIntakeNavSection section,
}) {
  bool flag(String key) => row.review[key] == true;
  final purchase = proposalIntakeIsPurchase(row.kind);
  final market = flag('marketCompleted');
  final tech = flag('technologyCompleted');
  final finance = purchase
      ? flag('purchaseContractCompleted')
      : flag('financeCompleted');
  return switch (section) {
    ProposalIntakeNavSection.toc => market && tech && (purchase || finance),
    ProposalIntakeNavSection.market => market,
    ProposalIntakeNavSection.tech => tech,
    ProposalIntakeNavSection.finance => finance,
    ProposalIntakeNavSection.flow => !purchase && tech && finance,
  };
}

bool proposalIntakeActionIsModuleReview(String action) {
  return action == 'review_market' || action == 'review_finance_module';
}

bool proposalIntakeAwaitingModuleConfirm(
  String action,
  Map<String, dynamic> review, {
  Map<String, dynamic>? form,
  bool purchase = false,
}) {
  return action == 'review_tech' &&
      review['technologyCompleted'] != true &&
      proposalIntakeTechnologyReviewGaps(
        review,
        form: form,
        purchase: purchase,
      ).isEmpty;
}

bool proposalIntakeActionIsWrite(String action) {
  return action == 'fill' ||
      action == 'fill_tech' ||
      action == 'fill_finance_interface' ||
      action == 'revise' ||
      action == 'revise_module' ||
      action == 'start_tech_revision';
}

/// 定位条待办角标：当前该去这个板块填还是核。
String proposalIntakeNavTodoBadge(String action) {
  if (proposalIntakeActionIsWrite(action)) return '填';
  if (action.startsWith('review')) return '核';
  if (action == 'submit_president' ||
      action == 'president_confirm' ||
      action == 'start_review' ||
      action == 'notify_market2') {
    return '办';
  }
  return '';
}

String proposalIntakeSectionTaskCue(String action) {
  if (proposalIntakeActionIsWrite(action)) return '请在本板块填写';
  if (action.startsWith('review')) return '请在本板块复核';
  if (action == 'submit_president' || action == 'president_confirm') {
    return '请到页面底部确认';
  }
  if (action == 'start_review') return '请修改后重新提交复核';
  if (action == 'notify_market2') return '请财务填完后提交复核';
  return '';
}

int proposalIntakeTaskRemainingCount(
  String action,
  Map<String, dynamic> review, {
  Map<String, dynamic>? form,
  bool purchase = false,
}) {
  if (action == 'review_tech') {
    return proposalIntakeTechnologyReviewGaps(
      review,
      form: form,
      purchase: purchase,
    ).length;
  }
  if (action == 'review_finance' && form != null) {
    final raw = review['financeItems'];
    final items = raw is Map ? raw : const {};
    var left = 0;
    for (final key in proposalIntakeFinanceReviewKeys(form)) {
      if (key == kProposalSkuSettlementsReviewKey) {
        if (!proposalIntakeSkuSettlementsReviewed(review, form)) left++;
        continue;
      }
      if (items[key] != true) left++;
    }
    return left;
  }
  return 0;
}

String proposalIntakeTaskBannerTitle(
  String action, {
  bool awaitingModuleConfirm = false,
}) {
  if (awaitingModuleConfirm && action == 'review_tech') {
    return '逐条已完成，请确认科技部板块';
  }
  return switch (action) {
    'fill' => '待你填写市场、科技与产品',
    'fill_tech' => '待你填写科技与产品',
    'notify_market2' => '待你提交复核',
    'fill_finance_interface' => '待你填写财务技术接口',
    'revise' => '最终人已驳回，请从头填写',
    'revise_module' => '板块已驳回，请修改后重新提交复核',
    'start_review' => '待你重新提交复核',
    'start_tech_revision' => '可发起科技变更',
    'submit_president' => '各环节已复核完成，请通知最终人',
    'review_market' => '待你整板块复核市场部',
    'review_finance_module' => '待你整板块复核财务部',
    'review_tech' => '待你逐条复核科技部',
    'review_finance' => '待你逐条复核财务部',
    'review_finance_interface' => '待你逐条复核财务技术接口',
    'review_contract' => '待你复核合同',
    'president_confirm' => '待你最终确认',
    'change_fill' => '待你填写提案变更',
    'change_revise' => '提案变更已驳回，请修改',
    'change_notify_final' => '提案变更已复核完，请通知最终人',
    'change_president_confirm' => '待你最终确认提案变更',
    'change_review_market' => '待你复核提案变更（市场部）',
    'change_review_tech' => '待你复核提案变更（科技部）',
    'change_review_finance' => '待你逐条复核提案变更（财务）',
    'change_review_finance_module' => '待你确认提案变更（财务部）',
    'change_review_contract' => '待你审核提案变更（合同）',
    _ => '',
  };
}

String proposalIntakeTaskBannerBody(
  String action, {
  bool awaitingModuleConfirm = false,
}) {
  if (awaitingModuleConfirm && action == 'review_tech') {
    return '字段旁的「已复核」还不算过。请到科技部最底部点「确认本板块通过」。点保存不会结束复核。';
  }
  if (action == 'review_finance_module') {
    return '核对业务成本与财务测算后，到本板块最底部点「整个板块复核通过」。也可直接整板块驳回。';
  }
  if (proposalIntakeActionIsModuleReview(action)) {
    return '看完内容后，到本板块最底部点「整个板块复核通过」。也可直接整板块驳回。';
  }
  return switch (action) {
    'review_tech' =>
      '到各字段旁和「业务平台产品」点「点此复核」，财务技术接口也算科技一条。再到科技部最底部确认本板块，确认前会检查遗漏。也可直接整板块驳回。',
    'review_finance' => '到各费用字段旁点复核。也可直接整板块驳回。',
    'review_finance_interface' => '到财务技术接口处点复核。',
    'review_contract' => '到合同处点复核。也可直接整板块驳回。',
    'president_confirm' => '审批进度和其他人看到的一样。看完各板块后，到页面底部点「确认通过」或「驳回」。',
    'fill' => '先填市场部、科技与产品，并在财务部填好产品结算。填完后点右上角「通知财务填写」。定位条带「填」的就是当前板块。',
    'fill_tech' => '到科技部填写平台、能力和产品。财务技术接口由财务部负责人二填写。定位条带「填」的就是当前板块。',
    'notify_market2' => '等财务部负责人二填完财务技术接口后，点右上角「确认并提交复核」。',
    'fill_finance_interface' =>
      '到科技部勾选财务技术接口。产品结算已由填写人填好，可到财务部核对。定位条带「填」的就是当前板块。',
    'revise' => '最终人驳回后流程从头开始。改完后重新通知财务填写。',
    'revise_module' => '按驳回意见改对应板块，改完后点右上角重新提交复核。',
    'start_review' => '内容改完后点右上角重新提交复核。',
    'start_tech_revision' => '如需改科技内容，点右上角发起科技变更。',
    'submit_president' => '各板块已复核完。到页面底部通知最终人。',
    'change_fill' || 'change_revise' => '打开变更后修改内容。审核通过前，现在生效的版本不变。',
    'change_notify_final' => '打开变更，通知最终人。',
    'change_president_confirm' => '打开变更，对照新旧内容后确认或驳回。',
    'change_review_market' ||
    'change_review_tech' ||
    'change_review_finance' ||
    'change_review_finance_module' ||
    'change_review_contract' => '打开变更，只看这次改动的内容，通过或驳回。',
    _ => '',
  };
}

String proposalIntakeNavJumpLabel(
  String action, {
  bool awaitingModuleConfirm = false,
}) {
  if (action.startsWith('change_')) return '打开变更';
  if (awaitingModuleConfirm ||
      proposalIntakeActionIsModuleReview(action) ||
      action == 'president_confirm' ||
      action == 'submit_president') {
    return '去底部确认';
  }
  final section = proposalIntakeNavSectionForAction(action);
  if (section == null) return '';
  final name = proposalIntakeNavSectionLabel(section);
  if (action.startsWith('review') || action == 'review_contract') {
    return '去$name复核';
  }
  if (action == 'fill' ||
      action == 'fill_tech' ||
      action == 'fill_finance_interface' ||
      action == 'revise' ||
      action == 'revise_module') {
    return '去$name填写';
  }
  if (action == 'start_tech_revision') return '去$name变更';
  if (action == 'start_review') return '去$name';
  return '去$name';
}

enum ProposalIntakeProgressState { pending, current, done, rejected }

class ProposalIntakeProgressStep {
  const ProposalIntakeProgressStep({
    required this.id,
    required this.title,
    required this.state,
    this.role = '',
    this.name = '',
    this.action = '',
    this.statusText = '',
    this.time = '',
    this.since,
    this.doneAt,
  });

  final String id;
  final String title;
  final String role;
  final String name;
  final String action;
  final String statusText;
  final String time;
  final ProposalIntakeProgressState state;

  /// 这一环从什么时候开始等（进行中 / 被驳回时有值），用来算「卡了多久」。
  final DateTime? since;

  /// 这一环完成的时间。
  final DateTime? doneAt;

  /// 进行中 / 驳回的节点已经等了多久。
  Duration? waited([DateTime? now]) {
    final start = since;
    if (start == null) return null;
    if (state != ProposalIntakeProgressState.current &&
        state != ProposalIntakeProgressState.rejected) {
      return null;
    }
    final diff = (now ?? DateTime.now()).difference(start.toLocal());
    return diff.isNegative ? Duration.zero : diff;
  }

  ProposalIntakeProgressStep copyWith({String? statusText, String? time}) =>
      ProposalIntakeProgressStep(
        id: id,
        title: title,
        role: role,
        name: name,
        action: action,
        statusText: statusText ?? this.statusText,
        time: time ?? this.time,
        state: state,
        since: since,
        doneAt: doneAt,
      );
}

/// 「卡了多久」：不足 1 小时写分钟，不足 1 天写小时，否则「X 天 Y 小时」。
String proposalIntakeWaitedText(Duration? waited) {
  if (waited == null) return '';
  if (waited.inMinutes < 60)
    return '${waited.inMinutes < 1 ? 1 : waited.inMinutes} 分钟';
  if (waited.inHours < 24) return '${waited.inHours} 小时';
  final hours = waited.inHours % 24;
  return hours == 0 ? '${waited.inDays} 天' : '${waited.inDays} 天 $hours 小时';
}

int proposalIntakeStageRank(String stage) {
  return switch (stage) {
    'filling' || 'draft' => 0,
    'awaiting_tech' || 'tech_revising' => 1,
    'awaiting_start_review' => 2,
    'reviewing' || 'tech_reviewing' => 3,
    'awaiting_submit' => 4,
    'pending_president' => 5,
    'done' => 6,
    _ => 0,
  };
}

String formatProposalIntakeProgressTime(String raw) {
  final parsed = parseProposalIntakeInstant(raw);
  if (parsed == null) return '';
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.month)}.${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

String proposalIntakeProgressHeadline(List<ProposalIntakeProgressStep> steps) {
  final current = [
    for (final step in steps)
      if (step.state == ProposalIntakeProgressState.current) step,
  ];
  if (current.isEmpty) {
    if (steps.any(
      (item) =>
          item.id == 'end' && item.state == ProposalIntakeProgressState.done,
    )) {
      return '已完成';
    }
    return '';
  }
  return current
      .map((step) {
        final who = [
          if (step.role.isNotEmpty) step.role,
          if (step.name.isNotEmpty) step.name,
        ].join(' ');
        final action = step.action.trim();
        if (who.isNotEmpty && action.isNotEmpty) {
          return '当前应由 $who · $action';
        }
        if (who.isNotEmpty) return '当前应由 $who';
        if (action.isNotEmpty) return '当前应$action';
        return step.title;
      })
      .join('、');
}

List<ProposalIntakeProgressStep> proposalIntakeProgressSteps({
  required ProposalIntakeRow row,
  List<ProposalPerson> people = const [],
  ProposalIntakeOptions? options,
}) {
  final stage = row.resolvedStage;
  final rank = proposalIntakeStageRank(stage);
  final purchase = proposalIntakeIsPurchase(row.kind);
  final review = row.review;
  bool flag(String key) => review[key] == true;
  final presidentRejected = flag('presidentRejected');
  final reviewRejected = flag('reviewRejected') && !presidentRejected;
  final rejectSection = '${review['reviewRejectSection'] ?? ''}'.trim();
  final anyReviewDone = [
    'marketCompleted',
    'technologyCompleted',
    'financeInterfaceCompleted',
    'financeCompleted',
    'purchaseContractCompleted',
    'salesContractCompleted',
  ].any(flag);
  final inTechFill = stage == 'awaiting_tech' || stage == 'tech_revising';
  final inStartReview = stage == 'awaiting_start_review';
  final inReview = stage == 'reviewing' || stage == 'tech_reviewing';
  final inTechReview = stage == 'tech_reviewing';
  final inNotify = stage == 'awaiting_submit';
  final inPresident = stage == 'pending_president';
  final finished = stage == 'done';
  final leftFilling = rank == 0;
  final crossedTech = rank >= 1 || reviewRejected || anyReviewDone;
  final initiator = row.initiatorDisplayName(people);
  final initiatorName = initiator.trim().isEmpty ? '未指定' : initiator;
  final createdAt = formatProposalIntakeProgressTime(row.createdAt);
  final handoffAt = formatProposalIntakeProgressTime(
    '${review['lastHandoffAt'] ?? ''}',
  );
  final reviewedAt = formatProposalIntakeProgressTime(
    '${review['lastReviewedAt'] ?? ''}',
  );
  final decidedAt = formatProposalIntakeProgressTime(
    '${review['presidentDecidedAt'] ?? ''}',
  );

  // 卡点计时：后端在每次写复核状态时记 completedAt[节点] 和 stageEnteredAt。
  DateTime? at(Object? raw) => parseProposalIntakeInstant('${raw ?? ''}');
  final completedAt = review['completedAt'] is Map
      ? Map<String, dynamic>.from(review['completedAt'] as Map)
      : const <String, dynamic>{};
  DateTime? doneOf(String flag) => at(completedAt[flag]);
  DateTime? latest(Iterable<DateTime?> values) {
    DateTime? out;
    for (final value in values) {
      if (value == null) continue;
      if (out == null || value.isAfter(out)) out = value;
    }
    return out;
  }

  final stageSince =
      at(review['stageEnteredAt']) ??
      at(review['lastHandoffAt']) ??
      at(review['lastReviewedAt']) ??
      at(row.createdAt);
  final rejectedSince = at(review['rejectedAt']) ?? stageSince;
  final contractDoneAt = latest([
    doneOf('purchaseContractCompleted'),
    doneOf('salesContractCompleted'),
    doneOf('contractsCompleted'),
  ]);
  final handoffDoneAt = at(review['lastHandoffAt']);

  String ownerName(String prefix) {
    final name = proposalIntakeOwnerDisplayName(
      row.form,
      prefix,
      people: people,
    ).trim();
    return name.isEmpty ? '未指定' : name;
  }

  String namedOrUnspecified(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == '未指定') return '未指定';
    return trimmed;
  }

  String currentActionStatus({
    required String name,
    required String role,
    required bool review,
    required bool submit,
  }) {
    final person = namedOrUnspecified(name);
    if (person == '未指定') return '请先在表单选择$role';
    if (review) return '请 $person 点击复核';
    if (submit) return '请点右上角按钮';
    return '请填写';
  }

  String presidentName() {
    final fromForm = proposalIntakeOwnerDisplayName(
      row.form,
      'president',
      people: people,
    ).trim();
    final configured = options?.presidentDisplayNames(people).trim() ?? '';
    if (fromForm.isNotEmpty && fromForm != '未指定') {
      if (configured.isNotEmpty && !fromForm.contains(configured)) {
        return '$fromForm、$configured';
      }
      return fromForm;
    }
    return configured.isEmpty ? '未指定' : configured;
  }

  String statusOf(ProposalIntakeProgressState state, {String done = '已通过'}) {
    return switch (state) {
      ProposalIntakeProgressState.pending => '未开始',
      ProposalIntakeProgressState.current => '进行中',
      ProposalIntakeProgressState.done => done,
      ProposalIntakeProgressState.rejected => '已驳回',
    };
  }

  String timeOf(
    ProposalIntakeProgressState state, {
    String done = '',
    String current = '',
  }) {
    if (state == ProposalIntakeProgressState.pending) return '';
    if (state == ProposalIntakeProgressState.current) {
      return current.isNotEmpty ? current : '当前';
    }
    if (done.isNotEmpty) return done;
    if (current.isNotEmpty) return current;
    return '';
  }

  ProposalIntakeProgressStep person({
    required String id,
    required String role,
    required String name,
    required String action,
    required ProposalIntakeProgressState state,
    String doneStatus = '已通过',
    String time = '',
    String currentTime = '',
    String? title,
    String? statusText,
    DateTime? since,
    DateTime? doneAt,
    bool holdClock = false,
  }) {
    final resolvedName = name.trim().isEmpty ? '未指定' : name.trim();
    final resolvedStatus =
        statusText ??
        (state == ProposalIntakeProgressState.current
            ? currentActionStatus(
                name: resolvedName,
                role: role,
                review:
                    id.startsWith('review_') ||
                    id == 'president' ||
                    id == 'review_finance_module',
                submit: id == 'start_review' || id == 'notify_president',
              )
            : statusOf(state, done: doneStatus));
    return ProposalIntakeProgressStep(
      id: id,
      title: title ?? '$role $resolvedName',
      role: role,
      name: resolvedName,
      action: action,
      statusText: resolvedStatus,
      time: timeOf(state, done: time, current: currentTime),
      state: state,
      since: switch (state) {
        ProposalIntakeProgressState.current => since ?? stageSince,
        // 单条驳回只说明这条已经退回，不再从阶段起点继续给这个人计「卡了多久」。
        ProposalIntakeProgressState.rejected =>
          holdClock ? null : rejectedSince,
        _ => null,
      },
      doneAt: state == ProposalIntakeProgressState.done ? doneAt : null,
    );
  }

  ProposalIntakeProgressState fillState({required bool current}) {
    if (current) return ProposalIntakeProgressState.current;
    if (crossedTech) return ProposalIntakeProgressState.done;
    return ProposalIntakeProgressState.pending;
  }

  ProposalIntakeProgressState startReviewState() {
    if (inStartReview) return ProposalIntakeProgressState.current;
    if (presidentRejected && leftFilling) {
      return ProposalIntakeProgressState.pending;
    }
    if (rank >= 3 || reviewRejected || finished || inNotify || inPresident) {
      return ProposalIntakeProgressState.done;
    }
    return ProposalIntakeProgressState.pending;
  }

  ProposalIntakeProgressState reviewerState(
    String flagKey, {
    bool techRound = false,
    bool rejected = false,
    bool completed = false,
    bool active = true,
  }) {
    if (rejected || (reviewRejected && rejectSection == flagKey)) {
      return ProposalIntakeProgressState.rejected;
    }
    if (completed || flag(flagKey)) return ProposalIntakeProgressState.done;
    if (inReview) {
      if ((inTechReview && !techRound) || !active) {
        return ProposalIntakeProgressState.pending;
      }
      return ProposalIntakeProgressState.current;
    }
    if (rank >= 4) return ProposalIntakeProgressState.done;
    return ProposalIntakeProgressState.pending;
  }

  ProposalIntakeProgressState notifyState() {
    if (inNotify) return ProposalIntakeProgressState.current;
    if (inPresident || finished) return ProposalIntakeProgressState.done;
    return ProposalIntakeProgressState.pending;
  }

  ProposalIntakeProgressState presidentState() {
    if (presidentRejected) return ProposalIntakeProgressState.rejected;
    if (inPresident) return ProposalIntakeProgressState.current;
    if (finished) return ProposalIntakeProgressState.done;
    return ProposalIntakeProgressState.pending;
  }

  final initiateState = finished || !leftFilling
      ? ProposalIntakeProgressState.done
      : ProposalIntakeProgressState.current;
  final finance2Done = proposalIntakeFinance2ReviewDone(row);
  // 填写人重新提交后 reviewRejected 会清掉，但驳回段落和单条意见可能还在。
  // 那些只在退回修改期间表示「财务已驳回」；回到复核后应重新变成待复核。
  final handbackOpen =
      reviewRejected || leftFilling || inTechFill || inStartReview;
  final contractRejected =
      handbackOpen &&
      (rejectSection == 'purchaseContractCompleted' ||
          rejectSection == 'salesContractCompleted' ||
          rejectSection.startsWith('contractItem'));
  final techItemHandedBack =
      handbackOpen &&
      proposalIntakeHasOpenItemReject(review, 'technologyItem:');
  final owner2ItemHandedBack =
      handbackOpen &&
      (proposalIntakeHasOpenItemReject(review, 'financeItem:') ||
          proposalIntakeHasOpenItemReject(review, 'contractItem:'));
  final techSectionRejected =
      reviewRejected && rejectSection == 'technologyCompleted';
  final owner2SectionRejected = contractRejected;

  final steps = [
    person(
      id: 'initiate',
      role: '提交人',
      name: initiatorName,
      action: leftFilling ? '填写市场、科技、产品与结算 · 点右上角「通知财务填写」' : '发起',
      title: initiatorName == '未指定' ? '提交人 发起' : '$initiatorName 发起',
      state: initiateState,
      doneStatus: '已发起',
      statusText: initiateState == ProposalIntakeProgressState.current
          ? '填写中'
          : null,
      time: createdAt,
      currentTime: createdAt,
      since: at(row.createdAt),
      doneAt: handoffDoneAt ?? at(row.createdAt),
    ),
    person(
      id: 'fill_tech',
      role: '填写人',
      name: initiatorName,
      action: '补全科技与产品',
      state: fillState(current: inTechFill),
      time: handoffAt,
      currentTime: handoffAt,
      doneAt: handoffDoneAt,
    ),
    person(
      id: 'fill_finance_interface',
      role: '财务部负责人二',
      name: ownerName('financeOwner2'),
      action: '填写财务技术接口',
      state: fillState(current: inTechFill),
      time: handoffAt,
      currentTime: handoffAt,
      doneAt: handoffDoneAt,
    ),
    person(
      id: 'start_review',
      role: inStartReview ? '提交人' : '填写人',
      name: initiatorName,
      action: inStartReview ? '重新提交复核 · 点右上角重新提交复核' : '财务技术接口填完后，点右上角「确认并提交复核」',
      state: startReviewState(),
      time: handoffAt,
      currentTime: handoffAt,
      doneAt: handoffDoneAt,
    ),
    person(
      id: 'review_market',
      role: '市场部负责人一',
      name: ownerName('marketOwner1'),
      action: purchase
          ? '到市场部底部点「整个板块复核通过」'
          : '填写业务成本，并到市场部底部点「整个板块复核通过」',
      state: reviewerState('marketCompleted', techRound: true),
      time: reviewedAt,
      doneAt: doneOf('marketCompleted'),
    ),
    person(
      id: 'review_tech',
      role: '科技部负责人',
      name: ownerName('technologyOwner'),
      action: '到各科技字段旁点「点此复核」，再到科技部底部确认本板块',
      state: reviewerState(
        'technologyCompleted',
        techRound: true,
        rejected: techItemHandedBack,
      ),
      time: reviewedAt,
      doneAt: doneOf('technologyCompleted'),
      holdClock: techItemHandedBack && !techSectionRejected,
    ),
    person(
      id: 'review_contract',
      role: '财务部负责人二',
      name: ownerName('financeOwner2'),
      action: purchase ? '到合同处点「点此复核」' : '到产品「填写结算」的收入/成本旁逐条复核，采购/销售合同也要复核完',
      state: reviewerState(
        'purchaseContractCompleted',
        rejected: contractRejected || owner2ItemHandedBack,
        completed: finance2Done,
        active: !finance2Done,
      ),
      time: reviewedAt,
      doneAt: contractDoneAt,
      holdClock: owner2ItemHandedBack && !owner2SectionRejected,
    ),
    if (!purchase)
      person(
        id: 'review_finance_module',
        role: '财务部负责人一',
        name: ownerName('financeOwner1'),
        action: '核对业务成本后，到财务部底部点「整个板块复核通过」',
        state: reviewerState('financeCompleted', active: finance2Done),
        time: reviewedAt,
        // 财务整板块要等负责人二逐条复核完才开始。
        since: contractDoneAt ?? stageSince,
        doneAt: doneOf('financeCompleted'),
      ),
    person(
      id: 'notify_president',
      role: '提交人',
      name: initiatorName,
      action: '到页面底部通知最终人',
      state: notifyState(),
      time: handoffAt,
      currentTime: handoffAt,
      doneAt: handoffDoneAt,
    ),
    person(
      id: 'president',
      role: '最终确认人',
      name: presidentName(),
      action: '到页面底部点「确认通过」或「驳回」',
      state: presidentState(),
      time: decidedAt,
      currentTime: decidedAt,
      doneAt: at(review['presidentDecidedAt']),
    ),
    ProposalIntakeProgressStep(
      id: 'end',
      title: '审批结束',
      role: '',
      name: '',
      action: finished ? '提案已完成' : '各环节通过后结束',
      statusText: finished ? '已完成' : '未开始',
      time: finished ? decidedAt : '',
      state: finished
          ? ProposalIntakeProgressState.done
          : ProposalIntakeProgressState.pending,
    ),
  ];
  final parallelReview = [
    for (final step in steps)
      if (step.state == ProposalIntakeProgressState.current &&
          step.id.startsWith('review_'))
        step,
  ];
  if (parallelReview.length <= 1) return steps;
  return [
    for (final step in steps)
      if (step.state == ProposalIntakeProgressState.current &&
          step.id.startsWith('review_'))
        step.copyWith(
          statusText: currentActionStatus(
            name: step.name,
            role: step.role,
            review: true,
            submit: false,
          ),
          time: '',
        )
      else
        step,
  ];
}

class ProposalIntakeNotifyRecipient {
  const ProposalIntakeNotifyRecipient({
    required this.userId,
    required this.role,
    this.name = '',
    this.task = '',
  });

  final int userId;
  final String role;
  final String name;
  final String task;

  String get line {
    final who = name.isNotEmpty ? '$role $name' : role;
    if (task.trim().isEmpty) return who;
    return '$who · $task';
  }

  factory ProposalIntakeNotifyRecipient.fromJson(Map json) {
    return ProposalIntakeNotifyRecipient(
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      role: '${json['role'] ?? ''}'.trim(),
      name: '${json['name'] ?? ''}'.trim(),
      task: '${json['task'] ?? ''}'.trim(),
    );
  }
}

class ProposalIntakeWriteResult {
  const ProposalIntakeWriteResult({
    required this.row,
    this.notified = const [],
  });

  final ProposalIntakeRow row;
  final List<ProposalIntakeNotifyRecipient> notified;

  factory ProposalIntakeWriteResult.fromJson(Map<String, dynamic> json) {
    final raw = json['notified'];
    return ProposalIntakeWriteResult(
      row: ProposalIntakeRow.fromJson(json),
      notified: [
        if (raw is List)
          for (final item in raw)
            if (item is Map) ProposalIntakeNotifyRecipient.fromJson(item),
      ].where((item) => item.userId > 0).toList(growable: false),
    );
  }
}

String proposalIntakeNotifiedToast(List<ProposalIntakeNotifyRecipient> items) {
  if (items.isEmpty) return '';
  return '已通知：${items.map((item) {
    if (item.name.isNotEmpty) return '${item.name}（${item.role}）';
    return item.role;
  }).join('、')}';
}

ProposalIntakeNotifyRecipient? proposalIntakeNotifyOwner({
  required Map<String, dynamic> form,
  required List<ProposalPerson> people,
  required String prefix,
  required String role,
  required String task,
  int fallbackUserId = 0,
}) {
  var id = int.tryParse('${form['${prefix}UserId'] ?? ''}'.trim()) ?? 0;
  if (id <= 0) id = fallbackUserId;
  if (id <= 0) return null;
  return ProposalIntakeNotifyRecipient(
    userId: id,
    role: role,
    name: proposalIntakeOwnerDisplayName(form, prefix, people: people),
    task: task,
  );
}

List<ProposalIntakeNotifyRecipient> proposalIntakeNotifyRecipients({
  required String action,
  required ProposalIntakeRow row,
  List<ProposalPerson> people = const [],
  ProposalIntakeOptions? options,
  List<String>? onlyFlags,
}) {
  final form = row.form;
  ProposalIntakeNotifyRecipient? owner(
    String prefix,
    String role,
    String task, {
    int fallback = 0,
  }) {
    return proposalIntakeNotifyOwner(
      form: form,
      people: people,
      prefix: prefix,
      role: role,
      task: task,
      fallbackUserId: fallback,
    );
  }

  List<ProposalIntakeNotifyRecipient> reviewers({List<String>? flags}) {
    final want = flags;
    bool has(String key) => want == null || want.contains(key);
    final purchase = proposalIntakeIsPurchase(row.kind);
    final out = <ProposalIntakeNotifyRecipient>[];
    void add(ProposalIntakeNotifyRecipient? item) {
      if (item == null) return;
      out.add(item);
    }

    if (has('marketCompleted')) {
      add(owner('marketOwner1', '市场部负责人一', '请复核市场部板块'));
    }
    if (has('technologyCompleted') || has('financeInterfaceCompleted')) {
      add(
        owner(
          'technologyOwner',
          '科技部负责人',
          '请复核科技部内容（含财务技术接口）',
          fallback: row.createdBy,
        ),
      );
    }
    if (want == null && !purchase) {
      add(owner('financeOwner2', '财务部负责人二', '请复核财务内容'));
    }
    if (has('financeCompleted') && !purchase) {
      add(owner('financeOwner1', '财务部负责人一', '请复核财务整板块'));
    }
    final wantPurchase = has('purchaseContractCompleted');
    final wantSales = !purchase && has('salesContractCompleted');
    if (wantPurchase || wantSales) {
      var task = '请审核合同';
      if (wantPurchase && !wantSales) task = '请审核采购合同';
      if (wantSales && !wantPurchase) task = '请审核销售合同';
      add(owner('financeOwner2', '财务部负责人二', task));
    }
    return _dedupeNotifyRecipients(out);
  }

  switch (action) {
    case 'notify_tech':
      return _dedupeNotifyRecipients(
        [
          owner('financeOwner2', '财务部负责人二', '请填写财务技术接口'),
        ].whereType<ProposalIntakeNotifyRecipient>().toList(),
      );
    case 'notify_market2':
    case 'confirm_tech':
    case 'start_review':
      if (onlyFlags != null) return reviewers(flags: onlyFlags);
      final resume = row.review['reviewRejected'] == true;
      final section = '${row.review['reviewRejectSection'] ?? ''}'.trim();
      if (resume && section.isNotEmpty) {
        return reviewers(flags: [section]);
      }
      return reviewers();
    case 'confirm_tech_revision':
      return _dedupeNotifyRecipients(
        [
          owner(
            'technologyOwner',
            '科技部负责人',
            '请复核本轮科技变更',
            fallback: row.createdBy,
          ),
        ].whereType<ProposalIntakeNotifyRecipient>().toList(),
      );
    case 'start_tech_revision':
      return _dedupeNotifyRecipients(
        [
          owner('financeOwner2', '财务部负责人二', '本轮科技变更可填写财务技术接口'),
        ].whereType<ProposalIntakeNotifyRecipient>().toList(),
      );
    case 'submit_president':
      final ids = options?.presidentUserIds ?? const <int>[];
      if (ids.isNotEmpty) {
        return [
          for (final id in ids)
            if (id > 0)
              ProposalIntakeNotifyRecipient(
                userId: id,
                role: '最终确认人',
                name: _presidentName(id, options, people),
                task: '请查看提案并给出意见',
              ),
        ];
      }
      return _dedupeNotifyRecipients(
        [
          owner('president', '最终确认人', '请查看提案并给出意见'),
        ].whereType<ProposalIntakeNotifyRecipient>().toList(),
      );
    case 'remind':
      return proposalIntakeRemindRecipients(
        row: row,
        people: people,
        options: options,
      );
    default:
      return const [];
  }
}

String _presidentName(
  int id,
  ProposalIntakeOptions? options,
  List<ProposalPerson> people,
) {
  for (final person in options?.presidents ?? const <ProposalPerson>[]) {
    if (person.userId == id && person.name.trim().isNotEmpty) {
      return person.name.trim();
    }
  }
  for (final person in people) {
    if (person.userId == id && person.name.trim().isNotEmpty) {
      return person.name.trim();
    }
  }
  return '';
}

List<ProposalIntakeNotifyRecipient> proposalIntakeRemindRecipients({
  required ProposalIntakeRow row,
  List<ProposalPerson> people = const [],
  ProposalIntakeOptions? options,
}) {
  final stage = row.resolvedStage;
  switch (stage) {
    case 'filling':
    case 'draft':
      final name = row.initiatorDisplayName(people);
      return [
        if (row.createdBy > 0)
          ProposalIntakeNotifyRecipient(
            userId: row.createdBy,
            role: '提交人',
            name: name == '未指定' ? '' : name,
            task: '请填写',
          ),
      ];
    case 'awaiting_tech':
      return _dedupeNotifyRecipients(
        [
          proposalIntakeSubmitterNotifyRecipient(
            row,
            task: '请财务填完后提交复核',
            people: people,
          ),
          proposalIntakeNotifyOwner(
            form: row.form,
            people: people,
            prefix: 'financeOwner2',
            role: '财务部负责人二',
            task: '请填写财务技术接口',
          ),
        ].whereType<ProposalIntakeNotifyRecipient>().toList(),
      );
    case 'tech_revising':
      return _dedupeNotifyRecipients(
        [
          proposalIntakeNotifyOwner(
            form: row.form,
            people: people,
            prefix: 'technologyOwner',
            role: '科技部负责人',
            task: '请确认本轮科技变更',
          ),
          proposalIntakeNotifyOwner(
            form: row.form,
            people: people,
            prefix: 'financeOwner2',
            role: '财务部负责人二',
            task: '请填写财务技术接口',
          ),
        ].whereType<ProposalIntakeNotifyRecipient>().toList(),
      );
    case 'awaiting_start_review':
      final name = row.initiatorDisplayName(people);
      return [
        if (row.createdBy > 0)
          ProposalIntakeNotifyRecipient(
            userId: row.createdBy,
            role: '提交人',
            name: name == '未指定' ? '' : name,
            task: '请重新提交复核',
          ),
      ];
    case 'reviewing':
    case 'tech_reviewing':
      bool done(String key) => row.review[key] == true;
      final purchase = proposalIntakeIsPurchase(row.kind);
      final flags = <String>[
        if (!done('marketCompleted')) 'marketCompleted',
        if (!done('technologyCompleted')) 'technologyCompleted',
        if (!purchase &&
            !done('financeCompleted') &&
            proposalIntakeFinance2ReviewDone(row))
          'financeCompleted',
        if (!done('purchaseContractCompleted')) 'purchaseContractCompleted',
        if (!purchase && !done('salesContractCompleted'))
          'salesContractCompleted',
      ];
      final list = proposalIntakeNotifyRecipients(
        action: 'notify_market2',
        row: row,
        people: people,
        options: options,
        onlyFlags: flags,
      );
      if (!purchase &&
          !done('financeCompleted') &&
          !proposalIntakeFinanceLineItemsReviewed(row)) {
        final fin2 = proposalIntakeNotifyOwner(
          form: row.form,
          people: people,
          prefix: 'financeOwner2',
          role: '财务部负责人二',
          task: '请复核财务内容',
        );
        if (fin2 != null) {
          return _dedupeNotifyRecipients([...list, fin2]);
        }
      }
      return list;
    case 'awaiting_submit':
      final name = row.initiatorDisplayName(people);
      return [
        if (row.createdBy > 0)
          ProposalIntakeNotifyRecipient(
            userId: row.createdBy,
            role: '提交人',
            name: name == '未指定' ? '' : name,
            task: '请通知最终人',
          ),
      ];
    case 'pending_president':
      return proposalIntakeNotifyRecipients(
        action: 'submit_president',
        row: row,
        people: people,
        options: options,
      );
    default:
      return const [];
  }
}

List<ProposalIntakeNotifyRecipient> _dedupeNotifyRecipients(
  List<ProposalIntakeNotifyRecipient> items,
) {
  final seen = <int>{};
  final out = <ProposalIntakeNotifyRecipient>[];
  for (final item in items) {
    if (item.userId <= 0 || !seen.add(item.userId)) continue;
    out.add(item);
  }
  return out;
}

bool proposalIntakeReviewsComplete(ProposalIntakeRow row) {
  bool done(String key) => row.review[key] == true;
  if (!done('marketCompleted') ||
      !done('technologyCompleted') ||
      !done('purchaseContractCompleted')) {
    return false;
  }
  if (proposalIntakeIsPurchase(row.kind)) return true;
  return done('financeCompleted') && done('salesContractCompleted');
}

bool proposalIntakeTechRevisionReviewsComplete(ProposalIntakeRow row) {
  return row.review['technologyCompleted'] == true &&
      row.review['marketCompleted'] == true;
}

ProposalIntakeNotifyRecipient? proposalIntakeSubmitterNotifyRecipient(
  ProposalIntakeRow row, {
  required String task,
  List<ProposalPerson> people = const [],
}) {
  if (row.createdBy <= 0) return null;
  final name = row.initiatorDisplayName(people);
  return ProposalIntakeNotifyRecipient(
    userId: row.createdBy,
    role: '提交人',
    name: name == '未指定' ? '' : name,
    task: task,
  );
}

/// 板块复核后会通知谁，和后端 notifyProposalIntakeReviewChange 对齐，仅用于确认框预览。
List<ProposalIntakeNotifyRecipient> proposalIntakeAfterReviewNotifyRecipients({
  required ProposalIntakeRow row,
  required String flag,
  required bool approved,
  List<ProposalPerson> people = const [],
}) {
  ProposalIntakeNotifyRecipient? owner(
    String prefix,
    String role,
    String task,
  ) {
    return proposalIntakeNotifyOwner(
      form: row.form,
      people: people,
      prefix: prefix,
      role: role,
      task: task,
    );
  }

  if (!approved) {
    var item = proposalIntakeSubmitterNotifyRecipient(
      row,
      task: '请修改',
      people: people,
    );
    if (flag.contains('financeInterface')) {
      item = owner('financeOwner2', '财务部负责人二', '请修改');
    } else if (row.techRevisionOpen || row.isTechRevising) {
      item = owner('technologyOwner', '科技部负责人', '请修改');
    } else if (flag.startsWith('technology')) {
      item = owner('technologyOwner', '科技部负责人', '请修改');
    }
    return [if (item != null) item];
  }

  final after = row.copyWith(review: {...row.review, flag: true});
  if (row.techRevisionOpen || after.isTechReviewing || after.isTechRevising) {
    final out = <ProposalIntakeNotifyRecipient>[];
    if (flag == 'technologyCompleted' &&
        after.review['technologyCompleted'] == true) {
      final item = owner('marketOwner1', '市场部负责人一', '请复核本轮市场内容');
      if (item != null) out.add(item);
    }
    if (proposalIntakeTechRevisionReviewsComplete(after) &&
        !proposalIntakeTechRevisionReviewsComplete(row)) {
      final item = owner('technologyOwner', '科技部负责人', '本轮科技变更已完成');
      if (item != null) out.add(item);
    }
    return _dedupeNotifyRecipients(out);
  }

  if (proposalIntakeReviewsComplete(after) &&
      !proposalIntakeReviewsComplete(row)) {
    final item = proposalIntakeSubmitterNotifyRecipient(
      row,
      task: '请通知最终人',
      people: people,
    );
    return [if (item != null) item];
  }
  return const [];
}

String proposalIntakeStatusLabel(String status) {
  return switch (status) {
    'done' => '已完成',
    'pending_president' => '待最终确认',
    'reviewing' => '复核中',
    'filling' => '填写中',
    _ => '草稿',
  };
}

/// 列表和详情共用的状态标签。粗状态仍用 [status]，子阶段用 [ProposalIntakeRow.resolvedStage]。
String proposalIntakeStatusChipLabel(ProposalIntakeRow row) {
  if (row.resolvedStage == 'awaiting_submit') return '待通知最终人';
  return proposalIntakeStatusLabel(row.status);
}

/// 已完成提案的通过时间。取最终确认时刻，之后的保存不再改它。
String proposalIntakeCompletedAtText(ProposalIntakeRow row) {
  final decided = '${row.review['presidentDecidedAt'] ?? ''}'.trim();
  if (decided.isEmpty) return '';
  return formatProposalIntakeDateTime(decided);
}

/// 把后端 UTC 时间转成本地时间，去掉 `Z` / 毫秒，列表展示用。
String formatProposalIntakeDateTime(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';
  final parsed = DateTime.tryParse(text);
  if (parsed == null) {
    return text
        .replaceFirst('T', ' ')
        .replaceAll(RegExp(r'[Zz]$'), '')
        .split('.')
        .first
        .trim();
  }
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

DateTime? parseProposalIntakeInstant(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text);
}

DateTime? proposalIntakeOpenedAt(ProposalIntakeRow row) {
  final created = parseProposalIntakeInstant(row.createdAt);
  if (created != null) return created.toLocal();
  final match = RegExp(r'(\d{8})').firstMatch(row.code);
  if (match == null) return null;
  final raw = match.group(1)!;
  final y = int.tryParse(raw.substring(0, 4));
  final m = int.tryParse(raw.substring(4, 6));
  final d = int.tryParse(raw.substring(6, 8));
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

/// 打开日到今天，含当天，方便老板一眼看老化。
int proposalIntakeDaysOpen(ProposalIntakeRow row, {DateTime? now}) {
  final opened = proposalIntakeOpenedAt(row);
  if (opened == null) return 0;
  final n = now ?? DateTime.now();
  final start = DateTime(opened.year, opened.month, opened.day);
  final end = DateTime(n.year, n.month, n.day);
  final days = end.difference(start).inDays + 1;
  return days < 1 ? 1 : days;
}

String proposalIntakeDaysOpenLabel(ProposalIntakeRow row, {DateTime? now}) {
  final days = proposalIntakeDaysOpen(row, now: now);
  if (days <= 0) return '';
  if (days == 1) return '今天打开';
  return '已开 $days 天';
}

DateTime? proposalIntakeListDay(ProposalIntakeRow row) {
  final updated = parseProposalIntakeInstant(row.updatedAt);
  if (updated != null) {
    final local = updated.toLocal();
    return DateTime(local.year, local.month, local.day);
  }
  final opened = proposalIntakeOpenedAt(row);
  if (opened == null) return null;
  return DateTime(opened.year, opened.month, opened.day);
}

String proposalIntakeDateSectionLabel(DateTime day, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final date = DateTime(day.year, day.month, day.day);
  final diff = today.difference(date).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  return '${date.month}月${date.day}日';
}

class ProposalIntakeDateGroup {
  const ProposalIntakeDateGroup({required this.label, required this.rows});

  final String label;
  final List<ProposalIntakeRow> rows;
}

/// 按最后更新日分组，组内保持传入顺序。
List<ProposalIntakeDateGroup> groupProposalIntakeRowsByDate(
  List<ProposalIntakeRow> rows, {
  DateTime? now,
}) {
  final buckets = <DateTime, List<ProposalIntakeRow>>{};
  final undated = <ProposalIntakeRow>[];
  for (final row in rows) {
    final day = proposalIntakeListDay(row);
    if (day == null) {
      undated.add(row);
      continue;
    }
    buckets.putIfAbsent(day, () => []).add(row);
  }
  final days = buckets.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final day in days)
      ProposalIntakeDateGroup(
        label: proposalIntakeDateSectionLabel(day, now: now),
        rows: buckets[day]!,
      ),
    if (undated.isNotEmpty) ProposalIntakeDateGroup(label: '更早', rows: undated),
  ];
}

/// 列表筛「未填写业务板块」时传给后端的哨兵值。
const kProposalIntakeSectorBlankFilter = '__blank';

String proposalIntakeSectorName(ProposalIntakeRow row) {
  final text = '${row.form['sector'] ?? ''}'.trim();
  if (text.isNotEmpty) return text;
  return (proposalIntakeFormRef(row.form, 'sectorRef')?.name ?? '').trim();
}

List<(String, String)> proposalIntakeSectorFilters(List<String> sectors) {
  final seen = <String>{};
  return [
    ('', '全部板块'),
    for (final raw in sectors)
      if (raw.trim().isNotEmpty && seen.add(raw.trim()))
        (raw.trim(), raw.trim()),
    (kProposalIntakeSectorBlankFilter, '未填写'),
  ];
}

bool proposalIntakeMatchesSectorFilter(ProposalIntakeRow row, String filter) {
  final want = filter.trim();
  if (want.isEmpty) return true;
  final name = proposalIntakeSectorName(row);
  if (want == kProposalIntakeSectorBlankFilter) return name.isEmpty;
  return name == want;
}

class ProposalIntakeFillProgress {
  const ProposalIntakeFillProgress({required this.filled, required this.total});

  final int filled;
  final int total;

  int get missing {
    final left = total - filled;
    if (left < 0) return 0;
    if (left > total) return total;
    return left;
  }

  int get filledPercent {
    if (total <= 0) return 0;
    final pct = ((filled / total) * 100).round();
    if (pct < 0) return 0;
    if (pct > 100) return 100;
    return pct;
  }

  String get label => '已填 $filledPercent%';
}

ProposalIntakeFillProgress proposalIntakeFillProgress(ProposalIntakeRow row) {
  final tally = _ProposalFillTally();
  final form = row.form;
  if (proposalIntakeIsPurchase(row.kind)) {
    _tallyPurchaseFill(tally, form);
  } else {
    _tallySalesFill(tally, form);
  }
  return ProposalIntakeFillProgress(filled: tally.filled, total: tally.total);
}

class _ProposalFillTally {
  int filled = 0;
  int total = 0;

  void slot(bool ok) {
    total++;
    if (ok) filled++;
  }

  void text(Map<String, dynamic> form, String key) =>
      slot(proposalIntakeFormHasText(form, key));

  void list(Map<String, dynamic> form, String key) =>
      slot(proposalIntakeFormHasList(form, key));

  void ref(Map<String, dynamic> form, String refKey, String textKey) =>
      slot(proposalIntakeFormHasRef(form, refKey, textKey));
}

void _tallyContractFill(
  _ProposalFillTally tally,
  Map<String, dynamic> form,
  String prefix,
) {
  final mode = '${form['${prefix}Mode'] ?? ''}'.trim();
  tally.slot(mode.isNotEmpty);
  if (mode == '未签署合同') {
    tally.slot(
      proposalIntakeFormHasText(form, '${prefix}FileName') ||
          proposalIntakeFormHasText(form, '${prefix}ObjectKey'),
    );
  } else if (mode.isNotEmpty) {
    tally.slot(proposalIntakeFormHasText(form, '${prefix}No'));
  }
  tally.text(form, '${prefix}Name');
  tally.text(form, '${prefix}SignDate');
  tally.text(form, '${prefix}OurParty');
  tally.text(form, '${prefix}Counterparty');
  tally.text(form, '${prefix}ValidPeriod');
  tally.text(form, '${prefix}CoreTerms');
}

void _tallyTechFill(_ProposalFillTally tally, Map<String, dynamic> form) {
  tally.text(form, 'technologyPlatform');
  tally.list(form, 'outputForms');
  tally.list(form, 'developmentTypes');
  tally.text(form, 'hasRdCost');
  if ('${form['hasRdCost'] ?? ''}'.trim() == '是') {
    final amount = num.tryParse('${form['rdAmount'] ?? ''}'.trim()) ?? 0;
    tally.slot(amount > 0);
  }
  tally.text(form, 'deliveryDate');
}

void _tallySalesFill(_ProposalFillTally tally, Map<String, dynamic> form) {
  tally.ref(form, 'sectorRef', 'sector');
  tally.text(form, 'proposalName');
  tally.text(form, 'proposalType');
  tally.ref(form, 'productRef', 'product');
  tally.ref(form, 'projectRef', 'projectName');
  tally.list(form, 'supplies');
  tally.ref(form, 'supplyTagL1Ref', 'supplyTagL1');
  tally.ref(form, 'channelTagL1Ref', 'channelTagL1');
  tally.text(form, 'supplierPolicy');
  tally.text(form, 'channelPolicy');
  tally.text(form, 'executionPlan');
  tally.text(form, 'riskPoints');
  tally.list(form, 'profitModes');
  tally.text(form, 'profitFormula');
  if (proposalIntakeHasExistingPurchaseProposal(form)) {
    final linked = proposalIntakeLinkedPurchaseProposalId(form) > 0;
    tally.slot(linked);
    if (linked) _tallyContractFill(tally, form, 'purchase');
  } else {
    _tallyContractFill(tally, form, 'purchase');
  }
  _tallyContractFill(tally, form, 'sales');
  _tallyTechFill(tally, form);
  if (kProposalChildTechEnabled && proposalIntakeHasChildProducts(form)) {
    _tallyTechFill(tally, proposalIntakeChildTechnology(form));
  }
  final derivedFinance = proposalIntakeHasProductSalesScale(form);
  tally.slot(derivedFinance);
  for (final field in kProposalSalesFinanceFillFields) {
    if (_kDerivedFinanceMetricKeys.contains(field.$1)) continue;
    tally.text(form, field.$1);
  }
  for (final module in proposalIntakeFinanceModules(form)) {
    tally.slot(module.periodComplete);
    tally.slot(module.revenueComplete);
    tally.slot(module.costsComplete);
  }
  _tallySkuFill(tally, form);
}

void _tallySkuFill(_ProposalFillTally tally, Map<String, dynamic> form) {
  _tallySkuGroupFill(
    tally,
    proposalIntakeSkuDetails(form),
    proposalIntakeExistingBuiltOverride(form) == true,
  );
  if (proposalIntakeHasChildProducts(form)) {
    _tallySkuGroupFill(
      tally,
      proposalIntakeChildProducts(form),
      proposalIntakeIsChildExistingBuilt(form),
    );
  }
}

void _tallySkuGroupFill(
  _ProposalFillTally tally,
  List<ProposalSkuDetailRow> channel,
  bool existingBuilt,
) {
  final useExisting = kProposalExistingBuiltEnabled && existingBuilt;
  if (useExisting) {
    tally.slot(channel.isNotEmpty);
  }
  for (final sku in channel) {
    if (kProposalExistingBuiltEnabled &&
        (existingBuilt || sku.isExistingBuilt)) {
      tally.slot(sku.syncSourceCode.isNotEmpty);
      tally.slot(sku.assetProduct != null && sku.assetProduct!.isNotEmpty);
    }
  }
  for (final sku in channel) {
    if (!(kProposalExistingBuiltEnabled &&
            (existingBuilt || sku.isExistingBuilt)) &&
        !proposalIntakeSkuStarted(sku)) {
      continue;
    }
    for (final settle in proposalIntakeSkuSettlements(sku)) {
      tally.slot(settle.terms.isSkuComplete);
    }
  }
}

void _tallyPurchaseFill(_ProposalFillTally tally, Map<String, dynamic> form) {
  tally.text(form, 'proposalType');
  tally.list(form, 'supplies');
  tally.text(form, 'supplyBrand');
  tally.text(form, 'bizContact');
  tally.text(form, 'financeContact');
  tally.list(form, 'invoiceTypes');
  tally.text(form, 'supplierPolicy');
  tally.text(form, 'salesPolicy');
  tally.text(form, 'executionPlan');
  tally.text(form, 'riskPoints');
  tally.text(form, 'financeRemark');
  _tallyContractFill(tally, form, 'purchase');
  _tallyPurchaseSupplyFill(tally, form);
  _tallyTechFill(tally, form);
}

void _tallyPurchaseSupplyFill(
  _ProposalFillTally tally,
  Map<String, dynamic> form,
) {
  final products = proposalIntakeSupplyProducts(form);
  final existing =
      proposalIntakeExistingSupplyOverride(form) == true ||
      products.any((item) => item.isExistingBuilt);
  if (existing && products.isEmpty) {
    tally.slot(false);
    return;
  }
  final formSource = proposalIntakeFormSyncSourceCode(form);
  for (final product in products) {
    final rowExisting = existing || product.isExistingBuilt;
    if (!rowExisting && !proposalIntakeSupplyStarted(product)) continue;
    tally.slot(product.syncSourceCode.isNotEmpty || formSource.isNotEmpty);
    if (rowExisting) {
      tally.slot(
        product.assetProduct != null && product.assetProduct!.isNotEmpty,
      );
    } else {
      tally.slot(
        product.supplierCode.trim().isNotEmpty ||
            (product.supplierRef != null && product.supplierRef!.isNotEmpty),
      );
      tally.slot(product.productCode.trim().isNotEmpty);
      tally.slot(product.thresholdAmount.trim().isNotEmpty);
      tally.slot(product.isYuantongCoupon.trim().isNotEmpty);
      tally.slot(product.isStandaloneRebate.trim().isNotEmpty);
      tally.slot(product.isLowDiscountCoupon.trim().isNotEmpty);
      tally.slot(product.rebateMode.trim().isNotEmpty);
      tally.slot(
        product.oilCategory.trim().isNotEmpty ||
            (product.oilCategoryRef != null &&
                product.oilCategoryRef!.isNotEmpty),
      );
      tally.slot(product.effectiveDate.trim().isNotEmpty);
      tally.slot(product.expireDate.trim().isNotEmpty);
    }
    final settlements = proposalIntakeSupplySettlements(product);
    if (settlements.isEmpty) {
      tally.slot(false);
      continue;
    }
    for (var j = 0; j < settlements.length; j++) {
      final terms = settlements[j].terms;
      if (j > 0 && terms.isBlank) continue;
      tally.slot(proposalIntakePurchaseSettleComplete(terms));
    }
  }
}

class ProposalTechnologyRecord {
  const ProposalTechnologyRecord({
    required this.id,
    required this.title,
    required this.platform,
    required this.capabilities,
    required this.outputForms,
    required this.developmentTypes,
    required this.hasRdCost,
    required this.rdAmount,
    required this.deliveryDate,
    required this.round,
    this.raw = const {},
  });

  final String id;
  final String title;
  final String platform;
  final List<String> capabilities;
  final List<String> outputForms;
  final List<String> developmentTypes;
  final String hasRdCost;
  final String rdAmount;
  final String deliveryDate;
  final int round;
  final Map<String, dynamic> raw;

  factory ProposalTechnologyRecord.fromJson(Map<String, dynamic> json) {
    List<String> strings(Object? value) {
      if (value is List) {
        return [
          for (final item in value)
            if ('$item'.trim().isNotEmpty) '$item'.trim(),
        ];
      }
      return const [];
    }

    int asInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('$value'.trim()) ?? 0;
    }

    return ProposalTechnologyRecord(
      id: '${json['id'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      platform: '${json['technologyPlatform'] ?? json['platform'] ?? ''}'
          .trim(),
      capabilities: strings(
        json['technologyCapabilities'] ?? json['capabilities'],
      ),
      outputForms: strings(json['outputForms']),
      developmentTypes: strings(json['developmentTypes']),
      hasRdCost: '${json['hasRdCost'] ?? ''}'.trim(),
      rdAmount: '${json['rdAmount'] ?? ''}'.trim(),
      deliveryDate: '${json['deliveryDate'] ?? ''}'.trim(),
      round: asInt(json['round']),
      raw: Map<String, dynamic>.from(json),
    );
  }
}

const proposalTechnologySnapshotKeys = <String>[
  'technologyPlatform',
  'technologyCapabilities',
  'outputForms',
  'syncSourceRef',
  'syncSource',
  'developmentTypes',
  'hasRdCost',
  'rdAmount',
  'deliveryDate',
  'financeInterfaces',
  'onlineProductFiles',
];

Map<String, dynamic> proposalIntakeTechnologySnapshot(
  Map<String, dynamic> form,
) {
  final snap = <String, dynamic>{};
  for (final key in proposalTechnologySnapshotKeys) {
    if (!form.containsKey(key)) continue;
    final value = form[key];
    if (value is Map) {
      snap[key] = Map<String, dynamic>.from(value);
    } else if (value is List) {
      snap[key] = [...value];
    } else {
      snap[key] = value;
    }
  }
  return snap;
}

List<ProposalTechnologyRecord> proposalIntakeTechnologyRecords(
  Map<String, dynamic> form,
) {
  final raw = form['technologyRecords'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map)
        ProposalTechnologyRecord.fromJson(Map<String, dynamic>.from(item)),
  ];
}

List<ProposalTechnologyRecord> proposalIntakeTechnologyHistory(
  Map<String, dynamic> form,
) {
  final raw = form['technologyHistory'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map)
        ProposalTechnologyRecord.fromJson(Map<String, dynamic>.from(item)),
  ];
}

Map<String, dynamic> proposalIntakeAppendTechnologyRecord(
  Map<String, dynamic> form,
) {
  final records = [
    for (final item
        in (form['technologyRecords'] is List
            ? form['technologyRecords'] as List
            : const []))
      if (item is Map) Map<String, dynamic>.from(item),
  ];
  final snap = proposalIntakeTechnologySnapshot(form);
  records.add({
    'id': 'rec_${DateTime.now().microsecondsSinceEpoch}',
    'title': '对接记录${records.length + 1}',
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    ...snap,
  });
  return {...form, 'technologyRecords': records};
}

bool proposalIntakeMarketReviewBlocked(Map<String, dynamic> review) {
  final stage = '${review['stage'] ?? ''}'.trim();
  if (stage != 'tech_reviewing') return false;
  return review['technologyCompleted'] != true;
}

bool proposalIntakeFinanceInterfacesUnchanged({
  required Map<String, dynamic> form,
  required Map<String, dynamic> review,
}) {
  return _proposalJsonEqual(
    form['financeInterfaces'],
    review['lastFinanceInterfaces'],
  );
}

const kProposalDefaultFinanceInterfaceCount = 4;

bool proposalIntakeShouldDefaultFinanceInterfaces(ProposalIntakeRow row) {
  switch (row.resolvedStage) {
    case 'filling':
    case 'draft':
    case 'awaiting_tech':
    case 'tech_revising':
      return true;
    default:
      return false;
  }
}

bool proposalIntakeFinanceInterfacesUnset(Object? raw) {
  if (raw is! Map) return true;
  return raw.isEmpty;
}

Map<String, dynamic> proposalIntakeDefaultFinanceInterfaces(
  List<ProposalFinanceInterface> options, {
  int count = kProposalDefaultFinanceInterfaceCount,
}) {
  final next = <String, dynamic>{};
  var index = 0;
  for (final item in options) {
    final key = item.key.trim();
    if (key.isEmpty) continue;
    next[key] = index < count;
    index++;
  }
  return next;
}

Map<String, dynamic> proposalIntakeResolvedFinanceInterfaces(
  Map<String, dynamic> values,
  List<ProposalFinanceInterface> options,
) {
  if (options.isEmpty || !proposalIntakeFinanceInterfacesUnset(values)) {
    return values;
  }
  return proposalIntakeDefaultFinanceInterfaces(options);
}

Map<String, dynamic> proposalIntakeFormWithDefaultFinanceInterfaces(
  Map<String, dynamic> form,
  List<ProposalFinanceInterface> options,
) {
  if (options.isEmpty ||
      !proposalIntakeFinanceInterfacesUnset(form['financeInterfaces'])) {
    return form;
  }
  return {
    ...form,
    'financeInterfaces': proposalIntakeDefaultFinanceInterfaces(options),
  };
}

bool _proposalJsonEqual(Object? left, Object? right) {
  return jsonEncode(left ?? <String, dynamic>{}) ==
      jsonEncode(right ?? <String, dynamic>{});
}

bool proposalIntakeFormsEqual(
  Map<String, dynamic> left,
  Map<String, dynamic> right,
) {
  try {
    return _proposalJsonEqual(left, right);
  } catch (_) {
    return false;
  }
}

/// 复核相关负责人：没选就不能通知财务填写 / 提交复核。
/// 销售和采购填写环节都要指定运营。
List<String> missingProposalReviewAssignees(
  Map<String, dynamic> form, {
  bool includeTech = true,
  bool purchase = false,
}) {
  int idOf(String key) => int.tryParse('${form[key] ?? ''}'.trim()) ?? 0;
  final missing = <String>[];
  void require(String key, String label) {
    if (idOf(key) <= 0) missing.add(label);
  }

  if (includeTech) require('technologyOwnerUserId', '科技部负责人');
  require('marketOwner2UserId', '市场部负责人二');
  require('marketOwner1UserId', '市场部负责人一');
  require('financeOwner1UserId', '财务部负责人一');
  require('financeOwner2UserId', '财务部负责人二');
  require('operatorUserId', '运营');
  return missing;
}

/// 本会话里点过「下一个」略过的提案。审批助手和协作提案共用，按略过顺序留在末尾。
class ProposalSkipTail {
  ProposalSkipTail._();

  static final List<int> ids = <int>[];

  static void reset() => ids.clear();

  static ProposalIntakeRow? pick({
    required List<ProposalIntakeRow> items,
    required int currentId,
    required bool afterDecision,
  }) {
    if (afterDecision) {
      ids.remove(currentId);
    }
    final next = nextProposalIntake(
      items: items,
      currentId: currentId,
      afterDecision: afterDecision,
      deferredIds: ids,
    );
    if (!afterDecision && next != null) {
      ids.remove(currentId);
      ids.add(currentId);
    }
    return next;
  }
}

ProposalIntakeRow? nextProposalIntake({
  required List<ProposalIntakeRow> items,
  required int currentId,
  bool afterDecision = false,
  List<int> deferredIds = const [],
}) {
  if (items.isEmpty) return null;
  final ordered = _proposalIntakeWithDeferredTail(items, deferredIds);
  if (afterDecision) {
    for (final item in ordered) {
      if (item.id != currentId) return item;
    }
    return null;
  }
  final index = ordered.indexWhere((item) => item.id == currentId);
  if (index < 0) {
    for (final item in ordered) {
      if (item.id != currentId) return item;
    }
    return null;
  }
  if (index + 1 >= ordered.length) return null;
  return ordered[index + 1];
}

List<ProposalIntakeRow> _proposalIntakeWithDeferredTail(
  List<ProposalIntakeRow> items,
  List<int> deferredIds,
) {
  if (deferredIds.isEmpty || items.length < 2) return items;
  final rank = <int, int>{
    for (var i = 0; i < deferredIds.length; i++) deferredIds[i]: i,
  };
  final head = <ProposalIntakeRow>[];
  final tail = <ProposalIntakeRow>[];
  for (final item in items) {
    if (rank.containsKey(item.id)) {
      tail.add(item);
    } else {
      head.add(item);
    }
  }
  if (tail.length > 1) {
    tail.sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
  }
  return [...head, ...tail];
}

CatalogRef? proposalIntakeFormRef(Map<String, dynamic> form, String key) =>
    catalogRefOrNull(form[key]);

/// 提案表单级业务平台，供科技板块选择后驱动产品结算字典。
CatalogRef? proposalIntakeFormSyncSourceRef(Map<String, dynamic> form) =>
    proposalIntakeSyncSourceRefFromJson(form);

String proposalIntakeFormSyncSourceCode(Map<String, dynamic> form) =>
    (proposalIntakeFormSyncSourceRef(form)?.code ?? '').trim();

/// 平台字典不通用：切换平台时只清除结算行的收入/成本类型。
Map<String, dynamic> proposalIntakeResetPlatformBillTypes(
  Map<String, dynamic> form, {
  bool childOnly = false,
}) {
  Object? clearRows(Object? value, {bool settlement = false}) {
    if (value is List) {
      return [
        for (final item in value) clearRows(item, settlement: settlement),
      ];
    }
    if (value is! Map) return value;
    final result = <String, dynamic>{};
    for (final entry in value.entries) {
      final key = '${entry.key}';
      if (settlement && key == 'billType') {
        result[key] = '';
      } else if (settlement && key == 'billTypeRef') {
        result[key] = null;
      } else {
        result[key] = clearRows(
          entry.value,
          settlement:
              settlement || key == 'settlements' || key == 'sharedSettlements',
        );
      }
    }
    return result;
  }

  final next = Map<String, dynamic>.from(form);
  for (final key
      in childOnly
          ? const ['childProducts']
          : const [
              'skuDetails',
              'channelSkus',
              'childProducts',
              'supplyProducts',
              'products',
              'sharedSettlements',
            ]) {
    if (next.containsKey(key)) {
      next[key] = clearRows(next[key], settlement: key == 'sharedSettlements');
    }
  }
  return next;
}

/// 销售提案科技部选的渠道。产品弹窗不再单独选，结算行仍保留自己的渠道。
CatalogRef? proposalIntakeFormChannelRef(Map<String, dynamic> form) =>
    catalogRefOrNull(form['channelRef']);

/// 把科技板块选的业务平台写到表单级字段，并补到还没选平台的销售产品上。
/// 不改供给产品：供应商、已建产品和结算都保持原样，查字典时再读表单上的平台。
Map<String, dynamic> proposalIntakeApplyFormSyncSource(
  Map<String, dynamic> form,
  CatalogRef? source, {
  bool overwriteSkus = false,
}) {
  final next = Map<String, dynamic>.from(form);
  next['syncSourceRef'] = catalogRefToJson(source);
  next['syncSource'] = catalogRefToJson(source);
  List<ProposalSkuDetailRow> stamp(List<ProposalSkuDetailRow> rows) => [
    for (final row in rows)
      (overwriteSkus || row.syncSourceCode.isEmpty)
          ? row.copyWith(syncSourceRef: source)
          : row,
  ];
  next['skuDetails'] = [
    for (final row in stamp(proposalIntakeSkuDetails(next))) row.toJson(),
  ];
  next['childProducts'] = [
    for (final row in stamp(proposalIntakeChildProducts(next))) row.toJson(),
  ];
  return next;
}

/// 产品卡上能单独选平台时，产品自身业务平台优先；否则以科技板块选的平台为准。
/// 历史提案的产品上可能还留着旧平台，但界面只显示科技板块的平台，按它去资管取字典。
String proposalIntakeResolvedSyncSourceCode(
  Map<String, dynamic> form, [
  ProposalSkuDetailRow? sku,
]) {
  final fromSku = (sku?.syncSourceCode ?? '').trim();
  final fromForm = proposalIntakeFormSyncSourceCode(form);
  if (!kProposalSkuChannelSettingsEnabled && fromForm.isNotEmpty) {
    return fromForm;
  }
  if (fromSku.isNotEmpty) return fromSku;
  return fromForm;
}

/// 与 [proposalIntakeResolvedSyncSourceCode] 同一口径的平台名称，用于按名称绑定字典。
String proposalIntakeResolvedSyncSourceName(
  Map<String, dynamic> form, [
  ProposalSkuDetailRow? sku,
]) {
  final fromSku = (sku?.syncSourceRef?.name ?? '').trim();
  final fromForm = (proposalIntakeFormSyncSourceRef(form)?.name ?? '').trim();
  if (!kProposalSkuChannelSettingsEnabled && fromForm.isNotEmpty) {
    return fromForm;
  }
  return fromSku.isNotEmpty ? fromSku : fromForm;
}

bool proposalPlatformCode(String value) {
  final text = value.trim();
  if (text.isEmpty) return false;
  return RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(text);
}

CatalogRef? _proposalSyncSourceFromField(Object? source) {
  final fromSource = catalogRefOrNull(source);
  if (fromSource != null && fromSource.isNotEmpty) return fromSource;
  if (source is String && source.trim().isNotEmpty) {
    return CatalogRef(code: source.trim(), name: source.trim());
  }
  return null;
}

/// 业务平台：`syncSource` 能提供平台 code 时优先用它。
/// 旧数据把中文名写进 `syncSourceRef.code`（如「出行」）时，不再盖住真正的 code。
CatalogRef? proposalIntakeSyncSourceRefFromJson(Map raw) {
  final fromRef = catalogRefOrNull(raw['syncSourceRef']);
  final fromSource = _proposalSyncSourceFromField(raw['syncSource']);
  if (fromRef == null || fromRef.isEmpty) return fromSource;
  if (fromSource == null || fromSource.isEmpty) return fromRef;
  if (proposalPlatformCode(fromSource.code) &&
      !proposalPlatformCode(fromRef.code)) {
    final name = fromRef.name.trim().isNotEmpty
        ? fromRef.name.trim()
        : fromSource.name.trim();
    return CatalogRef(
      id: fromRef.id ?? fromSource.id,
      idText: fromRef.idText.trim().isNotEmpty
          ? fromRef.idText
          : fromSource.idText,
      code: fromSource.code,
      name: name.isNotEmpty ? name : fromSource.code,
    );
  }
  return fromRef;
}

String proposalIntakeExistingBuiltText(Object? raw) {
  if (raw is Map) {
    final labeled = _existingBuiltFlag(raw['existingBuilt']);
    if (labeled.isNotEmpty) return labeled;
    return _existingBuiltFlag(
      raw['isExistingProduct'] ?? raw['isExistingBuilt'],
    );
  }
  return _existingBuiltFlag(raw);
}

String _existingBuiltFlag(Object? value) {
  if (value is bool) return value ? '是' : '否';
  final text = '$value'.trim();
  if (text.isEmpty || text == 'null') return '';
  final lower = text.toLowerCase();
  if (lower == 'true' || lower == '1' || lower == 'yes' || text == '是') {
    return '是';
  }
  if (lower == 'false' || lower == '0' || lower == 'no' || text == '否') {
    return '否';
  }
  return text;
}

ChannelProductHit? proposalIntakeAssetProductFromJson(
  Map raw, {
  String productName = '',
  CatalogRef? channelRef,
  CatalogRef? syncSourceRef,
}) {
  final direct =
      channelProductHitOrNull(raw['assetProduct']) ??
      channelProductHitOrNull(raw['existingProduct']);
  if (direct != null) return direct;
  final name = productName.trim().isNotEmpty
      ? productName.trim()
      : '${raw['productName'] ?? raw['name'] ?? ''}'.trim();
  final code = '${raw['productCode'] ?? ''}'.trim();
  if (name.isEmpty && code.isEmpty) return null;
  if (proposalIntakeExistingBuiltText(raw) != '是' && code.isEmpty) return null;
  return ChannelProductHit(
    productName: name,
    productCode: code,
    channelId: channelRef?.id,
    channelName: (channelRef?.name ?? '').trim(),
    syncSource: (syncSourceRef?.code ?? '').trim(),
  );
}

/// 产品上的结算渠道：优先自身 [channelRef]，否则从结算明细提升（兼容旧单）。
CatalogRef? proposalIntakeChannelRefFromJson(Map raw) {
  var ref = catalogRefOrNull(raw['channelRef']);
  if (ref != null && ref.isNotEmpty) return ref;
  final name = '${raw['channel'] ?? raw['channelName'] ?? ''}'.trim();
  final code = '${raw['channelCode'] ?? ''}'.trim();
  if (name.isNotEmpty || code.isNotEmpty) {
    return CatalogRef(
      code: code.isEmpty ? name : code,
      name: name.isEmpty ? code : name,
    );
  }
  final settlements = raw['settlements'];
  if (settlements is List) {
    for (final item in settlements) {
      if (item is! Map) continue;
      final fromSettle = catalogRefOrNull(item['channelRef']);
      if (fromSettle != null && fromSettle.isNotEmpty) return fromSettle;
    }
  }
  return null;
}

bool proposalIntakeSettleUsesRatio(ProposalFinanceSettleTerms terms) {
  final code = terms.settleModeRef?.code.trim();
  if (code == '1' || code == '5') return true;
  final mode = terms.settleMode;
  return mode.contains('比例') && !mode.contains('单价');
}

bool proposalIntakeSettleUsesUnitPrice(ProposalFinanceSettleTerms terms) {
  final code = terms.settleModeRef?.code.trim();
  if (code == '2' || code == '5') return true;
  return terms.settleMode.contains('单价');
}

bool proposalIntakeSettleIsTier(ProposalFinanceSettleTerms terms) {
  final code = terms.settleModeRef?.code.trim();
  if (code == '3') return true;
  return terms.settleMode.contains('阶梯');
}

const kProposalDefaultBusinessPlatforms = <String>['能源', '出行'];
const kProposalDefaultUnitPriceFormulas = <String>['按核销统计结算单价', '按销售统计结算单价'];

/// 结算比例怎么填。空字符串是旧数据：直接填比例和单价。
const kProposalSettlePriceModeDirect = 'direct';
const kProposalSettlePriceModeUnit = 'unit';
const kProposalSettlePriceModeTier = 'tier';

/// 结算比例选「按阶梯」后，在这一条下面填的档位。起点单位万元，比例是小数。
class ProposalSettleTier {
  const ProposalSettleTier({this.from = '', this.rate = ''});

  final String from;
  final String rate;

  bool get isEmpty => from.trim().isEmpty && rate.trim().isEmpty;

  Map<String, dynamic> toJson() => {'from': from, 'rate': rate};

  factory ProposalSettleTier.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalSettleTier();
    return ProposalSettleTier(
      from: '${raw['from'] ?? ''}'.trim(),
      rate: '${raw['rate'] ?? ''}'.trim(),
    );
  }
}

/// 结算比例和结算单价只能填一项：填了比例就清掉单价，反之亦然。
ProposalFinanceSettleTerms proposalIntakeApplySettleXor(
  ProposalFinanceSettleTerms terms, {
  String? settleRatio,
  String? settleUnitPrice,
}) {
  var next = terms;
  if (settleRatio != null) {
    final ratio = proposalIntakeNormalizeSettleRatio(settleRatio);
    next = next.copyWith(settleRatio: ratio);
    if (ratio.isNotEmpty) {
      next = next.copyWith(settleUnitPrice: '', settlePrice: '');
    }
  }
  if (settleUnitPrice != null) {
    final price = settleUnitPrice.trim();
    next = next.copyWith(settleUnitPrice: price);
    if (price.isNotEmpty) {
      next = next.copyWith(settleRatio: '', settlePrice: '');
    } else {
      next = next.copyWith(settlePrice: '');
    }
  }
  return next;
}

/// 把后台配置的「能源/出行」绑到资管业务平台，供结算字典和产品搜索用。
CatalogRef proposalIntakeBindSyncSource(
  CatalogRef configured,
  List<CatalogRef> syncSources,
) {
  if (configured.isEmpty || syncSources.isEmpty) return configured;
  final code = configured.code.trim();
  final name = configured.name.trim();
  CatalogRef? hit;
  if (code.isNotEmpty) {
    for (final item in syncSources) {
      if (item.code.trim() == code) {
        hit = item;
        break;
      }
    }
  }
  if (hit == null && name.isNotEmpty) {
    for (final item in syncSources) {
      if (item.name.trim() == name) {
        hit = item;
        break;
      }
    }
  }
  if (hit == null && name.isNotEmpty) {
    for (final item in syncSources) {
      if (item.name.trim().startsWith(name)) {
        hit = item;
        break;
      }
    }
  }
  return hit ?? configured;
}

/// 结算比例只存小数。旧数据带 `%` 的按百分数除以 100，例如 `1%` → `0.01`。
String proposalIntakeNormalizeSettleRatio(Object? raw) {
  var text = '$raw'.trim().replaceAll('％', '%');
  if (text.isEmpty || text == 'null') return '';
  if (!text.contains('%')) return text;
  final cleaned = text.replaceAll('%', '').trim();
  if (cleaned.isEmpty) return '';
  final n = double.tryParse(cleaned);
  if (n == null) return cleaned;
  return _proposalIntakeFormatDecimalRatio(n / 100);
}

/// 裸数字绝对值大于等于 2 时，是旧的百分数写法（`4` = 4%，`98.5` = 98.5%）。
/// 小于 2 的是小数系数：`0.08` = 8%，`1.0333333` = 103.33333%。
bool proposalRatioUsesPercentPoints(double n) => n.abs() >= 2;

/// 卡片上要写成百分数的那个数。`1.0333333` → 103.33333，`0.975` → 97.5，`4` → 4。
double proposalRatioDisplayPercent(double n) {
  if (n == 0 || proposalRatioUsesPercentPoints(n)) return n;
  return n * 100;
}

/// 渠道已有产品的结算比例本身已是小数（如 `0.975`、`1.0333333`），不要再除 100。
/// 仅兼容旧目录里大于等于 2 的百分数写法（如 `98.5` → `0.985`）和带 `%` 的值。
String proposalIntakeSettleRatioFromCatalog(Object? raw) {
  final text = catalogScalarText(raw);
  if (text.isEmpty) return '';
  if (text.contains('%')) return proposalIntakeNormalizeSettleRatio(text);
  final n = double.tryParse(text);
  if (n != null && proposalRatioUsesPercentPoints(n)) {
    return proposalIntakeNormalizeSettleRatio('$text%');
  }
  return proposalIntakeNormalizeSettleRatio(text);
}

String _proposalIntakeFormatDecimalRatio(double n) {
  if (n == 0) return '0';
  var text = n.toStringAsFixed(10);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '');
    text = text.replaceFirst(RegExp(r'\.$'), '');
  }
  return text;
}

/// 结算条款：收入或单条成本共用，字段对齐结算单「结算一」。
class ProposalFinanceSettleTerms {
  const ProposalFinanceSettleTerms({
    this.billType = '',
    this.billTypeRef,
    this.channelRef,
    this.settleMode = '',
    this.settleModeRef,
    this.settleRatio = '',
    this.settleUnitPrice = '',
    this.expectedRedemptionRate = '',
    this.priceMode = '',
    this.promoter = '',
    this.settleTiers = const [],
    this.tierPlans = const [],
    this.scale = '',
    this.scalePeriod = '',
    this.skuIds = const [],
    this.formula = '',
    this.formulaRef,
    this.invoiceType = '',
    this.taxRate = '',
    this.effectiveTime = '',
    this.expireTime = '',
    this.settlePrice = '',
    this.settleRule = '',
    this.counterparty = '',
    this.ourParty = '',
  });

  final String billType;
  final CatalogRef? billTypeRef;
  final CatalogRef? channelRef;
  final String settleMode;
  final CatalogRef? settleModeRef;
  final String settleRatio;
  final String settleUnitPrice;

  /// 用券成本的预计核销率。空表示不折算；填了以后年测算再乘这一档。
  final String expectedRedemptionRate;

  /// 空：跟以前一样直接填比例和单价。direct：固定比例。
  /// unit：按面值，只填结算单价。tier：下面展开阶梯规则。
  final String priceMode;

  /// 推广费要落到哪个推广商。按阶梯时以方案上的推广商为准。
  final String promoter;
  final List<ProposalSettleTier> settleTiers;
  final List<ProposalPromotionTierPlan> tierPlans;

  bool get settleByUnit => priceMode == kProposalSettlePriceModeUnit;

  bool get settleByTier => priceMode == kProposalSettlePriceModeTier;

  /// 产品结算上的销售规模，单位万元。
  final String scale;

  /// 规模口径：空或「年」按年，「月」按 ×12 年化。
  final String scalePeriod;

  /// 项目成本/共用规则关联的渠道产品。
  final List<String> skuIds;
  final String formula;
  final CatalogRef? formulaRef;
  final String invoiceType;
  final String taxRate;
  final String effectiveTime;
  final String expireTime;

  /// 旧字段：结算单价/比例。新数据优先写 settleRatio / settleUnitPrice。
  final String settlePrice;

  /// 旧字段：结算规则。新数据优先写 formula。
  final String settleRule;
  final String counterparty;
  final String ourParty;

  /// 当前结算方式用得上的比例。按面值、按阶梯不把上次的比例算进来。
  String get displayRatio {
    if (settleByTier || settleByUnit) return '';
    if (settleRatio.isNotEmpty) {
      return proposalIntakeNormalizeSettleRatio(settleRatio);
    }
    if (settleUnitPrice.isEmpty &&
        (proposalIntakeSettleUsesRatio(this) || settlePrice.contains('%'))) {
      return proposalIntakeNormalizeSettleRatio(settlePrice);
    }
    return '';
  }

  /// 当前结算方式用得上的单价。固定比例、按阶梯不把上次的单价算进来。
  String get displayUnitPrice {
    if (settleByTier || priceMode == kProposalSettlePriceModeDirect) return '';
    if (settleUnitPrice.isNotEmpty) return settleUnitPrice;
    if (settleRatio.isEmpty &&
        settlePrice.isNotEmpty &&
        !proposalIntakeSettleUsesRatio(this) &&
        !settlePrice.contains('%')) {
      return settlePrice;
    }
    return '';
  }

  bool get isPromotionFee {
    bool hit(String text) {
      final leaf = text.trim().split('/').last.trim();
      return leaf == '推广费';
    }

    return hit(billType) || hit(billTypeRef?.name ?? '');
  }

  /// 推广费必须落到推广商。按阶梯看每个方案，固定比例和按面值看这一条。
  bool get promotionPromoterReady {
    if (!isPromotionFee) return true;
    if (settleByTier) {
      final plans = proposalSettleTierPlans(this);
      if (plans.isEmpty) return promoter.trim().isNotEmpty;
      return plans.every((plan) => plan.promoter.trim().isNotEmpty);
    }
    return promoter.trim().isNotEmpty;
  }

  String get displayFormula {
    if (formulaRef != null && formulaRef!.isNotEmpty) {
      return formulaRef!.name.isNotEmpty
          ? formulaRef!.name
          : formulaRef!.formulaExpression;
    }
    return formula.isNotEmpty ? formula : settleRule;
  }

  String get resolvedPrice {
    if (proposalIntakeSettleUsesUnitPrice(this) &&
        !proposalIntakeSettleUsesRatio(this)) {
      return displayUnitPrice.isNotEmpty ? displayUnitPrice : settlePrice;
    }
    if (proposalIntakeSettleUsesRatio(this) &&
        !proposalIntakeSettleUsesUnitPrice(this)) {
      return displayRatio.isNotEmpty ? displayRatio : settlePrice;
    }
    if (displayRatio.isNotEmpty) return displayRatio;
    if (displayUnitPrice.isNotEmpty) return displayUnitPrice;
    return settlePrice;
  }

  String get resolvedRule => displayFormula;

  bool get isBlank =>
      billType.isEmpty &&
      (billTypeRef == null || billTypeRef!.isEmpty) &&
      (channelRef == null || channelRef!.isEmpty) &&
      settleMode.isEmpty &&
      (settleModeRef == null || settleModeRef!.isEmpty) &&
      settleRatio.isEmpty &&
      settleUnitPrice.isEmpty &&
      priceMode.isEmpty &&
      promoter.isEmpty &&
      expectedRedemptionRate.trim().isEmpty &&
      settleTiers.every((item) => item.isEmpty) &&
      // 只配了推广费阶梯方案的结算行也是有内容的，不能当空行跳过。
      tierPlans.every((plan) => plan.isEmpty) &&
      scale.isEmpty &&
      scalePeriod.isEmpty &&
      skuIds.isEmpty &&
      formula.isEmpty &&
      (formulaRef == null || formulaRef!.isEmpty) &&
      invoiceType.isEmpty &&
      taxRate.isEmpty &&
      effectiveTime.isEmpty &&
      expireTime.isEmpty &&
      settlePrice.isEmpty &&
      settleRule.isEmpty &&
      counterparty.isEmpty &&
      ourParty.isEmpty;

  bool get isComplete =>
      resolvedPrice.isNotEmpty &&
      resolvedRule.isNotEmpty &&
      counterparty.isNotEmpty &&
      ourParty.isNotEmpty &&
      taxRate.isNotEmpty;

  /// 项目成本：有比例或单价就能算，不要求销售结算那套主体和税率。
  /// 选了按阶梯就按阶梯规则算，不再要求这一条再填比例或单价。
  bool get isProjectCostComplete =>
      settleByTier ||
      (settleByUnit
          ? displayUnitPrice.trim().isNotEmpty
          : displayRatio.trim().isNotEmpty ||
                displayUnitPrice.trim().isNotEmpty);

  /// 比例、单价、公式、税率齐了。推广商另看 [promotionPromoterReady]。
  bool get isSettleAmountComplete {
    if (taxRate.isEmpty || resolvedRule.isEmpty) return false;
    if (proposalIntakeSettleIsTier(this) || settleByTier) return true;
    if (settleByUnit) return displayUnitPrice.isNotEmpty;
    return displayRatio.isNotEmpty ||
        displayUnitPrice.isNotEmpty ||
        resolvedPrice.isNotEmpty;
  }

  bool get isSkuComplete =>
      promotionPromoterReady &&
      isSettleAmountComplete &&
      partiesReady &&
      billTypeReady;

  /// 产品结算的收入类型 / 成本类型已选（必填）。
  bool get billTypeReady =>
      billType.trim().isNotEmpty ||
      (billTypeRef != null && billTypeRef!.isNotEmpty);

  /// 我方主体、对方主体都已选（资管字典 code）。每条收入、成本必填。
  bool get partiesReady =>
      ourParty.trim().isNotEmpty && counterparty.trim().isNotEmpty;

  /// 还没选的主体，用于提示文案，如「我方主体、对方主体」。
  String get partiesGapText => [
    if (ourParty.trim().isEmpty) '我方主体',
    if (counterparty.trim().isEmpty) '对方主体',
  ].join('、');

  String get fingerprint => [
    billTypeRef?.identity ?? billType,
    channelRef?.identity ?? '',
    settleModeRef?.identity ?? settleMode,
    displayRatio,
    displayUnitPrice,
    expectedRedemptionRate,
    priceMode,
    promoter,
    settleTiers.map((item) => '${item.from}:${item.rate}').join(','),
    jsonEncode(tierPlans.map((plan) => plan.toJson()).toList()),
    scale,
    scalePeriod,
    skuIds.join(','),
    formulaRef?.identity ?? resolvedRule,
    invoiceType,
    taxRate,
    effectiveTime,
    expireTime,
    counterparty,
    ourParty,
  ].join('|');

  ProposalFinanceSettleTerms copyWith({
    String? billType,
    Object? billTypeRef = _catalogUnset,
    Object? channelRef = _catalogUnset,
    String? settleMode,
    Object? settleModeRef = _catalogUnset,
    String? settleRatio,
    String? settleUnitPrice,
    String? expectedRedemptionRate,
    String? priceMode,
    String? promoter,
    List<ProposalSettleTier>? settleTiers,
    List<ProposalPromotionTierPlan>? tierPlans,
    String? scale,
    String? scalePeriod,
    List<String>? skuIds,
    String? formula,
    Object? formulaRef = _catalogUnset,
    String? invoiceType,
    String? taxRate,
    String? effectiveTime,
    String? expireTime,
    String? settlePrice,
    String? settleRule,
    String? counterparty,
    String? ourParty,
  }) => ProposalFinanceSettleTerms(
    billType: billType ?? this.billType,
    billTypeRef: identical(billTypeRef, _catalogUnset)
        ? this.billTypeRef
        : billTypeRef as CatalogRef?,
    channelRef: identical(channelRef, _catalogUnset)
        ? this.channelRef
        : channelRef as CatalogRef?,
    settleMode: settleMode ?? this.settleMode,
    settleModeRef: identical(settleModeRef, _catalogUnset)
        ? this.settleModeRef
        : settleModeRef as CatalogRef?,
    settleRatio: settleRatio == null
        ? this.settleRatio
        : proposalIntakeNormalizeSettleRatio(settleRatio),
    settleUnitPrice: settleUnitPrice ?? this.settleUnitPrice,
    expectedRedemptionRate:
        expectedRedemptionRate ?? this.expectedRedemptionRate,
    priceMode: priceMode ?? this.priceMode,
    promoter: promoter ?? this.promoter,
    settleTiers: settleTiers ?? this.settleTiers,
    tierPlans: tierPlans ?? this.tierPlans,
    scale: scale ?? this.scale,
    scalePeriod: scalePeriod ?? this.scalePeriod,
    skuIds: skuIds ?? this.skuIds,
    formula: formula ?? this.formula,
    formulaRef: identical(formulaRef, _catalogUnset)
        ? this.formulaRef
        : formulaRef as CatalogRef?,
    invoiceType: invoiceType ?? this.invoiceType,
    taxRate: taxRate ?? this.taxRate,
    effectiveTime: effectiveTime ?? this.effectiveTime,
    expireTime: expireTime ?? this.expireTime,
    settlePrice: settlePrice ?? this.settlePrice,
    settleRule: settleRule ?? this.settleRule,
    counterparty: counterparty ?? this.counterparty,
    ourParty: ourParty ?? this.ourParty,
  );

  ProposalFinanceSettleTerms clearedCatalog({required bool keepManual}) {
    return copyWith(
      channelRef: null,
      billType: keepManual ? billType : '',
      billTypeRef: null,
      settleMode: keepManual ? settleMode : '',
      settleModeRef: null,
      formula: keepManual ? formula : '',
      formulaRef: null,
    );
  }

  Map<String, dynamic> toJson() => {
    'billType': billTypeRef?.name ?? billType,
    'billTypeRef': catalogRefToJson(billTypeRef),
    'channelRef': catalogRefToJson(channelRef),
    'settleMode': settleModeRef?.name ?? settleMode,
    'settleModeRef': catalogRefToJson(settleModeRef),
    'settleRatio': proposalIntakeNormalizeSettleRatio(settleRatio),
    'settleUnitPrice': settleUnitPrice,
    if (expectedRedemptionRate.trim().isNotEmpty)
      'expectedRedemptionRate': expectedRedemptionRate.trim(),
    if (priceMode.isNotEmpty) 'priceMode': priceMode,
    if (promoter.isNotEmpty) 'promoter': promoter,
    if (settleTiers.isNotEmpty)
      'settleTiers': [for (final item in settleTiers) item.toJson()],
    if (tierPlans.isNotEmpty)
      'tierPlans': [for (final item in tierPlans) item.toJson()],
    'scale': scale,
    'scalePeriod': scalePeriod,
    'skuIds': skuIds,
    'formula': displayFormula,
    'formulaRef': catalogRefToJson(formulaRef),
    'invoiceType': invoiceType,
    'taxRate': taxRate,
    'effectiveTime': effectiveTime,
    'expireTime': expireTime,
    'settlePrice': resolvedPrice,
    'settleRule': resolvedRule,
    'counterparty': counterparty,
    'ourParty': ourParty,
  };

  factory ProposalFinanceSettleTerms.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalFinanceSettleTerms();
    String read(String key) => '${raw[key] ?? ''}'.trim();
    return ProposalFinanceSettleTerms(
      billType: read('billType'),
      billTypeRef: catalogRefOrNull(raw['billTypeRef']),
      channelRef: catalogRefOrNull(raw['channelRef']),
      settleMode: read('settleMode'),
      settleModeRef: catalogRefOrNull(raw['settleModeRef']),
      settleRatio: proposalIntakeNormalizeSettleRatio(read('settleRatio')),
      settleUnitPrice: read('settleUnitPrice'),
      expectedRedemptionRate: read('expectedRedemptionRate'),
      promoter: read('promoter'),
      priceMode: switch (read('priceMode')) {
        kProposalSettlePriceModeDirect ||
        kProposalSettlePriceModeUnit ||
        kProposalSettlePriceModeTier => read('priceMode'),
        _ => '',
      },
      tierPlans: [
        for (final rawPlan
            in (raw['tierPlans'] is List ? raw['tierPlans'] as List : const []))
          if (rawPlan is Map) ProposalPromotionTierPlan.fromJson(rawPlan),
      ],
      settleTiers: [
        for (final item
            in (raw['settleTiers'] is List
                ? raw['settleTiers'] as List
                : const <Object?>[]))
          if (item is Map) ProposalSettleTier.fromJson(item),
      ],
      scale: read('scale').isNotEmpty ? read('scale') : read('salesScale'),
      scalePeriod: read('scalePeriod'),
      skuIds: proposalIntakeParseIdList(raw['skuIds']),
      formula: read('formula'),
      formulaRef: catalogRefOrNull(raw['formulaRef']),
      invoiceType: read('invoiceType'),
      taxRate: read('taxRate'),
      effectiveTime: read('effectiveTime'),
      expireTime: read('expireTime'),
      settlePrice: read('settlePrice'),
      settleRule: read('settleRule'),
      counterparty: read('counterparty'),
      ourParty: read('ourParty'),
    );
  }
}

const Object _catalogUnset = Object();

class ProposalFinanceCostLine {
  const ProposalFinanceCostLine({
    required this.id,
    this.name = '',
    this.terms = const ProposalFinanceSettleTerms(),
  });

  final String id;
  final String name;
  final ProposalFinanceSettleTerms terms;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, ...terms.toJson()};

  factory ProposalFinanceCostLine.fromJson(Object? raw) {
    if (raw is! Map) {
      return const ProposalFinanceCostLine(id: '');
    }
    return ProposalFinanceCostLine(
      id: '${raw['id'] ?? ''}'.trim(),
      name: '${raw['name'] ?? ''}'.trim(),
      terms: ProposalFinanceSettleTerms.fromJson(raw),
    );
  }
}

const kProposalFinanceModuleOwnerMain = 'main';
const kProposalFinanceModuleOwnerChildren = 'children';

/// 销售提案的财务数据必须按产品归属保存，不能把主、子产品写进同一份整单汇总。
///
/// `main` 保存主产品合计，`children` 保存全部子产品合计。老单没有
/// `productFinance` 时，主产品仍从顶层旧字段读取，因而可继续查看和编辑。
const kProposalProductFinanceMain = 'main';
const kProposalProductFinanceChildren = 'children';

const _kProposalProductFinanceFields = <String>[
  'businessFormulaCodes',
  'businessSettleRatio',
  'businessFaceValue',
  'salesScale',
  'revenue',
  'revenueManual',
  'revenueFormula',
  'revenueFormulaGroup',
  'financeFormulaTouched',
  'profit',
  'margin',
  'turnoverCash',
  'turnoverTimes',
  'supplySettleMode',
  'supplySettleCycle',
  'supplyPayer',
  'supplyPayAccount',
  'channelSettleMode',
  'channelSettleCycle',
  'channelPayee',
  'channelReceiveAccount',
  'generalBusinessAccount',
  'prepaidAccount',
  'financeRemark',
  'costItems',
  'costItemCodes',
  'costItemAmounts',
  'costItemSettleTerms',
  'costItemFormulas',
  'promotionTiers',
  'projectCost',
  'businessCostItems',
  'businessCostItemCodes',
  'businessCostItemAmounts',
  'businessCostItemSettleTerms',
  'businessCostItemFormulas',
  'businessCostItemRatios',
  'businessCost',
  'operatingCostItems',
  'operatingCostItemCodes',
  'operatingCostItemAmounts',
  'operatingCost',
  'taxCostItems',
  'taxCostItemCodes',
  'taxCostItemAmounts',
  'taxCostItemFormulas',
  'taxCost',
  'rollback',
  'financeModules',
];

String proposalIntakeProductFinanceOwner(Object? raw) =>
    '$raw'.trim() == kProposalProductFinanceChildren
    ? kProposalProductFinanceChildren
    : kProposalProductFinanceMain;

bool proposalIntakeIsProductFinanceField(String key) =>
    _kProposalProductFinanceFields.contains(key);

/// 用户手填的财务字段。估算和接口回包都不能用空值盖掉。
const kProposalUserOwnedFinanceKeys = <String>{
  'businessFormulaCodes',
  'businessSettleRatio',
  'businessFaceValue',
  'turnoverTimes',
  'supplySettleMode',
  'supplySettleCycle',
  'supplyPayer',
  'supplyPayAccount',
  'channelSettleMode',
  'channelSettleCycle',
  'channelPayee',
  'channelReceiveAccount',
  'generalBusinessAccount',
  'prepaidAccount',
  'financeRemark',
  'costItems',
  'costItemCodes',
  'businessCostItems',
  'businessCostItemCodes',
  'operatingCostItems',
  'operatingCostItemCodes',
  'taxCostItems',
  'taxCostItemCodes',
  // 财务按公式测算：所选收入公式、各成本项公式是用户的选择，估算不能覆盖。
  'revenueFormula',
  'revenueFormulaGroup',
  'financeFormulaTouched',
  'promotionTiers',
  'costItemFormulas',
  'businessCostItemFormulas',
  'businessCostItemRatios',
  'taxCostItemFormulas',
  kProposalProductFormulasFormKey,
  'rollback',
  'financeModules',
};

/// 按产品存的公式选择，只在顶层，不进主 / 子产品财务组。
const kProposalProductFormulasFormKey = 'productFormulas';

/// 财务部逐条复核的固定项（不含按产品的公式复核和结算复核）。
const kProposalFinanceLineReviewKeys = <String>[
  'taxCost',
  'turnoverCash',
  'turnoverTimes',
  'supplySettleMode',
  'supplySettleCycle',
  'supplyPayer',
  'supplyPayAccount',
  'channelSettleMode',
  'channelSettleCycle',
  'channelPayee',
  'channelReceiveAccount',
  'generalBusinessAccount',
  'prepaidAccount',
  'financeRemark',
  'proposalSubtitle',
];

/// 按产品复核的公式类：收入、项目成本、税务成本。业务成本由财务部负责人一选，不走逐条复核。
const kProposalProductFormulaReviewKinds = <String>['revenue', 'costItems'];

String proposalIntakeProductFormulaReviewKey(String skuId, String kind) =>
    'sku:$skuId:$kind';

List<String> proposalIntakeProductFormulaReviewKeys(Map<String, dynamic> form) {
  return [
    for (final sku in proposalIntakeAllSellableSkus(form))
      if (sku.id.isNotEmpty)
        for (final kind in kProposalProductFormulaReviewKinds)
          proposalIntakeProductFormulaReviewKey(sku.id, kind),
  ];
}

/// 财务部负责人二要逐条复核完的全部项。
/// 项目成本沿用结算公式，收入、项目成本和税务成本仍需按产品复核，
/// 与服务端的整板块通过校验保持一致。
List<String> proposalIntakeFinanceReviewKeys(Map<String, dynamic> form) => [
  ...kProposalFinanceLineReviewKeys,
  ...proposalIntakeProductFormulaReviewKeys(form),
  ...proposalIntakeSkuSettleReviewKeys(form),
];

/// 采购提案市场手填项。复核锁和估算都不能用旧值/空值盖掉。
const kProposalUserOwnedMarketKeys = <String>{
  'purchaseProducts',
  'supplyProducts',
  'isExistingSupplyProduct',
  'supplierPolicy',
  'salesPolicy',
  'executionPlan',
  'riskPoints',
};

Map<String, dynamic> proposalIntakePreserveUserFinanceEdits({
  required Map<String, dynamic> original,
  required Map<String, dynamic> persist,
}) {
  final out = Map<String, dynamic>.from(persist);
  void apply(
    Map<String, dynamic> target,
    Map<String, dynamic> source, {
    Iterable<String> keys = kProposalUserOwnedFinanceKeys,
  }) {
    for (final key in keys) {
      if (source.containsKey(key)) target[key] = source[key];
    }
  }

  apply(out, original);
  final originalGroups = original['productFinance'] is Map
      ? Map<String, dynamic>.from(original['productFinance'] as Map)
      : <String, dynamic>{};
  final outGroups = out['productFinance'] is Map
      ? Map<String, dynamic>.from(out['productFinance'] as Map)
      : <String, dynamic>{};
  for (final owner in const [
    kProposalProductFinanceMain,
    kProposalProductFinanceChildren,
  ]) {
    final nested = originalGroups[owner] is Map
        ? Map<String, dynamic>.from(originalGroups[owner] as Map)
        : <String, dynamic>{};
    final source = owner == kProposalProductFinanceMain
        ? <String, dynamic>{
            ...nested,
            for (final key in kProposalUserOwnedFinanceKeys)
              if (original.containsKey(key) &&
                  key != kProposalProductFormulasFormKey)
                key: original[key],
          }
        : nested;
    if (source.isEmpty && outGroups[owner] == null) continue;
    final dest = outGroups[owner] is Map
        ? Map<String, dynamic>.from(outGroups[owner] as Map)
        : <String, dynamic>{};
    apply(dest, source);
    outGroups[owner] = dest;
  }
  if (outGroups.isNotEmpty) {
    out['productFinance'] = outGroups;
    final main = outGroups[kProposalProductFinanceMain];
    if (main is Map) {
      apply(out, Map<String, dynamic>.from(main));
    }
  }
  apply(out, original);
  apply(out, original, keys: kProposalUserOwnedMarketKeys);
  final formulas = out[kProposalProductFormulasFormKey];
  if (formulas is Map) {
    final ids = {for (final sku in proposalIntakeAllSellableSkus(out)) sku.id};
    out[kProposalProductFormulasFormKey] = <String, dynamic>{
      for (final entry in formulas.entries)
        if (ids.contains('${entry.key}')) '${entry.key}': entry.value,
    };
  }
  return out;
}

/// 从一份已展开的财务 scope / 顶层表单里抽出产品财务字段。
Map<String, dynamic> proposalIntakePickProductFinanceFields(
  Map<String, dynamic> form,
) {
  return {
    for (final key in _kProposalProductFinanceFields)
      if (form.containsKey(key)) key: form[key],
  };
}

/// Returns one product group's finance data.
///
/// The main group deliberately falls back to top-level fields for old records;
/// a child group never does, preventing legacy whole-order totals being
/// presented as a child-product total.
Map<String, dynamic> proposalIntakeProductFinance(
  Map<String, dynamic> form, {
  required String owner,
}) {
  final resolvedOwner = proposalIntakeProductFinanceOwner(owner);
  final raw = form['productFinance'];
  if (raw is Map && raw[resolvedOwner] is Map) {
    return Map<String, dynamic>.from(raw[resolvedOwner] as Map);
  }
  if (resolvedOwner == kProposalProductFinanceChildren) {
    return <String, dynamic>{};
  }
  return {
    for (final key in _kProposalProductFinanceFields)
      if (form.containsKey(key)) key: form[key],
  };
}

/// Writes only the chosen product group's financial payload.
///
/// Existing top-level main values are retained for API compatibility and old
/// clients. New child values are exclusively nested in `productFinance`.
Map<String, dynamic> proposalIntakeWriteProductFinance(
  Map<String, dynamic> form, {
  required String owner,
  required Map<String, dynamic> finance,
}) {
  final resolvedOwner = proposalIntakeProductFinanceOwner(owner);
  final groups = form['productFinance'] is Map
      ? Map<String, dynamic>.from(form['productFinance'] as Map)
      : <String, dynamic>{};
  groups[resolvedOwner] = Map<String, dynamic>.from(finance);
  final next = Map<String, dynamic>.from(form)..['productFinance'] = groups;
  if (resolvedOwner == kProposalProductFinanceMain) {
    for (final key in _kProposalProductFinanceFields) {
      if (finance.containsKey(key)) next[key] = finance[key];
    }
  }
  return next;
}

const _kProductFinanceScopeDerivedKeys = {
  'salesScale',
  'revenue',
  'profit',
  'margin',
  'turnoverCash',
};

/// Produces an isolated calculation input for one finance group.  Product
/// settlements are filtered before any derived metric is evaluated, so a
/// child-product amount can never inflate the main-product result.
Map<String, dynamic> proposalIntakeProductFinanceScope(
  Map<String, dynamic> form, {
  required String owner,
}) {
  final resolvedOwner = proposalIntakeProductFinanceOwner(owner);
  final finance = proposalIntakeProductFinance(form, owner: resolvedOwner);
  final skus = resolvedOwner == kProposalProductFinanceMain
      ? proposalIntakeSkuDetails(form)
      : proposalIntakeChildProducts(form);
  final skuIds = {for (final sku in skus) sku.id};
  final next = <String, dynamic>{
    ...form,
    for (final entry in finance.entries)
      if (!_kProductFinanceScopeDerivedKeys.contains(entry.key))
        entry.key: entry.value,
    'skuDetails': [for (final sku in skus) sku.toJson()],
    if (resolvedOwner == kProposalProductFinanceChildren)
      '_mainSkus': [
        for (final sku in proposalIntakeSkuDetails(form)) sku.toJson(),
      ],
    'childProducts': const <Map<String, dynamic>>[],
    'channelSkus': const <Map<String, dynamic>>[],
    'products': const <Map<String, dynamic>>[],
    'packs': const <Map<String, dynamic>>[],
    'couponPacks': const <Map<String, dynamic>>[],
    'productFinance': const <String, dynamic>{},
    'sharedSettlements': [
      for (final group in proposalIntakeSharedSettlements(form))
        if (group.skuIds.any(skuIds.contains))
          group
              .copyWith(
                skuIds: [
                  for (final id in group.skuIds)
                    if (skuIds.contains(id)) id,
                ],
              )
              .toJson(),
    ],
  };
  for (final key in _kProductFinanceScopeDerivedKeys) {
    if (resolvedOwner == kProposalProductFinanceMain) {
      if (form.containsKey(key)) {
        next[key] = form[key];
      } else if (finance.containsKey(key)) {
        next[key] = finance[key];
      }
    } else if (finance.containsKey(key)) {
      next[key] = finance[key];
    } else {
      next.remove(key);
    }
  }
  // 主产品顶层字段是提交后的最新值。`productFinance.main` 只在估算回写后
  // 才同步，若这里再盖一层旧的成本多选，第二次勾选会被吃掉。
  if (resolvedOwner == kProposalProductFinanceMain) {
    for (final key in _kProposalProductFinanceFields) {
      if (_kProductFinanceScopeDerivedKeys.contains(key)) continue;
      if (form.containsKey(key)) next[key] = form[key];
    }
  }
  if (resolvedOwner == kProposalProductFinanceChildren) {
    for (final key in _kProposalProductFinanceFields) {
      if (!finance.containsKey(key)) next.remove(key);
    }
  }
  return next;
}

class ProposalFinanceModule {
  const ProposalFinanceModule({
    required this.id,
    this.title = '',
    this.owner = kProposalFinanceModuleOwnerMain,
    this.naturalMonth = '',
    this.projectPeriodStart = '',
    this.projectPeriodEnd = '',
    this.revenue = const ProposalFinanceSettleTerms(),
    this.projectCosts = const [],
    this.businessCosts = const [],
  });

  final String id;
  final String title;

  /// 旧版上线模块归属。新界面按产品财务分组展示，旧数据空值当主产品。
  final String owner;

  /// 是 / 否。否时必须填写项目周期。
  final String naturalMonth;
  final String projectPeriodStart;
  final String projectPeriodEnd;
  final ProposalFinanceSettleTerms revenue;
  final List<ProposalFinanceCostLine> projectCosts;
  final List<ProposalFinanceCostLine> businessCosts;

  bool get usesProjectPeriod => naturalMonth == '否';

  String get projectPeriodLabel {
    if (projectPeriodStart.isEmpty && projectPeriodEnd.isEmpty) return '';
    if (projectPeriodStart.isNotEmpty && projectPeriodEnd.isNotEmpty) {
      return '$projectPeriodStart ~ $projectPeriodEnd';
    }
    return projectPeriodStart.isNotEmpty
        ? projectPeriodStart
        : projectPeriodEnd;
  }

  String get fingerprint {
    final costs = [
      for (final line in projectCosts)
        'P:${line.name}:${line.terms.fingerprint}',
      for (final line in businessCosts)
        'B:${line.name}:${line.terms.fingerprint}',
    ]..sort();
    final period = usesProjectPeriod
        ? '$naturalMonth|$projectPeriodStart|$projectPeriodEnd'
        : naturalMonth;
    return '${owner.isEmpty ? kProposalFinanceModuleOwnerMain : owner}#${revenue.fingerprint}#${costs.join(';')}#$period';
  }

  bool get hasIdentity => !revenue.isBlank;

  bool get revenueComplete => revenue.isComplete;

  bool get periodComplete {
    if (naturalMonth != '是' && naturalMonth != '否') return false;
    if (usesProjectPeriod) {
      return projectPeriodStart.isNotEmpty && projectPeriodEnd.isNotEmpty;
    }
    return true;
  }

  bool get costsComplete {
    for (final line in [...projectCosts, ...businessCosts]) {
      if (line.name.isEmpty || !line.terms.isComplete) return false;
    }
    return true;
  }

  bool get isChildrenOwner =>
      owner.trim() == kProposalFinanceModuleOwnerChildren;

  ProposalFinanceModule copyWith({
    String? title,
    String? owner,
    String? naturalMonth,
    String? projectPeriodStart,
    String? projectPeriodEnd,
    ProposalFinanceSettleTerms? revenue,
    List<ProposalFinanceCostLine>? projectCosts,
    List<ProposalFinanceCostLine>? businessCosts,
  }) => ProposalFinanceModule(
    id: id,
    title: title ?? this.title,
    owner: owner ?? this.owner,
    naturalMonth: naturalMonth ?? this.naturalMonth,
    projectPeriodStart: projectPeriodStart ?? this.projectPeriodStart,
    projectPeriodEnd: projectPeriodEnd ?? this.projectPeriodEnd,
    revenue: revenue ?? this.revenue,
    projectCosts: projectCosts ?? this.projectCosts,
    businessCosts: businessCosts ?? this.businessCosts,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'owner': owner.isEmpty ? kProposalFinanceModuleOwnerMain : owner,
    'naturalMonth': naturalMonth,
    'projectPeriodStart': usesProjectPeriod ? projectPeriodStart : '',
    'projectPeriodEnd': usesProjectPeriod ? projectPeriodEnd : '',
    'revenue': revenue.toJson(),
    'projectCosts': [for (final line in projectCosts) line.toJson()],
    'businessCosts': [for (final line in businessCosts) line.toJson()],
  };

  factory ProposalFinanceModule.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalFinanceModule(id: '');
    List<ProposalFinanceCostLine> lines(Object? value) {
      if (value is! List) return const [];
      return [
        for (final item in value)
          if (item is Map) ProposalFinanceCostLine.fromJson(item),
      ].where((line) => line.id.isNotEmpty || line.name.isNotEmpty).toList();
    }

    return ProposalFinanceModule(
      id: '${raw['id'] ?? ''}'.trim(),
      title: '${raw['title'] ?? ''}'.trim(),
      owner: _financeModuleOwner(raw['owner']),
      naturalMonth: _naturalMonthChoice(raw['naturalMonth']),
      projectPeriodStart: '${raw['projectPeriodStart'] ?? ''}'.trim(),
      projectPeriodEnd: '${raw['projectPeriodEnd'] ?? ''}'.trim(),
      revenue: ProposalFinanceSettleTerms.fromJson(raw['revenue']),
      projectCosts: lines(raw['projectCosts']),
      businessCosts: lines(raw['businessCosts']),
    );
  }
}

class ProposalLaunchRow {
  const ProposalLaunchRow({
    required this.id,
    this.province = '',
    this.faceValue = '',
    this.needFinanceModule = false,
    this.financeModuleId = '',
  });

  final String id;
  final String province;
  final String faceValue;
  final bool needFinanceModule;
  final String financeModuleId;

  bool get isBlank =>
      province.isEmpty && faceValue.isEmpty && !needFinanceModule;

  ProposalLaunchRow copyWith({
    String? province,
    String? faceValue,
    bool? needFinanceModule,
    String? financeModuleId,
  }) => ProposalLaunchRow(
    id: id,
    province: province ?? this.province,
    faceValue: faceValue ?? this.faceValue,
    needFinanceModule: needFinanceModule ?? this.needFinanceModule,
    financeModuleId: financeModuleId ?? this.financeModuleId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'province': province,
    'faceValue': faceValue,
    'needFinanceModule': needFinanceModule,
    'financeModuleId': financeModuleId,
  };

  factory ProposalLaunchRow.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalLaunchRow(id: '');
    return ProposalLaunchRow(
      id: '${raw['id'] ?? ''}'.trim(),
      province: '${raw['province'] ?? ''}'.trim(),
      faceValue: '${raw['faceValue'] ?? ''}'.trim(),
      needFinanceModule: _asBool(raw['needFinanceModule']),
      financeModuleId: '${raw['financeModuleId'] ?? ''}'.trim(),
    );
  }
}

bool _asBool(Object? value) {
  if (value is bool) return value;
  final text = '$value'.trim().toLowerCase();
  return text == 'true' || text == '1' || text == '需要' || text == 'yes';
}

String _naturalMonthChoice(Object? value) {
  if (value is bool) return value ? '是' : '否';
  final text = '$value'.trim();
  if (text.isEmpty || text == 'null') return '';
  final lower = text.toLowerCase();
  if (lower == 'true' || lower == '1' || text == '是' || lower == 'yes') {
    return '是';
  }
  if (lower == 'false' || lower == '0' || text == '否' || lower == 'no') {
    return '否';
  }
  return text;
}

List<ProposalLaunchRow> proposalIntakeLaunchRows(Map<String, dynamic> form) {
  final raw = form['launchRows'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) ProposalLaunchRow.fromJson(item),
  ].where((row) => row.id.isNotEmpty).toList();
}

List<ProposalFinanceModule> proposalIntakeFinanceModules(
  Map<String, dynamic> form,
) {
  final raw = form['financeModules'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) ProposalFinanceModule.fromJson(item),
  ].where((item) => item.id.isNotEmpty).toList();
}

String _financeModuleOwner(Object? raw) {
  final text = '$raw'.trim();
  if (text == kProposalFinanceModuleOwnerChildren) {
    return kProposalFinanceModuleOwnerChildren;
  }
  return kProposalFinanceModuleOwnerMain;
}

List<ProposalFinanceModule> proposalIntakeFinanceModulesOf(
  Map<String, dynamic> form, {
  required String owner,
}) {
  final want = _financeModuleOwner(owner);
  return [
    for (final item in proposalIntakeFinanceModules(form))
      if (_financeModuleOwner(item.owner) == want) item,
  ];
}

String proposalIntakeNewLaunchId() =>
    'lr-${DateTime.now().microsecondsSinceEpoch}';

class ProposalSkuSettleRow {
  const ProposalSkuSettleRow({
    required this.id,
    this.kind = kProposalSkuSettleKindIncome,
    this.terms = const ProposalFinanceSettleTerms(),
  });

  final String id;
  final String kind;
  final ProposalFinanceSettleTerms terms;

  bool get isCost =>
      proposalIntakeNormalizeSkuSettleKind(kind) == kProposalSkuSettleKindCost;

  ProposalSkuSettleRow copyWith({
    String? kind,
    ProposalFinanceSettleTerms? terms,
  }) => ProposalSkuSettleRow(
    id: id,
    kind: kind ?? this.kind,
    terms: terms ?? this.terms,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': proposalIntakeNormalizeSkuSettleKind(kind),
    ...terms.toJson(),
  };

  factory ProposalSkuSettleRow.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalSkuSettleRow(id: '');
    final id = '${raw['id'] ?? ''}'.trim();
    return ProposalSkuSettleRow(
      id: id,
      kind: proposalIntakeNormalizeSkuSettleKind('${raw['kind'] ?? ''}'),
      terms: ProposalFinanceSettleTerms.fromJson(raw),
    );
  }
}

int _proposalIntakeSettleSeq = 0;

/// 同一微秒里连建多条结算时，时间戳会重复，复制后几条结算挤成同一条。
String proposalIntakeNewSkuSettleId() {
  _proposalIntakeSettleSeq += 1;
  return 'st-${DateTime.now().microsecondsSinceEpoch}-$_proposalIntakeSettleSeq';
}

String proposalIntakeNewSharedSettleId() =>
    'ss-${DateTime.now().microsecondsSinceEpoch}';

List<String> proposalIntakeParseIdList(Object? raw) {
  if (raw is! List) return const [];
  final out = <String>[];
  final seen = <String>{};
  for (final item in raw) {
    final id = '$item'.trim();
    if (id.isEmpty || seen.contains(id)) continue;
    seen.add(id);
    out.add(id);
  }
  return out;
}

class ProposalSharedSettleRow {
  const ProposalSharedSettleRow({
    required this.id,
    this.skuIds = const [],
    this.terms = const ProposalFinanceSettleTerms(),
  });

  final String id;
  final List<String> skuIds;
  final ProposalFinanceSettleTerms terms;

  bool get isBlank => skuIds.isEmpty && terms.isBlank;

  ProposalSharedSettleRow copyWith({
    List<String>? skuIds,
    ProposalFinanceSettleTerms? terms,
  }) => ProposalSharedSettleRow(
    id: id,
    skuIds: skuIds ?? this.skuIds,
    terms: terms ?? this.terms,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'skuIds': skuIds,
    ...terms.toJson(),
  };

  factory ProposalSharedSettleRow.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalSharedSettleRow(id: '');
    final id = '${raw['id'] ?? ''}'.trim();
    return ProposalSharedSettleRow(
      id: id,
      skuIds: proposalIntakeParseIdList(raw['skuIds']),
      terms: ProposalFinanceSettleTerms.fromJson(raw),
    );
  }
}

List<ProposalSharedSettleRow> proposalIntakeSharedSettlements(
  Map<String, dynamic> form,
) {
  final raw = form['sharedSettlements'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) ProposalSharedSettleRow.fromJson(item),
  ].where((row) => row.id.isNotEmpty).toList();
}

Set<String> proposalIntakeSharedSettleSkuIds(Map<String, dynamic> form) {
  return {
    for (final row in proposalIntakeSharedSettlements(form)) ...row.skuIds,
  };
}

Set<String> proposalIntakeActiveSharedSettleSkuIds(Map<String, dynamic> form) {
  if (!kProposalSharedSettleEnabled) return const {};
  return proposalIntakeSharedSettleSkuIds(form);
}

bool proposalIntakeHasSupplySettleRatio(Map<String, dynamic> form) {
  for (final product in proposalIntakeSupplyProducts(form)) {
    for (final settle in proposalIntakeSupplySettlements(product)) {
      if (settle.terms.displayRatio.trim().isNotEmpty) return true;
    }
  }
  return false;
}

/// 暂时关闭「共用结算」入口，产品各自填结算。旧数据仍可参与测算。
const kProposalSharedSettleEnabled = false;

/// 暂时关闭「是否已经建产品」勾选与资管已建产品搜索。旧数据仍可展示名称。
const kProposalExistingBuiltEnabled = false;

/// 暂时关闭产品卡片上的渠道设置（业务平台 / 渠道 / 我方供给 / 标签三 / 中油好客）。
const kProposalSkuChannelSettingsEnabled = false;

/// 暂时关闭销售产品卡片上的生效 / 失效日期。
const kProposalSkuDateFieldsEnabled = false;

/// 新增主产品 / 子产品不再单独长出一套科技字段，共用科技部原表单。
const kProposalChildTechEnabled = false;

/// 产品基础「是否回滚」未填时的默认值。
const kProposalDefaultRollback = '不回滚';

String proposalIntakeRollbackValue(Map<String, dynamic> form) {
  final value = '${form['rollback'] ?? ''}'.trim();
  return value.isEmpty ? kProposalDefaultRollback : value;
}

String proposalIntakeSkuRollbackValue(
  ProposalSkuDetailRow sku, {
  Map<String, dynamic>? form,
}) {
  final value = sku.rollback.trim();
  if (value.isNotEmpty) return value;
  if (form != null) return proposalIntakeRollbackValue(form);
  return kProposalDefaultRollback;
}

/// 规模口径暂时只按年填，不开放按月。
const kProposalScalePeriodLockedToYear = true;

/// 规模口径取值：空或「年」按年度值，「月」按 ×12 年化。
const kProposalScalePeriodYear = '年';
const kProposalScalePeriodMonth = '月';
const kProposalScalePeriods = <String>[
  kProposalScalePeriodYear,
  kProposalScalePeriodMonth,
];

/// 年化倍数：按月填写的规模乘 12，其余按年原值。
double proposalScaleAnnualFactor(String period) =>
    period.trim() == kProposalScalePeriodMonth ? 12 : 1;

/// 单条结算条款的年化规模（万元）。
/// 评级、印花税、增值税销项、周转资金一律取年化值，避免按月填写时整体偏 12 倍。
double proposalAnnualizedScale(ProposalFinanceSettleTerms terms) {
  if (terms.scale.trim().isEmpty) return 0;
  return proposalCostAmountValue(terms.scale) *
      proposalScaleAnnualFactor(terms.scalePeriod);
}

double proposalIntakeSkuScaleTotal(ProposalSkuDetailRow sku) {
  var sum = 0.0;
  for (final settle in proposalIntakeSkuSettlements(sku)) {
    if (settle.terms.scale.trim().isEmpty) continue;
    sum += proposalAnnualizedScale(settle.terms);
  }
  return sum;
}

String proposalIntakeSettleLabel(int index, {String kind = '结算'}) {
  const names = ['一', '二', '三', '四', '五', '六', '七', '八', '九', '十'];
  if (index >= 0 && index < names.length) return '$kind${names[index]}';
  return '$kind${index + 1}';
}

/// 挂在某条收入下面的电子券采购款。id 固定为「收入 id-coupon」。
///
/// 页面只填比例、公式、税率和主体，不出现成本类型。提交校验不要把它当成项目成本。
bool proposalIntakeIsIncomeCouponCost(
  ProposalSkuSettleRow row,
  List<ProposalSkuSettleRow> settlements,
) {
  const suffix = '-coupon';
  if (!row.isCost || !row.id.endsWith(suffix)) return false;
  final incomeId = row.id.substring(0, row.id.length - suffix.length);
  if (incomeId.isEmpty) return false;
  return settlements.any((item) => !item.isCost && item.id == incomeId);
}

List<ProposalSkuSettleRow> proposalIntakeSettlementsOf({
  required String id,
  required List<ProposalSkuSettleRow> settlements,
  bool ensureDefault = true,
}) {
  if (settlements.isNotEmpty) return settlements;
  if (!ensureDefault) return const [];
  return [ProposalSkuSettleRow(id: '$id-st-1')];
}

List<ProposalSkuSettleRow> proposalIntakeSkuSettlements(
  ProposalSkuDetailRow row,
) => proposalIntakeSettlementsOf(
  id: row.id,
  settlements: row.settlements,
  ensureDefault: false,
);

ProposalFinanceSettleTerms proposalIntakeTermsFromChannelSettlementItem(
  ChannelProductSettlementItem item, {
  CatalogRef? channelRef,
  List<CatalogRef> formulas = const [],
  List<CatalogRef> billTypes = const [],
}) {
  final settleModeRef = item.settleModeRef;
  final billTypeRef = catalogMatchByCode(item.billTypeRef, billTypes);
  final formulaRef = catalogMatchFormula(
    formulaContent: item.formulaContent,
    settleMethod: item.settleMethod,
    formulas: formulas,
  );
  final invoice = item.invoiceTypeCode.isNotEmpty
      ? item.invoiceTypeCode
      : item.invoiceTypeName;
  final tax = item.taxRateCode.isNotEmpty ? item.taxRateCode : item.taxRateName;
  final ratio = proposalIntakeSettleRatioFromCatalog(item.settlementRatio);
  final unitPrice = catalogScalarText(item.unitPrice);
  return ProposalFinanceSettleTerms(
    billType: billTypeRef?.name ?? '',
    billTypeRef: billTypeRef,
    channelRef: channelRef,
    settleMode: settleModeRef?.name ?? '',
    settleModeRef: settleModeRef,
    settleRatio: ratio,
    settleUnitPrice: unitPrice,
    formula: formulaRef?.name ?? '',
    formulaRef: formulaRef,
    invoiceType: invoice,
    taxRate: tax,
    effectiveTime: catalogDateText(item.effectiveTime),
    expireTime: catalogDateText(item.expireTime),
    settlePrice: ratio.isNotEmpty ? ratio : unitPrice,
    settleRule: formulaRef?.name ?? '',
    counterparty: item.counterpartyEntity,
    ourParty: item.ourEntity,
  );
}

List<ProposalSkuSettleRow> proposalIntakeSettlementsFromChannelCatalog(
  ChannelProductSettlement data, {
  CatalogRef? fallbackChannel,
  List<CatalogRef> formulas = const [],
  List<CatalogRef> billTypes = const [],
}) {
  final channel = fallbackChannel ?? data.channelRef;
  if (data.items.isEmpty) {
    return [
      ProposalSkuSettleRow(
        id: proposalIntakeNewSkuSettleId(),
        terms: ProposalFinanceSettleTerms(channelRef: channel),
      ),
    ];
  }
  return [
    for (var i = 0; i < data.items.length; i++)
      ProposalSkuSettleRow(
        id: 'st-asset-${data.id ?? 0}-${data.items[i].sortNo}-$i',
        terms: proposalIntakeTermsFromChannelSettlementItem(
          data.items[i],
          channelRef: channel,
          formulas: formulas,
          billTypes: billTypes,
        ),
      ),
  ];
}

class ProposalChannelPacketFill {
  const ProposalChannelPacketFill({
    required this.parentSettlements,
    required this.children,
    required this.childQuantities,
  });

  final List<ProposalSkuSettleRow> parentSettlements;
  final List<ProposalSkuDetailRow> children;
  final Map<String, int> childQuantities;

  bool get hasChildren => children.isNotEmpty;
}

/// 把资管券包 packet-items 填进主产品结算和子产品基础信息/结算。
ProposalChannelPacketFill proposalIntakeFillFromChannelPacket(
  ChannelProductPacket packet, {
  required String parentSkuId,
  CatalogRef? parentChannel,
  List<CatalogRef> parentFormulas = const [],
  List<CatalogRef> parentBillTypes = const [],
  CatalogRef? Function(String code)? syncSourceOf,
  List<CatalogRef> Function(String syncSource)? formulasOf,
  List<CatalogRef> Function(String syncSource)? billTypesOf,
  String Function()? newChildId,
}) {
  final parentSettlements = proposalIntakeSettlementsFromChannelCatalog(
    packet.parent,
    fallbackChannel: parentChannel,
    formulas: parentFormulas,
    billTypes: parentBillTypes,
  );
  final children = <ProposalSkuDetailRow>[];
  final quantities = <String, int>{};
  for (final item in packet.items) {
    final id = (newChildId ?? proposalIntakeNewChildSkuId)();
    final sourceCode = item.resolvedSyncSource;
    final sourceRef = sourceCode.isEmpty
        ? null
        : (syncSourceOf?.call(sourceCode) ??
              CatalogRef(code: sourceCode, name: sourceCode));
    final childFormulas = formulasOf?.call(sourceCode) ?? const <CatalogRef>[];
    final childBillTypes =
        billTypesOf?.call(sourceCode) ?? const <CatalogRef>[];
    children.add(
      ProposalSkuDetailRow(
        id: id,
        productName: item.product.label,
        existingBuilt: '是',
        parentSkuId: parentSkuId,
        syncSourceRef: sourceRef,
        channelRef: item.product.channelRef,
        assetProduct: item.product.isEmpty ? null : item.product,
        settlements: proposalIntakeSettlementsFromChannelCatalog(
          item.asSettlement,
          fallbackChannel: item.product.channelRef,
          formulas: childFormulas,
          billTypes: childBillTypes,
        ),
      ),
    );
    quantities[id] = item.quantity < 1 ? 1 : item.quantity;
  }
  return ProposalChannelPacketFill(
    parentSettlements: parentSettlements,
    children: children,
    childQuantities: quantities,
  );
}

List<ProposalSkuDetailRow> proposalIntakeReplacePacketChildren({
  required List<ProposalSkuDetailRow> current,
  required String parentSkuId,
  required List<ProposalSkuDetailRow> packetChildren,
}) {
  return [
    for (final child in current)
      if (child.parentSkuId.isNotEmpty && child.parentSkuId != parentSkuId)
        child,
    ...packetChildren,
  ];
}

/// 券包子项若没带结算行，用该子产品自己的渠道结算规则补上。
ChannelProductPacketItem proposalIntakeHydratePacketItemSettlements(
  ChannelProductPacketItem item,
  ChannelProductSettlement? data,
) {
  if (item.settlementItems.isNotEmpty) return item;
  if (data == null || data.items.isEmpty) return item;
  return item.copyWith(
    product: item.product.isEmpty ? data.product : item.product,
    settlementItems: data.items,
  );
}

bool proposalIntakeSkuHasFilledSettlements(ProposalSkuDetailRow row) {
  return proposalIntakeSkuSettlements(row).any((item) => !item.terms.isBlank);
}

bool proposalIntakeIsExistingBuilt(Map<String, dynamic> form) {
  return proposalIntakeExistingBuiltOverride(form) ??
      proposalIntakeSkuDetails(form).any((item) => item.isExistingBuilt);
}

bool? proposalIntakeExistingBuiltOverride(Map<String, dynamic> form) {
  final raw = form['isExistingBuilt'];
  if (raw is bool) return raw;
  final text = '$raw'.trim().toLowerCase();
  if (text == 'true' || text == '1' || text == '是' || text == 'yes') {
    return true;
  }
  if (text == 'false' || text == '0' || text == '否' || text == 'no') {
    return false;
  }
  return null;
}

List<ProposalFinanceSettleTerms> proposalIntakeMainProductIncomeSettleTerms(
  Map<String, dynamic> form,
) {
  return [
    for (final sku in proposalIntakeSkuDetails(form))
      for (final settle in proposalIntakeSkuSettlements(sku))
        if (!settle.isCost) settle.terms,
  ];
}

List<ProposalSkuSettleRow> proposalIntakeSkuSettlementsOfKind(
  ProposalSkuDetailRow sku, {
  required String kind,
}) {
  final want = proposalIntakeNormalizeSkuSettleKind(kind);
  return [
    for (final settle in proposalIntakeSkuSettlements(sku))
      if (proposalIntakeNormalizeSkuSettleKind(settle.kind) == want) settle,
  ];
}

double proposalIntakeLegacyProductScaleTotal(Map<String, dynamic> form) {
  var sum = 0.0;
  for (final sku in proposalIntakeSkuDetails(form)) {
    sum += proposalIntakeSkuScaleTotal(sku);
  }
  return sum;
}

List<ProposalFinanceSettleTerms> proposalIntakeProductSalesSettleTerms(
  Map<String, dynamic> form,
) {
  final shared = proposalIntakeSharedSettlements(form);
  final covered = proposalIntakeSharedSettleSkuIds(form);
  final skus = {
    for (final sku in proposalIntakeAllSellableSkus(form)) sku.id: sku,
  };
  return [
    for (final group in shared)
      for (final skuId in group.skuIds)
        if (skus[skuId] != null)
          for (final settle in proposalIntakeSkuSettlements(skus[skuId]!))
            if (settle.terms.scale.trim().isNotEmpty)
              group.terms.copyWith(
                scale: settle.terms.scale,
                scalePeriod: settle.terms.scalePeriod,
              ),
    for (final sku in proposalIntakeAllSellableSkus(form))
      if (!covered.contains(sku.id))
        for (final settle in proposalIntakeSkuSettlements(sku)) settle.terms,
  ];
}

bool proposalIntakeHasProductSalesScale(Map<String, dynamic> form) {
  if (proposalIntakeFormHasText(form, 'salesScale')) return true;
  return proposalIntakeLegacyProductScaleTotal(form) > 0;
}

const _kDerivedFinanceMetricKeys = {
  'salesScale',
  'revenue',
  'profit',
  'margin',
};

List<String> proposalIntakeLegacySkuSettleReviewKeys(
  Map<String, dynamic> form,
) {
  return [
    for (final sku in proposalIntakeAllSellableSkus(form))
      for (final settle in proposalIntakeSkuSettlements(sku))
        'skuSettle:${sku.id}:${settle.id}',
    if (kProposalSharedSettleEnabled)
      for (final group in proposalIntakeSharedSettlements(form))
        'sharedSettle:${group.id}:${group.id}',
  ];
}

List<String> proposalIntakeSkuSettleReviewKeys(Map<String, dynamic> form) {
  if (proposalIntakeAllSellableSkus(form).isEmpty &&
      (!kProposalSharedSettleEnabled ||
          proposalIntakeSharedSettlements(form).isEmpty)) {
    return const [];
  }
  return const [kProposalSkuSettlementsReviewKey];
}

bool proposalIntakeSkuSettlementsReviewed(
  Map<String, dynamic> review,
  Map<String, dynamic> form,
) {
  final raw = review['financeItems'];
  final items = raw is Map ? raw : const {};
  if (items[kProposalSkuSettlementsReviewKey] == true) return true;
  final legacy = proposalIntakeLegacySkuSettleReviewKeys(form);
  if (legacy.isEmpty) {
    return proposalIntakeSkuSettleReviewKeys(form).isEmpty;
  }
  for (final key in legacy) {
    if (items[key] != true) return false;
  }
  return true;
}

bool proposalIntakeSkuStarted(ProposalSkuDetailRow sku) {
  return sku.productName.trim().isNotEmpty ||
      sku.couponKind.trim().isNotEmpty ||
      sku.resolvedCouponKind.isNotEmpty ||
      (sku.assetProduct != null && sku.assetProduct!.isNotEmpty);
}

List<String> proposalIntakeSkuSettleIssues(
  Map<String, dynamic> form, {
  bool includeSettlements = true,
  List<ProposalProductType> productTypes = const [],
}) {
  final issues = <String>[];
  issues.addAll(
    _proposalIntakeSkuGroupIssues(
      rows: proposalIntakeSkuDetails(form),
      existingBuilt: proposalIntakeExistingBuiltOverride(form) == true,
      includeSettlements: includeSettlements,
      emptyExistingLabel: '已勾选已建产品，请至少添加一条渠道产品并搜索选择已建产品',
      rowLabel: (i, sku) => sku.productName.isEmpty
          ? '渠道产品第${i + 1}条'
          : '渠道产品「${sku.productName}」',
      covered: proposalIntakeActiveSharedSettleSkuIds(form),
    ),
  );
  final children = proposalIntakeChildProducts(form);
  if (children.isNotEmpty) {
    final mainIds = {for (final sku in proposalIntakeSkuDetails(form)) sku.id};
    for (final child in children) {
      if (child.parentSkuId.isEmpty) {
        issues.add(
          '$kProposalChildProductLabel「${child.displayName.isEmpty ? '未命名' : child.displayName}」请选择关联$kProposalMainProductLabel',
        );
      } else if (!mainIds.contains(child.parentSkuId)) {
        issues.add(
          '$kProposalChildProductLabel「${child.displayName.isEmpty ? '未命名' : child.displayName}」关联的$kProposalMainProductLabel不存在',
        );
      }
      final typeRaw = child.couponKind.trim().isNotEmpty
          ? child.couponKind
          : child.productName;
      if (!proposalIntakeProductTypeKnown(typeRaw, productTypes)) {
        issues.add(
          '$kProposalChildProductLabel${child.displayName.isEmpty ? '第${children.indexOf(child) + 1}条' : '「${child.displayName}」'}请选择类型',
        );
      }
    }
    issues.addAll(
      _proposalIntakeSkuGroupIssues(
        rows: children,
        existingBuilt: proposalIntakeIsChildExistingBuilt(form),
        includeSettlements: includeSettlements,
        emptyExistingLabel:
            '已勾选$kProposalChildProductLabel已建产品，请至少添加一条$kProposalChildProductLabel并搜索选择已建产品',
        rowLabel: (i, sku) => sku.displayName.isEmpty
            ? '$kProposalChildProductLabel第${i + 1}条'
            : '$kProposalChildProductLabel「${sku.displayName}」',
        covered: proposalIntakeActiveSharedSettleSkuIds(form),
      ),
    );
  }
  if (includeSettlements && kProposalSharedSettleEnabled) {
    for (final group in proposalIntakeSharedSettlements(form)) {
      if (group.isBlank) continue;
      if (group.skuIds.isEmpty) {
        issues.add('共用结算请勾选适用的渠道产品');
      }
      if (!group.terms.isSettleAmountComplete) {
        issues.add('共用结算未填完结算方式对应金额、计算公式、税率');
      }
      if (group.terms.isPromotionFee && !group.terms.promotionPromoterReady) {
        issues.add('共用结算请选择推广商');
      }
      if (!group.terms.partiesReady) {
        issues.add('共用结算请选择${group.terms.partiesGapText}');
      }
    }
  }
  return issues;
}

List<String> _proposalIntakeSkuGroupIssues({
  required List<ProposalSkuDetailRow> rows,
  required bool existingBuilt,
  required bool includeSettlements,
  required String emptyExistingLabel,
  required String Function(int index, ProposalSkuDetailRow sku) rowLabel,
  required Set<String> covered,
}) {
  final issues = <String>[];
  if (kProposalExistingBuiltEnabled && existingBuilt && rows.isEmpty) {
    issues.add(emptyExistingLabel);
  }
  for (var i = 0; i < rows.length; i++) {
    final sku = rows[i];
    if (!proposalIntakeSkuStarted(sku)) continue;
    if (sku.supplierCodes.trim().isEmpty) {
      issues.add('${rowLabel(i, sku)}请填写供应商编码');
    }
  }
  for (var i = 0; i < rows.length; i++) {
    final sku = rows[i];
    final name = rowLabel(i, sku);
    if (kProposalExistingBuiltEnabled &&
        (existingBuilt || sku.isExistingBuilt)) {
      if (sku.syncSourceCode.isEmpty) {
        issues.add('$name请选择业务平台');
      }
      if (sku.assetProduct == null || sku.assetProduct!.isEmpty) {
        issues.add('$name请搜索并选择已建产品');
      }
    }
  }
  if (!includeSettlements) return issues;
  for (var i = 0; i < rows.length; i++) {
    final sku = rows[i];
    if (!(kProposalExistingBuiltEnabled &&
            (existingBuilt || sku.isExistingBuilt)) &&
        !proposalIntakeSkuStarted(sku)) {
      continue;
    }
    if (covered.contains(sku.id)) continue;
    final name = rowLabel(i, sku);
    final settlements = proposalIntakeSkuSettlements(sku);
    for (var j = 0; j < settlements.length; j++) {
      final couponCost = proposalIntakeIsIncomeCouponCost(
        settlements[j],
        settlements,
      );
      final label = couponCost
          ? '电子券采购款'
          : proposalIntakeSettleLabel(
              j,
              kind: settlements[j].isCost ? '成本' : '收入',
            );
      final terms = settlements[j].terms;
      if (!terms.isSettleAmountComplete) {
        issues.add('$name$label未填完结算比例或单价、计算公式、税率');
      }
      if (terms.isPromotionFee && !terms.promotionPromoterReady) {
        issues.add('$name$label请选择推广商');
      }
      // 电子券采购款不选成本类型，页面上也没有这个字段。
      if (!couponCost && !terms.billTypeReady) {
        issues.add('$name$label请选择${settlements[j].isCost ? '成本类型' : '收入类型'}');
      }
      if (!terms.partiesReady) {
        issues.add('$name$label请选择${terms.partiesGapText}');
      }
    }
  }
  return issues;
}

class ProposalSkuDetailRow {
  const ProposalSkuDetailRow({
    required this.id,
    this.productName = '',
    this.couponKind = '',
    this.faceValue = '',
    this.productCategoryL1 = '',
    this.productCategoryL2 = '',
    this.channelCategoryL1 = '',
    this.channelCategoryL2 = '',
    this.channelCategoryL1Ref,
    this.channelCategoryL2Ref,
    this.syncZhongyouHaoke = '',
    this.effectiveDate = '',
    this.expireDate = '',
    this.supplierCodes = '',
    this.inventoryQty = '',
    this.syncSourceRef,
    this.institutionRef,
    this.channelRef,
    this.existingBuilt = '',
    this.assetProduct,
    this.parentSkuId = '',
    this.rollback = '',
    this.platformStatus = '',
    this.partnerProductCode = '',
    this.platformMessage = '',
    this.remark = '',
    this.province = '',
    this.annualScale = '',
    this.settlements = const [],
  });

  final String id;
  final String productName;
  final String couponKind;
  final String faceValue;
  final String productCategoryL1;
  final String productCategoryL2;
  final String channelCategoryL1;
  final String channelCategoryL2;
  final CatalogRef? channelCategoryL1Ref;
  final CatalogRef? channelCategoryL2Ref;
  final String syncZhongyouHaoke;
  final String effectiveDate;
  final String expireDate;
  final String supplierCodes;
  final String inventoryQty;
  final CatalogRef? syncSourceRef;
  final CatalogRef? institutionRef;
  final CatalogRef? channelRef;
  final String existingBuilt;
  final ChannelProductHit? assetProduct;

  /// 子产品关联的主产品 id。主产品自身保持为空。
  final String parentSkuId;

  /// 该产品是否回滚，缺省按 [kProposalDefaultRollback]。
  final String rollback;

  /// 业务平台配置状态，缺省为待配置。
  final String platformStatus;

  /// 资管回写的业务平台产品编码。
  final String partnerProductCode;

  /// 接口一失败或接口二回写的说明。
  final String platformMessage;

  /// 业务产品说明，选填。
  final String remark;

  /// 这个产品归属的省份，取市场部标签二里已选的一项。
  final String province;

  /// 勾选「按产品填规模」后，这个产品自己的年化规模（万元）。未勾选时不参与测算。
  final String annualScale;
  final List<ProposalSkuSettleRow> settlements;

  String get syncSourceCode => (syncSourceRef?.code ?? '').trim();
  String get institutionCode => (institutionRef?.code ?? '').trim();
  String get institutionName => (institutionRef?.name ?? '').trim();
  String get channelCode => (channelRef?.code ?? '').trim();
  String get channelName => (channelRef?.name ?? '').trim();
  CatalogRef? get resolvedChannelCategoryL1 =>
      proposalIntakeResolvedCategoryRef(
        channelCategoryL1Ref,
        channelCategoryL1,
      );
  CatalogRef? get resolvedChannelCategoryL2 =>
      proposalIntakeResolvedCategoryRef(
        channelCategoryL2Ref,
        channelCategoryL2,
      );
  bool get isExistingBuilt => existingBuilt.trim() == '是';

  String get resolvedCouponKind => proposalIntakeNormalizeCouponKind(
    couponKind.isNotEmpty ? couponKind : productName,
  );

  String get displayName {
    // 手填名称优先。复制后改名时，已建产品上还留着旧名，不能再拿它覆盖。
    final name = productName.trim();
    if (name.isNotEmpty) return name;
    final fromHit = (assetProduct?.label ?? '').trim();
    if (fromHit.isNotEmpty) return fromHit;
    return resolvedCouponKind;
  }

  bool get isBlank =>
      productName.isEmpty &&
      couponKind.isEmpty &&
      faceValue.isEmpty &&
      productCategoryL1.isEmpty &&
      productCategoryL2.isEmpty &&
      channelCategoryL1.isEmpty &&
      channelCategoryL2.isEmpty &&
      (channelCategoryL1Ref == null || channelCategoryL1Ref!.isEmpty) &&
      (channelCategoryL2Ref == null || channelCategoryL2Ref!.isEmpty) &&
      syncZhongyouHaoke.isEmpty &&
      effectiveDate.isEmpty &&
      expireDate.isEmpty &&
      supplierCodes.isEmpty &&
      inventoryQty.isEmpty &&
      (syncSourceRef == null || syncSourceRef!.isEmpty) &&
      (institutionRef == null || institutionRef!.isEmpty) &&
      (channelRef == null || channelRef!.isEmpty) &&
      existingBuilt.isEmpty &&
      (assetProduct == null || assetProduct!.isEmpty) &&
      parentSkuId.isEmpty &&
      remark.isEmpty &&
      province.isEmpty &&
      annualScale.isEmpty;

  ProposalSkuDetailRow copyWith({
    String? id,
    String? productName,
    String? couponKind,
    String? faceValue,
    String? productCategoryL1,
    String? productCategoryL2,
    String? channelCategoryL1,
    String? channelCategoryL2,
    Object? channelCategoryL1Ref = _catalogUnset,
    Object? channelCategoryL2Ref = _catalogUnset,
    String? syncZhongyouHaoke,
    String? effectiveDate,
    String? expireDate,
    String? supplierCodes,
    String? inventoryQty,
    Object? syncSourceRef = _catalogUnset,
    Object? institutionRef = _catalogUnset,
    Object? channelRef = _catalogUnset,
    String? existingBuilt,
    Object? assetProduct = _catalogUnset,
    String? parentSkuId,
    String? rollback,
    String? platformStatus,
    String? partnerProductCode,
    String? platformMessage,
    String? remark,
    String? province,
    String? annualScale,
    List<ProposalSkuSettleRow>? settlements,
  }) => ProposalSkuDetailRow(
    id: id ?? this.id,
    productName: productName ?? this.productName,
    couponKind: couponKind ?? this.couponKind,
    faceValue: faceValue ?? this.faceValue,
    productCategoryL1: productCategoryL1 ?? this.productCategoryL1,
    productCategoryL2: productCategoryL2 ?? this.productCategoryL2,
    channelCategoryL1: channelCategoryL1 ?? this.channelCategoryL1,
    channelCategoryL2: channelCategoryL2 ?? this.channelCategoryL2,
    channelCategoryL1Ref: identical(channelCategoryL1Ref, _catalogUnset)
        ? this.channelCategoryL1Ref
        : channelCategoryL1Ref as CatalogRef?,
    channelCategoryL2Ref: identical(channelCategoryL2Ref, _catalogUnset)
        ? this.channelCategoryL2Ref
        : channelCategoryL2Ref as CatalogRef?,
    syncZhongyouHaoke: syncZhongyouHaoke ?? this.syncZhongyouHaoke,
    effectiveDate: effectiveDate ?? this.effectiveDate,
    expireDate: expireDate ?? this.expireDate,
    supplierCodes: supplierCodes ?? this.supplierCodes,
    inventoryQty: inventoryQty ?? this.inventoryQty,
    syncSourceRef: identical(syncSourceRef, _catalogUnset)
        ? this.syncSourceRef
        : syncSourceRef as CatalogRef?,
    institutionRef: identical(institutionRef, _catalogUnset)
        ? this.institutionRef
        : institutionRef as CatalogRef?,
    channelRef: identical(channelRef, _catalogUnset)
        ? this.channelRef
        : channelRef as CatalogRef?,
    existingBuilt: existingBuilt ?? this.existingBuilt,
    assetProduct: identical(assetProduct, _catalogUnset)
        ? this.assetProduct
        : assetProduct as ChannelProductHit?,
    parentSkuId: parentSkuId ?? this.parentSkuId,
    rollback: rollback ?? this.rollback,
    platformStatus: platformStatus ?? this.platformStatus,
    partnerProductCode: partnerProductCode ?? this.partnerProductCode,
    platformMessage: platformMessage ?? this.platformMessage,
    remark: remark ?? this.remark,
    province: province ?? this.province,
    annualScale: annualScale ?? this.annualScale,
    settlements: settlements ?? this.settlements,
  );

  ProposalSkuDetailRow applyAssetProduct(
    ChannelProductHit? hit, {
    List<ProposalSkuSettleRow>? settlements,
  }) {
    if (hit == null || hit.isEmpty) {
      return copyWith(
        assetProduct: null,
        productName: '',
        settlements: settlements ?? const [],
      );
    }
    final name = hit.label.isNotEmpty ? hit.label : productName;
    var nextSync = syncSourceRef;
    if ((nextSync == null || nextSync.isEmpty) &&
        hit.syncSource.trim().isNotEmpty) {
      nextSync = CatalogRef(
        code: hit.syncSource.trim(),
        name: hit.syncSource.trim(),
      );
    }
    // 已建产品只回补名称和结算，不覆盖用户选的渠道。
    return copyWith(
      assetProduct: hit,
      productName: name,
      syncSourceRef: nextSync,
      settlements: settlements == null
          ? this.settlements
          : [
              for (final item in settlements)
                item.copyWith(
                  terms: item.terms.copyWith(channelRef: channelRef),
                ),
            ],
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'productName': productName.trim().isNotEmpty
        ? productName.trim()
        : (resolvedCouponKind.isNotEmpty
              ? resolvedCouponKind
              : (assetProduct?.label ?? '')),
    'couponKind': resolvedCouponKind,
    'faceValue': faceValue,
    'productCategoryL1': productCategoryL1,
    'productCategoryL2': productCategoryL2,
    'channelCategoryL1': proposalIntakeCategoryLabel(
      resolvedChannelCategoryL1,
      channelCategoryL1,
    ),
    'channelCategoryL2': proposalIntakeCategoryLabel(
      resolvedChannelCategoryL2,
      channelCategoryL2,
    ),
    'channelCategoryL1Ref': catalogRefToJson(resolvedChannelCategoryL1),
    'channelCategoryL2Ref': catalogRefToJson(resolvedChannelCategoryL2),
    'syncZhongyouHaoke': syncZhongyouHaoke,
    'effectiveDate': effectiveDate,
    'expireDate': expireDate,
    'supplierCodes': supplierCodes,
    'inventoryQty': inventoryQty,
    'syncSource': syncSourceCode,
    'syncSourceRef': catalogRefToJson(syncSourceRef),
    'institution': institutionName,
    'institutionCode': institutionCode,
    'institutionRef': catalogRefToJson(institutionRef),
    'channel': channelName,
    'channelCode': channelCode,
    'channelRef': catalogRefToJson(channelRef),
    'existingBuilt': existingBuilt,
    'assetProduct': assetProduct?.toJson(),
    'parentSkuId': parentSkuId,
    'rollback': rollback.trim(),
    'platformStatus': normalizeProposalSkuPlatformStatus(platformStatus),
    'partnerProductCode': partnerProductCode.trim(),
    'platformMessage': platformMessage.trim(),
    'remark': remark.trim(),
    'province': province.trim(),
    'annualScale': annualScale.trim(),
    'settlements': [
      for (final item in settlements)
        item
            .copyWith(terms: item.terms.copyWith(channelRef: channelRef))
            .toJson(),
    ],
  };

  factory ProposalSkuDetailRow.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalSkuDetailRow(id: '');
    var syncRef = proposalIntakeSyncSourceRefFromJson(raw);
    var institution = catalogRefOrNull(raw['institutionRef']);
    if (institution == null) {
      final name = '${raw['institution'] ?? raw['institutionName'] ?? ''}'
          .trim();
      final code = '${raw['institutionCode'] ?? ''}'.trim();
      if (name.isNotEmpty || code.isNotEmpty) {
        institution = CatalogRef(
          code: code.isEmpty ? name : code,
          name: name.isEmpty ? code : name,
        );
      }
    }
    var productName = '${raw['productName'] ?? raw['name'] ?? ''}'.trim();
    var channelRef = proposalIntakeChannelRefFromJson(raw);
    var asset = proposalIntakeAssetProductFromJson(
      raw,
      productName: productName,
      channelRef: channelRef,
      syncSourceRef: syncRef,
    );
    if (productName.isEmpty) productName = asset?.label ?? '';
    channelRef ??= asset?.channelRef;
    final l1Ref = proposalIntakeResolvedCategoryRef(
      catalogRefOrNull(raw['channelCategoryL1Ref']),
      '${raw['channelCategoryL1'] ?? ''}'.trim(),
    );
    final l2Ref = proposalIntakeResolvedCategoryRef(
      catalogRefOrNull(raw['channelCategoryL2Ref']),
      '${raw['channelCategoryL2'] ?? ''}'.trim(),
    );
    return ProposalSkuDetailRow(
      id: '${raw['id'] ?? ''}'.trim(),
      productName: productName,
      couponKind: proposalIntakeNormalizeCouponKind(
        '${raw['couponKind'] ?? ''}'.trim().isNotEmpty
            ? '${raw['couponKind'] ?? ''}'
            : productName,
      ),
      faceValue: '${raw['faceValue'] ?? raw['skuFaceValue'] ?? ''}'.trim(),
      productCategoryL1: '${raw['productCategoryL1'] ?? ''}'.trim(),
      productCategoryL2: '${raw['productCategoryL2'] ?? ''}'.trim(),
      channelCategoryL1: (l1Ref?.name ?? '${raw['channelCategoryL1'] ?? ''}')
          .trim(),
      channelCategoryL2: (l2Ref?.name ?? '${raw['channelCategoryL2'] ?? ''}')
          .trim(),
      channelCategoryL1Ref: l1Ref,
      channelCategoryL2Ref: l2Ref,
      syncZhongyouHaoke: '${raw['syncZhongyouHaoke'] ?? ''}'.trim(),
      effectiveDate:
          '${raw['effectiveDate'] ?? raw['productEffectiveDate'] ?? ''}'.trim(),
      expireDate: '${raw['expireDate'] ?? raw['productExpireDate'] ?? ''}'
          .trim(),
      supplierCodes: '${raw['supplierCodes'] ?? ''}'.trim(),
      inventoryQty: '${raw['inventoryQty'] ?? ''}'.trim(),
      syncSourceRef: syncRef,
      institutionRef: institution,
      channelRef: channelRef,
      existingBuilt: proposalIntakeExistingBuiltText(raw),
      assetProduct: asset,
      parentSkuId: '${raw['parentSkuId'] ?? ''}'.trim(),
      rollback: '${raw['rollback'] ?? ''}'.trim(),
      platformStatus: normalizeProposalSkuPlatformStatus(
        '${raw['platformStatus'] ?? ''}',
      ),
      partnerProductCode: '${raw['partnerProductCode'] ?? ''}'.trim(),
      platformMessage: '${raw['platformMessage'] ?? raw['message'] ?? ''}'
          .trim(),
      remark: '${raw['remark'] ?? ''}'.trim(),
      province: '${raw['province'] ?? ''}'.trim(),
      annualScale: '${raw['annualScale'] ?? ''}'.trim(),
      settlements: [
        for (final item
            in raw['settlements'] is List
                ? raw['settlements'] as List
                : const [])
          if (item is Map) ProposalSkuSettleRow.fromJson(item),
      ].where((item) => item.id.isNotEmpty).toList(),
    );
  }
}

ProposalSkuDetailRow? proposalIntakeLegacySkuDetail(Map<String, dynamic> form) {
  String read(String key) => '${form[key] ?? ''}'.trim();
  final row = ProposalSkuDetailRow(
    id: 'sku-legacy',
    productName: read('productName'),
    faceValue: read('skuFaceValue'),
    productCategoryL1: read('productCategoryL1'),
    productCategoryL2: read('productCategoryL2'),
    channelCategoryL1: read('channelCategoryL1'),
    channelCategoryL2: read('channelCategoryL2'),
    syncZhongyouHaoke: read('syncZhongyouHaoke'),
    effectiveDate: read('productEffectiveDate'),
    expireDate: read('productExpireDate'),
    supplierCodes: read('supplierCodes'),
    inventoryQty: read('inventoryQty'),
  );
  return row.isBlank ? null : row;
}

List<ProposalSkuDetailRow> _parseSkuDetailRows(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) ProposalSkuDetailRow.fromJson(item),
  ].where((row) => row.id.isNotEmpty).toList();
}

List<T> _preferFilledCatalogRows<T>({
  required List<T> primary,
  required List<T> aliases,
  required String Function(T row) idOf,
  required bool Function(T row) isBlank,
}) {
  if (primary.isEmpty) return aliases;
  if (aliases.isEmpty) return primary;
  if (primary.every(isBlank) && aliases.any((row) => !isBlank(row))) {
    return aliases;
  }
  final aliasById = {for (final row in aliases) idOf(row): row};
  return [
    for (final row in primary)
      if (isBlank(row) && aliasById[idOf(row)] != null)
        aliasById[idOf(row)]!
      else
        row,
  ];
}

const _proposalIntakePlatformKeys = {
  'platformStatus',
  'partnerProductCode',
  'platformMessage',
};

/// 复制提案正文。渠道产品的平台同步结果清空，避免新提案沿用旧的建品状态。
Map<String, dynamic> proposalIntakeDuplicateForm(Map<String, dynamic> form) {
  final decoded = jsonDecode(jsonEncode(form));
  if (decoded is! Map) return {};
  final copy = Map<String, dynamic>.from(decoded);
  for (final key in [
    'skuDetails',
    'childProducts',
    'channelSkus',
    'products',
  ]) {
    final raw = copy[key];
    if (raw is! List) continue;
    copy[key] = [
      for (final item in raw)
        if (item is Map)
          _proposalIntakeClearPlatformFields(Map<String, dynamic>.from(item))
        else
          item,
    ];
  }
  return copy;
}

Map<String, dynamic> _proposalIntakeClearPlatformFields(
  Map<String, dynamic> row,
) {
  for (final key in _proposalIntakePlatformKeys) {
    if (row.containsKey(key)) row[key] = '';
  }
  return row;
}

/// 改名后同步已建产品上的名称，避免卡片标题继续显示复制来的旧名。
ChannelProductHit? proposalIntakeAssetProductNamed(
  ChannelProductHit? hit,
  String name,
) {
  if (hit == null || hit.isEmpty) return hit;
  final next = name.trim();
  if (next.isEmpty || hit.productName.trim() == next) return hit;
  return ChannelProductHit(
    id: hit.id,
    idText: hit.idText,
    productCode: hit.productCode,
    productName: next,
    channelId: hit.channelId,
    channelName: hit.channelName,
    supplierId: hit.supplierId,
    supplierCode: hit.supplierCode,
    supplierName: hit.supplierName,
    syncSource: hit.syncSource,
    submitStatus: hit.submitStatus,
  );
}

ProposalSkuDetailRow proposalIntakeCloneSkuProduct(
  ProposalSkuDetailRow source, {
  required String id,
  String? productName,
  String? parentSkuId,
}) {
  final name = productName ?? source.productName;
  return source.copyWith(
    id: id,
    productName: name,
    assetProduct: proposalIntakeAssetProductNamed(source.assetProduct, name),
    parentSkuId: parentSkuId ?? source.parentSkuId,
    platformStatus: '',
    partnerProductCode: '',
    platformMessage: '',
    settlements: proposalIntakeRetagSettlements(
      proposalIntakeSkuSettlements(source),
      proposalIntakeNewSkuSettleId,
    ),
  );
}

/// 复制结算并换成新 id。挂在收入下的用券成本仍用「新收入 id-coupon」。
List<ProposalSkuSettleRow> proposalIntakeRetagSettlements(
  List<ProposalSkuSettleRow> source,
  String Function() nextId,
) {
  const suffix = '-coupon';
  final idMap = <String, String>{};
  for (final item in source) {
    if (proposalIntakeIsIncomeCouponCost(item, source)) continue;
    idMap[item.id] = nextId();
  }
  return [
    for (final item in source)
      ProposalSkuSettleRow(
        id: proposalIntakeIsIncomeCouponCost(item, source)
            ? '${idMap[item.id.substring(0, item.id.length - suffix.length)] ?? nextId()}$suffix'
            : idMap[item.id]!,
        kind: item.kind,
        terms: item.terms,
      ),
  ];
}

String proposalIntakeCopiedProductName(
  String name,
  List<ProposalSkuDetailRow> existing,
) {
  final base = name.trim().isEmpty ? '未命名' : name.trim();
  final taken = {for (final row in existing) row.productName.trim()};
  if (!taken.contains(base)) return base;
  const suffix = '（副本）';
  if (!taken.contains('$base$suffix')) return '$base$suffix';
  var i = 2;
  while (taken.contains('$base（副本$i）')) {
    i++;
  }
  return '$base（副本$i）';
}

class ProposalIntakeProductCopy {
  const ProposalIntakeProductCopy({
    required this.mains,
    required this.children,
    required this.quantities,
    this.formulaSources = const {},
  });

  final List<ProposalSkuDetailRow> mains;
  final List<ProposalSkuDetailRow> children;
  final Map<String, int> quantities;

  /// 新产品 id → 被复制的产品 id。收入公式按这个挂到新产品上。
  final Map<String, String> formulaSources;
}

/// 按数量复制一条业务产品。关联产品和双方结算一并复制，并换成新 id。
ProposalIntakeProductCopy proposalIntakeCopyBusinessProducts({
  required ProposalSkuDetailRow source,
  required int count,
  required List<ProposalSkuDetailRow> mains,
  required List<ProposalSkuDetailRow> children,
  required Map<String, int> quantities,
  int idSeed = 0,
}) {
  final nextMains = [...mains];
  final nextChildren = [...children];
  final nextQuantities = Map<String, int>.from(quantities);
  final formulaSources = <String, String>{};
  if (count < 1) {
    return ProposalIntakeProductCopy(
      mains: nextMains,
      children: nextChildren,
      quantities: nextQuantities,
    );
  }
  final linked = [
    for (final row in children)
      if (row.parentSkuId == source.id) row,
  ];
  var seq = idSeed;
  String nid(String prefix) {
    seq += 1;
    return '$prefix-copy-$seq';
  }

  ProposalSkuDetailRow retagSettlements(ProposalSkuDetailRow row) {
    return row.copyWith(
      settlements: proposalIntakeRetagSettlements(
        proposalIntakeSkuSettlements(row),
        () => nid('st'),
      ),
    );
  }

  /// 结算里勾的「适用产品」指向源产品和它的关联产品时，换成这一份副本自己的 id。
  ProposalSkuDetailRow remapSkuRefs(
    ProposalSkuDetailRow row,
    Map<String, String> ids,
  ) {
    final settlements = proposalIntakeSkuSettlements(row);
    if (!settlements.any((item) => item.terms.skuIds.any(ids.containsKey))) {
      return row;
    }
    return row.copyWith(
      settlements: [
        for (final item in settlements)
          item.terms.skuIds.any(ids.containsKey)
              ? item.copyWith(
                  terms: item.terms.copyWith(
                    skuIds: [for (final id in item.terms.skuIds) ids[id] ?? id],
                  ),
                )
              : item,
      ],
    );
  }

  for (var i = 0; i < count; i++) {
    final mainId = nid('sku');
    formulaSources[mainId] = source.id;
    final mainIndex = nextMains.length;
    final childStart = nextChildren.length;
    final ids = <String, String>{source.id: mainId};
    nextMains.add(
      retagSettlements(
        proposalIntakeCloneSkuProduct(
          source,
          id: mainId,
          productName: proposalIntakeCopiedProductName(
            source.productName,
            nextMains,
          ),
          parentSkuId: '',
        ),
      ),
    );
    for (final child in linked) {
      final childId = nid('child');
      formulaSources[childId] = child.id;
      nextChildren.add(
        retagSettlements(
          proposalIntakeCloneSkuProduct(
            child,
            id: childId,
            parentSkuId: mainId,
          ),
        ),
      );
      ids[child.id] = childId;
      final qty = quantities[child.id];
      nextQuantities[childId] = qty == null || qty < 1 ? 1 : qty;
    }
    nextMains[mainIndex] = remapSkuRefs(nextMains[mainIndex], ids);
    for (var c = childStart; c < nextChildren.length; c++) {
      nextChildren[c] = remapSkuRefs(nextChildren[c], ids);
    }
  }
  return ProposalIntakeProductCopy(
    mains: nextMains,
    children: nextChildren,
    quantities: nextQuantities,
    formulaSources: formulaSources,
  );
}

/// 复制产品后，供给结算里勾了源产品的「适用产品」，把副本也勾上。
///
/// 不勾的话，副本不在任何一条供给结算的适用范围里，采购成本和源产品对不上。
/// [newToSource] 是新产品 id → 被复制的产品 id。
Map<String, dynamic> proposalIntakeLinkCopiedSupplySkus(
  Map<String, dynamic> form, {
  required Map<String, String> newToSource,
}) {
  if (newToSource.isEmpty) return form;
  final copiesOf = <String, List<String>>{};
  for (final item in newToSource.entries) {
    copiesOf.putIfAbsent(item.value, () => []).add(item.key);
  }
  final products = proposalIntakeSupplyProducts(form);
  var changed = false;
  final next = [
    for (final product in products)
      () {
        final settlements = proposalIntakeSupplySettlements(product);
        if (!settlements.any(
          (item) => item.terms.skuIds.any(copiesOf.containsKey),
        )) {
          return product;
        }
        changed = true;
        return product.copyWith(
          settlements: [
            for (final item in settlements)
              item.terms.skuIds.any(copiesOf.containsKey)
                  ? item.copyWith(
                      terms: item.terms.copyWith(
                        skuIds: {
                          ...item.terms.skuIds,
                          for (final id in item.terms.skuIds) ...?copiesOf[id],
                        }.toList(),
                      ),
                    )
                  : item,
          ],
        );
      }(),
  ];
  if (!changed) return form;
  return Map<String, dynamic>.from(form)
    ..['supplyProducts'] = [for (final row in next) row.toJson()];
}

bool proposalIntakeSkuHasManualDetails(ProposalSkuDetailRow sku) {
  if (sku.faceValue.trim().isNotEmpty ||
      sku.institutionName.isNotEmpty ||
      sku.channelCategoryL1.trim().isNotEmpty ||
      sku.channelCategoryL2.trim().isNotEmpty ||
      sku.syncZhongyouHaoke.trim().isNotEmpty ||
      sku.effectiveDate.trim().isNotEmpty ||
      sku.expireDate.trim().isNotEmpty ||
      sku.supplierCodes.trim().isNotEmpty ||
      sku.inventoryQty.trim().isNotEmpty) {
    return true;
  }
  final channelName = sku.channelName.trim();
  if (channelName.isEmpty) return false;
  final hit = sku.assetProduct;
  if (hit != null && hit.isNotEmpty && channelName == hit.channelName.trim()) {
    return false;
  }
  return true;
}

List<ProposalSkuDetailRow> proposalIntakeSkuDetails(Map<String, dynamic> form) {
  final primary = _parseSkuDetailRows(form['skuDetails']);
  final aliases = [
    ..._parseSkuDetailRows(form['channelSkus']),
    ..._parseSkuDetailRows(form['products']),
  ];
  final merged = _preferFilledCatalogRows(
    primary: primary,
    aliases: aliases,
    idOf: (row) => row.id,
    isBlank: (row) => row.isBlank,
  );
  if (merged.isNotEmpty) return merged;
  final legacy = proposalIntakeLegacySkuDetail(form);
  return legacy == null ? const [] : [legacy];
}

/// 子产品：显式关联后才有。旧单多条渠道产品仍走 [proposalIntakeSkuDetails]，不会自动升成子产品。
List<ProposalSkuDetailRow> proposalIntakeChildProducts(
  Map<String, dynamic> form,
) => _parseSkuDetailRows(form['childProducts']);

bool proposalIntakeHasChildProducts(Map<String, dynamic> form) =>
    proposalIntakeChildProducts(form).isNotEmpty;

/// 主产品渠道产品 + 子产品，用于规模加总和结算复核。
List<ProposalSkuDetailRow> proposalIntakeAllSellableSkus(
  Map<String, dynamic> form,
) => [...proposalIntakeSkuDetails(form), ...proposalIntakeChildProducts(form)];

bool proposalIntakeIsChildExistingBuilt(Map<String, dynamic> form) {
  final raw = form['childIsExistingBuilt'];
  if (raw is bool) return raw;
  final text = '$raw'.trim().toLowerCase();
  if (text == 'true' || text == '1' || text == '是' || text == 'yes') {
    return true;
  }
  if (text == 'false' || text == '0' || text == '否' || text == 'no') {
    return false;
  }
  return proposalIntakeChildProducts(form).any((item) => item.isExistingBuilt);
}

class ProposalBenefitProduct {
  const ProposalBenefitProduct({
    required this.id,
    this.name = '',
    this.skuQuantities = const {},
  });

  final String id;
  final String name;
  final Map<String, int> skuQuantities;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'skuQuantities': skuQuantities,
  };

  factory ProposalBenefitProduct.fromJson(Object? raw) {
    if (raw is! Map) {
      return const ProposalBenefitProduct(id: 'benefit-main');
    }
    final id = '${raw['id'] ?? ''}'.trim();
    final quantities = <String, int>{};
    final rawQuantities = raw['skuQuantities'];
    if (rawQuantities is Map) {
      for (final entry in rawQuantities.entries) {
        final id = '${entry.key}'.trim();
        final quantity = int.tryParse('${entry.value}'.trim()) ?? 0;
        if (id.isNotEmpty && quantity > 0) quantities[id] = quantity;
      }
    }
    return ProposalBenefitProduct(
      id: id.isEmpty ? 'benefit-main' : id,
      name: '${raw['name'] ?? ''}'.trim(),
      skuQuantities: quantities,
    );
  }
}

ProposalBenefitProduct proposalIntakeBenefitProduct(Map<String, dynamic> form) {
  final stored = ProposalBenefitProduct.fromJson(form['benefitProduct']);
  if (stored.name.isNotEmpty) return stored;
  final title = '${form['proposalName'] ?? ''}'.trim();
  if (title.isEmpty) return stored;
  return ProposalBenefitProduct(
    id: stored.id,
    name: title,
    skuQuantities: stored.skuQuantities,
  );
}

int proposalIntakeChildProductQuantity(
  Map<String, dynamic> form,
  String childId,
) {
  final quantity = proposalIntakeBenefitProduct(form).skuQuantities[childId];
  return quantity == null || quantity < 1 ? 1 : quantity;
}

Map<String, dynamic> proposalIntakeChildTechnology(Map<String, dynamic> form) {
  final raw = form['childTechnology'];
  if (raw is! Map) return <String, dynamic>{};
  return Map<String, dynamic>.from(
    raw.map((key, value) => MapEntry('$key', value)),
  );
}

const kProposalChildTechReviewPrefix = 'children:';

/// 采购提案科技部没有渠道字段，也不再复核渠道。
List<String> proposalIntakeTechnologyReviewFields({bool purchase = false}) {
  if (!purchase) return kProposalTechnologyReviewFields;
  return [
    for (final key in kProposalTechnologyReviewFields)
      if (key != 'channelRef') key,
  ];
}

List<String> proposalIntakeTechnologyReviewItemKeys(
  Map<String, dynamic> form, {
  bool purchase = false,
}) {
  final fields = proposalIntakeTechnologyReviewFields(purchase: purchase);
  final keys = [...fields];
  if (proposalIntakeSkuDetails(form).isNotEmpty ||
      proposalIntakeHasChildProducts(form)) {
    keys.add(kProposalSkuProductsReviewKey);
  }
  if (!kProposalChildTechEnabled || !proposalIntakeHasChildProducts(form)) {
    return keys;
  }
  return [
    ...keys,
    for (final key in fields) '$kProposalChildTechReviewPrefix$key',
  ];
}

String proposalIntakeNewSkuId() =>
    'sku-${DateTime.now().microsecondsSinceEpoch}';

String proposalIntakeNewChildSkuId() =>
    'child-${DateTime.now().microsecondsSinceEpoch}';

CatalogRef? proposalIntakeResolvedCategoryRef(CatalogRef? ref, String name) {
  if (ref != null && ref.isNotEmpty) return ref;
  final fromName = CatalogRef.fromName(name);
  return fromName.isEmpty ? null : fromName;
}

String proposalIntakeCategoryLabel(CatalogRef? ref, String fallback) {
  final name = (ref?.name ?? '').trim();
  if (name.isNotEmpty) return name;
  final code = (ref?.code ?? '').trim();
  if (code.isNotEmpty) return code;
  return fallback.trim();
}

bool proposalIntakeChannelCategoryChildOf(CatalogRef child, CatalogRef parent) {
  if (child.isEmpty || parent.isEmpty) return false;
  final pid = child.parentId;
  if (pid != null && pid != 0 && parent.id != null && parent.id == pid) {
    return true;
  }
  bool same(String a, String b) => a.trim().isNotEmpty && a.trim() == b.trim();
  if (same(child.parentCode, parent.code) ||
      same(child.parentCode, parent.name)) {
    return true;
  }
  if (same(child.parentName, parent.name) ||
      same(child.parentName, parent.code)) {
    return true;
  }
  return false;
}

String proposalIntakeNewFinanceModuleId() =>
    'fm-${DateTime.now().microsecondsSinceEpoch}';

/// 条款相同（且已填过收入条款）则返回可关联的模块。
ProposalFinanceModule? proposalIntakeMatchingFinanceModule(
  List<ProposalFinanceModule> modules,
  ProposalFinanceModule candidate, {
  String skipId = '',
}) {
  if (!candidate.hasIdentity) return null;
  for (final item in modules) {
    if (item.id.isEmpty || item.id == skipId || item.id == candidate.id) {
      continue;
    }
    if (item.fingerprint == candidate.fingerprint) return item;
  }
  return null;
}

({List<ProposalLaunchRow> rows, List<ProposalFinanceModule> modules})
proposalIntakeLinkFinanceModule({
  required List<ProposalLaunchRow> rows,
  required List<ProposalFinanceModule> modules,
  required String launchRowId,
  String? associateModuleId,
}) {
  final nextRows = [for (final row in rows) row];
  final nextModules = [for (final item in modules) item];
  final index = nextRows.indexWhere((row) => row.id == launchRowId);
  if (index < 0) {
    return (rows: nextRows, modules: nextModules);
  }
  var moduleId = (associateModuleId ?? '').trim();
  if (moduleId.isEmpty) {
    final created = ProposalFinanceModule(
      id: proposalIntakeNewFinanceModuleId(),
      title: '财务模块${nextModules.length + 1}',
    );
    nextModules.add(created);
    moduleId = created.id;
  } else if (!nextModules.any((item) => item.id == moduleId)) {
    return (rows: nextRows, modules: nextModules);
  }
  nextRows[index] = nextRows[index].copyWith(financeModuleId: moduleId);
  return (rows: nextRows, modules: nextModules);
}

/// 旧「上线行财务模块」已废弃：结算改走产品收入/成本，不再校验、也不再进入复核。
List<String> proposalIntakeLaunchFinanceIssues(Map<String, dynamic> form) {
  form;
  return const [];
}

List<String> proposalIntakeLaunchModuleReviewKeys(Map<String, dynamic> form) {
  form;
  return const [];
}

const kPurchaseProposalTypes = ['新增', '变更', '延续'];

/// 能力输出/输入形式只使用后台配置，客户端不再追加选项。
List<String> proposalIntakeOutputFormOptions(List<String> configured) {
  return [...configured];
}

const kPurchaseDevelopmentTypes = ['运营配置', '标准接口对接', '涉及改造', '新增产品'];

class ProposalSupplyProductRow {
  const ProposalSupplyProductRow({
    required this.id,
    this.supplierCode = '',
    this.supplierRef,
    this.syncSourceRef,
    this.productCode = '',
    this.thresholdAmount = '',
    this.isYuantongCoupon = '',
    this.isStandaloneRebate = '',
    this.isLowDiscountCoupon = '',
    this.rebateMode = '',
    this.effectiveDate = '',
    this.expireDate = '',
    this.oilCategory = '',
    this.oilCategoryRef,
    this.existingBuilt = '',
    this.assetProduct,
    this.settlements = const [],
  });

  final String id;
  final String supplierCode;
  final CatalogRef? supplierRef;
  final CatalogRef? syncSourceRef;
  final String productCode;
  final String thresholdAmount;
  final String isYuantongCoupon;
  final String isStandaloneRebate;
  final String isLowDiscountCoupon;
  final String rebateMode;
  final String effectiveDate;
  final String expireDate;
  final String oilCategory;
  final CatalogRef? oilCategoryRef;
  final String existingBuilt;
  final ChannelProductHit? assetProduct;
  final List<ProposalSkuSettleRow> settlements;

  String get syncSourceCode => (syncSourceRef?.code ?? '').trim();

  bool get isExistingBuilt => existingBuilt.trim() == '是';

  String get supplierLabel {
    final name = (supplierRef?.name ?? '').trim();
    if (name.isNotEmpty) return name;
    return supplierCode.trim();
  }

  ProposalSupplyProductRow copyWith({
    String? supplierCode,
    Object? supplierRef = _catalogUnset,
    Object? syncSourceRef = _catalogUnset,
    String? productCode,
    String? thresholdAmount,
    String? isYuantongCoupon,
    String? isStandaloneRebate,
    String? isLowDiscountCoupon,
    String? rebateMode,
    String? effectiveDate,
    String? expireDate,
    String? oilCategory,
    Object? oilCategoryRef = _catalogUnset,
    String? existingBuilt,
    Object? assetProduct = _catalogUnset,
    List<ProposalSkuSettleRow>? settlements,
  }) => ProposalSupplyProductRow(
    id: id,
    supplierCode: supplierCode ?? this.supplierCode,
    supplierRef: identical(supplierRef, _catalogUnset)
        ? this.supplierRef
        : supplierRef as CatalogRef?,
    syncSourceRef: identical(syncSourceRef, _catalogUnset)
        ? this.syncSourceRef
        : syncSourceRef as CatalogRef?,
    productCode: productCode ?? this.productCode,
    thresholdAmount: thresholdAmount ?? this.thresholdAmount,
    isYuantongCoupon: isYuantongCoupon ?? this.isYuantongCoupon,
    isStandaloneRebate: isStandaloneRebate ?? this.isStandaloneRebate,
    isLowDiscountCoupon: isLowDiscountCoupon ?? this.isLowDiscountCoupon,
    rebateMode: rebateMode ?? this.rebateMode,
    effectiveDate: effectiveDate ?? this.effectiveDate,
    expireDate: expireDate ?? this.expireDate,
    oilCategory: oilCategory ?? this.oilCategory,
    oilCategoryRef: identical(oilCategoryRef, _catalogUnset)
        ? this.oilCategoryRef
        : oilCategoryRef as CatalogRef?,
    existingBuilt: existingBuilt ?? this.existingBuilt,
    assetProduct: identical(assetProduct, _catalogUnset)
        ? this.assetProduct
        : assetProduct as ChannelProductHit?,
    settlements: settlements ?? this.settlements,
  );

  ProposalSupplyProductRow applyAssetProduct(
    ChannelProductHit? hit, {
    List<ProposalSkuSettleRow>? settlements,
  }) {
    return copyWith(
      assetProduct: hit,
      supplierRef: hit?.supplierRef,
      supplierCode: (hit?.supplierCode.trim().isNotEmpty == true)
          ? hit!.supplierCode.trim()
          : (hit?.supplierRef?.code ?? ''),
      productCode: hit?.productCode ?? '',
      settlements:
          settlements ??
          (hit == null
              ? proposalIntakeDefaultSupplySettlements()
              : this.settlements),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'supplierCode': supplierCode,
    'supplierRef': catalogRefToJson(supplierRef),
    'syncSource': syncSourceCode,
    'syncSourceRef': catalogRefToJson(syncSourceRef),
    'productCode': productCode,
    'thresholdAmount': thresholdAmount,
    'isYuantongCoupon': isYuantongCoupon,
    'isStandaloneRebate': isStandaloneRebate,
    'isLowDiscountCoupon': isLowDiscountCoupon,
    'rebateMode': rebateMode,
    'effectiveDate': effectiveDate,
    'expireDate': expireDate,
    'oilCategory': oilCategory,
    'oilCategoryRef': catalogRefToJson(oilCategoryRef),
    'existingBuilt': existingBuilt,
    'assetProduct': assetProduct?.toJson(),
    'settlements': [for (final item in settlements) item.toJson()],
  };

  factory ProposalSupplyProductRow.fromJson(Object? raw) {
    if (raw is! Map) return const ProposalSupplyProductRow(id: '');
    var syncRef = proposalIntakeSyncSourceRefFromJson(raw);
    var supplier = catalogRefOrNull(raw['supplierRef']);
    final asset = proposalIntakeAssetProductFromJson(
      raw,
      productName: '${raw['productName'] ?? raw['name'] ?? ''}'.trim(),
      syncSourceRef: syncRef,
    );
    supplier ??= asset?.supplierRef;
    var supplierCode = '${raw['supplierCode'] ?? raw['productId'] ?? ''}'
        .trim();
    if (supplierCode.isEmpty) {
      supplierCode = (supplier?.code ?? asset?.supplierCode ?? '').trim();
    }
    if (supplier == null && supplierCode.isNotEmpty) {
      supplier = CatalogRef(code: supplierCode, name: supplierCode);
    }
    var productCode = '${raw['productCode'] ?? ''}'.trim();
    if (productCode.isEmpty) {
      productCode = (asset?.productCode ?? '').trim();
    }
    return ProposalSupplyProductRow(
      id: '${raw['id'] ?? ''}'.trim(),
      supplierCode: supplierCode,
      supplierRef: supplier,
      syncSourceRef: syncRef,
      productCode: productCode,
      thresholdAmount: '${raw['thresholdAmount'] ?? ''}'.trim(),
      isYuantongCoupon: '${raw['isYuantongCoupon'] ?? ''}'.trim(),
      isStandaloneRebate: '${raw['isStandaloneRebate'] ?? ''}'.trim(),
      isLowDiscountCoupon: '${raw['isLowDiscountCoupon'] ?? ''}'.trim(),
      rebateMode: '${raw['rebateMode'] ?? ''}'.trim(),
      effectiveDate: '${raw['effectiveDate'] ?? ''}'.trim(),
      expireDate: '${raw['expireDate'] ?? ''}'.trim(),
      oilCategory: '${raw['oilCategory'] ?? ''}'.trim(),
      oilCategoryRef: catalogRefOrNull(raw['oilCategoryRef']),
      existingBuilt: proposalIntakeExistingBuiltText(raw),
      assetProduct: asset,
      settlements: [
        for (final item
            in raw['settlements'] is List
                ? raw['settlements'] as List
                : const [])
          if (item is Map) ProposalSkuSettleRow.fromJson(item),
      ].where((item) => item.id.isNotEmpty).toList(),
    );
  }
}

String proposalIntakeNewSupplyProductId() =>
    'supply-${DateTime.now().microsecondsSinceEpoch}';

List<ProposalSkuSettleRow> proposalIntakeDefaultSupplySettlements() => [
  ProposalSkuSettleRow(id: proposalIntakeNewSkuSettleId()),
];

ProposalSupplyProductRow proposalIntakeNewSupplyProduct({
  bool existing = false,
}) => ProposalSupplyProductRow(
  id: proposalIntakeNewSupplyProductId(),
  existingBuilt: existing ? '是' : '否',
  settlements: proposalIntakeDefaultSupplySettlements(),
);

bool proposalIntakeIsExistingSupplyProduct(Map<String, dynamic> form) {
  return proposalIntakeExistingSupplyOverride(form) ??
      proposalIntakeSupplyProducts(form).any((item) => item.isExistingBuilt);
}

bool? proposalIntakeExistingSupplyOverride(Map<String, dynamic> form) {
  final raw = form['isExistingSupplyProduct'];
  if (raw is bool) return raw;
  final text = '$raw'.trim().toLowerCase();
  if (text == 'true' || text == '1' || text == '是' || text == 'yes') {
    return true;
  }
  if (text == 'false' || text == '0' || text == '否' || text == 'no') {
    return false;
  }
  return null;
}

bool proposalIntakeSupplyStarted(ProposalSupplyProductRow product) {
  return product.supplierCode.trim().isNotEmpty ||
      (product.supplierRef != null && product.supplierRef!.isNotEmpty) ||
      (product.assetProduct != null && product.assetProduct!.isNotEmpty) ||
      product.productCode.trim().isNotEmpty ||
      product.thresholdAmount.trim().isNotEmpty ||
      product.isYuantongCoupon.trim().isNotEmpty ||
      product.isStandaloneRebate.trim().isNotEmpty ||
      product.isLowDiscountCoupon.trim().isNotEmpty ||
      product.rebateMode.trim().isNotEmpty ||
      product.oilCategory.trim().isNotEmpty ||
      (product.oilCategoryRef != null && product.oilCategoryRef!.isNotEmpty) ||
      product.effectiveDate.trim().isNotEmpty ||
      product.expireDate.trim().isNotEmpty;
}

List<ProposalSupplyProductRow> _parseSupplyProductRows(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) ProposalSupplyProductRow.fromJson(item),
  ].where((row) => row.id.isNotEmpty).toList();
}

List<ProposalSupplyProductRow> proposalIntakeSupplyProducts(
  Map<String, dynamic> form,
) {
  return _preferFilledCatalogRows(
    primary: _parseSupplyProductRows(form['supplyProducts']),
    aliases: _parseSupplyProductRows(form['products']),
    idOf: (row) => row.id,
    isBlank: (row) =>
        row.supplierCode.trim().isEmpty &&
        (row.supplierRef == null || row.supplierRef!.isEmpty) &&
        (row.assetProduct == null || row.assetProduct!.isEmpty) &&
        row.productCode.trim().isEmpty &&
        (row.syncSourceRef == null || row.syncSourceRef!.isEmpty),
  );
}

List<ProposalSkuSettleRow> proposalIntakeSupplySettlements(
  ProposalSupplyProductRow row,
) => proposalIntakeSettlementsOf(id: row.id, settlements: row.settlements);

bool proposalIntakeFormHasText(Map<String, dynamic> form, String key) =>
    '${form[key] ?? ''}'.trim().isNotEmpty;

bool proposalIntakeFormHasList(Map<String, dynamic> form, String key) {
  final raw = form[key];
  if (raw is List) {
    return raw.any((item) => '$item'.trim().isNotEmpty);
  }
  return '${raw ?? ''}'.trim().isNotEmpty;
}

bool proposalIntakeFormHasRef(
  Map<String, dynamic> form,
  String refKey,
  String textKey,
) {
  final ref = catalogRefOrNull(form[refKey]);
  if (ref != null && ref.isNotEmpty) return true;
  return proposalIntakeFormHasText(form, textKey);
}

const kProposalSalesFinanceFillFields = <(String, String)>[
  ('salesScale', '销售规模目标（年·万元）'),
  ('revenue', '收入（万元）'),
  ('profit', '利润（万元）'),
  ('margin', '毛利率（%）'),
  ('turnoverTimes', '月周转次数'),
  ('supplySettleMode', '供给侧结算模式'),
  ('supplySettleCycle', '供给侧结算周期'),
  ('supplyPayer', '供给侧付款主体'),
  ('supplyPayAccount', '供给侧付款账户'),
  ('channelSettleMode', '渠道侧结算模式'),
  ('channelSettleCycle', '渠道侧结算周期'),
  ('channelPayee', '渠道侧收款主体'),
  ('channelReceiveAccount', '渠道侧收款账户'),
  ('generalBusinessAccount', '结算账户一'),
  ('prepaidAccount', '结算账户二'),
];

List<String> proposalIntakeContractFillIssues(
  Map<String, dynamic> form, {
  required String prefix,
  required String label,
}) {
  final issues = <String>[];
  void need(String key, String field) {
    if (!proposalIntakeFormHasText(form, key)) issues.add('请填写$field');
  }

  final mode = '${form['${prefix}Mode'] ?? ''}'.trim();
  if (mode.isEmpty) {
    issues.add('请选择$label合同状态');
  } else if (mode == '未签署合同') {
    if (proposalIntakeContractFiles(form, prefix).isEmpty) {
      issues.add('请上传未签署的$label合同文件');
    }
  } else if (!proposalIntakeFormHasText(form, '${prefix}No')) {
    issues.add('请填写$label合同编号');
  }
  need('${prefix}Name', '$label合同名称');
  need('${prefix}SignDate', '$label合同签署时间');
  need('${prefix}OurParty', '$label合同我方签约主体');
  need('${prefix}Counterparty', '$label合同对方签约主体');
  need('${prefix}ValidPeriod', '$label合同有效期');
  need('${prefix}CoreTerms', '$label合同核心条款');
  return issues;
}

List<String> proposalIntakeSalesMarketIssues(Map<String, dynamic> form) {
  final issues = <String>[];
  void need(String key, String label) {
    if (!proposalIntakeFormHasText(form, key)) issues.add('请填写$label');
  }

  void needList(String key, String label) {
    if (!proposalIntakeFormHasList(form, key)) issues.add('请选择$label');
  }

  void needRef(String refKey, String textKey, String label) {
    if (!proposalIntakeFormHasRef(form, refKey, textKey)) {
      issues.add('请选择$label');
    }
  }

  needRef('sectorRef', 'sector', '业务板块');
  need('proposalName', '产品提案名称');
  need('proposalType', '提案类型');
  if (!proposalIntakeHasProductSalesScale(form)) {
    issues.add('请填写规模（万元）');
  }
  needRef('productRef', 'product', '产品（标签一）');
  needRef('projectRef', 'projectName', '项目名称（标签一二级）');
  needList('supplies', '标签二二级');
  needRef('supplyTagL1Ref', 'supplyTagL1', '标签二一级');
  needRef('channelTagL1Ref', 'channelTagL1', '标签三一级');
  need('supplierPolicy', '供货商政策');
  need('channelPolicy', '渠道政策');
  need('executionPlan', '提案执行计划');
  need('riskPoints', '合作风险点');
  needList('profitModes', '盈利模式');
  need('profitFormula', '盈利计算说明');
  if (proposalIntakeHasExistingPurchaseProposal(form)) {
    if (proposalIntakeLinkedPurchaseProposalId(form) <= 0) {
      issues.add('请搜索并选择已审核通过的采购提案');
    } else {
      issues.addAll(
        proposalIntakeContractFillIssues(form, prefix: 'purchase', label: '采购'),
      );
    }
  } else {
    issues.addAll(
      proposalIntakeContractFillIssues(form, prefix: 'purchase', label: '采购'),
    );
  }
  issues.addAll(
    proposalIntakeContractFillIssues(form, prefix: 'sales', label: '销售'),
  );
  return issues;
}

List<String> proposalIntakeSalesFinanceFillIssues(Map<String, dynamic> form) {
  final issues = <String>[];
  for (final field in kProposalSalesFinanceFillFields) {
    if (_kDerivedFinanceMetricKeys.contains(field.$1)) continue;
    if (!proposalIntakeFormHasText(form, field.$1)) {
      issues.add('请填写${field.$2}');
    }
  }
  return issues;
}

List<String> proposalIntakeTechFillIssues(
  Map<String, dynamic> form, {
  required bool purchase,
}) {
  final issues = <String>[];
  void need(String key, String label) {
    if (!proposalIntakeFormHasText(form, key)) issues.add('请填写$label');
  }

  void needList(String key, String label) {
    if (!proposalIntakeFormHasList(form, key)) issues.add('请选择$label');
  }

  need('technologyPlatform', 'τ-标签一');
  needList('outputForms', purchase ? '能力输入形式' : '能力输出形式');
  needList('developmentTypes', '研发类型');
  need('hasRdCost', '是否涉及研发费用');
  if ('${form['hasRdCost'] ?? ''}'.trim() == '是') {
    final amount = num.tryParse('${form['rdAmount'] ?? ''}'.trim()) ?? 0;
    if (amount <= 0) issues.add('已选择涉及研发费用，金额必须大于 0');
  }
  need('deliveryDate', '交付时间');
  return issues;
}

List<String> proposalIntakeChildTechFillIssues(Map<String, dynamic> form) {
  if (!kProposalChildTechEnabled || !proposalIntakeHasChildProducts(form)) {
    return const [];
  }
  return [
    for (final issue in proposalIntakeTechFillIssues(
      proposalIntakeChildTechnology(form),
      purchase: false,
    ))
      issue.startsWith(kProposalChildProductLabel)
          ? issue
          : '$kProposalChildProductLabel$issue',
  ];
}

bool proposalIntakePurchaseSettleComplete(ProposalFinanceSettleTerms terms) {
  return proposalIntakePurchaseSettleGaps(terms).isEmpty;
}

/// 采购供给结算还缺哪些项。按比例结算不要求单价；单价结算不要求比例。
List<String> proposalIntakePurchaseSettleGaps(
  ProposalFinanceSettleTerms terms,
) {
  final gaps = <String>[];
  final billType =
      (terms.billTypeRef != null && terms.billTypeRef!.isNotEmpty) ||
      terms.billType.trim().isNotEmpty;
  if (!billType) gaps.add('账单类型');
  final settleMode =
      (terms.settleModeRef != null && terms.settleModeRef!.isNotEmpty) ||
      terms.settleMode.trim().isNotEmpty;
  if (!settleMode) gaps.add('结算方式');
  if (proposalIntakeSettleIsTier(terms)) {
    if (terms.settleRule.trim().isEmpty && terms.displayFormula.isEmpty) {
      gaps.add('阶梯价格');
    }
  } else if (proposalIntakeSettleUsesRatio(terms) &&
      proposalIntakeSettleUsesUnitPrice(terms)) {
    if (terms.displayRatio.isEmpty) gaps.add('结算比例');
    if (terms.displayUnitPrice.isEmpty) gaps.add('结算单价');
  } else if (proposalIntakeSettleUsesUnitPrice(terms)) {
    if (terms.displayUnitPrice.isEmpty && terms.resolvedPrice.isEmpty) {
      gaps.add('结算单价');
    }
  } else if (terms.resolvedPrice.isEmpty) {
    gaps.add(proposalIntakeSettleUsesRatio(terms) ? '结算比例' : '结算金额');
  }
  if (terms.displayFormula.isEmpty) gaps.add('计算公式');
  if (terms.invoiceType.trim().isEmpty) gaps.add('发票类型');
  if (terms.taxRate.trim().isEmpty) gaps.add('税率');
  if (terms.effectiveTime.trim().isEmpty) gaps.add('生效时间');
  if (terms.expireTime.trim().isEmpty) gaps.add('失效时间');
  return gaps;
}

List<String> proposalIntakePurchaseSupplyIssues(Map<String, dynamic> form) {
  final issues = <String>[];
  final products = proposalIntakeSupplyProducts(form);
  final existing =
      proposalIntakeExistingSupplyOverride(form) == true ||
      products.any((item) => item.isExistingBuilt);
  if (existing && products.isEmpty) {
    issues.add('已勾选已有供给产品，请至少添加一条并搜索选择已建供给产品');
    return issues;
  }
  final formSource = proposalIntakeFormSyncSourceCode(form);
  var missingPlatform = false;
  for (var i = 0; i < products.length; i++) {
    final product = products[i];
    final label = '供给产品 ${i + 1}';
    final rowExisting = existing || product.isExistingBuilt;
    if (!rowExisting && !proposalIntakeSupplyStarted(product)) {
      continue;
    }
    if (product.syncSourceCode.isEmpty && formSource.isEmpty) {
      missingPlatform = true;
    }
    if (rowExisting) {
      if (product.assetProduct == null || product.assetProduct!.isEmpty) {
        issues.add('$label 请搜索并选择已建供给产品');
      }
    } else {
      final hasSupplier =
          product.supplierCode.trim().isNotEmpty ||
          (product.supplierRef != null && product.supplierRef!.isNotEmpty);
      if (!hasSupplier) {
        issues.add('$label 请选择供应商');
      }
      if (product.productCode.trim().isEmpty) {
        issues.add('$label 请填写产品编码');
      }
      if (product.thresholdAmount.trim().isEmpty) {
        issues.add('$label 请填写门槛金额');
      }
      if (product.isYuantongCoupon.trim().isEmpty) {
        issues.add('$label 请选择是否元通券');
      }
      if (product.isStandaloneRebate.trim().isEmpty) {
        issues.add('$label 请选择是否单独返利制券');
      }
      if (product.isLowDiscountCoupon.trim().isEmpty) {
        issues.add('$label 请选择是否低折扣券');
      }
      if (product.rebateMode.trim().isEmpty) {
        issues.add('$label 请选择返利模式');
      }
      if (product.oilCategory.trim().isEmpty &&
          (product.oilCategoryRef == null || product.oilCategoryRef!.isEmpty)) {
        issues.add('$label 请选择油品分类');
      }
      if (product.effectiveDate.trim().isEmpty) {
        issues.add('$label 请选择产品生效日期');
      }
      if (product.expireDate.trim().isEmpty) {
        issues.add('$label 请选择产品失效日期');
      }
    }
    final settlements = proposalIntakeSupplySettlements(product);
    if (settlements.isEmpty) {
      issues.add('$label 请填写结算一');
      continue;
    }
    for (var j = 0; j < settlements.length; j++) {
      final terms = settlements[j].terms;
      if (j > 0 && terms.isBlank) continue;
      if (!proposalIntakePurchaseSettleComplete(terms)) {
        final gaps = proposalIntakePurchaseSettleGaps(terms);
        issues.add(
          '$label ${proposalIntakeSettleLabel(j)}未填完：${gaps.join('、')}',
        );
      }
    }
  }
  if (missingPlatform) {
    issues.insert(0, '请先在科技部选择业务平台');
  }
  return issues;
}

List<String> proposalIntakePurchaseMarketIssues(Map<String, dynamic> form) {
  final issues = <String>[];
  void need(String key, String label) {
    if (!proposalIntakeFormHasText(form, key)) issues.add('请填写$label');
  }

  void needList(String key, String label) {
    if (!proposalIntakeFormHasList(form, key)) issues.add('请选择$label');
  }

  need('proposalType', '提案类型');
  needList('supplies', '供给（标签二）');
  need('supplyBrand', '供给侧品牌');
  need('bizContact', '采购对接人（业务）');
  need('financeContact', '采购对接人（财务）');
  needList('invoiceTypes', '发票种类');
  need('supplierPolicy', '供给政策');
  need('salesPolicy', '销售政策');
  need('executionPlan', '提案执行计划');
  need('riskPoints', '合作风险点');
  need('financeRemark', '财务备注');
  final mode = '${form['purchaseMode'] ?? ''}'.trim();
  if (mode.isEmpty) {
    issues.add('请选择采购合同状态');
  } else if (mode == '未签署合同') {
    if (proposalIntakeContractFiles(form, 'purchase').isEmpty) {
      issues.add('请上传未签署的采购合同文件');
    }
  } else if (!proposalIntakeFormHasText(form, 'purchaseNo')) {
    issues.add('请填写采购合同编号');
  }
  need('purchaseName', '采购合同名称');
  need('purchaseSignDate', '采购合同签署时间');
  need('purchaseOurParty', '我方签约主体');
  need('purchaseCounterparty', '对方签约主体');
  need('purchaseValidPeriod', '采购合同有效期');
  need('purchaseCoreTerms', '采购合同核心条款');
  issues.addAll(proposalIntakePurchaseSupplyIssues(form));
  return issues;
}

List<String> proposalIntakePurchaseTechIssues(Map<String, dynamic> form) =>
    proposalIntakeTechFillIssues(form, purchase: true);

String? proposalIntakePurchaseHunIssue(Map<String, dynamic> form) {
  if (proposalIntakeFormHasText(form, 'hunId')) return null;
  return '请填写 HUN ID';
}

Map<String, dynamic> proposalIntakeEnsureChildFinanceModule(
  Map<String, dynamic> form,
) {
  if (!proposalIntakeHasChildProducts(form)) return form;
  final modules = proposalIntakeFinanceModules(form);
  if (modules.any((item) => item.isChildrenOwner)) return form;
  return {
    ...form,
    'financeModules': [
      for (final item in modules) item.toJson(),
      ProposalFinanceModule(
        id: proposalIntakeNewFinanceModuleId(),
        title: '$kProposalChildProductLabel财务模块',
        owner: kProposalFinanceModuleOwnerChildren,
      ).toJson(),
    ],
  };
}

Map<String, dynamic> proposalIntakeSyncChildProductMeta(
  Map<String, dynamic> form,
) {
  final children = proposalIntakeChildProducts(form);
  final hasChildren = children.isNotEmpty;
  final benefit = proposalIntakeBenefitProduct(form);
  var next = Map<String, dynamic>.from(form)
    ..['benefitProduct'] = {
      ...benefit.toJson(),
      'relatedSkuIds': [for (final child in children) child.id],
      'skuQuantities': {
        for (final child in children)
          child.id: proposalIntakeChildProductQuantity(form, child.id),
      },
    }
    ..['isCouponPack'] = hasChildren;
  if (!hasChildren) {
    next['couponPacks'] = <Map<String, dynamic>>[];
    return next;
  }
  next['couponPacks'] = [proposalIntakeMainProductPackJson(next)];
  // 旧版会在这里自动创建「子产品合并财务模块」。现在子产品财务
  // 归属 `productFinance.children`，不再制造一个独立汇总模块。
  return next;
}

Map<String, dynamic> proposalIntakeSkuOutboundJson(ProposalSkuDetailRow sku) {
  return {
    ...sku.toJson(),
    'productCode': sku.assetProduct?.productCode ?? '',
    'isExistingProduct': sku.isExistingBuilt,
  };
}

Map<String, dynamic> proposalIntakeMainProductPackJson(
  Map<String, dynamic> form,
) {
  final benefit = proposalIntakeBenefitProduct(form);
  final children = proposalIntakeChildProducts(form);
  final mainSkus = proposalIntakeSkuDetails(form);
  final lead = mainSkus.isEmpty ? null : mainSkus.first;
  final name = benefit.name.isNotEmpty
      ? benefit.name
      : (lead?.productName ?? '');
  return {
    'id': benefit.id,
    'name': name,
    'skuIds': [for (final child in children) child.id],
    'skuQuantities': {
      for (final child in children)
        child.id: proposalIntakeChildProductQuantity(form, child.id),
    },
    'productCode': lead?.assetProduct?.productCode ?? '',
    'syncSource': lead == null || lead.syncSourceRef == null
        ? null
        : {
            'code': lead.syncSourceCode,
            'name': (lead.syncSourceRef?.name ?? '').trim(),
          },
    'channel': lead?.channelName ?? '',
    'channelCode': lead?.channelCode ?? '',
    'isExistingProduct': proposalIntakeIsExistingBuilt(form),
    'existingBuilt': proposalIntakeIsExistingBuilt(form) ? '是' : '否',
    'settlements': [
      for (final sku in mainSkus)
        for (final settle in proposalIntakeSkuSettlements(sku))
          {'id': settle.id, ...settle.terms.toJson()},
    ],
  };
}

/// 终审对外 JSON：有子产品时主产品进 packs、子产品进 products；无子产品时渠道产品仍进 products。
Map<String, dynamic> proposalIntakeSalesOutboundJson({
  required Map<String, dynamic> form,
  required int id,
  required String code,
  required String title,
}) {
  final hasChildren = proposalIntakeHasChildProducts(form);
  final products = hasChildren
      ? proposalIntakeChildProducts(form)
      : proposalIntakeSkuDetails(form);
  return {
    'kind': 'sales',
    'id': id,
    'code': code,
    'title': title,
    'isCouponPack': hasChildren,
    'isExistingProduct': proposalIntakeIsExistingBuilt(form),
    'products': [
      for (final sku in products) proposalIntakeSkuOutboundJson(sku),
    ],
    'packs': hasChildren
        ? [proposalIntakeMainProductPackJson(form)]
        : <Map<String, dynamic>>[],
  };
}
