import 'package:dunes_app/features/ai_workspace/turtle_context_sanitizer.dart';
import 'package:dunes_app/features/ai_workspace/turtle_dsh_tasks_api.dart';
import 'package:dunes_app/features/ai_workspace/turtle_pro_mode_inline.dart';
import 'package:dunes_app/features/ai_workspace/turtle_pro_plan_approval_card.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AuthSession _session(int userId) => AuthSession(
  phone: '13800000$userId',
  apiBase: 'https://dunes.example.com',
  token: 'tok-$userId',
  userId: userId,
  displayName: 'User $userId',
  roles: const ['USER'],
  turtleProModeAccess: true,
);

void main() {
  group('TurtleProExecutionPolicy', () {
    test('defaults broad creation tasks to plan_first', () {
      expect(
        TurtleProExecutionPolicy.decideExecutionMode(
          instruction: '帮我做一份公司能源业务BP',
          planFirstEnabled: true,
        ),
        'plan_first',
      );
    });

    test('fast-lanes single-page edits and explicit bypass to direct', () {
      expect(
        TurtleProExecutionPolicy.decideExecutionMode(
          instruction: '只把第14页标题改一下',
          planFirstEnabled: true,
          hasParentJob: true,
          scopePages: const [14],
        ),
        'direct',
      );
      expect(
        TurtleProExecutionPolicy.decideExecutionMode(
          instruction: '直接生成10页能源汇报',
          planFirstEnabled: true,
        ),
        'direct',
      );
      expect(
        TurtleProExecutionPolicy.decideExecutionMode(
          instruction: '把这版转成PDF',
          planFirstEnabled: true,
        ),
        'direct',
      );
    });
  });

  group('TurtleProPlanApprovalCard', () {
    testWidgets('supports revising feedback and confirming plan', (
      tester,
    ) async {
      String? revised;
      var confirmed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TurtleProPlanApprovalCard(
              planVersion: 1,
              planText: 'P1 封面\nP2 2026灯塔数据38.53亿',
              onRevise: (fb) async => revised = fb,
              onConfirm: () async => confirmed = true,
              onCancel: () async {},
            ),
          ),
        ),
      );

      expect(find.textContaining('第 1 版'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '把抖音案例单独拉一页');
      await tester.tap(find.text('继续打磨'));
      await tester.pumpAndSettle();
      expect(revised, '把抖音案例单独拉一页');

      await tester.tap(find.text('确认方案，开始生成'));
      await tester.pumpAndSettle();
      expect(confirmed, isTrue);
    });
  });

  group('TurtleProModeController & inline plan marker wiring', () {
    test('planFirstEnabled defaults to true, toggles, and resets on account switch', () {
      final ctrl = TurtleProModeController(session: _session(1));
      expect(ctrl.planFirstEnabled, isTrue);

      ctrl.updateOptions(planFirstEnabled: false);
      expect(ctrl.planFirstEnabled, isFalse);

      ctrl.updateSession(_session(2));
      expect(ctrl.planFirstEnabled, isTrue);
    });

    testWidgets('TurtleProJobMessageCard.maybeBuild recognizes turtle_pro_plan marker', (
      tester,
    ) async {
      const marker =
          '<!--turtle_pro_plan:{"dshJobId":"dsh_plan_123","title":"PPT 制作与精修","conversationId":"c1"}-->\n✨ 正在生成方案大纲...';
      Widget? built;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              built = TurtleProJobMessageCard.maybeBuild(
                context,
                session: _session(1),
                rawMessageContent: marker,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(built, isNotNull);

      final effective = TurtleContextSanitizer.buildEffectiveProContext(const [
        TurtleEffectiveContextEntry(role: 'assistant', content: marker),
      ]);
      expect(effective.contextBlock.contains('turtle_pro_plan'), isFalse);
    });
  });
}
