import 'dart:convert';

import 'package:Kelivo/embedded/host_inmemory_mcp.dart' show InMemoryMcpEngine;
import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import 'kelivo_host_export.dart' show turtleSessionMatches;

/// 数商核销数据查询 MCP（通过沙丘后端 `dunes-mcp-go` 的
/// `/api/v1/qianji/shushang-verify/mcp` 代理调用，上游服务地址与访问凭证仅保存在
/// 沙丘服务端环境变量中，不下发到客户端；前后端均强校验 `mcpPermissions.shushang-verify`）。
class DunesShushangVerifyMcpEngine implements InMemoryMcpEngine {
  DunesShushangVerifyMcpEngine({
    required this.originalSession,
    http.Client? client,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  static const String serverId = 'shushang-verify';
  static const String serverName = '数商核销数据查询';
  static const Duration _timeout = Duration(seconds: 600);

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
    if (raw is! Map || raw.keys.any((k) => k is! String)) {
      return _rpcError(null, -32600, 'Invalid Request');
    }
    final request = Map<String, dynamic>.from(raw);
    final id = request['id'];
    final method = '${request['method'] ?? ''}';

    if (method == 'notifications/initialized') return null;
    if (method == 'ping') return _rpc(id, {});
    if (method == 'initialize') {
      return _rpc(id, {
        'serverInfo': {'name': serverName, 'version': '1.0.0'},
        'protocolVersion': '2024-11-05',
        'capabilities': {
          'tools': {'listChanged': false},
        },
      });
    }

    final session = AuthSessionCoordinator.instance.session;
    if (_closed || !turtleSessionMatches(originalSession, session)) {
      return id == null
          ? null
          : _rpc(id, {
              'content': [
                {'type': 'text', 'text': '沙丘登录状态已失效，请重新登录后再使用数商核销数据查询工具。'},
              ],
              'isError': true,
            });
    }
    if (!session!.effectiveShushangVerifyMcpAccess) {
      if (method == 'tools/list') {
        return id == null ? null : _rpc(id, {'tools': const <dynamic>[]});
      }
      return id == null
          ? null
          : _rpc(id, {
              'content': [
                {
                  'type': 'text',
                  'text': '当前账号未开通「数商核销数据查询」MCP 权限，请联系管理员在权限控制台开通。',
                },
              ],
              'isError': true,
            });
    }

    try {
      final resp = await dunesHttpPost(
        session,
        '/qianji/shushang-verify/mcp',
        body: jsonEncode(request),
        client: _client,
      ).timeout(_timeout);

      final text = utf8.decode(resp.bodyBytes);
      if (resp.statusCode == 403) {
        if (method == 'tools/list') {
          return id == null ? null : _rpc(id, {'tools': const <dynamic>[]});
        }
        return id == null
            ? null
            : _rpc(id, {
                'content': [
                  {
                    'type': 'text',
                    'text': '无权使用「数商核销数据查询」MCP，请联系管理员在权限控制台开通。',
                  },
                ],
                'isError': true,
              });
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return id == null
            ? null
            : _rpc(id, {
                'content': [
                  {
                    'type': 'text',
                    'text': '数商核销数据查询服务请求失败（HTTP ${resp.statusCode}）',
                  },
                ],
                'isError': true,
              });
      }
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return id == null ? null : _rpcError(id, -32603, 'Invalid MCP response');
    } catch (e) {
      return id == null
          ? null
          : _rpc(id, {
              'content': [
                {'type': 'text', 'text': '数商核销数据查询失败或超时：$e'},
              ],
              'isError': true,
            });
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    if (_ownsClient) {
      _client.close();
    }
  }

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
}
