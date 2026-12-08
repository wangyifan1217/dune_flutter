import 'package:dunes_app/features/chat/chat_lighthouse_card.dart';
import 'package:dunes_app/features/auth/auth_session.dart';
import 'package:dunes_app/features/lighthouse/lighthouse_biz.dart';
import 'package:dunes_app/features/lighthouse/lighthouse_shared_card_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _session = AuthSession(
  phone: 'test',
  userId: 1,
  token: 'test',
  apiBase: 'http://example.test/api/v1',
  roles: [],
);

Map<String, dynamic> _overview() => {
  'today': '2026-12-08',
  'generatedAt': '2026-12-08 19:05:12',
  'todayPushes': 1204,
  'todayPushFailed': 3,
  'todayReturnBatches': 12,
  'todayReturnAbnormal': 0,
  'tierBoard': {
    'total': 1,
    'periodCross': 1,
    'rules': [
      {
        'ruleId': '9',
        'code': 'R9',
        'name': '内蒙古中石油-月阶梯',
        'stat': 157700,
        'level': 1,
        'next': 300000,
        'gap': 142300,
        'reachable': true,
        'periodStart': '2026-12-01 00:00:00',
        'periodEnd': '2026-12-31 23:59:59',
        'asOf': '2026-12-08 13:44:00',
        'tiers': [
          {'min': 0, 'rate': '0.02'},
          {'min': 300000, 'rate': '0.035'},
        ],
      },
    ],
  },
  'pulse': {
    'events': [
      {'minute': 600, 'type': 'PRODUCT_SETTLEMENT', 'status': 'SUCCESS', 'costMs': 120},
    ],
    'returns': [],
  },
  'settleExpiry': {'total': 2, 'week': 1, 'days': [0, 1, 0, 1]},
  // 不在转发范围内的字段：不能被带进卡片。
  'growth': {'recent': [{'name': '不该转发的产品'}]},
  'platforms': [{'code': 'DIGITALG', 'name': '数商'}],
};

void main() {
  test('业务脉搏转发：只带 Hero 字段，能原样解析回来', () {
    final data = lhBizPulseShareData(_overview());
    final json = data.toJson();
    expect(json['kind'], 'biz');
    expect(json['range'], '同步于 12-08 19:05');
    final o = json['overview'] as Map;
    expect(o.containsKey('growth'), isFalse);
    expect(o.containsKey('platforms'), isFalse);
    expect(o['todayPushes'], 1204);

    final back = LighthouseSharedCardData.fromPayload({'lighthouseCard': json});
    expect(back, data);
    expect(back!.isBiz, isTrue);
    expect(back.fallbackText, contains('业务脉搏'));
  });

  test('业务脉搏转发：结构不对的消息不渲染卡片', () {
    final json = lhBizPulseShareData(_overview()).toJson();
    for (final broken in [
      {...json, 'card': 'other'},
      {...json, 'overview': 'x'},
      {
        ...json,
        'overview': {...(json['overview'] as Map), 'tierBoard': 'x'},
      },
      {
        ...json,
        'overview': {...(json['overview'] as Map), 'todayPushes': 'many'},
      },
      {...json, 'period': null},
      {
        ...json,
        'overview': {
          ...(json['overview'] as Map),
          'pulse': {
            'pushes': [
              {'minute': 0, 'count': 99999},
            ],
          },
        },
      },
      {
        ...json,
        'overview': {
          ...(json['overview'] as Map),
          'settleExpiry': {'days': List.filled(91, 1)},
        },
      },
    ]) {
      expect(LighthouseSharedCardData.fromPayload({'lighthouseCard': broken}), isNull);
    }
    expect(() => lhBizPulseShareData(const {}), throwsStateError);
  });

  testWidgets('聊天里渲染的是首页同一张业务脉搏卡', (tester) async {
    final data = lhBizPulseShareData(_overview());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ChatLighthouseCard(session: _session, data: data)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('业务脉搏'), findsOneWidget);
    expect(find.text('同步于 19:05'), findsOneWidget);
    expect(find.text('灯塔 · 业务'), findsOneWidget);
    // 接收端没有转发按钮，也没有「谁能看到」。
    expect(find.byIcon(Icons.ios_share_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('聊天里业务脉搏在窄屏可切换四个视角且不暴露权限入口', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final data = lhBizPulseShareData(_overview());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ChatLighthouseCard(session: _session, data: data)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // 切到「阶梯」页并打开档位明细，确认两个跳转按钮已隐藏。
    await tester.tap(find.text('阶梯').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byIcon(Icons.table_rows_outlined));
    await tester.pumpAndSettle();
    expect(find.text('规则明细'), findsOneWidget);
    expect(find.text('查看关联日月年表'), findsNothing);
    expect(find.text('阶梯详情与灯塔经营'), findsNothing);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    // 切到「推送」和「到期」视角并点按图面，不抛异常。
    await tester.tap(find.text('推送').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('到期').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
  });
}
