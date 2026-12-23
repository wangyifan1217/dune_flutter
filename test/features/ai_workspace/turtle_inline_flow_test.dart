import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:dunes_app/features/ai_workspace/turtle_inline_chat_sheet.dart';

import 'package:dunes_app/features/ai_workspace/turtle_job_api.dart';
import 'package:dunes_app/features/ai_workspace/turtle_jobs.dart';
import 'package:dunes_app/features/ai_workspace/turtle_session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/ai_workspace/turtle_assistant_registry.dart';
import 'package:dunes_app/features/ai_workspace/turtle_context_sanitizer.dart';
import 'package:dunes_app/features/ai_workspace/turtle_inline_chat_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const user = AuthSession(
    userId: 1,
    phone: '',
    roles: [],
    token: 'test',
    apiBase: 'https://test.invalid',
  );
  test('Turtle 对内部用户开放，画图需要单独授权', () {
    expect(user.effectiveTurtleAccess, isTrue);
    expect(user.canDrawWithTurtle, isFalse);
    final legacy = AuthSession.fromJson({...user.toJson(), 'turtleAccess': true});
    expect(legacy.canDrawWithTurtle, isFalse);
    final granted = user.copyWith(turtleDrawingAccess: true);
    expect(AuthSession.fromJson(granted.toJson()).canDrawWithTurtle, isTrue);
    expect(granted.canDrawWithTurtle, isTrue);
    final external = granted.copyWith(userType: 'EXTERNAL');
    expect(external.effectiveTurtleAccess, isFalse);
    expect(external.canDrawWithTurtle, isFalse);
  });
  testWidgets('关闭面板后服务端结果落回原会话，未发送取消', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final jobs = TurtleJobs.instance;
    final pending = Completer<http.Response>();
    final verbs = <String>[];
    await http.runWithClient(
      () async {
        jobs.attach(user);
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: TurtleInlineChatView(
                session: user,
                source: 'im',
                contextKey: 'im:close',
                initialPrompt: 'hi',
                autoSendInitialPrompt: true,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(verbs, ['POST']);
        await tester.pumpWidget(const SizedBox.shrink());
        pending.complete(
          http.Response('{"state":"done","answer":"after-close"}\n', 200),
        );
        await tester.pump();
        for (int i = 0; i < 20 && jobs.active.isNotEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(verbs, ['POST']);
        final row = jobs.store.list(contextKey: 'im:close').single;
        expect(row.pending, false);
        expect(row.unread, true);
        expect(row.messages.last.content, 'after-close');
        jobs.detach();
      },
      () => MockClient((r) {
        verbs.add(r.method);
        return pending.future;
      }),
    );
  });
  test('后台 BP 不丢失下载卡片，直接提交主题与模板', () async {
    final bpUser = user.copyWith(mcpPermissions: const {'bpstudio': true});
    const link = '[demo](dunes://bp-file/download?fileId=test)';
    await http.runWithClient(
      () async {
        final service = TurtleInlineChatService(session: bpUser);
        final answer = await service.send(
          userText: 'BP',
          backgroundBP: const {'style': 'ppt-master', 'topic': 'demo'},
          job: TurtleJobApi(bpUser, TurtleJobApi.newId()),
          onDelta: (_, _) {},
        );
        expect(answer, contains(link));
        service.dispose();
      },
      () => MockClient((r) async {
        expect(jsonDecode(r.body)['backgroundBP']['style'], 'ppt-master');
        return http.Response('{"state":"done","answer":"done","artifact":"$link"}\n', 200);
      }),
    );
  });
  test('回到前台立即获取结果，不等旧连接超时', () async {
    final entered = Completer<void>();
    final stream = Completer<http.Response>();
    final job = TurtleJobApi(user, TurtleJobApi.newId());
    await http.runWithClient(
      () async {
        final service = TurtleInlineChatService(session: user);
        final answer = service.send(
          userText: 'hi',
          job: job,
          assistant: TurtleAssistantRegistry.forSource('im'),
          onDelta: (text, status) {},
        );
        await entered.future;
        await service.resumeJob();
        expect(await answer.timeout(const Duration(seconds: 1)), 'resumed');
        stream.complete(http.Response('', 200));
        service.dispose();
      },
      () => MockClient((r) async {
        if (r.method == 'POST') {
          entered.complete();
          return stream.future;
        }
        return http.Response('{"state":"done","answer":"resumed"}', 200);
      }),
    );
  });
  test('断流后按原任务取回完整回复，保留首字并且只提交一次', () async {
    final seen = <String>[];
    final methods = <String>[];
    final job = TurtleJobApi(user, TurtleJobApi.newId());
    await http.runWithClient(
      () async {
        final service = TurtleInlineChatService(session: user);
        final answer = await service.send(
          userText: 'hi',
          job: job,
          assistant: TurtleAssistantRegistry.forSource('im'),
          onDelta: (text, _) => seen.add(text),
        );
        expect(answer, 'complete');
        expect(seen.first, 'part');
        expect(methods, ['POST', 'GET']);
        service.dispose();
      },
      () => MockClient((r) async {
        expect(r.url, job.uri);
        methods.add(r.method);
        return http.Response(
          r.method == 'POST'
              ? '{"state":"running"}\n{"delta":"part"}\n'
              : '{"state":"done","answer":"complete"}',
          200,
        );
      }),
    );
  });
  test('冷启动仅按原用户任务编号恢复，保留原业务会话', () async {
    SharedPreferences.setMockInitialValues({});
    final jobs = TurtleJobs.instance;
    final store = jobs.store;
    final id = TurtleJobApi.newId();
    final now = DateTime.now().millisecondsSinceEpoch;
    await store.upsert(
      jobs.key(user),
      TurtlePersistedSession(
        id: 'business',
        assistantId: TurtleAssistantRegistry.imDigestId,
        source: 'im',
        sourceTag: 'IM',
        contextKey: 'im:42',
        title: 'test',
        createdAtMs: now,
        updatedAtMs: now,
        pending: true,
        jobId: id,
        messages: [
          TurtlePersistedMessage(
            id: 'a',
            role: 'assistant',
            content: '',
            createdAtMs: now,
          ),
        ],
      ),
    );
    await store.ensureLoaded('other');
    expect(store.list(), isEmpty);
    await http.runWithClient(
      () async {
        jobs.attach(user);
        for (
          int i = 0;
          i < 50 && (store.getById('business')?.pending ?? true);
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final row = store.getById('business')!;
        expect(row.unread, true);
        expect(row.pending, false);
        expect(row.contextKey, 'im:42');
        expect(row.messages.single.content, 'completed');
        jobs.detach();
      },
      () => MockClient((r) async {
        expect(r.method, 'GET');
        expect(r.url.path.endsWith(id), true);
        return http.Response('{"state":"done","answer":"completed"}', 200);
      }),
    );
  });
  final im = TurtleAssistantRegistry.forSource('im');
  final meeting = TurtleAssistantRegistry.forSource('meeting');
  test('拒绝模型自行调用未提供的工具', () async {
    await http.runWithClient(
      () async {
        final s = TurtleInlineChatService(session: user);
        try {
          await expectLater(
            s.send(userText: '总结', assistant: im, onDelta: (_, __) {}),
            throwsA(predicate((e) => e.toString().contains('未开放该工具'))),
          );
        } finally {
          s.dispose();
        }
      },
      () => MockClient(
        (_) async => http.Response(
          '{"choices":[{"message":{"tool_calls":[{"function":{"name":"dunes_task_create_draft","arguments":"{}"}}]}}]}',
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
  });
  test('业务工具和极速路径隔离', () {
    expect(im.usesTools, false);
    expect(
      TurtleAssistantRegistry.forTurn(
        im,
        '创建任务',
      ).isToolAllowed('dunes_task_create_draft'),
      true,
    );
    expect(
      TurtleAssistantRegistry.forTurn(
        meeting,
        '拆解',
        batch: true,
      ).allowedToolNames,
      ['dunes_task_batch_create_draft'],
    );
    // 短句未附带纪要正文时保留会议查询工具；附带长纪要正文时走极速零工具总结
    expect(TurtleAssistantRegistry.forTurn(meeting, '会议总结').usesTools, true);
    expect(
      TurtleAssistantRegistry.forTurn(
        meeting,
        '会议总结：${'会议纪要正文内容' * 40}',
      ).usesTools,
      false,
    );
    expect(TurtleAssistantRegistry.forSource('approval').usesTools, false);
    expect(TurtleAssistantRegistry.forSource('proposal').id, 'approval_review');
    expect(
      TurtleAssistantRegistry.forTurn(meeting, '深度分析').defaultTier,
      TurtleModelTier.deep,
    );
  });
  test('回填仅取建议回复，限制历史和脱敏', () {
    expect(
      TurtleContextSanitizer.replyOnly('风险\n## 建议回复\n明天见\n## 备注\n内部'),
      '明天见',
    );
    expect(TurtleContextSanitizer.replyOnly('内部分析'), '');
    final history = TurtleContextSanitizer.history([
      for (int i = 0; i < 30; i++)
        {'role': i.isEven ? 'user' : 'assistant', 'content': 'secret=abcdef'},
    ]);
    expect(history.length, 24);
    expect(history.toString(), isNot(contains('abcdef')));
  });
  test('相同输入复用，数据变化与手动刷新重算，流式合并刷新', () async {
    TurtleInlineChatService.clearCache();
    int calls = 0, deltas = 0;
    await http.runWithClient(
      () async {
        Future<void> ask(String text, {bool refresh = false}) async {
          final s = TurtleInlineChatService(session: user);
          final result = await s.send(
            userText: text,
            assistant: im,
            cacheScope: 'im:1',
            refresh: refresh,
            onDelta: (_, __) => deltas++,
          );
          expect(result, 'x' * 80);
          s.dispose();
        }

        await ask('内容A');
        await ask('内容A');
        expect(calls, 1);
        await ask('内容B');
        await ask('内容B', refresh: true);
        expect(calls, 3);
        expect(deltas, lessThan(240));
      },
      () => MockClient((r) async {
        calls++;
        final payload = jsonDecode(utf8.decode(r.bodyBytes));
        expect(payload['tier'], 'fast');
        expect(payload.containsKey('tools'), false);
        return http.Response(
          'data: {"choices":[{"delta":{"content":"x"}}]}\n\n' * 80 +
              'data: [DONE]\n\n',
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }),
    );
  });
  test('取消等待响应头时立即结束，下一次请求不带失败历史', () async {
    final started = Completer<void>(), release = Completer<void>();
    var first = true;
    await http.runWithClient(
      () async {
        final s = TurtleInlineChatService(session: user);
        final pending = s.send(
          userText: 'aborted',
          assistant: im,
          onDelta: (_, __) {},
        );
        await started.future;
        s.cancel();
        await expectLater(pending, throwsA(isA<TurtleStopped>()));
        release.complete();
        expect(
          await s.send(userText: 'next', assistant: im, onDelta: (_, __) {}),
          'ok',
        );
        s.dispose();
      },
      () => MockClient((r) async {
        if (first) {
          first = false;
          started.complete();
          await release.future;
        } else {
          expect(r.body, isNot(contains('aborted')));
        }
        return http.Response('{"choices":[{"message":{"content":"ok"}}]}', 200);
      }),
    );
  });
  test('SSE 流中途断流（无 DONE 与 finish_reason）时明确报错且不污染历史', () async {
    var calls = 0;
    await http.runWithClient(
      () async {
        final s = TurtleInlineChatService(session: user);
        try {
          await expectLater(
            s.send(userText: '帮我查数据', assistant: im, onDelta: (_, _) {}),
            throwsA(predicate((e) => e.toString().contains('连接已中断'))),
          );
          final second = await s.send(
            userText: '继续重试',
            assistant: im,
            onDelta: (_, _) {},
          );
          expect(second, '恢复成功');
        } finally {
          s.dispose();
        }
      },
      () => MockClient((r) async {
        calls++;
        if (calls == 1) {
          return http.Response(
            'data: {"choices":[{"delta":{"content":"半截"}}]}\n\n',
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        }
        expect(r.body, isNot(contains('帮我查数据')));
        return http.Response(
          'data: {"choices":[{"delta":{"content":"恢复成功"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }),
    );
  });
  test('acceptJob 透传服务端失败原因', () async {
    final s = TurtleInlineChatService(session: user);
    try {
      await expectLater(
        s.acceptJob(
          {'state': 'failed', 'error': '分析超时中断，请点击继续或重试'},
          im,
          const [],
        ),
        throwsA(predicate((e) => e.toString().contains('分析超时中断'))),
      );
    } finally {
      s.dispose();
    }
  });
  testWidgets('恢复中断会话保留提问并点击继续取回已完成结果', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final jobs = TurtleJobs.instance;
    final jobId = TurtleJobApi.newId();
    final now = DateTime.now().millisecondsSinceEpoch;
    final interrupted = TurtlePersistedSession(
      id: 'interrupted_1',
      assistantId: TurtleAssistantRegistry.imDigestId,
      source: 'im',
      sourceTag: 'IM',
      contextKey: 'im:resume_ok',
      title: '中断会话',
      createdAtMs: now,
      updatedAtMs: now,
      jobId: jobId,
      messages: [
        TurtlePersistedMessage(
          id: 'u1',
          role: 'user',
          content: '帮我总结今天的纪要',
          createdAtMs: now,
        ),
        TurtlePersistedMessage(
          id: 'a1',
          role: 'assistant',
          content: '请求失败：连接已中断，请点击继续或重试',
          createdAtMs: now,
          isError: true,
        ),
      ],
    );
    await jobs.store.upsert(jobs.key(user), interrupted);
    final methods = <String>[];
    await http.runWithClient(
      () async {
        jobs.attach(user);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TurtleInlineChatView(
                session: user,
                source: 'im',
                contextKey: 'im:resume_ok',
                resumeSession: interrupted,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('继续'), findsOneWidget);
        await tester.tap(find.text('继续'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(methods, ['GET']);
        expect(find.textContaining('已恢复的完整结果'), findsOneWidget);
        expect(find.textContaining('已恢复执行并获取结果'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
        jobs.detach();
      },
      () => MockClient((r) async {
        methods.add(r.method);
        return http.Response('{"state":"done","answer":"已恢复的完整结果"}', 200);
      }),
    );
  });
  testWidgets('点击继续时若原任务已失败则重新发起并反馈状态', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final jobs = TurtleJobs.instance;
    final jobId = TurtleJobApi.newId();
    final now = DateTime.now().millisecondsSinceEpoch;
    final failed = TurtlePersistedSession(
      id: 'interrupted_2',
      assistantId: TurtleAssistantRegistry.imDigestId,
      source: 'im',
      sourceTag: 'IM',
      contextKey: 'im:resume_retry',
      title: '失败会话',
      createdAtMs: now,
      updatedAtMs: now,
      jobId: jobId,
      messages: [
        TurtlePersistedMessage(
          id: 'u2',
          role: 'user',
          content: '继续整理风险清单',
          createdAtMs: now,
        ),
        TurtlePersistedMessage(
          id: 'a2',
          role: 'assistant',
          content: '请求失败：工具调用超时',
          createdAtMs: now,
          isError: true,
        ),
      ],
    );
    await jobs.store.upsert(jobs.key(user), failed);
    final methods = <String>[];
    await http.runWithClient(
      () async {
        jobs.attach(user);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TurtleInlineChatView(
                session: user,
                source: 'im',
                contextKey: 'im:resume_retry',
                resumeSession: failed,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('继续'), findsOneWidget);
        await tester.tap(find.text('继续'));
        await tester.pump();
        for (int i = 0; i < 20 && methods.length < 2; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pump(const Duration(milliseconds: 200));
        expect(methods, ['GET', 'POST']);
        expect(find.textContaining('重跑后的完整答案'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
        jobs.detach();
      },
      () => MockClient((r) async {
        methods.add(r.method);
        if (r.method == 'GET') {
          return http.Response('{"state":"failed","error":"分析超时中断"}', 200);
        }
        return http.Response('{"state":"done","answer":"重跑后的完整答案"}\n', 200);
      }),
    );
  });

  test('流式累积快照去重，避免前端重复拼接回复内容', () async {
    const first = '本周核心结论：华东大区回款同比增长百分之二十，整体进展顺利。';
    await http.runWithClient(
      () async {
        final s = TurtleInlineChatService(session: user);
        try {
          final result = await s.send(
            userText: '总结',
            assistant: im,
            onDelta: (_, _) {},
          );
          expect(result, '$first下周继续跟进。');
        } finally {
          s.dispose();
        }
      },
      () => MockClient(
        (_) async => http.Response(
          'data: {"choices":[{"delta":{"content":"$first"}}]}\n\n'
          'data: {"choices":[{"delta":{"content":"$first下周继续跟进。"},"finish_reason":"stop"}]}\n\n'
          'data: [DONE]\n\n',
          200,
          headers: {'content-type': 'text/event-stream'},
        ),
      ),
    );
  });
}
