import 'package:dunes_app/features/ai_workspace/ai_workspace_page.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/ai_workspace/workspace_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const session = AuthSession(
  phone: '',
  userId: 1,
  token: 'test',
  apiBase: 'https://example.test',
  roles: [],
);

class FakeWorkspaceClient extends WorkspaceChatClient {
  FakeWorkspaceClient() : super(session);
  @override
  String get defaultModel => 'test-model';
  @override
  Stream<String> send({
    required String model,
    required List<WorkspaceTurn> turns,
  }) async* {
    yield '测试';
    yield '回复';
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('mobile uses an independent conversation drawer', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(home: AiWorkspacePage(session: session)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('打开会话列表'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('workspace-search')), findsOneWidget);
    expect(find.text('助手'), findsOneWidget);
  });

  testWidgets('desktop lets the user hide and reopen the sidebar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(home: AiWorkspacePage(session: session)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('收起会话列表'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('workspace-search')), findsNothing);
    await tester.tap(find.byTooltip('展开会话列表'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('workspace-search')), findsOneWidget);
  });

  testWidgets('streams a response and restores its independent history', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AiWorkspacePage(
          session: session,
          chatClient: FakeWorkspaceClient(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('workspace-input')),
      '测试内容',
    );
    await tester.tap(find.byTooltip('发送'));
    await tester.pumpAndSettle();
    expect(find.text('测试内容'), findsWidgets);
    expect(find.text('测试回复'), findsOneWidget);
    final saved = await WorkspaceStore(session).load();
    expect(saved.single.turns.map((t) => t.text).toList(), ['测试内容', '测试回复']);
  });
}
