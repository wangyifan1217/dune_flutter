import 'dart:convert';

import 'package:dunes_app/features/ai_workspace/dunes_kb_mcp_engine.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/auth/auth_session_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AuthSession _session({int userId = 7, String token = 'token'}) => AuthSession(
  phone: '',
  userId: userId,
  token: token,
  apiBase: 'https://example.test/api/v1',
  roles: const [],
);

Future<Map> _call(
  DunesKbMcpEngine engine,
  String name,
  Map<String, dynamic> arguments,
) async {
  final response = await engine.handleMessage({
    'jsonrpc': '2.0',
    'id': 1,
    'method': 'tools/call',
    'params': {'name': name, 'arguments': arguments},
  }) as Map;
  return response['result'] as Map;
}

Map _data(Map result) =>
    jsonDecode((result['content'] as List).first['text'] as String) as Map;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => AuthSessionCoordinator.instance.clear());

  test('个人知识库默认只查本人，显式扩大范围才查询他人', () async {
    final session = _session();
    AuthSessionCoordinator.instance.bind(session);
    final scopes = <String?>[];
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer token');
      if (request.url.path.endsWith('/access-scope')) {
        if (request.url.queryParameters['documentId'] == '88')
          return http.Response('{"data":{"owned":false}}', 200);
        return http.Response(
          '{"data":{"superviseAll":true,"canViewOthers":true}}',
          200,
        );
      }
      if (request.url.path.endsWith('/retrieve')) {
        scopes.add(jsonDecode(request.body)['scope']);
        return http.Response('{"data":[]}', 200);
      }
      final scope = request.url.queryParameters['scope'];
      scopes.add(scope);
      return http.Response(
        jsonEncode({
          'data': {
            'content': [
              {'id': 1, 'title': 'Mine', 'ownerUserId': 7},
              if (scope == 'accessible')
                {'id': 88, 'title': 'Other', 'ownerUserId': 12},
            ],
          },
        }),
        200,
      );
    });
    final engine = DunesKbMcpEngine(originalSession: session, client: client);
    expect(
      _data(await _call(engine, 'dunes_kb_access', {}))['canViewOthers'],
      true,
    );
    final docs = _data(
      await _call(engine, 'dunes_kb_search_documents', {}),
    )['documents'];
    expect(docs.single['owner_id'], 7);
    expect(
      _data(
        await _call(engine, 'dunes_kb_search_documents', {
          'scope': 'accessible',
        }),
      )['documents'].length,
      2,
    );
    expect(
      (await _call(engine, 'dunes_kb_read_document', {
        'doc_id': '88',
      }))['isError'],
      true,
    );
    await _call(engine, 'dunes_kb_retrieve', {
      'query': 'demo',
      'doc_ids': ['88'],
    });
    expect(scopes, ['mine', 'accessible', 'mine']);
    engine.close();
    client.close();
  });
}
