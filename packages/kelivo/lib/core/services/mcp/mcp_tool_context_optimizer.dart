import 'dart:convert';

const int _kCompactToolThreshold = 12;
const int _kCompactToolCharsLimit = 8000;
const int _kPruneToolThreshold = 16;
const int _kMaxSelectedTools = 18;
const int _kMaxToolDescChars = 160;
const int _kMaxParamDescChars = 80;
const int _kMinExplicitToolNameLen = 6;

final RegExp _kAsciiTokenRe = RegExp(r'[a-z0-9]{2,}');
final RegExp _kCjkRunRe = RegExp(r'[\u4e00-\u9fff]{2,}');
final RegExp _kWhitespaceRe = RegExp(r'\s+');

const Set<String> _kAsciiStopWords = <String>{
  'the', 'and', 'for', 'with', 'from', 'that', 'this', 'what', 'which', 'how',
  'can', 'you', 'please', 'help', 'get', 'list', 'show', 'find', 'check',
  'are', 'was', 'will', 'have', 'has', 'all', 'not', 'but', 'your', 'our',
  'its',
};

const Set<String> _kCjkStopBigrams = <String>{
  '帮我', '一下', '请问', '查看', '查询', '我的', '自己', '个人', '可以', '能否',
  '是否', '这个', '那个', '今天', '最近', '现在', '目前', '什么', '哪些', '怎么',
  '如何', '没有', '相关', '关于', '分析', '总结', '生成', '列出', '获取', '看看',
  '告诉', '给我', '需要', '想要', '帮助', '所有', '全部', '情况', '数据', '信息',
};

const List<({List<String> prefixes, List<String> keywords})> _kDomainRules = [
  (
    prefixes: ['dunes_kb_'],
    keywords: ['知识库', '文档', '制度', '手册', '规范', '流程文件', '案例', '资料', '方案', 'wiki', 'kb'],
  ),
  (
    prefixes: ['dunes_meetings_'],
    keywords: ['会议', '纪要', '转写', '逐字稿', '参会', '例会', '评审会', '复盘', 'meeting'],
  ),
  (
    prefixes: ['dunes_task'],
    keywords: ['任务', '千机', '子任务', '拆任务', '拆解', '拆成', '排期', '逾期', '阻塞', '进展', 'task'],
  ),
  (
    prefixes: ['dunes_todo'],
    keywords: ['待办', '审批', '报销', '付款', '请假', '合同', 'todo'],
  ),
  (
    prefixes: ['dunes_proposal'],
    keywords: ['提案', '报价', '业务成本', '毛利', 'sla', '复核', 'proposal'],
  ),
  (
    prefixes: ['dunes_im_'],
    keywords: ['消息', '群聊', '单聊', '会话', '聊天', '发给', '发送到', '发到群', '催办', '未读', 'im'],
  ),
  (
    prefixes: ['dunes_drive_'],
    keywords: ['微盘', '网盘', '云盘', '文件', '存盘', '上传', 'drive'],
  ),
  (
    prefixes: ['dunes_org_'],
    keywords: ['通讯录', '同事', '成员', '部门', '员工', '找人', '联系方式', '负责人'],
  ),
  (
    prefixes: ['dunes_qianji_'],
    keywords: [
      '资金', '流向', '月结', '账单', '借调', '差旅', '画像', '工作情况', '热力', '使用情况',
      '督导', '研发账号', 'cursor', '经营', '看板', '饕', 'qianji',
    ],
  ),
  (
    prefixes: ['dunes_lighthouse_'],
    keywords: ['灯塔', '销售额', '销售数据', '渠道', '供给', '面值', 'lighthouse'],
  ),
  (
    prefixes: ['dunes_req_'],
    keywords: ['需求池', '提需求', '需求', '附议', 'bug', '反馈', '迭代'],
  ),
  (
    prefixes: ['bp_'],
    keywords: ['bp', '商业计划书', '路演', '融资', 'ppt', '红队', '投行'],
  ),
  (
    prefixes: ['doc_'],
    keywords: [
      '文件', '网页', 'html', 'ppt', 'pptx', 'excel', 'xlsx', '表格',
      'word', 'docx', 'pdf', 'markdown', '导出', '做一份', '做个',
      '修改', '改一下', '换配色', '换风格', '加一页', '删掉', '版本',
    ],
  ),
];

const List<String> _kFamilyPrefixes = <String>[
  'dunes_kb_',
  'dunes_meetings_',
  'dunes_task',
  'dunes_todo',
  'dunes_proposal',
  'dunes_im_',
  'dunes_drive_',
  'dunes_org_',
  'dunes_qianji_',
  'dunes_lighthouse_',
  'dunes_req_',
  'bp_',
  'doc_',
];

const List<String> _kPermissionKeywords = <String>[
  '权限', '能否看', '能不能看', '查看他人', '看别人', '别人的', '他人', '全员', '督导',
];

const List<String> _kRadarKeywords = <String>['管理雷达', '今日简报'];

const Set<String> _kRadarTools = <String>{
  'dunes_todos_list',
  'dunes_proposals_list',
  'dunes_tasks_list',
  'dunes_meetings_list',
};

/// Reduces MCP tool context bloat by selecting task-relevant tools when many
/// MCP tools are attached and compacting verbose descriptions/schema metadata.
///
/// Built-in non-MCP tools are always preserved untouched when [isMcpTool] is
/// supplied.
List<Map<String, dynamic>> optimizeMcpToolDefinitions(
  List<Map<String, dynamic>> toolDefs, {
  required List<Map<String, dynamic>> messages,
  bool Function(String toolName)? isMcpTool,
}) {
  if (toolDefs.isEmpty) return toolDefs;

  final mcpDefs = <Map<String, dynamic>>[];
  final mcpIndices = <int>[];
  for (var i = 0; i < toolDefs.length; i++) {
    final name = _toolName(toolDefs[i]);
    if (isMcpTool == null || (name.isNotEmpty && isMcpTool(name))) {
      mcpDefs.add(toolDefs[i]);
      mcpIndices.add(i);
    }
  }
  if (mcpDefs.isEmpty) return toolDefs;

  final selectedMcp = mcpDefs.length > _kPruneToolThreshold
      ? _selectRelevantTools(mcpDefs, messages)
      : mcpDefs;
  final rawBytes = utf8.encode(jsonEncode(mcpDefs)).length;
  final shouldCompact =
      mcpDefs.length > _kCompactToolThreshold ||
      rawBytes > _kCompactToolCharsLimit;
  final optimizedMcp = shouldCompact
      ? selectedMcp.map(_compactTool).toList(growable: false)
      : selectedMcp;

  if (isMcpTool == null) return optimizedMcp;

  // Rebuild list preserving non-MCP tools and relative order of kept MCP tools.
  final mcpIndexSet = mcpIndices.toSet();
  final keptMcpByName = <String, Map<String, dynamic>>{
    for (final tool in optimizedMcp) _toolName(tool): tool,
  };
  final result = <Map<String, dynamic>>[];
  for (var i = 0; i < toolDefs.length; i++) {
    if (!mcpIndexSet.contains(i)) {
      result.add(toolDefs[i]);
      continue;
    }
    final name = _toolName(toolDefs[i]);
    final kept = keptMcpByName.remove(name);
    if (kept != null) result.add(kept);
  }
  return result;
}

List<Map<String, dynamic>> _selectRelevantTools(
  List<Map<String, dynamic>> tools,
  List<Map<String, dynamic>> messages,
) {
  final (latestUser, prevUser) = _recentUserTexts(messages);
  if (latestUser.trim().isEmpty) return tools;
  final latestLower = latestUser.toLowerCase();
  final prevLower = prevUser.toLowerCase();

  final pinned = <String>{};
  final historyPrefixes = <String>{};
  for (final msg in messages) {
    if (msg['role'] != 'assistant') continue;
    final rawCalls = msg['tool_calls'];
    if (rawCalls is! List) continue;
    for (final entry in rawCalls) {
      if (entry is! Map) continue;
      final fn = entry['function'];
      if (fn is! Map) continue;
      final name = '${fn['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      pinned.add(name);
      final prefix = _familyPrefix(name);
      if (prefix != null) historyPrefixes.add(prefix);
    }
  }

  final activePrefixes = <String, int>{};
  for (final rule in _kDomainRules) {
    var weight = 0;
    for (final kw in rule.keywords) {
      if (latestLower.contains(kw)) {
        weight = 3;
        break;
      }
      if (prevLower.isNotEmpty && prevLower.contains(kw) && weight < 1) {
        weight = 1;
      }
    }
    if (weight > 0) {
      for (final p in rule.prefixes) {
        final cur = activePrefixes[p] ?? 0;
        if (weight > cur) activePrefixes[p] = weight;
      }
    }
  }

  final askPerm =
      _containsAny(latestLower, _kPermissionKeywords) ||
      _containsAny(prevLower, _kPermissionKeywords);
  final askRadar = _containsAny(latestLower, _kRadarKeywords);
  final latestTerms = _extractTerms(latestLower);
  final prevTerms = _extractTerms(prevLower);

  final items = <({int idx, String name, int score, bool pin})>[];
  var hasSignal = pinned.isNotEmpty;
  for (var i = 0; i < tools.length; i++) {
    final (name, desc, propNames) = _inspectTool(tools[i]);
    var pin = pinned.contains(name);
    if (!pin &&
        name.length >= _kMinExplicitToolNameLen &&
        latestLower.contains(name.toLowerCase())) {
      pin = true;
    }
    if (askRadar && _kRadarTools.contains(name)) pin = true;
    if (askPerm &&
        (name == 'dunes_kb_access' || name == 'dunes_meetings_access')) {
      pin = true;
    }
    var score = 0;
    activePrefixes.forEach((prefix, weight) {
      if (name.startsWith(prefix)) score += 10 * weight;
    });
    final fam = _familyPrefix(name);
    if (fam != null && historyPrefixes.contains(fam)) score += 3;

    final nameBlob = name
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .replaceAll('.', ' ');
    final descBlob = '$desc ${propNames.join(' ')}'.toLowerCase();
    score += _lexicalScore(nameBlob, descBlob, latestTerms) * 3;
    score += _lexicalScore(nameBlob, descBlob, prevTerms);
    if (pin || score > 0) hasSignal = true;
    items.add((idx: i, name: name, score: score, pin: pin));
  }

  if (!hasSignal) return tools;

  final selectedIndices = <int>{};
  for (final it in items) {
    if (it.pin) selectedIndices.add(it.idx);
  }
  final candidates = items
      .where((it) => !selectedIndices.contains(it.idx) && it.score > 0)
      .toList();
  candidates.sort((a, b) {
    final cmp = b.score.compareTo(a.score);
    return cmp != 0 ? cmp : a.idx.compareTo(b.idx);
  });
  for (final it in candidates) {
    if (selectedIndices.length >= _kMaxSelectedTools) break;
    selectedIndices.add(it.idx);
  }

  var hasKb = false;
  var hasMeetings = false;
  int? kbAccessIdx;
  int? meetingsAccessIdx;
  for (final it in items) {
    if (it.name == 'dunes_kb_access') kbAccessIdx = it.idx;
    if (it.name == 'dunes_meetings_access') meetingsAccessIdx = it.idx;
    if (selectedIndices.contains(it.idx)) {
      if (it.name.startsWith('dunes_kb_')) hasKb = true;
      if (it.name.startsWith('dunes_meetings_')) hasMeetings = true;
    }
  }
  if (hasKb && kbAccessIdx != null) selectedIndices.add(kbAccessIdx);
  if (hasMeetings && meetingsAccessIdx != null) {
    selectedIndices.add(meetingsAccessIdx);
  }

  return [
    for (var i = 0; i < tools.length; i++)
      if (selectedIndices.contains(i)) tools[i],
  ];
}

(String, String) _recentUserTexts(List<Map<String, dynamic>> messages) {
  var latest = '';
  var prev = '';
  for (var i = messages.length - 1; i >= 0; i--) {
    if (messages[i]['role'] != 'user') continue;
    final text = _extractMessageText(messages[i]['content']);
    if (text.trim().isEmpty) continue;
    if (latest.isEmpty) {
      latest = text;
    } else {
      prev = text;
      break;
    }
  }
  return (latest, prev);
}

String _extractMessageText(Object? content) {
  if (content is String) return content;
  if (content is List) {
    final buf = StringBuffer();
    for (final part in content) {
      if (part is! Map || part['type'] != 'text') continue;
      final text = part['text'];
      if (text is String && text.isNotEmpty) {
        if (buf.isNotEmpty) buf.writeln();
        buf.write(text);
      }
    }
    return buf.toString();
  }
  return '';
}

String _toolName(Map<String, dynamic> tool) {
  final fn = tool['function'];
  if (fn is Map) return '${fn['name'] ?? ''}'.trim();
  return '';
}

(String, String, List<String>) _inspectTool(Map<String, dynamic> tool) {
  final fn = tool['function'];
  if (fn is! Map) return ('', '', const []);
  final name = '${fn['name'] ?? ''}'.trim();
  final desc = '${fn['description'] ?? ''}';
  final props = <String>[];
  final params = fn['parameters'];
  if (params is Map && params['properties'] is Map) {
    for (final key in (params['properties'] as Map).keys) {
      props.add('$key');
    }
  }
  return (name, desc, props);
}

String? _familyPrefix(String name) {
  for (final p in _kFamilyPrefixes) {
    if (name.startsWith(p)) return p;
  }
  return null;
}

bool _containsAny(String text, List<String> keywords) {
  if (text.isEmpty) return false;
  for (final kw in keywords) {
    if (text.contains(kw)) return true;
  }
  return false;
}

({List<String> tokens, List<String> bigrams}) _extractTerms(String text) {
  if (text.isEmpty) return (tokens: const [], bigrams: const []);
  final tokens = <String>{};
  for (final m in _kAsciiTokenRe.allMatches(text)) {
    final tok = m.group(0)!;
    if (!_kAsciiStopWords.contains(tok)) tokens.add(tok);
  }
  final bigrams = <String>{};
  for (final m in _kCjkRunRe.allMatches(text)) {
    final run = m.group(0)!;
    for (var i = 0; i + 1 < run.length; i++) {
      final bg = run.substring(i, i + 2);
      if (!_kCjkStopBigrams.contains(bg)) bigrams.add(bg);
    }
  }
  return (tokens: tokens.toList(), bigrams: bigrams.toList());
}

int _lexicalScore(
  String nameBlob,
  String descBlob,
  ({List<String> tokens, List<String> bigrams}) terms,
) {
  var score = 0;
  for (final tok in terms.tokens) {
    if (nameBlob.contains(tok)) {
      score += 4;
    } else if (descBlob.contains(tok)) {
      score += 2;
    }
  }
  for (final bg in terms.bigrams) {
    if (descBlob.contains(bg)) score += 2;
  }
  return score;
}

Map<String, dynamic> _compactTool(Map<String, dynamic> tool) {
  final fn = tool['function'];
  if (fn is! Map) return tool;
  final newFn = <String, dynamic>{};
  fn.forEach((k, v) {
    final key = '$k';
    if (key == 'description' && v is String) {
      newFn[key] = _compactText(v, _kMaxToolDescChars);
    } else if (key == 'parameters' && v is Map) {
      newFn[key] = _compactSchema(v);
    } else {
      newFn[key] = v;
    }
  });
  return {...tool, 'function': newFn};
}

Map<String, dynamic> _compactSchema(Map schema) {
  final out = <String, dynamic>{};
  schema.forEach((k, v) {
    final key = '$k';
    if (key == r'$schema' ||
        key == r'$id' ||
        key == r'$comment' ||
        key == 'examples' ||
        key == 'title') {
      return;
    }
    if (key == 'description' && v is String) {
      final compacted = _compactText(v, _kMaxParamDescChars);
      if (compacted.isNotEmpty) out[key] = compacted;
      return;
    }
    if (key == 'properties' && v is Map) {
      final newProps = <String, dynamic>{};
      v.forEach((propName, propVal) {
        newProps['$propName'] =
            propVal is Map ? _compactSchema(propVal) : propVal;
      });
      out[key] = newProps;
      return;
    }
    if ((key == 'items' || key == 'additionalProperties') && v is Map) {
      out[key] = _compactSchema(v);
      return;
    }
    if ((key == 'anyOf' || key == 'oneOf' || key == 'allOf') && v is List) {
      out[key] = [
        for (final item in v) item is Map ? _compactSchema(item) : item,
      ];
      return;
    }
    out[key] = v;
  });
  return out;
}

String _compactText(String s, int maxChars) {
  final normalized = s.trim().replaceAll(_kWhitespaceRe, ' ');
  if (maxChars <= 0 || normalized.length <= maxChars) return normalized;
  return '${normalized.substring(0, maxChars).replaceAll(RegExp(r'[ ，,；;。]+$'), '')}…';
}
