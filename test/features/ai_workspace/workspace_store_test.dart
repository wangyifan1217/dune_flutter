import 'package:dunes_app/features/ai_workspace/workspace_chat.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reads OpenAI stream text and reports provider errors', () {
    expect(
      workspaceTextFromSse('{"choices":[{"delta":{"content":"你好"}}]}'),
      '你好',
    );
    expect(workspaceTextFromSse('{"choices":[{"delta":{}}]}'), '');
    expect(
      () => workspaceTextFromSse('{"error":{"message":"bad"}}'),
      throwsStateError,
    );
  });
  test('isolates history by user and server', () async {
    SharedPreferences.setMockInitialValues({});
    AuthSession makeSession(int id, String base) => AuthSession(
      phone: '',
      userId: id,
      token: '',
      apiBase: base,
      roles: const [],
    );
    final first = WorkspaceStore(makeSession(1, 'https://a.example'));
    await first.save([
      WorkspaceConversation(
        id: '1',
        title: '会议',
        turns: [WorkspaceTurn(role: 'user', text: '你好')],
      ),
    ]);
    expect((await first.load()).single.turns.single.text, '你好');
    expect(
      await WorkspaceStore(makeSession(2, 'https://a.example')).load(),
      isEmpty,
    );
    expect(
      await WorkspaceStore(makeSession(1, 'https://b.example')).load(),
      isEmpty,
    );
  });
}
