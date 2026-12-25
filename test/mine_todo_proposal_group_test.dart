import 'dart:convert';

import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/profile/mine_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const session = AuthSession(
    token: 'test-token',
    userId: 7,
    phone: '13800138000',
    apiBase: 'http://local.test',
    roles: [],
  );

  Map<String, dynamic> proposalJson({
    required int id,
    required String title,
    String kind = 'sales',
  }) {
    return {
      'id': id,
      'code': 'TA-202612-$id',
      'kind': kind,
      'title': title,
      'status': 'reviewing',
      'myAction': 'market_review',
      'createdBy': 12,
      'form': {
        'createdByName': '邓艳丽',
        'sector': '权益业务',
      },
      'review': <String, dynamic>{},
    };
  }

  MockClient buildMockClient(List<Map<String, dynamic>> actionableItems) {
    return MockClient((request) async {
      final path = request.url.path;
      final isActionable = request.url.queryParameters['actionable'] == '1';
      final Object data;
      if (path == '/proposal-intakes') {
        final items = isActionable ? actionableItems : <Map<String, dynamic>>[];
        data = {'total': items.length, 'items': items};
      } else if (path.startsWith('/proposal-intakes/') &&
          path.endsWith('/cost-collection')) {
        data = <String, dynamic>{};
      } else if (path.startsWith('/proposal-intakes/')) {
        // 避免子页 NativeProposalIntakePage 在单测卸载时触发既有 _MineProposalDetailState.dispose 祖先查找异常。
        return http.Response.bytes(
          utf8.encode(jsonEncode({'success': false, 'message': 'stub'})),
          404,
        );
      } else if (path == '/tasks') {
        data = {'items': <Map<String, dynamic>>[], 'total': 0};
      } else {
        data = <String, dynamic>{};
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode({'success': true, 'data': data})),
        200,
      );
    });
  }

  testWidgets('待我处理将多条提案待办折叠汇总，支持展开收起并逐条处理', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final actionable = [
      proposalJson(id: 101, title: '陕西移动好车主会员'),
      proposalJson(id: 102, title: '平安-返费业务提案'),
      proposalJson(id: 103, title: '湖南电信权益包采购', kind: 'purchase'),
      proposalJson(id: 104, title: '江苏联通加油卡项目'),
      proposalJson(id: 105, title: '广西中石化卡券采购', kind: 'purchase'),
      proposalJson(id: 106, title: '四川移动积分兑换合作'),
    ];
    final client = buildMockClient(actionable);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MineHomeBody(
                session: session,
                counts: const MineApprovalCounts(
                  pendingForMe: 22,
                  pendingTodo: 35,
                ),
                onOpenPendingApprovals: () {},
                onOpenTodoApprovals: () {},
                onOpenInitiated: () {},
                onOpenCc: () {},
                onOpenRejected: () {},
                onOpenPendingInitiate: () {},
                onOpenLighthouse: () {},
                onOpenProposalList: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.textContaining('待我处理'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 审批、办理、提案各占一行，默认折叠提案明细。
      expect(find.text('22 张审批待我审'), findsOneWidget);
      expect(find.text('35 条审批待办理'), findsOneWidget);
      expect(find.text('6 个提案待处理'), findsOneWidget);
      expect(find.text('销售提案 4 · 采购提案 2'), findsOneWidget);
      expect(find.text('展开'), findsOneWidget);
      expect(find.text('共 3 项'), findsOneWidget);
      expect(find.text('陕西移动好车主会员'), findsNothing);
      expect(find.text('平安-返费业务提案'), findsNothing);

      // 点击汇总行展开所有子提案，每行保留独立“处理”按钮。
      final groupRow = find.byKey(const ValueKey('mine-todo-group-proposals'));
      await tester.tap(groupRow);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('收起'), findsOneWidget);
      for (final item in actionable) {
        final title = item['title'] as String;
        final id = item['id'] as int;
        expect(find.text(title), findsOneWidget);
        expect(
          find.byKey(ValueKey('mine-todo-proposal-action-$id')),
          findsOneWidget,
        );
      }
      expect(find.text('处理'), findsNWidgets(6));

      // 再次点击汇总行可收起明细。
      await tester.tap(groupRow);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('展开'), findsOneWidget);
      expect(find.text('陕西移动好车主会员'), findsNothing);

      // 再次展开并点击子提案右侧“处理”按钮，确认打开对应提案详情。
      await tester.tap(groupRow);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.binding.setSurfaceSize(const Size(900, 900));
      await tester.pump();
      final firstAction = find.byKey(
        const ValueKey('mine-todo-proposal-action-101'),
      );
      await tester.ensureVisible(firstAction);
      await tester.tap(firstAction);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(MineProposalDetail), findsOneWidget);
      final detail = tester.widget<MineProposalDetail>(
        find.byType(MineProposalDetail),
      );
      expect(detail.row.id, 101);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 3));
    }, () => client);
  });

  testWidgets('只有 1 个提案待办时也保持汇总折叠交互风格一致', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final actionable = [proposalJson(id: 201, title: '单条测试销售提案')];
    final client = buildMockClient(actionable);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MineHomeBody(
                session: session,
                counts: const MineApprovalCounts(pendingForMe: 3),
                onOpenPendingApprovals: () {},
                onOpenTodoApprovals: () {},
                onOpenInitiated: () {},
                onOpenCc: () {},
                onOpenRejected: () {},
                onOpenPendingInitiate: () {},
                onOpenLighthouse: () {},
                onOpenProposalList: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('待我处理'));
      await tester.pumpAndSettle();

      expect(find.text('3 张审批待我审'), findsOneWidget);
      expect(find.text('1 个提案待处理'), findsOneWidget);
      expect(find.text('销售提案 1'), findsOneWidget);
      expect(find.text('单条测试销售提案'), findsNothing);
      expect(find.text('共 2 项'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mine-todo-group-proposals')));
      await tester.pumpAndSettle();
      expect(find.text('单条测试销售提案'), findsOneWidget);
      expect(find.text('处理'), findsOneWidget);
    }, () => client);
  });
}
