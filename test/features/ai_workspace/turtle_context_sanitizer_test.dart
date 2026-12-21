import 'package:dunes_app/features/ai_workspace/turtle_context_sanitizer.dart';
import 'package:dunes_app/features/ai_workspace/turtle_session_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sanitizer preserves numeric token counts while redacting secrets', () {
    const raw =
        '算力消耗 token: 182000，本月 token：93.2万，密码: MySecret99，sk-1234567890abcdef1234，token: eyJhbGciOiJIUzI1NiJ9abc';
    final res = TurtleContextSanitizer.sanitize(raw);
    expect(res.text, contains('182000'));
    expect(res.text, contains('93.2万'));
    expect(res.text, isNot(contains('MySecret99')));
    expect(res.text, isNot(contains('sk-1234567890')));
    expect(res.text, isNot(contains('eyJhbGciOiJIUzI1NiJ9abc')));
    expect(res.redactedCount, 3);
  });

  test('headTail truncation preserves document header and tail', () {
    final doc = '【审批单标题：年度采购 500万】${'中' * 2000}【结尾签署意见】';
    final res = TurtleContextSanitizer.sanitize(
      doc,
      maxChars: 400,
      headTail: true,
    );
    expect(res.truncated, isTrue);
    expect(res.text, contains('【审批单标题：年度采购 500万】'));
    expect(res.text, contains('【结尾签署意见】'));
  });

  test('history retains >10 messages and preserves pinnedContext in bridge payload', () {
    final longHistory = [
      for (var i = 0; i < 16; i++) ...[
        {'role': 'user', 'content': '第$i轮问题'},
        {'role': 'assistant', 'content': '第$i轮回答'},
      ],
    ];
    final kept = TurtleContextSanitizer.history(longHistory);
    expect(kept.length, 24);

    final session = TurtlePersistedSession(
      id: 's1',
      assistantId: 'approval_review',
      source: 'approval',
      sourceTag: '审批',
      contextKey: 'approval:100',
      title: '付款审批',
      createdAtMs: 1,
      updatedAtMs: 2,
      pinnedContext: '【沙丘审批单】金额 88 万元',
      messages: const [
        TurtlePersistedMessage(
          id: 'm1',
          role: 'user',
          content: '帮我辅审',
          createdAtMs: 1,
        ),
      ],
    );
    final roundTrip = TurtlePersistedSession.fromJson(session.toJson());
    expect(roundTrip.pinnedContext, '【沙丘审批单】金额 88 万元');
    final bridge = roundTrip.toWorkspaceBridgePayload();
    final bridgeMsgs = bridge['messages'] as List;
    expect(bridgeMsgs.length, 2);
    expect((bridgeMsgs.first as Map)['content'], contains('金额 88 万元'));
  });
}
