import 'dart:convert';

import 'package:Kelivo/embedded/host_inmemory_mcp.dart' show InMemoryMcpEngine;
import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import 'kelivo_host_export.dart' show turtleSessionMatches;

/// Read-only Lighthouse access; authorization and filtering are server-side.
class DunesLighthouseMcpEngine implements InMemoryMcpEngine {
  DunesLighthouseMcpEngine({required this.originalSession, http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;
  static const serverId = 'dunes_lighthouse';
  static const serverName = '沙丘灯塔';
  final AuthSession originalSession;
  final http.Client _client;
  final bool _ownsClient;
  bool _closed = false;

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
    if (raw is! Map || raw.keys.any((key) => key is! String))
      return _rpcError(null, -32600, 'Invalid Request');
    final id = raw['id'];
    try {
      final params = raw['params'] is Map
          ? Map<String, dynamic>.from(raw['params'] as Map)
          : <String, dynamic>{};
      switch (raw['method']) {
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
            await _call(params['name'], args).timeout(
              const Duration(seconds: 25),
              onTimeout: () => _error('请求灯塔服务超时，请稍后重试。'),
            ),
          );
        default:
          return id == null ? null : _rpcError(id, -32601, 'Method not found');
      }
    } catch (_) {
      return _rpcError(id, -32603, 'Invalid request');
    }
  }

  Future<Map<String, dynamic>> _call(
    dynamic name,
    Map<String, dynamic> args,
  ) async {
    if (name != 'dunes_lighthouse_sales') return _error('未知灯塔工具。');
    final session = AuthSessionCoordinator.instance.session;
    if (_closed || !turtleSessionMatches(originalSession, session))
      return _error('沙丘登录状态已失效，请重新登录。');
    final tab = args['tab'];
    final period = args['period'];
    final date = args['date'];
    final offset = args['offset'] ?? 0;
    final snapshot = args['snapshot'];
    if (offset is! int || offset < 0 || offset > 2147483500)
      return _error('offset 必须是 0 到 2147483500 的整数。');
    if (offset > 0 &&
        (snapshot is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(snapshot)))
      return _error('翻页必须提供第一页返回的 snapshot。');
    if (!const ['product', 'supply', 'channel'].contains(tab) ||
        !const ['day', 'week', 'month', 'quarter', 'year'].contains(period) ||
        date is! String ||
        !_validDate(date))
      return _error('请提供有效的板块、周期和 YYYY-MM-DD 日期。');
    try {
      final query = Uri(
        queryParameters: {
          'tab': tab as String,
          'period': period as String,
          'date': date,
          'offset': '$offset',
          if (offset > 0) 'snapshot': snapshot as String,
        },
      ).query;
      final response = await dunesHttpGet(
        session!,
        '/lighthouse/turtle/sales?$query',
        client: _client,
      );
      if (_closed ||
          !turtleSessionMatches(
            originalSession,
            AuthSessionCoordinator.instance.session,
          ))
        return _error('沙丘登录状态已变化，请重新登录。');
      if (response.statusCode == 403) {
        try {
          final body = jsonDecode(utf8.decode(response.bodyBytes));
          final reason = body is Map ? body['message'] : null;
          if (const [
            '暂无该灯塔板块权限',
            '灯塔板块授权信息不完整',
            '暂无销售额指标权限',
            '数据范围无法安全确认',
          ].contains(reason))
            return _error(reason as String);
        } catch (_) {
          /* Untrusted or outdated service response. */
        }
        return _error('没有销售额权限，或当前权限范围暂不能安全确认。');
      }
      if (response.statusCode == 409) return _error('数据或权限已变化，请从第一页重新查询。');

      if (response.statusCode < 200 || response.statusCode >= 300)
        return _error('灯塔查询失败（HTTP ${response.statusCode}），请确认服务已更新。');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map ||
          decoded['success'] != true ||
          decoded['data'] is! Map)
        return _error('灯塔响应格式无效。');
      final data = decoded['data'] as Map;
      if (data['tab'] != tab ||
          data['period'] != period ||
          data['referenceDate'] != date ||
          data['metric'] != 'sales' ||
          data['rows'] is! List)
        return _error('灯塔响应与请求不一致。');
      final responseSnapshot = data['snapshot'];
      if ((data['truncated'] == true || offset > 0) &&
          (responseSnapshot is! String ||
              !RegExp(r'^[0-9a-f]{64}$').hasMatch(responseSnapshot) ||
              (offset > 0 && responseSnapshot != snapshot))) {
        return _error('灯塔分页版本无效，请从第一页重新查询。');
      }
      final rows = data['rows'] as List;
      final total = data['total'];
      final returnedOffset = data['offset'];
      final truncated = data['truncated'];
      final stale = data['stale'];
      final start = data['startDate'];
      final end = data['endDate'];
      if (total is! int ||
          total < 0 ||
          returnedOffset is! int ||
          returnedOffset != (offset < total ? offset : total) ||
          truncated is! bool ||
          stale is! bool ||
          start is! String ||
          !_validDate(start) ||
          end is! String ||
          !_validDate(end) ||
          start.compareTo(end) > 0 ||
          data['periodWindow'] is! String ||
          data['unit'] != '元' ||
          data['definition'] != '下单张数 × 面值' ||
          rows.length !=
              ((total - returnedOffset) < 100 ? total - returnedOffset : 100) ||
          truncated != (returnedOffset + rows.length < total) ||
          (truncated
              ? data['nextOffset'] != returnedOffset + rows.length
              : data['nextOffset'] != null)) {
        return _error('灯塔分页或统计口径数据格式无效。');
      }
      if (rows.length > 100 ||
          rows.any(
            (row) =>
                row is! Map ||
                row['name'] is! String ||
                row['group'] is! String ||
                row['sales'] is! num,
          )) {
        return _error('灯塔销售额数据格式无效。');
      }
      final safe = <String, dynamic>{
        for (final key in [
          'tab',
          'period',
          'referenceDate',
          'periodWindow',
          'startDate',
          'endDate',
          'offset',
          'total',
          'nextOffset',
          'snapshot',
          'metric',
          'unit',
          'definition',
          'truncated',
          'stale',
        ])
          key: data[key],
        'rows': [
          for (final row in rows)
            {'name': row['name'], 'group': row['group'], 'sales': row['sales']},
        ],
      };
      return {
        'content': [
          {'type': 'text', 'text': jsonEncode(safe)},
        ],
        'isError': false,
      };
    } catch (_) {
      return _error('灯塔服务暂时不可用，请稍后重试。');
    }
  }

  static bool _validDate(String date) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) return false;
    final parsed = DateTime.tryParse(date);
    return parsed != null && parsed.toIso8601String().startsWith(date);
  }

  static Map<String, dynamic> _error(String text) => {
    'content': [
      {'type': 'text', 'text': text},
    ],
    'isError': true,
  };
  static Map<String, dynamic> _rpc(dynamic id, Map<String, dynamic> result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };
  static Map<String, dynamic> _rpcError(dynamic id, int code, String message) =>
      {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };
  static const _tools = <Map<String, dynamic>>[
    {
      'name': 'dunes_lighthouse_sales',
      'description': '查询当前用户有权查看的灯塔产品、供给或渠道销售额，按销售额排序。日期是统计锚点，年周期为整年口径；有 nextOffset 时可继续查询，后续页必须传入首次响应的 snapshot；若数据或权限变化需重新从第一页查询。结果受权限范围约束，不能视为全公司数据。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'tab': {
            'type': 'string',
            'enum': ['product', 'supply', 'channel'],
          },
          'period': {
            'type': 'string',
            'enum': ['day', 'week', 'month', 'quarter', 'year'],
          },
          'date': {'type': 'string', 'description': '统计锚点 YYYY-MM-DD'},
          'snapshot': {
            'type': 'string',
            'description': '第一页返回的 snapshot，offset 大于 0 时必填',
          },
          'offset': {
            'type': 'integer',
            'minimum': 0,
            'maximum': 2147483500,
            'description': '分页偏移，默认 0；使用上次返回的 nextOffset',
          },
        },
        'required': ['tab', 'period', 'date'],
      },
    },
  ];
  @override
  void close() {
    _closed = true;
    if (_ownsClient) _client.close();
  }
}
