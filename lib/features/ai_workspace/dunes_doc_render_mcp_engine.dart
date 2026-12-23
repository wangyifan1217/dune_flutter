import 'dart:convert';

import 'package:Kelivo/embedded/host_inmemory_mcp.dart' show InMemoryMcpEngine;
import 'package:http/http.dart' as http;

import '../../core/http/session_http.dart';
import '../auth/auth_session.dart';
import '../auth/auth_session_coordinator.dart';
import 'kelivo_host_export.dart' show turtleSessionMatches;

/// 通用服务端文件生成与多轮增量修改引擎（通过 `/api/v1/qianji/docrender/mcp` 代理调用）。
///
/// 面向所有内部用户静默内置（不占 MCP 列表、严格遵守 `@MCP` 独占路由，且在
/// `bpstudio` 激活时自动让路），提供 `doc_create_file` 与 `doc_edit_file` 两个工具。
class DunesDocRenderMcpEngine implements InMemoryMcpEngine {
  DunesDocRenderMcpEngine({required this.originalSession, http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const String serverId = 'docrender';
  static const String serverName = '沙丘文档生成引擎';
  static const Duration _timeout = Duration(seconds: 120);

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
    if (_closed ||
        !turtleSessionMatches(originalSession, session) ||
        session == null ||
        session.isExternalUser) {
      if (method == 'tools/list') {
        return id == null ? null : _rpc(id, {'tools': const <dynamic>[]});
      }
      return id == null
          ? null
          : _rpc(id, {
              'content': [
                {'type': 'text', 'text': '当前账号未登录或无权使用服务端文件生成工具。'},
              ],
              'isError': true,
            });
    }

    try {
      final resp = await dunesHttpPost(
        session,
        '/qianji/docrender/mcp',
        body: jsonEncode(request),
        client: _client,
      ).timeout(_timeout);

      final text = utf8.decode(resp.bodyBytes);
      if (resp.statusCode == 403 || resp.statusCode == 404) {
        if (method == 'tools/list') {
          return id == null ? null : _rpc(id, {'tools': const <dynamic>[]});
        }
        return id == null
            ? null
            : _rpc(id, {
                'content': [
                  {'type': 'text', 'text': '服务端文件生成接口暂不可用（HTTP ${resp.statusCode}）。'},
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
                    'text': '服务端文件生成调用失败（HTTP ${resp.statusCode}）：$text',
                  },
                ],
                'isError': true,
              });
      }
      if (id == null) return null;
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        if (decoded['jsonrpc'] == '2.0') return decoded;
        return _rpc(id, decoded);
      }
      return _rpc(id, {
        'content': [
          {'type': 'text', 'text': text},
        ],
      });
    } catch (e) {
      if (method == 'tools/list') {
        return id == null ? null : _rpc(id, {'tools': const <dynamic>[]});
      }
      return id == null
          ? null
          : _rpc(id, {
              'content': [
                {'type': 'text', 'text': '连接服务端文件生成引擎失败：$e'},
              ],
              'isError': true,
            });
    }
  }

  Map<String, dynamic> _rpc(dynamic id, Map<String, dynamic> result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  Map<String, dynamic> _rpcError(dynamic id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_ownsClient) {
      _client.close();
    }
  }
}
