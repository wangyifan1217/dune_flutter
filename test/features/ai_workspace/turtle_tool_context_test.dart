import 'dart:convert';

import 'package:dunes_app/features/ai_workspace/turtle_assistant_registry.dart';
import 'package:dunes_app/features/ai_workspace/turtle_inline_chat_service.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const userWithAllMcps = AuthSession(
    userId: 9,
    phone: '',
    roles: [],
    token: 'test-token',
    apiBase: 'https://test.invalid',
    lighthouseAccess: true,
    mcpPermissions: {'shushang': true, 'shushang-verify': true, 'bpstudio': true},
  );

  test('通用助手跳过无关远端 MCP tools/list 并按当前问题裁剪工具上下文', () async {
    TurtleInlineChatService.clearToolCache();
    final paths = <String>[];
    List<dynamic> sentTools = const [];

    await http.runWithClient(
      () async {
        final service = TurtleInlineChatService(session: userWithAllMcps);
        try {
          final answer = await service.send(
            userText: '帮我查一下知识库里的报销制度文档',
            assistant: TurtleAssistantRegistry.byId(
              TurtleAssistantRegistry.generalId,
            ),
            onDelta: (_, _) {},
          );
          expect(answer, 'ok');
        } finally {
          service.dispose();
        }
      },
      () => MockClient((r) async {
        paths.add(r.url.path);
        if (r.url.path.endsWith('/chat/completions')) {
          final payload =
              jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          sentTools = (payload['tools'] as List?) ?? const [];
          return http.Response(
            '{"choices":[{"message":{"content":"ok"}}]}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"jsonrpc":"2.0","id":1,"result":{"tools":[]}}', 200);
      }),
    );

    expect(paths.any((p) => p.contains('/shushang/mcp')), isFalse);
    expect(paths.any((p) => p.contains('/shushang-verify/mcp')), isFalse);
    expect(paths.any((p) => p.contains('/bpstudio/mcp')), isFalse);

    final names = sentTools
        .map((t) => ((t as Map)['function'] as Map)['name'] as String)
        .toSet();
    expect(names, isNotEmpty);
    expect(names.length, lessThan(18));
    expect(
      names,
      containsAll(['dunes_kb_access', 'dunes_kb_retrieve', 'dunes_kb_read_document']),
    );
    expect(names, isNot(contains('dunes_lighthouse_sales')));
    expect(names, isNot(contains('dunes_im_messages_list')));
  });
}
