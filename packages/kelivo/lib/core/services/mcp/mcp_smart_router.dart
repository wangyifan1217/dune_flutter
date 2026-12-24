import '../../providers/mcp_provider.dart';
import 'mcp_mention_parser.dart';

/// Tier-1 everyday enterprise MCPs that can be safely auto-attached on demand
/// when the user's message clearly expresses a matching business intent.
///
/// Heavy, slow, or full-company high-privilege MCPs (`bpstudio`, `shushang`,
/// `shushang-verify`) are intentionally excluded here and handled via
/// [suggestSpecializedMcpServer] instead.
const List<({String serverId, List<String> keywords})> _kTier1AutoRouteRules = [
  (
    serverId: 'dunes_kb',
    keywords: [
      '知识库',
      '公司制度',
      '规章制度',
      '业务规范',
      '操作手册',
      '流程文件',
      '查资料',
      '查文档',
      '公司文档',
      'wiki',
      'sop',
    ],
  ),
  (
    serverId: 'dunes_meetings',
    keywords: [
      '会议纪要',
      '会议记录',
      '会议决策',
      '会议决议',
      '转写',
      '逐字稿',
      '参会',
      '例会',
      '评审会',
      '复盘会',
      '那场会',
      '上周的会',
      '本周会议',
      '最近会议',
      '我的会议',
    ],
  ),
  (
    serverId: 'dunes_workbench',
    keywords: [
      '待办',
      '审批',
      '报销',
      '付款单',
      '请假',
      '千机任务',
      '我的任务',
      '子任务',
      '逾期任务',
      '提案',
      '报价单',
      'sla',
      '微盘',
      '网盘',
      '云盘',
      '存微盘',
      '通讯录',
      '找同事',
      '联系方式',
      '群聊',
      '群消息',
      '发消息',
      '催办',
      '未读消息',
      '周报草稿',
      '写周报',
    ],
  ),
  (
    serverId: 'dunes_qianji',
    keywords: [
      '资金流向',
      '月结账单',
      '月结',
      '资金借调',
      '差旅报销',
      '差旅支出',
      '差旅汇总',
      '工作画像',
      '活跃热力',
      '督导统计',
      '研发账号',
      'cursor账号',
      '经营汇总',
      '经营看板',
      '千机',
    ],
  ),
  (
    serverId: 'dunes_lighthouse',
    keywords: [
      '灯塔',
      '销售额',
      '销售数据',
      '渠道数据',
      '资管损益',
      '经营概览',
      '大盘数据',
    ],
  ),
  (
    serverId: 'dunes_requirement',
    keywords: [
      '需求池',
      '提需求',
      '提个需求',
      '需求进度',
      '附议',
      '提bug',
      '产品需求',
    ],
  ),
];

/// Tier-2 heavy / slow / high-privilege MCPs surfaced as a one-tap suggestion
/// pill above the input bar instead of silent auto-attachment.
const List<({String serverId, String reason, List<String> keywords})>
_kTier2SuggestionRules = [
  (
    serverId: 'shushang-verify',
    reason: '检测到你想查数商核销',
    keywords: ['数商核销', '核销数据', '核销对账', '核销明细'],
  ),
  (
    serverId: 'shushang',
    reason: '检测到你想查数商业务数据',
    keywords: ['数商', '数商报表', '数商指标', '数商数据'],
  ),
  (
    serverId: 'bpstudio',
    reason: '检测到你想制作专业 BP',
    keywords: ['融资bp', '商业计划书', '融资计划书', '路演bp', '做一份bp', '做个bp', '写bp', 'bp大纲'],
  ),
];

const int _kMaxAutoRoutedServers = 3;

/// Infers Tier-1 enterprise MCP server IDs that should be auto-attached for
/// [prompt], filtered strictly to [availableServerIds] (so unauthorized or
/// disabled servers are never selected).
///
/// Returns an empty set for casual chat, writing, translation, or coding
/// prompts with no enterprise business intent.
Set<String> inferAutoRouteMcpServerIds(
  String? prompt,
  Iterable<String> availableServerIds,
) {
  final text = (prompt ?? '').trim().toLowerCase();
  if (text.isEmpty) return const <String>{};
  final available = availableServerIds.toSet();
  if (available.isEmpty) return const <String>{};

  final matched = <({String id, int hits})>[];
  for (final rule in _kTier1AutoRouteRules) {
    if (!available.contains(rule.serverId)) continue;
    var hits = 0;
    for (final kw in rule.keywords) {
      if (text.contains(kw)) {
        hits++;
      }
    }
    if (hits > 0) {
      matched.add((id: rule.serverId, hits: hits));
    }
  }
  if (matched.isEmpty) return const <String>{};
  matched.sort((a, b) => b.hits.compareTo(a.hits));
  return matched.take(_kMaxAutoRoutedServers).map((e) => e.id).toSet();
}

class McpSmartSuggestion {
  const McpSmartSuggestion({
    required this.server,
    required this.reason,
  });

  final McpServerConfig server;
  final String reason;
}

/// Returns a one-tap suggestion for a Tier-2 specialized MCP when [inputText]
/// matches its domain keywords, the user has access to it in [visibleServers],
/// and it is not already enabled in [activeServerIds] or `@`-mentioned.
McpSmartSuggestion? suggestSpecializedMcpServer(
  String inputText,
  List<McpServerConfig> visibleServers, {
  Set<String> activeServerIds = const <String>{},
}) {
  final text = inputText.trim().toLowerCase();
  if (text.length < 2) return null;

  final byId = <String, McpServerConfig>{
    for (final s in visibleServers)
      if (s.enabled) s.id: s,
  };
  if (byId.isEmpty) return null;

  final mentioned = extractMentionedMcpServerIds(inputText, visibleServers);
  if (mentioned.isNotEmpty) return null;
  for (final rule in _kTier2SuggestionRules) {
    final server = byId[rule.serverId];
    if (server == null) continue;
    for (final kw in rule.keywords) {
      if (text.contains(kw)) {
        if (activeServerIds.contains(server.id)) return null;
        return McpSmartSuggestion(server: server, reason: rule.reason);
      }
    }
  }
  return null;
}
