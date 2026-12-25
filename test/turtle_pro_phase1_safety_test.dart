import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dunes_app/features/ai_workspace/turtle_ppt_jobs_api.dart';
import 'package:dunes_app/features/ai_workspace/turtle_pro_mode_inline.dart';
import 'package:dunes_app/features/ai_workspace/turtle_pro_mode_sheet.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/drive/native_drive_models.dart';

AuthSession _makeSession({
  required int userId,
  String apiBase = 'https://dunes.example.com',
  String token = 'tok-a',
  bool proAccess = true,
}) {
  return AuthSession(
    phone: '13800000$userId',
    apiBase: apiBase,
    token: token,
    userId: userId,
    displayName: 'User $userId',
    roles: const ['USER'],
    turtleProModeAccess: proAccess,
  );
}

TurtlePptJob _makeJob(String id) {
  return TurtlePptJob(
    jobId: id,
    status: 'succeeded',
    step: 'done',
    version: 1,
    fileName: 'deck.pptx',
    storedName: 'deck.pptx',
    instruction: '测试汇报',
    createdAt: '2026-12-25T00:00:00Z',
  );
}

void main() {
  tearDown(() {
    TurtleProJobMonitor.instance.resetForSession(null);
  });

  group('T1.2 Drive save target picker', () {
    testWidgets('returns writable personal space directly without dialog', (
      tester,
    ) async {
      DriveSpace? picked;
      final spaces = [
        const DriveSpace(
          id: 1,
          kind: 'team',
          name: '市场部共享',
          role: 'EDITOR',
          canEdit: true,
          canManage: false,
        ),
        const DriveSpace(
          id: 2,
          kind: 'personal',
          name: '我的微盘',
          role: 'OWNER',
          canEdit: true,
          canManage: true,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                picked = await pickWritableDriveSpaceForProSave(
                  context,
                  spaces,
                );
              },
              child: const Text('save'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('save'));
      await tester.pumpAndSettle();

      expect(picked?.id, 2);
      expect(find.text('选择保存到的微盘空间'), findsNothing);
    });

    testWidgets(
      'prompts when only team spaces are writable; cancel returns null',
      (tester) async {
        DriveSpace? picked = const DriveSpace(
          id: 999,
          kind: 'personal',
          name: 'sentinel',
          role: 'OWNER',
          canEdit: true,
          canManage: true,
        );
        final spaces = [
          const DriveSpace(
            id: 10,
            kind: 'personal',
            name: '只读个人空间',
            role: 'VIEWER',
            canEdit: false,
            canManage: false,
          ),
          const DriveSpace(
            id: 11,
            kind: 'team',
            name: '经营分析团队空间',
            role: 'EDITOR',
            canEdit: true,
            canManage: false,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  picked = await pickWritableDriveSpaceForProSave(
                    context,
                    spaces,
                  );
                },
                child: const Text('save'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('save'));
        await tester.pumpAndSettle();

        expect(find.text('选择保存到的微盘空间'), findsOneWidget);
        expect(find.text('经营分析团队空间'), findsOneWidget);
        expect(find.textContaining('团队共享空间'), findsOneWidget);

        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        expect(picked, isNull);
      },
    );

    testWidgets('returns explicitly selected team space when user confirms', (
      tester,
    ) async {
      DriveSpace? picked;
      final spaces = [
        const DriveSpace(
          id: 11,
          kind: 'team',
          name: '经营分析团队空间',
          role: 'EDITOR',
          canEdit: true,
          canManage: false,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                picked = await pickWritableDriveSpaceForProSave(
                  context,
                  spaces,
                );
              },
              child: const Text('save'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('save'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('经营分析团队空间'));
      await tester.pumpAndSettle();

      expect(picked?.id, 11);
    });
  });

  group('T1.3 Account switch isolation', () {
    test('token refresh for same user preserves staged options and continue job', () {
      final sessionA1 = _makeSession(userId: 101, token: 'tok-1');
      final controller = TurtleProModeController(session: sessionA1);
      controller.updateOptions(targetPageCount: 26, scopePages: '1-5');
      controller.setContinueFromJob('conv_1', _makeJob('ppt_a1'));

      final sessionA2 = _makeSession(userId: 101, token: 'tok-2');
      controller.updateSession(sessionA2);

      expect(controller.targetPageCount, 26);
      expect(controller.scopePages, '1-5');
      expect(controller.continueFromJobFor('conv_1')?.jobId, 'ppt_a1');
    });

    test('switching user clears continue job, options, and monitor state', () {
      final sessionA = _makeSession(userId: 101, token: 'tok-a');
      final controller = TurtleProModeController(session: sessionA);
      controller.updateOptions(targetPageCount: 26, kbScope: 'all_kb');
      controller.setContinueFromJob('conv_a', _makeJob('ppt_a1'));
      TurtleProJobMonitor.instance.track(
        sessionA,
        'ppt_a_running',
        conversationId: 'conv_a',
        title: 'A的汇报',
      );
      expect(TurtleProJobMonitor.instance.state.value.running, 1);

      final sessionB = _makeSession(userId: 202, token: 'tok-b');
      controller.updateSession(sessionB);

      expect(controller.targetPageCount, isNull);
      expect(controller.selectedKbScope, 'authorized');
      expect(controller.continueFromJobFor('conv_a'), isNull);
      expect(controller.activeCapabilityId, isNull);
      expect(TurtleProJobMonitor.instance.state.value.running, 0);
      expect(TurtleProJobMonitor.instance.completedEvent.value, isNull);
      expect(
        TurtleProJobMonitor.instance.conversationIdForJob('ppt_a_running'),
        isNull,
      );
    });
  });
}
