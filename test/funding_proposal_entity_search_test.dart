import 'dart:convert';

import 'package:dunes_app/features/funding_proposal/funding_proposal_models.dart';
import 'package:dunes_app/features/funding_proposal/native_funding_proposal_page.dart';
import 'package:dunes_app/features/proposal_intake/proposal_intake_service.dart';
import 'package:dunes_app/features/proposal_intake/settlement_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'funding_proposal_carrier_test.dart' as fixture;

void main() {
  testWidgets('没有匹配主体时可手动填写并保存', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = fixture.FakeService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FundingProposalEditor(
            initial: fixture.row({'proposalType': 'credit'}),
            service: service,
            intake: ProposalIntakeService(session: fixture.session),
            options: const FundingOptions(),
            people: const [],
            ourEntities: const [],
            counterparties: const [],
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextField, '选择我方主体'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ 手动填写我方主体'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      ' 新主体有限公司 ',
    );
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('新主体有限公司'), findsOneWidget);
    await tester.tap(find.text('保存').first);
    await tester.pumpAndSettle();
    expect(service.saved?['ourParty'], '新主体有限公司');
    expect(service.saved?['ourPartyName'], '新主体有限公司');
  });
  testWidgets('主体首次加载失败后重新点击可重试并选择', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var entities = <CatalogRef>[];
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => FundingProposalEditor(
              initial: fixture.row({'proposalType': 'credit'}),
              service: fixture.FakeService(),
              intake: ProposalIntakeService(session: fixture.session),
              options: const FundingOptions(),
              people: const [],
              ourEntities: entities,
              counterparties: const [],
              onBack: () {},
              onReloadLookups: () {
                retries++;
                setState(
                  () => entities = [
                    const CatalogRef(code: '亿力', name: '广州亿力有限公司'),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextField, '选择我方主体'));
    await tester.pumpAndSettle();
    expect(retries, 1);
    expect(find.text('广州亿力有限公司'), findsOneWidget);
  });
  testWidgets('我方主体通过登录态代理加载并支持按名称搜索选择', (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'code': 200,
            'data': [
              {'code': '卓悦', 'name': '上海卓悦有限公司'},
              {'code': '亿力', 'name': '广州亿力有限公司'},
            ],
          }),
        ),
        200,
      );
    });
    final catalog = fundingProposalCatalog(fixture.session, client: client);
    final entities = await catalog.fetchOurEntities();
    expect(
      requests.single.url.path,
      '/proposal-catalog/out/shaqiu/catalog/our-entity',
    );
    expect(requests.single.headers['Authorization'], 'Bearer test');
    expect(entities, hasLength(2));
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = fixture.FakeService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FundingProposalEditor(
            initial: fixture.row({'proposalType': 'credit'}),
            service: service,
            intake: ProposalIntakeService(session: fixture.session),
            options: const FundingOptions(),
            people: const [],
            ourEntities: entities,
            counterparties: const [],
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, '选择我方主体');
    expect(field, findsOneWidget);
    await tester.enterText(field, '亿力');
    await tester.pumpAndSettle();
    expect(find.text('广州亿力有限公司'), findsOneWidget);
    await tester.tap(find.text('广州亿力有限公司'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存').first);
    await tester.pumpAndSettle();
    expect(service.saved?['ourParty'], '亿力');
    expect(service.saved?['ourPartyName'], '广州亿力有限公司');
    catalog.dispose();
    client.close();
  });
}
