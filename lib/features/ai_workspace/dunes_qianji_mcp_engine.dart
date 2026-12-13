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

  static const int _maxPayloadChars = 3600;
  static const Duration _cacheTtl = Duration(seconds: 30);
  static const int _maxCacheEntries = 20;
  static final Map<String, ({String text, DateTime cachedAt})> _responseCache =
      <String, ({String text, DateTime cachedAt})>{};

  static dynamic _compactJson(dynamic value) {
    if (value is Map) {
      final out = <String, dynamic>{};
      value.forEach((k, v) {
        if (v == null) return;
        if (v is String && v.trim().isEmpty) return;
        final compacted = _compactJson(v);
        if (compacted == null) return;
        if (compacted is List && compacted.isEmpty) return;
        if (compacted is Map && compacted.isEmpty) return;
        out['$k'] = compacted;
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
          return _rpc(id, await _call('${params['name'] ?? ''}', args));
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
      String path;
      switch (effective) {
        case 'dunes_qianji_cash_flow':
          final from = '${args['from'] ?? ''}'.trim();
          final to = '${args['to'] ?? ''}'.trim();
          path =
              '/qianji/cash-flow/board${_buildQuery({'from': from, 'to': to})}';
          break;
        case 'dunes_qianji_monthly_bill':
          final month = '${args['month'] ?? ''}'.trim();
          path =
              '/qianji/monthly-bills/board${_buildQuery({'month': month.isEmpty ? _currentMonth() : month})}';
          break;
        case 'dunes_qianji_fund_secondments':
          final q = '${args['keyword'] ?? ''}'.trim();
          final status = '${args['status'] ?? ''}'.trim();
          path =
              '/xflow/fund-secondments${_buildQuery({'page': '1', 'size': '20', 'q': q, 'status': status})}';
          break;
        case 'dunes_qianji_travel_summary':
          final from = '${args['from'] ?? ''}'.trim();
          final to = '${args['to'] ?? ''}'.trim();
          path =
              '/travel-orders/summary${_buildQuery({'from': from, 'to': to})}';
          break;
        case 'dunes_qianji_work_profile':
          final scope = '${args['scope'] ?? 'mine'}'.trim().toLowerCase();
          final month = '${args['month'] ?? ''}'.trim();
          final q = _buildQuery({'month': month});
          path = scope == 'team'
              ? '/work-profile/team$q'
              : '/work-profile/me$q';
          break;
        case 'dunes_qianji_app_usage':
          final from = '${args['from'] ?? ''}'.trim();
          final to = '${args['to'] ?? ''}'.trim();
          path =
              '/analytics/heatmap${_buildQuery({'from': from, 'to': to})}';
          break;
        case 'dunes_qianji_session_supervise':
          path = '/ai/sessions/supervise/dept-stats';
          break;
        case 'dunes_qianji_kb_supervise':
          path = '/kb/supervise/dept-stats';
          break;
        case 'dunes_qianji_proposal_sla':
          final from = '${args['from'] ?? ''}'.trim();
          final to = '${args['to'] ?? ''}'.trim();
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

      final response = await dunesHttpGet(
        session,
        path,
        client: _client,
      ).timeout(const Duration(seconds: 15));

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
      var text = compacted is String ? compacted : jsonEncode(compacted);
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
