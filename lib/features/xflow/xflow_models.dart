import 'dart:convert';

class XflowTemplateCard {
  const XflowTemplateCard({
    required this.templateKey,
    required this.title,
    required this.subtitle,
    required this.endpoint,
    required this.tagLabel,
    required this.category,
    this.icon = '',
    this.enabled = true,
  });

  final String templateKey;
  final String title;
  final String subtitle;
  final String endpoint;
  final String tagLabel;
  final String category;
  final String icon;
  final bool enabled;

  factory XflowTemplateCard.fromJson(Map<String, dynamic> json) {
    final enabledRaw = json['enabled'];
    final enabled = enabledRaw is bool
        ? enabledRaw
        : enabledRaw?.toString().toLowerCase() != 'false';
    return XflowTemplateCard(
      templateKey: (json['templateKey'] ?? '').toString(),
      title: (json['title'] ?? '销售提案').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      endpoint: (json['endpoint'] ?? '').toString(),
      tagLabel: (json['tagLabel'] ?? '新建').toString(),
      category: (json['category'] ?? 'biz').toString(),
      icon: (json['icon'] ?? '').toString(),
      enabled: enabled,
    );
  }
}

class XflowFieldOption {
  const XflowFieldOption({required this.label, required this.value});

  final String label;
  final String value;

  factory XflowFieldOption.fromJson(Map<String, dynamic> json) {
    final label = (json['label'] ?? json['name'] ?? json['text'] ?? '')
        .toString();
    final value = (json['value'] ?? json['id'] ?? label).toString();
    return XflowFieldOption(label: label, value: value);
  }
}

/// 下拉选中后优先展示完整拼接文案，避免只剩简称时选项看起来都一样。
String xflowPreferredPickerDisplay({
  required String composedLabel,
  required String storedValue,
}) {
  final label = composedLabel.trim();
  if (label.isNotEmpty) return label;
  return storedValue.trim();
}

/// 模板字段通用远程搜索配置（`field.remoteSearch`）。
/// path / fill / label 均由后台配置，客户端不做业务分支。
class XflowRemoteSearchConfig {
  const XflowRemoteSearchConfig({
    required this.path,
    this.queryParam = 'q',
    this.minChars = 1,
    this.debounceMs = 250,
    this.labelFields = const <String>[],
    this.labelSeparator = ' · ',
    this.valueFields = const <String>[],
    this.fill = const <String, String>{},
    this.allowManual = true,
    this.storeObject = false,
  });

  final String path;
  final String queryParam;
  final int minChars;
  final int debounceMs;
  final List<String> labelFields;
  final String labelSeparator;
  final List<String> valueFields;
  final Map<String, String> fill;
  final bool allowManual;
  final bool storeObject;

  static XflowRemoteSearchConfig? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final path = (map['path'] ?? '').toString().trim();
    if (path.isEmpty) return null;
    return XflowRemoteSearchConfig(
      path: path,
      queryParam: _nonEmpty(map['queryParam'], 'q'),
      minChars: _positiveInt(map['minChars'], 1),
      debounceMs: _positiveInt(map['debounceMs'], 250),
      labelFields: _stringList(map['labelFields']),
      labelSeparator: _nonEmpty(map['labelSeparator'], ' · '),
      valueFields: _stringList(map['valueFields']),
      fill: _stringMap(map['fill']),
      allowManual: map['allowManual'] != false,
      storeObject: map['storeObject'] == true,
    );
  }

  String labelOf(Map<String, dynamic> row) {
    final parts = <String>[];
    for (final key in labelFields) {
      final text = '${row[key] ?? ''}'.trim();
      if (text.isNotEmpty) parts.add(text);
    }
    return parts.join(labelSeparator);
  }

  /// 选中后给用户看的完整文案；提交值仍走 [valueOf] / fill，不改接口。
  String selectedDisplayOf(Map<String, dynamic> row, {String fallback = ''}) {
    return xflowPreferredPickerDisplay(
      composedLabel: labelOf(row),
      storedValue: fallback,
    );
  }

  String? valueOf(Map<String, dynamic> row) {
    for (final key in valueFields) {
      final text = '${row[key] ?? ''}'.trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  /// 选中回填：表单 key → 非空字符串。
  Map<String, String> fillPatches(Map<String, dynamic> row) {
    final out = <String, String>{};
    fill.forEach((formKey, respKey) {
      final text = '${row[respKey] ?? ''}'.trim();
      if (text.isNotEmpty) out[formKey] = text;
    });
    return out;
  }

  /// 分组内展示：把 fill 映射到的多个非空值拼成一行（去重）。
  String fillDisplayOf(Map<String, dynamic>? values) {
    if (values == null || fill.isEmpty) return '';
    final parts = <String>[];
    final seen = <String>{};
    for (final formKey in fill.keys) {
      final text = '${values[formKey] ?? ''}'.trim();
      if (text.isNotEmpty && seen.add(text)) parts.add(text);
    }
    return parts.join(labelSeparator);
  }

  static String _nonEmpty(dynamic v, String fallback) {
    final text = (v ?? '').toString();
    return text.isEmpty ? fallback : text;
  }

  static int _positiveInt(dynamic v, int fallback) {
    if (v is num && v.toInt() > 0) return v.toInt();
    final parsed = int.tryParse('$v');
    if (parsed != null && parsed > 0) return parsed;
    return fallback;
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map((e) => e?.toString().trim() ?? '')
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  static Map<String, String> _stringMap(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    raw.forEach((k, v) {
      final key = k?.toString().trim() ?? '';
      final val = v?.toString().trim() ?? '';
      if (key.isNotEmpty && val.isNotEmpty) out[key] = val;
    });
    return out;
  }
}

class XflowUploadTemplate {
  const XflowUploadTemplate({
    required this.url,
    required this.name,
    required this.label,
  });

  final String url;
  final String name;
  final String label;

  static XflowUploadTemplate? tryParse(Map<String, dynamic> raw) {
    final metaRaw = raw['meta'];
    if (metaRaw is! Map) return null;
    final meta = Map<String, dynamic>.from(metaRaw);
    String pick(List<String> keys, [String fallback = '']) {
      for (final key in keys) {
        final text = '${meta[key] ?? ''}'.trim();
        if (text.isNotEmpty) return text;
      }
      return fallback;
    }

    final url = pick(['templateUrl', 'template_url']);
    if (url.isEmpty) return null;
    return XflowUploadTemplate(
      url: url,
      name: pick(['templateName', 'template_name'], '费用模板.xlsx'),
      label: pick(['templateLabel', 'template_label'], '下载模板'),
    );
  }
}

String parseContentDispositionFileName(String raw, String fallback) {
  final star = RegExp(
    r"filename\*\s*=\s*UTF-8''([^;]+)",
    caseSensitive: false,
  ).firstMatch(raw);
  if (star != null) {
    try {
      final decoded = Uri.decodeComponent(star.group(1)!.trim());
      if (decoded.isNotEmpty) return decoded;
    } catch (_) {}
  }
  final quoted = RegExp(
    r'filename\s*=\s*"([^"]+)"',
    caseSensitive: false,
  ).firstMatch(raw);
  if (quoted != null) {
    final name = quoted.group(1)!.trim();
    if (name.isNotEmpty) return name;
  }
  final plain = RegExp(
    r'filename\s*=\s*([^;]+)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (plain != null) {
    var name = plain.group(1)!.trim();
    if (name.length >= 2 &&
        ((name.startsWith('"') && name.endsWith('"')) ||
            (name.startsWith("'") && name.endsWith("'")))) {
      name = name.substring(1, name.length - 1).trim();
    }
    if (name.isNotEmpty) return name;
  }
  return fallback;
}

class XflowField {
  const XflowField({
    required this.key,
    required this.type,
    required this.label,
    required this.placeholder,
    required this.required,
    required this.readonly,
    required this.options,
    required this.children,
    required this.raw,
  });

  final String key;
  final String type;
  final String label;
  final String placeholder;
  final bool required;
  final bool readonly;
  final List<XflowFieldOption> options;
  final List<String> children;
  final Map<String, dynamic> raw;

  factory XflowField.fromJson(Map<String, dynamic> json) {
    final optionsRaw = json['options'];
    final options = <XflowFieldOption>[];
    if (optionsRaw is List) {
      for (final row in optionsRaw) {
        if (row is Map<String, dynamic>) {
          options.add(XflowFieldOption.fromJson(row));
        } else if (row is Map) {
          options.add(
            XflowFieldOption.fromJson(Map<String, dynamic>.from(row)),
          );
        } else if (row != null) {
          final text = row.toString();
          options.add(XflowFieldOption(label: text, value: text));
        }
      }
    }
    final childrenRaw = json['children'];
    final children = <String>[];
    if (childrenRaw is List) {
      for (final row in childrenRaw) {
        if (row != null) children.add(row.toString());
      }
    }
    return XflowField(
      key: (json['key'] ?? '').toString(),
      type: (json['type'] ?? 'text').toString(),
      label: (json['label'] ?? json['title'] ?? json['name'] ?? '').toString(),
      placeholder: (json['placeholder'] ?? '').toString(),
      required: json['required'] == true || json['isRequired'] == true,
      readonly: json['readonly'] == true || json['readOnly'] == true,
      options: options,
      children: children,
      raw: json,
    );
  }

  /// 通用远程搜索配置；path 缺失时返回 null（不当作 remoteSearch 渲染）。
  XflowRemoteSearchConfig? get remoteSearch =>
      XflowRemoteSearchConfig.tryParse(raw['remoteSearch']);

  /// 上传字段若配置了 `meta.templateUrl`，表单展示模板下载。
  XflowUploadTemplate? get uploadTemplate => XflowUploadTemplate.tryParse(raw);

  /// 仅 `dynamicList` + `itemLayout=card` 走可新增分组；其它保持旧行编辑。
  bool get isCardDynamicList =>
      type == 'dynamicList' &&
      (raw['itemLayout'] ?? '').toString().trim() == 'card';

  /// 组标题前缀，展示为 `{itemTitle}{index+1}`。
  String get itemTitle {
    final title = (raw['itemTitle'] ?? '').toString().trim();
    if (title.isNotEmpty) return title;
    return label.isNotEmpty ? label : '一组';
  }

  String get addText {
    final text = (raw['addText'] ?? '').toString().trim();
    return text.isEmpty ? '新增一组' : text;
  }

  int get minItems {
    final rawMin = raw['minItems'];
    if (rawMin is num && rawMin.toInt() >= 0) return rawMin.toInt();
    final parsed = int.tryParse('$rawMin');
    if (parsed != null && parsed >= 0) return parsed;
    return required ? 1 : 0;
  }

  List<XflowField> get columnsAsFields {
    final cols = raw['columns'];
    if (cols is! List || cols.isEmpty) return const [];
    return cols
        .whereType<Map>()
        .map((c) => XflowField.fromJson(Map<String, dynamic>.from(c)))
        .where((c) => c.key.isNotEmpty)
        .toList(growable: false);
  }

  List<String> get moneyColumnKeys => columnsAsFields
      .where((c) => c.type == 'money')
      .map((c) => c.key)
      .toList(growable: false);

  bool get isUpload => type.trim().toLowerCase() == 'upload';

  bool visibleIn(Map<String, dynamic> values) {
    if (raw['hiddenOnCreate'] == true) return false;
    return matchesVisibleWhen(values);
  }

  /// 详情只看 visibleWhen。hiddenOnCreate 只影响填写，不把已提交的值藏掉。
  bool matchesVisibleWhen(Map<String, dynamic> values) {
    final cond = (raw['visibleWhen'] ?? '').toString().trim();
    if (cond.isEmpty) return true;
    return xflowParseFormCond(cond, values);
  }

  /// 卡片分组里的列：条件可以引用表单字段，也可以引用本组字段。
  bool visibleInGroup(
    Map<String, dynamic> formValues,
    Map<String, dynamic> group,
  ) => matchesVisibleWhen({...formValues, ...group});

  bool requiredIn(Map<String, dynamic> values) {
    if (required) return true;
    final cond = (raw['requiredWhen'] ?? '').toString().trim();
    if (cond.isEmpty) return false;
    return xflowParseFormCond(cond, values);
  }

  /// 卡片分组的组内必填缺口，文案含「付款1…」。非卡片 dynamicList 返回空。
  List<String> missingRequiredGroupLabels(
    dynamic rawValue, [
    Map<String, dynamic> formValues = const {},
  ]) {
    if (!isCardDynamicList) return const [];
    final groups = _asGroupList(rawValue);
    final cols = columnsAsFields;
    final min = minItems;
    final out = <String>[];
    if (groups.length < min) {
      out.add('$itemTitle$min');
      return out;
    }
    for (var i = 0; i < groups.length; i++) {
      final prefix = '$itemTitle${i + 1}';
      for (final col in cols) {
        if (!col.required) continue;
        if (!col.visibleInGroup(formValues, groups[i])) continue;
        if (!_groupCellHasValue(col, groups[i])) {
          out.add('$prefix${col.label.isEmpty ? col.key : col.label}');
        }
      }
    }
    return out;
  }
}

const _xflowSkipRequiredTypes = {'section', 'action', 'computed', 'row'};

bool xflowParseFormCond(String expr, Map<String, dynamic> values) {
  final trimmed = expr.trim();
  if (trimmed.isEmpty) return true;
  final ne = trimmed.indexOf('!=');
  if (ne > 0 && !trimmed.substring(0, ne).contains('=')) {
    return !xflowParseFormCond(
      '${trimmed.substring(0, ne).trim()}=${trimmed.substring(ne + 2).trim()}',
      values,
    );
  }
  final eq = trimmed.indexOf('=');
  if (eq <= 0) return true;
  final key = trimmed.substring(0, eq).trim();
  final want = trimmed.substring(eq + 1).trim();
  final got = values[key];
  if (got is List) return got.contains(want) || got.join('、') == want;
  return (got?.toString() ?? '') == want;
}

bool xflowValueFilled(dynamic value) {
  if (value == null) return false;
  if (value is String) return value.trim().isNotEmpty;
  if (value is List) return value.isNotEmpty;
  if (value is Map) return value.isNotEmpty;
  return true;
}

/// 与提交校验、星号一致：visibleWhen 隐藏的不拦，requiredWhen 成立才必填。
List<String> xflowMissingRequiredLabels(
  List<XflowField> fields,
  Map<String, dynamic> values,
) {
  final out = <String>[];
  for (final field in fields) {
    if (field.key.isEmpty || _xflowSkipRequiredTypes.contains(field.type)) {
      continue;
    }
    if (!field.visibleIn(values)) continue;
    if (field.isCardDynamicList) {
      out.addAll(field.missingRequiredGroupLabels(values[field.key], values));
      continue;
    }
    if (!field.requiredIn(values)) continue;
    if (xflowValueFilled(values[field.key])) continue;
    out.add(field.label.isEmpty ? field.key : field.label);
  }
  return out;
}

List<Map<String, dynamic>> _asGroupList(dynamic raw) {
  if (raw is List) {
    return raw
        .map(
          (e) => e is Map<String, dynamic>
              ? e
              : (e is Map ? Map<String, dynamic>.from(e) : null),
        )
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
  }
  if (raw is Map) return [Map<String, dynamic>.from(raw)];
  return const [];
}

bool _groupCellHasValue(XflowField col, Map<String, dynamic> group) {
  final val = group[col.key];
  if (col.type == 'upload') {
    if (val is! List) return false;
    return val.any((e) => e is Map && e['status'] != 'error');
  }
  if (val == null) return false;
  if (val is String) return val.trim().isNotEmpty;
  if (val is List) return val.isNotEmpty;
  if (val is Map) return val.isNotEmpty;
  if (val is num) return true;
  return val.toString().trim().isNotEmpty;
}

class XflowTemplateDetail {
  const XflowTemplateDetail({
    required this.templateKey,
    required this.title,
    required this.fields,
    required this.stages,
    required this.layout,
    required this.raw,
  });

  final String templateKey;
  final String title;
  final List<XflowField> fields;
  final List<Map<String, dynamic>> stages;
  final Map<String, dynamic> layout;
  final Map<String, dynamic> raw;
}

class XflowTodoHint {
  const XflowTodoHint({
    required this.id,
    required this.businessType,
    required this.businessId,
    required this.status,
    this.sourceStepId,
    this.kind = 'APPROVAL',
  });

  final int id;
  final String businessType;
  final int businessId;
  final String status;
  final int? sourceStepId;
  final String kind;
}

class XflowProposalItem {
  const XflowProposalItem({
    required this.id,
    required this.businessType,
    required this.code,
    required this.title,
    required this.status,
    required this.createdByName,
    required this.createdAt,
    this.todoHint,
    this.currentApprover,
    this.tag1,
    this.txType,
    this.proposalType,
    this.documentKind,
    this.templateKey,
    this.scaleWan,
    this.currentStep = 0,
    this.totalSteps = 0,
    this.canRefedit = false,
    this.primaryAction,
    this.actionTitle,
    this.requiredFields = const <String>[],
    this.requiredFieldDefs = const <XflowTodoFieldDef>[],
    this.highlights = const <ApprovalListHighlight>[],
    this.invoiceReturnStatus,
    this.invoiceReturnDetail,
    this.canUrgeInvoice = false,
  });

  final int id;
  final String businessType;
  final String code;
  final String title;
  final String status;
  final String createdByName;
  final DateTime? createdAt;
  final XflowTodoHint? todoHint;
  final String? currentApprover;
  final String? tag1;
  final String? txType;
  final String? proposalType;
  final String? documentKind;
  final String? templateKey;
  final String? scaleWan;
  final int currentStep;
  final int totalSteps;
  final bool canRefedit;
  final String? primaryAction;
  final String? actionTitle;
  final List<String> requiredFields;
  final List<XflowTodoFieldDef> requiredFieldDefs;

  /// 列表上用来辨认单据的摘要，如双方主体、事项、金额。
  final List<ApprovalListHighlight> highlights;
  final String? invoiceReturnStatus;
  final String? invoiceReturnDetail;
  final bool canUrgeInvoice;

  bool get isPending =>
      status.toUpperCase() == 'OPEN' || status.toUpperCase() == 'PENDING';

  XflowProposalItem copyWith({
    String? currentApprover,
    String? code,
    String? title,
    String? status,
    String? createdByName,
    DateTime? createdAt,
    String? tag1,
    String? txType,
    String? proposalType,
    String? documentKind,
    String? templateKey,
    String? scaleWan,
    int? currentStep,
    int? totalSteps,
    bool? canRefedit,
    XflowTodoHint? todoHint,
    String? primaryAction,
    String? actionTitle,
    List<String>? requiredFields,
    List<XflowTodoFieldDef>? requiredFieldDefs,
    List<ApprovalListHighlight>? highlights,
    String? invoiceReturnStatus,
    String? invoiceReturnDetail,
    bool? canUrgeInvoice,
  }) {
    return XflowProposalItem(
      id: id,
      currentApprover: currentApprover ?? this.currentApprover,
      businessType: businessType,
      code: code ?? this.code,
      title: title ?? this.title,
      status: status ?? this.status,
      createdByName: createdByName ?? this.createdByName,
      createdAt: createdAt ?? this.createdAt,
      tag1: tag1 ?? this.tag1,
      txType: txType ?? this.txType,
      proposalType: proposalType ?? this.proposalType,
      documentKind: documentKind ?? this.documentKind,
      templateKey: templateKey ?? this.templateKey,
      scaleWan: scaleWan ?? this.scaleWan,
      currentStep: currentStep ?? this.currentStep,
      totalSteps: totalSteps ?? this.totalSteps,
      canRefedit: canRefedit ?? this.canRefedit,
      todoHint: todoHint ?? this.todoHint,
      primaryAction: primaryAction ?? this.primaryAction,
      actionTitle: actionTitle ?? this.actionTitle,
      requiredFields: requiredFields ?? this.requiredFields,
      requiredFieldDefs: requiredFieldDefs ?? this.requiredFieldDefs,
      highlights: highlights ?? this.highlights,
      invoiceReturnStatus: invoiceReturnStatus ?? this.invoiceReturnStatus,
      invoiceReturnDetail: invoiceReturnDetail ?? this.invoiceReturnDetail,
      canUrgeInvoice: canUrgeInvoice ?? this.canUrgeInvoice,
    );
  }
}

/// 审批列表卡片上的一行辨认信息。
class ApprovalListHighlight {
  const ApprovalListHighlight({required this.label, required this.value});

  final String label;
  final String value;
}

class XflowTodoFieldDef {
  const XflowTodoFieldDef({required this.key, this.label = '', this.type = ''});

  final String key;
  final String label;
  final String type;

  bool get isUpload => type.trim().toLowerCase() == 'upload';
}

List<XflowTodoFieldDef> parseXflowTodoFieldDefs(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map)
        XflowTodoFieldDef(
          key: '${item['key'] ?? ''}'.trim(),
          label: '${item['label'] ?? ''}'.trim(),
          type: '${item['type'] ?? ''}'.trim(),
        ),
  ].where((item) => item.key.isNotEmpty).toList(growable: false);
}

class XflowSubmissionDetail {
  const XflowSubmissionDetail({
    required this.id,
    required this.templateKey,
    required this.businessType,
    required this.businessId,
    required this.title,
    required this.status,
    required this.formData,
    required this.createdById,
    required this.createdAt,
    this.createdByName = '',
    this.proposalType = '',
    this.documentKind = '',
    this.subStatus = '',
  });

  final int id;
  final String templateKey;
  final String businessType;
  final int businessId;
  final String title;
  final String status;
  final Map<String, dynamic> formData;
  final int createdById;
  final String createdByName;
  final DateTime? createdAt;

  /// 服务端中文类型标签（模板标题），列表种类/类型展示用。
  final String proposalType;
  final String documentKind;

  /// 终审通过后的办理子状态，如「待出纳支付」「待核验发票」。
  final String subStatus;

  factory XflowSubmissionDetail.fromJson(Map<String, dynamic> json) {
    final form = json['formData'];
    return XflowSubmissionDetail(
      id: _xflowInt(json['id']),
      templateKey: (json['templateKey'] ?? '').toString(),
      businessType: (json['businessType'] ?? '').toString(),
      businessId: _xflowInt(json['businessId']),
      title: (json['title'] ?? '动态审批').toString(),
      status: (json['status'] ?? '').toString(),
      formData: form is Map ? Map<String, dynamic>.from(form) : const {},
      createdById: _xflowInt(json['createdById']),
      createdByName: (json['createdByName'] ?? json['initiatorName'] ?? '')
          .toString(),
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()),
      proposalType: (json['proposalType'] ?? json['documentType'] ?? '')
          .toString()
          .trim(),
      documentKind: (json['documentKind'] ?? '').toString().trim(),
      subStatus: (json['subStatus'] ?? '').toString().trim(),
    );
  }
}

int _xflowInt(dynamic value) {
  if (value == null) return 0;
  if (value is int) return value;
  if (value is String) {
    final s = value.trim();
    if (s.isEmpty) return 0;
    return int.tryParse(s) ?? 0;
  }
  if (value is num) {
    return int.tryParse(value.toString().split('.').first) ?? value.toInt();
  }
  return int.tryParse('$value') ?? 0;
}

class XflowProduct {
  const XflowProduct({
    required this.name,
    required this.platformProductId,
    required this.ratio,
  });

  final String name;
  final String platformProductId;
  final String ratio;
}

class XflowSettlementSlot {
  const XflowSettlementSlot({
    required this.seq,
    required this.slotType,
    required this.name,
    required this.ratio,
    required this.tags,
  });

  final int seq;
  final String slotType;
  final String name;
  final String ratio;
  final List<String> tags;
}

class XflowProposalDetail {
  const XflowProposalDetail({
    required this.id,
    required this.code,
    required this.title,
    required this.status,
    required this.summary,
    required this.beaconId,
    required this.ownerName,
    required this.amountText,
    required this.formValues,
    required this.products,
    required this.slots,
    required this.createdById,
    required this.raw,
  });

  final int id;
  final String code;
  final String title;
  final String status;
  final String summary;
  final String beaconId;
  final String ownerName;
  final String amountText;
  final Map<String, dynamic> formValues;
  final List<XflowProduct> products;
  final List<XflowSettlementSlot> slots;
  final int createdById;
  final Map<String, dynamic> raw;

  bool get canReedit => status.toLowerCase() == 'rejected';
}

class XflowApprovalStep {
  const XflowApprovalStep({
    required this.stepNo,
    required this.stepName,
    required this.decision,
    required this.assigneeId,
    required this.assigneeName,
    required this.comment,
    required this.updatedAt,
    required this.raw,
    this.allowTransfer = false,
  });

  final int stepNo;
  final String stepName;
  final String decision;
  final int assigneeId;
  final String assigneeName;
  final String comment;
  final DateTime? updatedAt;
  final Map<String, dynamic> raw;
  final bool allowTransfer;
}

class XflowApprovalTrail {
  const XflowApprovalTrail({
    required this.status,
    required this.initiatorId,
    required this.steps,
    required this.raw,
  });

  final String status;
  final int initiatorId;
  final List<XflowApprovalStep> steps;
  final Map<String, dynamic> raw;
}

class XflowDetailBundle {
  const XflowDetailBundle({
    required this.detail,
    required this.trail,
    required this.fields,
    required this.detailConfig,
    required this.stages,
    required this.myTodo,
    this.assigneeNames = const {},
    this.ccList = const [],
    this.canReedit = false,
    this.layout = const {},
    this.isDesignatedInitiator = false,
    this.isPusher = false,
    this.canDeleteDraft = false,
    this.canWithdraw = false,
  });

  final XflowProposalDetail detail;
  final XflowApprovalTrail? trail;
  final List<XflowField> fields;
  final Map<String, dynamic> detailConfig;
  final List<Map<String, dynamic>> stages;
  final XflowTodoHint? myTodo;
  final Map<int, String> assigneeNames;
  final List<Map<String, dynamic>> ccList;
  final bool canReedit;
  final Map<String, dynamic> layout;

  /// 「待发起」提案中，当前用户是被推送的代发起人（owner_id == me）。
  final bool isDesignatedInitiator;

  /// 「待发起」提案中，当前用户是推送人（创建人，已推送给他人代发起）。
  final bool isPusher;

  /// 创建人本人的草稿(DRAFT)可删除。
  final bool canDeleteDraft;

  /// 创建人的审批中提案可撤回。已通过或进入办理后不可撤回。
  final bool canWithdraw;
}

extension XflowApprovalTrailExt on XflowApprovalTrail {
  int get currentStep {
    final v = raw['currentStep'];
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 1;
  }

  /// 并行时后端置 0，勿再依赖其等于某一步。
  bool get isParallel =>
      (raw['stageExecutionMode'] ?? '').toString().toUpperCase() == 'PARALLEL';

  String get currentNodeLabel =>
      (raw['currentNodeLabel'] ?? '').toString().trim();

  List<int> get currentSteps {
    final v = raw['currentSteps'];
    if (v is! List) return const [];
    return v
        .map((e) => e is num ? e.toInt() : int.tryParse('$e') ?? 0)
        .where((n) => n > 0)
        .toList(growable: false);
  }

  String? get createdAtRaw => raw['createdAt']?.toString();
  String? get finishedAtRaw => raw['finishedAt']?.toString();
}

extension XflowApprovalStepExt on XflowApprovalStep {
  String get stepType => (raw['stepType'] ?? '').toString();
  String get stageName => (raw['stageName'] ?? '').toString().trim();
  int get sourceStageNo {
    final v = raw['sourceStageNo'];
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  bool? get isCurrent {
    final v = raw['isCurrent'];
    if (v is bool) return v;
    if (v == null) return null;
    final s = '$v'.toLowerCase();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
    return null;
  }

  String get decidedAtRaw =>
      (raw['decidedAt'] ?? raw['updatedAt'] ?? '').toString();

  /// 或签：任一人通过即可。n 人通过（requiredApprovals > 1）不是或签。
  bool get isOrSign {
    final mode = (raw['parallelMode'] ?? '').toString().toUpperCase();
    if (mode != 'PARALLEL_N_OF_M' && mode != 'PARALLEL_ANY') return false;
    final required = raw['requiredApprovals'];
    final n = required is num
        ? required.toInt()
        : int.tryParse('${required ?? ''}') ?? 0;
    return n <= 1;
  }
}

Map<String, dynamic> parseLayout(dynamic rawLayout) {
  if (rawLayout is Map<String, dynamic>) return rawLayout;
  if (rawLayout is String && rawLayout.trim().isNotEmpty) {
    try {
      final json = jsonDecode(rawLayout);
      if (json is Map<String, dynamic>) return json;
    } catch (_) {}
  }
  return const <String, dynamic>{};
}

class ApprovalCommentAttachment {
  const ApprovalCommentAttachment({
    required this.name,
    required this.objectKey,
    this.size = 0,
    this.mimeType = '',
  });

  final String name;
  final String objectKey;
  final int size;
  final String mimeType;

  static final _imageExt = RegExp(
    r'\.(jpg|jpeg|png|heic|heif|gif|webp|bmp)(\?|#|$)',
  );

  bool get isImage {
    if (mimeType.toLowerCase().startsWith('image/')) return true;
    if (_imageExt.hasMatch(name.trim().toLowerCase())) return true;
    return _imageExt.hasMatch(objectKey.trim().toLowerCase());
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'objectKey': objectKey,
    if (size > 0) 'size': size,
    if (mimeType.isNotEmpty) 'mimeType': mimeType,
  };

  /// 供 resolveFileUrl / openXflowAttachment 使用的通用 item 形态。
  Map<String, dynamic> toFileItem() {
    final isHttp =
        objectKey.startsWith('http://') || objectKey.startsWith('https://');
    return <String, dynamic>{
      'fileName': name,
      'objectKey': objectKey,
      if (isHttp) 'url': objectKey,
      if (mimeType.isNotEmpty) 'mimeType': mimeType,
    };
  }

  factory ApprovalCommentAttachment.fromJson(Map<String, dynamic> json) {
    final key =
        (json['objectKey'] ??
                json['object_key'] ??
                json['url'] ??
                json['fileUrl'] ??
                '')
            .toString()
            .trim();
    return ApprovalCommentAttachment(
      name: (json['name'] ?? json['fileName'] ?? '附件').toString(),
      objectKey: key,
      size: _xflowInt(json['size']),
      mimeType: (json['mimeType'] ?? json['contentType'] ?? '').toString(),
    );
  }
}

class ApprovalCommentItem {
  const ApprovalCommentItem({
    required this.id,
    required this.authorUserId,
    required this.authorName,
    required this.bodyText,
    this.mentionUserIds = const [],
    this.attachments = const [],
    this.parentId,
    this.authorAvatarPreset = '',
    this.authorAvatarObjectKey = '',
    this.createdAt,
  });

  final int id;
  final int authorUserId;
  final String authorName;
  final String bodyText;
  final List<int> mentionUserIds;
  final List<ApprovalCommentAttachment> attachments;
  final int? parentId;
  final String authorAvatarPreset;
  final String authorAvatarObjectKey;
  final DateTime? createdAt;
}

class ApprovalStakeholderPerson {
  const ApprovalStakeholderPerson({
    required this.id,
    required this.displayName,
    this.role = '',
  });

  final int id;
  final String displayName;
  final String role;
}

/// 申请单上的上传字段。复制新草稿时不带原附件，避免沿用旧文件。
const kApprovalUploadFormKeys = {
  'files',
  'attachments',
  'planFiles',
  'productFiles',
  'contractFiles',
  'contractAttachment',
  'invoiceAttachment',
  'invoiceOrReceipt',
  'paymentScreenshot',
};

/// 审批通过后待办回写到原单的字段。复制新草稿时不能带上。
const kApprovalTaskTodoFormKeys = {
  'actualPayAmount',
  'repayAmount',
  'paymentVoucher',
  'paymentVoucherFiles',
  'invoiceFiles',
  'verifyResult',
  'passed',
  'fileDestination',
  'expressTrackingNo',
  'expressSentAt',
  'signedAt',
  'openAccountFilledAt',
  'returnedInvoice',
  'writeOffReason',
  'receiptVoucher',
  'bankAccountName',
  'bankName',
  'bankAccountNo',
  'merchantPlatform',
  'merchantNo',
  'merchantName',
};

/// 列表展示时收掉连续重复的发起人前缀。
/// 「冯静 - 冯静 - 资质使用」→「冯静 - 资质使用」。
String normalizeDuplicatedInitiatorTitle(String title) {
  var value = title.trim();
  while (true) {
    final parts = value
        .split(' - ')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.length < 3 || parts[0] != parts[1]) return value;
    value = parts.skip(1).join(' - ');
  }
}

/// 复制或再次提交前去掉「发起人 - 」前缀。
/// 服务端落标题时会再拼一次发起人，原样提交就会变成「冯静 - 冯静 - 资质使用」。
String stripInitiatorTitlePrefix(
  String title,
  Iterable<String> initiatorNames,
) {
  var value = title.trim();
  final names = <String>{
    for (final name in initiatorNames)
      if (name.trim().isNotEmpty) name.trim(),
  };
  while (value.isNotEmpty) {
    final parts = value.split(' - ');
    if (parts.length < 2) break;
    final head = parts.first.trim();
    if (head.isEmpty) break;
    final matchesInitiator = names.contains(head);
    final duplicated = parts.length >= 3 && head == parts[1].trim();
    if (!matchesInitiator && !duplicated) break;
    value = parts.skip(1).map((part) => part.trim()).join(' - ').trim();
    if (!matchesInitiator) break;
  }
  return value;
}

void stripCopiedApprovalTitle(
  Map<String, dynamic> values,
  Iterable<String> initiatorNames,
) {
  final raw = (values['title'] ?? '').toString();
  if (raw.trim().isEmpty) return;
  final stripped = stripInitiatorTitlePrefix(raw, initiatorNames);
  if (stripped.isEmpty) {
    values.remove('title');
  } else {
    values['title'] = stripped;
  }
}

/// 复制审批时去掉身份/流程字段、待办办理结果和申请附件。
Map<String, dynamic> copyableApprovalFormValues(Map<String, dynamic> source) {
  const strip = {
    'id',
    'proposalId',
    'businessId',
    'businessType',
    'code',
    'proposalCode',
    'status',
    'createdAt',
    'updatedAt',
    'submittedAt',
    'createdBy',
    'createdById',
    'createdByName',
    'wfInstanceId',
    'instanceId',
    'approvalId',
    'todoId',
    'serialNo',
    'flowNo',
    'docNo',
    ...kApprovalTaskTodoFormKeys,
    ...kApprovalUploadFormKeys,
  };
  final out = <String, dynamic>{};
  source.forEach((key, value) {
    if (strip.contains(key) || _isApprovalUploadValue(value)) return;
    out[key] = _stripNestedApprovalUploads(value);
  });
  return out;
}

bool _isApprovalUploadItem(Object? value) {
  if (value is! Map) return false;
  final map = value.map((key, item) => MapEntry('$key', item));
  if ('${map['objectKey'] ?? ''}'.trim().isNotEmpty) return true;
  if ('${map['url'] ?? ''}'.trim().isNotEmpty) return true;
  final name = '${map['fileName'] ?? map['name'] ?? ''}'.trim();
  return name.isNotEmpty &&
      (map.containsKey('objectKey') ||
          map.containsKey('status') ||
          map.containsKey('size') ||
          map.containsKey('mimeType'));
}

bool _isApprovalUploadValue(Object? value) {
  if (value is! List || value.isEmpty) return false;
  var uploads = 0;
  for (final item in value) {
    if (_isApprovalUploadItem(item)) uploads++;
  }
  return uploads > 0 && uploads == value.length;
}

Object? _stripNestedApprovalUploads(Object? value) {
  if (value is Map) {
    final out = <String, dynamic>{};
    value.forEach((key, item) {
      final name = '$key';
      if (kApprovalUploadFormKeys.contains(name) ||
          kApprovalTaskTodoFormKeys.contains(name) ||
          _isApprovalUploadValue(item)) {
        return;
      }
      out[name] = _stripNestedApprovalUploads(item);
    });
    return out;
  }
  if (value is List) {
    return [for (final item in value) _stripNestedApprovalUploads(item)];
  }
  return value;
}
