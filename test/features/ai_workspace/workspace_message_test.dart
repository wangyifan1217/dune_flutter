import 'package:dunes_app/features/ai_workspace/workspace_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows assistant progress and supports retry', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkspaceMessage(
            isUser: false,
            text: '会议结论',
            progress: '正在检索资料',
            onRetry: () => retries++,
          ),
        ),
      ),
    );
    expect(find.text('正在检索资料'), findsOneWidget);
    expect(find.text('会议结论'), findsOneWidget);
    await tester.tap(find.byTooltip('重新生成'));
    expect(retries, 1);
  });

  testWidgets('shows user message without assistant actions', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: WorkspaceMessage(isUser: true, text: '查询会议')),
      ),
    );
    expect(find.text('查询会议'), findsOneWidget);
    expect(find.byTooltip('重新生成'), findsNothing);
  });
}
