import 'dart:convert';

import 'package:Kelivo/embedded/host_inmemory_mcp.dart' show InMemoryMcpEngine;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import 'kelivo_host_export.dart' show turtleSessionMatches;

/// 饕（千机）子模块只读 MCP 引擎：
/// 将资金流向、月结、资金借调、差旅、工作情况/员工画像、使用热力、
/// AI/IM 会话督导、知识库督导、提案时效与研发账号统计暴露为只读工具。
/// 所有接口均沿用当前登录态与后端权限校验，无权限时优雅返回提示。
class DunesQianjiMcpEngine implements InMemoryMcpEngine {
  DunesQianjiMcpEngine({required this.originalSession, http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const serverId = 'dunes_qianji';
  static const serverName = '沙丘饕子模块';
  final AuthSession originalSession;
  final http.Client _client;
  final bool _ownsClient;
  bool _closed = false;

  static const int _maxPayloadChars = 9000;
  static const Duration _cacheTtl = Duration(seconds: 30);
  static const int _maxCacheEntries = 20;
  static final Map<String, ({String text, DateTime cachedAt})> _responseCache =
      <String, ({String text, DateTime cachedAt})>{};

  static const Map<String, String> _zhKeyMap = <String, String>{
    'activeUsers': '活跃人数',
    'sessionCount': '打开次数',
    'totalSessions': '总会话数',
    'totalTurns': '总对话轮次',
    'totalDocs': '文档总数',
    'totalUsers': '总人数',
    'deptName': '部门',
    'departmentName': '部门',
    'departments': '各部门明细',
    'userName': '姓名',
    'displayName': '姓名',
    'ownerName': '负责人',
    'totalIn': '总流入',
    'totalOut': '总流出',
    'netFlow': '净流入',
    'totalAmount': '总金额',
    'paidAmount': '已付金额',
    'unpaidAmount': '未付金额',
    'settled': '是否已结清',
    'settledCount': '已结清笔数',
    'unsettledCount': '未结清笔数',
    'settledAmount': '已结清金额',
    'unsettledAmount': '未结清金额',
    'overdueCount': '逾期数',
    'pendingCount': '待处理数',
    'completedCount': '已完成数',
    'slaRate': '时效达标率',
    'moduleKey': '功能模块',
    'modules': '模块明细',
    'people': '人员明细',
    'summary': '汇总',
    'items': '明细列表',
    'total': '总数',
    'status': '状态',
    'month': '月份',
    'from': '开始日期',
    'to': '结束日期',
  };

  static dynamic _localizeValue(String key, dynamic value) {
    if (key == 'durationMs' && value is num) {
      return '${(value / 60000).toStringAsFixed(1)}分钟';
    }
    if (value is String) {
      switch (value.trim().toUpperCase()) {
        case 'PENDING':
          return '待处理';
        case 'APPROVED':
          return '已通过';
        case 'REJECTED':
          return '已驳回';
        case 'COMPLETED':
        case 'DONE':
          return '已完成';
        case 'IN_PROGRESS':
          return '进行中';
        case 'OVERDUE':
          return '已逾期';
        case 'SETTLED':
          return '已结清';
        case 'UNSETTLED':
          return '未结清';
      }
    }
    return value;
  }

  static dynamic _compactJson(dynamic value) {
    if (value is Map) {
      final out = <String, dynamic>{};
      value.forEach((k, v) {
        if (v == null) return;
        if (v is String && v.trim().isEmpty) return;
        final rawKey = '$k';
        final compacted = _compactJson(_localizeValue(rawKey, v));
        if (compacted == null) return;
        if (compacted is List && compacted.isEmpty) return;
        if (compacted is Map && compacted.isEmpty) return;
        final labelKey = rawKey == 'durationMs'
            ? '使用时长'
            : (_zhKeyMap[rawKey] ?? rawKey);
        out[labelKey] = compacted;
      });
      return out;
    }
    if (value is List) {
      return value
          .map(_compactJson)
          .where((e) => e != null)
          .toList(growable: false);
    }
    return value;
  }

  /// 供「饕」快捷卡片并行预取使用，直接返回压缩后的真实业务摘要文本（复用 30s 内存缓存）。
  Future<String> fetchModuleSummary(
    String module, {
    Map<String, dynamic> args = const <String, dynamic>{},
  }) async {
    final res = await _call('dunes_qianji_query', <String, dynamic>{
      'module': module,
      ...args,
    });
    final content = res['content'];
    if (content is List && content.isNotEmpty && content.first is Map) {
      return '${(content.first as Map)['text'] ?? ''}'.trim();
    }
    return '';
  }

  @override
  Future<dynamic> handleMessage(dynamic message) async {
    if (_closed) return null;
    if (message is List) {
      final responses = <dynamic>[];
      for (final item in message) {
        final result = await _handle(item);
        if (result != null) responses.add(result);
      }
      return responses;
    }
    return _handle(message);
  }

  Future<Map<String, dynamic>?> _handle(dynamic raw) async {
    if (raw is! Map || raw.keys.any((key) => key is! String)) {
      return _rpcError(null, -32600, 'Invalid Request');
    }
    final request = Map<String, dynamic>.from(raw);
    final id = request['id'];
    final method = request['method'];
    try {
      final params = request['params'] is Map
          ? Map<String, dynamic>.from(request['params'] as Map)
          : <String, dynamic>{};
      switch (method) {
        case 'initialize':
          return _rpc(id, {
            'serverInfo': {'name': serverName, 'version': '1.0.0'},
            'protocolVersion': '2024-11-05',
            'capabilities': {
              'tools': {'listChanged': false},
            },
          });
        case 'notifications/initialized':
          return null;
        case 'ping':
          return _rpc(id, {});
        case 'tools/list':
          return _rpc(id, {'tools': _tools});
        case 'tools/call':
          final args = params['arguments'] is Map
              ? Map<String, dynamic>.from(params['arguments'] as Map)
              : <String, dynamic>{};
          return _rpc(
            id,
            await _call('${params['name'] ?? ''}', args).timeout(
              const Duration(seconds: 25),
              onTimeout: () => _error('请求饕子模块服务超时，请稍后重试。'),
            ),
          );
        default:
          return id == null ? null : _rpcError(id, -32601, 'Method not found');
      }
    } catch (_) {
      return _rpcError(id, -32603, 'Invalid request');
    }
  }

  String _currentMonth() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// 将 YYYY-MM-DD 或毫秒时间戳转为后端督导/热力接口要求的 UTC 毫秒时间戳字符串。
  String _toEpochMs(String raw, {required bool endOfDay}) {
    final v = raw.trim();
    if (v.isEmpty) return '';
    final asInt = int.tryParse(v);
    if (asInt != null && asInt > 100000000000) return '$asInt';
    final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(v);
    if (m != null) {
      final y = int.parse(m.group(1)!);
      final mo = int.parse(m.group(2)!);
      final d = int.parse(m.group(3)!);
      final dt = endOfDay
          ? DateTime(y, mo, d, 23, 59, 59, 999)
          : DateTime(y, mo, d);
      return dt.toUtc().millisecondsSinceEpoch.toString();
    }
    final parsed = DateTime.tryParse(v);
    if (parsed != null) {
      return parsed.toUtc().millisecondsSinceEpoch.toString();
    }
    return '';
  }

  String _buildQuery(Map<String, String> params) {
    final cleaned = <String, String>{};
    params.forEach((k, v) {
      if (v.trim().isNotEmpty) cleaned[k] = v.trim();
    });
    if (cleaned.isEmpty) return '';
    return '?${Uri(queryParameters: cleaned).query}';
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> args,
  ) async {
    final session = AuthSessionCoordinator.instance.session;
    if (_closed || !turtleSessionMatches(originalSession, session)) {
      return _error('沙丘登录状态已失效，请重新登录后再查询饕子模块。');
    }
    try {
      final effective = name == 'dunes_qianji_query'
          ? 'dunes_qianji_${'${args['module'] ?? ''}'.trim().toLowerCase()}'
          : name;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final monthStart = DateTime(now.year, now.month, 1);
      final weekAgo = today.subtract(const Duration(days: 6));

      String path;
      String? fallbackPath;
      var rangeHint = <String, String>{};

      switch (effective) {
        case 'dunes_qianji_cash_flow':
          // 对齐 QianjiCashFlowApi.board：默认当月 1 日至今日，必带 from/to/page/pageSize。
          final from = '${args['from'] ?? ''}'.trim().isEmpty
              ? _ymd(monthStart)
              : '${args['from']}'.trim();
          final to = '${args['to'] ?? ''}'.trim().isEmpty
              ? _ymd(today)
              : '${args['to']}'.trim();
          rangeHint = {'from': from, 'to': to};
          path =
              '/qianji/cash-flow/board${_buildQuery({'from': from, 'to': to, 'page': '1', 'pageSize': '20'})}';
          break;
        case 'dunes_qianji_monthly_bill':
          final month = '${args['month'] ?? ''}'.trim().isEmpty
              ? _currentMonth()
              : '${args['month']}'.trim();
          rangeHint = {'month': month};
          path = '/qianji/monthly-bills/board${_buildQuery({'month': month})}';
          break;
        case 'dunes_qianji_fund_secondments':
          // 对齐 FundSecondmentService：page 从 0 开始，参数名为 pageSize 与 settled(true/false)。
          final q = '${args['keyword'] ?? ''}'.trim();
          final rawStatus = '${args['status'] ?? ''}'.trim().toLowerCase();
          final settled = switch (rawStatus) {
            'settled' || 'true' || '已结清' || '已归还' => 'true',
            'unsettled' || 'pending' || 'false' || '未结清' || '未归还' => 'false',
            _ => '',
          };
          path =
              '/xflow/fund-secondments${_buildQuery({'page': '0', 'pageSize': '20', 'q': q, 'settled': settled})}';
          break;
        case 'dunes_qianji_travel_summary':
          // 对齐 NativeQianjiTravelPage：未指定时默认近 7 天，避免全量历史导致口径不一致。
          final from = '${args['from'] ?? ''}'.trim().isEmpty
              ? _ymd(weekAgo)
              : '${args['from']}'.trim();
          final to = '${args['to'] ?? ''}'.trim().isEmpty
              ? _ymd(today)
              : '${args['to']}'.trim();
          rangeHint = {'from': from, 'to': to};
          path =
              '/travel-orders/summary${_buildQuery({'from': from, 'to': to})}';
          break;
        case 'dunes_qianji_work_profile':
          // 「饕」默认看团队画像（无权 403 时自动回退个人画像），同时支持 from/to 与 month。
          final scope = '${args['scope'] ?? 'team'}'.trim().toLowerCase();
          final from = '${args['from'] ?? ''}'.trim();
          final to = '${args['to'] ?? ''}'.trim();
          final month = '${args['month'] ?? ''}'.trim();
          final teamQuery = (from.isNotEmpty && to.isNotEmpty)
              ? _buildQuery({'from': from, 'to': to})
              : _buildQuery({'month': month});
          final meQuery = _buildQuery({'month': month});
          if (scope == 'mine' || scope == 'me') {
            path = '/work-profile/me$meQuery';
          } else {
            path = '/work-profile/team$teamQuery';
            fallbackPath = '/work-profile/me$meQuery';
          }
          if (from.isNotEmpty && to.isNotEmpty) {
            rangeHint = {'from': from, 'to': to};
          } else if (month.isNotEmpty) {
            rangeHint = {'month': month};
          }
          break;
        case 'dunes_qianji_app_usage':
          // 对齐 AppUsageService：/analytics/heatmap 要求 UTC 毫秒时间戳，默认近 7 天。
          final fromYmd = '${args['from'] ?? ''}'.trim().isEmpty
              ? _ymd(weekAgo)
              : '${args['from']}'.trim();
          final toYmd = '${args['to'] ?? ''}'.trim().isEmpty
              ? _ymd(today)
              : '${args['to']}'.trim();
          final fromMs = _toEpochMs(fromYmd, endOfDay: false);
          final toMs = _toEpochMs(toYmd, endOfDay: true);
          rangeHint = {'from': fromYmd, 'to': toYmd};
          path =
              '/analytics/heatmap${_buildQuery({'from': fromMs, 'to': toMs})}';
          break;
        case 'dunes_qianji_session_supervise':
          final fromMs = _toEpochMs('${args['from'] ?? ''}', endOfDay: false);
          final toMs = _toEpochMs('${args['to'] ?? ''}', endOfDay: true);
          path =
              '/ai/sessions/supervise/dept-stats${_buildQuery({'from': fromMs, 'to': toMs})}';
          break;
        case 'dunes_qianji_kb_supervise':
          final fromMs = _toEpochMs('${args['from'] ?? ''}', endOfDay: false);
          final toMs = _toEpochMs('${args['to'] ?? ''}', endOfDay: true);
          path =
              '/kb/supervise/dept-stats${_buildQuery({'from': fromMs, 'to': toMs})}';
          break;
        case 'dunes_qianji_proposal_sla':
          final from = '${args['from'] ?? ''}'.trim();
          final to = '${args['to'] ?? ''}'.trim();
          if (from.isNotEmpty || to.isNotEmpty) {
            rangeHint = {'from': from, 'to': to};
          }
          path =
              '/xflow/proposal-sla/dashboard${_buildQuery({'from': from, 'to': to})}';
          break;
        case 'dunes_qianji_cursor_accounts':
          path = '/qianji/cursor/supervise/dept-stats';
          break;
        default:
          return _error('未知工具：$name');
      }

      final cacheKey = '${session!.apiBase.trim()}|${session.userId}|$path';
      final cached = _responseCache[cacheKey];
      if (cached != null &&
          DateTime.now().difference(cached.cachedAt) <= _cacheTtl) {
        return _text(cached.text);
      }

      var response = await dunesHttpGet(
        session,
        path,
        client: _client,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 403 && fallbackPath != null) {
        response = await dunesHttpGet(
          session,
          fallbackPath,
          client: _client,
        ).timeout(const Duration(seconds: 15));
      }

      if (response.statusCode == 403) {
        return _error('当前账号无权查看该模块数据（403）。');
      }
      if (response.statusCode == 401) {
        return _error('登录态已过期，请重新登录。');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return _error('查询失败（HTTP ${response.statusCode}）。');
      }

      final rawBody = response.body.trim();
      if (rawBody.isEmpty) {
        return _text('暂无数据。');
      }
      dynamic decoded;
      try {
        decoded = jsonDecode(rawBody);
      } catch (_) {
        decoded = rawBody;
      }
      final payload = decoded is Map && decoded.containsKey('data')
          ? decoded['data']
          : decoded;
      final compacted = payload is String ? payload : _compactJson(payload);
      final wrapped = rangeHint.isNotEmpty
          ? <String, dynamic>{
              '查询范围': _compactJson(rangeHint),
              '数据': compacted,
            }
          : compacted;
      var text = wrapped is String ? wrapped : jsonEncode(wrapped);
      if (text.length > _maxPayloadChars) {
        text = '${text.substring(0, _maxPayloadChars)}…(内容过长已截断)';
      }
      _responseCache[cacheKey] = (text: text, cachedAt: DateTime.now());
      while (_responseCache.length > _maxCacheEntries) {
        _responseCache.remove(_responseCache.keys.first);
      }
      return _text(text);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[DunesQianjiMcpEngine] $name failed: $e');
      }
      return _error('查询失败：请确认网络或权限状态后重试。');
    }
  }

  static Map<String, dynamic> _text(String value) => {
    'content': [
      {'type': 'text', 'text': value},
    ],
  };

  static Map<String, dynamic> _error(String message) => {
    'isError': true,
    'content': [
      {'type': 'text', 'text': message},
    ],
  };

  static Map<String, dynamic> _rpc(dynamic id, Map<String, dynamic> result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  static Map<String, dynamic> _rpcError(
    dynamic id,
    int code,
    String message,
  ) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  @override
  void close() {
    _closed = true;
    if (_ownsClient) {
      _client.close();
    }
  }

  static const List<Map<String, dynamic>> _tools = <Map<String, dynamic>>[
    {
      'name': 'dunes_qianji_query',
      'description':
          '只读查询沙丘「饕」板块各子模块实时数据（按当前账号权限）。通过 module 指定子模块：'
          'cash_flow(资金流向)、monthly_bill(月结)、fund_secondments(资金借调)、'
          'travel_summary(差旅汇总)、work_profile(工作情况/员工画像，默认 scope=mine)、'
          'app_usage(使用热力)、session_supervise(会话督导)、kb_supervise(知识库督导)、'
          'proposal_sla(提案时效)、cursor_accounts(研发账号消耗)。',
      'inputSchema': {
        'type': 'object',
        'required': ['module'],
        'properties': {
          'module': {
            'type': 'string',
            'enum': [
              'cash_flow',
              'monthly_bill',
              'fund_secondments',
              'travel_summary',
              'work_profile',
              'app_usage',
              'session_supervise',
              'kb_supervise',
              'proposal_sla',
              'cursor_accounts',
            ],
            'description': '要查询的「饕」子模块标识',
          },
          'month': {'type': 'string', 'description': '可选月份 YYYY-MM（monthly_bill/work_profile）'},
          'from': {'type': 'string', 'description': '可选开始日期 YYYY-MM-DD'},
          'to': {'type': 'string', 'description': '可选结束日期 YYYY-MM-DD'},
          'scope': {
            'type': 'string',
            'enum': ['mine', 'team'],
            'description': '仅 work_profile 使用，默认 mine；仅用户明确要求看团队时传 team',
          },
          'keyword': {'type': 'string', 'description': '可选搜索关键词（fund_secondments）'},
          'status': {'type': 'string', 'description': '可选状态筛选（fund_secondments）'},
        },
      },
    },
  ];
}
