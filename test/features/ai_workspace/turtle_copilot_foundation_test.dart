import 'package:dunes_app/features/ai_workspace/turtle_assistant_registry.dart';
import 'package:dunes_app/features/ai_workspace/turtle_context_sanitizer.dart';
import 'package:dunes_app/features/ai_workspace/turtle_session_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('TurtleAssistantRegistry', () {
    test('maps business sources and excludes lighthouse', () {
      expect(
        TurtleAssistantRegistry.forSource('im').id,
        TurtleAssistantRegistry.imDigestId,
      );
      expect(
        TurtleAssistantRegistry.forSource('meeting').id,
        TurtleAssistantRegistry.meetingHelperId,
      );
      expect(
        TurtleAssistantRegistry.forSource('weekly_report').id,
        TurtleAssistantRegistry.weeklyWriterId,
      );
      expect(
        TurtleAssistantRegistry.forSource('lighthouse').id,
        TurtleAssistantRegistry.generalId,
      );
      expect(
        TurtleAssistantRegistry.all.any((e) => e.id.contains('lighthouse')),
        isFalse,
      );
    });

    test('enforces zero-tool fast paths and wildcard tool allowlists', () {
      final im = TurtleAssistantRegistry.byId(
        TurtleAssistantRegistry.imDigestId,
      );
      expect(im.usesTools, isFalse);
      expect(im.isToolAllowed('dunes_tasks_list'), isFalse);

      final task = TurtleAssistantRegistry.byId(
        TurtleAssistantRegistry.taskPlannerId,
      );
      expect(task.usesTools, isTrue);
      expect(task.isToolAllowed('dunes_tasks_list'), isTrue);
      expect(task.isToolAllowed('dunes_task_create_draft'), isTrue);
      expect(task.isToolAllowed('dunes_kb_search'), isFalse);
    });
  });

  group('TurtleContextSanitizer', () {
    test('redacts passwords, bearer tokens, API keys, and flags private IP', () {
      final result = TurtleContextSanitizer.sanitize(
        '账号 test@example.com，密码：mySecretPass123\n'
        'Authorization: Bearer abcdefghijklmnopqrstuvwxyz123456\n'
        'key=sk-1234567890abcdefghijklmnop\n'
        '内网地址：192.168.20.47:5180',
      );
      expect(result.text, isNot(contains('mySecretPass123')));
      expect(result.text, isNot(contains('abcdefghijklmnopqrstuvwxyz123456')));
      expect(result.text, isNot(contains('sk-1234567890abcdefghijklmnop')));
      expect(result.redactedCount, 3);
      expect(result.hasNotice, isTrue);
      expect(
        result.warnings.any((w) => w.contains('内网地址')),
        isTrue,
      );
    });

    test('truncates oversized context keeping tail by default', () {
      final longText = 'HEAD_${'A' * 200}_TAIL';
      final result = TurtleContextSanitizer.sanitize(
        longText,
        maxChars: 50,
        preferTail: true,
      );
      expect(result.truncated, isTrue);
      expect(result.text, contains('_TAIL'));
      expect(result.text, isNot(contains('HEAD_')));
    });
  });

  group('TurtleSessionStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('persists, filters, deletes, and builds workspace bridge payload', () async {
      final store = TurtleSessionStore.instance;
      const userKey = 'user_test_1';
      await store.clearAll(userKey);

      final s1 = TurtlePersistedSession(
        id: 's1',
        assistantId: TurtleAssistantRegistry.imDigestId,
        source: 'im',
        sourceTag: 'IM',
        contextKey: 'im:conv_1',
        title: 'IOS审核专用速览',
        createdAtMs: 1000,
        updatedAtMs: 2000,
        messages: const <TurtlePersistedMessage>[
          TurtlePersistedMessage(
            id: 'm1',
            role: 'user',
            content: '帮我总结最近消息',
            createdAtMs: 1000,
          ),
          TurtlePersistedMessage(
            id: 'm2',
            role: 'assistant',
            content: '共有 3 个重点',
            createdAtMs: 2000,
            ttftMs: 650,
            totalMs: 1900,
          ),
        ],
      );

      await store.upsert(userKey, s1);
      expect(store.list().length, 1);
      expect(
        store.list(assistantId: TurtleAssistantRegistry.imDigestId).length,
        1,
      );
      expect(
        store.list(assistantId: TurtleAssistantRegistry.meetingHelperId),
        isEmpty,
      );

      final bridge = s1.toWorkspaceBridgePayload();
      expect(bridge['origin'], 'dunes_inline');
      expect(bridge['title'], '[IM] IOS审核专用速览');
      expect((bridge['messages'] as List).length, 2);

      await store.delete(userKey, 's1');
      expect(store.list(), isEmpty);
    });
  });
}
