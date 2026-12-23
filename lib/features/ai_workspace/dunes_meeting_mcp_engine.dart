import 'dart:convert';

import 'turtle_data_scope.dart';

import 'package:Kelivo/embedded/host_inmemory_mcp.dart' show InMemoryMcpEngine;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import 'kelivo_host_export.dart' show turtleSessionMatches;

/// Meeting tools use the meeting service's supervision scope, not KB access.
class DunesMeetingMcpEngine implements InMemoryMcpEngine {
  DunesMeetingMcpEngine({required this.originalSession, http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const serverId = 'dunes_meeting';
  static const serverName = '沙丘会议纪要';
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
              onTimeout: () => _error('请求沙丘会议服务超时，请稍后重试。'),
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
    String name,
    Map<String, dynamic> args,
  ) async {
    final session = AuthSessionCoordinator.instance.session;
    if (_closed || !turtleSessionMatches(originalSession, session)) {
      return _error('沙丘登录状态已失效，请重新登录后再访问会议纪要。');
    }
    try {
      final scope = turtleDataScope(args);
      final http.Response response;
      String filterFrom = '', filterTo = '';
      switch (name) {
        case 'dunes_meetings_access':
          response = await dunesHttpGet(
            session!,
            '/ai/meeting-minutes/access-scope',
            client: _client,
          );
        case 'dunes_meetings_list':
          filterFrom = (args['from_date'] ?? '').toString().trim();
          filterTo = (args['to_date'] ?? '').toString().trim();
          if ((filterFrom.isNotEmpty && !_validDate(filterFrom)) ||
              (filterTo.isNotEmpty && !_validDate(filterTo)) ||
              (filterFrom.isNotEmpty &&
                  filterTo.isNotEmpty &&
                  filterFrom.compareTo(filterTo) > 0)) {
            return _error('日期范围无效，请使用 YYYY-MM-DD，且开始日期不晚于结束日期。');
          }
          final q = <String, String>{
            'scope': 'supervise',
            if (scope == 'mine') 'mineOnly': 'true',
            'q': (args['keyword'] ?? '').toString().trim(),
            'page': '${_number(args['page'], 0, 0, 10000)}',
            'size': '${_number(args['size'], 20, 1, 50)}',
            if (filterFrom.isNotEmpty) 'from': filterFrom,
            if (filterTo.isNotEmpty) 'to': filterTo,
          };
          response = await dunesHttpGet(
            session!,
            '/ai/meeting-minutes?${Uri(queryParameters: q).query}',
            client: _client,
          );
        case 'dunes_meetings_search':
          final raw = args['terms'];
          if (raw is! List ||
              raw.isEmpty ||
              raw.length > 8 ||
              raw.any(
                (e) => e is! String || e.trim().isEmpty || e.runes.length > 80,
              )) {
            return _error('terms 需要包含 1 至 8 个非空关键词，每个不超过 80 字。');
          }
          final mergedTerms = <String>{
            for (final e in raw) (e as String).trim(),
          };
          if (args['aliases'] is List) {
            for (final a in (args['aliases'] as List)) {
              if (a is String) {
                final t = a.trim();
                if (t.isNotEmpty && t.runes.length <= 80 && mergedTerms.length < 12) {
                  mergedTerms.add(t);
                }
              }
            }
          }
          response = await _evidence(session!, {
            'mineOnly': scope == 'mine',
            'terms': mergedTerms.toList(),
            'offset': _number(args['offset'], 0, 0, 100000),
            'limit': _number(args['limit'], 8, 1, 20),
          });
        case 'dunes_meetings_read':
          final id = int.tryParse('${args['meeting_id'] ?? ''}') ?? 0;
          if (id <= 0) return _error('meeting_id 必须为正整数。');
          final segment = int.tryParse('${args['segment_id'] ?? ''}') ?? 0;
          if (segment < 0) return _error('segment_id 不能为负数。');
          response = await _evidence(session!, {
            'mineOnly': scope == 'mine',
            'meetingId': id,
            if (segment > 0 && args['include_transcript'] == true)
              'segmentId': segment,
          });
        default:
          return _error('未知会议工具。');
      }
      // A logout or account switch while the request was in flight must not
      // return the previous account's data to the new session.
      if (_closed ||
          !turtleSessionMatches(
            originalSession,
            AuthSessionCoordinator.instance.session,
          )) {
        return _error('沙丘登录状态已变化，请重新登录后再试。');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          (decoded is Map && decoded['success'] == false)) {
        return _error('会议纪要查询失败（HTTP ${response.statusCode}）。');
      }
      final data = decoded is Map && decoded.containsKey('data')
          ? decoded['data']
          : decoded;
      if (name == 'dunes_meetings_access') {
        if (data is! Map || data['canViewOthers'] is! bool) {
          return _error('暂时无法核实会议权限。');
        }
        return _json(
          _select(data, const ['superviseAll', 'canViewOthers', 'selfUserId']),
        );
      }
      if (name == 'dunes_meetings_list') {
        if (data is! Map || data['content'] is! List) {
          return _error('会议列表响应格式无效。');
        }
        if ((filterFrom.isNotEmpty && data['filterFrom'] != filterFrom) ||
            (filterTo.isNotEmpty && data['filterTo'] != filterTo)) {
          return _error('会议服务尚不支持日期筛选，请更新服务后重试。');
        }
        return _json({
          'scope': scope,
          'meetings': [
            for (final item in data['content'] as List)
              if (item is Map)
                _select(item, [
                  'meetingId',
                  'id',
                  'title',
                  'meetingDate',
                  'status',
                  if (scope == 'mine') 'summary',
                  'organizerUserId',
                  'organizerDisplayName',
                  'organizerUsername',
                  'kbDocumentId',
                ]),
          ],
          'page': data['page'],
          'size': data['size'],
          'total': data['total'],
        });
      }
      if (name == 'dunes_meetings_search') {
        if (data is! List) return _error('会议证据响应格式无效。');
        final offset = _number(args['offset'], 0, 0, 100000);
        final limit = _number(args['limit'], 8, 1, 20);
        final page = _trimSearchResults(data);
        final count = page['returnedCount'] as int;
        final distinctMeetings = <String>{};
        for (final item in (page['items'] as List? ?? const <dynamic>[])) {
          if (item is Map && item['meetingId'] != null) {
            distinctMeetings.add('${item['meetingId']}');
          }
        }
        final more = count < data.length || data.length >= limit;
        return _json({
          'scope': scope,
          ...page,
          'distinctMeetingCount': distinctMeetings.length,
          'offset': offset,
          'pageCount': data.length,
          'mayHaveMore': more,
          if (more && count > 0 && offset + count <= 100000)
            'nextOffset': offset + count,
          'coverageNote':
              '本页返回 $count 条片段，去重后涉及 ${distinctMeetings.length} 场会议（片段数不等于会议总数）。',
          if (more)
            'hint':
                '当前仅为一页。需要完整覆盖时用相同关键词与 nextOffset 继续检索，按会议编号去重。若无法继续请说明覆盖范围，严禁将局部结果说成全部。',
        });
      }
      if (data is! Map || data['allowed'] == false) {
        return _error('会议不存在或当前用户无权访问。');
      }
      final result = _select(data, const [
        'meetingId',
        'id',
        'title',
        'meetingDate',
        'status',
        'organizerUserId',
        'organizerDisplayName',
        'summary',
        'minutes',
        'actionItems',
        'kbUpload',
      ]);
      _capStringField(result, 'summary', 10000);
      _capStringField(result, 'minutes', 12000);
      if (args['include_transcript'] == true && data['transcript'] is List) {
        final full = data['transcript'] as List;
        final capped = _trimTranscriptSegments(full);
        result['transcript'] = capped.items;
        result['transcriptTotalSegments'] = full.length;
        if (capped.truncated) {
          result['transcriptTruncated'] = true;
          result['transcriptHint'] =
              '逐字稿较长，本次仅返回前 ${capped.items.length}/${full.length} 段以控制上下文体积；如需查看特定段落请传入 segment_id 精准定位。';
        }
      }
      return _json({'scope': scope, ...result});
    } catch (error) {
      debugPrint('Meeting MCP request failed: $error');
      return _error('会议纪要查询失败，请检查网络或稍后重试。');
    }
  }

  Future<http.Response> _evidence(
    AuthSession session,
    Map<String, dynamic> body,
  ) => dunesHttpPost(
    session,
    '/ai/meeting-minutes/evidence',
    body: jsonEncode(body),
    client: _client,
  );

  static Map<String, dynamic> _select(Map source, List<String> keys) => {
    for (final key in keys)
      if (source.containsKey(key)) key: source[key],
  };

  static void _capStringField(
    Map<String, dynamic> target,
    String key,
    int maxChars,
  ) {
    final v = target[key];
    if (v is String && v.length > maxChars) {
      target[key] =
          '${v.substring(0, maxChars)}\n…（内容较长，已截断 ${v.length - maxChars} 字以控制上下文大小）';
    }
  }

  static Map<String, dynamic> _trimSearchResults(List rawResults) {
    const maxTotalChars = 16000;
    final kept = <dynamic>[];
    var used = 0;
    var truncated = false;
    for (final item in rawResults) {
      final encoded = jsonEncode(item);
      if (used + encoded.length > maxTotalChars && kept.isNotEmpty) {
        truncated = true;
        break;
      }
      kept.add(item);
      used += encoded.length;
    }
    return {
      'results': kept,
      'returnedCount': kept.length,
      'totalCount': rawResults.length,
      if (truncated) 'hint': '搜索结果较多已按上下文预算截断，可缩小关键词或翻页（offset）继续查看。',
    };
  }

  static ({List<dynamic> items, bool truncated}) _trimTranscriptSegments(
    List full,
  ) {
    const maxSegments = 80;
    const maxTotalChars = 14000;
    final kept = <dynamic>[];
    var used = 0;
    for (final seg in full) {
      if (kept.length >= maxSegments) {
        return (items: kept, truncated: true);
      }
      final encoded = jsonEncode(seg);
      if (used + encoded.length > maxTotalChars && kept.isNotEmpty) {
        return (items: kept, truncated: true);
      }
      kept.add(seg);
      used += encoded.length;
    }
    return (items: kept, truncated: false);
  }

  static int _number(dynamic value, int fallback, int min, int max) {
    final n = value is int ? value : int.tryParse('$value');
    return n == null ? fallback : n.clamp(min, max);
  }

  static bool _validDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final parsed = DateTime.tryParse(value);
    return parsed != null && parsed.toIso8601String().startsWith(value);
  }

  static Map<String, dynamic> _json(Object data) => {
    'content': [
      {'type': 'text', 'text': jsonEncode(data)},
    ],
    'isError': false,
  };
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
      'name': 'dunes_meetings_access',
      'description': '查询当前账号的会议纪要查看权限。$turtleAccessDescription',
      'inputSchema': {'type': 'object', 'properties': <String, dynamic>{}},
    },
    {
      'name': 'dunes_meetings_list',
      'description': '按标题、组织者和会议日期列出当前沙丘用户有权查看的会议纪要。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'scope': turtleScopeSchema,
          'keyword': {'type': 'string'},
          'from_date': {'type': 'string', 'description': '开始日期（包含，YYYY-MM-DD）'},
          'to_date': {'type': 'string', 'description': '结束日期（包含，YYYY-MM-DD）'},
          'page': {'type': 'integer'},
          'size': {'type': 'integer'},
        },
      },
    },
    {
      'name': 'dunes_meetings_search',
      'description':
          '在有权限的会议标题、纪要和转写中搜索关键词，返回会议 ID、去重场次、片段及时间点。建议在 terms/aliases 中同时传入主词与公司简称/项目别名以提升召回率。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'scope': turtleScopeSchema,
          'terms': {
            'type': 'array',
            'items': {'type': 'string'},
            'description': '主检索关键词列表',
          },
          'aliases': {
            'type': 'array',
            'items': {'type': 'string'},
            'description': '可选：公司简称、项目别名或同义词列表，自动与 terms 合并去重检索',
          },
          'offset': {'type': 'integer'},
          'limit': {'type': 'integer'},
        },
        'required': ['terms'],
      },
    },
    {
      'name': 'dunes_meetings_read',
      'description':
          '读取有权访问的会议纪要和待办；仅在需要原文证据时设置 include_transcript，并可使用搜索结果的 segment_id。',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'scope': turtleScopeSchema,
          'meeting_id': {'type': 'integer'},
          'include_transcript': {'type': 'boolean'},
          'segment_id': {'type': 'integer'},
        },
        'required': ['meeting_id'],
      },
    },
  ];

  @override
  void close() {
    _closed = true;
    if (_ownsClient) _client.close();
  }
}
