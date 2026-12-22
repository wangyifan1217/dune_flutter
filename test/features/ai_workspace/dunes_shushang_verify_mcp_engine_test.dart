import 'dart:convert';

import 'package:dunes_app/features/ai_workspace/dunes_shushang_verify_mcp_engine.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/auth/auth_session_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AuthSession _session({
  int userId = 11,
  String token = 'token',
  String userType = 'INTERNAL',
  Map<String, bool> mcpPermissions = const {},
}) => AuthSession(
  phone: '',
  userId: userId,
  token: token,
  apiBase: 'https://example.test/api/v1',
  roles: const [],
  userType: userType,
  mcpPermissions: mcpPermissions,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => AuthSessionCoordinator.instance.clear());

  test('initialize 与 ping 返回预期元数据', () async {
    final session = _session();
    AuthSessionCoordinator.instance.bind(session);
    final engine = DunesShushangVerifyMcpEngine(originalSession: session);
    addTearDown(engine.close);

    final init = await engine.handleMessage({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
    }) as Map<String, dynamic>;
    expect(init['result']['serverInfo']['name'], '数商核销数据查询');

    final ping = await engine.handleMessage({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'ping',
    }) as Map<String, dynamic>;
    expect(ping['result'], isA<Map>());

    final notified = await engine.handleMessage({
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    });
    expect(notified, isNull);
  });

  test('未开通 shushang-verify 权限时严格拦截且不请求后端', () async {
    final session = _session(mcpPermissions: {'shushang': true});
    AuthSessionCoordinator.instance.bind(session);
    var called = false;
    final client = MockClient((_) async {
      called = true;
      return http.Response('{}', 200);
    });
    final engine = DunesShushangVerifyMcpEngine(
      originalSession: session,
      client: client,
    );
    addTearDown(engine.close);

    expect(session.effectiveShushangVerifyMcpAccess, isFalse);

    final listResp = await engine.handleMessage({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/list',
    }) as Map<String, dynamic>;
    expect(listResp['result']['tools'], isEmpty);

    final callResp = await engine.handleMessage({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/call',
      'params': {'name': 'query_verify', 'arguments': {}},
    }) as Map<String, dynamic>;
    expect(callResp['result']['isError'], isTrue);
    expect(called, isFalse);
  });

  test('已授权时转发到 /api/v1/qianji/shushang-verify/mcp 并透传结果或配置错误', () async {
    final session = _session(mcpPermissions: {'shushang-verify': true});
    AuthSessionCoordinator.instance.bind(session);
    final seenPaths = <String>[];
    final client = MockClient((request) async {
      seenPaths.add(request.url.path);
      expect(request.headers['Authorization'], 'Bearer token');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['method'] == 'tools/list') {
        return http.Response(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': body['id'],
            'error': {
              'code': -32000,
              'message':
                  'MCP server "shushang-verify" is not configured (missing upstream URL)',
            },
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {
            'content': [
              {'type': 'text', 'text': 'verify-ok'},
            ],
          },
        }),
        200,
      );
    });
    final engine = DunesShushangVerifyMcpEngine(
      originalSession: session,
      client: client,
    );
    addTearDown(engine.close);

    final listResp = await engine.handleMessage({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/list',
    }) as Map<String, dynamic>;
    expect(listResp['error']['message'], contains('not configured'));

    final callResp = await engine.handleMessage({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/call',
      'params': {'name': 'query_verify', 'arguments': {'day': '2026-12-22'}},
    }) as Map<String, dynamic>;
    expect(callResp['result']['content'][0]['text'], 'verify-ok');
    expect(seenPaths, [
      '/api/v1/qianji/shushang-verify/mcp',
      '/api/v1/qianji/shushang-verify/mcp',
    ]);
  });

  test('后端返回 403 时 fail-closed', () async {
    final session = _session(mcpPermissions: {'shushang-verify': true});
    AuthSessionCoordinator.instance.bind(session);
    final client = MockClient((_) async => http.Response('forbidden', 403));
    final engine = DunesShushangVerifyMcpEngine(
      originalSession: session,
      client: client,
    );
    addTearDown(engine.close);

    final listResp = await engine.handleMessage({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'tools/list',
    }) as Map<String, dynamic>;
    expect(listResp['result']['tools'], isEmpty);

    final callResp = await engine.handleMessage({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/call',
      'params': {'name': 'query_verify', 'arguments': {}},
    }) as Map<String, dynamic>;
    expect(callResp['result']['isError'], isTrue);
  });

  test('外部账号即使持有 mcpPermissions 也不可访问', () {
    final external = _session(
      userType: 'EXTERNAL',
      mcpPermissions: {'shushang-verify': true},
    );
    expect(external.effectiveShushangVerifyMcpAccess, isFalse);
  });
}
